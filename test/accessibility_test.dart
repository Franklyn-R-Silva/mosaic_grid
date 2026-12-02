// package:material_ui needs Flutter 3.47; the package still supports 3.32.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosaic_grid/mosaic_grid.dart';

// Flutter's built-in accessibility guidelines on grids of tappable cards, the
// way the example and the README use the package.

/// A tappable card whose body is [bodyHeight] tall, plus its title.
Widget card(int index, double bodyHeight) => Card(
  margin: EdgeInsets.zero,
  clipBehavior: Clip.antiAlias,
  child: InkWell(
    onTap: () {},
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Product $index'),
          SizedBox(height: bodyHeight),
        ],
      ),
    ),
  ),
);

Future<void> pumpGrid(WidgetTester tester, MosaicGrid grid) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: grid)));
  await tester.pumpAndSettle();
}

Future<void> expectTappableTiles(WidgetTester tester) async {
  // The guidelines pass on an empty tree; make sure the tiles are in it.
  // (Not containsSemantics: deprecated after 3.40, its successor is not in
  // 3.32.)
  final tile = tester.getSemantics(find.text('Product 0')).getSemanticsData();
  expect(tile.label, 'Product 0');
  expect(tile.hasAction(SemanticsAction.tap), isTrue);
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
}

void main() {
  // Odd tiles are only ~36dp tall on their own, under both minimums: they
  // pass because the row stretches them to its tallest tile.
  testWidgets(
    'rows: every tile is labeled and, stretched to its row, meets the '
    'Android and iOS tap targets',
    (tester) async {
      final handle = tester.ensureSemantics();
      await pumpGrid(
        tester,
        MosaicGrid.builder(
          padding: const EdgeInsets.all(16),
          columnGap: 12,
          rowGap: 12,
          itemCount: 6,
          itemBuilder: (_, i) => card(i, i.isEven ? 60 : 0),
        ),
      );

      await expectTappableTiles(tester);
      handle.dispose();
    },
  );

  testWidgets(
    'masonry: every tile, a two-column one too, is labeled and meets the '
    'Android and iOS tap targets',
    (tester) async {
      final handle = tester.ensureSemantics();
      await pumpGrid(
        tester,
        MosaicGrid.builder(
          layout: const MosaicLayout.masonry(),
          columns: const MosaicColumns.count(3),
          padding: const EdgeInsets.all(16),
          columnGap: 12,
          rowGap: 12,
          itemCount: 7,
          columnSpan: (i) => i == 0 ? 2 : 1,
          itemBuilder: (_, i) => card(i, 30.0 + (i * 23) % 70),
        ),
      );

      await expectTappableTiles(tester);
      handle.dispose();
    },
  );

  testWidgets('tile and header text meets the contrast guideline', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpGrid(
      tester,
      MosaicGrid.builder(
        padding: const EdgeInsets.all(16),
        columnGap: 12,
        rowGap: 12,
        header: const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('Catalog'),
        ),
        itemCount: 6,
        itemBuilder: (_, i) => card(i, i.isEven ? 60 : 0),
      ),
    );

    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
