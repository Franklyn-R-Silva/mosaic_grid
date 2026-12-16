// Host side of integration_test/scroll_benchmark_test.dart: writes one
// build/<case>.timeline_summary.json (and the full timeline next to it) per
// traced case. See that file for how to run it.
import 'package:flutter_driver/flutter_driver.dart' as driver;
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() {
  return integrationDriver(
    responseDataCallback: (data) async {
      for (final MapEntry(:key, :value) in (data ?? const {}).entries) {
        final timeline = driver.Timeline.fromJson(
          value as Map<String, dynamic>,
        );
        await driver.TimelineSummary.summarize(
          timeline,
        ).writeTimelineToFile(key, pretty: true, includeSummary: true);
      }
    },
  );
}
