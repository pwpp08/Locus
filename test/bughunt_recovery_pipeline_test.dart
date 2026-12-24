// Bug hunt, recovery area: what the pipeline and its absence notes say when an
// input is missing.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/onehz_pipeline.dart';

void main() {
  test('a night without HRV is not explained as too few nights', () {
    final note = readinessInputShortfallNote({
      'hrv': {'value': false, 'baseline_n': 3},
      'rhr': {'value': true, 'baseline_n': 3},
      'resp': {'value': false, 'baseline_n': 3},
      'note': 'need_inputs:hrv',
    }, metricName: 'recovery');
    expect(note, isNot(contains('more night')));
    expect(note, contains('heart rate variability'));
  });
}
