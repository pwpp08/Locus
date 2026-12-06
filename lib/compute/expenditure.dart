// Energy expenditure for the nutrition feature — what the body burns per day.
//
// Three sources, best first, and the caller is told which one it got:
//  1. ADAPTIVE: logged intake on complete days minus the energy implied by the
//     smoothed weight change (`weightTrendEwma`). Needs real data: >= 14
//     complete logged days and >= 2 weight readings spanning >= 10 days inside
//     the last 28 days. Clamped to a plausible range, else not offered.
//  2. STRAP: the mean of the strap's TOTAL day energy (`calories_total`:
//     resting metabolism plus activity). Never `calories`, which is ACTIVE
//     energy only and reads about half of what a body burns. Days well under
//     the rest (band off for part of the day) are left out.
//  3. FORMULA: Mifflin-St Jeor x 1.4, from the profile.
// Nothing honest -> null (the UI shows a dash). Never fabricated.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../data/day_label.dart';
import '../data/journal_fields.dart' show weightTrendEwma;
import '../data/nutrition_store.dart';
import '../data/nutrition_goals.dart' show kKcalPerKg;

enum ExpenditureSource { adaptive, strap, formula }

class ExpenditureEstimate {
  const ExpenditureEstimate(this.kcal, this.source, this.days);

  /// Daily energy expenditure, kcal.
  final double kcal;
  final ExpenditureSource source;

  /// Days of data behind it (complete logged days for adaptive, strap days for
  /// strap, 0 for formula).
  final int days;
}

const double kExpenditureMin = 1200;
const double kExpenditureMax = 5000;
const int kAdaptiveWindowDays = 28;
const int kAdaptiveMinCompleteDays = 14;
const int kAdaptiveMinWeightSpanDays = 10;
const int kStrapWindowDays = 14;
const int kStrapMinDays = 3;

/// The strap's total energy for [day] (metric_series 'calories_total'), or
/// null when it has none. For today this is a so-far figure.
Future<double?> strapBurnForDay(Database db, String day) async {
  final rows = await db.query(
    'metric_series',
    columns: ['value'],
    where: "key = 'calories_total' AND date = ? AND value IS NOT NULL",
    whereArgs: [day],
    limit: 1,
  );
  if (rows.isEmpty) return null;
  final v = (rows.first['value'] as num?)?.toDouble();
  return v != null && v.isFinite && v > 0 ? v : null;
}

/// Pure core. [intakeByDay] holds ONLY complete logged days (day label ->
/// kcal); [weightByDay] raw weight readings in kg; [strapByDay] strap day
/// calories (past days only). [until] is the last day that may count (today is
/// excluded by the caller via the maps).
ExpenditureEstimate? computeExpenditure({
  required Map<String, double> intakeByDay,
  required Map<String, double> weightByDay,
  required Map<String, double> strapByDay,
  required DateTime until,
  Map<String, dynamic>? profile,
}) {
  final end = DateTime(until.year, until.month, until.day);
  final today = dayLabelOf(end);
  final from = dayLabelOf(DateTime(end.year, end.month, end.day - (kAdaptiveWindowDays - 1)));
  bool inWin(String d) => d.compareTo(from) >= 0 && d.compareTo(today) <= 0;

  // 1. adaptive
  final intake = [
    for (final e in intakeByDay.entries)
      if (inWin(e.key) && e.value.isFinite && e.value > 0) e.value,
  ];
  if (intake.length >= kAdaptiveMinCompleteDays) {
    final trend = weightTrendEwma({
      for (final e in weightByDay.entries)
        if (e.value.isFinite && e.value > 0) e.key: e.value,
    });
    final pts = [
      for (final k in trend.keys.toList()..sort())
        if (inWin(k)) k,
    ];
    if (pts.length >= 2) {
      final a = DateTime.parse(pts.first), b = DateTime.parse(pts.last);
      final span = calendarDaysBetween(a, b).abs();
      if (span >= kAdaptiveMinWeightSpanDays) {
        final meanIntake = intake.reduce((x, y) => x + y) / intake.length;
        final dKg = trend[pts.last]! - trend[pts.first]!;
        final est = meanIntake - dKg * kKcalPerKg / span;
        if (est >= kExpenditureMin && est <= kExpenditureMax) {
          return ExpenditureEstimate(est, ExpenditureSource.adaptive, intake.length);
        }
      }
    }
  }

  // 2. strap
  final sFrom = dayLabelOf(DateTime(end.year, end.month, end.day - (kStrapWindowDays - 1)));
  final strap = [
    for (final e in strapByDay.entries)
      if (e.key.compareTo(sFrom) >= 0 &&
          e.key.compareTo(today) <= 0 &&
          e.value.isFinite &&
          e.value >= 800 &&
          e.value <= 10000)
        e.value,
  ];
  // A day the band was off for hours reads low (its resting energy only
  // counts the minutes worn): drop days under 80% of the median.
  if (strap.length >= kStrapMinDays) {
    final sorted = [...strap]..sort();
    final median = sorted[sorted.length ~/ 2];
    strap.removeWhere((v) => v < median * 0.8);
  }
  if (strap.length >= kStrapMinDays) {
    return ExpenditureEstimate(
      strap.reduce((x, y) => x + y) / strap.length,
      ExpenditureSource.strap,
      strap.length,
    );
  }

  // 3. formula
  final f = formulaExpenditure(profile, weightByDay);
  return f == null ? null : ExpenditureEstimate(f, ExpenditureSource.formula, 0);
}

/// Mifflin-St Jeor x 1.4. Null unless age, sex ('m'/'f'), height and a weight
/// (latest reading, else the profile's) are all known.
double? formulaExpenditure(
  Map<String, dynamic>? profile,
  Map<String, double> weightByDay,
) {
  final age = (profile?['age'] as num?)?.toDouble();
  final h = (profile?['height_cm'] as num?)?.toDouble();
  final sex = (profile?['sex'] as String?)?.toLowerCase();
  double? w;
  if (weightByDay.isNotEmpty) {
    w = weightByDay[(weightByDay.keys.toList()..sort()).last];
  }
  w ??= (profile?['weight_kg'] as num?)?.toDouble();
  if (age == null || h == null || w == null || sex == null) return null;
  if (age <= 0 || h <= 0 || w <= 0) return null;
  final base = 10 * w + 6.25 * h - 5 * age;
  final bmr = switch (sex) {
    'm' || 'male' => base + 5,
    'f' || 'female' => base - 161,
    _ => null,
  };
  return bmr == null ? null : bmr * 1.4;
}

Future<Map<String, dynamic>?> _loadProfile() async {
  try {
    final raw = (await SharedPreferences.getInstance()).getString('local_profile_json');
    if (raw == null) return null;
    return (jsonDecode(raw) as Map).cast<String, dynamic>();
  } catch (_) {
    return null;
  }
}

/// Reads the db and decides. [until] defaults to now; today is excluded from
/// every average (it is in progress). [profile] defaults to the stored local
/// profile.
Future<ExpenditureEstimate?> estimateExpenditure(
  Database db, {
  DateTime? until,
  Map<String, dynamic>? profile,
}) async {
  final now = until ?? DateTime.now();
  final todayStr = dayLabelOf(now);
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  final since = dayLabelOf(DateTime(now.year, now.month, now.day - 60));

  final win = await NutritionDb.window(db, days: kAdaptiveWindowDays, now: yesterday, today: todayStr);
  final intake = <String, double>{
    for (final d in win.days)
      if (d.countsTowardAverages && d.kcal.value != null) d.date: d.kcal.value!,
  };

  final wRows = await db.query(
    'journal_metric',
    where: "field = 'weight_kg' AND date >= ?",
    whereArgs: [since],
  );
  final weights = <String, double>{
    for (final r in wRows)
      if ((r['value'] as num?) != null && (r['value'] as num) > 0)
        r['date'] as String: (r['value'] as num).toDouble(),
  };

  final sRows = await db.query(
    'metric_series',
    where: "key = 'calories_total' AND value IS NOT NULL AND date >= ? AND date < ?",
    whereArgs: [since, todayStr],
  );
  final strap = <String, double>{
    for (final r in sRows) r['date'] as String: (r['value'] as num).toDouble(),
  };

  return computeExpenditure(
    intakeByDay: intake,
    weightByDay: weights,
    strapByDay: strap,
    until: yesterday,
    profile: profile ?? await _loadProfile(),
  );
}
