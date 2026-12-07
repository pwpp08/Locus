// The day streak page, its explainer and the share sheet build at normal and
// at 3.1x text without an overflow.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/day_streak.dart';
import 'package:openstrap_edge/ui2/profile/day_streak_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

String _l(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DayStreak _streak(int n) {
  final today = DateTime(2026, 7, 22, 12);
  return dayStreakFrom({
    for (var i = 0; i < n; i++) _l(today.subtract(Duration(days: i))): 900.0,
  }, today);
}

Widget _app(Widget screen, double scale) => MediaQuery(
  data: MediaQueryData(
    size: const Size(390, 844),
    padding: const EdgeInsets.only(top: 47, bottom: 34),
    textScaler: TextScaler.linear(scale),
  ),
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: screen,
  ),
);

void main() {
  setUpAll(loadAppFonts);

  for (final scale in [1.0, 3.1]) {
    for (final n in [0, 1, 42, 400]) {
      testWidgets('streak of $n days at ${scale}x', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        await t.pumpWidget(_app(DayStreakScreen(streak: _streak(n)), scale));
        await t.pump();
        expect(find.text('DAY STREAK'), findsOneWidget);
        expect(find.text('Day Streak'), findsOneWidget);
        expect(find.text('$n'), findsWidgets);
        expect(t.takeException(), isNull);
        await t.scrollUntilVisible(find.text('LEARN MORE'), 400,
            scrollable: find.byType(Scrollable).first);
        expect(find.text('SHARE DAY STREAK'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('how it works at ${scale}x', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(const DayStreakHowScreen(), scale));
      await t.pump();
      await t.scrollUntilVisible(find.text('What is a day streak?'), 400,
          scrollable: find.byType(Scrollable).first);
      await t.scrollUntilVisible(find.text('Why daily wear counts'), 400,
          scrollable: find.byType(Scrollable).first);
      expect(t.takeException(), isNull);
    });

    testWidgets('share sheet opens at ${scale}x', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(DayStreakScreen(streak: _streak(1)), scale));
      await t.pump();
      await t.tap(find.bySemanticsLabel('Share day streak').first);
      await t.pumpAndSettle();
      expect(find.text('Share your streak'), findsOneWidget);
      expect(find.text('Remove background from image'), findsOneWidget);
      for (final w in ['Copy', 'Download', 'Message', 'More']) {
        expect(find.text(w), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('the milestone and the week are on the page', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(DayStreakScreen(streak: _streak(42)), 1));
    await t.pump();
    expect(find.text('8 more days'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    expect(find.text('THIS WEEK'), findsOneWidget);
  });
}
