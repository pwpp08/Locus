// The three plans on offer, and the empty one you build yourself. Every metric
// is one the app measures daily (plan_catalogue.dart), every behavior is a
// question in the journal's catalogue and every activity is in the workout
// list, so a goal is always something the plan can actually read back.
//
// The targets here are only the fallback for a person with no days yet. Opening
// a plan sets each metric from that person's own last 30 days instead.

import '../compute/weekly_plan.dart';

const kPlanBoost = WeeklyPlan(
  id: 'boost',
  name: 'Boost Fitness',
  icon: 'dumbbell',
  tint: 'orange',
  description: 'Train hard, fuel it, and recover well enough to go again.',
  metrics: [MetricGoal('strain', 10), MetricGoal('recovery', 67)],
  behaviors: [
    BehaviorGoal('bhv_protein_supplement', avoid: false, days: 5),
    BehaviorGoal('bhv_stretching', avoid: false, days: 3),
  ],
  activities: [
    ActivityGoal('weightlifting', days: 3),
    ActivityGoal('running', days: 2),
  ],
);

const kPlanFeel = WeeklyPlan(
  id: 'feel',
  name: 'Feel Better',
  icon: 'smile',
  tint: 'green',
  description:
      'Move more, make room for recovery, and keep your water up through the week.',
  metrics: [MetricGoal('steps', 8000), MetricGoal('hrv', 50)],
  behaviors: [
    BehaviorGoal('bhv_hydrated', avoid: false, days: 5),
    BehaviorGoal('bhv_sunlight', avoid: false, days: 4),
  ],
  activities: [ActivityGoal('walking', days: 4), ActivityGoal('yoga', days: 2)],
);

const kPlanSleep = WeeklyPlan(
  id: 'sleep',
  name: 'Sleep Deeper',
  icon: 'moon',
  tint: 'blue',
  description:
      'Turn good nights into a habit. Build a calm evening routine and keep a steady bedtime.',
  metrics: [
    MetricGoal('sleep_consistency', 80),
    MetricGoal('sleep_performance', 88),
    MetricGoal('hours_of_sleep', 450),
  ],
  behaviors: [
    BehaviorGoal('bhv_late_meal', days: 3),
    BehaviorGoal('bhv_screen_in_bed', days: 3),
  ],
);

/// The blank plan: a name, and goals you add one by one.
const kPlanCustom = WeeklyPlan(
  id: 'custom',
  name: 'Custom Plan',
  icon: 'notebook',
  tint: 'slate',
  description:
      'Build your own plan from weekly metric, behavior and activity goals.',
);

const kBuiltInPlans = [kPlanBoost, kPlanFeel, kPlanSleep];
