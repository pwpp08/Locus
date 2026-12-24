// Bug hunt, recovery area: what the pipeline and its absence notes say when an
// input is missing.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/onehz_pipeline.dart';

const int _t0 = 1786700000;

/// A scored night with heart rate but no beats, after ten nights with HRV.
Map<String, dynamic> _bundleWithoutBeats() {
  const sec = 7 * 3600;
  final ts = <int>[for (var i = 0; i < sec; i++) _t0 + i];
  final hr = <int>[for (var i = 0; i < sec; i++) 55 + (i % 5)];
  return deriveDayBundle(DayBundleInput(
    date: '2026-08-15',
    dayTsSec: ts,
    dayHr: hr,
    sleepTsSec: ts,
    sleepHr: hr,
    sleepRrTsMs: const [],
    sleepRrMs: const [],
    sleepSkinTemp: List<int>.filled(sec, 0),
    sleepJson: const <String, dynamic>{'tst_sec': sec, 'efficiency_pct': 90.0},
    hypnoStages: const [],
    sleepOnsetSec: ts.first,
    sleepOffsetSec: ts.last + 1,
    profile: const {'age': 30, 'sex': 'm', 'weight_kg': 70, 'height_cm': 175},
    deviceFamily: 'gen4',
    lnRmssdHistory: const [3.6, 3.7, 3.8, 3.9, 3.7, 3.6, 3.8, 3.9, 4.0, 4.4],
  ).toJson());
}

void main() {
  test('a night without HRV gets no lnRMSSD readiness off the night before',
      () {
    final b = _bundleWithoutBeats();
    expect((b['scalars'] as Map)['ln_rmssd'], isNull);
    final env = (b['clinical'] as Map)['readiness_lnrmssd'] as Map;
    expect(env['value'], anyOf(isNull, '—'));
  });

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
