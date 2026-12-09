// The live strength session: its button sequence, what survives a rebuild,
// superset order, and what the end-of-workout question hands back.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/live_strength_parts.dart';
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
}
