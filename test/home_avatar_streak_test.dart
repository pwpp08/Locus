// The streak pill beside the Home avatar: shown for a running or frozen
// streak, hidden with none, and a tap opens the streak page.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/day_streak.dart';
import 'package:openstrap_edge/ui2/profile/day_streak_screen.dart';
import 'package:openstrap_edge/ui2/screens/home/home_header.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import 'support/fonts.dart';

DayStreak _s(int n, {bool frozen = false}) => DayStreak(
  current: n,
  max: n,
  started: DateTime(2026, 7, 1),
  week: DayStreak.empty.week,
  frozen: frozen,
);

Widget _app(DayStreak? s, {double scale = 1}) => MediaQuery(
  data: MediaQueryData(
    size: const Size(390, 400),
    textScaler: TextScaler.linear(scale),
  ),
  child: MaterialApp(
    theme: buildTheme(),
    home: Scaffold(body: Center(child: HomeAvatar(streak: s))),
  ),
);

void main() {
  setUpAll(loadAppFonts);

  testWidgets('no streak, no pill', (t) async {
    await t.pumpWidget(_app(null));
    expect(find.bySemanticsLabel(RegExp('Day streak')), findsNothing);
    await t.pumpWidget(_app(_s(0)));
    expect(find.bySemanticsLabel(RegExp('Day streak')), findsNothing);
    expect(HomeAvatar.shows(_s(0)), isFalse);
    expect(HomeAvatar.shows(_s(0, frozen: true)), isTrue);
  });

  for (final scale in [1.0, 3.1]) {
    testWidgets('a streak shows its count at ${scale}x and opens the page',
        (t) async {
      final sem = t.ensureSemantics();
      await t.pumpWidget(_app(_s(7), scale: scale));
      expect(find.text('7'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Day streak, 7 days')), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('7'));
      // The hero flame idles forever, so settle by time, not by quiet.
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(DayStreakScreen), findsOneWidget);
      sem.dispose();
    });
  }

  testWidgets('a frozen streak says so', (t) async {
    final sem = t.ensureSemantics();
    await t.pumpWidget(_app(_s(122, frozen: true)));
    expect(find.text('122'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Day streak, 122 days, frozen')),
        findsOneWidget);
    sem.dispose();
  });
}
