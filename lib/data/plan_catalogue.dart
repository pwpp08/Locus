// The metrics a weekly plan can set a daily target on: which stored series each
// reads, which way is good, how a value is written, and the rule for the
// "this week's target" a plan starts from. Only metrics the app really
// measures every day are here.
//
// A plan's behaviour goals read the journal's yes/no answers
// (journal_fields.dart) and its activity goals read the logged sessions, so
// neither needs a table of its own.

/// How a metric's number is written.
enum PlanUnit {
  /// 88 → "88%".
  percent,

  /// Minutes written as hours and minutes: 405 → "6:45".
  clock,

  /// A whole count with a thousands separator: 8000 → "8,000".
  count,

  /// One decimal: 10.5.
  decimal,

  /// A whole number with a unit after it: 58 → "58 ms".
  measure,
}

/// The tier a 30-day average is drawn in, as the legend names them.
enum PlanTier { poor, sufficient, optimal }

class PlanMetric {
  const PlanMetric({
    required this.id,
    required this.label,
    required this.series,
    required this.unit,
    required this.title,
    required this.step,
    required this.floor,
    required this.ceiling,
    required this.fallback,
    required this.bump,
    this.suffix = '',
    this.lowerBetter = false,
    this.poorAt,
    this.optimalAt,
    this.night = true,
  });

  /// Stored in a plan. Never renamed.
  final String id;

  /// "Sleep Performance": the section head and the card's name.
  final String label;

  /// The daily series it is read from (`LocalRepository.getChart`).
  final String series;
  final PlanUnit unit;

  /// The goal as a phrase, `{v}` standing for the target: "{v}%+ Sleep
  /// Performance".
  final String title;

  /// What the stepper moves by, and the least and most it offers.
  final double step, floor, ceiling;

  /// The target offered when there are no days to build one from.
  final double fallback;

  /// The step up from the 30-day average a new target starts at (negative when
  /// lower is better).
  final double bump;

  /// After the number for a [PlanUnit.measure].
  final String suffix;

  /// A day meets the goal at or UNDER the target (resting heart rate).
  final bool lowerBetter;

  /// A 30-day average beyond [poorAt] is poor; [optimalAt] or better is
  /// optimal. Null for both: no tier is claimed.
  final double? poorAt, optimalAt;

  /// The goal is met by a night (so the caption says night, not day).
  final bool night;

  /// Whether the day's value is compared as the whole number it is shown as.
  bool get rounded => unit != PlanUnit.clock && unit != PlanUnit.decimal;

  /// A day's value meets [target].
  bool meets(double value, double target) {
    final v = rounded ? value.roundToDouble() : value;
    return lowerBetter ? v <= target : v >= target;
  }

  /// "Poor", "sufficient" or "optimal", or null where the app claims no tiers.
  PlanTier? tierOf(double v) {
    final p = poorAt, o = optimalAt;
    if (p == null || o == null) return null;
    if (lowerBetter) {
      if (v > p) return PlanTier.poor;
      return v <= o ? PlanTier.optimal : PlanTier.sufficient;
    }
    if (v < p) return PlanTier.poor;
    return v >= o ? PlanTier.optimal : PlanTier.sufficient;
  }

  /// A modest step from the 30-day [avg], inside the metric's own limits.
  double suggest(double? avg) {
    if (avg == null) return fallback;
    final raw = avg + bump;
    final snapped = (raw / step).round() * step;
    return snapped.clamp(floor, ceiling).toDouble();
  }

  /// [v] as the number alone: "88", "6:45", "8,000", "10.5".
  String number(double v) => switch (unit) {
    PlanUnit.percent || PlanUnit.measure => '${v.round()}',
    PlanUnit.clock => planClock(v),
    PlanUnit.count => planGrouped(v.round()),
    PlanUnit.decimal => v.toStringAsFixed(1),
  };

  /// [v] with its unit: "88%", "6:45", "8,000", "58 ms".
  String text(double v) => switch (unit) {
    PlanUnit.percent => '${v.round()}%',
    PlanUnit.measure => '${v.round()} $suffix',
    _ => number(v),
  };

  /// The goal as a phrase: "88%+ Sleep Performance".
  String goalTitle(double target) => title.replaceAll('{v}', number(target));
}

/// 405 → "6:45".
String planClock(double minutes) {
  final m = minutes.round();
  return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
}

/// 8000 → "8,000".
String planGrouped(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

const kPlanMetrics = <PlanMetric>[
  PlanMetric(
    id: 'sleep_performance',
    label: 'Sleep Performance',
    series: 'sleep_performance',
    unit: PlanUnit.percent,
    title: '{v}%+ Sleep Performance',
    step: 1,
    floor: 50,
    ceiling: 100,
    fallback: 85,
    bump: 5,
    poorAt: 70,
    optimalAt: 85,
  ),
  PlanMetric(
    id: 'sleep_consistency',
    label: 'Sleep Consistency',
    series: 'sleep_consistency',
    unit: PlanUnit.percent,
    title: '{v}%+ Sleep Consistency',
    step: 1,
    floor: 50,
    ceiling: 100,
    fallback: 80,
    bump: 5,
    poorAt: 60,
    optimalAt: 80,
  ),
  PlanMetric(
    id: 'hours_of_sleep',
    label: 'Hours of Sleep',
    series: 'tst_min',
    unit: PlanUnit.clock,
    title: '{v}+ Hours',
    step: 15,
    floor: 240,
    ceiling: 600,
    fallback: 450,
    bump: 15,
    poorAt: 360,
    optimalAt: 450,
  ),
  PlanMetric(
    id: 'recovery',
    label: 'Recovery',
    series: 'recovery',
    unit: PlanUnit.percent,
    title: '{v}%+ Recovery',
    step: 1,
    floor: 20,
    ceiling: 95,
    fallback: 67,
    bump: 5,
    poorAt: 34,
    optimalAt: 67,
    night: false,
  ),
  PlanMetric(
    id: 'hrv',
    label: 'Heart Rate Variability',
    series: 'hrv',
    unit: PlanUnit.measure,
    suffix: 'ms',
    title: '{v}+ ms HRV',
    step: 1,
    floor: 10,
    ceiling: 200,
    fallback: 50,
    bump: 3,
    night: false,
  ),
  PlanMetric(
    id: 'resting_hr',
    label: 'Resting Heart Rate',
    series: 'resting_hr',
    unit: PlanUnit.measure,
    suffix: 'bpm',
    title: '{v} bpm or lower Resting HR',
    step: 1,
    floor: 35,
    ceiling: 100,
    fallback: 60,
    bump: -2,
    lowerBetter: true,
    poorAt: 70,
    optimalAt: 60,
    night: false,
  ),
  PlanMetric(
    id: 'strain',
    label: 'Day Strain',
    series: 'strain',
    unit: PlanUnit.decimal,
    title: '{v}+ Day Strain',
    step: .5,
    floor: 4,
    ceiling: 20,
    fallback: 10,
    bump: 1,
    night: false,
  ),
  PlanMetric(
    id: 'steps',
    label: 'Steps',
    series: 'steps',
    unit: PlanUnit.count,
    title: '{v}+ Steps',
    step: 500,
    floor: 2000,
    ceiling: 25000,
    fallback: 8000,
    bump: 500,
    poorAt: 5000,
    optimalAt: 8000,
    night: false,
  ),
];

final Map<String, PlanMetric> kPlanMetricsById = {
  for (final m in kPlanMetrics) m.id: m,
};

/// A metric by its stored id, or null for one this build does not know.
PlanMetric? planMetric(String id) => kPlanMetricsById[id];
