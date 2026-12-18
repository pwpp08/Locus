// Nutrition targets: the calorie and macro numbers the day page measures
// against. Stored locally (SharedPreferences, one JSON blob).
//
// Two modes. AUTO derives the calorie target from an expenditure figure (see
// compute/expenditure.dart) and the chosen goal and rate; MANUAL keeps whatever
// the person typed. Either way every number stays editable. A target is a
// plan, not a measurement, so it may be computed; but with no expenditure and
// no bodyweight nothing is computed ([NutritionGoals.compute] is only called
// when the caller has both).

import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

enum GoalMode { auto, manual }

enum GoalKind { lose, maintain, gain }

/// Energy in a kilogram of body-weight change (the usual 7700 kcal).
const double kKcalPerKg = 7700;

/// Never plan below this; below it the plan is a starvation diet, not a goal.
const double kMinTargetKcal = 1200;

/// A daily deficit is capped at this fraction of expenditure.
const double kMaxDeficitFraction = 0.25;

/// A daily surplus is capped at 0.5 kg a week; gaining faster mostly adds fat.
const double kMaxSurplusKcal = 550;

/// Rate presets (kg per week) the goals page offers for losing.
const List<double> kRatePresets = [0.25, 0.5, 0.75];

/// Rate presets (kg per week) for gaining: slower, since muscle comes slowly.
const List<double> kGainRatePresets = [0.15, 0.25, 0.5];

const String kNutritionGoalsKey = 'nutrition.goals.v1';

class NutritionGoals {
  const NutritionGoals({
    this.mode = GoalMode.auto,
    this.goal = GoalKind.maintain,
    this.rateKgPerWeek = 0.5,
    this.proteinGPerKg = 1.8,
    this.kcal,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.fibreG,
    this.sugarG,
    this.sodiumMg,
  });

  final GoalMode mode;
  final GoalKind goal;

  /// Magnitude, kg per week (ignored for [GoalKind.maintain]).
  final double rateKgPerWeek;
  final double proteinGPerKg;

  /// The targets. Null = not set (the day page shows eaten only).
  final double? kcal, proteinG, carbsG, fatG, fibreG, sugarG, sodiumMg;

  /// Calories and the three macros are all set: the cards can show "/ target".
  bool get hasTargets =>
      kcal != null && proteinG != null && carbsG != null && fatG != null;

  /// Signed kg per week implied by [goal] and [rateKgPerWeek].
  double get signedRate => switch (goal) {
        GoalKind.lose => -rateKgPerWeek,
        GoalKind.gain => rateKgPerWeek,
        GoalKind.maintain => 0,
      };

  NutritionGoals copyWith({
    GoalMode? mode,
    GoalKind? goal,
    double? rateKgPerWeek,
    double? proteinGPerKg,
    double? kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    double? fibreG,
    double? sugarG,
    double? sodiumMg,
    bool clearSugar = false,
    bool clearSodium = false,
  }) =>
      NutritionGoals(
        mode: mode ?? this.mode,
        goal: goal ?? this.goal,
        rateKgPerWeek: rateKgPerWeek ?? this.rateKgPerWeek,
        proteinGPerKg: proteinGPerKg ?? this.proteinGPerKg,
        kcal: kcal ?? this.kcal,
        proteinG: proteinG ?? this.proteinG,
        carbsG: carbsG ?? this.carbsG,
        fatG: fatG ?? this.fatG,
        fibreG: fibreG ?? this.fibreG,
        sugarG: clearSugar ? null : (sugarG ?? this.sugarG),
        sodiumMg: clearSodium ? null : (sodiumMg ?? this.sodiumMg),
      );

  /// Derive an auto plan.
  ///
  /// kcal = expenditure + signed rate x 7700 / 7, the daily change capped at
  /// 25 % (loss) / 20 % (gain) of expenditure and the result floored at
  /// [kMinTargetKcal]. Protein = [proteinGPerKg] x [weightKg]; fat = at least
  /// [fatMinFraction] of kcal (9 kcal/g); carbs = the remaining energy at
  /// 4 kcal/g (never negative); fibre 14 g per 1000 kcal; sodium 2300 mg
  /// ceiling. Sugar is left unset.
  static NutritionGoals compute({
    required double expenditureKcal,
    required double weightKg,
    GoalKind goal = GoalKind.maintain,
    double rateKgPerWeek = 0.5,
    double proteinGPerKg = 1.8,
    double fatMinFraction = 0.25,
  }) {
    var delta = switch (goal) {
      GoalKind.lose => -rateKgPerWeek * kKcalPerKg / 7,
      GoalKind.gain => rateKgPerWeek * kKcalPerKg / 7,
      GoalKind.maintain => 0.0,
    };
    delta = delta.clamp(
      -kMaxDeficitFraction * expenditureKcal,
      kMaxSurplusKcal,
    );
    final kcal = math.max(kMinTargetKcal, expenditureKcal + delta);
    final protein = proteinGPerKg * weightKg;
    final fat = math.max(fatMinFraction * kcal / 9, 0.0);
    final carbs = math.max((kcal - protein * 4 - fat * 9) / 4, 0.0);
    double r(double v) => v.roundToDouble();
    return NutritionGoals(
      mode: GoalMode.auto,
      goal: goal,
      rateKgPerWeek: rateKgPerWeek,
      proteinGPerKg: proteinGPerKg,
      kcal: r(kcal),
      proteinG: r(protein),
      carbsG: r(carbs),
      fatG: r(fat),
      fibreG: r(14 * kcal / 1000),
      sodiumMg: 2300,
    );
  }

  Map<String, Object?> toJson() => {
        'mode': mode.name,
        'goal': goal.name,
        'rate': rateKgPerWeek,
        'proteinPerKg': proteinGPerKg,
        'kcal': kcal,
        'protein': proteinG,
        'carbs': carbsG,
        'fat': fatG,
        'fibre': fibreG,
        'sugar': sugarG,
        'sodium': sodiumMg,
      };

  static NutritionGoals fromJson(Map<String, Object?> j) {
    double? d(String k) {
      final v = j[k];
      return v is num && v.isFinite && v >= 0 ? v.toDouble() : null;
    }

    return NutritionGoals(
      mode: j['mode'] == 'manual' ? GoalMode.manual : GoalMode.auto,
      goal: switch (j['goal']) {
        'lose' => GoalKind.lose,
        'gain' => GoalKind.gain,
        _ => GoalKind.maintain,
      },
      rateKgPerWeek: d('rate') ?? 0.5,
      proteinGPerKg: d('proteinPerKg') ?? 1.8,
      kcal: d('kcal'),
      proteinG: d('protein'),
      carbsG: d('carbs'),
      fatG: d('fat'),
      fibreG: d('fibre'),
      sugarG: d('sugar'),
      sodiumMg: d('sodium'),
    );
  }

  /// The stored goals, or the unset defaults (nothing computed, nothing
  /// invented) when none were saved or the blob is unreadable.
  static Future<NutritionGoals> load() async {
    var g = const NutritionGoals();
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(kNutritionGoalsKey);
      final j = raw == null ? null : jsonDecode(raw);
      if (j is Map) g = fromJson(j.cast<String, Object?>());
    } catch (_) {}
    lastGoal = g.goal;
    return g;
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(kNutritionGoalsKey, jsonEncode(toJson()));
    lastGoal = goal;
  }

  /// The goal last read or saved, for screens that colour a weight change
  /// without waiting on storage. Null until [load] has run once.
  static GoalKind? lastGoal;

  /// Whether a weight change that went [up] is an improvement, by the macro
  /// tab's goal: losing wants down, gaining wants up, maintaining (or no
  /// goal) has no better way.
  static bool? weightImproved(bool up) => switch (lastGoal) {
        GoalKind.lose => !up,
        GoalKind.gain => up,
        _ => null,
      };
}
