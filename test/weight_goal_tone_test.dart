// A weight change is green when it moves the way the macro tab's goal wants.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/nutrition_goals.dart';
import 'package:openstrap_edge/ui2/marks.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the goal decides which way is an improvement', () async {
    SharedPreferences.setMockInitialValues({});
    await const NutritionGoals(goal: GoalKind.lose).save();
    expect(deltaTone(NutritionGoals.weightImproved(false)), C.optimal);
    expect(deltaTone(NutritionGoals.weightImproved(true)), C.strainDown);

    await const NutritionGoals(goal: GoalKind.gain).save();
    expect(deltaTone(NutritionGoals.weightImproved(true)), C.optimal);

    await const NutritionGoals(goal: GoalKind.maintain).save();
    expect(deltaTone(NutritionGoals.weightImproved(true)), C.strainDown);
    expect(deltaTone(NutritionGoals.weightImproved(false)), C.strainDown);

    // Read back from storage, as a fresh start does.
    await const NutritionGoals(goal: GoalKind.lose).save();
    NutritionGoals.lastGoal = null;
    await NutritionGoals.load();
    expect(NutritionGoals.weightImproved(false), isTrue);
  });
}
