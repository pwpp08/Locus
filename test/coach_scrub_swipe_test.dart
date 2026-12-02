// The coach's figures read a finger, and its workout options move with a
// sideways swipe.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/workout_plan.dart';
import 'package:openstrap_edge/ui2/screens/coach_figures.dart';
import 'package:openstrap_edge/ui2/screens/coach_workout.dart';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );

void main() {
  testWidgets('a line figure shows the reading under the finger',
      (t) async {
    await t.pumpWidget(_host(const CoachFigure(spec: {
      'type': 'line',
      'title': 'Resting HR',
      'unit': 'bpm',
      'x_labels': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
      'series': [
        {'name': 'RHR', 'values': [60, 58, 57, 59, 61]},
      ],
    })));
    expect(find.text('Fri · 61 bpm'), findsNothing);
    final box = t.getRect(find.byType(CustomPaint).last);
    final g = await t.startGesture(box.centerRight - const Offset(1, 0));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Fri · 61 bpm'), findsOneWidget);
    await g.up();
    await t.pump();
    expect(find.text('Fri · 61 bpm'), findsNothing);
  });

  testWidgets('a swipe moves to the next workout option', (t) async {
    final plans = [
      WorkoutPlan.parse({'sport': 'Running', 'zone_minutes': [0, 10, 20]},
          date: '2026-12-02'),
      WorkoutPlan.parse({'sport': 'Cycling', 'zone_minutes': [0, 30, 10]},
          date: '2026-12-02'),
    ].whereType<WorkoutPlan>().toList();
    expect(plans, hasLength(2));
    await t.pumpWidget(_host(SingleChildScrollView(
        child: CoachWorkoutOptions(plans: plans, onCommit: (_) {}))));
    expect(find.text('Running'), findsOneWidget);
    await t.fling(find.text('Running'), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(find.text('Cycling'), findsOneWidget);
    expect(find.text('Running'), findsNothing);
  });
}
