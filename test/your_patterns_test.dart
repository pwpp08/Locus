// Your Patterns: the recovery forecast, what moves HRV and RHR, and weekly
// hours by session, pumped whole at 1x and 3.1x so an overflow fails; with
// too few days each card says what it is waiting for.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/your_patterns.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/recap_fixtures.dart';
import 'support/strength_shots.dart';

PatternsData _data() => PatternsData(
      today: recapToday,
      series: recapSeries(),
      sessions: recapSessionList(),
      sick: recapSick(),
      usualWake: 7 * 60,
    );

Future<void> _pump(WidgetTester t, Widget w, {double scale = 1}) async {
  t.view.physicalSize = Size(390 * 3, 5200 * 3 * scale);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: MaterialApp(theme: buildTheme(), home: w),
  ));
  await t.pumpAndSettle();
}

void main() {
  for (final scale in [1.0, 3.1]) {
    testWidgets('the cards at ${scale}x', (t) async {
      await _pump(t, YourPatternsScreen(data: _data()), scale: scale);
      expect(find.text("TOMORROW'S RECOVERY"), findsOneWidget);
      expect(find.text('most likely'), findsOneWidget);
      expect(find.text('WHAT MOVES YOUR NUMBERS'), findsOneWidget);
      expect(find.text('Weightlifting'), findsWidgets);
      expect(find.text('WEEKLY HOURS BY SESSION'), findsOneWidget);
      // Open both folds and every tab.
      await t.tap(find.text('YOUR PLAN FOR TOMORROW'));
      await t.pumpAndSettle();
      await t.tap(find.text("HOW IT'S BEEN DOING"));
      await t.pumpAndSettle();
      expect(find.textContaining('landed inside the likely range'),
          findsOneWidget);
      await t.tap(find.text('Sleep'));
      await t.pumpAndSettle();
      expect(find.text('7-8 h'), findsOneWidget);
      await t.tap(find.text('Recovery'));
      await t.pumpAndSettle();
      expect(find.text('No recovery activity'), findsOneWidget);
      await t.tap(find.text('RHR'));
      await t.pumpAndSettle();
      expect(find.text('Avg. change in next-morning RHR (bpm)'), findsOneWidget);
    });
  }

  testWidgets('with nothing stored each card waits', (t) async {
    await _pump(t, const YourPatternsScreen(data: PatternsData(today: recapToday)));
    expect(find.textContaining('Needs 21 healthy mornings'), findsOneWidget);
    expect(find.textContaining('once you log some'), findsOneWidget);
  });

  testWidgets('shot', (t) async {
    await shot(t, 'patterns', YourPatternsScreen(data: _data()), height: 2600);
  });
}
