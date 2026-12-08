// The streak milestone popup: once per milestone, never frozen, seeded
// silently, and still under reduced motion.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/day_streak.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/profile/streak_milestone.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

String _l(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DayStreak _streak(int n, {bool frozen = false}) {
  final today = DateTime(2026, 7, 22, 12);
  return dayStreakFrom({
    if (frozen) _l(today): 900.0,
    for (var i = frozen ? 2 : 0; i < n + (frozen ? 2 : 0); i++)
      _l(today.subtract(Duration(days: i))): 900.0,
  }, today);
}

Widget _app(DayStreak s, {bool still = false}) => MediaQuery(
  data: MediaQueryData(
    size: const Size(390, 844),
    disableAnimations: still,
  ),
  child: MaterialApp(
    theme: buildTheme(),
    home: Builder(
      builder: (c) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => celebrateStreak(c, s),
            child: const Text('go'),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(loadAppFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
  });

  test('decision: seeds silently, shows once, ignores frozen, rearms', () {
    expect(streakCelebration(-1, _streak(30)), (store: 25, show: false));
    expect(streakCelebration(25, _streak(30)), (store: 25, show: false));
    expect(streakCelebration(25, _streak(50)), (store: 50, show: true));
    expect(streakCelebration(50, _streak(50)), (store: 50, show: false));
    expect(streakCelebration(50, _streak(5)), (store: 5, show: false));
    final f = _streak(60, frozen: true);
    expect(f.frozen, isTrue);
    expect(streakCelebration(25, f), (store: 25, show: false));
  });

  testWidgets('first run seeds and shows nothing', (t) async {
    await t.pumpWidget(_app(_streak(60)));
    await t.tap(find.text('go'));
    await t.pump();
    expect(find.byType(StreakMilestoneScreen), findsNothing);
    expect(Prefs.getInt(Prefs.streakCelebrated, -1), 50);
  });

  testWidgets('a new milestone shows once, with the count rolling up',
      (t) async {
    Prefs.setInt(Prefs.streakCelebrated, 25);
    await t.pumpWidget(_app(_streak(50)));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(StreakMilestoneScreen), findsOneWidget);
    expect(find.text('50'), findsNothing);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('50'), findsOneWidget);
    expect(find.text('CONTINUE'), findsOneWidget);
    await t.tap(find.text('CONTINUE'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(StreakMilestoneScreen), findsNothing);
    await t.tap(find.text('go'));
    await t.pump();
    expect(find.byType(StreakMilestoneScreen), findsNothing);
  });

  testWidgets('never for a frozen streak', (t) async {
    Prefs.setInt(Prefs.streakCelebrated, 5);
    await t.pumpWidget(_app(_streak(60, frozen: true)));
    await t.tap(find.text('go'));
    await t.pump();
    expect(find.byType(StreakMilestoneScreen), findsNothing);
    expect(Prefs.getInt(Prefs.streakCelebrated, -1), 5);
  });

  testWidgets('reduced motion shows the final frame at once', (t) async {
    Prefs.setInt(Prefs.streakCelebrated, 25);
    await t.pumpWidget(_app(_streak(50), still: true));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('50'), findsOneWidget);
    expect(find.text('CONTINUE'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
