import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosaic_grid/mosaic_grid.dart';
import 'package:mosaic_grid/src/rendering/mosaic_ledger.dart';

Widget harness(
  Widget child, {
  double width = 300,
  double height = 600,
  TextDirection textDirection = TextDirection.ltr,
}) {
  return Directionality(
    textDirection: textDirection,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    ),
  );
}

Widget box(int index, double extent, {Axis axis = Axis.vertical}) {
  return SizedBox(
    key: ValueKey<int>(index),
    width: axis == Axis.horizontal ? extent : null,
    height: axis == Axis.vertical ? extent : null,
  );
}

Rect rectOf(WidgetTester tester, int index) =>
    tester.getRect(find.byKey(ValueKey<int>(index)));

bool isBuilt(int index) =>
    find.byKey(ValueKey<int>(index)).evaluate().isNotEmpty;

double varied(int index) => 40.0 + (index * 37) % 90;

/// A scroll view whose cache extent is 250 px on every SDK, for tests that
/// count which tiles are built. Flutter 3.52 made the default a fraction of
/// the viewport (0.8, so 480 px in a 600 px view).
Widget pinnedCache(Widget sliver, {ScrollController? controller}) =>
    pinnedCacheSlivers(controller, [sliver]);

Widget pinnedCacheSlivers(ScrollController? controller, List<Widget> slivers) =>
    CustomScrollView(
      controller: controller,
      // scrollCacheExtent needs Flutter 3.41; the package supports 3.32.
      // ignore: deprecated_member_use
      cacheExtent: 250,
      slivers: slivers,
    );

Matcher rectCloseTo(Rect expected) => isA<Rect>()
    .having((r) => r.left, 'left', closeTo(expected.left, 1e-6))
    .having((r) => r.top, 'top', closeTo(expected.top, 1e-6))
    .having((r) => r.width, 'width', closeTo(expected.width, 1e-6))
    .having((r) => r.height, 'height', closeTo(expected.height, 1e-6));

void main() {
  group('rows', () {
    testWidgets('a quick scroll down after scrolling up keeps the tiles', (
      tester,
    ) async {
      final inits = <int, int>{};
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          pinnedCache(
            controller: controller,
            SliverMosaicGrid.builder(
              columns: const MosaicColumns.count(3),
              addAutomaticKeepAlives: false,
              itemCount: 300,
              itemBuilder: (_, i) => _Counted(i, 100, inits),
            ),
          ),
        ),
      );
      controller.jumpTo(1000); // measures up to item 56
      await tester.pump();
      controller.jumpTo(700); // the live tiles end at item 47
      await tester.pump();
      final before = Map<int, int>.of(inits);

      controller.jumpTo(1100); // a mouse wheel notch, or a fast fling
      await tester.pump();
      for (var i = 33; i < 48; i++) {
        expect(inits[i], before[i], reason: 'item $i was built again');
      }
    });

    testWidgets('a row gap at the top of the view still belongs to the grid', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          pinnedCache(
            controller: controller,
            SliverMosaicGrid.builder(
              columns: const MosaicColumns.count(1),
              // Wider than the 250 px cache extent, so no row reaches back
              // over the top of the view.
              rowGap: 300,
              itemCount: 100,
              itemBuilder: (_, i) => box(i, 100),
            ),
          ),
        ),
      );
      controller.jumpTo(360); // between rows [0, 100] and [400, 500]
      await tester.pump();
      final sliver = tester.renderObject<RenderSliver>(
        find.byType(SliverMosaicGrid),
      );
      expect(sliver.geometry!.paintExtent, 600);
      // Tiles reach past the view, so the viewport has to clip them.
      expect(sliver.geometry!.hasVisualOverflow, isTrue);
    });

    testWidgets('a tile that resizes keeps its state, as do the others', (
      tester,
    ) async {
      final inits = <int, int>{};
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpGrid(double extentOf2) => tester.pumpWidget(
        harness(
          pinnedCache(
            controller: controller,
            SliverMosaicGrid.builder(
              columns: const MosaicColumns.count(3),
              addAutomaticKeepAlives: false,
              itemCount: 60,
              // Item 2 is two columns wide and does not fit after items 0
              // and 1, so the first row closes with a column to spare.
              columnSpan: (i) => i == 2 ? 2 : 1,
              itemBuilder: (_, i) =>
                  _Counted(i, i == 2 ? extentOf2 : 100, inits),
            ),
          ),
        ),
      );
      await pumpGrid(100);
      controller.jumpTo(400);
      await tester.pump();
      // Built tiles, on screen or in the cache extent.
      Finder built(int i) => find.byKey(ValueKey<int>(i), skipOffstage: false);
      expect(
        built(0),
        findsNothing,
        reason: 'the first row is out of the cache',
      );
      final before = Map<int, int>.of(inits);

      await pumpGrid(150);
      expect(tester.getSize(built(2)).height, 150);
      for (final i in [2, 3, 4, 5]) {
        expect(inits[i], before[i], reason: 'item $i was built again');
      }
    });

    testWidgets('each row is as tall as its tallest tile', (tester) async {
      const extents = [50.0, 80.0, 30.0, 40.0, 40.0, 40.0, 10.0];
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            rowGap: 10,
            itemCount: extents.length,
            itemBuilder: (_, i) => box(i, extents[i]),
          ),
        ),
      );
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 0, 100, 80));
      expect(rectOf(tester, 1), const Rect.fromLTWH(100, 0, 100, 80));
      expect(rectOf(tester, 2), const Rect.fromLTWH(200, 0, 100, 80));
      expect(rectOf(tester, 3), const Rect.fromLTWH(0, 90, 100, 40));
      expect(rectOf(tester, 6), const Rect.fromLTWH(0, 140, 100, 10));
    });

    testWidgets('column gaps split the cross axis evenly', (tester) async {
      await tester.pumpWidget(
        harness(
          width: 320,
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            columnGap: 10,
            itemCount: 3,
            itemBuilder: (_, i) => box(i, 20),
          ),
        ),
      );
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 0, 100, 20));
      expect(rectOf(tester, 1), const Rect.fromLTWH(110, 0, 100, 20));
      expect(rectOf(tester, 2), const Rect.fromLTWH(220, 0, 100, 20));
    });

    testWidgets('fit places shorter tiles inside their row', (tester) async {
      Future<void> pumpFit(MosaicRowFit fit) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            layout: MosaicLayout.rows(fit: fit),
            itemCount: 2,
            itemBuilder: (_, i) => box(i, i == 0 ? 20 : 60),
          ),
        ),
      );
      await pumpFit(MosaicRowFit.start);
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 0, 150, 20));
      await pumpFit(MosaicRowFit.center);
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 20, 150, 20));
      await pumpFit(MosaicRowFit.end);
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 40, 150, 20));
      await pumpFit(MosaicRowFit.stretch);
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 0, 150, 60));
    });

    testWidgets('a spanning tile that does not fit starts a new row', (
      tester,
    ) async {
      const spans = [1, 2, 2, 1];
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            itemCount: spans.length,
            columnSpan: (i) => spans[i],
            itemBuilder: (_, i) => box(i, 10),
          ),
        ),
      );
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 0, 100, 10));
      expect(rectOf(tester, 1), const Rect.fromLTWH(100, 0, 200, 10));
      expect(rectOf(tester, 2), const Rect.fromLTWH(0, 10, 200, 10));
      expect(rectOf(tester, 3), const Rect.fromLTWH(200, 10, 100, 10));
    });

    testWidgets('right-to-left starts from the right edge', (tester) async {
      await tester.pumpWidget(
        harness(
          textDirection: TextDirection.rtl,
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            itemCount: 4,
            columnSpan: (i) => i == 3 ? 2 : 1,
            itemBuilder: (_, i) => box(i, 10),
          ),
        ),
      );
      expect(rectOf(tester, 0), const Rect.fromLTWH(200, 0, 100, 10));
      expect(rectOf(tester, 2), const Rect.fromLTWH(0, 0, 100, 10));
      expect(rectOf(tester, 3), const Rect.fromLTWH(100, 10, 200, 10));
    });

    testWidgets('scrolls horizontally', (tester) async {
      const extents = [50.0, 80.0, 30.0, 40.0];
      await tester.pumpWidget(
        harness(
          width: 600,
          height: 300,
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollDirection: Axis.horizontal,
            columns: const MosaicColumns.count(3),
            rowGap: 10,
            itemCount: extents.length,
            itemBuilder: (_, i) => box(i, extents[i], axis: Axis.horizontal),
          ),
        ),
      );
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 0, 80, 100));
      expect(rectOf(tester, 2), const Rect.fromLTWH(0, 200, 80, 100));
      expect(rectOf(tester, 3), const Rect.fromLTWH(90, 0, 40, 100));
    });

    testWidgets('a tile that grows makes its row grow', (tester) async {
      final tall = ValueNotifier<bool>(false);
      addTearDown(tall.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            rowGap: 10,
            itemCount: 6,
            itemBuilder: (_, i) => i == 1
                ? ValueListenableBuilder<bool>(
                    valueListenable: tall,
                    builder: (_, value, _) => box(i, value ? 120 : 30),
                  )
                : box(i, 30),
          ),
        ),
      );
      expect(rectOf(tester, 3).top, 40);

      tall.value = true;
      await tester.pump();
      expect(rectOf(tester, 0).height, 120);
      expect(rectOf(tester, 3).top, 130);

      tall.value = false;
      await tester.pump();
      expect(rectOf(tester, 0).height, 30);
      expect(rectOf(tester, 3).top, 40);
    });

    testWidgets('a stretched tile that grows makes its row grow', (
      tester,
    ) async {
      // Tile 0 is shorter than its row, so it is stretched; then a section
      // inside it opens, without the grid itself rebuilding.
      final open = ValueNotifier<bool>(false);
      addTearDown(open.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(2),
            rowGap: 10,
            itemCount: 4,
            itemBuilder: (_, i) => i == 0
                ? Column(
                    key: const ValueKey<int>(0),
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const SizedBox(height: 30),
                      ValueListenableBuilder<bool>(
                        valueListenable: open,
                        builder: (_, value, _) =>
                            SizedBox(height: value ? 150 : 0),
                      ),
                      const SizedBox(height: 20),
                    ],
                  )
                : box(i, 100),
          ),
        ),
      );
      expect(rectOf(tester, 0).height, 100);

      open.value = true;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(rectOf(tester, 0).height, 200);
      expect(rectOf(tester, 1).height, 200);
      expect(rectOf(tester, 2).top, 210);

      open.value = false;
      await tester.pump();
      expect(rectOf(tester, 0).height, 100);
      expect(rectOf(tester, 2).top, 110);
    });

    testWidgets('a tile made narrower moves back into the row it left', (
      tester,
    ) async {
      Future<void> pumpWide(int? wide) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            columnSpan: (i) => i == wide ? 2 : 1,
            itemCount: 6,
            itemBuilder: (_, i) => box(i, 10),
          ),
        ),
      );
      await pumpWide(null);
      await pumpWide(2);
      expect(rectOf(tester, 2), const Rect.fromLTWH(0, 10, 200, 10));
      await pumpWide(null);
      expect(rectOf(tester, 2), const Rect.fromLTWH(200, 0, 100, 10));
      expect(rectOf(tester, 3), const Rect.fromLTWH(0, 10, 100, 10));
    });

    testWidgets('items added later join the last row', (tester) async {
      Future<void> pumpCount(int count) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            itemCount: count,
            itemBuilder: (_, i) => box(i, 10),
          ),
        ),
      );
      await pumpCount(4);
      expect(rectOf(tester, 3), const Rect.fromLTWH(0, 10, 100, 10));
      await pumpCount(6);
      expect(rectOf(tester, 4), const Rect.fromLTWH(100, 10, 100, 10));
      expect(rectOf(tester, 5), const Rect.fromLTWH(200, 10, 100, 10));
      await pumpCount(2);
      expect(isBuilt(2), isFalse);
      expect(rectOf(tester, 1), const Rect.fromLTWH(100, 0, 100, 10));
    });

    testWidgets('scrolling does not lay tiles out again', (tester) async {
      final layouts = <int, int>{};
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            columns: const MosaicColumns.count(3),
            itemCount: 300,
            itemBuilder: (_, i) => _CountLayouts(
              onLayout: () => layouts[i] = (layouts[i] ?? 0) + 1,
              child: box(i, varied(i)),
            ),
          ),
        ),
      );
      final before = Map<int, int>.of(layouts);
      controller.jumpTo(40);
      await tester.pump();
      controller.jumpTo(80);
      await tester.pump();
      for (final entry in before.entries) {
        if (isBuilt(entry.key)) {
          expect(layouts[entry.key], entry.value, reason: 'item ${entry.key}');
        }
      }
    });
  });

  group('masonry', () {
    testWidgets('each tile drops into the shortest column', (tester) async {
      const extents = [100.0, 50.0, 30.0, 80.0];
      await tester.pumpWidget(
        harness(
          width: 200,
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            layout: const MosaicLayout.masonry(),
            itemCount: extents.length,
            itemBuilder: (_, i) => box(i, extents[i]),
          ),
        ),
      );
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 0, 100, 100));
      expect(rectOf(tester, 1), const Rect.fromLTWH(100, 0, 100, 50));
      expect(rectOf(tester, 2), const Rect.fromLTWH(100, 50, 100, 30));
      expect(rectOf(tester, 3), const Rect.fromLTWH(100, 80, 100, 80));
    });

    testWidgets('builds lazily and scrolls back to exact positions', (
      tester,
    ) async {
      const count = 2000;
      final built = <int>{};
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            layout: const MosaicLayout.masonry(),
            columns: const MosaicColumns.count(3),
            columnGap: 8,
            rowGap: 8,
            itemCount: count,
            columnSpan: (i) => i % 17 == 0 ? 2 : 1,
            itemBuilder: (_, i) {
              built.add(i);
              return box(i, varied(i));
            },
          ),
        ),
      );
      expect(built.length, lessThan(80));

      final model = MasonryLedger(columnCount: 3, rowGap: 8);
      for (var i = 0; i < count; i++) {
        model.add(i % 17 == 0 ? 2 : 1, varied(i));
      }
      const stride = (300 + 8) / 3;
      void expectMatchesModel(double scrollOffset) {
        var checked = 0;
        for (var i = 0; i < count; i++) {
          if (!isBuilt(i)) {
            continue;
          }
          final span = model.spanOf(i);
          expect(
            rectOf(tester, i),
            rectCloseTo(
              Rect.fromLTWH(
                model.columnOf(i) * stride,
                model.slotOffset(i) - scrollOffset,
                span * stride - 8,
                varied(i),
              ),
            ),
            reason: 'item $i at $scrollOffset',
          );
          checked += 1;
        }
        expect(checked, greaterThan(0));
      }

      expectMatchesModel(0);
      for (final offset in [3000.0, 15000.0, 7000.0, 120.0, 0.0]) {
        controller.jumpTo(offset);
        // A long jump may take a few frames to measure its way there.
        await tester.pumpAndSettle();
        expectMatchesModel(controller.offset);
      }
    });

    testWidgets('a long jump is measured over frames, not in one', (
      tester,
    ) async {
      const count = 20000;
      var builtThisFrame = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            layout: const MosaicLayout.masonry(),
            columns: const MosaicColumns.count(3),
            itemCount: count,
            itemBuilder: (_, i) {
              builtThisFrame += 1;
              return box(i, varied(i));
            },
          ),
        ),
      );

      builtThisFrame = 0;
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      // Reaching the end measures ~20k items; one frame only takes a slice.
      expect(builtThisFrame, lessThan(count ~/ 2));

      // The rest fills in over the next frames, at exact positions.
      await tester.pumpAndSettle();
      final model = MasonryLedger(columnCount: 3, rowGap: 0);
      for (var i = 0; i < count; i++) {
        model.add(1, varied(i));
      }
      void expectExact() {
        var checked = 0;
        for (var i = count - 1; i >= 0 && checked < 40; i--) {
          if (isBuilt(i)) {
            expect(
              rectOf(tester, i).top,
              closeTo(model.slotOffset(i) - controller.offset, 1e-6),
              reason: 'item $i',
            );
            checked += 1;
          }
        }
        expect(checked, greaterThan(0));
      }

      expectExact();
      // The first jump aimed at an estimate; now that everything is measured
      // the end is exact.
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(isBuilt(count - 1), isTrue);
      expectExact();
    });

    testWidgets('a tile above the viewport that grows does not move the view', (
      tester,
    ) async {
      final grow = ValueNotifier<double>(100);
      addTearDown(grow.dispose);
      final controller = ScrollController(initialScrollOffset: 1000);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            layout: const MosaicLayout.masonry(),
            columns: const MosaicColumns.count(1),
            itemCount: 100,
            itemBuilder: (_, i) => i == 9
                ? ValueListenableBuilder<double>(
                    valueListenable: grow,
                    builder: (_, extent, _) => box(i, extent),
                  )
                : box(i, 100),
          ),
        ),
      );
      expect(rectOf(tester, 10).top, 0);

      grow.value = 200;
      await tester.pump();
      expect(rectOf(tester, 10).top, 0);
      expect(controller.offset, 1100);
    });
  });

  group('MosaicColumns', () {
    testWidgets('a new column count keeps the tiles on screen alive', (
      tester,
    ) async {
      final inits = <int, int>{};
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpColumns(int count) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            columns: MosaicColumns.count(count),
            addAutomaticKeepAlives: false,
            itemCount: 300,
            itemBuilder: (_, i) => _Counted(i, 100, inits),
          ),
        ),
      );
      await pumpColumns(2);
      controller.jumpTo(3000); // items 60 to 71 on screen
      await tester.pump();
      final before = Map<int, int>.of(inits);

      await pumpColumns(3);
      expect(rectOf(tester, 60).top, closeTo(0, 1e-6));
      for (var i = 60; i < 72; i++) {
        expect(inits[i], before[i], reason: 'item $i was built again');
      }
    });

    testWidgets('changing the column count keeps the first visible tile put', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpWidth(double width) => tester.pumpWidget(
        harness(
          width: width,
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            columns: const MosaicColumns.minExtent(100),
            itemCount: 500,
            itemBuilder: (_, i) => box(i, varied(i)),
          ),
        ),
      );
      await pumpWidth(300);
      controller.jumpTo(2000);
      await tester.pump();
      final anchor = [
        for (var i = 0; i < 500; i++)
          if (isBuilt(i) && rectOf(tester, i).bottom > 0) i,
      ].first;
      final top = rectOf(tester, anchor).top;

      await pumpWidth(200); // three columns become two
      expect(rectOf(tester, anchor).top, closeTo(top, 1e-6));
    });

    testWidgets('a column change deep in the list only builds what is shown', (
      tester,
    ) async {
      var built = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final mosaic = MosaicController();
      // Taller in narrower columns, like wrapped text.
      double extentAt(int i, double width) => 20000 / width + (i % 3) * 10;
      Future<void> pumpWidth(double width) => tester.pumpWidget(
        harness(
          width: width,
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            controller: mosaic,
            columns: const MosaicColumns.minExtent(100),
            itemCount: 1000,
            itemBuilder: (_, i) {
              built += 1;
              return LayoutBuilder(
                key: ValueKey<int>(i),
                builder: (_, c) => SizedBox(height: extentAt(i, c.maxWidth)),
              );
            },
          ),
        ),
      );
      await pumpWidth(300);
      controller.jumpTo(30000);
      await tester.pumpAndSettle();
      final anchor = [
        for (var i = 0; i < 1000; i++)
          if (isBuilt(i) && rectOf(tester, i).bottom > 0) i,
      ].first;
      final top = rectOf(tester, anchor).top;

      built = 0;
      await pumpWidth(250); // three columns of 100 become two of 125
      // Hundreds of items above the view are placed from what was recorded,
      // not built again in this frame.
      expect(anchor, greaterThan(300));
      expect(built, lessThan(100));
      expect(rectOf(tester, anchor).top, closeTo(top, 1e-6));

      // The items above are measured again as they come back into view.
      final model = RowsLedger(columnCount: 2, rowGap: 0);
      for (var i = 0; i < 1000; i++) {
        model.add(1, extentAt(i, 125));
      }
      final done = mosaic.jumpToIndex(150);
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 150).top, closeTo(0, 0.5));
      for (var k = 0; k < 500 && controller.offset > 0; k++) {
        await tester.drag(find.byType(MosaicGrid), const Offset(0, 1000));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(controller.offset, 0);
      var checked = 0;
      for (var i = 0; i < 20; i++) {
        if (isBuilt(i)) {
          expect(rectOf(tester, i).top, closeTo(model.slotOffset(i), 1e-6));
          checked += 1;
        }
      }
      expect(checked, greaterThanOrEqualTo(6));
    });

    testWidgets('a new row gap deep in the list keeps every position exact', (
      tester,
    ) async {
      var built = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpGap(double gap) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            layout: const MosaicLayout.masonry(),
            columns: const MosaicColumns.count(3),
            rowGap: gap,
            itemCount: 3000,
            itemBuilder: (_, i) {
              built += 1;
              return box(i, varied(i));
            },
          ),
        ),
      );
      await pumpGap(0);
      controller.jumpTo(40000);
      await tester.pumpAndSettle();

      built = 0;
      await pumpGap(8);
      expect(built, lessThan(100));
      final model = MasonryLedger(columnCount: 3, rowGap: 8);
      for (var i = 0; i < 3000; i++) {
        model.add(1, varied(i));
      }
      var checked = 0;
      for (var i = 0; i < 3000; i++) {
        if (isBuilt(i)) {
          expect(
            rectOf(tester, i).top,
            closeTo(model.slotOffset(i) - controller.offset, 1e-6),
            reason: 'item $i',
          );
          checked += 1;
        }
      }
      expect(checked, greaterThan(0));
    });
  });

  group('MosaicController', () {
    testWidgets('a newer jump wins over one still in flight', (tester) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            itemCount: 3000,
            itemBuilder: (_, i) => box(i, varied(i)),
          ),
        ),
      );
      final first = mosaic.jumpToIndex(10);
      await tester.pump();
      final second = mosaic.jumpToIndex(2000);
      await tester.pumpAndSettle();
      await first;
      await second;
      expect(rectOf(tester, 2000).top, closeTo(0, 0.5));
    });

    testWidgets('jumpToIndex lands on items never built before', (
      tester,
    ) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            layout: const MosaicLayout.masonry(),
            columns: const MosaicColumns.count(3),
            rowGap: 8,
            itemCount: 3000,
            itemBuilder: (_, i) => box(i, varied(i)),
          ),
        ),
      );
      final done = mosaic.jumpToIndex(1500);
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 1500).top, closeTo(0, 0.5));

      final back = mosaic.jumpToIndex(40);
      await tester.pumpAndSettle();
      await back;
      expect(rectOf(tester, 40).top, closeTo(0, 0.5));
    });

    testWidgets('animateToIndex centres the item', (tester) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            itemCount: 400,
            itemBuilder: (_, i) => box(i, varied(i)),
          ),
        ),
      );
      final done = mosaic.animateToIndex(
        250,
        duration: const Duration(milliseconds: 300),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 250).center.dy, closeTo(300, 0.5));
    });

    testWidgets('accounts for slivers before the grid', (tester) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 700)),
              SliverMosaicGrid.builder(
                controller: mosaic,
                itemCount: 200,
                itemBuilder: (_, i) => box(i, varied(i)),
              ),
            ],
          ),
        ),
      );
      final done = mosaic.jumpToIndex(120);
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 120).top, closeTo(0, 0.5));
    });

    testWidgets('does nothing when detached', (tester) async {
      final mosaic = MosaicController();
      expect(mosaic.isAttached, isFalse);
      await mosaic.jumpToIndex(3);
      await mosaic.animateToIndex(3, duration: const Duration(seconds: 1));
    });

    testWidgets('passes to the grid that replaces its own', (tester) async {
      final mosaic = MosaicController();
      Future<void> pumpKey(int key) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            key: ValueKey<int>(key),
            padding: EdgeInsets.zero,
            controller: mosaic,
            itemCount: 300,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await pumpKey(1);
      // The new grid mounts before the old one is disposed.
      await pumpKey(2);
      expect(tester.takeException(), isNull);
      expect(mosaic.isAttached, isTrue);

      final done = mosaic.jumpToIndex(200);
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 200).top, closeTo(0, 0.5));

      await tester.pumpWidget(const SizedBox());
      expect(mosaic.isAttached, isFalse);
    });

    testWidgets('a drag during animateToIndex stops it', (tester) async {
      final mosaic = MosaicController();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            scrollController: controller,
            columns: const MosaicColumns.count(1),
            itemCount: 200,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      final done = mosaic.animateToIndex(
        150,
        duration: const Duration(seconds: 1),
      );
      for (var k = 0; k < 20; k++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final grabbedAt = controller.offset;
      expect(grabbedAt, greaterThan(0));

      final gesture = await tester.startGesture(const Offset(150, 300));
      for (var k = 0; k < 5; k++) {
        await gesture.moveBy(const Offset(0, 40));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      await done;
      // The view stays where the user took it, not at item 150.
      expect(controller.offset, lessThan(grabbedAt));
      expect(isBuilt(150), isFalse);
    });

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
                itemBuilder: (_, i) => box(i, 100),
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
            itemBuilder: (_, i) => box(i, 100),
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
              itemBuilder: (_, i) => box(i, 100),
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
          return box(i, 100);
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
              itemBuilder: (_, i) => box(i, 100),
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
            itemBuilder: (_, i) => box(i, 100),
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
                itemBuilder: (_, i) => box(i, 100),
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

    testWidgets('jumpToIndex works while the grid is still flinging', (
      tester,
    ) async {
      final mosaic = MosaicController();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            scrollController: controller,
            itemCount: 1000,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await tester.fling(find.byType(MosaicGrid), const Offset(0, -400), 3000);
      await tester.pump(const Duration(milliseconds: 50)); // still moving
      final done = mosaic.jumpToIndex(0);
      await tester.pumpAndSettle();
      await done;
      expect(controller.offset, 0);
    });

    testWidgets('animateToIndex works while the grid is still flinging', (
      tester,
    ) async {
      final mosaic = MosaicController();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            scrollController: controller,
            itemCount: 1000,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await tester.fling(find.byType(MosaicGrid), const Offset(0, -400), 3000);
      await tester.pump(const Duration(milliseconds: 50)); // still moving
      final done = mosaic.animateToIndex(
        0,
        duration: const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      await done;
      expect(controller.offset, 0);
    });

    testWidgets('a mouse wheel while measuring stops the jump', (tester) async {
      final mosaic = MosaicController();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            scrollController: controller,
            itemCount: 2000,
            itemBuilder: (_, i) {
              // 1 ms per tile, so reaching item 600 takes many frames.
              final watch = Stopwatch()..start();
              while (watch.elapsedMicroseconds < 1000) {}
              return box(i, 100);
            },
          ),
        ),
      );
      final done = mosaic.jumpToIndex(600);
      await tester.pump();
      final mouse = TestPointer(1, PointerDeviceKind.mouse)
        ..hover(const Offset(150, 300));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
      await tester.pump();
      expect(controller.offset, 120);
      await tester.pumpAndSettle();
      await done;
      expect(controller.offset, 120);
    });

    testWidgets('a jump replaces a drag that began before it', (tester) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            itemCount: 300,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      final gesture = await tester.startGesture(const Offset(150, 300));
      await gesture.moveBy(const Offset(0, -100));
      await tester.pump();
      final done = mosaic.jumpToIndex(100);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -100));
      await gesture.up();
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 100).top, closeTo(0, 0.5));
    });

    testWidgets('an index outside the grid is a RangeError', (tester) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            controller: mosaic,
            itemCount: 3,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await expectLater(mosaic.jumpToIndex(-1), throwsRangeError);
      final past = expectLater(mosaic.jumpToIndex(3), throwsRangeError);
      await tester.pump();
      await past;
    });

    for (final direction in TextDirection.values) {
      testWidgets('jumps in a horizontal ${direction.name} grid', (
        tester,
      ) async {
        final mosaic = MosaicController();
        await tester.pumpWidget(
          harness(
            textDirection: direction,
            MosaicGrid.builder(
              padding: EdgeInsets.zero,
              scrollDirection: Axis.horizontal,
              controller: mosaic,
              itemCount: 200,
              itemBuilder: (_, i) => box(i, varied(i), axis: Axis.horizontal),
            ),
          ),
        );
        final done = mosaic.jumpToIndex(120);
        await tester.pumpAndSettle();
        await done;
        final rect = rectOf(tester, 120);
        direction == TextDirection.ltr
            ? expect(rect.left, closeTo(0, 0.5))
            : expect(rect.right, closeTo(300, 0.5));
      });
    }

    testWidgets('a new controller on the same grid takes over', (tester) async {
      final first = MosaicController();
      final second = MosaicController();
      Future<void> pumpGrid(MosaicController controller) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: controller,
            itemCount: 300,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await pumpGrid(first);
      await pumpGrid(second);
      expect(first.isAttached, isFalse);
      final done = second.jumpToIndex(200);
      await tester.pumpAndSettle();
      await done;
      expect(rectOf(tester, 200).top, closeTo(0, 0.5));
    });

    testWidgets('a scroll by the app during animateToIndex wins', (
      tester,
    ) async {
      final mosaic = MosaicController();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            controller: mosaic,
            scrollController: controller,
            itemCount: 300,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      final done = mosaic.animateToIndex(
        200,
        duration: const Duration(seconds: 1),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      controller.jumpTo(500);
      await tester.pumpAndSettle();
      await done;
      expect(controller.offset, 500);
    });

    testWidgets('a jump completes when its grid goes away', (tester) async {
      final mosaic = MosaicController();
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            controller: mosaic,
            itemCount: 3000,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      var completed = false;
      final done = mosaic.jumpToIndex(2000).then((_) => completed = true);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(completed, isTrue);
      await done;
    });
  });

  group('MosaicGrid', () {
    testWidgets('a header, footer or padding that comes and goes keeps tiles', (
      tester,
    ) async {
      final inits = <int, int>{};
      Future<void> pumpGrid({
        Widget? header,
        Widget? footer,
        EdgeInsets? padding = EdgeInsets.zero,
      }) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: padding,
            header: header,
            footer: footer,
            addAutomaticKeepAlives: false,
            itemCount: 20,
            itemBuilder: (_, i) => _Counted(i, 100, inits),
          ),
        ),
      );
      await pumpGrid();
      await pumpGrid(footer: const SizedBox(height: 50));
      await pumpGrid(header: const SizedBox(height: 50));
      await pumpGrid(padding: null);
      await pumpGrid();
      expect(inits[0], 1);
    });

    testWidgets('fires again for a list emptied and refilled to its length', (
      tester,
    ) async {
      var calls = 0;
      Future<void> pumpCount(int count) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            onEndReached: () => calls += 1,
            itemCount: count,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await pumpCount(2); // one row in a 600 px view
      await tester.pump();
      expect(calls, 1);

      // A refresh clears the list, and the new first page is as long.
      await pumpCount(0);
      await tester.pump();
      await pumpCount(2);
      await tester.pump();
      expect(calls, 2);
    });

    testWidgets('header and footer scroll with the tiles', (tester) async {
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            header: const SizedBox(key: ValueKey('header'), height: 50),
            footer: const SizedBox(key: ValueKey('footer'), height: 30),
            itemCount: 4,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      expect(tester.getRect(find.byKey(const ValueKey('header'))).top, 0);
      expect(rectOf(tester, 0).top, 50);
      expect(rectOf(tester, 2).top, 150);
      expect(tester.getRect(find.byKey(const ValueKey('footer'))).top, 250);
    });

    testWidgets('onEndReached fires once per item count', (tester) async {
      var calls = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpCount(int count) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            endReachedThreshold: 100,
            onEndReached: () => calls += 1,
            itemCount: count,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await pumpCount(0);
      await tester.pump();
      expect(calls, 0, reason: 'never for an empty grid');

      await pumpCount(20); // 10 rows, 1000 px in a 600 px viewport
      await tester.pump();
      expect(calls, 0);

      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(calls, 1);
      controller.jumpTo(controller.position.maxScrollExtent - 10);
      await tester.pump();
      expect(calls, 1);

      await pumpCount(30);
      await tester.pump();
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(calls, 2);
    });

    testWidgets('fires right away when the first page does not fill the view', (
      tester,
    ) async {
      var calls = 0;
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            onEndReached: () => calls += 1,
            itemCount: 2,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await tester.pump();
      expect(calls, 1);
    });

    testWidgets('fires again when a new page still does not fill the view', (
      tester,
    ) async {
      var calls = 0;
      Future<void> pumpCount(int count) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            onEndReached: () => calls += 1,
            itemCount: count,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await pumpCount(2); // one row, 100 px in a 600 px viewport
      await tester.pump();
      expect(calls, 1);

      // Two rows: still nothing to scroll, so no scroll metric changes.
      await pumpCount(3);
      await tester.pump();
      expect(calls, 2);
    });

    testWidgets('a new page that fills the view waits for the end', (
      tester,
    ) async {
      var calls = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpCount(int count) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            endReachedThreshold: 100,
            onEndReached: () => calls += 1,
            itemCount: count,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await pumpCount(2);
      await tester.pump();
      expect(calls, 1);

      await pumpCount(20); // 1000 px: now there is somewhere to scroll
      await tester.pump();
      expect(calls, 1);

      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(calls, 2);
    });

    testWidgets('scrolling away from the end re-arms it for the same count', (
      tester,
    ) async {
      var calls = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpList(String name) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            endReachedThreshold: 100,
            onEndReached: () => calls += 1,
            itemCount: 20,
            itemBuilder: (_, i) =>
                SizedBox(key: ValueKey('$name $i'), height: 100),
          ),
        ),
      );
      await pumpList('first search');
      await tester.pump();
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(calls, 1);

      // A new search whose first page has as many items as the old list.
      await pumpList('second search');
      controller.jumpTo(0);
      await tester.pump();
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(calls, 2);
    });

    testWidgets('a new endReachedKey checks the end again', (tester) async {
      var calls = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpList(String search) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            endReachedThreshold: 100,
            endReachedKey: search,
            onEndReached: () => calls += 1,
            itemCount: 20,
            itemBuilder: (_, i) =>
                SizedBox(key: ValueKey('$search $i'), height: 100),
          ),
        ),
      );
      await pumpList('first search');
      await tester.pump();
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(calls, 1);

      // Replaced in place: same length, and the view never leaves the end.
      await pumpList('second search');
      await tester.pump();
      expect(calls, 2);

      await pumpList('second search');
      await tester.pump();
      expect(calls, 2, reason: 'the same key does not ask twice');
    });

    testWidgets('children constructor', (tester) async {
      await tester.pumpWidget(
        harness(
          MosaicGrid(
            padding: EdgeInsets.zero,
            children: [for (var i = 0; i < 3; i++) box(i, 10.0 * (i + 1))],
          ),
        ),
      );
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 0, 150, 20));
      expect(rectOf(tester, 2), const Rect.fromLTWH(0, 20, 150, 30));
    });

    testWidgets(
      'fires when the callback is set while the view sits at the end',
      (tester) async {
        var calls = 0;
        Future<void> pumpGrid({required bool online}) => tester.pumpWidget(
          harness(
            MosaicGrid.builder(
              padding: EdgeInsets.zero,
              onEndReached: online ? () => calls += 1 : null,
              itemCount: 2, // one row, nothing to scroll
              itemBuilder: (_, i) => box(i, 100),
            ),
          ),
        );
        await pumpGrid(online: false);
        await tester.pump();
        expect(calls, 0);

        await pumpGrid(online: true);
        await tester.pump();
        expect(calls, 1);

        // Set again for the same item count: that page was already asked for.
        await pumpGrid(online: false);
        await pumpGrid(online: true);
        await tester.pump();
        expect(calls, 1);
      },
    );

    test('rejects negative gaps and thresholds', () {
      Widget tile(BuildContext context, int i) => box(i, 10);
      final grids = <Widget Function()>[
        () =>
            MosaicGrid.builder(itemCount: 1, itemBuilder: tile, columnGap: -1),
        () => MosaicGrid.builder(itemCount: 1, itemBuilder: tile, rowGap: -1),
        () => MosaicGrid.builder(
          itemCount: 1,
          itemBuilder: tile,
          endReachedThreshold: -1,
        ),
        () => MosaicGrid(columnGap: -1, children: const []),
        () => MosaicGrid(rowGap: -1, children: const []),
        () => MosaicGrid(endReachedThreshold: -1, children: const []),
      ];
      for (final grid in grids) {
        expect(grid, throwsAssertionError);
      }
    });

    testWidgets('pads along the scroll axis from MediaQuery by default', (
      tester,
    ) async {
      EdgeInsets? seen;
      Future<void> pumpGrid(Axis axis) => tester.pumpWidget(
        harness(
          MediaQuery(
            data: const MediaQueryData(
              padding: EdgeInsets.fromLTRB(10, 20, 30, 40),
            ),
            child: MosaicGrid.builder(
              key: ValueKey(axis), // a fresh grid for each axis
              scrollDirection: axis,
              itemCount: 4,
              itemBuilder: (context, i) {
                if (i == 0) {
                  seen = MediaQuery.paddingOf(context);
                }
                return box(i, 50, axis: axis);
              },
            ),
          ),
        ),
      );

      await pumpGrid(Axis.vertical);
      expect(rectOf(tester, 0), const Rect.fromLTWH(0, 20, 150, 50));
      expect(seen, const EdgeInsets.fromLTRB(10, 0, 30, 0));

      await pumpGrid(Axis.horizontal);
      expect(rectOf(tester, 0), const Rect.fromLTWH(10, 0, 50, 300));
      expect(seen, const EdgeInsets.fromLTRB(0, 20, 0, 40));
    });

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
            itemBuilder: (_, i) => box(i, 100),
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
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await pumpGrid(EdgeInsets.zero);
      await pumpGrid(null);
      expect(headerInits, 1);
    });

    // At 100 px, the band built before the jump already reaches past the
    // threshold; at 400 px it does not.
    for (final threshold in [100.0, 400.0]) {
      testWidgets(
        'threshold $threshold waits for the real end, not an estimate',
        (tester) async {
          var calls = 0;
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            harness(
              MosaicGrid.builder(
                padding: EdgeInsets.zero,
                scrollController: controller,
                endReachedThreshold: threshold,
                onEndReached: () => calls += 1,
                itemCount: 400,
                itemBuilder: (_, i) => box(i, i < 50 ? 50 : 500),
              ),
            ),
          );
          controller.jumpTo(controller.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(controller.position.extentAfter, greaterThan(400));
          expect(calls, 0);
        },
      );
    }

    testWidgets('a threshold past the cache extent still fires in time', (
      tester,
    ) async {
      var calls = 0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            scrollController: controller,
            columns: const MosaicColumns.count(1),
            endReachedThreshold: 2000,
            onEndReached: () => calls += 1,
            itemCount: 100, // 10,000 px
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      controller.jumpTo(7300); // 2,100 px from the end
      await tester.pumpAndSettle();
      expect(calls, 0);
      controller.jumpTo(7500); // 1,900 px from the end
      await tester.pumpAndSettle();
      expect(calls, 1);
    });

    testWidgets('a scroll view inside a tile does not ask for a page', (
      tester,
    ) async {
      var calls = 0;
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(1),
            onEndReached: () => calls += 1,
            endReachedThreshold: 100,
            itemCount: 8, // all measured, 200 px past the view
            itemBuilder: (_, i) => SizedBox(
              height: 100,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [for (var k = 0; k < 9; k++) box(100 + k, 100)],
              ),
            ),
          ),
        ),
      );
      await tester.drag(find.byType(ListView).first, const Offset(-900, 0));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });

    testWidgets('tiles keep their state when keyed items are reordered', (
      tester,
    ) async {
      final inits = <int, int>{};
      Widget tile(int id) =>
          KeyedSubtree(key: ValueKey('id $id'), child: _Counted(id, 50, inits));
      Future<void> pumpBuilder(List<int> ids) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            itemCount: ids.length,
            addAutomaticKeepAlives: false,
            findItemIndexCallback: (key) {
              final i = ids.indexWhere((id) => key == ValueKey('id $id'));
              return i < 0 ? null : i;
            },
            itemBuilder: (_, i) => tile(ids[i]),
          ),
        ),
      );
      Future<void> pumpChildren(List<int> ids) => tester.pumpWidget(
        harness(
          MosaicGrid(
            addAutomaticKeepAlives: false,
            children: [for (final id in ids) tile(id)],
          ),
        ),
      );
      for (final pump in [pumpBuilder, pumpChildren]) {
        inits.clear();
        await tester.pumpWidget(const SizedBox());
        await pump([0, 1, 2, 3, 4, 5]);
        await pump([5, 0, 1, 2, 3, 4]);
        expect(inits, {for (var id = 0; id < 6; id++) id: 1});
      }
    });

    testWidgets('forwards its scroll view parameters', (tester) async {
      const physics = NeverScrollableScrollPhysics();
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            reverse: true,
            primary: false,
            physics: physics,
            restorationId: 'grid',
            clipBehavior: Clip.none,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            itemCount: 7,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      final view = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(view.reverse, isTrue);
      expect(view.primary, isFalse);
      expect(view.physics, physics);
      expect(view.restorationId, 'grid');
      expect(view.clipBehavior, Clip.none);
      expect(
        view.keyboardDismissBehavior,
        ScrollViewKeyboardDismissBehavior.onDrag,
      );
      expect(view.semanticChildCount, 7);
    });

    for (final builder in [true, false]) {
      final name = builder ? 'MosaicGrid.builder' : 'MosaicGrid';
      MosaicGrid grid({
        double? cacheExtent,
        HitTestBehavior hitTestBehavior = HitTestBehavior.opaque,
        int? semanticChildCount,
      }) => builder
          ? MosaicGrid.builder(
              columns: const MosaicColumns.count(1),
              cacheExtent: cacheExtent,
              hitTestBehavior: hitTestBehavior,
              semanticChildCount: semanticChildCount,
              itemCount: 20,
              itemBuilder: (_, i) => box(i, 100),
            )
          : MosaicGrid(
              columns: const MosaicColumns.count(1),
              cacheExtent: cacheExtent,
              hitTestBehavior: hitTestBehavior,
              semanticChildCount: semanticChildCount,
              children: [for (var i = 0; i < 20; i++) box(i, 100)],
            );
      CustomScrollView view(WidgetTester tester) =>
          tester.widget(find.byType(CustomScrollView));

      testWidgets('$name builds tiles as far as cacheExtent', (tester) async {
        // Tiles past the view are offstage, which finders skip by default.
        bool isLaidOut(int index) => find
            .byKey(ValueKey<int>(index), skipOffstage: false)
            .evaluate()
            .isNotEmpty;

        // The 600 px view ends at item 5.
        await tester.pumpWidget(harness(grid(cacheExtent: 50)));
        expect(isLaidOut(6), isTrue);
        expect(isLaidOut(7), isFalse);

        await tester.pumpWidget(harness(grid(cacheExtent: 850)));
        expect(isLaidOut(14), isTrue);
        expect(isLaidOut(15), isFalse);
      });

      testWidgets('$name forwards hitTestBehavior', (tester) async {
        await tester.pumpWidget(harness(grid()));
        expect(view(tester).hitTestBehavior, HitTestBehavior.opaque);

        await tester.pumpWidget(
          harness(grid(hitTestBehavior: HitTestBehavior.translucent)),
        );
        expect(view(tester).hitTestBehavior, HitTestBehavior.translucent);
      });

      testWidgets('$name announces itemCount unless semanticChildCount is '
          'given', (tester) async {
        await tester.pumpWidget(harness(grid()));
        expect(view(tester).semanticChildCount, 20);

        await tester.pumpWidget(harness(grid(semanticChildCount: 5)));
        expect(view(tester).semanticChildCount, 5);
      });
    }

    testWidgets('wraps tiles as asked', (tester) async {
      Finder inGrid(Type type) => find.descendant(
        of: find.byType(SliverMosaicGrid),
        matching: find.byType(type),
      );
      for (final wrapped in [true, false]) {
        await tester.pumpWidget(
          harness(
            MosaicGrid.builder(
              addAutomaticKeepAlives: wrapped,
              addRepaintBoundaries: wrapped,
              addSemanticIndexes: wrapped,
              itemCount: 3,
              itemBuilder: (_, i) => box(i, 100),
            ),
          ),
        );
        final count = wrapped ? findsNWidgets(3) : findsNothing;
        expect(inGrid(AutomaticKeepAlive), count);
        expect(inGrid(RepaintBoundary), count);
        expect(inGrid(IndexedSemantics), count);
      }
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
                itemBuilder: (_, i) => _Counted(i, 100, inits),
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
                itemBuilder: (_, i) => _Counted(i, 100, inits),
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

    testWidgets('a tile that changes size keeps what was measured after it', (
      tester,
    ) async {
      for (final layout in const [
        MosaicLayout.rows(),
        MosaicLayout.masonry(),
      ]) {
        var built = 0;
        final mosaic = MosaicController();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final first = ValueNotifier<double>(100);
        addTearDown(first.dispose);
        await tester.pumpWidget(
          harness(
            MosaicGrid.builder(
              key: ValueKey(layout),
              padding: EdgeInsets.zero,
              layout: layout,
              columns: const MosaicColumns.count(1),
              controller: mosaic,
              scrollController: controller,
              itemCount: 1000,
              itemBuilder: (_, i) {
                built += 1;
                return i == 0
                    ? ValueListenableBuilder<double>(
                        valueListenable: first,
                        builder: (_, h, _) => SizedBox(height: h),
                      )
                    : box(i, varied(i));
              },
            ),
          ),
        );
        Future<void> jump(int index) async {
          final done = mosaic.jumpToIndex(index);
          await tester.pumpAndSettle();
          await done;
        }

        await jump(999);
        await jump(0);
        final extent = controller.position.maxScrollExtent;

        first.value = 180;
        await tester.pump();
        expect(controller.position.maxScrollExtent, closeTo(extent + 80, 1e-6));
        built = 0;
        await jump(800);
        expect(built, lessThan(100));
        expect(rectOf(tester, 800).top, closeTo(0, 0.5));
      }
    });

    testWidgets('the next sliver stays off the grid during a long jump', (
      tester,
    ) async {
      const after = ValueKey<String>('after');
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        harness(
          pinnedCacheSlivers(controller, [
            SliverMosaicGrid.builder(
              itemCount: 2000,
              itemBuilder: (_, i) => _Slow(child: box(i, 100)),
            ),
            const SliverToBoxAdapter(child: SizedBox(key: after, height: 50)),
          ]),
        ),
      );
      controller.jumpTo(50000);
      await tester.pump(); // only a slice is measured
      expect(isBuilt(1000), isFalse);
      expect(find.byKey(after), findsNothing);
    });

    group('under a PageStorageKey, a grid that comes back', () {
      late PageStorageBucket bucket;
      late int built;
      setUp(() {
        bucket = PageStorageBucket();
        built = 0;
      });

      Widget slow(int i, double extent) {
        built += 1;
        return _Slow(child: box(i, extent));
      }

      Future<void> pump(WidgetTester tester, Widget child) =>
          tester.pumpWidget(harness(PageStorage(bucket: bucket, child: child)));

      Future<void> pumpGrid(
        WidgetTester tester, {
        MosaicController? mosaic,
        MosaicLayout layout = const MosaicLayout.rows(),
        Key? key = const PageStorageKey<String>('grid'),
        Object? query,
        Widget? header,
        int itemCount = 2000,
        double Function(int index) extent = varied,
      }) => pump(
        tester,
        MosaicGrid.builder(
          key: key,
          padding: EdgeInsets.zero,
          layout: layout,
          controller: mosaic,
          header: header,
          endReachedKey: query,
          itemCount: itemCount,
          itemBuilder: (_, i) => slow(i, extent(i)),
        ),
      );

      Future<void> leaveAt(
        WidgetTester tester,
        MosaicController mosaic,
        int index,
      ) async {
        final done = mosaic.jumpToIndex(index);
        await tester.pumpAndSettle();
        await done;
        built = 0;
      }

      for (final layout in const [
        MosaicLayout.rows(),
        MosaicLayout.masonry(),
      ]) {
        testWidgets('shows its tiles in the first frame: $layout', (
          tester,
        ) async {
          final mosaic = MosaicController();
          await pumpGrid(tester, mosaic: mosaic, layout: layout);
          await leaveAt(tester, mosaic, 1200);
          final before = rectOf(tester, 1200);

          await pump(tester, const SizedBox());
          await pumpGrid(tester, layout: layout);
          expect(rectOf(tester, 1200), before);
          expect(built, lessThan(60));

          // Again, now from the record of a grid that had one itself, and
          // with a header, which does not make it another grid.
          await pump(tester, const SizedBox());
          await pumpGrid(
            tester,
            layout: layout,
            header: const SizedBox(height: 10),
          );
          expect(rectOf(tester, 1200), before.translate(0, 10));
        });
      }

      testWidgets('measures again the tiles that changed size', (tester) async {
        final mosaic = MosaicController();
        await pumpGrid(tester, mosaic: mosaic);
        await leaveAt(tester, mosaic, 1200);
        final top = rectOf(tester, 1200).top;

        await pump(tester, const SizedBox());
        await pumpGrid(tester, extent: (_) => 70);
        expect(rectOf(tester, 1200), Rect.fromLTWH(0, top, 150, 70));
        expect(rectOf(tester, 1202).top, top + 70);
      });

      testWidgets('copes with a list that got shorter', (tester) async {
        final mosaic = MosaicController();
        await pumpGrid(tester, mosaic: mosaic);
        await leaveAt(tester, mosaic, 1200);

        await pump(tester, const SizedBox());
        await pumpGrid(tester, itemCount: 1000);
        await tester.pumpAndSettle(); // the restored offset is past the end
        expect(
          math.max(rectOf(tester, 998).bottom, rectOf(tester, 999).bottom),
          closeTo(600, 0.5),
        );
      });

      testWidgets('drops what it kept if the list is another one', (
        tester,
      ) async {
        final mosaic = MosaicController();
        await pumpGrid(tester, mosaic: mosaic, query: 'a');
        await leaveAt(tester, mosaic, 1200);

        await pump(tester, const SizedBox());
        await pumpGrid(tester, query: 'b');
        expect(isBuilt(1200), isFalse); // still measuring its way there
      });

      testWidgets('keeps nothing without the key', (tester) async {
        final mosaic = MosaicController();
        await pumpGrid(tester, key: null, mosaic: mosaic);
        await leaveAt(tester, mosaic, 1200);

        await pump(tester, const SizedBox());
        await pumpGrid(tester, key: null, mosaic: mosaic);
        expect(rectOf(tester, 0).top, 0);
        mosaic.jumpToIndex(1200).ignore();
        await tester.pump();
        expect(mosaic.isAttached, isTrue);
        expect(isBuilt(1200), isFalse);
      });

      testWidgets('does not mix with one inside a tile', (tester) async {
        final mosaic = MosaicController();
        // Without a key of its own, its offset would take the outer one's
        // place, as in any scroll view.
        final inner = ScrollController(keepScrollOffset: false);
        addTearDown(inner.dispose);
        Future<void> pumpNested() => pump(
          tester,
          MosaicGrid.builder(
            key: const PageStorageKey<String>('outer'),
            padding: EdgeInsets.zero,
            controller: mosaic,
            itemCount: 2000,
            itemBuilder: (_, i) => i == 1201
                ? SizedBox(
                    height: 100,
                    child: MosaicGrid(
                      scrollController: inner,
                      scrollDirection: Axis.horizontal,
                      children: const [SizedBox(width: 20)],
                    ),
                  )
                : slow(i, 100),
          ),
        );
        await pumpNested();
        await leaveAt(tester, mosaic, 1200);
        final before = rectOf(tester, 1200);

        await pump(tester, const SizedBox());
        await pumpNested();
        expect(rectOf(tester, 1200), before);
      });

      testWidgets('does not mix with another grid of the scroll view', (
        tester,
      ) async {
        final mosaic = MosaicController();
        Future<void> pumpGrids() => pump(
          tester,
          CustomScrollView(
            key: const PageStorageKey<String>('grids'),
            slivers: [
              SliverMosaicGrid.builder(
                itemCount: 600,
                itemBuilder: (_, i) => slow(-1 - i, 50),
              ),
              SliverMosaicGrid.builder(
                controller: mosaic,
                itemCount: 2000,
                itemBuilder: (_, i) => slow(i, 100),
              ),
            ],
          ),
        );
        await pumpGrids();
        await leaveAt(tester, mosaic, 1200);
        final before = rectOf(tester, 1200);

        await pump(tester, const SizedBox());
        await pumpGrids();
        expect(rectOf(tester, 1200), before);
        expect(built, lessThan(60));
      });

      testWidgets('with a key of its own, may move among the slivers', (
        tester,
      ) async {
        final mosaic = MosaicController();
        Future<void> pumpGrids({bool banner = false}) => pump(
          tester,
          CustomScrollView(
            key: const PageStorageKey<String>('grids'),
            slivers: [
              if (banner) const SliverToBoxAdapter(child: SizedBox(height: 10)),
              SliverMosaicGrid.builder(
                key: const PageStorageKey<String>('first'),
                itemCount: 600,
                itemBuilder: (_, i) => slow(-1 - i, 50),
              ),
              SliverMosaicGrid.builder(
                key: const PageStorageKey<String>('second'),
                controller: mosaic,
                itemCount: 2000,
                itemBuilder: (_, i) => slow(i, 100),
              ),
            ],
          ),
        );
        await pumpGrids();
        await leaveAt(tester, mosaic, 1200);
        final before = rectOf(tester, 1200);

        await pump(tester, const SizedBox());
        await pumpGrids(banner: true);
        expect(rectOf(tester, 1200), before.translate(0, 10));
        expect(built, lessThan(60));
      });
    });

    testWidgets('a new layout is applied to a grid on screen', (tester) async {
      Future<void> pumpLayout(MosaicLayout layout) => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            layout: layout,
            itemCount: 4,
            itemBuilder: (_, i) => box(i, i.isEven ? 100 : 40),
          ),
        ),
      );
      await pumpLayout(const MosaicLayout.rows());
      expect(rectOf(tester, 2), const Rect.fromLTWH(0, 100, 150, 100));
      await pumpLayout(const MosaicLayout.masonry());
      expect(rectOf(tester, 2), const Rect.fromLTWH(150, 40, 150, 100));
    });

    testWidgets('a stretched tile that outgrows its row is held to it', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            itemCount: 2,
            itemBuilder: (_, i) =>
                i == 0 ? const _Greedy(key: ValueKey<int>(0)) : box(i, 100),
          ),
        ),
      );
      expect(rectOf(tester, 0).height, 100);
    });
  });

  group('spans and extents', () {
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
                itemBuilder: (_, i) => _Counted(i, 100, inits),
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

    testWidgets('a rebuild re-reads spans from the same function', (
      tester,
    ) async {
      var wide = true;
      int span(int i) => wide ? 2 : 1;
      final columnSpan = span; // the same function object in every build
      Future<void> pumpGrid() => tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columns: const MosaicColumns.count(3),
            columnSpan: columnSpan,
            itemCount: 300,
            itemBuilder: (_, i) => box(i, 100),
          ),
        ),
      );
      await pumpGrid();
      expect(rectOf(tester, 0).width, 200);
      wide = false;
      await pumpGrid();
      expect(rectOf(tester, 0).width, 100);
    });

    testWidgets('spans below 1 and gaps wider than the grid are safe', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            padding: EdgeInsets.zero,
            columnSpan: (i) => -i,
            itemCount: 3,
            itemBuilder: (_, i) => box(i, 10),
          ),
        ),
      );
      expect(rectOf(tester, 1), const Rect.fromLTWH(150, 0, 150, 10));
      expect(rectOf(tester, 2), const Rect.fromLTWH(0, 10, 150, 10));

      await tester.pumpWidget(
        harness(
          MosaicGrid.builder(
            columnGap: 1000,
            itemCount: 3,
            itemBuilder: (_, i) => box(i, 10),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('items inserted or removed above the view', () {
    late ScrollController controller;
    final inits = <int, int>{};

    // Items are ids; negative ids have no key.
    Future<void> pump(
      WidgetTester tester,
      List<int> ids, {
      MosaicLayout layout = const MosaicLayout.rows(),
      int columns = 2,
      bool find = true,
      bool children = false,
      double Function(int id) extent = varied,
    }) {
      Widget tile(int id) => KeyedSubtree(
        key: id < 0 ? null : ValueKey('id $id'),
        child: _Counted(id, extent(id), inits),
      );
      return tester.pumpWidget(
        harness(
          children
              ? MosaicGrid(
                  padding: EdgeInsets.zero,
                  scrollController: controller,
                  layout: layout,
                  columns: MosaicColumns.count(columns),
                  children: [for (final id in ids) tile(id)],
                )
              : MosaicGrid.builder(
                  padding: EdgeInsets.zero,
                  scrollController: controller,
                  layout: layout,
                  columns: MosaicColumns.count(columns),
                  itemCount: ids.length,
                  findItemIndexCallback: find
                      ? (key) {
                          final i = ids.indexWhere(
                            (id) => key == ValueKey('id $id'),
                          );
                          return i < 0 ? null : i;
                        }
                      : null,
                  itemBuilder: (_, i) => tile(ids[i]),
                ),
        ),
      );
    }

    // The first visible item, in list order, and where it is.
    (int, double) firstVisible(WidgetTester tester, List<int> ids) {
      for (final id in ids) {
        if (isBuilt(id) && rectOf(tester, id).bottom > 0) {
          return (id, rectOf(tester, id).top);
        }
      }
      fail('nothing is visible');
    }

    final list = [for (var id = 0; id < 200; id++) id];
    List<int> added(int count) => [for (var i = 0; i < count; i++) 1000 + i];

    setUp(() {
      controller = ScrollController();
      inits.clear();
    });
    tearDown(() => controller.dispose());

    for (final layout in const [MosaicLayout.rows(), MosaicLayout.masonry()]) {
      for (final (name, edit) in <(String, List<int> Function(int first))>[
        ('4 inserted at the start', (_) => [...added(4), ...list]),
        ('3 inserted at the start', (_) => [...added(3), ...list]),
        ('60 inserted at the start', (_) => [...added(60), ...list]),
        (
          '5 inserted right before it',
          (first) => [...list.take(first), ...added(5), ...list.skip(first)],
        ),
        ('4 removed from the start', (_) => list.sublist(4)),
        (
          '3 removed right before it',
          (first) => [...list.take(first - 3), ...list.skip(first)],
        ),
        (
          'every other one removed',
          (first) => [
            for (final id in list)
              if (id.isEven == first.isEven) id,
          ],
        ),
        (
          'one moved from below to the start',
          (first) => [first + 4, ...list.where((id) => id != first + 4)],
        ),
      ]) {
        testWidgets('$layout: $name', (tester) async {
          await pump(tester, list, layout: layout);
          controller.jumpTo(2500);
          await tester.pumpAndSettle();
          final (first, top) = firstVisible(tester, list);

          final ids = edit(first);
          await pump(tester, ids, layout: layout);
          expect(rectOf(tester, first).top, closeTo(top, 0.01));
          await tester.pumpAndSettle();
          expect(rectOf(tester, first).top, closeTo(top, 0.01));
          expect(inits[first], 1);

          // Scrolling back measures what came in, and the start is exact.
          controller.jumpTo(300);
          await tester.pumpAndSettle();
          controller.jumpTo(0);
          await tester.pumpAndSettle();
          expect(rectOf(tester, ids.first).topLeft, Offset.zero);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('$layout: the first visible tile itself is removed', (
        tester,
      ) async {
        await pump(tester, list, layout: layout);
        controller.jumpTo(2500);
        await tester.pumpAndSettle();
        final (first, _) = firstVisible(tester, list);
        final ids = [
          ...added(4),
          ...list.where((id) => id != first && id != first + 1),
        ];
        final next = ids.firstWhere(
          (id) =>
              id > first &&
              id < 1000 &&
              isBuilt(id) &&
              rectOf(tester, id).bottom > 0,
        );
        final top = rectOf(tester, next).top;
        await pump(tester, ids, layout: layout);
        await tester.pumpAndSettle();
        expect(rectOf(tester, next).top, closeTo(top, 0.01));
      });
    }

    for (final fit in [MosaicRowFit.center, MosaicRowFit.end]) {
      testWidgets('$fit: a tile that lands in another row stays', (
        tester,
      ) async {
        final layout = MosaicLayout.rows(fit: fit);
        // Item 40 has 60 px to spare next to 41, and 20 px next to 39.
        double extent(int id) => const [40.0, 100.0, 40.0, 60.0][id % 4];
        await pump(tester, list, layout: layout, extent: extent);
        controller.jumpTo(1600);
        await tester.pumpAndSettle();
        final top = rectOf(tester, 40).top;
        expect(top, fit == MosaicRowFit.end ? 60 : 30);
        final ids = [...added(3), ...list];
        await pump(tester, ids, layout: layout, extent: extent);
        expect(rectOf(tester, 40).top, closeTo(top, 0.01));
        await tester.pumpAndSettle();
        expect(rectOf(tester, 40).top, closeTo(top, 0.01));
      });
    }

    testWidgets('keyed children keep the view still too', (tester) async {
      await pump(tester, list, children: true);
      controller.jumpTo(2500);
      await tester.pumpAndSettle();
      final (first, top) = firstVisible(tester, list);
      await pump(tester, [...added(4), ...list], children: true);
      expect(rectOf(tester, first).top, closeTo(top, 0.01));
    });

    testWidgets('a tile without a key does not hold the view', (tester) async {
      // One column, 100 px each; item 20 is a separator without a key.
      final ids = [...list]..[20] = -20;
      double extent(int _) => 100;
      await pump(tester, ids, columns: 1, extent: extent);
      controller.jumpTo(2030);
      await tester.pumpAndSettle();
      expect(rectOf(tester, 21).top, 70);
      await pump(tester, [...added(3), ...ids], columns: 1, extent: extent);
      expect(rectOf(tester, 21).top, 70);
      expect(controller.offset, 2330);
    });

    testWidgets('the view does not follow a tile that moves away', (
      tester,
    ) async {
      double extent(int _) => 100;
      await pump(tester, list, columns: 1, extent: extent);
      controller.jumpTo(2000);
      await tester.pumpAndSettle();
      // To the start, then to the end.
      final rest = [...list]..remove(20);
      await pump(tester, [20, ...rest], columns: 1, extent: extent);
      expect(rectOf(tester, 21).top, 100);
      await pump(
        tester,
        [20, ...rest.where((id) => id != 21), 21],
        columns: 1,
        extent: extent,
      );
      expect(rectOf(tester, 22).top, closeTo(200, 100));
      expect(controller.offset, closeTo(2000, 100));
    });

    testWidgets('a list sorted anew does not move the scroll offset', (
      tester,
    ) async {
      await pump(tester, list, extent: (_) => 100);
      controller.jumpTo(2500);
      await tester.pumpAndSettle();
      await pump(tester, list.reversed.toList(), extent: (_) => 100);
      expect(controller.offset, 2500);
    });

    testWidgets('new items at offset 0 show up', (tester) async {
      await pump(tester, list);
      await pump(tester, [...added(4), ...list]);
      expect(controller.offset, 0);
      expect(rectOf(tester, 1000).top, 0);
    });

    testWidgets('without findItemIndexCallback the offset stays', (
      tester,
    ) async {
      await pump(tester, list, find: false, extent: (_) => 100);
      controller.jumpTo(2000);
      await tester.pumpAndSettle();
      expect(rectOf(tester, 40).top, 0);
      await pump(
        tester,
        [...added(4), ...list],
        find: false,
        extent: (_) => 100,
      );
      expect(controller.offset, 2000);
      expect(rectOf(tester, 40).top, 200);
    });

    testWidgets('together with a new column count', (tester) async {
      await pump(tester, list);
      controller.jumpTo(2500);
      await tester.pumpAndSettle();
      final (first, top) = firstVisible(tester, list);
      await pump(tester, [...added(4), ...list], columns: 3);
      await tester.pumpAndSettle();
      expect(rectOf(tester, first).top, closeTo(top, 0.01));
    });

    testWidgets('a fling goes on from where it was', (tester) async {
      await pump(tester, list, extent: (_) => 100);
      controller.jumpTo(3000);
      await tester.pumpAndSettle();
      await tester.fling(find.byType(MosaicGrid), const Offset(0, -200), 2000);
      await tester.pump(const Duration(milliseconds: 50));
      final (first, top) = firstVisible(tester, list);
      await pump(tester, [...added(4), ...list], extent: (_) => 100);
      expect(rectOf(tester, first).top, closeTo(top, 0.01));
      await tester.pump(const Duration(milliseconds: 16));
      // A frame of the fling, not a jump back over the two new rows.
      expect(rectOf(tester, first).top, inInclusiveRange(top - 60, top));
      await tester.pumpAndSettle();
    });

    testWidgets('a far insertion builds only what is near the view', (
      tester,
    ) async {
      await pump(tester, list);
      controller.jumpTo(2500);
      await tester.pumpAndSettle();
      final built = inits.length;
      await pump(tester, [...added(500), ...list]);
      expect(inits.length - built, lessThan(10));
    });
  });
}

class _CountLayouts extends SingleChildRenderObjectWidget {
  const _CountLayouts({required this.onLayout, super.child});

  final VoidCallback onLayout;

  @override
  _RenderCountLayouts createRenderObject(BuildContext context) =>
      _RenderCountLayouts(onLayout);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCountLayouts renderObject,
  ) {
    renderObject.onLayout = onLayout;
  }
}

class _RenderCountLayouts extends RenderProxyBox {
  _RenderCountLayouts(this.onLayout);

  VoidCallback onLayout;

  @override
  void performLayout() {
    onLayout();
    super.performLayout();
  }
}

class _Counted extends StatefulWidget {
  const _Counted(this.index, this.extent, this.inits);

  final int index;
  final double extent;

  /// How many times each item's state was created.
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
  Widget build(BuildContext context) =>
      SizedBox(key: ValueKey<int>(widget.index), height: widget.extent);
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

/// 50 px tall, but twice any minimum height it is given.
class _Greedy extends LeafRenderObjectWidget {
  const _Greedy({super.key});

  @override
  RenderBox createRenderObject(BuildContext context) => _RenderGreedy();
}

class _RenderGreedy extends RenderBox {
  @override
  void performLayout() => size = constraints.constrain(
    Size(
      constraints.maxWidth,
      constraints.minHeight == 0 ? 50 : constraints.minHeight * 2,
    ),
  );
}
