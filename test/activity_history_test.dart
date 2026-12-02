// Activity history: the week's active time, the eight-week columns, the
// activity filter and the day-grouped list.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/activity_history.dart';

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
    expect(find.text('THIS WEEK'), findsOneWidget);
    expect(find.text('1h 19m'), findsOneWidget);
    expect(find.text('Wed, 2 Dec'), findsOneWidget);
    expect(find.text('Tue, 1 Dec'), findsOneWidget);
  });

  testWidgets('the filter narrows to one activity', (t) async {
    await _show(t);
    await t.tap(find.text('All'));
    await t.pumpAndSettle();
    await t.tap(find.text('Running').last);
    await t.pumpAndSettle();
    expect(find.text('31m'), findsWidgets);
    expect(find.text('Wed, 2 Dec'), findsNothing);
  });
}
