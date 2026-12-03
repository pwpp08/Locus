// personal_patterns.dart — the shape of one person's weeks.
//
// Three readings off their own history, each silent until it has enough to
// say something:
//   * WEEKDAY RHYTHM: Recovery, sleep and strain averaged per weekday over
//     the last [kPatternWeeks] weeks; the best and the worst day when they sit
//     at least a threshold apart.
//   * WHEN YOU TRAIN: the logged sessions by time of day, the usual slot, and
//     the next morning's Recovery after morning against evening sessions.
//   * THIS WEEK AGAINST YOUR USUAL: the last 7 days' means against the
//     [kPatternWeeks] weeks before them.
//   * THE FUN ONES (2026-12-03): recovery after hard days against easy ones,
//     recovery after long nights against short ones, weekday against weekend
//     sleep, the mix of strain across days, and twelve weeks of recovery.
// The body clock (chronotype, social jetlag) is the analytics rollup's and is
// read where it is shown, not recomputed here.
//
// Every number is a mean of the person's own days. Nothing is filled in: a
// weekday with too few days is absent, and a reading without enough days
// returns null.
//
// Pure and isolate-safe.

import '../data/day_label.dart';

/// How far back the patterns read, in weeks.
const int kPatternWeeks = 12;

/// Days a weekday needs before its mean counts.
const int kWeekdayMinDays = 3;

/// Sessions a time of day needs before its next mornings are compared.
const int kSlotMinSessions = 4;

/// A metric the patterns read, with how far apart two days must be to be
/// worth naming.
enum PatternMetric {
  recovery('Recovery', 5),
  sleep('Sleep', 20),
  strain('Strain', 1.5);

  final String label;

  /// Points of Recovery, minutes of sleep, units of strain.
  final double minGap;
  const PatternMetric(this.label, this.minGap);
}

/// One metric's week: the mean per weekday (Monday first; null where too few
/// days), the overall mean, and the best and worst weekday (1 = Monday) when
/// they are [PatternMetric.minGap] apart.
class WeekdayRhythm {
  final PatternMetric metric;
  final List<double?> byWeekday;
  final double mean;
  final int? best, worst;
  const WeekdayRhythm(this.metric, this.byWeekday, this.mean, this.best, this.worst);
}

/// The weekday rhythm of [series] (local day label → value), over the
/// [kPatternWeeks] weeks up to [today]. Null with fewer than five weekdays
/// measured. For strain the "best" day is the hardest one.
WeekdayRhythm? weekdayRhythm(
  PatternMetric metric,
  Map<String, double> series,
  String today,
) {
  final end = DateTime.parse(today);
  final start = DateTime(end.year, end.month, end.day - kPatternWeeks * 7);
  final sums = List<double>.filled(7, 0), counts = List<int>.filled(7, 0);
  var all = 0.0, n = 0;
  for (final e in series.entries) {
    final d = DateTime.tryParse(e.key);
    if (d == null || d.isBefore(start) || d.isAfter(end)) continue;
    sums[d.weekday - 1] += e.value;
    counts[d.weekday - 1]++;
    all += e.value;
    n++;
  }
  final means = [
    for (var i = 0; i < 7; i++)
      counts[i] >= kWeekdayMinDays ? sums[i] / counts[i] : null,
  ];
  if (means.whereType<double>().length < 5 || n == 0) return null;
  int? hi, lo;
  for (var i = 0; i < 7; i++) {
    final m = means[i];
    if (m == null) continue;
    if (hi == null || m > means[hi]!) hi = i;
    if (lo == null || m < means[lo]!) lo = i;
  }
  final apart = means[hi!]! - means[lo!]! >= metric.minGap;
  return WeekdayRhythm(
    metric,
    means,
    all / n,
    apart ? hi + 1 : null,
    apart ? lo + 1 : null,
  );
}

/// A part of the day a session can start in.
enum TrainSlot {
  morning('Morning', 5, 11),
  midday('Midday', 11, 15),
  afternoon('Afternoon', 15, 18),
  evening('Evening', 18, 24);

  final String label;
  final int fromHour, toHour;
  const TrainSlot(this.label, this.fromHour, this.toHour);

  static TrainSlot? of(int hour) {
    for (final s in values) {
      if (hour >= s.fromHour && hour < s.toHour) return s;
    }
    return null;
  }
}

/// When the person trains: sessions per slot, the usual one and its share,
/// and the next morning's mean Recovery after morning and after evening
/// sessions (null while either side has fewer than [kSlotMinSessions]).
class TrainingTimes {
  final Map<TrainSlot, int> counts;
  final TrainSlot usual;
  final double usualShare;
  final double? morningNext, eveningNext;
  const TrainingTimes(this.counts, this.usual, this.usualShare,
      this.morningNext, this.eveningNext);
}

/// [starts] are logged sessions' start times (epoch seconds); [recovery] is
/// keyed by local day. Null with fewer than [kSlotMinSessions] sessions.
TrainingTimes? trainingTimes(List<int> starts, Map<String, double> recovery) {
  final counts = <TrainSlot, int>{};
  final next = <TrainSlot, List<double>>{};
  for (final s in starts) {
    final t = DateTime.fromMillisecondsSinceEpoch(s * 1000);
    final slot = TrainSlot.of(t.hour);
    if (slot == null) continue;
    counts[slot] = (counts[slot] ?? 0) + 1;
    final r = recovery[dayLabelOf(DateTime(t.year, t.month, t.day + 1))];
    if (r != null) (next[slot] ??= []).add(r);
  }
  final total = counts.values.fold(0, (a, b) => a + b);
  if (total < kSlotMinSessions) return null;
  final usual =
      counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  double? meanOf(TrainSlot s) {
    final xs = next[s];
    return xs == null || xs.length < kSlotMinSessions
        ? null
        : xs.reduce((a, b) => a + b) / xs.length;
  }

  final m = meanOf(TrainSlot.morning), e = meanOf(TrainSlot.evening);
  return TrainingTimes(counts, usual, counts[usual]! / total,
      m != null && e != null ? m : null, m != null && e != null ? e : null);
}

/// The last 7 days' mean of a metric against the [kPatternWeeks] weeks
/// before them.
typedef WeekVsUsual = ({PatternMetric metric, double week, double usual});

/// Null without 4 of the last 7 days and 14 of the weeks before.
WeekVsUsual? weekVsUsual(
  PatternMetric metric,
  Map<String, double> series,
  String today,
) {
  final end = DateTime.parse(today);
  final weekStart = DateTime(end.year, end.month, end.day - 6);
  final usualStart =
      DateTime(end.year, end.month, end.day - 6 - kPatternWeeks * 7);
  final week = <double>[], usual = <double>[];
  for (final e in series.entries) {
    final d = DateTime.tryParse(e.key);
    if (d == null || d.isAfter(end) || d.isBefore(usualStart)) continue;
    (d.isBefore(weekStart) ? usual : week).add(e.value);
  }
  if (week.length < 4 || usual.length < 14) return null;
  double mean(List<double> xs) => xs.reduce((a, b) => a + b) / xs.length;
  return (metric: metric, week: mean(week), usual: mean(usual));
}

/// "Monday" for 1.
String weekdayName(int weekday) => const [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
      'Sunday',
    ][weekday - 1];

// ── the fun ones ──────────────────────────────────────────────────────────

/// Days a group needs before its mean is compared with the other's.
const int kGroupMinDays = 4;

/// Two groups of days and a mean of something over each.
typedef GroupMeans = ({double a, double b, int na, int nb});

double _mean(List<double> xs) => xs.reduce((a, b) => a + b) / xs.length;

Iterable<MapEntry<DateTime, double>> _within(
    Map<String, double> series, String today) sync* {
  final end = DateTime.parse(today);
  final start = DateTime(end.year, end.month, end.day - kPatternWeeks * 7);
  for (final e in series.entries) {
    final d = DateTime.tryParse(e.key);
    if (d == null || d.isBefore(start) || d.isAfter(end)) continue;
    yield MapEntry(d, e.value);
  }
}

/// Recovery the morning after a hard day (strain [hard] or more) against
/// after an easy one (under [easy]). Null while either has fewer than
/// [kGroupMinDays] days.
GroupMeans? recoveryAfterStrain(
  Map<String, double> strain,
  Map<String, double> recovery,
  String today, {
  double hard = 14,
  double easy = 10,
}) {
  final h = <double>[], e = <double>[];
  for (final s in _within(strain, today)) {
    final r = recovery[dayLabelOf(DateTime(s.key.year, s.key.month, s.key.day + 1))];
    if (r == null) continue;
    if (s.value >= hard) {
      h.add(r);
    } else if (s.value < easy) {
      e.add(r);
    }
  }
  if (h.length < kGroupMinDays || e.length < kGroupMinDays) return null;
  return (a: _mean(h), b: _mean(e), na: h.length, nb: e.length);
}

/// Recovery on days after a night of [longMin] minutes or more against after
/// a shorter one. Null while either has fewer than [kGroupMinDays] days.
GroupMeans? recoveryBySleep(
  Map<String, double> sleepMin,
  Map<String, double> recovery,
  String today, {
  double longMin = 420,
}) {
  final l = <double>[], s = <double>[];
  for (final e in _within(sleepMin, today)) {
    final r = recovery[dayLabelOf(e.key)];
    if (r == null) continue;
    (e.value >= longMin ? l : s).add(r);
  }
  if (l.length < kGroupMinDays || s.length < kGroupMinDays) return null;
  return (a: _mean(l), b: _mean(s), na: l.length, nb: s.length);
}

/// Sleep on weekdays (Monday to Friday) against weekends, by the day the
/// night ended, in minutes. Null while either has fewer than [kGroupMinDays].
GroupMeans? sleepWeekdayVsWeekend(Map<String, double> sleepMin, String today) {
  final wd = <double>[], we = <double>[];
  for (final e in _within(sleepMin, today)) {
    (e.key.weekday >= 6 ? we : wd).add(e.value);
  }
  if (wd.length < kGroupMinDays || we.length < kGroupMinDays) return null;
  return (a: _mean(wd), b: _mean(we), na: wd.length, nb: we.length);
}

/// Days of the last [kPatternWeeks] weeks by strain band: under 10, 10 to
/// 14, 14 to 18, 18 and over. Null under 14 days.
List<int>? strainMix(Map<String, double> strain, String today) {
  final out = [0, 0, 0, 0];
  var n = 0;
  for (final e in _within(strain, today)) {
    out[e.value < 10 ? 0 : e.value < 14 ? 1 : e.value < 18 ? 2 : 3]++;
    n++;
  }
  return n < 14 ? null : out;
}

/// The mean of [series] in each of the last [kPatternWeeks] weeks, oldest
/// first, null for a week with under 3 days. Null with fewer than 4 weeks.
List<double?>? weeklyMeans(Map<String, double> series, String today) {
  final end = DateTime.parse(today);
  final out = <double?>[];
  for (var w = kPatternWeeks - 1; w >= 0; w--) {
    final vs = <double>[];
    for (var i = 0; i < 7; i++) {
      final d = DateTime(end.year, end.month, end.day - w * 7 - i);
      final v = series[dayLabelOf(d)];
      if (v != null) vs.add(v);
    }
    out.add(vs.length >= 3 ? _mean(vs) : null);
  }
  return out.whereType<double>().length < 4 ? null : out;
}
