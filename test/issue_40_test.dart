// Regression tests for the bug hunt of issue #40. Each one failed on 0.1.7.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosaic_grid/mosaic_grid.dart';

Widget harness(Widget child, {double width = 300}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: 600, child: child),
    ),
  ),
);

Widget box(int i, [double height = 100]) =>
    SizedBox(key: ValueKey<int>(i), height: height);

Rect rectOf(WidgetTester tester, int i) =>
    tester.getRect(find.byKey(ValueKey<int>(i)));

void main() {
  group('MosaicController', () {
    testWidgets('B1: jumpToIndex keeps the item clear of a pinned header', (
      tester,
    ) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          CustomScrollView(
            slivers: [
              const PinnedHeaderSliver(child: SizedBox(height: 64)),
              SliverMosaicGrid.builder(
                controller: mosaic,
                columns: const MosaicColumns.count(1),
                itemCount: 200,
                itemBuilder: (_, i) => box(i),
              ),
            ],
          ),
        ),
      );
      final done = mosaic.jumpToIndex(120);
      await tester.pumpAndSettle();
      await done;
      // Below the 64 px pinned header, not under it at y = 0.
      expect(rectOf(tester, 120).top, closeTo(64, 0.5));
    });

    testWidgets('B2: a footer that goes away does not cancel a pending jump', (
      tester,
    ) async {
      final mosaic = MosaicController();
      Future<void> pumpGrid({required bool footer}) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            footer: footer ? const SizedBox(height: 50) : null,
            itemCount: 3000,
            itemBuilder: (_, i) => box(i),
          ),
        ),
      );
      await pumpGrid(footer: true);
      final done = mosaic.jumpToIndex(200);
      await pumpGrid(footer: false); // the last page arrived: no loading row
      await tester.pumpAndSettle();
      await done;
      expect(find.byKey(const ValueKey<int>(200)), findsOneWidget);
      expect(rectOf(tester, 200).top, closeTo(0, 0.5));
    });

    testWidgets('B2: a header that appears does not cancel a pending jump', (
      tester,
    ) async {
      final mosaic = MosaicController();
      final showHeader = ValueNotifier<bool>(false);
      addTearDown(showHeader.dispose);
      await tester.pumpWidget(
        harness(
          ValueListenableBuilder<bool>(
            valueListenable: showHeader,
            builder: (_, show, _) => MosaicGrid.builder(
              padding: EdgeInsets.zero,
              controller: mosaic,
              columns: const MosaicColumns.count(1),
              header: show ? const SizedBox(height: 50) : null,
              itemCount: 200,
              itemBuilder: (_, i) => box(i),
            ),
          ),
        ),
      );
      showHeader.value = true;
      final done = mosaic.jumpToIndex(100);
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 100).top, closeTo(0, 0.5));
    });

    testWidgets(
      'B3: a drag while the target is being measured stops animateToIndex',
      (tester) async {
        final mosaic = MosaicController();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        Widget slowTile(int i) {
          // 1 ms per build: the grid measures only its per-layout minimum (32
          // items) each frame, so reaching item 1000 takes ~30 frames.
          final watch = Stopwatch()..start();
          while (watch.elapsedMicroseconds < 1000) {}
          return box(i);
        }

        await tester.pumpWidget(
          harness(
            MosaicGrid.builder(
              padding: EdgeInsets.zero,
              controller: mosaic,
              scrollController: controller,
              columns: const MosaicColumns.count(1),
              itemCount: 2000,
              itemBuilder: (_, i) => slowTile(i),
            ),
          ),
        );
        final done = mosaic.animateToIndex(
          1000,
          duration: const Duration(milliseconds: 300),
        );
        await tester.pump(const Duration(milliseconds: 16));

        // The user grabs the grid while it is still measuring towards 1000.
        final gesture = await tester.startGesture(const Offset(150, 300));
        await gesture.moveBy(const Offset(0, -60));
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.moveBy(const Offset(0, -60));
        await tester.pump(const Duration(milliseconds: 16));
        final userOffset = controller.offset;
        expect(userOffset, greaterThan(0));

        // Finger still down while measuring ends and any animation would run.
        for (var k = 0; k < 80; k++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.byKey(const ValueKey<int>(1000)), findsNothing);
        expect(controller.offset, closeTo(userOffset, 0.5));

        await gesture.up();
        await tester.pumpAndSettle();
        await done;
      },
    );

    testWidgets('B4: jumpToIndex reaches an item added in the same frame', (
      tester,
    ) async {
      final mosaic = MosaicController();
      final count = ValueNotifier<int>(200);
      addTearDown(count.dispose);
      await tester.pumpWidget(
        harness(
          ValueListenableBuilder<int>(
            valueListenable: count,
            builder: (_, n, _) => MosaicGrid.builder(
              padding: EdgeInsets.zero,
              controller: mosaic,
              columns: const MosaicColumns.count(1),
              itemCount: n,
              itemBuilder: (_, i) => box(i),
            ),
          ),
        ),
      );
      // Add an item, then reveal it: the common 'add and scroll to it' flow.
      count.value = 201;
      final done = mosaic.jumpToIndex(200);
      await tester.pumpAndSettle();
      await done;
      // The last item sits at the trailing edge (the scroll stops at the end).
      expect(rectOf(tester, 200).bottom, closeTo(600, 0.5));
    });

    testWidgets('B5: animateToIndex with a zero duration jumps', (
      tester,
    ) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            columns: const MosaicColumns.count(1),
            itemCount: 200,
            itemBuilder: (_, i) => box(i),
          ),
        ),
      );
      final done = mosaic.animateToIndex(50, duration: Duration.zero);
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 50).top, closeTo(0, 0.5));
    });

    testWidgets('B6: jumpToIndex reaches an item of a grid above the center', (
      tester,
    ) async {
      final mosaic = MosaicController();
      const center = ValueKey<String>('center');
      await tester.pumpWidget(
        harness(
          CustomScrollView(
            center: center,
            slivers: [
              SliverMosaicGrid.builder(
                controller: mosaic,
                columns: const MosaicColumns.count(1),
                itemCount: 200,
                itemBuilder: (_, i) => box(i),
              ),
              const SliverToBoxAdapter(
                key: center,
                child: SizedBox(height: 600),
              ),
            ],
          ),
        ),
      );
      final done = mosaic.jumpToIndex(50);
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 50).top, closeTo(0, 0.5));
    });
  });

  group('RenderSliverMosaic', () {
    testWidgets('B8: a far jumpToIndex keeps the tiles on screen while it '
        'measures', (tester) async {
      final inits = <int, int>{};
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          CustomScrollView(
            // ignore: deprecated_member_use
            cacheExtent: 250,
            slivers: [
              SliverMosaicGrid.builder(
                controller: mosaic,
                columns: const MosaicColumns.count(3),
                addAutomaticKeepAlives: false,
                itemCount: 300,
                itemBuilder: (_, i) => _Counted(i, inits),
              ),
            ],
          ),
        ),
      );
      // Items 0-17 are on screen; the cache band ends with item 26.
      for (var i = 0; i < 18; i++) {
        expect(inits[i], 1);
      }
      // Item 59 is the 33rd item past the band, far enough to measure it
      // without keeping the items in between.
      final done = mosaic.jumpToIndex(59);
      await tester.pumpAndSettle();
      await done;
      for (var i = 0; i < 18; i++) {
        expect(inits[i], 1, reason: 'on-screen item $i was built again');
      }
      // Kept only while measuring: off screen now, they are let go.
      expect(find.byKey(const ValueKey<int>(0)), findsNothing);
    });

    testWidgets('B9: a quick scroll down after scrolling up keeps the tiles '
        'with 12 columns', (tester) async {
      final inits = <int, int>{};
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          CustomScrollView(
            controller: controller,
            // ignore: deprecated_member_use
            cacheExtent: 250,
            slivers: [
              SliverMosaicGrid.builder(
                columns: const MosaicColumns.count(12),
                addAutomaticKeepAlives: false,
                itemCount: 300,
                itemBuilder: (_, i) => _Counted(i, inits),
              ),
            ],
          ),
        ),
      );
      controller.jumpTo(1000); // measures rows 0-18, items 0-227
      await tester.pumpAndSettle();
      controller.jumpTo(700); // live tiles 48-191
      await tester.pump();
      final before = Map<int, int>.of(inits);

      controller.jumpTo(1100); // needs item 228, 37 past the last live tile
      await tester.pump();
      for (var i = 132; i < 192; i++) {
        expect(
          inits[i],
          before[i],
          reason: 'on-screen item $i was built again',
        );
      }
    });

    testWidgets('B10: a grid tile that grows above the view does not move '
        'the sliver after the grid', (tester) async {
      final grow = ValueNotifier<double>(100);
      addTearDown(grow.dispose);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const after = ValueKey<String>('after');
      await tester.pumpWidget(
        harness(
          CustomScrollView(
            controller: controller,
            // ignore: deprecated_member_use
            cacheExtent: 250,
            slivers: [
              SliverMosaicGrid.builder(
                columns: const MosaicColumns.count(2),
                itemCount: 10,
                itemBuilder: (_, i) => i == 9
                    ? ValueListenableBuilder<double>(
                        valueListenable: grow,
                        builder: (_, h, _) => SizedBox(height: h),
                      )
                    : const SizedBox(height: 100),
              ),
              const SliverToBoxAdapter(
                child: SizedBox(key: after, height: 2000),
              ),
            ],
          ),
        ),
      );
      // 100 px into the box; grid rows 3-4 live in the cache.
      controller.jumpTo(600);
      await tester.pump();
      expect(tester.getRect(find.byKey(after)).top, -100);

      grow.value = 300;
      await tester.pump();
      expect(tester.getRect(find.byKey(after)).top, -100);
      expect(controller.offset, 800);
    });

    testWidgets('B11: tiles that shrink 8x on a wider grid settle within the '
        'layout cycle limit', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpWidth(double width) => tester.pumpWidget(
        harness(
          width: width,
          CustomScrollView(
            controller: controller,
            // ignore: deprecated_member_use
            cacheExtent: 1000,
            slivers: [
              SliverMosaicGrid.builder(
                columns: const MosaicColumns.count(1),
                itemCount: 200,
                itemBuilder: (_, i) => LayoutBuilder(
                  key: ValueKey<int>(i),
                  builder: (_, c) => SizedBox(height: 40000 / c.maxWidth),
                ),
              ),
            ],
          ),
        ),
      );
      await pumpWidth(100); // every tile 400 px
      controller.jumpTo(20000); // item 50 at the top
      await tester.pumpAndSettle();
      expect(rectOf(tester, 50).top, 0);

      await pumpWidth(800); // every tile 50 px
      expect(tester.takeException(), isNull);
      expect(rectOf(tester, 50).top, closeTo(0, 1e-6));

      // The tiles above in the cache, measured again over the next frames,
      // do not move the view either.
      await tester.pumpAndSettle();
      expect(rectOf(tester, 50).top, closeTo(0, 1e-6));
    });

    testWidgets('B12: a shrink-wrapped grid has its content height in the '
        'first frame', (tester) async {
      // 20 rows of 50 px, then 30 rows of 200 px: 7000 px in all.
      double extentOf(int i) => i < 40 ? 50 : 200;
      await tester.pumpWidget(
        harness(
          SingleChildScrollView(
            child: Column(
              children: [
                MosaicGrid.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  columns: const MosaicColumns.count(2),
                  itemCount: 100,
                  // Each tile takes 1 ms to lay out, so 32 of them exceed the
                  // 12 ms measuring budget on any machine.
                  itemBuilder: (_, i) =>
                      _Slow(child: SizedBox(height: extentOf(i))),
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(MosaicGrid)).height, 7000);
    });
  });

  group('Layout', () {
    testWidgets('B14: masonry with every tile two of three columns wide keeps '
        'the tiles on screen while it measures', (tester) async {
      final inits = <int, int>{};
      await tester.pumpWidget(
        harness(
          CustomScrollView(
            // ignore: deprecated_member_use
            cacheExtent: 250,
            slivers: [
              SliverMosaicGrid.builder(
                layout: const MosaicLayout.masonry(),
                columns: const MosaicColumns.count(3),
                columnSpan: (_) => 2,
                addAutomaticKeepAlives: false,
                // Far more than one frame's measuring budget.
                itemCount: 100000,
                itemBuilder: (_, i) => _Counted(i, inits),
              ),
            ],
          ),
        ),
      );
      // Three layouts in all: enough for the far-measure path to run even if
      // the first frame measured only the minimum 32 items.
      await tester.pump();
      await tester.pump();
      // Items 0-5 are on screen at the top of the view in any placement.
      for (var i = 0; i < 6; i++) {
        expect(inits[i], 1, reason: 'item $i was built again');
      }
      // No item one column wide can fill the third column, so the view is
      // covered: the grid does not go on measuring all 100,000 items.
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('B15: a wide tile made narrower rejoins a row taller than the '
        'cache without a scroll', (tester) async {
      Future<void> pumpWide(int? wide) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            columnSpan: (i) => i == wide ? 2 : 1,
            itemCount: 6,
            itemBuilder: (_, i) => box(i, 1200),
          ),
        ),
      );
      await pumpWide(2);
      await pumpWide(null);
      expect(find.byKey(const ValueKey<int>(2)), findsOneWidget);
      expect(rectOf(tester, 2), const Rect.fromLTWH(200, 0, 100, 1200));
    });

    test('B16: a capped minExtent resolves an unbounded extent to its cap', () {
      expect(
        const MosaicColumns.minExtent(
          180,
          maxCount: 4,
        ).resolve(double.infinity, 12),
        4,
      );
      expect(
        const MosaicColumns.minExtent(180).resolve(double.infinity, 12),
        1,
      );
      expect(
        const MosaicColumns.maxExtent(180).resolve(double.infinity, 12),
        1,
      );
    });
  });

  group('MosaicGrid', () {
    testWidgets('B17: a throwing itemBuilder reports only its own error', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            itemCount: 3,
            itemBuilder: (_, i) {
              if (i == 1) {
                throw StateError('bad item');
              }
              return box(i, 50);
            },
          ),
        ),
      );
      // A layout assertion after the StateError would make the binding
      // report 'Multiple exceptions' instead.
      expect(tester.takeException(), isA<StateError>());
      expect(find.byKey(const ValueKey<int>(0)), findsOneWidget);
    });

    testWidgets('B18: a raised endReachedThreshold that the view is within '
        'fires', (tester) async {
      var calls = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpGrid(double threshold) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            columns: const MosaicColumns.count(1),
            endReachedThreshold: threshold,
            onEndReached: () => calls += 1,
            itemCount: 20, // 2000 px in a 600 px view
            itemBuilder: (_, i) => box(i),
          ),
        ),
      );
      await pumpGrid(400);
      await tester.pump();
      controller.jumpTo(900); // 500 px from the end
      await tester.pump();
      expect(calls, 0);

      await pumpGrid(800);
      await tester.pump();
      expect(calls, 1);
    });

    testWidgets('B19: the header keeps its state when padding switches to '
        'default', (tester) async {
      var headerInits = 0;
      Future<void> pumpGrid(EdgeInsets? padding) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: padding,
            header: _Header(onInit: () => headerInits += 1),
            itemCount: 4,
            itemBuilder: (_, i) => box(i),
          ),
        ),
      );
      await pumpGrid(EdgeInsets.zero);
      await pumpGrid(null);
      expect(headerInits, 1);
    });
  });
}

class _Counted extends StatefulWidget {
  const _Counted(this.index, this.inits);

  final int index;
  final Map<int, int> inits;

  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.inits.update(widget.index, (n) => n + 1, ifAbsent: () => 1);
  }

  @override
  Widget build(BuildContext context) => box(widget.index);
}

class _Header extends StatefulWidget {
  const _Header({required this.onInit});

  final VoidCallback onInit;

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 50);
}

class _Slow extends SingleChildRenderObjectWidget {
  const _Slow({super.child});

  @override
  RenderProxyBox createRenderObject(BuildContext context) => _RenderSlow();
}

class _RenderSlow extends RenderProxyBox {
  @override
  void performLayout() {
    final clock = Stopwatch()..start();
    while (clock.elapsedMicroseconds < 1000) {}
    super.performLayout();
  }
}
