// Bug hunt, recovery area: the night counts the screens print.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/calibration.dart';
import 'package:openstrap_edge/ui2/screens/readiness_detail.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  testWidgets(
      'the missing-input rows count against the nights WHOOP-style recovery '
      'needs, and list no input it does not use', (t) async {
    const note = 'need_baseline:have=3,need=5';
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: const ReadinessDetail(
        data: ReadinessData(
          day: '2026-08-15',
          readiness: Metric(note: note),
          absentDiag: {
            'hrv': {'value': true, 'baseline_n': 3},
            'rhr': {'value': true, 'baseline_n': 3},
            'resp': {'value': true, 'baseline_n': 3},
            'temp': {'value': true, 'baseline_n': 3},
            'note': note,
          },
        ),
      ),
    ));
    await t.pump();
    expect(find.textContaining('3 of 14 nights'), findsNothing);
    expect(find.textContaining('3 of 5 nights'), findsNWidgets(3));
  });

  test('a recovery score on night six does not unlock the Health monitor', () {
    final cal = Calibration.of(
        days: 6, strain: true, stress: true, recovery: true);
    final health = cal.milestones[4];
    expect(health.title, 'Health monitor');
    expect(health.done, isFalse);
    expect(health.left, 8);
    expect(cal.complete, isFalse);
  });
}
