// Pregnancy weeks, trimesters and the expected trend of resting heart rate
// and HRV.
//
// Gestational age counts from 280 days (40 weeks) before the due date, as
// clinics do. Weeks 1–13 are the first trimester, 14–27 the second, 28 on the
// third; the twelve weeks after delivery are the "fourth trimester".
//
// THE EXPECTED TREND is the average shape published wearable studies of
// pregnancy report: resting heart rate climbs from early pregnancy to a peak
// in the third trimester (about +12 bpm around week 33, easing slightly
// before birth) and HRV falls to a low around week 33, recovering a little by
// birth; both drift back to the pre-pregnancy level over the twelve weeks
// after delivery. Source: Sarhaddi F. et al., "Trends in heart rate and heart
// rate variability during pregnancy and the 3-month postpartum period",
// JMIR mHealth and uHealth 2022; Grym K. et al., "Feasibility of smart
// wristbands for continuous monitoring during pregnancy and one month after
// birth", BMC Pregnancy and Childbirth 2019. The shape is centred on the
// person's own baseline (their median over the 90 days before conception)
// with a band of their own day-to-day spread, so it is never a population
// number printed as theirs, and with no baseline no band is drawn.

import 'dart:math' as math;

import 'cycle_model.dart' show daysBetween, plusDays;

enum PregMetric { rhr, hrv }

DateTime conceptionOf(DateTime due) => plusDays(due, -280);

/// Gestational week on [day] (1-based), or past 40 after the due date.
int pregnancyWeek(DateTime due, DateTime day) =>
    (daysBetween(conceptionOf(due), day) ~/ 7 + 1).clamp(1, 44);

int weeksRemaining(DateTime due, DateTime day) =>
    math.max(0, (daysBetween(day, due) / 7).ceil());

/// 1, 2 or 3.
int trimesterOf(int week) => week <= 13 ? 1 : (week <= 27 ? 2 : 3);

String trimesterOrdinal(int t) => switch (t) {
      1 => '1st',
      2 => '2nd',
      3 => '3rd',
      _ => '4th',
    };

String trimesterWord(int t) => switch (t) {
      1 => 'first',
      2 => 'second',
      _ => 'third',
    };

double _smooth(double x) {
  final t = x.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// The expected change at gestational week [w] (0..40, then 40..52 after
/// birth): for RHR in bpm, for HRV as a fraction of baseline (−0.25 = 25 %
/// lower).
double expectedShift(PregMetric m, double w) {
  if (m == PregMetric.rhr) {
    if (w <= 33) return 12 * _smooth(w / 33);
    if (w <= 40) return 12 - 2 * _smooth((w - 33) / 7);
    return 10 * (1 - _smooth((w - 40) / 12));
  }
  if (w <= 33) return -.25 * _smooth(w / 33);
  if (w <= 40) return -.25 + .08 * _smooth((w - 33) / 7);
  return -.17 * (1 - _smooth((w - 40) / 12));
}

/// The person's baseline: median and spread (median absolute deviation) of
/// [values] by day over the 90 days before conception.
({double mid, double spread})? baselineOf(
    Map<String, double> values, DateTime due) {
  final c = conceptionOf(due);
  final from = plusDays(c, -90);
  final xs = <double>[];
  for (final e in values.entries) {
    final d = DateTime.tryParse(e.key);
    if (d == null || d.isBefore(from) || !d.isBefore(c)) continue;
    xs.add(e.value);
  }
  if (xs.length < 14) return null;
  xs.sort();
  final mid = xs[xs.length ~/ 2];
  final dev = [for (final x in xs) (x - mid).abs()]..sort();
  return (mid: mid, spread: math.max(dev[dev.length ~/ 2], mid * .04));
}

/// The expected band at week [w] around [base]: (low, high).
(double, double) expectedBand(
    PregMetric m, double w, ({double mid, double spread}) base) {
  final centre = m == PregMetric.rhr
      ? base.mid + expectedShift(m, w)
      : base.mid * (1 + expectedShift(m, w));
  final half = base.spread * 1.5;
  return (centre - half, centre + half);
}

/// Weekly means of [values] by gestational week (fractional weeks allowed
/// past 40 for postpartum), oldest first.
List<(double, double)> weeklyMeans(Map<String, double> values, DateTime due) {
  final c = conceptionOf(due);
  final buckets = <int, List<double>>{};
  for (final e in values.entries) {
    final d = DateTime.tryParse(e.key);
    if (d == null) continue;
    final days = daysBetween(c, DateTime(d.year, d.month, d.day));
    if (days < 0 || days > 52 * 7) continue;
    (buckets[days ~/ 7] ??= []).add(e.value);
  }
  final keys = buckets.keys.toList()..sort();
  return [
    for (final k in keys)
      (
        k + .5,
        buckets[k]!.reduce((a, b) => a + b) / buckets[k]!.length,
      ),
  ];
}

/// The note under the chart for week [w] (a plain, general line; the coach
/// takes the questions).
String weeklyNote(int w, {bool postpartum = false, int ppWeek = 0}) {
  if (postpartum) {
    return ppWeek <= 2
        ? 'In your first few weeks postpartum, focus on recovery and bonding '
            'with your baby. Gentle movements like walking around the house '
            'can help with circulation, but rest is paramount. Allow your '
            'body to heal and adjust to the new demands of parenthood.'
        : 'Your heart rate and HRV usually drift back toward your '
            'pre-pregnancy baseline over these weeks. Build activity back '
            'gradually, and check with your provider before returning to '
            'intense training.';
  }
  if (w >= 39) {
    return 'At Week $w, prioritize relaxation and energy conservation. Light '
        'walking and prenatal yoga can help maintain muscle tone and ease '
        'anxiety as you approach labor.';
  }
  if (w >= 36) {
    return "By Week $w, it's crucial to stay as comfortable as possible. "
        'Focus on gentle stretching and light walks, which can help engage '
        "the baby's head into the pelvis.";
  }
  if (w >= 28) {
    return 'In the third trimester your resting heart rate is usually at its '
        'highest and HRV at its lowest. Lower intensity, longer warm-ups and '
        'more sleep help your body keep up.';
  }
  if (w >= 14) {
    return 'The second trimester often brings more energy. Steady, moderate '
        'exercise is usually well tolerated; keep effort conversational and '
        'stay well hydrated.';
  }
  return 'Every pregnancy is unique. In the first trimester it is typical to '
      'see your resting heart rate rise and, in some cases, your HRV fall. '
      'Rest when you need to.';
}
