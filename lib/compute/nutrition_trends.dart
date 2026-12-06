// What the nutrition Trends page shows, worked out from the log, the journal's
// weights and the strap. Pure: [buildWeightChanges] and the [TrendsData]
// getters take plain maps so they are testable without a database;
// [loadTrends] is the one place that reads it.
//
// Honesty: an average counts COMPLETE days only (the store flags the rest),
// the weight line is the smoothed trend on the days a weight was entered
// (never interpolated), and a figure with no honest source is null, which the
// screen draws as a dash.

import 'package:sqflite/sqflite.dart';

import '../data/day_label.dart';
import '../data/journal_fields.dart' show weightTrendEwma;
import '../data/nutrition_goals.dart';
import '../data/nutrition_store.dart';
import 'expenditure.dart';

/// How many days the page reads (the longer of its two ranges).
const int kTrendsDays = 30;

/// The weight card looks this far back.
const int kWeightDays = 90;

/// The spans of the weight-changes table.
const List<int> kChangeSpans = [7, 14, 30, 90];

/// Weight change over [days] days, kg (signed), or null when the data does not
/// reach that far back honestly.
class WeightChange {
  const WeightChange(this.days, this.kg);
  final int days;
  final double? kg;
}

/// The weight trend's change over each of [spans], measured from the newest
/// trend point. The newest point must be at most a week old (an older one is
/// not "now"), and the point it is compared with must sit within half the span
/// (at least a week) of the day that many days back, so a reading from last
/// spring is not passed off as a month ago. Null otherwise: never a zero.
List<WeightChange> buildWeightChanges(
  Map<String, double> trend,
  String today, {
  List<int> spans = kChangeSpans,
}) {
  final keys = trend.keys.toList()..sort();
  final end = DateTime.parse(today);

  String? lastOnOrBefore(String day) {
    String? out;
    for (final k in keys) {
      if (k.compareTo(day) <= 0) {
        out = k;
      } else {
        break;
      }
    }
    return out;
  }

  final cur = lastOnOrBefore(today);
  final curFresh = cur != null &&
      calendarDaysBetween(DateTime.parse(cur), end).abs() <= 7;
  return [
    for (final n in spans)
      WeightChange(n, () {
        if (!curFresh) return null;
        final target = DateTime(end.year, end.month, end.day - n);
        final anchor = lastOnOrBefore(dayLabelOf(target));
        if (anchor == null) return null;
        final slack = n ~/ 2 < 7 ? 7 : n ~/ 2;
        if (calendarDaysBetween(DateTime.parse(anchor), target).abs() > slack) {
          return null;
        }
        return trend[cur]! - trend[anchor]!;
      }()),
  ];
}

class TrendsData {
  const TrendsData({
    required this.window,
    required this.today,
    required this.strap,
    required this.weightRaw,
    required this.expenditure,
    required this.goals,
  });

  /// The trailing [kTrendsDays] days, oldest first, today last.
  final NutritionWindow window;
  final String today;

  /// The strap's total day energy (rest + activity), by day label (past days
  /// only).
  final Map<String, double> strap;

  /// Weights entered in the journal, kg, by day label.
  final Map<String, double> weightRaw;
  final ExpenditureEstimate? expenditure;
  final NutritionGoals goals;

  /// The last [days] days of the window.
  NutritionWindow last(int days) {
    final d = window.days;
    return NutritionWindow(d.sublist(d.length > days ? d.length - days : 0));
  }

  /// The smoothed weight trend, on the days a weight was entered.
  Map<String, double> get weightTrend => weightTrendEwma(weightRaw);

  List<WeightChange> get weightChanges =>
      buildWeightChanges(weightTrend, today);

  /// The newest trend weight, only while it is recent enough to be "now".
  double? get weightNow {
    final t = weightTrend;
    if (t.isEmpty) return null;
    final k = (t.keys.toList()..sort()).last;
    if (calendarDaysBetween(DateTime.parse(k), DateTime.parse(today)).abs() >
        7) {
      return null;
    }
    return t[k];
  }

  /// The strap's mean burn over the past days of the last [days] (today is
  /// still running, so it is left out), and how many days that is.
  ({double? kcal, int days}) burn(int days) {
    final vs = <double>[
      for (final d in last(days).days)
        if (d.date != today && strap[d.date] != null) strap[d.date]!,
    ];
    if (vs.isEmpty) return (kcal: null, days: 0);
    return (kcal: vs.reduce((a, b) => a + b) / vs.length, days: vs.length);
  }
}

/// Reads the log, the weights, the strap and the expenditure estimate.
Future<TrendsData> loadTrends(Database db, {DateTime? now}) async {
  final end = now ?? DateTime.now();
  final today = dayLabelOf(end);
  final window = await NutritionDb.window(db, days: kTrendsDays, now: end);
  final since = dayLabelOf(DateTime(end.year, end.month, end.day - 400));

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

  final first = window.days.first.date;
  final sRows = await db.query(
    'metric_series',
    where: "key = 'calories_total' AND value IS NOT NULL AND date >= ? AND date < ?",
    whereArgs: [first, today],
  );
  final strap = <String, double>{
    for (final r in sRows)
      if ((r['value'] as num) > 0)
        r['date'] as String: (r['value'] as num).toDouble(),
  };

  return TrendsData(
    window: window,
    today: today,
    strap: strap,
    weightRaw: weights,
    expenditure: await estimateExpenditure(db, until: end),
    goals: await NutritionGoals.load(),
  );
}
