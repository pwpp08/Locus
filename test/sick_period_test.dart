// Sick period: the + menu's door, the screen (the year so far, "Feeling
// ill?", the past periods, pacing mode) and one period's page, pumped whole at
// 1x and 3.1x so an overflow fails. Starting one opens a period that runs
// until it is ended, and ending it files it under the past periods.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/state/illness_mode.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/plus_menu.dart';
import 'package:openstrap_edge/ui2/screens/sick_period.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/recap_fixtures.dart';
import 'support/strength_shots.dart';

Future<void> _pump(WidgetTester t, Widget w, {double scale = 1}) async {
  t.view.physicalSize = Size(390 * 3, 5600 * 3 * scale);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: MaterialApp(theme: buildTheme(), home: w),
  ));
  await t.pumpAndSettle();
}

const _period = SickPeriod('2026-10-05', '2026-10-27');

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'ill_periods': SickPeriod.encode(const [_period]),
    });
    await Prefs.ensureLoaded();
    // Prefs keeps the first instance it loaded; pacing starts off each test.
    Pacing.stop();
    IllnessMode.instance.periods = [_period];
  });

  test('the + beside My Day has a Sick period door', () {
    expect(PlusMenu.homeRows.map((r) => r.$3), contains('Sick period'));
    expect(PlusMenu.homeRows.last.$1, PlusChoice.sick);
  });

  test('a period runs until it is ended', () async {
    final m = IllnessMode.instance;
    await m.load();
    m.periods = [_period];
    await m.start();
    expect(m.openPeriod!.from, todayLabel());
    expect(m.activeOn(), isTrue);
    expect(m.sickDays(), contains(todayLabel()));
    await m.end();
    expect(m.openPeriod, isNull);
    expect(m.active, isFalse);
    expect(m.periods.last.to, todayLabel());
    await m.deletePeriod(m.periods.last);
    expect(m.periods, [_period]);
  });

  for (final scale in [1.0, 3.1]) {
    testWidgets('the screen at ${scale}x', (t) async {
      await _pump(
          t,
          SickPeriodScreen(series: recapSeries(), today: recapToday),
          scale: scale);
      expect(find.text('2026 SO FAR'), findsOneWidget);
      expect(find.text('Feeling ill?'), findsOneWidget);
      expect(find.text("I'M SICK, START TODAY"), findsOneWidget);
      expect(find.text('PAST SICK PERIODS'), findsOneWidget);
      expect(find.text('5 Oct - 27 Oct'), findsOneWidget);
      expect(find.text('PACING MODE'), findsOneWidget);
      await t.tap(find.text('TURN ON PACING MODE'));
      await t.pumpAndSettle();
      expect(find.textContaining("Today's strain budget is"), findsOneWidget);
    });

    testWidgets('one period at ${scale}x', (t) async {
      await _pump(
          t,
          SickPeriodDetail(
              period: _period, series: recapSeries(), today: recapToday),
          scale: scale);
      expect(find.text('23 days sick'), findsOneWidget);
      expect(find.text('WHAT HAPPENED'), findsOneWidget);
      expect(find.text('AROUND YOUR SICK DAYS'), findsOneWidget);
      expect(find.text('BOUNCING BACK'), findsOneWidget);
      expect(find.text('DELETE THIS SICK PERIOD'), findsOneWidget);
      await t.tap(find.text('MORE SIGNALS'));
      await t.pumpAndSettle();
      expect(find.text('SLEEP (HOURS)'), findsOneWidget);
    });
  }

  testWidgets('shots', (t) async {
    await shot(t, 'sick_screen',
        SickPeriodScreen(series: recapSeries(), today: recapToday),
        height: 1900);
    await shot(
        t,
        'sick_detail',
        SickPeriodDetail(
            period: _period, series: recapSeries(), today: recapToday),
        height: 3600);
  });
}
