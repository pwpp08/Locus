// The goal app blocker: the unlock rule (steps against the step goal, or
// strain against the low edge of today's target zone), and the blocked
// screen's three states.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/blocker/app_blocker.dart';
import 'package:openstrap_edge/ui2/screens/app_blocked_screen.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/strength_shots.dart';

void main() {
  test('steps unlock at the step goal', () {
    expect(blockProgress(BlockGoal.steps, steps: 7999, stepGoal: 8000).met,
        isFalse);
    expect(blockProgress(BlockGoal.steps, steps: 8000, stepGoal: 8000).met,
        isTrue);
    expect(blockProgress(BlockGoal.steps, stepGoal: 8000).now, 0);
  });

  test('strain unlocks on entering today\'s target zone', () {
    // 70% recovery: optimal 12.3, zone 10.3–14.3.
    final below = blockProgress(BlockGoal.strain,
        stepGoal: 8000, strain: 10.2, recovery: 70);
    expect(below.target, closeTo(10.3, 1e-9));
    expect(below.met, isFalse);
    expect(
        blockProgress(BlockGoal.strain,
                stepGoal: 8000, strain: 10.3, recovery: 70)
            .met,
        isTrue);
    // No recovery yet: the target of a middling morning.
    expect(blockProgress(BlockGoal.strain, stepGoal: 8000).target,
        closeTo(8.5, 1e-9));
  });

  Widget page(BlockProgress pr, int left) => Scaffold(
        body: Padding(
          padding: const EdgeInsets.fromLTRB(S.x6, S.x10, S.x6, S.x6),
          child: AppBlockedView(
              name: 'Instagram', progress: pr, passesLeft: left),
        ),
      );

  testWidgets('blocked: progress, Close and the passes left', (t) async {
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: page(const BlockProgress(BlockGoal.steps, 4210, 8000), 2)));
    await t.pumpAndSettle();
    expect(find.text('4,210'), findsOneWidget);
    expect(find.text('of 8,000 steps'), findsOneWidget);
    expect(find.text('Goal not reached yet'), findsOneWidget);
    expect(find.text('2 of 3 left today'), findsOneWidget);
    await shot(t, 'app_blocked_steps',
        page(const BlockProgress(BlockGoal.steps, 4210, 8000), 2),
        settle: 12);
  });

  testWidgets('no passes left says so', (t) async {
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: page(const BlockProgress(BlockGoal.strain, 6.2, 10.3), 0)));
    await t.pumpAndSettle();
    expect(find.text('No extra minutes left today'), findsOneWidget);
    expect(find.text('of 10.3 strain'), findsOneWidget);
    await shot(t, 'app_blocked_strain_none',
        page(const BlockProgress(BlockGoal.strain, 6.2, 10.3), 0),
        settle: 12);
  });

  testWidgets('goal met offers to open the app', (t) async {
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: page(const BlockProgress(BlockGoal.steps, 8400, 8000), 3)));
    await t.pumpAndSettle();
    expect(find.text('Goal reached'), findsOneWidget);
    expect(find.textContaining(RegExp('open instagram', caseSensitive: false)),
        findsOneWidget);
  });

  test('the words the iPhone blocked screen shows', () {
    final steps = blockProgress(BlockGoal.steps, steps: 3200, stepGoal: 12000);
    expect(steps.words, '3,200 of 12,000 steps');
    expect(steps.needs, "once you reach today's step goal");
    final strain =
        blockProgress(BlockGoal.strain, strain: 4.26, stepGoal: 0, recovery: 50);
    expect(strain.words, startsWith('Strain 4.3 of '));
  });

  test('setApp preserves persisted apps before explicit load', () async {
    SharedPreferences.setMockInitialValues({
      'app_block_apps': ['com.example.one'],
    });
    final b = AppBlocker.instance;
    await b.setApp('com.example.two', true);
    expect(b.apps, containsAll(['com.example.one', 'com.example.two']));
  });
}
