// year_review.dart — the last 365 days in a handful of the user's own
// numbers, for the year-in-review story. Rolling, not a calendar year: it
// can be opened any day. Every figure is read off the stored daily series
// (the same getChart keys the reports read); one with no data is null and its
// page says so rather than showing a zero.

const int kYearDays = 365;

/// A month's mean, by its first day (yyyy-MM-01).
typedef MonthMean = ({String month, double mean});

class YearReview {
  final String from, to;

  /// Days anything at all was stored.
  final int daysTracked;

  final double? sleepHoursTotal, sleepHoursMean;
  final ({String day, double hours})? longestNight;

  final double? recoveryMean;
  final int green, yellow, red;

  /// The longest run of green mornings in a row.
  final int greenStreak;

  final double? rhrFirst, rhrLast;
  final List<MonthMean> hrvByMonth;
  final MonthMean? bestHrvMonth;

  final double? strainMean;
  final ({String day, double strain})? hardestDay;
  final double? stepsTotal;

  const YearReview({
    required this.from,
    required this.to,
    required this.daysTracked,
    this.sleepHoursTotal,
    this.sleepHoursMean,
    this.longestNight,
    this.recoveryMean,
    this.green = 0,
    this.yellow = 0,
    this.red = 0,
    this.greenStreak = 0,
    this.rhrFirst,
    this.rhrLast,
    this.hrvByMonth = const [],
    this.bestHrvMonth,
    this.strainMean,
    this.hardestDay,
    this.stepsTotal,
  });

  /// Enough to tell a story: two weeks of something.
  bool get enough => daysTracked >= 14;
}

/// The series keys the review reads.
const kYearSeries = [
  'recovery',
  'tst_min',
  'resting_hr',
  'hrv',
  'strain',
  'steps',
];

String _label(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String _shift(String day, int n) {
  final d = DateTime.parse(day);
  return _label(DateTime(d.year, d.month, d.day + n, 12));
}

double? _mean(Iterable<double> xs) {
  var n = 0;
  var s = 0.0;
  for (final x in xs) {
    s += x;
    n++;
  }
  return n == 0 ? null : s / n;
}

/// The review of the [kYearDays] days up to and including [today], off
/// [series] (a [kYearSeries] key → value per local day). Recovery bands use
/// the dials' own edges: [redBelow] and [greenFrom].
YearReview yearReview(
  String today,
  Map<String, Map<String, double>> series, {
  double redBelow = 34,
  double greenFrom = 67,
}) {
  final from = _shift(today, -(kYearDays - 1));
  bool inYear(String d) => d.compareTo(from) >= 0 && d.compareTo(today) <= 0;
  Map<String, double> s(String k) => {
        for (final e in (series[k] ?? const <String, double>{}).entries)
          if (inYear(e.key)) e.key: e.value,
      };

  final days = <String>{
    for (final k in kYearSeries) ...s(k).keys,
  };

  // Sleep.
  final sleep = s('tst_min');
  final sleepHours = [for (final v in sleep.values) if (v > 0) v / 60];
  ({String day, double hours})? longest;
  for (final e in sleep.entries) {
    if (longest == null || e.value / 60 > longest.hours) {
      longest = (day: e.key, hours: e.value / 60);
    }
  }

  // Recovery and its run of greens.
  final rec = s('recovery');
  var g = 0, y = 0, r = 0, run = 0, best = 0;
  for (var d = from; d.compareTo(today) <= 0; d = _shift(d, 1)) {
    final v = rec[d];
    if (v == null) {
      continue; // a day not worn neither breaks nor extends the run
    }
    if (v >= greenFrom) {
      g++;
      run++;
      if (run > best) best = run;
    } else {
      run = 0;
      if (v < redBelow) {
        r++;
      } else {
        y++;
      }
    }
  }

  // Monthly means, oldest first.
  List<MonthMean> byMonth(Map<String, double> m) {
    final groups = <String, List<double>>{};
    for (final e in m.entries) {
      groups.putIfAbsent('${e.key.substring(0, 7)}-01', () => []).add(e.value);
    }
    final keys = groups.keys.toList()..sort();
    return [
      for (final k in keys)
        if (groups[k]!.length >= 5) (month: k, mean: _mean(groups[k]!)!),
    ];
  }

  final rhrMonths = byMonth(s('resting_hr'));
  final hrvMonths = byMonth(s('hrv'));
  MonthMean? bestHrv;
  for (final m in hrvMonths) {
    if (bestHrv == null || m.mean > bestHrv.mean) bestHrv = m;
  }

  final strain = s('strain');
  ({String day, double strain})? hardest;
  for (final e in strain.entries) {
    if (hardest == null || e.value > hardest.strain) {
      hardest = (day: e.key, strain: e.value);
    }
  }
  final steps = s('steps');

  return YearReview(
    from: from,
    to: today,
    daysTracked: days.length,
    sleepHoursTotal:
        sleepHours.isEmpty ? null : sleepHours.reduce((a, b) => a + b),
    sleepHoursMean: _mean(sleepHours),
    longestNight: longest,
    recoveryMean: _mean(rec.values),
    green: g,
    yellow: y,
    red: r,
    greenStreak: best,
    rhrFirst: rhrMonths.length >= 2 ? rhrMonths.first.mean : null,
    rhrLast: rhrMonths.length >= 2 ? rhrMonths.last.mean : null,
    hrvByMonth: hrvMonths,
    bestHrvMonth: bestHrv,
    strainMean: _mean(strain.values),
    hardestDay: hardest,
    stepsTotal: steps.isEmpty ? null : steps.values.reduce((a, b) => a + b),
  );
}
