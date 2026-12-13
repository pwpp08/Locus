// An AUTO calorie target follows the burn estimate: once a day it is worked
// out again. MANUAL numbers are never touched.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/expenditure.dart';
import 'package:openstrap_edge/data/nutrition_goals.dart';
import 'package:openstrap_edge/ui2/nutrition/nutrition_goals_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

GoalsInputs _inputs(NutritionGoals g, double kcal) => GoalsInputs(
      goals: g,
      expenditure: ExpenditureEstimate(kcal, ExpenditureSource.strap, 14),
      weightKg: 75,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an auto target set at 3,000 follows a burn that fell to 2,400',
      () async {
    final old = NutritionGoals.compute(expenditureKcal: 3000, weightKg: 75);
    await old.save();
    final day = DateTime(2026, 12, 13);
    final g = await refreshAutoGoals(
        now: day, inputs: () async => _inputs(old, 2400));
    expect(g.kcal, 2400);
    expect((await NutritionGoals.load()).kcal, 2400);
    // Once a day: a second look the same day does not read again.
    var read = false;
    await refreshAutoGoals(now: day, inputs: () async {
      read = true;
      return _inputs(old, 2000);
    });
    expect(read, isFalse);
  });

  test('the goal and pace stay: a loss plan is the new burn minus the cut',
      () async {
    final old = NutritionGoals.compute(
        expenditureKcal: 3000, weightKg: 75, goal: GoalKind.lose,
        rateKgPerWeek: .5);
    await old.save();
    final g = await refreshAutoGoals(
        now: DateTime(2026, 12, 13), inputs: () async => _inputs(old, 2400));
    expect(g.kcal, 1850);
    expect(g.goal, GoalKind.lose);
  });

  test('manual numbers are left alone', () async {
    const manual = NutritionGoals(
        mode: GoalMode.manual, kcal: 3066, proteinG: 150, carbsG: 300, fatG: 90);
    await manual.save();
    final g = await refreshAutoGoals(
        now: DateTime(2026, 12, 13), inputs: () async => _inputs(manual, 2400));
    expect(g.kcal, 3066);
  });
}
