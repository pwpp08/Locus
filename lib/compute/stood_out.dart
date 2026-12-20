// stood_out.dart — "What stood out": the few numbers furthest from the
// user's own usual.
//
// Each metric's newest value is set against its previous [kStoodOutDays]
// days (at least [kStoodOutMin] with a value): how many of the user's own
// day-to-day swings (standard deviations) it sits from their mean. The ones
// past [kStoodOutZ] are ranked by that distance and the first three kept.
// Overnight metrics read today's key (the night that ended this morning);
// strain and steps read yesterday's, since today's are still running.

import 'dart:math' as math;

import '../data/day_label.dart' show dayLabelOf;

String _shift(String day, int n) {
  final d = DateTime.parse(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day + n, 12));
}

const int kStoodOutDays = 30;
const int kStoodOutMin = 7;
const double kStoodOutZ = 1.0;
const int kStoodOutMax = 3;

/// Which end of a metric is the good one, if either.
enum Good { higher, lower, neither }

typedef StoodOutMetric = ({
  String key,
  String label,
  String unit,
  Good good,
  bool yesterday,
  int decimals,
});

const List<StoodOutMetric> kStoodOutMetrics = [
  (key: 'recovery', label: 'Recovery', unit: '%', good: Good.higher, yesterday: false, decimals: 0),
  (key: 'hrv', label: 'HRV', unit: 'ms', good: Good.higher, yesterday: false, decimals: 0),
  (key: 'resting_hr', label: 'Resting heart rate', unit: 'bpm', good: Good.lower, yesterday: false, decimals: 0),
  (key: 'resp_rate', label: 'Breathing rate', unit: '/min', good: Good.neither, yesterday: false, decimals: 1),
  (key: 'tst_min', label: 'Time asleep', unit: 'min', good: Good.higher, yesterday: false, decimals: 0),
  (key: 'deep_min', label: 'Deep sleep', unit: 'min', good: Good.higher, yesterday: false, decimals: 0),
  (key: 'rem_min', label: 'REM sleep', unit: 'min', good: Good.higher, yesterday: false, decimals: 0),
  (key: 'strain', label: "Yesterday's strain", unit: '', good: Good.neither, yesterday: true, decimals: 1),
  (key: 'steps', label: "Yesterday's steps", unit: '', good: Good.neither, yesterday: true, decimals: 0),
];

class StoodOut {
  final StoodOutMetric metric;
  final double value, mean, sd;

  /// The lowest and highest values of the window and today, for the bar.
  final double lo, hi;
  const StoodOut(this.metric, this.value, this.mean, this.sd, this.lo, this.hi);

  double get z => (value - mean) / sd;
  bool get above => value > mean;

  /// Whether this distance is good news, bad news, or neither.
  bool? get better => switch (metric.good) {
        Good.higher => above,
        Good.lower => !above,
        Good.neither => null,
      };
}

/// The standouts for [today], off [series] (a getChart key → value per day).
List<StoodOut> stoodOut(String today, Map<String, Map<String, double>> series,
    {List<StoodOutMetric> metrics = kStoodOutMetrics}) {
  final out = <StoodOut>[];
  for (final m in metrics) {
    final s = series[m.key];
    if (s == null) continue;
    final day = m.yesterday ? _shift(today, -1) : today;
    final v = s[day];
    if (v == null) continue;
    final past = <double>[
      for (var i = 1; i <= kStoodOutDays; i++) ?s[_shift(day, -i)],
    ];
    if (past.length < kStoodOutMin) continue;
    final mean = past.reduce((a, b) => a + b) / past.length;
    var ss = 0.0;
    for (final x in past) {
      ss += (x - mean) * (x - mean);
    }
    final sd = math.sqrt(ss / (past.length - 1));
    if (sd <= 1e-9) continue;
    final o = StoodOut(m, v, mean, sd, math.min(past.reduce(math.min), v),
        math.max(past.reduce(math.max), v));
    if (o.z.abs() >= kStoodOutZ) out.add(o);
  }
  out.sort((a, b) => b.z.abs().compareTo(a.z.abs()));
  return out.take(kStoodOutMax).toList();
}

/// A minute count as "7h 12m", anything else with its decimals and unit.
String stoodOutFigure(StoodOutMetric m, double v) {
  if (m.unit == 'min') {
    final t = v.round();
    return t >= 60 ? '${t ~/ 60}h ${t % 60}m' : '${t}m';
  }
  final n = m.decimals == 0
      ? _thousands(v.round())
      : v.toStringAsFixed(m.decimals);
  return m.unit.isEmpty ? n : '$n ${m.unit}'.replaceAll(' %', '%');
}

String _thousands(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// "12% above your usual" (for minutes, the difference in time).
String stoodOutLine(StoodOut o) {
  final dir = o.above ? 'above' : 'below';
  if (o.metric.unit == 'min') {
    return '${stoodOutFigure(o.metric, (o.value - o.mean).abs())} $dir your usual';
  }
  final pct = o.mean.abs() < 1e-9 ? 0 : ((o.value - o.mean) / o.mean * 100).abs().round();
  return '$pct% $dir your usual';
}

/// What a standout tends to mean, in a sentence: the "why it matters" under
/// its figure. Plain, hedged and never a diagnosis.
String stoodOutMeaning(StoodOut o) {
  final up = o.above;
  return switch (o.metric.key) {
    'recovery' => up
        ? 'Your body came into today better rested than it usually does.'
        : 'Your body has less in reserve than usual, so a lighter day helps.',
    'hrv' => up
        ? 'A higher HRV usually means your nervous system is well recovered.'
        : 'A lower HRV can follow stress, a late meal, alcohol or a hard day.',
    'resting_hr' => up
        ? 'A raised resting heart rate can follow stress, alcohol, heat or '
            'an oncoming cold.'
        : 'A lower resting heart rate usually points to good recovery.',
    'resp_rate' => up
        ? 'Breathing faster at night than usual can come with illness, heat '
            'or a hard day before.'
        : 'Slower breathing at night often comes with calmer, deeper sleep.',
    'tst_min' => up
        ? 'Extra sleep helps pay back any debt you have built up.'
        : 'Shorter nights add to sleep debt, so an earlier bedtime helps.',
    'deep_min' => up
        ? 'Deep sleep is when your body does most of its physical repair.'
        : 'Less deep sleep can follow a late night, alcohol or a warm room.',
    'rem_min' => up
        ? 'REM sleep supports memory, learning and mood.'
        : 'Less REM can follow a short night or a late, heavy meal.',
    'strain' => up
        ? 'A harder day than usual asks for a bit more sleep tonight.'
        : 'An easier day than usual leaves more room to recover.',
    'steps' => up
        ? 'You moved a lot more than you usually do.'
        : 'You moved less than you usually do.',
    _ => '',
  };
}
