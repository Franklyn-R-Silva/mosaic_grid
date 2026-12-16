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
Widget pinnedCache(Widget sliver, {ScrollController? controller}) {
  return CustomScrollView(
    controller: controller,
    // scrollCacheExtent needs Flutter 3.41; the package supports 3.32.
    // ignore: deprecated_member_use
    cacheExtent: 250,
    slivers: [sliver],
  );
}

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
