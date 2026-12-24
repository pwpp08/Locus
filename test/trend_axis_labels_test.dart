// A gridline has to sit on the number its own label says.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // What the label claims, against where the line is drawn.
  void onLabel(String id, List<double> vs, {required bool line}) {
    final m = trendMetricOf(id)!;
    for (final t in trendAxis(m, vs, line: line).ticks) {
      final said = double.parse(trendTickText(m, t).replaceAll(',', ''));
      expect(said, closeTo(t, 1e-6), reason: '$id gridline at $t');
    }
  }

  test('whole-figure axes take whole steps', () {
    onLabel('hrv', [50, 62], line: true); // was 47.5, 50, 52.5…
    onLabel('volume_load', [0, 0, 0], line: false); // was 0 0 0 1 1 1
    onLabel('steps', [3], line: false);
  });

  test('one-decimal axes take steps one decimal can say', () {
    onLabel('pace_of_aging', [0.9, 1.1], line: true); // was 0.25, 0.75…
    onLabel('resp_rate', [12.0, 12.1], line: true);
  });

  test('a shortfall under an hour keeps its minus', () {
    expect(trendTickText(trendMetricOf('hvn_hours')!, -30), '−0:30');
  });
}
