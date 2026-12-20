// The weekly and monthly reports: the list and a recap pumped whole into a
// tall phone-width viewport, at 1x and 3.1x, so an overflow anywhere below the
// fold fails the pump; a month holding an illness is told against the normal
// before it; a period with nothing stored says so, not zeros.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/period_report.dart';
import 'package:openstrap_edge/ui2/screens/reports.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/recap_fixtures.dart';
import 'support/strength_shots.dart';

Future<void> _pump(WidgetTester t, Widget w, {double scale = 1}) async {
  t.view.physicalSize = Size(390 * 3, 6000 * 3 * scale);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: MaterialApp(theme: buildTheme(), home: w),
  ));
  await t.pumpAndSettle();
}

ReportScreen _month(String day) => ReportScreen(
      span: ReportSpan.month,
      day: day,
      series: recapSeries(),
      today: recapToday,
      sessions: recapSessionList(),
      sick: recapSick(),
    );

void main() {
  for (final scale in [1.0, 3.1]) {
    testWidgets('the list at ${scale}x', (t) async {
      await _pump(t, ReportsScreen(series: recapSeries(), today: recapToday),
          scale: scale);
      expect(find.text('Partial week'), findsOneWidget);
      await t.tap(find.text('MONTHLY'));
      await t.pumpAndSettle();
      expect(find.text('Partial month'), findsOneWidget);
    });

    testWidgets('a month at ${scale}x', (t) async {
      await _pump(t, _month('2026-11-10'), scale: scale);
      expect(find.text('EVERY MORNING'), findsOneWidget);
      expect(find.text('RECOVERY BY WEEK'), findsOneWidget);
      expect(find.text('WHERE YOUR TIME WENT'), findsOneWidget);
      expect(find.text('WHAT STOOD OUT'), findsOneWidget);
      expect(find.text('TRAINING'), findsOneWidget);
    });

    testWidgets('a sick month at ${scale}x', (t) async {
      await _pump(t, _month('2026-10-10'), scale: scale);
      expect(find.textContaining('sick days in October'), findsOneWidget);
      expect(find.text('ILLNESS SIGNALS'), findsOneWidget);
      expect(find.text('BOUNCING BACK'), findsOneWidget);
      expect(find.text('RESTING HR'), findsOneWidget);
      expect(find.textContaining('vs your normal'), findsWidgets);
    });

    testWidgets('a week at ${scale}x', (t) async {
      await _pump(
          t,
          ReportScreen(
              span: ReportSpan.week,
              day: '2026-11-10',
              series: recapSeries(),
              today: recapToday,
              sessions: recapSessionList(),
              sick: recapSick()),
          scale: scale);
      expect(find.text('EVERY MORNING'), findsOneWidget);
      expect(find.text('RECOVERY BY WEEK'), findsNothing);
    });
  }

  testWidgets('a month with nothing stored says so', (t) async {
    await _pump(
        t,
        const ReportScreen(
            span: ReportSpan.month,
            day: '2026-11-05',
            series: {},
            today: recapToday,
            sessions: [],
            sick: {}));
    expect(find.text('Nothing was scored this month.'), findsOneWidget);
    expect(find.text('EVERY MORNING'), findsNothing);
  });

  testWidgets('shots', (t) async {
    await shot(t, 'recap_month', _month('2026-11-10'), height: 3400);
    await shot(t, 'recap_sick', _month('2026-10-10'), height: 3600);
  });
}
