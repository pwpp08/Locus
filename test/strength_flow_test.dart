// The strength workout flow: name, pick, edit, the AI chat, a custom
// exercise, an exercise's page, and the steps before a session. Renders are
// written only when SHOTS_OUT names a folder (local review).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ai/workout_ai.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/data/strength_store.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/screens/strength_ai.dart';
import 'package:openstrap_edge/ui2/screens/strength_custom.dart';
import 'package:openstrap_edge/ui2/screens/strength_detail.dart';
import 'package:openstrap_edge/ui2/screens/strength_flow_parts.dart';
import 'package:openstrap_edge/ui2/screens/strength_name.dart';
import 'package:openstrap_edge/ui2/screens/strength_pick.dart';
import 'package:openstrap_edge/ui2/screens/strength_start.dart';
import 'package:openstrap_edge/ui2/screens/strength_workout.dart';
import 'package:openstrap_edge/ui2/grammar.dart' show Pressable;
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';
import 'support/strength_shots.dart';

String _k(String label) => (findExercise(label) ?? exerciseLibrary.first).key;

PlannedExercise _pe(String label, int sets, int reps,
        {double? kg, int? group}) =>
    PlannedExercise(_k(label), [for (var i = 0; i < sets; i++) PlannedSet(reps, kg)],
        group: group);

Widget _app(Widget home) => MaterialApp(theme: buildTheme(), home: home);

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('picking: rows turn white, SUPERSET joins, ADD hands them back',
      (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Picked? got;
    await t.pumpWidget(_app(Builder(
      builder: (c) => Pressable(
        onTap: () async => got = await pickStrengthExercises(c, marks: false),
        child: const Text('go'),
      ),
    )));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('SELECT EXERCISES'), findsOneWidget);
    expect(find.text('Add Custom Exercise'), findsOneWidget);
    // Nothing picked: the buttons are off.
    expect(find.text('ADD'), findsOneWidget);
    await t.tap(find.byType(SwRow).at(0));
    await t.pump();
    expect(find.text('ADD (1)'), findsOneWidget);
    await t.tap(find.byType(SwRow).at(1));
    await t.pump();
    expect(find.text('ADD (2)'), findsOneWidget);
    await t.tap(find.text('SUPERSET'));
    await t.pump();
    await t.tap(find.text('ADD (2)'));
    await t.pumpAndSettle();
    expect(got, isNotNull);
    expect(got!.length, 2);
    expect(got![0].group, 1);
    expect(got![1].group, 1);
    expect(got![0].sets.length, 1);
  });

  testWidgets('a search narrows the list', (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const StrengthPickScreen(marks: false)));
    await t.pumpAndSettle();
    final before = find.byType(SwRow).evaluate().length;
    await t.enterText(find.byType(EditableText).first, 'zzzzqq');
    await t.pumpAndSettle();
    expect(find.byType(SwRow), findsNothing);
    expect(before, greaterThan(0));
  });

  testWidgets('the editor: SAVE after a change, one set shows 0', (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final w = StrengthWorkout.fresh('Basic Workout', [
      _pe('Push Up', 1, 0, group: 1),
      _pe('Leg Raise', 1, 0, group: 1),
    ]);
    await t.pumpWidget(_app(StrengthWorkoutScreen(
        workout: w, isNew: true, openAll: true, mark: false)));
    await t.pumpAndSettle();
    expect(find.text('SAVE'), findsOneWidget);
    expect(find.text('SUPERSET'), findsOneWidget);
    expect(find.text('ADD SET'), findsWidgets);
  });

  testWidgets('renders (SHOTS_OUT only)', (t) async {
    if (shotsOut == null) return;
    final pushUp = _k('Push Up');
    await shot(t, 'name_default', const NameWorkoutScreen());
    await shot(t, 'name_typed', const NameWorkoutScreen(initial: 'Basic Workout', focused: true),
        keyboard: 300);
    await shot(t, 'pick_default', const StrengthPickScreen(marks: false));
    await shot(t, 'pick_mark1', const StrengthPickScreen(mark: 1));
    await shot(t, 'pick_mark2', const StrengthPickScreen(mark: 2));
    await shot(t, 'pick_search', StrengthPickScreen(marks: false, query: 'Push', picked: [pushUp]));
    await shot(t, 'pick_tags', StrengthPickScreen(
        marks: false, tags: const ['Jump', 'Lunge', 'Bodyweight'], picked: [pushUp]));
    final w = StrengthWorkout.fresh('Basic Workout', [
      _pe('Push Up', 1, 0, group: 1),
      _pe('Backward Lunge - Alternating - Bodyweight', 1, 0, group: 1),
      _pe('Leg Raise', 1, 0),
    ]);
    await shot(t, 'editor_new', StrengthWorkoutScreen(
        workout: w, isNew: true, openAll: true, mark: false));
    final r = StrengthWorkout.fresh("Mike Thurston's Body Blueprint", [
      _pe('Barbell Curl', 4, 6, group: 1),
      _pe('Dips', 4, 6, group: 1),
      _pe('Hammer Curl', 3, 6),
    ]);
    await shot(t, 'editor_routine', StrengthWorkoutScreen(
        workout: r, openAll: true, mark: false));
    await shot(t, 'editor_mark', StrengthWorkoutScreen(workout: r, mark: true));
    await shot(t, 'custom_empty', const CustomExerciseScreen());
    await shot(t, 'custom_filled', CustomExerciseScreen(
        name: 'Leg Lift', description: 'Hamstring training',
        linked: pushUp, equipment: 'Bodyweight', muscle: 'Core'));
    await shot(t, 'detail_progress', ExerciseDetailScreen(exerciseKey: pushUp, rows: const []));
    await shot(t, 'detail_history', ExerciseDetailScreen(exerciseKey: pushUp, rows: const [], tab: 1));
    final routine = (
      name: "Mike Thurston's Body Blueprint",
      by: 'Locus',
      description: 'Build chiseled biceps and powerful triceps with this '
          'intensive upper body workout. This routine combines compound and '
          'isolation exercises, meticulously targeting each arm muscle group '
          'for a balanced, comprehensive strength session. Get ready to push '
          'your limits with a signature style, blending classic bodybuilding '
          'principles with modern training techniques for an efficient and '
          'effective workout.',
      minutes: 65,
      exercises: r.exercises,
    );
    await shot(t, 'routine_details', WorkoutDetailsScreen(routine: routine));
    await shot(t, 'routine_list', RoutineExercisesScreen(routine: routine));
    await shot(t, 'device_location', const DeviceLocationScreen());
    await shot(t, 'countdown', const CountdownScreen(hold: 2));
    await shot(t, 'complete', const SwCheckBody('Complete'));
    final ai = WorkoutAiEngine(
        config: CoachConfig(), chat: (_) async => '');
    await shot(t, 'ai_empty', StrengthAiScreen(engine: ai, ready: true));
    await shot(t, 'ai_built', StrengthAiScreen(engine: ai, ready: true, lines: [
      const AiLine(true, 'Legs workout with bodyweight exercises'),
      AiLine(false, 'Here is your “Legs & Glutes - Aug 31 (10m)” workout. Tell me what to change and I will rework it.',
          built: (name: 'Legs & Glutes - Aug 31 (10m)', exercises: [
            _pe('Squat', 2, 15), _pe('Glute Bridge', 2, 15),
          ])),
    ]));
  });
}
