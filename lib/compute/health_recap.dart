// health_recap.dart — the figures behind the monthly recap, a sick period's
// page and the Your Patterns cards, read off stored daily series, saved
// sessions and the sick days the user logged. Nothing here is measured or
// filled in: a figure without enough days behind it is null, and the screens
// say what they are waiting for.
//
// Sick days are the user's own word (IllnessMode's periods and the journal's
// "sick" tag). They are left out of every normal, average, week and count
// that describes a healthy stretch, and compared against the 4 healthy weeks
// before the illness when the page is about the illness itself.

import 'dart:math' as math;

import '../data/day_label.dart' show dayLabelOf;
import 'period_report.dart'
    show ReportSpan, periodOf, periodBefore, reportDays, weekStartOf;

String shiftLabel(String day, int by) {
  final d = DateTime.parse(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day + by));
}

/// Calendar days from [a] to [b] (b − a), DST-proof.
int daysBetween(String a, String b) {
  final x = DateTime.parse(a), y = DateTime.parse(b);
  return DateTime.utc(y.year, y.month, y.day)
      .difference(DateTime.utc(x.year, x.month, x.day))
      .inDays;
}

double? meanOf(Iterable<double?> xs) {
  final v = [for (final x in xs) ?x];
  return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
}

double? _sdOf(List<double> v) {
  if (v.length < 2) return null;
  final m = v.reduce((a, b) => a + b) / v.length;
  return math.sqrt(
      v.map((x) => (x - m) * (x - m)).reduce((a, b) => a + b) / (v.length - 1));
}

/// The stored series the recap and the sick period read, by their
/// [dialSeries] keys.
const kRecapSeries = [
  'recovery',
  'hrv',
  'resting_hr',
  'sleep_performance',
  'tst_min',
  'strain',
  'resp_rate',
  'skin_temp_dev_c',
];

/// One saved session, as the recap counts it.
typedef RecapSession = ({String day, String type, double minutes});

/// Sessions as the repository returns them, reduced to their day, type and
/// length. A row with no length is left out, not counted as zero.
List<RecapSession> recapSessions(List<Map<String, dynamic>> rows) => [
      for (final s in rows)
        if (s['start_ts'] is num)
          if (_minutesOf(s) case final m? when m > 0)
            (
              day: dayLabelOf(DateTime.fromMillisecondsSinceEpoch(
                  (s['start_ts'] as num).toInt() * 1000)),
              type: (s['type'] as String?)?.trim().isNotEmpty == true
                  ? (s['type'] as String).trim().toLowerCase()
                  : 'other',
              minutes: m,
            ),
    ];

double? _minutesOf(Map<String, dynamic> s) {
  final d = s['duration_min'];
  if (d is num && d > 0) return d.toDouble();
  final a = s['start_ts'], b = s['end_ts'];
  if (a is num && b is num && b > a) return (b - a) / 60;
  return null;
}

// ══════════════════ NORMALS ══════════════════

/// A person's healthy normal of one series.
typedef Normal = ({double mean, double sd, int n});

/// The healthy days of [s] in the [days] before [start], as a normal. Null
/// under five days.
Normal? normalBefore(Map<String, double> s, String start, Set<String> sick,
    {int days = 28}) {
  final v = <double>[];
  for (var i = 1; i <= days; i++) {
    final d = shiftLabel(start, -i);
    if (sick.contains(d)) continue;
    if (s[d] case final x?) v.add(x);
  }
  if (v.length < 5) return null;
  return (
    mean: v.reduce((a, b) => a + b) / v.length,
    sd: _sdOf(v) ?? 0,
    n: v.length,
  );
}

/// The first day of the run of sick days holding [day].
String sickRunStart(String day, Set<String> sick) {
  var d = day;
  while (sick.contains(shiftLabel(d, -1))) {
    d = shiftLabel(d, -1);
  }
  return d;
}

/// The last day of the run of sick days holding [day].
String sickRunEnd(String day, Set<String> sick, String today) {
  var d = day;
  while (sick.contains(shiftLabel(d, 1)) && d.compareTo(today) < 0) {
    d = shiftLabel(d, 1);
  }
  return d;
}

// ══════════════════ BOUNCING BACK ══════════════════

/// One morning after an illness: whether each signal was back in range.
typedef BounceDay = ({String day, bool? recovery, bool? hrv, bool? rhr});

/// How the mornings after [lastSick] went against the normal. [back] is the
/// number of days after [lastSick] until the first of three mornings in a row
/// with recovery and HRV inside the usual range (no lower than one SD under
/// the normal); null while that has not happened. [days] are the first three
/// mornings after it.
({int? back, String? backDay, List<BounceDay> days})? bounceBack({
  required Map<String, Map<String, double>> series,
  required String lastSick,
  required String today,
  required Normal? recovery,
  required Normal? hrv,
  required Normal? rhr,
}) {
  if (recovery == null || hrv == null) return null;
  if (lastSick.compareTo(today) >= 0) return null;
  final rec = series['recovery'] ?? const {};
  final h = series['hrv'] ?? const {};
  final r = series['resting_hr'] ?? const {};
  bool? inRec(String d) =>
      rec[d] == null ? null : rec[d]! >= recovery.mean - recovery.sd;
  bool? inHrv(String d) => h[d] == null ? null : h[d]! >= hrv.mean - hrv.sd;
  bool? inRhr(String d) =>
      rhr == null || r[d] == null ? null : r[d]! <= rhr.mean + rhr.sd;
  final days = <BounceDay>[
    for (var i = 1; i <= 3; i++)
      if (shiftLabel(lastSick, i) case final d when d.compareTo(today) <= 0)
        (day: d, recovery: inRec(d), hrv: inHrv(d), rhr: inRhr(d)),
  ];
  int? back;
  String? backDay;
  for (var i = 1; i <= 60; i++) {
    final d = shiftLabel(lastSick, i);
    if (shiftLabel(d, 2).compareTo(today) > 0) break;
    final ok = [for (var k = 0; k < 3; k++) shiftLabel(d, k)]
        .every((x) => inRec(x) == true && inHrv(x) == true);
    if (ok) {
      back = i;
      backDay = d;
      break;
    }
  }
  return (back: back, backDay: backDay, days: days);
}

// ══════════════════ THE RECAP ══════════════════

class RecapWeek {
  final String from, to;
  final double? mean;
  final int sick;
  const RecapWeek(this.from, this.to, this.mean, this.sick);
}

/// A signal at its worst on the sick days, against the normal.
typedef Extreme = ({String day, double value, Normal? normal});

class PeriodRecap {
  final ReportSpan span;
  final String from, to, prevFrom, prevTo, today;
  final bool partial;

  /// The period's sick days, up to today.
  final Set<String> sick;

  /// The illness the period holds, when it holds three sick days or more:
  /// its whole run (which may begin before the period), and the healthy
  /// normal before it.
  final String? sickFrom, sickTo;
  bool get sickMode => sickFrom != null;

  /// [sickFrom]–[sickTo] has healthy days in it: two illnesses, not one run.
  final bool sickBroken;

  /// Each day's morning recovery, sick days included (the grid stripes them).
  final Map<String, double> recovery;

  /// Each series' mean now and before: the healthy days of the period and of
  /// the one before it, or in [sickMode] the sick days and the normal.
  final Map<String, double?> now, before;

  final double hoursNow, hoursBefore;

  /// Hours by session type, now and before, busiest first.
  final List<(String, double, double)> time;

  final int green, yellow, red;
  final List<RecapWeek> weeks;

  /// The healthy mean recovery of the period.
  final double? mean;

  /// The lowest healthy morning.
  final (String, double)? lowest;

  /// In [sickMode]: each signal at its worst over the sick days, and how the
  /// mornings after went.
  final Map<String, Extreme> worst;
  final ({int? back, String? backDay, List<BounceDay> days})? bounce;

  const PeriodRecap({
    required this.span,
    required this.from,
    required this.to,
    required this.prevFrom,
    required this.prevTo,
    required this.today,
    required this.partial,
    required this.sick,
    required this.sickFrom,
    required this.sickTo,
    this.sickBroken = false,
    required this.recovery,
    required this.now,
    required this.before,
    required this.hoursNow,
    required this.hoursBefore,
    required this.time,
    required this.green,
    required this.yellow,
    required this.red,
    required this.weeks,
    required this.mean,
    required this.lowest,
    required this.worst,
    required this.bounce,
  });

  bool get isEmpty =>
      recovery.isEmpty && now.values.every((v) => v == null) && hoursNow == 0;

  RecapWeek? get bestWeek {
    final scored = [for (final w in weeks) if (w.mean != null) w];
    if (scored.length < 2) return null;
    return scored.reduce((a, b) => b.mean! > a.mean! ? b : a);
  }
}

/// The recap of the [span] holding [day].
PeriodRecap periodRecap({
  required ReportSpan span,
  required String day,
  required String today,
  required Map<String, Map<String, double>> series,
  required List<RecapSession> sessions,
  required Set<String> sick,
}) {
  final (from, to) = periodOf(span, day);
  final (pFrom, pTo) = periodBefore(span, from);
  final partial = from.compareTo(today) <= 0 && to.compareTo(today) >= 0;
  final days = [
    for (final d in reportDays(from, to))
      if (d.compareTo(today) <= 0) d,
  ];
  final prevDays = reportDays(pFrom, pTo);
  final sickNow = {for (final d in days) if (sick.contains(d)) d};
  Map<String, double> of(String k) => series[k] ?? const {};

  // An illness the period holds: three sick days or more.
  String? sickFrom, sickTo;
  if (sickNow.length >= 3) {
    final first = (sickNow.toList()..sort()).first;
    final last = (sickNow.toList()..sort()).last;
    sickFrom = sickRunStart(first, sick);
    sickTo = sickRunEnd(last, sick, today);
  }
  final normals = sickFrom == null
      ? const <String, Normal?>{}
      : {for (final k in kRecapSeries) k: normalBefore(of(k), sickFrom, sick)};

  final now = <String, double?>{};
  final before = <String, double?>{};
  for (final k in kRecapSeries) {
    // Strain is the day's own: today's is still running.
    bool counts(String d) => !(k == 'strain' && d == today);
    if (sickFrom != null) {
      now[k] = meanOf([
        for (final d in days)
          if (sickNow.contains(d) && counts(d)) of(k)[d]
      ]);
      before[k] = normals[k]?.mean;
    } else {
      now[k] = meanOf([
        for (final d in days)
          if (!sickNow.contains(d) && counts(d)) of(k)[d]
      ]);
      before[k] = meanOf([
        for (final d in prevDays)
          if (!sick.contains(d)) of(k)[d]
      ]);
    }
  }

  final byNow = <String, double>{}, byBefore = <String, double>{};
  for (final s in sessions) {
    if (s.day.compareTo(from) >= 0 && s.day.compareTo(to) <= 0) {
      byNow[s.type] = (byNow[s.type] ?? 0) + s.minutes / 60;
    } else if (s.day.compareTo(pFrom) >= 0 && s.day.compareTo(pTo) <= 0) {
      byBefore[s.type] = (byBefore[s.type] ?? 0) + s.minutes / 60;
    }
  }
  final time = [
    for (final t in {...byNow.keys, ...byBefore.keys})
      (t, byNow[t] ?? 0.0, byBefore[t] ?? 0.0),
  ]..sort((a, b) {
      final c = b.$2.compareTo(a.$2);
      return c != 0 ? c : b.$3.compareTo(a.$3);
    });

  final rec = of('recovery');
  var green = 0, yellow = 0, red = 0;
  (String, double)? lowest;
  final recovery = <String, double>{};
  for (final d in days) {
    final r = rec[d];
    if (r == null) continue;
    recovery[d] = r;
    if (sickNow.contains(d)) continue;
    if (r >= 67) {
      green++;
    } else if (r >= 34) {
      yellow++;
    } else {
      red++;
    }
    if (lowest == null || r < lowest.$2) lowest = (d, r);
  }

  final weeks = <RecapWeek>[];
  if (span == ReportSpan.month) {
    for (var a = from; a.compareTo(to) <= 0;) {
      final end = shiftLabel(weekStartOf(a), 6);
      final b = end.compareTo(to) > 0 ? to : end;
      if (a.compareTo(today) > 0) break;
      final ds = [
        for (final d in reportDays(a, b))
          if (d.compareTo(today) <= 0) d,
      ];
      // A sliver of a week at the month's edge (under 3 days) is left out:
      // one or two mornings are not a week.
      if (daysBetween(a, b) >= 2) {
        weeks.add(RecapWeek(
          a,
          b,
          meanOf([for (final d in ds) if (!sickNow.contains(d)) rec[d]]),
          ds.where(sickNow.contains).length,
        ));
      }
      a = shiftLabel(b, 1);
    }
  }

  final worst = <String, Extreme>{};
  ({int? back, String? backDay, List<BounceDay> days})? bounce;
  if (sickFrom != null) {
    for (final (k, high) in const [
      ('recovery', false),
      ('hrv', false),
      ('resting_hr', true),
      ('resp_rate', true),
      ('skin_temp_dev_c', true),
    ]) {
      (String, double)? w;
      for (final d in sickNow) {
        final v = of(k)[d];
        if (v == null) continue;
        if (w == null || (high ? v > w.$2 : v < w.$2)) w = (d, v);
      }
      if (w != null) worst[k] = (day: w.$1, value: w.$2, normal: normals[k]);
    }
    bounce = bounceBack(
      series: series,
      lastSick: sickTo!,
      today: today,
      recovery: normals['recovery'],
      hrv: normals['hrv'],
      rhr: normals['resting_hr'],
    );
  }

  return PeriodRecap(
    span: span,
    from: from,
    to: to,
    prevFrom: pFrom,
    prevTo: pTo,
    today: today,
    partial: partial,
    sick: sickNow,
    sickFrom: sickFrom,
    sickTo: sickTo,
    sickBroken: sickFrom != null &&
        sickRunEnd(sickFrom, sick, today).compareTo(sickTo!) < 0,
    recovery: recovery,
    now: now,
    before: before,
    hoursNow: byNow.values.fold(0.0, (a, b) => a + b),
    hoursBefore: byBefore.values.fold(0.0, (a, b) => a + b),
    time: time,
    green: green,
    yellow: yellow,
    red: red,
    weeks: weeks,
    mean: meanOf([for (final e in recovery.entries) if (!sickNow.contains(e.key)) e.value]),
    lowest: lowest,
    worst: worst,
    bounce: bounce,
  );
}

// ══════════════════ A SICK PERIOD ══════════════════

class SickStats {
  final String from, to;

  /// The days the page draws: whole weeks from the one before the illness to
  /// the one after it, up to today.
  final List<String> window;
  final Set<String> sick;
  final Map<String, Normal?> normals;

  /// Each series' mean over the sick days.
  final Map<String, double?> during;
  final Map<String, Extreme> worst;
  final ({int? back, String? backDay, List<BounceDay> days})? bounce;

  const SickStats({
    required this.from,
    required this.to,
    required this.window,
    required this.sick,
    required this.normals,
    required this.during,
    required this.worst,
    required this.bounce,
  });

  /// The lowest recovery of the sick days.
  Extreme? get lowest => worst['recovery'];
}

SickStats sickStats({
  required String from,
  required String to,
  required String today,
  required Map<String, Map<String, double>> series,
  required Set<String> sick,
}) {
  final end = to.compareTo(today) > 0 ? today : to;
  final days = reportDays(from, end);
  final a = weekStartOf(shiftLabel(from, -7));
  var b = shiftLabel(weekStartOf(shiftLabel(end, 7)), 6);
  if (b.compareTo(today) > 0) b = today;
  Map<String, double> of(String k) => series[k] ?? const {};
  final normals = {
    for (final k in kRecapSeries) k: normalBefore(of(k), from, sick),
  };
  final worst = <String, Extreme>{};
  for (final (k, high) in const [
    ('recovery', false),
    ('hrv', false),
    ('resting_hr', true),
    ('resp_rate', true),
    ('skin_temp_dev_c', true),
  ]) {
    (String, double)? w;
    for (final d in days) {
      final v = of(k)[d];
      if (v == null) continue;
      if (w == null || (high ? v > w.$2 : v < w.$2)) w = (d, v);
    }
    if (w != null) worst[k] = (day: w.$1, value: w.$2, normal: normals[k]);
  }
  return SickStats(
    from: from,
    to: end,
    window: reportDays(a, b),
    sick: {...sick, ...days},
    normals: normals,
    during: {
      for (final k in kRecapSeries) k: meanOf([for (final d in days) of(k)[d]]),
    },
    worst: worst,
    bounce: to.compareTo(today) >= 0
        ? null
        : bounceBack(
            series: series,
            lastSick: to,
            today: today,
            recovery: normals['recovery'],
            hrv: normals['hrv'],
            rhr: normals['resting_hr'],
          ),
  );
}

// ══════════════════ TOMORROW'S RECOVERY ══════════════════

/// Recovery against the day's strain and the night's sleep, fitted on the
/// person's own healthy days: recovery = b0 + bs·strain + bh·sleep hours.
class ForecastModel {
  final double b0, bs, bh, sigma, average;
  final int n;
  const ForecastModel(this.b0, this.bs, this.bh, this.sigma, this.average, this.n);

  double predict(double strain, double sleepH) =>
      (b0 + bs * strain + bh * sleepH).clamp(1.0, 99.0);

  /// The likely range: 80 % of mornings land inside it.
  (double, double) range(double mean) => (
        (mean - 1.28 * sigma).clamp(0.0, 100.0),
        (mean + 1.28 * sigma).clamp(0.0, 100.0),
      );

  /// The chances of a red, yellow and green morning.
  ({double red, double yellow, double green}) chances(double mean) {
    final red = _phi((33.5 - mean) / sigma);
    final green = 1 - _phi((66.5 - mean) / sigma);
    return (red: red, yellow: (1 - red - green).clamp(0.0, 1.0), green: green);
  }

  /// The most strain that still leaves green most likely after [sleepH] of
  /// sleep; null when strain does not lower recovery in this person's days.
  double? greenStrainCap(double sleepH) =>
      bs >= 0 ? null : ((67 - b0 - bh * sleepH) / bs);

  /// The least sleep that makes green most likely after [strain]; null when
  /// sleep does not raise recovery in this person's days.
  double? greenSleep(double strain) =>
      bh <= 0 ? null : ((67 - b0 - bs * strain) / bh);
}

/// The standard normal CDF (Abramowitz–Stegun 7.1.26).
double _phi(double x) {
  final t = 1 / (1 + .3275911 * x.abs() / math.sqrt2);
  final y = 1 -
      (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t -
                  .284496736) *
              t +
          .254829592) *
          t *
          math.exp(-x * x / 2);
  return x >= 0 ? (1 + y) / 2 : (1 - y) / 2;
}

/// Mornings with a recovery, the strain of the day before and the night's
/// sleep, healthy on both days.
List<(String, double, double, double)> forecastSamples({
  required Map<String, Map<String, double>> series,
  required Set<String> sick,
  required String before,
  int window = 180,
}) {
  final rec = series['recovery'] ?? const {};
  final strain = series['strain'] ?? const {};
  final tst = series['tst_min'] ?? const {};
  final out = <(String, double, double, double)>[];
  for (var i = window; i >= 1; i--) {
    final d = shiftLabel(before, -i);
    final y = shiftLabel(d, -1);
    if (sick.contains(d) || sick.contains(y)) continue;
    final r = rec[d], s = strain[y], t = tst[d];
    if (r == null || s == null || t == null) continue;
    out.add((d, r, s, t / 60));
  }
  return out;
}

const kForecastMinDays = 21;

/// The model from the healthy mornings before [before]. Null under
/// [kForecastMinDays] mornings or when the days cannot separate strain from
/// sleep.
ForecastModel? fitForecast({
  required Map<String, Map<String, double>> series,
  required Set<String> sick,
  required String before,
}) {
  final xs = forecastSamples(series: series, sick: sick, before: before);
  final n = xs.length;
  if (n < kForecastMinDays) return null;
  // Normal equations, 3×3, solved by elimination.
  final a = List.generate(3, (_) => List.filled(4, 0.0));
  for (final (_, y, s, h) in xs) {
    final v = [1.0, s, h];
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        a[i][j] += v[i] * v[j];
      }
      a[i][3] += v[i] * y;
    }
  }
  for (var c = 0; c < 3; c++) {
    var p = c;
    for (var r = c + 1; r < 3; r++) {
      if (a[r][c].abs() > a[p][c].abs()) p = r;
    }
    if (a[p][c].abs() < 1e-9) return null;
    final t = a[c];
    a[c] = a[p];
    a[p] = t;
    for (var r = 0; r < 3; r++) {
      if (r == c) continue;
      final f = a[r][c] / a[c][c];
      for (var k = c; k < 4; k++) {
        a[r][k] -= f * a[c][k];
      }
    }
  }
  final b = [for (var i = 0; i < 3; i++) a[i][3] / a[i][i]];
  var sse = 0.0, sum = 0.0;
  for (final (_, y, s, h) in xs) {
    final e = y - (b[0] + b[1] * s + b[2] * h);
    sse += e * e;
    sum += y;
  }
  final sigma = math.max(math.sqrt(sse / (n - 3)), 4.0);
  return ForecastModel(b[0], b[1], b[2], sigma, sum / n, n);
}

typedef ForecastPoint = ({
  String day,
  double forecast,
  double lo,
  double hi,
  double actual,
  double average,
});

/// How the forecast did on the last [count] healthy mornings: each one
/// forecast from the days before it only.
class ForecastCheck {
  final List<ForecastPoint> points;
  const ForecastCheck(this.points);

  int get inside =>
      points.where((p) => p.actual >= p.lo && p.actual <= p.hi).length;

  double get offBy =>
      points.map((p) => (p.actual - p.forecast).abs()).reduce((a, b) => a + b) /
      points.length;

  /// How far off guessing the person's own average would have been.
  double get offByAverage =>
      points.map((p) => (p.actual - p.average).abs()).reduce((a, b) => a + b) /
      points.length;
}

ForecastCheck? checkForecast({
  required Map<String, Map<String, double>> series,
  required Set<String> sick,
  required String today,
  int count = 14,
}) {
  final xs = forecastSamples(
      series: series, sick: sick, before: shiftLabel(today, 1), window: 60);
  final pts = <ForecastPoint>[];
  for (final (d, y, s, h) in xs.reversed) {
    if (pts.length == count) break;
    final m = fitForecast(series: series, sick: sick, before: d);
    if (m == null) continue;
    final f = m.predict(s, h);
    final (lo, hi) = m.range(f);
    pts.add((day: d, forecast: f, lo: lo, hi: hi, actual: y, average: m.average));
  }
  if (pts.length < 7) return null;
  return ForecastCheck(pts.reversed.toList());
}

// ══════════════════ WHAT MOVES YOUR NUMBERS ══════════════════

/// One thing and its average effect on the next morning's figure, against
/// the person's own 28 days before it.
typedef MoveRow = ({String key, double delta, int days});

/// Under this many days a row is shown as not reliable yet.
const kMoveMinDays = 20;

/// The next-morning change after each kind of day: [groups] names the groups
/// each day belongs to (a day can belong to several).
List<MoveRow> movesAfter({
  required Map<String, double> outcome,
  required Map<String, Set<String>> groups,
  required Set<String> sick,
  bool sameDay = false,
}) {
  final sums = <String, (double, int)>{};
  for (final e in groups.entries) {
    final d = e.key;
    final next = sameDay ? d : shiftLabel(d, 1);
    if (sick.contains(d) || sick.contains(next)) continue;
    final y = outcome[next];
    if (y == null) continue;
    final base = <double>[];
    for (var i = 1; i <= 28; i++) {
      final p = shiftLabel(next, -i);
      if (sick.contains(p)) continue;
      if (outcome[p] case final v?) base.add(v);
    }
    if (base.length < 7) continue;
    final delta = y - base.reduce((a, b) => a + b) / base.length;
    for (final g in e.value) {
      final (s, n) = sums[g] ?? (0.0, 0);
      sums[g] = (s + delta, n + 1);
    }
  }
  return [
    for (final e in sums.entries)
      (key: e.key, delta: e.value.$1 / e.value.$2, days: e.value.$2),
  ]..sort((a, b) => a.delta.compareTo(b.delta));
}

/// Each day of the last [days] by the session types done on it, the days with
/// none as `rest`. [isRecovery] picks sauna, meditation and the like, which
/// count under [recoveryGroups] instead.
Map<String, Set<String>> sessionGroups(
  List<RecapSession> sessions, {
  required String today,
  required bool Function(String type) isRecovery,
  required Set<String> dataDays,
  int days = 365,
}) {
  final out = <String, Set<String>>{};
  for (var i = 1; i <= days; i++) {
    final d = shiftLabel(today, -i);
    if (dataDays.contains(d)) out[d] = {};
  }
  for (final s in sessions) {
    if (isRecovery(s.type)) continue;
    out[s.day]?.add(s.type);
  }
  for (final e in out.entries) {
    if (e.value.isEmpty) e.value.add('rest');
  }
  return out;
}

/// Each day by its recovery activities and naps, `none` for neither.
Map<String, Set<String>> recoveryGroups(
  List<RecapSession> sessions, {
  required String today,
  required bool Function(String type) isRecovery,
  required Set<String> dataDays,
  required Map<String, double> naps,
  int days = 365,
}) {
  final out = <String, Set<String>>{};
  for (var i = 1; i <= days; i++) {
    final d = shiftLabel(today, -i);
    if (dataDays.contains(d)) out[d] = {};
  }
  for (final s in sessions) {
    if (isRecovery(s.type)) out[s.day]?.add(s.type);
  }
  for (final e in naps.entries) {
    if (e.value > 0) out[e.key]?.add('nap');
  }
  for (final e in out.entries) {
    if (e.value.isEmpty) e.value.add('none');
  }
  return out;
}

/// Each night by its length: `6-7`, `7-8`, `8+`, or `<6`.
Map<String, Set<String>> sleepGroups(Map<String, double> tst,
    {required String today, int days = 365}) {
  final out = <String, Set<String>>{};
  for (var i = 0; i < days; i++) {
    final d = shiftLabel(today, -i);
    final m = tst[d];
    if (m == null) continue;
    final h = m / 60;
    out[d] = {
      h < 6
          ? '<6'
          : h < 7
              ? '6-7'
              : h < 8
                  ? '7-8'
                  : '8+'
    };
  }
  return out;
}

// ══════════════════ WEEKLY HOURS BY SESSION ══════════════════

/// Twelve Monday weeks, oldest first, ending with this one: each week's hours
/// by session type.
List<(String, Map<String, double>)> weeklyHours(List<RecapSession> sessions,
    {required String today, int weeks = 12}) {
  final first = shiftLabel(weekStartOf(today), -7 * (weeks - 1));
  final out = [
    for (var i = 0; i < weeks; i++) (shiftLabel(first, 7 * i), <String, double>{}),
  ];
  for (final s in sessions) {
    if (s.day.compareTo(first) < 0 || s.day.compareTo(today) > 0) continue;
    final i = daysBetween(first, s.day) ~/ 7;
    if (i < 0 || i >= weeks) continue;
    out[i].$2[s.type] = (out[i].$2[s.type] ?? 0) + s.minutes / 60;
  }
  return out;
}

/// The [n] types with the most hours over [weeks]; the rest go under `other`.
List<String> topTypes(List<(String, Map<String, double>)> weeks, {int n = 4}) {
  final total = <String, double>{};
  for (final (_, m) in weeks) {
    for (final e in m.entries) {
      total[e.key] = (total[e.key] ?? 0) + e.value;
    }
  }
  final sorted = total.keys.toList()
    ..sort((a, b) => total[b]!.compareTo(total[a]!));
  return sorted.take(n).toList();
}
