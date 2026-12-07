import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/weekly_plan.dart';
import 'package:openstrap_edge/data/plan_catalogue.dart';
import 'package:openstrap_edge/data/plan_presets.dart';

// 2026-07-27 is a Monday.
const mon = '2026-07-27';

WeeklyPlan _plan({
  List<MetricGoal> metrics = const [],
  List<BehaviorGoal> behaviors = const [],
  List<ActivityGoal> activities = const [],
}) => kPlanCustom.copyWith(
  metrics: metrics,
  behaviors: behaviors,
  activities: activities,
);

void main() {
  group('weeks', () {
    test('a week runs Monday to Sunday', () {
      expect(planWeekStart('2026-07-27'), mon);
      expect(planWeekStart('2026-07-29'), mon);
      expect(planWeekStart('2026-08-02'), mon);
      expect(planWeekStart('2026-08-03'), '2026-08-03');
      expect(planWeekDays(mon).last, '2026-08-02');
      expect(planWeekDays(mon).length, 7);
    });

    test('a week crosses a month and a year', () {
      expect(planWeekStart('2027-01-01'), '2026-12-28');
      expect(planShift('2026-12-31', 2), '2027-01-02');
      expect(planShift('2026-03-01', -1), '2026-02-28');
    });
  });

  group('metric goals', () {
    final plan = _plan(metrics: [const MetricGoal('sleep_performance', 88)]);

    test('every day at or over the target counts', () {
      final p = evaluateWeek(
        plan: plan,
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-29',
        series: {
          'sleep_performance': {
            '2026-07-27': 78,
            '2026-07-28': 88.4,
            '2026-07-29': 91,
          },
        },
      );
      final g = p.goals.single;
      expect(g.done, 2);
      expect(g.target, 7);
      expect(g.cells.map((c) => c.hit), [
        false,
        true,
        true,
        false,
        false,
        false,
        false,
      ]);
      expect(p.percent, 29);
    });

    test('a value is compared as the number it is shown as', () {
      final p = evaluateWeek(
        plan: plan,
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-27',
        series: {
          'sleep_performance': {'2026-07-27': 87.6},
        },
      );
      expect(p.goals.single.done, 1);
    });

    test('lower is better for resting heart rate', () {
      final p = evaluateWeek(
        plan: _plan(metrics: [const MetricGoal('resting_hr', 58)]),
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-28',
        series: {
          'resting_hr': {'2026-07-27': 57.2, '2026-07-28': 60},
        },
      );
      expect(p.goals.single.done, 1);
    });

    test('days after today are never judged, today may still be missing', () {
      final p = evaluateWeek(
        plan: plan,
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-28',
        series: {
          'sleep_performance': {
            '2026-07-28': 60,
            '2026-07-30': 99, // a stray future value
          },
        },
      );
      final cells = p.goals.single.cells;
      expect(cells[1].state, PlanDayState.today);
      expect(cells[1].hit, isFalse);
      expect(cells[3].state, PlanDayState.future);
      expect(cells[3].hit, isFalse);
      expect(p.goals.single.done, 0);
    });

    test('hours of sleep compare in minutes', () {
      final p = evaluateWeek(
        plan: _plan(metrics: [const MetricGoal('hours_of_sleep', 420)]),
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-29',
        series: {
          'hours_of_sleep': {
            '2026-07-27': 419,
            '2026-07-28': 420,
            '2026-07-29': 455,
          },
        },
      );
      expect(p.goals.single.done, 2);
    });
  });

  group('behavior goals', () {
    test('an avoid goal is earned by a no, not by silence', () {
      final p = evaluateWeek(
        plan: _plan(behaviors: [const BehaviorGoal('bhv_late_meal', days: 3)]),
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-30',
        answers: {
          '2026-07-27': {'bhv_late_meal': 0},
          '2026-07-28': {'bhv_late_meal': 1},
          // 29th not answered
          '2026-07-30': {'bhv_late_meal': 0},
        },
      );
      final g = p.goals.single;
      expect(g.done, 2);
      expect(g.target, 3);
      expect(g.cells[0].hit, isTrue);
      expect(g.cells[1].hit, isFalse);
      expect(g.cells[1].answered, isTrue);
      expect(g.cells[2].answered, isFalse);
      expect(g.cells[3].hit, isTrue);
    });

    test('a do goal is earned by a yes', () {
      final p = evaluateWeek(
        plan: _plan(
          behaviors: [
            const BehaviorGoal('bhv_stretching', avoid: false, days: 2),
          ],
        ),
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-29',
        answers: {
          '2026-07-27': {'bhv_stretching': 1},
          '2026-07-28': {'bhv_stretching': 0},
          '2026-07-29': {'bhv_stretching': 1},
        },
      );
      expect(p.goals.single.done, 2);
      expect(p.goals.single.complete, isTrue);
    });

    test('more days than asked for do not count past the goal', () {
      final p = evaluateWeek(
        plan: _plan(behaviors: [const BehaviorGoal('bhv_late_meal', days: 2)]),
        startedOn: mon,
        weekStart: mon,
        today: '2026-08-02',
        answers: {
          for (final d in planWeekDays(mon)) d: {'bhv_late_meal': 0},
        },
      );
      expect(p.goals.single.done, 2);
      expect(p.goals.single.target, 2);
      expect(p.percent, 100);
    });
  });

  group('activity goals', () {
    test('a day with a session of that type counts once', () {
      final p = evaluateWeek(
        plan: _plan(activities: [const ActivityGoal('running', days: 2)]),
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-30',
        activityDays: {
          'running': {'2026-07-27', '2026-07-29'},
          'walking': {'2026-07-28'},
        },
      );
      expect(p.goals.single.done, 2);
      expect(p.goals.single.cells[1].hit, isFalse);
    });

    test('a nap is an activity of its own', () {
      final p = evaluateWeek(
        plan: _plan(activities: [const ActivityGoal(kNapGoal)]),
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-28',
        activityDays: {
          kNapGoal: {'2026-07-28'},
        },
      );
      expect(p.goals.single.complete, isTrue);
    });
  });

  group('partial weeks and totals', () {
    test('a plan started midweek asks only for the days from then on', () {
      final p = evaluateWeek(
        plan: _plan(
          metrics: [const MetricGoal('sleep_performance', 88)],
          behaviors: [const BehaviorGoal('bhv_late_meal', days: 5)],
        ),
        startedOn: '2026-07-30', // Thursday
        weekStart: mon,
        today: '2026-08-01',
        series: {
          'sleep_performance': {
            '2026-07-27': 99, // before the plan: ignored
            '2026-07-30': 90,
          },
        },
      );
      final m = p.goals[0], b = p.goals[1];
      expect(m.target, 4); // Thu to Sun
      expect(m.done, 1);
      expect(m.cells.first.state, PlanDayState.before);
      expect(m.cells.first.hit, isFalse); // a value, but not asked for
      expect(b.target, 4); // five days cannot fit in four
    });

    test('progress is goal-days met over goal-days asked for', () {
      final p = evaluateWeek(
        plan: _plan(
          metrics: [const MetricGoal('sleep_performance', 80)],
          behaviors: [const BehaviorGoal('bhv_late_meal', days: 3)],
        ),
        startedOn: mon,
        weekStart: mon,
        today: '2026-08-02',
        series: {
          'sleep_performance': {
            for (final d in planWeekDays(mon).take(5)) d: 85,
          },
        },
        answers: {
          for (final d in planWeekDays(mon).take(3)) d: {'bhv_late_meal': 0},
        },
      );
      expect(p.total, 10);
      expect(p.done, 8);
      expect(p.percent, 80);
      expect(p.goalsDone, 1);
    });

    test('an empty plan, or a week before the plan, asks for nothing', () {
      final e = evaluateWeek(
        plan: kPlanCustom,
        startedOn: mon,
        weekStart: mon,
        today: '2026-07-28',
      );
      expect(e.total, 0);
      expect(e.fraction, 0);
      final before = evaluateWeek(
        plan: _plan(metrics: [const MetricGoal('steps', 8000)]),
        startedOn: '2026-08-03',
        weekStart: mon,
        today: '2026-08-04',
      );
      expect(before.total, 0);
    });
  });

  group('averages and targets', () {
    test('the 30-day average counts only days with a value', () {
      final s = {
        '2026-07-29': 80.0,
        '2026-07-28': 90.0,
        '2026-06-01': 10.0, // older than 30 days
        '2026-07-30': 1000.0, // after today
      };
      expect(planAverage(s, '2026-07-29'), 85);
      expect(planAverage(const {}, '2026-07-29'), isNull);
      expect(planAverage(null, '2026-07-29'), isNull);
    });

    test('a target starts a modest step above the average, inside limits', () {
      final perf = planMetric('sleep_performance')!;
      expect(perf.suggest(83), 88);
      expect(perf.suggest(99), 100);
      expect(perf.suggest(null), 85);
      final hours = planMetric('hours_of_sleep')!;
      expect(hours.suggest(405), 420); // 6:45 to 7:00
      final rhr = planMetric('resting_hr')!;
      expect(rhr.suggest(62), 60);
      expect(rhr.suggest(36), 35);
    });

    test('tiers follow the metric', () {
      final perf = planMetric('sleep_performance')!;
      expect(perf.tierOf(60), PlanTier.poor);
      expect(perf.tierOf(78), PlanTier.sufficient);
      expect(perf.tierOf(90), PlanTier.optimal);
      expect(planMetric('hrv')!.tierOf(60), isNull);
      expect(planMetric('resting_hr')!.tierOf(75), PlanTier.poor);
      expect(planMetric('resting_hr')!.tierOf(55), PlanTier.optimal);
    });

    test('numbers are written as the app writes them', () {
      expect(planMetric('hours_of_sleep')!.number(405), '6:45');
      expect(planMetric('sleep_performance')!.text(88), '88%');
      expect(planMetric('steps')!.number(8500), '8,500');
      expect(planMetric('hrv')!.text(58), '58 ms');
      expect(
        planMetric('sleep_performance')!.goalTitle(88),
        '88%+ Sleep Performance',
      );
    });
  });

  group('storage and results', () {
    test('a plan survives its own JSON', () {
      final a = ActivePlan(kPlanSleep, '2026-07-29');
      final b = ActivePlan.fromJson(a.toJson())!;
      expect(b.startedOn, '2026-07-29');
      expect(b.plan.metrics.length, 3);
      expect(b.plan.behaviors.first.key, 'bhv_late_meal');
      expect(b.plan.behaviors.first.avoid, isTrue);
      expect(WeeklyPlan.fromJson({'nope': 1}), isNull);
    });

    test('results are due once, for the week just ended', () {
      final plan = ActivePlan(kPlanSleep, '2026-07-20');
      // Monday 3 Aug: last week started 27 Jul.
      expect(planResultsDue(plan, '2026-08-03', null), mon);
      expect(planResultsDue(plan, '2026-08-05', mon), isNull);
      expect(planResultsDue(plan, '2026-07-29', null), '2026-07-20');
      expect(planResultsDue(null, '2026-08-03', null), isNull);
      // started this week: nothing finished yet
      expect(
        planResultsDue(
          ActivePlan(kPlanSleep, '2026-08-04'),
          '2026-08-05',
          null,
        ),
        isNull,
      );
    });

    test('a week result keeps its goals and its share', () {
      const r = WeekResult(
        weekStart: mon,
        planId: 'sleep',
        planName: 'Sleep Deeper',
        goals: [
          GoalSnap('88%+ Sleep Performance', 3, 7),
          GoalSnap('Late meal', 3, 3),
        ],
      );
      final b = WeekResult.fromJson(r.toJson())!;
      expect(b.done, 6);
      expect(b.total, 10);
      expect(b.percent, 60);
      expect(b.goals.last.complete, isTrue);
    });

    test('the message follows the share', () {
      expect(planResultsMessage(.1).title, 'Keep going');
      expect(planResultsMessage(.5).title, 'Building momentum');
      expect(planResultsMessage(.8).title, 'Nearly there');
      expect(planResultsMessage(1).title, 'Full house');
    });
  });
}
