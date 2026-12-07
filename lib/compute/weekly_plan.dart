// A weekly plan, and what a week of it came to.
//
// A plan is a set of goals held for a week, Monday to Sunday in local time:
//   * a METRIC goal is met on each day the day's value reaches its target, so
//     it can be met up to seven times a week;
//   * a BEHAVIOR goal is a journal yes/no, to do or to avoid, on so many days
//     a week. An answer is needed either way: an avoid goal is earned by
//     answering "no", never by not answering;
//   * an ACTIVITY goal is met on each day something of that type was logged,
//     on so many days a week.
//
// Progress is goal-days met over goal-days asked for, so a goal of three days
// counts as three however many days it was met on. A plan started on a
// Wednesday asks only for the days from Wednesday on. This file is pure maths
// and JSON; where the numbers come from is the screens' business.

import 'dart:math' as math;

import '../data/day_label.dart';
import '../data/plan_catalogue.dart';

const kPlanWeekDays = 7;

/// The Monday of the week that holds [day], as a day label.
String planWeekStart(String day) {
  final d = DateTime.parse(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day - (d.weekday - 1)));
}

/// [day] moved by [by] calendar days.
String planShift(String day, int by) {
  final d = DateTime.parse(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day + by));
}

/// The seven day labels of the week starting [weekStart].
List<String> planWeekDays(String weekStart) => [
  for (var i = 0; i < kPlanWeekDays; i++) planShift(weekStart, i),
];

class MetricGoal {
  const MetricGoal(this.metric, this.target);
  final String metric;
  final double target;

  MetricGoal withTarget(double t) => MetricGoal(metric, t);

  Map<String, dynamic> toJson() => {'m': metric, 't': target};
  static MetricGoal? fromJson(Object? j) {
    if (j is! Map || j['m'] is! String || j['t'] is! num) return null;
    return MetricGoal(j['m'] as String, (j['t'] as num).toDouble());
  }
}

class BehaviorGoal {
  const BehaviorGoal(this.key, {this.avoid = true, this.days = 3});
  final String key;

  /// Avoid it (earned by a "no") or do it (earned by a "yes").
  final bool avoid;
  final int days;

  BehaviorGoal copyWith({bool? avoid, int? days}) =>
      BehaviorGoal(key, avoid: avoid ?? this.avoid, days: days ?? this.days);

  Map<String, dynamic> toJson() => {'k': key, 'a': avoid, 'd': days};
  static BehaviorGoal? fromJson(Object? j) {
    if (j is! Map || j['k'] is! String) return null;
    final d = j['d'];
    return BehaviorGoal(
      j['k'] as String,
      avoid: j['a'] != false,
      days: d is num ? d.round().clamp(1, kPlanWeekDays) : 3,
    );
  }
}

class ActivityGoal {
  const ActivityGoal(this.type, {this.days = 1});

  /// A session type key (`Activity.typeKey`), or [kNapGoal].
  final String type;
  final int days;

  ActivityGoal copyWith({int? days}) =>
      ActivityGoal(type, days: days ?? this.days);

  Map<String, dynamic> toJson() => {'t': type, 'd': days};
  static ActivityGoal? fromJson(Object? j) {
    if (j is! Map || j['t'] is! String) return null;
    final d = j['d'];
    return ActivityGoal(
      j['t'] as String,
      days: d is num ? d.round().clamp(1, kPlanWeekDays) : 1,
    );
  }
}

/// The activity goal for a nap, which is not a session.
const kNapGoal = 'nap';

class WeeklyPlan {
  const WeeklyPlan({
    required this.id,
    required this.name,
    required this.icon,
    required this.tint,
    required this.description,
    this.metrics = const [],
    this.behaviors = const [],
    this.activities = const [],
  });

  /// `boost`, `feel`, `sleep` for the built-in plans, `custom` for your own.
  final String id;
  final String name;

  /// An icon key the screens draw ([planIconKey]s).
  final String icon;

  /// `orange`, `green`, `blue` or `slate`.
  final String tint;
  final String description;
  final List<MetricGoal> metrics;
  final List<BehaviorGoal> behaviors;
  final List<ActivityGoal> activities;

  bool get isEmpty =>
      metrics.isEmpty && behaviors.isEmpty && activities.isEmpty;

  WeeklyPlan copyWith({
    String? name,
    String? description,
    List<MetricGoal>? metrics,
    List<BehaviorGoal>? behaviors,
    List<ActivityGoal>? activities,
  }) => WeeklyPlan(
    id: id,
    name: name ?? this.name,
    icon: icon,
    tint: tint,
    description: description ?? this.description,
    metrics: metrics ?? this.metrics,
    behaviors: behaviors ?? this.behaviors,
    activities: activities ?? this.activities,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'icon': icon,
    'tint': tint,
    'desc': description,
    'metrics': [for (final m in metrics) m.toJson()],
    'behaviors': [for (final b in behaviors) b.toJson()],
    'activities': [for (final a in activities) a.toJson()],
  };

  static WeeklyPlan? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['name'] is! String) return null;
    List<T> list<T>(Object? raw, T? Function(Object?) f) =>
        raw is List ? [for (final e in raw) ?f(e)] : <T>[];
    return WeeklyPlan(
      id: j['id'] as String,
      name: j['name'] as String,
      icon: j['icon'] is String ? j['icon'] as String : 'notebook',
      tint: j['tint'] is String ? j['tint'] as String : 'slate',
      description: j['desc'] is String ? j['desc'] as String : '',
      metrics: [
        for (final m in list(j['metrics'], MetricGoal.fromJson))
          if (planMetric(m.metric) != null) m,
      ],
      behaviors: list(j['behaviors'], BehaviorGoal.fromJson),
      activities: list(j['activities'], ActivityGoal.fromJson),
    );
  }
}

/// The plan in force, and the day it began (from which its days count).
class ActivePlan {
  const ActivePlan(this.plan, this.startedOn);
  final WeeklyPlan plan;
  final String startedOn;

  Map<String, dynamic> toJson() => {'plan': plan.toJson(), 'since': startedOn};
  static ActivePlan? fromJson(Object? j) {
    if (j is! Map || j['since'] is! String) return null;
    final p = WeeklyPlan.fromJson(j['plan']);
    return p == null ? null : ActivePlan(p, j['since'] as String);
  }
}

/// How a day stands against the week being read.
enum PlanDayState {
  /// Before the plan began: not asked for.
  before,
  past,
  today,
  future,
}

/// One day of one goal.
class PlanCell {
  const PlanCell(
    this.day,
    this.state, {
    this.hit = false,
    this.answered = false,
    this.value,
  });
  final String day;
  final PlanDayState state;

  /// The goal was met on this day.
  final bool hit;

  /// There was something to judge: a value, or a journal answer.
  final bool answered;

  /// A metric's value that day.
  final double? value;
}

enum PlanGoalKind { metric, behavior, activity }

/// One goal over one week.
class GoalProgress {
  const GoalProgress({
    required this.kind,
    required this.id,
    required this.cells,
    required this.done,
    required this.target,
  });
  final PlanGoalKind kind;

  /// The metric id, behaviour key or activity type.
  final String id;
  final List<PlanCell> cells;

  /// Goal-days met (never more than [target]), and goal-days asked for.
  final int done, target;

  bool get complete => target > 0 && done >= target;
}

class WeekProgress {
  const WeekProgress(this.weekStart, this.goals);
  final String weekStart;
  final List<GoalProgress> goals;

  int get done => goals.fold(0, (a, g) => a + g.done);
  int get total => goals.fold(0, (a, g) => a + g.target);

  /// Goal-days met over goal-days asked for, 0 with nothing asked.
  double get fraction => total == 0 ? 0 : done / total;
  int get percent => (fraction * 100).round();

  /// Goals met outright.
  int get goalsDone => goals.where((g) => g.complete).length;
}

/// A journal answer reads as "yes" at 1 and over.
bool planAnswerYes(double v) => v >= 1;

/// Reads the week starting [weekStart] for [startedOn]'s plan, as of [today].
///
/// [series] is each metric's value per day, [answers] each day's journal
/// answers by key, and [activityDays] the days something of each type was
/// logged. A day after [today] is never judged, and today is judged only
/// where it already counts: a miss on today is not a miss yet.
WeekProgress evaluateWeek({
  required WeeklyPlan plan,
  required String startedOn,
  required String weekStart,
  required String today,
  Map<String, Map<String, double>> series = const {},
  Map<String, Map<String, double>> answers = const {},
  Map<String, Set<String>> activityDays = const {},
}) {
  final days = planWeekDays(weekStart);
  PlanDayState stateOf(String d) {
    if (d.compareTo(startedOn) < 0) return PlanDayState.before;
    final c = d.compareTo(today);
    return c < 0
        ? PlanDayState.past
        : c == 0
        ? PlanDayState.today
        : PlanDayState.future;
  }

  final states = [for (final d in days) stateOf(d)];
  final eligible = states.where((s) => s != PlanDayState.before).length;
  bool judged(PlanDayState s) =>
      s == PlanDayState.past || s == PlanDayState.today;

  final goals = <GoalProgress>[];

  for (final g in plan.metrics) {
    final m = planMetric(g.metric);
    if (m == null) continue;
    final cells = <PlanCell>[];
    var hits = 0;
    for (var i = 0; i < days.length; i++) {
      final double? v = judged(states[i]) ? (series[m.id]?[days[i]]) : null;
      final hit = v != null && m.meets(v, g.target);
      if (hit) hits++;
      cells.add(
        PlanCell(days[i], states[i], hit: hit, answered: v != null, value: v),
      );
    }
    goals.add(
      GoalProgress(
        kind: PlanGoalKind.metric,
        id: m.id,
        cells: cells,
        done: hits.clamp(0, eligible),
        target: eligible,
      ),
    );
  }

  for (final g in plan.behaviors) {
    final cells = <PlanCell>[];
    var hits = 0;
    for (var i = 0; i < days.length; i++) {
      final double? a = judged(states[i]) ? (answers[days[i]]?[g.key]) : null;
      final hit = a != null && (g.avoid ? !planAnswerYes(a) : planAnswerYes(a));
      if (hit) hits++;
      cells.add(PlanCell(days[i], states[i], hit: hit, answered: a != null));
    }
    final target = math.min(g.days, eligible);
    goals.add(
      GoalProgress(
        kind: PlanGoalKind.behavior,
        id: g.key,
        cells: cells,
        done: math.min(hits, target),
        target: target,
      ),
    );
  }

  for (final g in plan.activities) {
    final logged = activityDays[g.type] ?? const <String>{};
    final cells = <PlanCell>[];
    var hits = 0;
    for (var i = 0; i < days.length; i++) {
      final hit = judged(states[i]) && logged.contains(days[i]);
      if (hit) hits++;
      cells.add(
        PlanCell(days[i], states[i], hit: hit, answered: judged(states[i])),
      );
    }
    final target = math.min(g.days, eligible);
    goals.add(
      GoalProgress(
        kind: PlanGoalKind.activity,
        id: g.type,
        cells: cells,
        done: math.min(hits, target),
        target: target,
      ),
    );
  }

  return WeekProgress(weekStart, goals);
}

/// The mean of [series] over the [days] days up to and including [today],
/// counting only the days that have a value; null with none.
double? planAverage(
  Map<String, double>? series,
  String today, {
  int days = 30,
}) {
  if (series == null) return null;
  final from = planShift(today, -(days - 1));
  var n = 0;
  var sum = 0.0;
  for (final e in series.entries) {
    if (e.key.compareTo(from) < 0 || e.key.compareTo(today) > 0) continue;
    n++;
    sum += e.value;
  }
  return n == 0 ? null : sum / n;
}

/// The mean of the days in [weekDays] that have a value, up to [today].
double? planWeekAverage(
  Map<String, double>? series,
  List<String> weekDays,
  String today,
) {
  if (series == null) return null;
  final vs = [
    for (final d in weekDays)
      if (d.compareTo(today) <= 0 && series[d] != null) series[d]!,
  ];
  return vs.isEmpty ? null : vs.reduce((a, b) => a + b) / vs.length;
}

/// One goal's line on a finished week, written down when the week closes.
class GoalSnap {
  const GoalSnap(this.label, this.done, this.target);
  final String label;
  final int done, target;

  Map<String, dynamic> toJson() => {'l': label, 'd': done, 't': target};
  static GoalSnap? fromJson(Object? j) {
    if (j is! Map || j['l'] is! String) return null;
    return GoalSnap(
      j['l'] as String,
      (j['d'] as num?)?.toInt() ?? 0,
      (j['t'] as num?)?.toInt() ?? 0,
    );
  }

  bool get complete => target > 0 && done >= target;
}

/// A finished week of a plan.
class WeekResult {
  const WeekResult({
    required this.weekStart,
    required this.planId,
    required this.planName,
    required this.goals,
  });
  final String weekStart, planId, planName;
  final List<GoalSnap> goals;

  int get done => goals.fold(0, (a, g) => a + g.done);
  int get total => goals.fold(0, (a, g) => a + g.target);
  double get fraction => total == 0 ? 0 : done / total;
  int get percent => (fraction * 100).round();

  Map<String, dynamic> toJson() => {
    'w': weekStart,
    'id': planId,
    'n': planName,
    'g': [for (final g in goals) g.toJson()],
  };
  static WeekResult? fromJson(Object? j) {
    if (j is! Map || j['w'] is! String || j['n'] is! String) return null;
    return WeekResult(
      weekStart: j['w'] as String,
      planId: j['id'] is String ? j['id'] as String : 'custom',
      planName: j['n'] as String,
      goals: j['g'] is List
          ? [for (final e in j['g'] as List) ?GoalSnap.fromJson(e)]
          : const [],
    );
  }
}

/// Whether the week before [today]'s has results to show: a plan was running
/// in it and nobody has been shown them yet. Returns that week's start, or
/// null.
String? planResultsDue(ActivePlan? active, String today, String? seen) {
  if (active == null) return null;
  final last = planShift(planWeekStart(today), -7);
  // The plan has to have been running for some of last week.
  if (planShift(last, 6).compareTo(active.startedOn) < 0) return null;
  if (seen != null && seen.compareTo(last) >= 0) return null;
  return last;
}

/// The words under the gauge, by how much of the week was met.
({String title, String body}) planResultsMessage(double fraction) {
  if (fraction >= 1) {
    return (
      title: 'Full house',
      body: 'Every goal met. Keep this week as the standard.',
    );
  }
  if (fraction >= .67) {
    return (
      title: 'Nearly there',
      body: 'Most of your goals landed. One more push finishes the set.',
    );
  }
  if (fraction >= .34) {
    return (
      title: 'Building momentum',
      body: 'You met a good share of your goals. Keep the ones that worked.',
    );
  }
  return (
    title: 'Keep going',
    body: 'A hard week is still a start. Pick one goal and make it yours.',
  );
}
