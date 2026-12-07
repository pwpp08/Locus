// Where a weekly plan reads its days from: the daily series behind each
// metric, the journal's yes/no answers, the logged sessions and naps; and the
// person's own recovery impact for a behavior. Everything is a read of data the
// app already holds, so a plan never invents a number.

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../compute/behavior_impact.dart';
import '../../compute/weekly_plan.dart';
import '../../data/day_label.dart';
import '../../data/journal_fields.dart';
import '../../data/local_repository.dart';
import '../activity/catalogue.dart' show activityByName;
import '../screens/behavior_insights.dart' show BehaviorInsightsData;
import '../screens/dial_parts.dart' show dialSeries;
import '../../data/plan_catalogue.dart';

/// Everything a week is read from.
class PlanInputs {
  const PlanInputs({
    this.series = const {},
    this.answers = const {},
    this.activityDays = const {},
    this.custom = const [],
    this.impacts = const {},
  });

  /// Metric id → day → value.
  final Map<String, Map<String, double>> series;

  /// Day → journal key → answer (1 yes, 0 no).
  final Map<String, Map<String, double>> answers;

  /// Activity type (or [kNapGoal]) → the days it was logged.
  final Map<String, Set<String>> activityDays;

  /// The person's own journal questions.
  final List<JournalFieldSpec> custom;

  /// Behavior key → points of next-morning Recovery between the days they did
  /// it and the days they did not. Absent until there are enough days of both.
  final Map<String, double> impacts;
}

/// The stored session type as a goal key: the catalogue's name for it.
String planActivityKey(String? type) {
  if (type == null) return '';
  return activityByName(type)?.typeKey ??
      type.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
}

/// Loads what [plan] needs for the days [from]..[to] (day labels). Missing
/// pieces come back empty: a plan with no data yet is a plan of empty days.
Future<PlanInputs> loadPlanInputs(
  LocalRepository? repo,
  WeeklyPlan plan, {
  required String from,
  required String to,
  String? today,
  bool withImpacts = false,
}) async {
  if (repo == null) return const PlanInputs();
  final series = <String, Map<String, double>>{};
  for (final g in plan.metrics) {
    final m = planMetric(g.metric);
    if (m == null) continue;
    try {
      series[m.id] = await dialSeries(repo, m.series);
    } catch (_) {
      series[m.id] = const {};
    }
  }

  final answers = <String, Map<String, double>>{};
  var custom = const <JournalFieldSpec>[];
  if (plan.behaviors.isNotEmpty) {
    try {
      final got = await repo.getJournalMetricsSince(from);
      for (final e in got.entries) {
        if (e.key.compareTo(to) > 0) continue;
        answers[e.key] = {
          for (final f in e.value.entries) f.key: f.value.value,
        };
      }
      custom = [
        for (final f in await repo.getJournalFields())
          if (f.custom) f,
      ];
    } catch (_) {
      /* unanswered */
    }
  }

  final days = <String, Set<String>>{};
  if (plan.activities.any((a) => a.type != kNapGoal)) {
    try {
      final start = localDayStartSec(from);
      final end = localDayStartSec(planShift(to, 1));
      for (final s in await repo.getSessions(
        from: start,
        to: end,
        includeDetected: false,
      )) {
        final at = s['start_ts'];
        if (at is! num) continue;
        final key = planActivityKey(s['type'] as String?);
        (days[key] ??= {}).add(
          dayLabelOf(DateTime.fromMillisecondsSinceEpoch(at.toInt() * 1000)),
        );
      }
    } catch (_) {
      /* none logged */
    }
  }
  if (plan.activities.any((a) => a.type == kNapGoal)) {
    var d = from;
    for (var i = 0; i < 70 && d.compareTo(to) <= 0; i++) {
      try {
        final naps = (await repo.getDayNaps(d))['naps'];
        if (naps is List && naps.isNotEmpty) (days[kNapGoal] ??= {}).add(d);
      } catch (_) {
        /* no nap read */
      }
      // A nap the person logged in the journal counts too.
      if ((answers[d]?['bhv_nap'] ?? 0) >= 1) (days[kNapGoal] ??= {}).add(d);
      d = planShift(d, 1);
    }
  }

  final impacts = withImpacts && plan.behaviors.isNotEmpty
      ? await loadBehaviorImpacts(repo, today ?? todayLabel())
      : const <String, double>{};

  return PlanInputs(
    series: series,
    answers: answers,
    activityDays: days,
    custom: custom,
    impacts: impacts,
  );
}

/// The person's own recovery impact by behavior key, for those with enough
/// days on both sides.
Future<Map<String, double>> loadBehaviorImpacts(
  LocalRepository repo,
  String day,
) async {
  try {
    final got = await BehaviorInsightsData.load(repo, day);
    return impactsByKey(got.data.behaviors);
  } catch (_) {
    return const {};
  }
}

/// Maps the insight rows onto the journal's behaviors by name. A row with too
/// few days has no impact and is left out.
@visibleForTesting
Map<String, double> impactsByKey(Iterable<BehaviorImpact> rows) {
  final byName = <String, double>{};
  for (final r in rows) {
    final v = r.impact;
    if (v == null || r.minutes) continue;
    if (r.kind != BehaviorKind.journalAnswer &&
        r.kind != BehaviorKind.journalTag) {
      continue;
    }
    byName[r.title.toLowerCase()] = v;
  }
  return {
    for (final b in kJournalBehaviors) b.key: ?byName[b.name.toLowerCase()],
  };
}

/// "−3% your recovery" / "+2% your recovery", or null when the effect rounds
/// to nothing.
String? planImpactText(double? points) {
  if (points == null) return null;
  final n = points.round();
  if (n == 0) return null;
  return '${n < 0 ? '−' : '+'}${n.abs()}% your recovery';
}

/// A behavior's name for a goal: the catalogue's, a question of the person's
/// own, or the key as a last resort.
String planBehaviorName(
  String key, [
  List<JournalFieldSpec> custom = const [],
]) {
  final b = kJournalBehaviorsByKey[key];
  if (b != null) return b.name;
  final s = journalFieldSpec(key, custom: custom);
  return s?.label ?? key;
}

/// The question a behavior asks, for its ⓘ.
String planBehaviorQuestion(
  String key, [
  List<JournalFieldSpec> custom = const [],
]) {
  final b = kJournalBehaviorsByKey[key];
  if (b != null) return b.question;
  final s = journalFieldSpec(key, custom: custom);
  return s == null ? '' : '${s.label}?';
}

/// An activity goal's name.
String planActivityName(String type) {
  if (type == kNapGoal) return 'Nap';
  final a = activityByName(type);
  if (a != null) return a.name;
  final t = type.replaceAll('_', ' ');
  return t.isEmpty ? type : '${t[0].toUpperCase()}${t.substring(1)}';
}

/// One goal in words, as it reads on Home and on the results screen.
String planGoalLabel(
  WeeklyPlan plan,
  GoalProgress g, [
  List<JournalFieldSpec> custom = const [],
]) {
  switch (g.kind) {
    case PlanGoalKind.metric:
      final m = planMetric(g.id);
      final t = plan.metrics.where((e) => e.metric == g.id).firstOrNull;
      return m == null || t == null ? g.id : m.goalTitle(t.target);
    case PlanGoalKind.behavior:
      final b = plan.behaviors.where((e) => e.key == g.id).firstOrNull;
      final name = planBehaviorName(g.id, custom);
      return (b?.avoid ?? true) ? 'Avoid $name' : name;
    case PlanGoalKind.activity:
      return planActivityName(g.id);
  }
}

/// The week as the results screen keeps it.
WeekResult planResultOf(
  WeeklyPlan plan,
  WeekProgress p, [
  List<JournalFieldSpec> custom = const [],
]) {
  return WeekResult(
    weekStart: p.weekStart,
    planId: plan.id,
    planName: plan.name,
    goals: [
      for (final g in p.goals)
        GoalSnap(planGoalLabel(plan, g, custom), g.done, g.target),
    ],
  );
}
