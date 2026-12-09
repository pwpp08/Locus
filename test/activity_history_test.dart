// Activity history: the week's active time, the eight-week columns, the
// activity filter and the day-grouped list.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/clock_format.dart';
import 'package:openstrap_edge/ui2/screens/activity_history.dart';
import 'package:openstrap_edge/ui2/scrub.dart' show ScrubColumns;

final _now = DateTime(2026, 12, 2, 20); // a Wednesday

Map<String, dynamic> _s(DateTime at, String type, int min,
        {int? kcal, int? hr, double strain = 8}) =>
    {
      'start_ts': at.millisecondsSinceEpoch ~/ 1000,
      'end_ts': at.add(Duration(minutes: min)).millisecondsSinceEpoch ~/ 1000,
      'type': type,
      'duration_min': min,
      'calories': kcal,
      'avg_hr': hr,
      'strain': strain,
    };

final _fixture = [
  _s(DateTime(2026, 12, 2, 10), 'walking', 29, kcal: 172, hr: 100),
  _s(DateTime(2026, 12, 1, 18, 16), 'walking', 19, kcal: 80, hr: 98),
  _s(DateTime(2026, 12, 1, 18, 2), 'running', 31, kcal: 300, hr: 150),
  _s(DateTime(2026, 11, 25, 17), 'cycling', 60, kcal: 500, hr: 130),
];

Future<void> _show(WidgetTester t) async {
  t.view.physicalSize = const Size(800, 4000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: ActivityHistoryScreen(now: _now, load: (_, _) async => _fixture),
  ));
  await t.pumpAndSettle();
}

void main() {
  test('a week sums its time and weighs heart rate by length', () {
    final w = weekSum(_fixture.take(3));
    expect(w.minutes, 79);
    expect(w.sessions, 3);
    expect(w.calories, 552);
    expect(w.avgHr, ((100 * 29 + 98 * 19 + 150 * 31) / 79).round());
  });

  test('weeks start on Monday', () {
    expect(weekStartOf(_now), DateTime(2026, 11, 30));
  });

  testWidgets('this week shows its active time and its days', (t) async {
    await _show(t);
    expect(find.text('THIS WEEK'), findsWidgets);
    expect(find.text('1h 19m'), findsWidgets);
    expect(find.text('Wed, 2 Dec'), findsOneWidget);
    expect(find.text('Tue, 1 Dec'), findsOneWidget);
  });

  testWidgets('the filter narrows to one activity', (t) async {
    await _show(t);
    await t.tap(find.text('All'));
    await t.pumpAndSettle();
    // The chooser's own sheet: a tap on a row picks it.
    await t.tap(find.text('RUNNING').last);
    await t.pumpAndSettle();
    expect(find.text('31m'), findsWidgets);
    expect(find.text('Wed, 2 Dec'), findsNothing);
  });

  group('all time', () {
    // Weeks apart, across months and a year boundary.
    final seeded = [
      _s(DateTime(2026, 12, 2, 10), 'walking', 30),
      _s(DateTime(2026, 11, 25, 17), 'cycling', 60),
      _s(DateTime(2026, 10, 14, 7, 5), 'running', 45),
      _s(DateTime(2026, 8, 3, 6, 30), 'running', 20),
      _s(DateTime(2025, 12, 29, 12), 'walking', 15),
    ];
    final calls = <(int, int)>[];

    Future<List<Map<String, dynamic>>> ranged(int a, int b) async {
      calls.add((a, b));
      return [
        for (final s in seeded)
          if ((s['start_ts'] as int) >= a && (s['start_ts'] as int) <= b) s,
      ];
    }

    Future<void> open(WidgetTester t, {bool tall = true}) async {
      calls.clear();
      if (tall) {
        t.view.physicalSize = const Size(800, 4000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
      }
      await t.pumpWidget(MaterialApp(
        home: ActivityHistoryScreen(now: _now, load: ranged),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('the weekly chart holds the seeded weeks', (t) async {
      await open(t);
      final r = t.getRect(find.byType(ScrubColumns));
      Future<void> pick(int week) async {
        await t.tapAt(Offset(
            r.left + r.width * (week + .5) / kActivityHistoryWeeks,
            r.top + r.height / 2));
        await t.pumpAndSettle();
      }

      // Nov 23 - 29 held the one-hour ride, Oct 12 - 18 is out of the chart.
      await pick(kActivityHistoryWeeks - 2);
      expect(find.text('23 – 29 NOV'), findsWidgets);
      expect(find.text('1h 00m'), findsWidgets);
      expect(find.text('Wed, 25 Nov'), findsWidgets);
      await pick(kActivityHistoryWeeks - 1);
      expect(find.text('THIS WEEK'), findsWidgets);
      expect(find.text('30m'), findsWidgets);
    });

    testWidgets('a row shows its start and end clock and its length',
        (t) async {
      await open(t);
      String clock(DateTime d) => formatClockOf(d);
      expect(find.text(clock(DateTime(2026, 12, 2, 10))), findsOneWidget);
      expect(find.text(clock(DateTime(2026, 12, 2, 10, 30))), findsOneWidget);
      expect(find.text('30m'), findsWidgets);
    });

    testWidgets('a row with no end and no length shows dashes, not a guess',
        (t) async {
      await t.pumpWidget(MaterialApp(
        home: ActivityHistoryScreen(
          now: _now,
          load: (_, _) async => [
            {
              'start_ts': DateTime(2026, 12, 2, 9).millisecondsSinceEpoch ~/ 1000,
              'end_ts': null,
              'type': 'walking',
              'duration_min': null,
            },
          ],
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('--'), findsWidgets);
    });

    testWidgets('scrolling down reads older weeks, back to the first',
        (t) async {
      await open(t, tall: false);
      final firstCalls = calls.length;
      final seen = <String>{};
      void look() {
        for (final d in ['Wed, 14 Oct', 'Mon, 3 Aug', 'Mon, 29 Dec']) {
          if (find.text(d).evaluate().isNotEmpty) seen.add(d);
        }
      }

      for (var i = 0; i < 14; i++) {
        await t.drag(find.byType(ListView).first, const Offset(0, -600));
        await t.pumpAndSettle();
        look();
      }
      expect(calls.length, greaterThan(firstCalls));
      expect(find.text('That is every activity recorded'), findsOneWidget);
      // The year shows on weeks that are not this one's.
      expect(find.textContaining('JAN 2026'), findsWidgets);
      expect(seen, {'Wed, 14 Oct', 'Mon, 3 Aug', 'Mon, 29 Dec'});
    });

    testWidgets('a failing read says so instead of showing an empty week',
        (t) async {
      await t.pumpWidget(MaterialApp(
        home: ActivityHistoryScreen(
            now: _now, load: (_, _) async => throw StateError('x')),
      ));
      await t.pumpAndSettle();
      expect(find.text('Could not read your activities'), findsOneWidget);
    });
  });
}
