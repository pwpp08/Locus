// A synthetic stretch of days for the recap, the sick period and Your
// Patterns: recovery driven by the day before's strain and the night's sleep,
// a run of sick days in October, and sessions of four kinds.

import 'package:openstrap_edge/compute/health_recap.dart';

const recapToday = '2026-12-19';

/// 240 days ending [recapToday]; [sick] runs 5 to 27 October.
Map<String, Map<String, double>> recapSeries() {
  final out = <String, Map<String, double>>{};
  void put(String k, String d, double v) => (out[k] ??= {})[d] = v;
  for (var i = 240; i >= 0; i--) {
    final d = shiftLabel(recapToday, -i);
    final w = ((i * 37) % 23) / 23; // 0..1, scrambled
    final strain = 6 + 12 * w;
    final sleepMin = 360 + ((i * 53) % 29) / 29 * 150;
    final y = shiftLabel(d, -1);
    final prevStrain = out['strain']?[y] ?? 10;
    final ill = recapSick().contains(d);
    final rec = (40 - 2.0 * prevStrain + 0.1 * sleepMin - (ill ? 12 : 0) +
            ((i * 17) % 11) - 5)
        .clamp(5, 98)
        .toDouble();
    put('strain', d, strain);
    put('tst_min', d, sleepMin);
    put('recovery', d, rec);
    put('sleep_performance', d, (60 + 35 * (1 - w)).roundToDouble());
    put('hrv', d, 30 + (ill ? -5 : 0) + 10 * (1 - w) + (i % 5) * .3);
    put('resting_hr', d, 58 + (ill ? 4 : 0) + 4 * w);
    put('resp_rate', d, 14.2 + (ill ? .6 : 0) + (i % 3) * .1);
    if (i % 4 == 0) put('nap_min', d, 25);
  }
  return out;
}

Set<String> recapSick() => {
      for (var d = '2026-10-05';
          d.compareTo('2026-10-27') <= 0;
          d = shiftLabel(d, 1))
        d,
    };

List<RecapSession> recapSessionList() => [
      for (var i = 200; i >= 0; i--)
        if (i % 7 != 3)
          (
            day: shiftLabel(recapToday, -i),
            type: switch (i % 5) {
              0 || 1 || 2 => 'weightlifting',
              3 => 'cycling',
              _ => i % 2 == 0 ? 'walking' : 'sauna',
            },
            minutes: 45.0 + (i % 4) * 10,
          ),
    ];
