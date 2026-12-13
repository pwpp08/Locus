// The live strength session: its button sequence, what survives a rebuild,
// superset order, and what the end-of-workout question hands back.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/live_strength_parts.dart';
import 'package:openstrap_edge/ui2/screens/strength_flow_parts.dart' show SwHandle;
import 'package:openstrap_edge/ui2/activity/summary.dart' show LoggedSet;
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _begin(List<String> plan, {Map<String, int>? groups, String? routine}) {
  final a = activityByName('weight_training')!;
  LiveDraft.begin(a);
  LiveDraft.current!.put('exercise_plan', plan);
  LiveDraft.current!.put('planned', {
    for (final k in plan)
      k: [
        {'reps': 10, 'kg': null},
        {'reps': 10, 'kg': null},
      ],
  });
  if (routine != null) LiveDraft.current!.put('routine_id', routine);
  if (groups != null) LiveDraft.current!.put('groups', groups);
}

Widget _live({void Function(String?, List<Object?>)? onSave}) => MaterialApp(
      theme: buildTheme(),
      home: LiveStrength(
        activityByName('weight_training')!,
        feed: () => const LiveFeed(hr: 120, bandConnected: true),
        onSaveRoutine: (id, plan) async => onSave?.call(id, plan),
      ),
    );

Future<void> _tap(WidgetTester t, String s) async {
  await t.tap(find.text(s).first);
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    Prefs.setBool(kStrengthExercisesMark, true);
    LiveDraft.clear();
  });
  tearDown(LiveDraft.clear);

  testWidgets('the bottom button walks warmup, set, rest, set, cooldown',
      (t) async {
    t.view.physicalSize = const Size(393 * 3, 882 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    _begin(['glute_bridge']);
    await t.pumpWidget(_live());
    expect(find.text('START FIRST SET'), findsOneWidget);
    await _tap(t, 'START FIRST SET');
    expect(find.text('END SET'), findsOneWidget);
    await _tap(t, 'END SET');
    expect(find.text('START SET'), findsOneWidget);
    await _tap(t, 'START SET');
    await _tap(t, 'END SET');
    expect(find.text('END WORKOUT'), findsOneWidget);
    expect((LiveDraft.current!.data['sets']! as List).length, 2);
  });

  testWidgets('a rebuilt session picks the phase up where it was', (t) async {
    t.view.physicalSize = const Size(393 * 3, 882 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    _begin(['glute_bridge']);
    await t.pumpWidget(_live());
    await _tap(t, 'START FIRST SET');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_live());
    expect(find.text('END SET'), findsOneWidget);
  });

  testWidgets('a superset alternates its two lifts', (t) async {
    t.view.physicalSize = const Size(393 * 3, 882 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    _begin(['glute_bridge', 'push_up'],
        groups: {'glute_bridge': 1, 'push_up': 1});
    await t.pumpWidget(_live());
    for (var i = 0; i < 4; i++) {
      await _tap(t, i == 0 ? 'START FIRST SET' : 'START SET');
      await _tap(t, 'END SET');
    }
    final keys = [
      for (final s in LiveDraft.current!.data['sets']! as List)
        (s as Map)['k']
    ];
    expect(keys, ['glute_bridge', 'push_up', 'glute_bridge', 'push_up']);
  });

  testWidgets('cancel on the RPE question keeps the session open', (t) async {
    t.view.physicalSize = const Size(393 * 3, 882 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    _begin(['glute_bridge'], routine: 'r1');
    await t.pumpWidget(_live());
    await _tap(t, 'START FIRST SET');
    await _tap(t, 'END SET');
    await _tap(t, 'START SET');
    await _tap(t, 'END SET');
    await _tap(t, 'END WORKOUT');
    await t.pumpAndSettle();
    expect(find.byType(SwRpeDialog), findsOneWidget);
    await _tap(t, 'CANCEL');
    await t.pumpAndSettle();
    expect(find.byType(SwRpeDialog), findsNothing);
    expect(find.text('END WORKOUT'), findsOneWidget);
  });

  test('the Borg words step with the number', () {
    expect(strengthRpeWord(6), 'No exertion');
    expect(strengthRpeWord(13), 'Somewhat hard');
    expect(strengthRpeWord(20), 'Maximal exertion');
  });

  testWidgets('a tick logs a set, a second tap takes it back', (t) async {
    t.view.physicalSize = const Size(393 * 3, 882 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    _begin(['glute_bridge']);
    await t.pumpWidget(_live());
    await _tap(t, 'EXERCISES');
    await t.tap(find.bySemanticsLabel('Complete set 2'));
    await t.pump(const Duration(milliseconds: 300));
    final sets = LiveDraft.current!.data['sets']! as List;
    expect(sets.length, 1);
    expect((sets.single as Map)['row'], 1);
    expect(find.bySemanticsLabel('Set 2 done, undo'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Set 2 done, undo'));
    await t.pump(const Duration(milliseconds: 300));
    expect(LiveDraft.current!.data['sets'], isEmpty);
  });

  testWidgets('Add Set adds a row and a swipe left deletes one', (t) async {
    t.view.physicalSize = const Size(393 * 3, 882 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    _begin(['glute_bridge']);
    await t.pumpWidget(_live());
    await _tap(t, 'EXERCISES');
    expect(find.text('2 Sets'), findsOneWidget);
    await t.tap(find.text('Add Set'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('3 Sets'), findsOneWidget);
    await t.drag(find.bySemanticsLabel('Complete set 1'), const Offset(-150, 0));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete').hitTestable().first);
    await t.pumpAndSettle();
    expect(find.text('2 Sets'), findsOneWidget);
  });

  testWidgets('the bin asks before it deletes an exercise', (t) async {
    t.view.physicalSize = const Size(393 * 3, 882 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    _begin(['glute_bridge', 'plank']);
    await t.pumpWidget(_live());
    await _tap(t, 'EXERCISES');
    await t.tap(find.bySemanticsLabel('Delete exercise'));
    await t.pumpAndSettle();
    expect(find.text('DELETE EXERCISE'), findsOneWidget);
    await t.tap(find.text('CANCEL').hitTestable().first);
    await t.pumpAndSettle();
    expect(LiveDraft.current!.data['exercise_plan'], ['glute_bridge', 'plank']);
    await t.tap(find.bySemanticsLabel('Delete exercise'));
    await t.pumpAndSettle();
    await t.tap(find.text('DELETE').hitTestable().first);
    await t.pumpAndSettle();
    expect(LiveDraft.current!.data['exercise_plan'], ['plank']);
  });

  testWidgets('the handle reorders exercises from anywhere on it', (t) async {
    t.view.physicalSize = const Size(393 * 3, 882 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    _begin(['glute_bridge', 'push_up', 'plank']);
    await t.pumpWidget(_live());
    await _tap(t, 'EXERCISES');
    // Between the two bars, where a finger used to fall through.
    final h = find.byType(SwHandle).at(1);
    final g = await t.startGesture(t.getCenter(h));
    await t.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 20; i++) {
      await g.moveBy(const Offset(0, 15));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(LiveDraft.current!.data['exercise_plan'],
        ['glute_bridge', 'plank', 'push_up']);
  });

  test('Complete Set with the screen shut logs the next set on the draft',
      () {
    _begin(['glute_bridge']);
    List<LoggedSet>? banked;
    completeStrengthSetInDraft((s) => banked = s);
    final sets = LiveDraft.current!.data['sets']! as List;
    expect(sets.length, 1);
    expect((sets.single as Map)['row'], 0);
    expect(banked!.single.reps, 10);
    expect(LiveDraft.current!.data['phase'], 'rest');
    completeStrengthSetInDraft(null);
    expect(LiveDraft.current!.data['phase'], 'cooldown');
  });

  test('the notice reads like the card: set, load and reps', () {
    final n = strengthNotice('bench_press', row: 0, of: 4, reps: 3, kg: 40);
    expect(n.line, 'Set 1/4 – 40 kg × 3 reps');
    expect(strengthNotice('plank', row: 1, of: 3, reps: 10).line,
        'Set 2/3 – 10 reps');
  });

}
