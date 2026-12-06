import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/nutrition_goals.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('maintain: target equals expenditure, macros add up', () {
    final g = NutritionGoals.compute(expenditureKcal: 2500, weightKg: 80);
    expect(g.kcal, 2500);
    expect(g.proteinG, 144); // 1.8 g/kg
    expect(g.fatG, closeTo(69, 1)); // 25 % of kcal
    final kcal = g.proteinG! * 4 + g.carbsG! * 4 + g.fatG! * 9;
    expect(kcal, closeTo(2500, 15));
    expect(g.hasTargets, isTrue);
  });

  test('lose 0.5 kg/week is about 550 kcal below', () {
    final g = NutritionGoals.compute(
        expenditureKcal: 2800, weightKg: 80, goal: GoalKind.lose);
    expect(g.kcal, 2250);
  });

  test('deficit is capped at 25 percent and floored at 1200', () {
    final g = NutritionGoals.compute(
        expenditureKcal: 2000, weightKg: 70,
        goal: GoalKind.lose, rateKgPerWeek: 1.0);
    expect(g.kcal, 1500);
    final low = NutritionGoals.compute(
        expenditureKcal: 1300, weightKg: 50, goal: GoalKind.lose);
    expect(low.kcal, greaterThanOrEqualTo(1200));
  });

  test('gain adds a capped surplus; carbs never negative', () {
    final g = NutritionGoals.compute(
        expenditureKcal: 2500, weightKg: 70, goal: GoalKind.gain);
    expect(g.kcal, 3050, reason: '0.5 kg a week is 550 kcal a day');
    final fast = NutritionGoals.compute(
        expenditureKcal: 2500, weightKg: 70, goal: GoalKind.gain, rateKgPerWeek: 1);
    expect(fast.kcal, 3050, reason: 'a surplus is capped at 550 kcal');
    final heavy = NutritionGoals.compute(
        expenditureKcal: 1200, weightKg: 150, goal: GoalKind.maintain);
    expect(heavy.carbsG, greaterThanOrEqualTo(0));
  });

  test('json round trip and save/load; unset stays unset', () async {
    SharedPreferences.setMockInitialValues({});
    expect((await NutritionGoals.load()).hasTargets, isFalse);
    final g = NutritionGoals.compute(
        expenditureKcal: 2400, weightKg: 75, goal: GoalKind.lose)
        .copyWith(mode: GoalMode.manual, sugarG: 50);
    await g.save();
    final r = await NutritionGoals.load();
    expect(r.mode, GoalMode.manual);
    expect(r.goal, GoalKind.lose);
    expect(r.kcal, g.kcal);
    expect(r.sugarG, 50);
    expect(NutritionGoals.fromJson({'kcal': -5, 'protein': 'x'}).kcal, isNull);
  });
}
