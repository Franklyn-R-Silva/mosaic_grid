import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../mosaic_columns.dart';
import '../mosaic_layout.dart';
import '../rendering/mosaic_cell.dart';
import '../rendering/mosaic_ledger.dart';
import '../rendering/render_sliver_mosaic.dart';

/// A sliver that lays its children out as a mosaic grid, building them lazily
/// as they scroll into view.
///
/// Tiles either line up in rows ([MosaicLayout.rows], the default), each row as
/// tall as its tallest tile, or drop into the shortest column
/// ([MosaicLayout.masonry]). In both, a tile can span several columns through
/// [columnSpan].
///
/// Tiles are sized by their content: the grid gives each one its column width
/// and lets it choose its own height. There is no aspect ratio to tune and
/// nothing to cut off when a tile grows.
///
/// {@tool snippet}
///
/// A catalog under a large app bar, inside a padded sliver.
///
/// ```dart
/// CustomScrollView(
///   slivers: [
///     const SliverAppBar.large(title: Text('Catalog')),
///     SliverPadding(
///       padding: const EdgeInsets.all(16),
///       sliver: SliverMosaicGrid.builder(
///         columns: const MosaicColumns.minExtent(180),
///         columnGap: 12,
///         rowGap: 12,
///         itemCount: products.length,
///         itemBuilder: (context, i) => ProductCard(products[i]),
///       ),
///     ),
///   ],
/// )
/// ```
/// {@end-tool}
///
/// Under a [PageStorageKey], a grid that is removed and comes back keeps the
/// sizes it had measured, next to the scroll offset its scroll view keeps.
///
/// Use it inside a [CustomScrollView]. For a ready-made scroll view with a
/// header, a footer and end-of-list loading, see `MosaicGrid`.
class SliverMosaicGrid extends StatefulWidget {
  /// Creates a mosaic grid from an explicit list of [children].
  ///
  /// Every child is kept in memory, even while off screen; use
  /// [SliverMosaicGrid.builder] for long or paged lists.
  SliverMosaicGrid({
    super.key,
    required List<Widget> children,
    this.columns = const MosaicColumns.count(2),
    this.layout = const MosaicLayout.rows(),
    this.columnGap = 0.0,
    this.rowGap = 0.0,
    this.columnSpan,
    this.controller,
    this.addAutomaticKeepAlives = true,
    this.addRepaintBoundaries = true,
    this.addSemanticIndexes = true,
  }) : assert(columnGap >= 0),
       assert(rowGap >= 0),
       itemCount = children.length,
       itemBuilder = ((BuildContext context, int index) => children[index]),
       findItemIndexCallback = ((Key key) {
         final index = children.indexWhere((Widget child) => child.key == key);
         return index < 0 ? null : index;
       });

  /// Creates a mosaic grid that builds its tiles on demand.
  ///
  /// [itemBuilder] is called only for the items near the viewport, with
  /// indices from 0 to [itemCount] - 1.
  const SliverMosaicGrid.builder({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.columns = const MosaicColumns.count(2),
    this.layout = const MosaicLayout.rows(),
    this.columnGap = 0.0,
    this.rowGap = 0.0,
    this.columnSpan,
    this.controller,
    this.findItemIndexCallback,
    this.addAutomaticKeepAlives = true,
    this.addRepaintBoundaries = true,
    this.addSemanticIndexes = true,
  }) : assert(itemCount >= 0),
       assert(columnGap >= 0),
       assert(rowGap >= 0);

  /// The number of items in the grid.
  final int itemCount;

  /// Builds the tile for an item.
  final IndexedWidgetBuilder itemBuilder;

  /// How many columns the grid has. Defaults to two.
  final MosaicColumns columns;

  /// How tiles are arranged along the main axis. Defaults to aligned rows.
  final MosaicLayout layout;

  /// The gap between neighbouring columns.
  final double columnGap;

  /// The gap between tiles along the main axis.
  final double rowGap;

  /// How many columns each item spans. Null means one column each.
  ///
  /// Called with item indices only, before the tile is built — decide the
  /// span from your data (`(i) => products[i].featured ? 2 : 1`).
  final MosaicSpanCallback? columnSpan;

  /// Scrolls the grid to a given item. See [MosaicController].
  final MosaicController? controller;

  /// Finds the current index of the tile whose widget has [Key] `key`, so the
  /// tile keeps its state when the items are reordered.
  ///
  /// It also keeps the view still: when items are inserted or removed above
  /// it, the first visible tile with a key that is still in the list stays
  /// where it is. Only its place along the scroll axis is kept: it may land in
  /// another column, and the tiles around it may move. At the start of the
  /// grid nothing is held, so new items at the top show up. Nor is it when the
  /// visible tiles are sorted anew. The default constructor finds the
  /// children's keys itself and does the same.
  final ChildIndexGetter? findItemIndexCallback;

  /// Whether to wrap each tile in an [AutomaticKeepAlive].
  final bool addAutomaticKeepAlives;

  /// Whether to wrap each tile in a [RepaintBoundary].
  final bool addRepaintBoundaries;

  /// Whether to wrap each tile in an [IndexedSemantics].
  final bool addSemanticIndexes;

  @override
  State<SliverMosaicGrid> createState() => _SliverMosaicGridState();
}

class _SliverMosaicGridState extends State<SliverMosaicGrid> {
  // Bumped by every reveal, so an older one still in flight stops instead of
  // undoing the newer one.
  int _revealGeneration = 0;

  // Where the grid leaves its measurements when it is removed, and what its
  // items were loaded for. As of the last build: in [deactivate], the tree
  // above may be out of reach.
  PageStorageBucket? _storage;
  Object? _storageId;
  Object? _listKey;

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(this);
  }

  @override
  void didUpdateWidget(SliverMosaicGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    super.dispose();
  }

  @override
  void deactivate() {
    final id = _storageId;
    if (id != null) {
      _storage?.writeState(context, (
        _listKey,
        _renderSliver?.record,
      ), identifier: id);
    }
    super.deactivate();
  }

  // Finds the [PageStorageKey]s above the grid, as its scroll view does to
  // store the offset; without one, nothing is stored. Scroll views count too,
  // so a grid inside a tile does not take the place of the one around it, and
  // so does the grid's place among the slivers of its own scroll view, up to
  // the first key: what has one may move.
  void _findStorage() {
    _listKey = null;
    Object id = RenderSliverMosaic;
    var keyed = false;
    var amongSlivers = true;
    bool visit(Element element) {
      final widget = element.widget;
      final slot = element.slot;
      if (amongSlivers && widget is MosaicListKey) {
        // The only grid of a MosaicGrid: a header that comes or goes before
        // it makes no difference.
        _listKey = widget.value;
        id = RenderSliverMosaic;
        amongSlivers = false;
      }
      final key = widget.key;
      if (key is PageStorageKey) {
        id = (id, key);
        keyed = true;
        amongSlivers = false;
      }
      if (widget is Scrollable) {
        id = (id, Scrollable);
        amongSlivers = false;
      } else if (amongSlivers && slot is IndexedSlot) {
        id = (id, slot.index);
      }
      return widget is! PageStorage;
    }

    if (visit(context as Element)) {
      context.visitAncestorElements(visit);
    }
    _storage = PageStorage.maybeOf(context);
    _storageId = keyed ? id : null;
  }

  // What an earlier grid left there, unless it was over another list.
  MosaicLedger? _readStorage() {
    final id = _storageId;
    final stored = id == null
        ? null
        : _storage?.readState(context, identifier: id) as Object?;
    return switch (stored) {
      (final Object? listKey, final MosaicLedger ledger)
          when listKey == _listKey =>
        ledger,
      _ => null,
    };
  }

  RenderSliverMosaic? get _renderSliver {
    final renderObject = context.findRenderObject();
    return renderObject is RenderSliverMosaic ? renderObject : null;
  }

  Future<void> _reveal(
    int index, {
    required double alignment,
    Duration? duration,
    Curve curve = Curves.easeInOut,
  }) async {
    final generation = ++_revealGeneration;
    if (index >= widget.itemCount && index >= 0) {
      // The item may come with a rebuild still to come, as in "add an item
      // and scroll to it": check once that rebuild has run.
      await SchedulerBinding.instance.endOfFrame;
      if (!mounted || generation != _revealGeneration) {
        return;
      }
    }
    RangeError.checkValueInInterval(index, 0, widget.itemCount - 1, 'index');
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable == null) {
      return;
    }
    // A scroll that starts from here on is newer than this call and wins; one
    // already under way is replaced. Listened to, not read at the end: a wheel
    // notch is over at once.
    var interrupted = false;
    final scrolling = scrollable.position.isScrollingNotifier;
    void onScrolling() => interrupted = interrupted || scrolling.value;
    scrolling.addListener(onScrolling);
    try {
      // The first move may land on an estimate — the grid only knows exact
      // positions for what it has measured — so check again once the viewport
      // has laid out there, and correct.
      for (var attempt = 0; attempt < 6; attempt++) {
        if (!mounted || generation != _revealGeneration) {
          return;
        }
        final renderSliver = _renderSliver;
        if (renderSliver == null) {
          return;
        }
        final location = await renderSliver.locate(index);
        if (location == null ||
            !mounted ||
            generation != _revealGeneration ||
            interrupted) {
          return;
        }
        final position = scrollable.position;
        // The viewport accounts for pinned slivers before the grid and for a
        // grid that grows towards the start (placed before the center sliver).
        final target = RenderAbstractViewport.of(renderSliver)
            .getOffsetToReveal(
              renderSliver,
              alignment,
              rect: _slotRect(renderSliver, location),
            )
            .offset
            .clamp(position.minScrollExtent, position.maxScrollExtent);
        if ((target - position.pixels).abs() < 0.5) {
          return;
        }
        if (duration != null && duration > Duration.zero && attempt == 0) {
          final animation = position.animateTo(
            target,
            duration: duration,
            curve: curve,
          );
          interrupted = false; // that was the start of this animation
          await animation;
          if (!mounted || generation != _revealGeneration || interrupted) {
            return;
          }
          if ((position.pixels - target).abs() >= 0.5 && !position.atEdge) {
            // Stopped short of the target, away from the edges: a touch or a
            // wheel interrupted it. Do not pull the view back.
            return;
          }
        } else {
          position.jumpTo(target);
        }
        await SchedulerBinding.instance.endOfFrame;
      }
    } finally {
      scrolling.removeListener(onScrolling);
    }
  }

  // The item's slot as the rect getOffsetToReveal reads for a sliver: along
  // the sliver's own direction, which its growth direction may flip.
  static Rect _slotRect(RenderSliver sliver, MosaicItemLocation location) {
    final constraints = sliver.constraints;
    final flipped = axisDirectionIsReversed(
      applyGrowthDirectionToAxisDirection(
        constraints.axisDirection,
        constraints.growthDirection,
      ),
    );
    final lead = flipped
        ? sliver.geometry!.scrollExtent - location.offset - location.extent
        : location.offset;
    final cross = constraints.crossAxisExtent;
    return switch (constraints.axis) {
      Axis.vertical => Rect.fromLTWH(0, lead, cross, location.extent),
      Axis.horizontal => Rect.fromLTWH(lead, 0, location.extent, cross),
    };
  }

  Widget _buildCell(BuildContext context, int index) {
    Widget child;
    try {
      child = widget.itemBuilder(context, index);
    } catch (exception, stack) {
      // Report it here, as the delegate would: its own ErrorWidget would not
      // be a MosaicCell, and that breaks the layout of the whole grid.
      final details = FlutterErrorDetails(
        exception: exception,
        stack: stack,
        library: 'mosaic_grid',
        context: ErrorDescription('building item $index'),
      );
      FlutterError.reportError(details);
      child = ErrorWidget.builder(details);
    }
    final key = child.key;
    if (widget.addRepaintBoundaries) {
      child = RepaintBoundary(child: child);
    }
    if (widget.addSemanticIndexes) {
      child = IndexedSemantics(index: index, child: child);
    }
    return MosaicCell(
      key: key == null ? null : _MosaicCellKey(key),
      child: child,
    );
  }

  int? _findIndex(Key key) {
    final find = widget.findItemIndexCallback;
    if (find == null || key is! _MosaicCellKey) {
      return null;
    }
    return find(key.value);
  }

  @override
  Widget build(BuildContext context) {
    _findStorage();
    return _SliverMosaic(
      delegate: SliverChildBuilderDelegate(
        _buildCell,
        childCount: widget.itemCount,
        findChildIndexCallback: widget.findItemIndexCallback == null
            ? null
            : _findIndex,
        addAutomaticKeepAlives: widget.addAutomaticKeepAlives,
        // Both are added inside the cell, so the cell stays the sliver's
        // direct child.
        addRepaintBoundaries: false,
        addSemanticIndexes: false,
      ),
      columns: widget.columns,
      layout: widget.layout,
      columnGap: widget.columnGap,
      rowGap: widget.rowGap,
      itemCount: widget.itemCount,
      columnSpan: widget.columnSpan,
      restored: _readStorage(),
    );
  }
}

/// Scrolls a mosaic grid to one of its items.
///
/// Give it to a `SliverMosaicGrid` or `MosaicGrid`, then call [jumpToIndex] or
/// [animateToIndex]. The grid measures every item up to the target first, so
/// the item lands exactly where asked even if it was never on screen.
///
/// {@tool snippet}
///
/// ```dart
/// final mosaic = MosaicController();
///
/// MosaicGrid.builder(
///   controller: mosaic,
///   itemCount: products.length,
///   itemBuilder: (context, i) => ProductCard(products[i]),
/// );
///
/// // Later, from a button or a search result:
/// await mosaic.animateToIndex(
///   120,
///   duration: const Duration(milliseconds: 600),
///   alignment: 0.5, // centred in the viewport
/// );
/// ```
/// {@end-tool}
///
/// A controller drives one grid at a time. While a grid is being replaced by
/// another one with the same controller — a new key, an [AnimatedSwitcher] —
/// both use it for a moment, and it drives the newer one.
///
/// A scroll of the user's own, while the grid measures its way to the target,
/// during an [animateToIndex] or between the corrections that follow a jump,
/// stops the controller from moving the grid any further. A drag or fling that
/// began before the call is stopped instead, as [ScrollController.jumpTo] does.
///
/// The controller scrolls the grid's own scroll view, the nearest one above
/// it. A shrink-wrapped grid inside another scroll view cannot scroll by
/// itself, so there the controller does not move anything; scroll the outer
/// view instead.
class MosaicController {
  /// Creates a controller to give to a `SliverMosaicGrid` or `MosaicGrid`.
  MosaicController();

  // The grids using this controller, oldest first.
  final List<_SliverMosaicGridState> _states = <_SliverMosaicGridState>[];

  _SliverMosaicGridState? get _state => _states.isEmpty ? null : _states.last;

  /// Whether a grid is currently using this controller.
  bool get isAttached => _states.isNotEmpty;

  void _attach(_SliverMosaicGridState state) {
    _states
      ..remove(state)
      ..add(state);
  }

  void _detach(_SliverMosaicGridState state) {
    _states.remove(state);
  }

  /// Scrolls, without animation, so item [index] is on screen.
  ///
  /// [alignment] places the item in the viewport: 0 at the leading edge, 1 at
  /// the trailing edge, 0.5 in the middle. Near the ends of the grid the
  /// scroll stops at the edge instead.
  ///
  /// Completes once the item is in place, or immediately when no grid is
  /// attached. Completes with a [RangeError] when [index] is not an item of
  /// the grid — including any index while the grid is empty.
  Future<void> jumpToIndex(int index, {double alignment = 0.0}) {
    final state = _state;
    if (state == null) {
      return Future<void>.value();
    }
    return state._reveal(index, alignment: alignment);
  }

  /// Animates the grid so item [index] is on screen. See [jumpToIndex] for
  /// [alignment] and for an [index] outside the grid.
  ///
  /// If the target was far past anything the grid had measured, the first
  /// animation may stop short of an estimate and finish with a small jump.
  Future<void> animateToIndex(
    int index, {
    required Duration duration,
    Curve curve = Curves.easeInOut,
    double alignment = 0.0,
  }) {
    final state = _state;
    if (state == null) {
      return Future<void>.value();
    }
    return state._reveal(
      index,
      alignment: alignment,
      duration: duration,
      curve: curve,
    );
  }
}

class _MosaicCellKey extends ValueKey<Key> {
  const _MosaicCellKey(super.value);
}

class _SliverMosaic extends SliverMultiBoxAdaptorWidget {
  const _SliverMosaic({
    required super.delegate,
    required this.columns,
    required this.layout,
    required this.columnGap,
    required this.rowGap,
    required this.itemCount,
    required this.columnSpan,
    required this.restored,
  });

  final MosaicColumns columns;
  final MosaicLayout layout;
  final double columnGap;
  final double rowGap;
  final int itemCount;
  final MosaicSpanCallback? columnSpan;

  // Only for a new render object: one with a layout has its own record.
  final MosaicLedger? restored;

  @override
  RenderSliverMosaic createRenderObject(BuildContext context) {
    final element = context as SliverMultiBoxAdaptorElement;
    return RenderSliverMosaic(
      childManager: element,
      columns: columns,
      mosaicLayout: layout,
      columnGap: columnGap,
      rowGap: rowGap,
      itemCount: itemCount,
      columnSpan: columnSpan,
      restored: restored,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverMosaic renderObject,
  ) {
    renderObject
      ..columns = columns
      ..mosaicLayout = layout
      ..columnGap = columnGap
      ..rowGap = rowGap
      ..itemCount = itemCount
      ..columnSpan = columnSpan;
  }
}

/// Tells the grid of a `MosaicGrid` what its items were loaded for.
class MosaicListKey extends StatelessWidget {
  /// Creates a list key for the grid in [child].
  const MosaicListKey({super.key, required this.value, required this.child});

  /// The `endReachedKey` of the `MosaicGrid`.
  final Object? value;

  /// The grid.
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Wraps each tile of a mosaic grid in a [RenderMosaicCell].
class MosaicCell extends SingleChildRenderObjectWidget {
  /// Creates a cell around [child].
  const MosaicCell({super.key, super.child});

  @override
  RenderMosaicCell createRenderObject(BuildContext context) =>
      RenderMosaicCell(keyed: key != null);
}
