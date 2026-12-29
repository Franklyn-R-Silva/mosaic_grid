import 'dart:io';

// package:material_ui needs Flutter 3.47; the example still supports 3.32.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosaic_grid/mosaic_grid.dart';
import 'package:mosaic_grid_example/main.dart';

void main() {
  // The default test font is much wider than a real one and overflows alone.
  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      final bytes = File('$fonts/Roboto-$weight.ttf').readAsBytesSync();
      roboto.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await roboto.load();
  });

  Future<void> open(WidgetTester tester, double width, int page) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MosaicGridGallery(home: GalleryShell(initialIndex: page)),
    );
    // Not pumpAndSettle: the catalog's progress indicator never settles.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1)); // the page load's timer
  }

  // The scroll controller the page's grid gets when it is not given one.
  ScrollController primary(WidgetTester tester) =>
      PrimaryScrollController.of(tester.element(find.byType(MosaicGrid)));

  for (final page in [0, 1, 2]) {
    for (final width in [390.0, 1200.0]) {
      testWidgets('page $page fits large text at ${width.round()} px', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await open(tester, width, page);
        expect(find.byType(MosaicGrid), findsOneWidget);
        expect(tester.takeException(), isNull);
        await close(tester);
      });
    }

    testWidgets('page $page has a scroll controller of its own', (
      tester,
    ) async {
      await open(tester, 390, page);
      expect(primary(tester).positions, hasLength(1));
      await close(tester);
    });
  }

  testWidgets('the playground keeps its scroll position across 840 px', (
    tester,
  ) async {
    await open(tester, 1200, 2);
    primary(tester).jumpTo(300);
    await tester.pump();
    tester.view.physicalSize = const Size(800, 844);
    await tester.pump();
    expect(primary(tester).offset, greaterThan(0));
    await close(tester);
  });
}
