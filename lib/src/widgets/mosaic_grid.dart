import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../mosaic_columns.dart';
import '../mosaic_layout.dart';
import '../rendering/render_sliver_mosaic.dart';
import 'sliver_mosaic_grid.dart';

/// A scrollable mosaic grid: tiles sized by their content, in aligned rows or
/// masonry columns, with optional multi-column tiles.
///
/// Around the grid it adds what a paged list usually needs:
///
/// * a [header] and a [footer], full width, scrolling with the tiles — the
///   footer is the natural home for a "loading more" or "try again" row;
/// * [onEndReached], called when the view comes within [endReachedThreshold]
///   of the end — once per approach, not on every frame;
/// * a [controller] to jump or animate to any item by index.
///
/// {@tool snippet}
///
/// A product showcase: at least 380 pixels per card, at most three columns,
/// each row as tall as its tallest card, featured products two columns wide.
///
/// ```dart
/// MosaicGrid.builder(
///   columns: const MosaicColumns.minExtent(380, maxCount: 3),
///   columnGap: 8,
///   rowGap: 8,
///   itemCount: products.length,
///   columnSpan: (i) => products[i].featured ? 2 : 1,
///   itemBuilder: (context, i) => ProductCard(products[i]),
///   footer: hasMore ? const LoadingRow() : null,
///   onEndReached: loadNextPage,
/// )
/// ```
/// {@end-tool}
///
/// For a grid mixed with other slivers, use [SliverMosaicGrid] in a
/// [CustomScrollView] instead.
class MosaicGrid extends StatefulWidget {
  /// Creates a mosaic grid from an explicit list of [children].
  ///
  /// Every child is kept in memory, even while off screen; use
  /// [MosaicGrid.builder] for long or paged lists.
  MosaicGrid({
    super.key,
    required List<Widget> children,
    this.columns = const MosaicColumns.count(2),
    this.layout = const MosaicLayout.rows(),
    this.columnGap = 0.0,
    this.rowGap = 0.0,
    this.columnSpan,
    this.header,
    this.footer,
    this.onEndReached,
    this.endReachedThreshold = 400.0,
    this.endReachedKey,
    this.controller,
    this.scrollController,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.primary,
    this.physics,
    this.shrinkWrap = false,
    this.cacheExtent,
    this.padding,
    this.addAutomaticKeepAlives = true,
    this.addRepaintBoundaries = true,
    this.addSemanticIndexes = true,
    this.semanticChildCount,
    this.keyboardDismissBehavior,
    this.dragStartBehavior = DragStartBehavior.start,
    this.restorationId,
    this.clipBehavior = Clip.hardEdge,
    this.hitTestBehavior = HitTestBehavior.opaque,
  }) : assert(columnGap >= 0),
       assert(rowGap >= 0),
       assert(endReachedThreshold >= 0),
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
  const MosaicGrid.builder({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.columns = const MosaicColumns.count(2),
    this.layout = const MosaicLayout.rows(),
    this.columnGap = 0.0,
    this.rowGap = 0.0,
    this.columnSpan,
    this.header,
    this.footer,
    this.onEndReached,
    this.endReachedThreshold = 400.0,
    this.endReachedKey,
    this.controller,
    this.findItemIndexCallback,
    this.scrollController,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.primary,
    this.physics,
    this.shrinkWrap = false,
    this.cacheExtent,
    this.padding,
    this.addAutomaticKeepAlives = true,
    this.addRepaintBoundaries = true,
    this.addSemanticIndexes = true,
    this.semanticChildCount,
    this.keyboardDismissBehavior,
    this.dragStartBehavior = DragStartBehavior.start,
    this.restorationId,
    this.clipBehavior = Clip.hardEdge,
    this.hitTestBehavior = HitTestBehavior.opaque,
  }) : assert(itemCount >= 0),
       assert(columnGap >= 0),
       assert(rowGap >= 0),
       assert(endReachedThreshold >= 0);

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
  final MosaicSpanCallback? columnSpan;

  /// A full-width widget before the tiles, scrolling with them.
  final Widget? header;

  /// A full-width widget after the tiles, scrolling with them.
  final Widget? footer;

  /// Called when the view comes within [endReachedThreshold] of the end.
  ///
  /// That covers scrolling there, a first page too short to fill the view, a
  /// new page that still does not fill it, and the callback being set while
  /// the view already sits near the end.
  ///
  /// It does not repeat while the view stays near the end with the same
  /// [itemCount], so a page that is loading — or that failed — is not asked
  /// for again on every frame. It fires again once [itemCount] changes, once
  /// the view scrolls away from the end and comes back, or once
  /// [endReachedKey] changes. It never fires while the grid is empty — the
  /// first page is the app's to load.
  ///
  /// Do not combine it with [shrinkWrap] inside another scroll view: such a
  /// grid is always at its own end, so every page would load at once. Use a
  /// [SliverMosaicGrid] in the outer [CustomScrollView] instead.
  final VoidCallback? onEndReached;

  /// How close to the end, in logical pixels, [onEndReached] fires. Must not
  /// be negative.
  final double endReachedThreshold;

  /// What the items were loaded for — a search term, a filter, a request
  /// generation. When it changes, the grid forgets that [onEndReached] already
  /// fired and checks the end again.
  ///
  /// Only needed when the app can replace the list with another one of the
  /// same length while the view stays at the end: a new search whose first
  /// page has as many items as the old list. Without a scroll or a change of
  /// [itemCount], nothing else tells the grid that the list is a new one.
  ///
  /// It also tells a grid that comes back under a [PageStorageKey] whether
  /// the sizes it had measured are of the same list; if not, they are dropped.
  final Object? endReachedKey;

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

  /// Controls the scroll position of the grid.
  final ScrollController? scrollController;

  /// The axis the grid scrolls along.
  final Axis scrollDirection;

  /// Whether the grid scrolls from the end towards the start.
  final bool reverse;

  /// Whether this is the primary scroll view. See [ScrollView.primary].
  final bool? primary;

  /// How the grid responds to user input.
  final ScrollPhysics? physics;

  /// Whether the grid sizes itself to its content along the main axis.
  ///
  /// Measuring a shrink-wrapped grid lays out every tile, so keep it for
  /// short grids, and without [onEndReached].
  final bool shrinkWrap;

  /// How far before and after the visible area, in logical pixels, tiles are
  /// built. Null means Flutter's default.
  ///
  /// A larger value leaves fewer blank tiles on a fast fling and keeps more
  /// tiles in memory.
  final double? cacheExtent;

  /// Space around the header, tiles and footer. Defaults to the
  /// [MediaQuery] padding along the scroll direction, like [ListView].
  final EdgeInsetsGeometry? padding;

  /// Whether to wrap each tile in an [AutomaticKeepAlive].
  final bool addAutomaticKeepAlives;

  /// Whether to wrap each tile in a [RepaintBoundary].
  final bool addRepaintBoundaries;

  /// Whether to wrap each tile in an [IndexedSemantics].
  final bool addSemanticIndexes;

  /// The number of items announced to assistive technologies. Defaults to
  /// [itemCount]. See [ScrollView.semanticChildCount].
  final int? semanticChildCount;

  /// How the grid dismisses the keyboard. See
  /// [ScrollView.keyboardDismissBehavior].
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;

  /// See [ScrollView.dragStartBehavior].
  final DragStartBehavior dragStartBehavior;

  /// See [ScrollView.restorationId].
  final String? restorationId;

  /// See [ScrollView.clipBehavior].
  final Clip clipBehavior;

  /// See [ScrollView.hitTestBehavior].
  final HitTestBehavior hitTestBehavior;

  @override
  State<MosaicGrid> createState() => _MosaicGridState();
}

class _MosaicGridState extends State<MosaicGrid> {
  // The item count at which onEndReached last fired, or null while it may
  // fire: it never did, or the view has left the end since.
  int? _endReachedAt;

  // The grid's own Scrollable, to read the live scroll position.
  ScrollableState? _scrollable;

  bool _endCheckScheduled = false;

  // Keep the state of the grid (and its measurements), the header and the
  // footer when the tree above them changes shape: a header, footer or
  // padding that comes and goes.
  final GlobalKey _gridKey = GlobalKey();
  final GlobalKey _headerKey = GlobalKey();
  final GlobalKey _footerKey = GlobalKey();

  @override
  void didUpdateWidget(MosaicGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Any new count re-arms it, even one it already fired at: a list that was
    // emptied and refilled to the same length is a new list.
    final listChanged =
        widget.endReachedKey != oldWidget.endReachedKey ||
        widget.itemCount != oldWidget.itemCount;
    if (listChanged) {
      _endReachedAt = null;
    }
    // A callback set, or a threshold raised, while the view already sits near
    // the end changes no scroll metric either.
    if (widget.onEndReached != null &&
        (listChanged ||
            oldWidget.onEndReached == null ||
            widget.endReachedThreshold != oldWidget.endReachedThreshold)) {
      _scheduleEndCheck();
    }
  }

  // A new page that still fits in the view changes no scroll metric, so no
  // notification reports it. Look at the live position instead, once the new
  // items are laid out — not at the last metrics seen, which are stale if the
  // new page made the grid scrollable.
  void _scheduleEndCheck() {
    if (_endCheckScheduled) {
      return;
    }
    _endCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _endCheckScheduled = false;
      final position = _scrollable?.position;
      if (mounted && position != null) {
        _checkEnd(position);
      }
    });
  }

  bool _handleNotification(Notification notification) {
    if (notification is ScrollUpdateNotification && notification.depth == 0) {
      // Once the grid is laid out at the new offset: until then it answers
      // for the old one.
      _scheduleEndCheck();
    } else if (notification is ScrollMetricsNotification &&
        notification.depth == 0) {
      _checkEnd(notification.metrics);
    }
    return false;
  }

  void _checkEnd(ScrollMetrics metrics) {
    if (!metrics.hasContentDimensions || !metrics.hasPixels) {
      return;
    }
    if (metrics.extentAfter > widget.endReachedThreshold) {
      // Away from the end: the next approach may ask again, even with the
      // same item count — the list may have been replaced by another one of
      // the same length, such as the first page of a new search.
      _endReachedAt = null;
      return;
    }
    final onEndReached = widget.onEndReached;
    if (onEndReached == null ||
        widget.itemCount == 0 ||
        _endReachedAt == widget.itemCount) {
      return;
    }
    final grid = _gridKey.currentContext?.findRenderObject();
    if (grid is RenderSliverMosaic &&
        !grid.measureAhead(widget.endReachedThreshold)) {
      // Near the end only by an estimate: look again once it is measured.
      _scheduleEndCheck();
      return;
    }
    _endReachedAt = widget.itemCount;
    onEndReached();
  }

  @override
  Widget build(BuildContext context) {
    final grid = MosaicListKey(
      value: widget.endReachedKey,
      child: SliverMosaicGrid.builder(
        key: _gridKey,
        itemCount: widget.itemCount,
        itemBuilder: widget.itemBuilder,
        columns: widget.columns,
        layout: widget.layout,
        columnGap: widget.columnGap,
        rowGap: widget.rowGap,
        columnSpan: widget.columnSpan,
        controller: widget.controller,
        findItemIndexCallback: widget.findItemIndexCallback,
        addAutomaticKeepAlives: widget.addAutomaticKeepAlives,
        addRepaintBoundaries: widget.addRepaintBoundaries,
        addSemanticIndexes: widget.addSemanticIndexes,
      ),
    );
    final header = widget.header;
    final footer = widget.footer;
    Widget sliver = header == null && footer == null
        ? grid
        : SliverMainAxisGroup(
            slivers: <Widget>[
              if (header != null)
                SliverToBoxAdapter(key: _headerKey, child: header),
              grid,
              if (footer != null)
                SliverToBoxAdapter(key: _footerKey, child: footer),
            ],
          );

    var padding = widget.padding;
    if (padding == null) {
      // Like ListView: take the MediaQuery padding along the scroll axis, and
      // leave the cross-axis padding for the tiles to handle.
      final mediaQuery = MediaQuery.maybeOf(context);
      if (mediaQuery != null) {
        final horizontal = mediaQuery.padding.copyWith(top: 0.0, bottom: 0.0);
        final vertical = mediaQuery.padding.copyWith(left: 0.0, right: 0.0);
        final scrollsVertically = widget.scrollDirection == Axis.vertical;
        padding = scrollsVertically ? vertical : horizontal;
        sliver = MediaQuery(
          data: mediaQuery.copyWith(
            padding: scrollsVertically ? horizontal : vertical,
          ),
          child: sliver,
        );
      }
    }
    if (padding != null) {
      sliver = SliverPadding(padding: padding, sliver: sliver);
    }

    return NotificationListener<Notification>(
      onNotification: _handleNotification,
      child: CustomScrollView(
        scrollDirection: widget.scrollDirection,
        reverse: widget.reverse,
        controller: widget.scrollController,
        primary: widget.primary,
        physics: widget.physics,
        shrinkWrap: widget.shrinkWrap,
        // scrollCacheExtent needs Flutter 3.41; the package supports 3.32.
        // ignore: deprecated_member_use
        cacheExtent: widget.cacheExtent,
        semanticChildCount: widget.semanticChildCount ?? widget.itemCount,
        dragStartBehavior: widget.dragStartBehavior,
        keyboardDismissBehavior: widget.keyboardDismissBehavior,
        restorationId: widget.restorationId,
        clipBehavior: widget.clipBehavior,
        hitTestBehavior: widget.hitTestBehavior,
        slivers: <Widget>[
          Builder(
            builder: (BuildContext context) {
              _scrollable = Scrollable.maybeOf(context);
              return sliver;
            },
          ),
        ],
      ),
    );
  }
}
