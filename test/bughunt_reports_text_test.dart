// Report text: the week story, the recap headline and the sick period say what
// the numbers behind them say.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/health_recap.dart';
import 'package:openstrap_edge/compute/period_report.dart';
import 'package:openstrap_edge/compute/personal_patterns.dart';
import 'package:openstrap_edge/compute/weekly_story.dart';
import 'package:openstrap_edge/state/illness_mode.dart';
import 'package:openstrap_edge/ui2/screens/reports.dart' show recapHeadline;
import 'package:openstrap_edge/ui2/screens/sick_period.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every day from [from] to [to] at [v].
Map<String, double> _run(String from, String to, double v) =>
    {for (final d in reportDays(from, to)) d: v};

String _said(PeriodRecap r) {
  final h = recapHeadline(r, null);
  return '${h.spans.map((s) => s.$1).join()} ${h.sub ?? ''}';
}

PeriodRecap _week(
  String day,
  String today, {
  List<RecapSession> sessions = const [],
  Set<String> sick = const {},
  ReportSpan span = ReportSpan.week,
}) =>
    periodRecap(
      span: span,
      day: day,
      today: today,
      series: {'recovery': _run('2026-10-01', today, 60)},
      sessions: sessions,
      sick: sick,
    );

void main() {
  test('a sleep mean just under the hour is written as that hour', () {
    final s = weeklyStory([
      (metric: PatternMetric.recovery, week: 60, usual: 60),
      (metric: PatternMetric.sleep, week: 479.6, usual: 420),
    ])!;
    expect(s.body, contains('8h 00m'));
  });

  test('a finished week is not called this week', () {
    final r = _week('2026-11-10', '2026-11-30');
    expect(_said(r), isNot(contains('this week')));
    expect(_said(r), isNot(contains('last week')));
    expect(_said(r), contains('that week'));
  });

  test('a running week is not short of hours against a whole one', () {
    // Monday 16 Nov, nothing logged yet; 7 h over the whole week before.
    final r = _week('2026-11-16', '2026-11-16', sessions: [
      for (final d in reportDays('2026-11-09', '2026-11-15'))
        (day: d, type: 'running', minutes: 60),
    ]);
    expect(_said(r), isNot(contains('fewer hours')));
  });

  test('two illnesses in a month are not one long one', () {
    final sick = {
      ...reportDays('2026-11-03', '2026-11-05'),
      ...reportDays('2026-11-25', '2026-11-27'),
    };
    final r = _week('2026-11-10', '2026-11-30',
        sick: sick, span: ReportSpan.month);
    final said = _said(r);
    expect(said, contains('6 sick days'));
    expect(said, isNot(contains('25 days')));
  });

  testWidgets('a highest resting HR under normal is not written +-2',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1170, 12000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: SickPeriodDetail(
        period: const SickPeriod('2026-11-10', '2026-11-12'),
        today: '2026-11-30',
        series: {
          'resting_hr': {
            ..._run('2026-10-01', '2026-11-09', 58),
            ..._run('2026-11-10', '2026-11-12', 56),
          },
        },
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('HIGHEST RHR'), findsOneWidget);
    expect(find.textContaining('+-'), findsNothing);
  });
}
