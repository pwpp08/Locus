// The arithmetic behind the goal flow: what a chosen goal and pace mean in
// daily calories and in time. Pure; the goals page only draws it.
//
// A plan is a plan, not a measurement, so it may be computed, but only from
// inputs that exist: with no expenditure there is no budget, with no weight
// (or a target on the wrong side of it) there is no end date.

import 'dart:math' as math;

import '../data/nutrition_goals.dart';

/// Weeks in a month, for the "per month" column.
const double kWeeksPerMonth = 52 / 12;

/// Pace limits of the slider, kg per week.
const double kRateMin = 0.1;
const double kRateMax = 1.0;
const double kRateStep = 0.05;

/// Names for the three rate presets ([ratePresetsFor]).
const List<String> kRateNames = ['Gentle', 'Standard', 'Fast'];

/// The fastest gain the plan offers, kg per week ([kMaxSurplusKcal]).
const double kGainRateMax = 0.5;

/// The presets for a goal: gaining is offered slower than losing.
List<double> ratePresetsFor(GoalKind goal) =>
    goal == GoalKind.gain ? kGainRatePresets : kRatePresets;

/// The preset a rate sits on, or null when it is somewhere in between.
int? presetOf(double rate, [GoalKind goal = GoalKind.lose]) {
  final presets = ratePresetsFor(goal);
  for (var i = 0; i < presets.length; i++) {
    if ((presets[i] - rate).abs() < .005) return i;
  }
  return null;
}

/// The fastest pace the plan can really deliver, so the slider never offers a
/// pace the budget then quietly cuts. Losing: the deficit stays within a
/// quarter of what you burn and the budget at or above 1,200 kcal. Gaining:
/// [kGainRateMax].
double maxRateFor(GoalKind goal, double? expenditureKcal) {
  if (goal == GoalKind.gain) return kGainRateMax;
  if (expenditureKcal == null) return kRateMax;
  final deficit = math.min(kMaxDeficitFraction * expenditureKcal,
      expenditureKcal - kMinTargetKcal);
  final r = ((deficit * 7 / kKcalPerKg) / kRateStep + 1e-9).floor() * kRateStep;
  return math.max(kRateMin, math.min(kRateMax, r));
}

class GoalPlan {
  const GoalPlan({
    this.budgetKcal,
    this.paceKgPerWeek,
    this.endDate,
    this.weeks,
    this.limited = false,
  });

  /// The daily calorie budget, or null with no expenditure.
  final double? budgetKcal;

  /// The pace the budget really gives, kg per week, signed. Smaller than asked
  /// only when the asked pace is past [maxRateFor] (the page never offers it).
  final double? paceKgPerWeek;

  /// When the target weight is reached at that pace, or null.
  final DateTime? endDate;
  final double? weeks;

  /// The asked pace was cut by the cap or the floor.
  final bool limited;
}

/// [expenditureKcal] and [weightKg] may be null; the plan then says less.
GoalPlan planGoal({
  required GoalKind goal,
  required double rateKgPerWeek,
  double? expenditureKcal,
  double? weightKg,
  double? targetKg,
  DateTime? now,
}) {
  if (expenditureKcal == null) return const GoalPlan();
  final kcal = NutritionGoals.compute(
    expenditureKcal: expenditureKcal,
    weightKg: 0,
    goal: goal,
    rateKgPerWeek: rateKgPerWeek,
  ).kcal!;
  // What the budget really changes the body by, per week.
  final pace = (kcal - expenditureKcal) * 7 / kKcalPerKg;
  final asked = switch (goal) {
    GoalKind.lose => -rateKgPerWeek,
    GoalKind.gain => rateKgPerWeek,
    GoalKind.maintain => 0.0,
  };
  final limited = goal != GoalKind.maintain && (pace - asked).abs() > .02;

  DateTime? end;
  double? weeks;
  if (goal != GoalKind.maintain &&
      weightKg != null &&
      targetKg != null &&
      pace.abs() > .01) {
    final delta = targetKg - weightKg;
    final rightWay = goal == GoalKind.lose ? delta < 0 : delta > 0;
    if (rightWay) {
      weeks = delta.abs() / pace.abs();
      if (weeks <= 520) {
        final from = now ?? DateTime.now();
        end = DateTime(from.year, from.month, from.day + (weeks * 7).ceil());
      } else {
        weeks = null;
      }
    }
  }
  return GoalPlan(
    budgetKcal: kcal,
    paceKgPerWeek: pace,
    endDate: end,
    weeks: weeks,
    limited: limited,
  );
}

/// The rate as a share of body weight, percent per week.
double ratePercent(double kgPerWeek, double weightKg) =>
    weightKg <= 0 ? 0 : kgPerWeek / weightKg * 100;

/// A sensible target weight to start from: 5 % away from [weightKg] in the
/// goal's direction, to the nearest half kilo.
double defaultTargetKg(double weightKg, GoalKind goal) {
  final f = switch (goal) {
    GoalKind.lose => .95,
    GoalKind.gain => 1.05,
    GoalKind.maintain => 1.0,
  };
  return (weightKg * f * 2).round() / 2;
}

double clampRate(double r, [double max = kRateMax]) =>
    (math.max(kRateMin, math.min(max, r)) / kRateStep).round() * kRateStep;
