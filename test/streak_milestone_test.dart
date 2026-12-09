// The streak milestone popup: once per milestone, never frozen, seeded
// silently, and still under reduced motion. Renders are written only when
// SHOTS_OUT names a folder (local review).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/day_streak.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart' show ProfileAvatar;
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

final _out = Platform.environment['SHOTS_OUT'];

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
    expect(find.text('CLOSE'), findsOneWidget);
    await t.tap(find.text('CLOSE'));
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
    expect(find.text('CLOSE'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('shows the way to the next milestone, over Home', (t) async {
    Prefs.setInt(Prefs.streakCelebrated, 25);
    await t.pumpWidget(_app(_streak(50)));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    expect(find.text('50 Day Streak'), findsOneWidget);
    expect(find.text('50 more days until your next milestone'), findsOneWidget);
    expect(find.text('SHARE'), findsOneWidget);
    // Home is still in the tree behind the popup.
    expect(find.text('go', skipOffstage: false), findsOneWidget);
  });

  for (final (name, n) in [('amber50', 50), ('blue1000', 1000), ('gold3000', 3000)]) {
    testWidgets('render $name (SHOTS_OUT only)', skip: _out == null, (t) async {
      const size = Size(393, 852);
      t.view.devicePixelRatio = 3;
      t.view.physicalSize = size * 3;
      addTearDown(t.view.reset);
      Prefs.setInt(Prefs.streakCelebrated, 0);
      final key = GlobalKey();
      final s = _streak(n);
      await t.pumpWidget(RepaintBoundary(
        key: key,
        child: MediaQuery(
          data: const MediaQueryData(
              size: size, padding: EdgeInsets.only(top: 47, bottom: 34)),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: Builder(
              builder: (c) => Scaffold(
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(S.x4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          const ProfileAvatar(accent: C.dialStrain, size: S.x8),
                          const Spacer(),
                          const Text('TODAY'),
                          const Spacer(),
                          TextButton(
                            onPressed: () => celebrateStreak(c, s),
                            child: const Text('go'),
                          ),
                        ]),
                        const SizedBox(height: S.x4),
                        for (var i = 0; i < 5; i++) ...[
                          Container(
                            height: 120,
                            decoration: BoxDecoration(
                                color: SK.card, borderRadius: R.rCard),
                            alignment: Alignment.center,
                            child: Text('Home card ${i + 1}'),
                          ),
                          const SizedBox(height: S.x3),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pump();
      await t.pump(const Duration(seconds: 4));
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 3);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        return d!.buffer.asUint8List();
      });
      File('$_out/streak_milestone_$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!);
      expect(t.takeException(), isNull);
    });
  }
}
