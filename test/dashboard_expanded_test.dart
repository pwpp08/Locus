// My Dashboard: each metric is a slim row or, if the user chooses, its week
// in full — Trend View's W range on Home, with no range switch.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home/home_dashboard_editor.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

const _today = '2026-08-16';

Map<String, double> _days(double Function(int i) v, [int n = 14]) =>
    {for (var i = 0; i < n; i++) shiftDay(_today, -i): v(i)};

Future<void> _pump(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(390 * 3, 2400 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(),
    home: Scaffold(body: SingleChildScrollView(child: w)),
  ));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a chosen metric is drawn as its week; the rest stay rows',
      (t) async {
    String? opened;
    await _pump(
      t,
      DashboardRows(
        ids: const ['hrv', 'resting_hr'],
        expanded: const {'hrv'},
        today: _today,
        daily: {
          'hrv': _days((i) => 60.0 + i),
          'resting_hr': _days((i) => 54.0),
        },
        onOpen: (k) => opened = k,
      ),
    );
    expect(find.byType(ExpandedTrendCard), findsOneWidget);
    expect(find.text('HEART RATE VARIABILITY'), findsOneWidget);
    expect(find.byType(ScrubLine), findsOneWidget);
    // Always this week: no range switch on Home.
    expect(find.byType(RangeSegments), findsNothing);
    expect(find.text('AVERAGE'), findsOneWidget);
    // Its header is the door into Trend View.
    await t.tap(find.text('HEART RATE VARIABILITY'));
    expect(opened, 'hrv');
  });

  testWidgets('a weekly metric reads as the week\'s total', (t) async {
    await _pump(
      t,
      ExpandedTrendCard(
        m: trendMetricOf('zones_13')!,
        today: _today,
        daily: _days((i) => 30.0),
        onOpen: () {},
      ),
    );
    // 7 × 30 minutes; the week before was the same, so no change to show.
    expect(find.text('WEEKLY TOTAL'), findsOneWidget);
    expect(find.text('3:30'), findsOneWidget);
    expect(find.byType(ScrubColumns), findsOneWidget);
  });

  testWidgets('the editor saves which metrics are expanded', (t) async {
    DashboardChoice? got;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (c) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                got = await Navigator.of(c).push<DashboardChoice>(
                  MaterialPageRoute(
                    builder: (_) => const Scaffold(
                      body: HomeDashboardEditor(
                          selected: ['strain_recovery', 'hrv', 'steps']),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel(
        RegExp('Show Heart rate variability as a 2 by 2 week chart')));
    await t.pump();
    await t.tap(find.bySemanticsLabel(RegExp(r'Show Steps.* as a 1 by 1 tile')));
    await t.pump();
    await t.tap(find.text('SAVE'));
    await t.pumpAndSettle();
    expect(got?.tiles, ['strain_recovery', 'hrv', 'steps']);
    expect(got?.expanded, {'hrv'});
    expect(got?.small, {'steps'});
    expect(got?.wide, isEmpty);
  });

  testWidgets('1×1 tiles pair up two to a line; a 2×1 takes the width',
      (t) async {
    String? opened;
    await _pump(
      t,
      Padding(
        padding: const EdgeInsets.all(16),
        child: DashboardRows(
          ids: const ['hrv', 'resting_hr', 'steps', 'sleep_perf', 'recovery'],
          small: const {'hrv', 'resting_hr', 'recovery'},
          wide: const {'steps'},
          today: _today,
          daily: {
            'hrv': _days((i) => 60.0 + i),
            'resting_hr': _days((i) => 54.0 + i % 3),
            'steps': _days((i) => 6000.0 + 900 * (i % 4)),
            'sleep_perf': _days((i) => 80.0),
            'recovery': _days((i) => 40.0 + 7 * (i % 5)),
          },
          onOpen: (k) => opened = k,
        ),
      ),
    );
    final hrv = t.getRect(find.text('HEART RATE VARIABILITY'));
    final rhr = t.getRect(find.text('RESTING HEART RATE'));
    final steps = t.getRect(find.textContaining('STEPS'));
    // Side by side, then the wide tile under them.
    expect((hrv.top - rhr.top).abs(), lessThan(1));
    expect(rhr.left, greaterThan(hrv.right));
    expect(steps.top, greaterThan(hrv.bottom));
    await t.tap(find.text('RESTING HEART RATE'));
    expect(opened, 'resting_hr');
  });
}
