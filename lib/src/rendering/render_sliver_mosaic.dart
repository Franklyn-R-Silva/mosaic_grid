import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../mosaic_columns.dart';
import '../mosaic_layout.dart';
import 'mosaic_cell.dart';
import 'mosaic_ledger.dart';

/// Returns how many columns the item at [index] spans. Values below 1 count as
/// 1, values above the column count as the whole row.
typedef MosaicSpanCallback = int Function(int index);

/// Parent data for the children of [RenderSliverMosaic].
class MosaicParentData extends SliverMultiBoxAdaptorParentData {
  /// Distance from the cross-axis origin of the sliver to the child, in
  /// physical terms (left edge in a vertical grid, top edge in a horizontal
  /// one), whatever the text direction.
  double crossAxisOffset = 0.0;

  /// The index the child had in the last layout. It differs from [index] once
  /// a rebuild has found the child's key at another index.
  int? placedIndex;

  @override
  String toString() => 'crossAxisOffset=$crossAxisOffset; ${super.toString()}';
}

/// Where an item of a mosaic grid sits along the main axis.
@immutable
class MosaicItemLocation {
  /// Creates an item location.
  const MosaicItemLocation({
    required this.index,
    required this.offset,
    required this.extent,
  });

  /// The index of the item.
  final int index;

  /// Where the item's slot starts, measured from the start of the grid.
  final double offset;

  /// The main-axis extent of the item's slot.
  final double extent;

  @override
  String toString() =>
      'MosaicItemLocation(#$index, offset: $offset, extent: $extent)';
}

/// A sliver that lays its box children out as a mosaic grid: aligned rows or
/// masonry columns, with tiles that may span several columns.
///
/// Children are created lazily, as they scroll into the cache extent. Their
/// positions come from a [MosaicLedger], which records items in index order
/// from the first one, so every position the grid has computed is exact.
///
/// Every child must be a [RenderMosaicCell]; the widget layer wraps each tile
/// in one.
class RenderSliverMosaic extends RenderSliverMultiBoxAdaptor {
  /// Creates a mosaic sliver.
  RenderSliverMosaic({
    required super.childManager,
    required MosaicColumns columns,
    required MosaicLayout mosaicLayout,
    required double columnGap,
    required double rowGap,
    required int itemCount,
    MosaicSpanCallback? columnSpan,
    MosaicLedger? restored,
  }) : assert(columnGap >= 0),
       assert(rowGap >= 0),
       assert(itemCount >= 0),
       _columns = columns,
       _layout = mosaicLayout,
       _columnGap = columnGap,
       _rowGap = rowGap,
       _itemCount = itemCount,
       _columnSpan = columnSpan,
       _restored = restored;

  /// How many columns the cross axis is split into.
  MosaicColumns get columns => _columns;
  MosaicColumns _columns;
  set columns(MosaicColumns value) {
    if (value == _columns) {
      return;
    }
    _columns = value;
    markNeedsLayout();
  }

  /// How tiles are arranged along the main axis.
  MosaicLayout get mosaicLayout => _layout;
  MosaicLayout _layout;
  set mosaicLayout(MosaicLayout value) {
    if (value == _layout) {
      return;
    }
    _layout = value;
    markNeedsLayout();
  }

  /// The gap between neighbouring columns.
  double get columnGap => _columnGap;
  double _columnGap;
  set columnGap(double value) {
    assert(value >= 0);
    if (value == _columnGap) {
      return;
    }
    _columnGap = value;
    markNeedsLayout();
  }

  /// The gap between tiles along the main axis.
  double get rowGap => _rowGap;
  double _rowGap;
  set rowGap(double value) {
    assert(value >= 0);
    if (value == _rowGap) {
      return;
    }
    _rowGap = value;
    markNeedsLayout();
  }

  /// The number of items in the grid.
  int get itemCount => _itemCount;
  int _itemCount;
  set itemCount(int value) {
    assert(value >= 0);
    if (value == _itemCount) {
      return;
    }
    _itemCount = value;
    _aheadLast = -1;
    markNeedsLayout();
  }

  /// How many columns each item spans. Null means one column each.
  MosaicSpanCallback? get columnSpan => _columnSpan;
  MosaicSpanCallback? _columnSpan;
  set columnSpan(MosaicSpanCallback? value) {
    if (value == null && _columnSpan == null) {
      return;
    }
    // The same function may answer differently now: read the spans again.
    _columnSpan = value;
    _aheadLast = -1;
    markNeedsLayout();
  }

  // How many layout passes one performLayout may spend reconciling tiles whose
  // size changed. Each pass settles every change it saw, so more than two is
  // only needed by content that keeps resizing itself.
  static const int _maxPasses = 4;

  // How many items past the cache extent may be kept alive while measuring
  // ahead for [locate]. Past that, the grid stops holding on to children and
  // measures them one at a time. Also how far from the live children a
  // measured item may be and still be joined to them, rather than drop them.
  static const int _maxOvershoot = 32;

  // How long one layout may spend measuring items. Items are measured in index
  // order, so a jump far past what the grid has measured — a scrollbar drag, a
  // direct jumpTo, a locate — would otherwise measure everything in between in
  // a single frame. Past the budget the rest is measured over the next frames
  // and fills in as it arrives; the app never freezes.
  static const Duration _measureBudget = Duration(milliseconds: 12);

  // Items measured per layout whatever the budget, so slow tiles still move.
  static const int _minMeasuredPerLayout = 32;

  // How many scroll offset corrections one frame may return for tiles above
  // the view. Each makes the viewport lay out again, which RenderViewport
  // allows ten times per sliver; tiles that change size a lot (a much wider
  // grid) would otherwise need one correction per row above the view.
  static const int _maxCorrectionsPerFrame = 4;
  int _corrections = 0;

  // How many items after a tile that changed size keep their recorded extent.
  // shortcut: placing them again is linear, on every frame of a tile that
  // animates its size; replay in slices if lists grow far past this.
  static const int _maxRestored = 20000;

  MosaicLedger? _ledger;

  // What an earlier grid over the same list recorded, until the first layout
  // places the items from it.
  MosaicLedger? _restored;

  /// What the grid has recorded of its items, for a later grid over the same
  /// list to start from. Null if it is empty.
  MosaicLedger? get record => _ledger ?? _restored;

  // Per-layout state.
  double _stride = 0.0;
  int _count = 0;
  final Stopwatch _layoutClock = Stopwatch();
  int _measuredThisLayout = 0;
  bool _measureDeferred = false;
  bool _relayoutScheduled = false;

  bool get _overBudget =>
      _measuredThisLayout >= _minMeasuredPerLayout &&
      _layoutClock.elapsed > _measureBudget;

  int? _locateIndex;
  Completer<MosaicItemLocation?>? _locateCompleter;

  // How far past the view [measureAhead] asked to measure, until it is done.
  double? _aheadExtent;

  // The narrowest span among the items from [_aheadFrom] on, and the last item
  // that has it, so the scan holds until measuring passes that item.
  int _aheadSpan = 1;
  int _aheadFrom = 0;
  int _aheadLast = -1;

  // Live children parked in the keep-alive bucket while a layout measures
  // items far past them, so they come back with their state.
  final List<RenderBox> _parked = <RenderBox>[];

  // The tile that holds the view still after items came or went, until the
  // tiles around it are measured: a new item may now be the first one visible.
  RenderBox? _held;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! MosaicParentData) {
      child.parentData = MosaicParentData();
    }
  }

  @override
  double childCrossAxisPosition(RenderBox child) =>
      (child.parentData! as MosaicParentData).crossAxisOffset;

  /// Measures the grid up to item [index] and reports where that item sits.
  ///
  /// Completes after the next layout, with null if the item does not exist or
  /// the grid is disposed before it gets there. Items far past what the grid
  /// has already placed are measured over several frames, a bounded number
  /// per frame. A newer call replaces a pending one, which completes with
  /// null.
  Future<MosaicItemLocation?> locate(int index) {
    assert(index >= 0);
    if (!attached) {
      return SynchronousFuture<MosaicItemLocation?>(null);
    }
    _finishLocate(null);
    final completer = Completer<MosaicItemLocation?>();
    _locateCompleter = completer;
    _locateIndex = index;
    markNeedsLayout();
    return completer.future;
  }

  /// Whether the grid is measured to its end or to [extent] past the view, so
  /// that a scroll extent within [extent] is the real one, not an estimate.
  ///
  /// If not, measures that far over the next layouts; ask again after a frame.
  bool measureAhead(double extent) {
    final ledger = _ledger;
    if (ledger != null &&
        (ledger.committedCount >= _itemCount ||
            ledger.coveredUntil >= _viewEnd + extent)) {
      return true;
    }
    _aheadExtent = extent;
    markNeedsLayout();
    return false;
  }

  double get _viewEnd =>
      constraints.scrollOffset + constraints.remainingPaintExtent;

  void _finishLocate(MosaicItemLocation? location) {
    final completer = _locateCompleter;
    _locateCompleter = null;
    _locateIndex = null;
    completer?.complete(location);
  }

  // Not on detach: a header or footer that comes and goes moves the grid to
  // another parent, and a pending locate must survive that.
  @override
  void dispose() {
    _finishLocate(null);
    super.dispose();
  }

  bool get _stretches =>
      _layout is MosaicRowsLayout &&
      (_layout as MosaicRowsLayout).fit == MosaicRowFit.stretch;

  double get _fitFactor => switch (_layout) {
    MosaicRowsLayout(fit: MosaicRowFit.center) => 0.5,
    MosaicRowsLayout(fit: MosaicRowFit.end) => 1.0,
    _ => 0.0,
  };

  int _spanOf(int index) => _columnSpan?.call(index) ?? 1;

  double _crossExtentOf(int span) => math.max(0.0, span * _stride - _columnGap);

  double _crossOffsetOf(int column, int span) {
    final start = column * _stride;
    return axisDirectionIsReversed(constraints.crossAxisDirection)
        ? constraints.crossAxisExtent - start - _crossExtentOf(span)
        : start;
  }

  MosaicCellConstraints _cellConstraints(int span, {double? stretchTo}) =>
      MosaicCellConstraints(
        axis: constraints.axis,
        crossAxisExtent: _crossExtentOf(span),
        stretchTo: stretchTo,
      );

  MosaicCellConstraints _placedConstraints(MosaicLedger ledger, int index) =>
      _cellConstraints(
        ledger.spanOf(index),
        stretchTo: _stretches ? ledger.slotExtent(index) : null,
      );

  double _naturalOf(RenderBox child) {
    assert(
      child is RenderMosaicCell,
      'RenderSliverMosaic children must be RenderMosaicCell; '
      'got ${child.runtimeType}.',
    );
    return child is RenderMosaicCell
        ? child.naturalExtent
        : paintExtentOf(child);
  }

  @override
  void performLayout() {
    final constraints = this.constraints;
    childManager.didStartLayout();
    childManager.setDidUnderflow(false);
    _layoutClock
      ..reset()
      ..start();
    _measuredThisLayout = 0;
    _measureDeferred = false;

    final columnCount = _columns.resolve(
      constraints.crossAxisExtent,
      _columnGap,
    );
    _stride = (constraints.crossAxisExtent + _columnGap) / columnCount;
    _count = _itemCount;

    if (_count == 0) {
      _ledger = _restored = null;
      collectGarbage(childCount, 0);
      _unpark();
      geometry = SliverGeometry.zero;
      childManager.setDidUnderflow(true);
      _finishLocate(null);
      childManager.didFinishLayout();
      return;
    }

    final start = constraints.scrollOffset + constraints.cacheOrigin;
    final end = start + constraints.remainingCacheExtent;

    var ledger = _ledger;
    final kept = ledger == null ? null : _keptTiles(ledger);
    if (ledger == null ||
        kept != null ||
        ledger.columnCount != columnCount ||
        ledger.rowGap != _rowGap ||
        !ledger.matches(_layout)) {
      // The old placement no longer applies. Place everything again, keeping
      // the item at the top of the viewport where it was.
      final previous = ledger ?? _restored;
      _restored = null;
      final anchor = kept != null
          ? _Anchor(
              indexOf(_held!),
              _drawnOffset(ledger!, _placedIndexOf(_held!)!),
              held: true,
            )
          : ledger == null
          ? null
          : _findAnchor(ledger);
      _aheadLast = -1; // spans clamp to the new column count
      ledger = _ledger = MosaicLedger.forLayout(
        _layout,
        columnCount: columnCount,
        rowGap: _rowGap,
      );
      if (previous != null) {
        _replay(previous, ledger, kept);
      }
      if (anchor != null) {
        // Only the anchor: the band is in the old placement's coordinates
        // until the correction lands, and filling it would release the tiles
        // on screen, losing their state.
        _fill(
          ledger,
          double.negativeInfinity,
          double.negativeInfinity,
          mustCommit: anchor.index,
        );
        final correction = _anchorCorrection(ledger, anchor);
        if (correction != null) {
          _correct(correction);
          return;
        }
      }
    }

    if (ledger.measuredCount > _count) {
      ledger.truncate(_count);
    } else if (ledger.measuredCount < _count) {
      ledger.reopenTail();
    }

    final ahead = _aheadExtent;
    final aheadEnd = ahead == null ? double.negativeInfinity : _viewEnd + ahead;

    _Anchor? anchor;
    // The extents from item [recordedFrom] on, as they were before a change.
    List<double>? recorded;
    var recordedFrom = 0;
    var passes = 0;
    while (true) {
      _fill(
        ledger,
        start,
        end,
        mustCommit: anchor?.index ?? -1,
        budgetedTarget: _locateIndex ?? -1,
        budgetedEnd: aheadEnd,
      );
      if (anchor != null) {
        final correction = _anchorCorrection(ledger, anchor);
        anchor = null;
        if (correction != null) {
          _restore(ledger, recorded, recordedFrom);
          _correct(correction);
          return;
        }
      }
      final (changedFrom, changedInView) = _place(ledger, start, end);
      _unpark();
      passes += 1;
      if (changedFrom == null || passes >= _maxPasses) {
        break;
      }
      if (!changedInView && _corrections >= _maxCorrectionsPerFrame) {
        // Only tiles above the view changed, and this frame has corrected
        // enough: leave them in their old slots, out of sight, until the next.
        _continueNextFrame();
        break;
      }
      // Some tile changed size (or span) since it was measured: everything
      // from it on moves. Remember what the user is looking at so it stays put.
      anchor = _findAnchor(ledger);
      if (recorded == null) {
        recordedFrom = changedFrom;
        final to = math.min(ledger.measuredCount, changedFrom + _maxRestored);
        recorded = [
          for (var i = changedFrom; i < to; i++) ledger.naturalExtent(i),
        ];
      }
      ledger.truncate(changedFrom);
    }
    _restore(ledger, recorded, recordedFrom);
    if (ledger.coveredUntil >= aheadEnd || ledger.committedCount >= _count) {
      _aheadExtent = null;
    }

    _settleLocate(ledger);
    if (_measureDeferred) {
      _continueNextFrame();
    }

    var trailing = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final index = indexOf(child);
      if (index >= ledger.committedCount) {
        continue;
      }
      trailing = math.max(
        trailing,
        ledger.slotOffset(index) + ledger.slotExtent(index),
      );
    }
    final complete = ledger.committedCount >= _count;
    final scrollExtent = complete
        ? ledger.contentExtent
        : math.max(_estimateExtent(ledger), trailing);

    // The grid owns all of its scroll extent on screen, not just the part its
    // live tiles cover: a row gap at the top of the view, or rows still being
    // measured, must not let the next sliver move up into the grid.
    geometry = SliverGeometry(
      scrollExtent: scrollExtent,
      paintExtent: calculatePaintOffset(
        constraints,
        from: 0.0,
        to: scrollExtent,
      ),
      cacheExtent: calculateCacheOffset(
        constraints,
        from: 0.0,
        to: scrollExtent,
      ),
      maxPaintExtent: scrollExtent,
      hasVisualOverflow:
          trailing >
              constraints.scrollOffset + constraints.remainingPaintExtent ||
          constraints.scrollOffset > 0.0,
    );

    if (complete && lastChild != null && indexOf(lastChild!) == _count - 1) {
      childManager.setDidUnderflow(true);
    }
    if (!_relayoutScheduled) {
      _held = null;
    }
    _recordIndices();
    childManager.didFinishLayout();
  }

  // Ends this layout with a scroll offset correction.
  void _correct(double correction) {
    if (_corrections++ == 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _corrections = 0);
    }
    geometry = SliverGeometry(scrollOffsetCorrection: correction);
    _recordIndices();
    childManager.didFinishLayout();
  }

  int? _placedIndexOf(RenderBox child) =>
      (child.parentData! as MosaicParentData).placedIndex;

  void _recordIndices() {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      (child.parentData! as MosaicParentData).placedIndex = indexOf(child);
    }
  }

  // The live keyed tiles that are still in the order [ledger] placed them in,
  // if items that came or went have changed their indices; [_held] is then the
  // first visible one. Null when there is nothing to hold still: no index
  // changed, the view is at the start, or the list was sorted anew.
  List<RenderBox>? _keptTiles(MosaicLedger ledger) {
    final scrollOffset = constraints.scrollOffset;
    if (scrollOffset <= 0.0) {
      return null;
    }
    var moved = false;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final placed = _placedIndexOf(child);
      moved = moved || (placed != null && placed != indexOf(child));
    }
    if (!moved) {
      return null;
    }
    // The longest run of tiles in their old order. A tile that moved on its
    // own, to the top or the end of the list, is not in it, so the view does
    // not follow that tile. [ends] has the last tile of the best run of each
    // length, [before] the tile that precedes each one in its run.
    final ends = <RenderBox>[];
    final before = <RenderBox, RenderBox>{};
    var tiles = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final placed = _placedIndexOf(child);
      if (placed == null ||
          placed >= ledger.committedCount ||
          !(child as RenderMosaicCell).keyed) {
        continue;
      }
      tiles += 1;
      var length = ends.length;
      while (length > 0 && _placedIndexOf(ends[length - 1])! > placed) {
        length -= 1;
      }
      if (length > 0) {
        before[child] = ends[length - 1];
      }
      if (length == ends.length) {
        ends.add(child);
      } else {
        ends[length] = child;
      }
    }
    if (ends.length * 2 <= tiles) {
      return null;
    }
    final kept = <RenderBox>[];
    for (RenderBox? tile = ends.last; tile != null; tile = before[tile]) {
      kept.add(tile);
    }
    for (final tile in kept.reversed) {
      final placed = _placedIndexOf(tile)!;
      final offset = ledger.slotOffset(placed);
      if (offset < _viewEnd &&
          offset + ledger.slotExtent(placed) > scrollOffset) {
        _held = tile;
        return kept.reversed.toList();
      }
    }
    return null;
  }

  // Places the items [previous] had measured into [ledger] from the extents it
  // recorded, without building them again: measuring a deep list anew would
  // freeze the frame in which the column count changed. A new row gap or
  // layout keeps every extent exact. New column widths make them those of the
  // old width until each tile is measured again, as it comes into view —
  // [_place] notices the difference, and the anchor keeps the view still. The
  // same goes for a [previous] left by an earlier grid.
  //
  // With [kept] tiles, items came or went: each item takes the extent recorded
  // for the old index the nearest kept tile points to, and one that had none
  // takes the average until it is measured, in the same way.
  void _replay(
    MosaicLedger previous,
    MosaicLedger ledger,
    List<RenderBox>? kept,
  ) {
    final measured = previous.measuredCount;
    var shift = 0;
    var average = 0.0;
    var next = 0;
    if (kept != null) {
      shift = indexOf(kept.first) - _placedIndexOf(kept.first)!;
      for (var i = 0; i < measured; i++) {
        average += previous.naturalExtent(i) / measured;
      }
    }
    for (var i = 0; i < _count; i++) {
      if (kept != null && next < kept.length && indexOf(kept[next]) == i) {
        shift = i - _placedIndexOf(kept[next])!;
        next += 1;
      }
      final old = i - shift;
      if (old >= measured && next >= (kept?.length ?? 0)) {
        break;
      }
      ledger.add(
        _spanOf(i),
        old < 0 || old >= measured ? average : previous.naturalExtent(old),
      );
    }
  }

  // Places the items after the ones just measured again from the extents they
  // had before a tile ahead of them changed, without building them.
  void _restore(MosaicLedger ledger, List<double>? recorded, int from) {
    if (recorded == null || ledger.measuredCount < from) {
      return;
    }
    final end = math.min(from + recorded.length, _count);
    for (var i = ledger.measuredCount; i < end; i++) {
      ledger.add(_spanOf(i), recorded[i - from]);
    }
    if (ledger.measuredCount >= _count) {
      ledger.close();
    }
  }

  // Extrapolates the extent of the whole grid from the items placed so far.
  double _estimateExtent(MosaicLedger ledger) {
    final committed = ledger.committedCount;
    if (committed == 0) {
      return 0.0;
    }
    final perItem = (ledger.contentExtent + _rowGap) / committed;
    return ledger.contentExtent + perItem * (_count - committed);
  }

  /// Measures items in index order until item [mustCommit] is committed and —
  /// within the per-layout budget — the ledger covers `[start, end]` and up to
  /// [budgetedEnd], and item [budgetedTarget] is committed. Whatever the budget
  /// leaves out is measured on the next frames.
  void _fill(
    MosaicLedger ledger,
    double start,
    double end, {
    int mustCommit = -1,
    int budgetedTarget = -1,
    double budgetedEnd = double.negativeInfinity,
  }) {
    var overshoot = 0;
    var sliding = false;
    if (ledger.measuredCount < _count) {
      ledger.narrowestSpanAhead = _narrowestSpanAhead(ledger);
      // A row closed early for the next item takes it after all if that item
      // got narrower, even when the band needs nothing more.
      ledger.prepare(_spanOf(ledger.measuredCount));
    }

    // Needed in this frame whatever it costs: one placed item to estimate the
    // extent from, the anchor that keeps the view still, and everything when
    // the band is unbounded — a shrink-wrapped viewport in an unbounded
    // parent sizes itself to the extent, so an estimate would show.
    bool needsNow() =>
        end == double.infinity ||
        ledger.committedCount == 0 ||
        ledger.committedCount <= mustCommit;
    bool needsBand() => ledger.coveredUntil < math.max(end, budgetedEnd);
    bool needsTarget() => ledger.committedCount <= budgetedTarget;
    bool needsMore() => needsNow() || needsBand() || needsTarget();

    while (needsMore()) {
      final index = ledger.measuredCount;
      if (index >= _count) {
        break;
      }
      if (!needsNow() && _overBudget) {
        _measureDeferred = true;
        break;
      }
      final span = ledger.clampSpan(_spanOf(index));
      ledger.prepare(span);
      if (!needsMore()) {
        // Closing the open row was all that was missing.
        break;
      }
      final natural = _measure(ledger, index, span, start, end);
      if (natural == null) {
        _count = index;
        break;
      }
      ledger.add(span, natural);
      _measuredThisLayout += 1;

      _releaseLeading(ledger, start);
      if (_measuredStart(ledger, index) >= end) {
        overshoot += 1;
        if (sliding || overshoot > _maxOvershoot) {
          // Far past the band, on the way to a located item: stop keeping
          // children alive, measure each one and let it go.
          sliding = true;
          _dropChildren(ledger, start, end);
        }
      } else {
        overshoot = 0;
      }
    }
    if (ledger.measuredCount >= _count) {
      ledger.close();
    }
  }

  // The narrowest span among the items not measured yet. Only masonry with
  // spans asks: it scans the spans from the next item to the end of the list,
  // stopping at the first item one column wide.
  int _narrowestSpanAhead(MosaicLedger ledger) {
    if (_columnSpan == null || ledger is! MasonryLedger) {
      return 1;
    }
    final from = ledger.measuredCount;
    if (from < _aheadFrom || from > _aheadLast) {
      _aheadFrom = from;
      _aheadSpan = ledger.columnCount;
      for (var i = from; i < _count; i++) {
        final span = ledger.clampSpan(_spanOf(i));
        if (span <= _aheadSpan) {
          _aheadSpan = span;
          _aheadLast = i;
          if (span == 1) {
            break;
          }
        }
      }
    }
    return _aheadSpan;
  }

  // Where a measured item starts: its slot if committed, else the open row.
  double _measuredStart(MosaicLedger ledger, int index) =>
      index < ledger.committedCount
      ? ledger.slotOffset(index)
      : ledger.coveredUntil;

  // Drops every live child, parking the ones in `[start, end]` — on screen or
  // in the cache, so [_place] takes them back — instead of destroying them.
  void _dropChildren(MosaicLedger ledger, double start, double end) {
    final window = ledger.window(start, end);
    if (window != null) {
      final (first, last) = window;
      for (var child = firstChild; child != null; child = childAfter(child)) {
        final index = indexOf(child);
        final parentData = child.parentData! as MosaicParentData;
        if (index >= first && index <= last && !parentData.keepAlive) {
          parentData.keepAlive = true;
          _parked.add(child);
        }
      }
    }
    collectGarbage(childCount, 0);
  }

  // Gives the parked children back their own keep-alive, false, and releases
  // the ones [_place] did not take back.
  void _unpark() {
    if (_parked.isEmpty) {
      return;
    }
    for (final child in _parked) {
      (child.parentData! as MosaicParentData).keepAlive = false;
    }
    _parked.clear();
    collectGarbage(0, 0);
  }

  // Drops children at the head of the list that end before [start]: no window
  // at this scroll offset needs them.
  void _releaseLeading(MosaicLedger ledger, double start) {
    var leading = 0;
    var child = firstChild;
    while (child != null && child != lastChild) {
      final index = indexOf(child);
      if (index >= ledger.committedCount ||
          ledger.slotOffset(index) + ledger.slotExtent(index) >= start) {
        break;
      }
      leading += 1;
      child = childAfter(child);
    }
    if (leading > 0) {
      collectGarbage(leading, 0);
    }
  }

  RenderBox? _childAt(int index) {
    var child = firstChild;
    while (child != null && indexOf(child) < index) {
      child = childAfter(child);
    }
    return child != null && indexOf(child) == index ? child : null;
  }

  /// Lays out item [index] with a free main axis and returns its natural
  /// extent, creating the child if needed. Returns null if there is no such
  /// item. `[start, end]` is the band the layout fills.
  double? _measure(
    MosaicLedger ledger,
    int index,
    int span,
    double start,
    double end,
  ) {
    final childConstraints = _cellConstraints(span);
    var child = _childAt(index);
    if (child != null) {
      child.layout(childConstraints, parentUsesSize: true);
    } else if (lastChild != null &&
        index > indexOf(lastChild!) &&
        index - indexOf(lastChild!) <= _maxOvershoot) {
      // Right after the live children, or a few measured items past them that
      // an earlier window dropped: build the ones in between.
      do {
        final next = indexOf(lastChild!) + 1;
        child = insertAndLayoutChild(
          next == index
              ? childConstraints
              : _cellConstraints(ledger.spanOf(next)),
          after: lastChild,
          parentUsesSize: true,
        );
      } while (child != null && indexOf(child) < index);
    } else if (firstChild != null &&
        index < indexOf(firstChild!) &&
        indexOf(firstChild!) - index <= _maxOvershoot &&
        indexOf(firstChild!) < _count) {
      // Just before them: a rows truncate reaches back to the row above.
      do {
        child = insertAndLayoutLeadingChild(
          childConstraints,
          parentUsesSize: true,
        );
      } while (child != null && indexOf(child) > index);
    } else {
      // Far from the live children: start a fresh run at [index].
      if (firstChild != null) {
        _dropChildren(ledger, start, end);
      }
      if (addInitialChild(index: index)) {
        child = firstChild!..layout(childConstraints, parentUsesSize: true);
      }
    }
    return child == null ? null : _naturalOf(child);
  }

  /// Makes the live children exactly the committed items that meet
  /// `[start, end]`, lays each out in its slot and positions it.
  ///
  /// Returns the first index whose natural extent or span no longer matches
  /// the ledger, or null if everything matched, and whether any such item
  /// reaches into the view.
  (int?, bool) _place(MosaicLedger ledger, double start, double end) {
    // Called on every layout, even with no child to drop: it is also what
    // releases the children that no longer ask to be kept alive.
    final window = ledger.window(start, end);
    if (window == null) {
      collectGarbage(childCount, 0);
      return (null, false);
    }
    final (first, last) = window;

    collectGarbage(
      calculateLeadingGarbage(firstIndex: first),
      calculateTrailingGarbage(lastIndex: last),
    );
    if (firstChild == null && !addInitialChild(index: first)) {
      // The list is shorter than the ledger thought.
      _count = first;
      ledger.truncate(first);
      return (first, true);
    }
    while (indexOf(firstChild!) > first) {
      final index = indexOf(firstChild!) - 1;
      final inserted = insertAndLayoutLeadingChild(
        _placedConstraints(ledger, index),
        parentUsesSize: true,
      );
      if (inserted == null) {
        break;
      }
    }

    int? changed;
    var changedInView = false;
    var child = firstChild!;
    var index = indexOf(child);
    while (true) {
      child.layout(_placedConstraints(ledger, index), parentUsesSize: true);
      if (_position(ledger, child, index)) {
        changed ??= index;
        changedInView =
            changedInView ||
            ledger.slotOffset(index) + ledger.slotExtent(index) >
                constraints.scrollOffset;
      }
      if (index >= last) {
        break;
      }
      var next = childAfter(child);
      if (next == null || indexOf(next) != index + 1) {
        next = insertAndLayoutChild(
          _placedConstraints(ledger, index + 1),
          after: child,
          parentUsesSize: true,
        );
        if (next == null) {
          _count = index + 1;
          ledger.truncate(_count);
          return (changed ?? _count, true);
        }
      }
      child = next;
      index += 1;
    }
    return (changed, changedInView);
  }

  /// Positions [child] in the slot of item [index]. Returns whether the child
  /// no longer matches what the ledger recorded for it.
  bool _position(MosaicLedger ledger, RenderBox child, int index) {
    final parentData = child.parentData! as MosaicParentData;
    final slotExtent = ledger.slotExtent(index);
    final spare = math.max(0.0, slotExtent - paintExtentOf(child));
    parentData.layoutOffset = ledger.slotOffset(index) + spare * _fitFactor;
    parentData.crossAxisOffset = _crossOffsetOf(
      ledger.columnOf(index),
      ledger.spanOf(index),
    );
    return (_naturalOf(child) - ledger.naturalExtent(index)).abs() >
            precisionErrorTolerance ||
        ledger.clampSpan(_spanOf(index)) != ledger.spanOf(index);
  }

  // The first live item still visible at the leading edge of the viewport, or
  // the end of the grid when all of it is above that edge: a tile there that
  // changes size must not move the slivers after the grid. [_held] goes first.
  _Anchor? _findAnchor(MosaicLedger ledger) {
    final scrollOffset = constraints.scrollOffset;
    if (scrollOffset <= 0.0) {
      return null;
    }
    _Anchor? first;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final index = indexOf(child);
      if (index >= ledger.committedCount) {
        continue;
      }
      final offset = ledger.slotOffset(index);
      if (offset + ledger.slotExtent(index) > scrollOffset) {
        first ??= _Anchor(index, offset);
        if (_held == null) {
          return first;
        }
        if (child == _held && offset < _viewEnd) {
          return _Anchor(index, _drawnOffset(ledger, index), held: true);
        }
      }
    }
    if (first != null) {
      return first;
    }
    if (ledger.committedCount >= _count) {
      return _Anchor(_count - 1, ledger.contentExtent, atEnd: true);
    }
    return null;
  }

  // Where the tile itself starts: [MosaicRowFit] may put it lower in its slot.
  double _drawnOffset(MosaicLedger ledger, int index) =>
      ledger.slotOffset(index) +
      (ledger.slotExtent(index) - ledger.naturalExtent(index)) * _fitFactor;

  // How far to scroll so that [anchor] ends up where it was on screen.
  double? _anchorCorrection(MosaicLedger ledger, _Anchor anchor) {
    if (anchor.index >= ledger.committedCount) {
      return null;
    }
    final now = anchor.atEnd
        ? ledger.contentExtent
        : anchor.held
        ? _drawnOffset(ledger, anchor.index)
        : ledger.slotOffset(anchor.index);
    final delta = now - anchor.offset;
    if (delta.abs() <= precisionErrorTolerance) {
      return null;
    }
    return math.max(delta, -constraints.scrollOffset);
  }

  void _settleLocate(MosaicLedger ledger) {
    final target = _locateIndex;
    if (target == null) {
      return;
    }
    if (target >= _count) {
      _finishLocate(null);
      return;
    }
    if (target < ledger.committedCount) {
      _finishLocate(
        MosaicItemLocation(
          index: target,
          offset: ledger.slotOffset(target),
          extent: ledger.slotExtent(target),
        ),
      );
      return;
    }
    // Still on the way there: carry on next frame.
    _continueNextFrame();
  }

  // Lays out again after this frame, to carry on measuring.
  void _continueNextFrame() {
    if (_relayoutScheduled) {
      return;
    }
    _relayoutScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _relayoutScheduled = false;
      if (attached) {
        markNeedsLayout();
      }
    });
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<MosaicColumns>('columns', _columns))
      ..add(DiagnosticsProperty<MosaicLayout>('layout', _layout))
      ..add(DoubleProperty('columnGap', _columnGap))
      ..add(DoubleProperty('rowGap', _rowGap))
      ..add(IntProperty('itemCount', _itemCount))
      ..add(IntProperty('placed', _ledger?.committedCount));
  }
}

class _Anchor {
  const _Anchor(
    this.index,
    this.offset, {
    this.atEnd = false,
    this.held = false,
  });

  final int index;

  // Where the item's slot starts, or the tile itself if [held], or where the
  // grid ends if [atEnd].
  final double offset;
  final bool atEnd;
  final bool held;
}
