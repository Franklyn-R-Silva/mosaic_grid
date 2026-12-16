// Scroll benchmark: frame build and raster times of a fixed-ratio GridView
// and of MosaicGrid in rows and in masonry, 10,000 of the example's cards each.
//
// Run from the example directory, on a device or a desktop, in profile mode:
//
//   flutter drive --profile --endless-trace-buffer \
//     --driver=test_driver/perf_driver.dart \
//     --target=integration_test/scroll_benchmark_test.dart
//
// (add `-d linux`, `-d macos`, ... to pick the device; on a phone, also
// `--no-dds`). Without --endless-trace-buffer the trace keeps only the last
// second or so. On Linux, run it under `LC_ALL=C.UTF-8` when your locale
// writes decimals with a comma: the engine writes the timeline in that
// locale and flutter_driver stops at "0,000000". Each case writes build/<case>.timeline_summary.json; compare
// average_frame_build_time_millis, 90th_percentile_frame_build_time_millis,
// 99th_percentile_frame_build_time_millis and the matching
// *_frame_rasterizer_time_millis. Frame times on shared CI runners are too
// noisy to gate on, so no job runs this.
// package:material_ui needs Flutter 3.47; the example still supports 3.32.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mosaic_grid/mosaic_grid.dart';
import 'package:mosaic_grid_example/main.dart';
import 'package:mosaic_grid_example/src/board_page.dart';
import 'package:mosaic_grid_example/src/catalog_page.dart';
import 'package:mosaic_grid_example/src/sample_data.dart';

const _itemCount = 10000;
const _gap = 10.0;
const _padding = EdgeInsets.all(12);
// One column rule for the GridView and the rows grid, so both show the same
// number of cards per row.
const _columns = MosaicColumns.minExtent(220, maxCount: 6);

final _products = List.generate(_itemCount, Product.sample);
final _notes = List.generate(_itemCount, Note.sample);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Frames come when the engine and the scroll ask for them, as in an app;
  // pumps from the test are ignored, so the waits below are in real time.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.benchmarkLive;

  Future<void> benchmark(
    WidgetTester tester,
    String reportKey,
    Widget grid,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: galleryTheme(Brightness.light),
        home: Scaffold(body: grid),
      ),
    );
    await Future<void>.delayed(const Duration(seconds: 1));
    final scrollable = find.byType(Scrollable).first;

    await binding.traceAction(
      () async {
        for (final dy in [-3000.0, -3000.0, -3000.0, 3000.0, 3000.0, 3000.0]) {
          await tester.fling(scrollable, Offset(0, dy), 6000);
          // Long enough for the fling to come to rest.
          await Future<void>.delayed(const Duration(milliseconds: 2500));
        }
        // Frame build times are on Dart, raster times on Embedder; leaving out
        // the busy API stream keeps the trace small.
      },
      streams: const ['Dart', 'Embedder', 'GC'],
      reportKey: reportKey,
    );
  }

  testWidgets('GridView, fixed childAspectRatio', (tester) async {
    await benchmark(
      tester,
      'gridview',
      LayoutBuilder(
        builder: (context, constraints) => GridView.builder(
          padding: _padding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: _columns.resolve(
              constraints.maxWidth - _padding.horizontal,
              _gap,
            ),
            childAspectRatio: 0.62,
            crossAxisSpacing: _gap,
            mainAxisSpacing: _gap,
          ),
          itemCount: _itemCount,
          itemBuilder: (_, i) => ProductCard(product: _products[i]),
        ),
      ),
    );
  });

  testWidgets('MosaicGrid, rows', (tester) async {
    await benchmark(
      tester,
      'mosaic_rows',
      MosaicGrid.builder(
        padding: _padding,
        columns: _columns,
        columnGap: _gap,
        rowGap: _gap,
        itemCount: _itemCount,
        itemBuilder: (_, i) => ProductCard(product: _products[i]),
      ),
    );
  });

  testWidgets('MosaicGrid, masonry', (tester) async {
    await benchmark(
      tester,
      'mosaic_masonry',
      MosaicGrid.builder(
        padding: _padding,
        layout: const MosaicLayout.masonry(),
        columns: const MosaicColumns.minExtent(160, maxCount: 5),
        columnGap: _gap,
        rowGap: _gap,
        itemCount: _itemCount,
        columnSpan: (i) => _notes[i].pinned ? 99 : 1,
        itemBuilder: (_, i) => NoteCard(note: _notes[i]),
      ),
    );
  });
}
