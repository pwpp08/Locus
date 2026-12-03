// My Dashboard: each metric is a slim row or, if the user chooses, its week
// in full — Trend View's W range on Home, with no range switch.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home/home_dashboard_edit.dart';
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

  // Edit mode, on Home itself: a long press starts it; a minus takes a card
  // off, Enlarge steps a metric up a size, and a dragged card takes the place
  // of the one it is dropped past.
  group('editing in place', () {
    late List<String> ids;
    var editing = false;
    String? removed;
    (String, DashSize)? resized;

    Widget board(StateSetter set) => Padding(
          padding: const EdgeInsets.all(16),
          child: DashboardRows(
            ids: ids,
            today: _today,
            daily: {
              'hrv': _days((i) => 60.0 + i),
              'resting_hr': _days((i) => 54.0),
              'steps': _days((i) => 6000.0),
            },
            onOpen: (_) {},
            editing: editing,
            onStartEdit: () => set(() => editing = true),
            onReorder: (next) => set(() => ids = next),
            onRemove: (id) => removed = id,
            onResize: (id, z) => resized = (id, z),
          ),
        );

    Future<void> pumpBoard(WidgetTester t) async {
      ids = ['hrv', 'resting_hr', 'steps'];
      editing = false;
      removed = null;
      resized = null;
      await _pump(t, StatefulBuilder(builder: (c, set) => board(set)));
    }

    testWidgets('a long press starts editing and offers Enlarge', (t) async {
      await pumpBoard(t);
      expect(find.bySemanticsLabel('Remove from dashboard'), findsNothing);
      await t.longPress(find.text('HEART RATE VARIABILITY'));
      await t.pumpAndSettle();
      expect(editing, isTrue);
      expect(find.bySemanticsLabel('Remove from dashboard'), findsNWidgets(3));
      // A row can only grow.
      expect(find.text('Enlarge'), findsOneWidget);
      expect(find.text('Shrink'), findsNothing);
      await t.tap(find.text('Enlarge'));
      expect(resized, ('hrv', DashSize.small));
      await t.tap(find.bySemanticsLabel('Remove from dashboard').first);
      expect(removed, 'hrv');
    });

    testWidgets('a card dragged past another takes its place', (t) async {
      await pumpBoard(t);
      final from = t.getCenter(find.text('HEART RATE VARIABILITY'));
      final past = t.getRect(find.textContaining('STEPS'));
      final g = await t.startGesture(from);
      await t.pump(const Duration(milliseconds: 600));
      // Down in steps, so each line is crossed on its own.
      for (var y = from.dy; y < past.bottom + 8; y += 12) {
        await g.moveTo(Offset(from.dx, y));
        await t.pump(const Duration(milliseconds: 200));
      }
      await g.up();
      await t.pumpAndSettle();
      expect(ids.first, isNot('hrv'));
      expect(ids.last, 'hrv');
    });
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
