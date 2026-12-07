// A week of a Sleep Deeper plan for the plan screens' tests and renders:
// Monday 27 July to Sunday 2 August 2026, read on the Wednesday.

import 'package:openstrap_edge/compute/weekly_plan.dart';
import 'package:openstrap_edge/data/plan_presets.dart';
import 'package:openstrap_edge/ui2/plans/plan_data.dart';

/// Wednesday of the week.
final planToday = DateTime(2026, 7, 29, 12);
const planWeek = '2026-07-27';

/// Sleep Deeper with a 7:00 hours-of-sleep goal and a nap goal.
final fixturePlan = kPlanSleep.copyWith(
  metrics: const [
    MetricGoal('sleep_consistency', 80),
    MetricGoal('sleep_performance', 88),
    MetricGoal('hours_of_sleep', 420),
  ],
  behaviors: const [
    BehaviorGoal('bhv_late_meal', days: 3),
    BehaviorGoal('bhv_screen_in_bed', days: 3),
  ],
  activities: const [ActivityGoal(kNapGoal)],
);

final fixtureActive = ActivePlan(fixturePlan, '2026-07-20');

PlanInputs fixtureInputs({bool impacts = true}) {
  Map<String, double> run(double base, Map<String, double> week) => {
    for (var i = 1; i <= 30; i++) planShift('2026-07-29', -i - 2): base,
    ...week,
  };
  return PlanInputs(
    series: {
      'sleep_consistency': run(75, {
        '2026-07-27': 68,
        '2026-07-28': 74,
        '2026-07-29': 83,
      }),
      'sleep_performance': run(83, {
        '2026-07-27': 78,
        '2026-07-28': 81,
        '2026-07-29': 78,
      }),
      'hours_of_sleep': run(405, {
        '2026-07-27': 308,
        '2026-07-28': 400,
        '2026-07-29': 358,
      }),
    },
    answers: {
      '2026-07-27': {'bhv_screen_in_bed': 1},
      '2026-07-28': {'bhv_late_meal': 1, 'bhv_screen_in_bed': 1},
    },
    impacts: impacts
        ? {'bhv_late_meal': -3.2, 'bhv_screen_in_bed': 1.8}
        : const {},
  );
}
