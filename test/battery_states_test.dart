// The low-battery states: "Charge before bed" under Tonight's sleep, and the
// Sleep Planner's red banner with LOW BATTERY by the alarm row. Also draws
// the all-set mark and both screens to build/ for a look.

import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/profile/alarm.dart' show AlarmArmState;
import 'package:openstrap_edge/ui2/screens/home/home_card_deck.dart';
import 'package:openstrap_edge/ui2/screens/home/home_daily_cards.dart';
import 'package:openstrap_edge/ui2/screens/home/home_tonights_sleep.dart';
import 'package:openstrap_edge/ui2/screens/sleep_planner.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

final _key = GlobalKey();

Widget _frame(Widget child) => MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        backgroundColor: const P().bg,
        body: RepaintBoundary(
          key: _key,
          child: ColoredBox(color: const P().bg, child: child),
        ),
      ),
    );

Future<void> _shoot(WidgetTester t, String name) async {
  final png = await t.runAsync(() async {
    final boundary =
        _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  });
  File('build/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(png!);
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    Prefs.setString(Prefs.plannerLowBatteryDismissed, '');
    setTypedWakeMin(6 * 60 + 20, DateTime.now());
  });

  Future<void> iconFont(WidgetTester t) => t.runAsync(() async {
        final icons = FontLoader('packages/lucide_icons_flutter/Lucide300')
          ..addFont(rootBundle.load('packages/lucide_icons_flutter/assets/'
              'build_font/LucideVariable-w300.ttf'));
        await icons.load();
      });

  testWidgets('all set: the ring and its line', (t) async {
    t.view.physicalSize = const Size(393 * 3, 200 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await iconFont(t);
    await t.pumpWidget(_frame(const Padding(
      padding: EdgeInsets.all(S.x4),
      child: DailyCardDeck(
        cards: [DailyCard(DailyCardKind.stepGoal, 'Step goal', 'Done.')],
        day: '2020-01-01',
      ),
    )));
    await t.tap(find.byIcon(LucideIcons.check).hitTestable());
    await t.pumpAndSettle();
    expect(find.text('You’re all set.'), findsOneWidget);
    await _shoot(t, 'batt_all_set');
    await t.pump(Motion.tick + Motion.base);
    await t.pumpAndSettle();
    expect(find.text('You’re all set.'), findsNothing);
  });

  Widget tonight({required bool low}) => Padding(
        padding: const EdgeInsets.all(S.x4),
        child: HomeTonightsSleep(
          bedtimeMin: 23 * 60,
          wakeMin: 6 * 60 + 20,
          chargeBeforeBed: low,
          alarm: null,
        ),
      );

  testWidgets('tonight\'s sleep: charge before bed in red, two lines',
      (t) async {
    t.view.physicalSize = const Size(393 * 3, 260 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await iconFont(t);
    await t.pumpWidget(_frame(tonight(low: true)));
    final label = find.text('CHARGE BEFORE\nBED');
    expect(label, findsOneWidget);
    expect(t.widget<Text>(label).style!.color, C.recRed);
    expect(find.text('RECOMMENDED\nWAKE'), findsNothing);
    await _shoot(t, 'batt_tonight_low');

    await t.pumpWidget(_frame(tonight(low: false)));
    expect(find.text('CHARGE BEFORE\nBED'), findsNothing);
    expect(find.text('RECOMMENDED\nWAKE'), findsOneWidget);
    await _shoot(t, 'batt_tonight_ok');
  });

  testWidgets('tonight\'s sleep: a confirmed alarm still says so when charged',
      (t) async {
    t.view.physicalSize = const Size(393 * 3, 260 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_frame(Padding(
      padding: const EdgeInsets.all(S.x4),
      child: HomeTonightsSleep(
        bedtimeMin: 23 * 60,
        alarm: (DateTime(2026, 12, 8, 6, 20), AlarmArmState.confirmed),
      ),
    )));
    expect(find.text('CONFIRMED'), findsOneWidget);
  });

  testWidgets('planner: banner, LOW BATTERY, dismissed for the night',
      (t) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await iconFont(t);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: RepaintBoundary(
          key: _key, child: const SleepPlannerScreen(lowBattery: true)),
    ));
    await t.pumpAndSettle();
    expect(find.text('Band battery low'), findsOneWidget);
    expect(find.text('LOW\nBATTERY'), findsOneWidget);
    await _shoot(t, 'batt_planner_low');

    await t.tap(find.bySemanticsLabel('Dismiss for tonight'));
    await t.pumpAndSettle();
    expect(find.text('Band battery low'), findsNothing);
    expect(find.text('LOW\nBATTERY'), findsOneWidget,
        reason: 'the dock mark stays; only the banner is put away');
    expect(Prefs.getString(Prefs.plannerLowBatteryDismissed, ''), isNotEmpty);
  });

  testWidgets('planner: a healthy band shows neither', (t) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await iconFont(t);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: RepaintBoundary(
          key: _key, child: const SleepPlannerScreen(lowBattery: false)),
    ));
    await t.pumpAndSettle();
    expect(find.text('Band battery low'), findsNothing);
    expect(find.text('LOW\nBATTERY'), findsNothing);
    await _shoot(t, 'batt_planner_ok');
  });
}
