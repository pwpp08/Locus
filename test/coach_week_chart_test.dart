// A coach chart attached over 7 days: the weekday and date under every day,
// and a drag across it reads the day under the finger.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_chart_attachment.dart';
import 'package:openstrap_edge/ui2/screens/coach_figures.dart';
import 'package:openstrap_edge/ui2/scrub.dart';

void main() {
  String day(int i) {
    final d = DateTime(2026, 11, 30 + i); // Mon 30 Nov … Sun 6 Dec
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  CoachChartAttachment week() => CoachChartAttachment(
        metricId: 'hrv',
        title: 'Heart rate variability',
        unit: 'ms',
        from: day(0),
        to: day(6),
        daily: {for (var i = 0; i < 7; i++) day(i): 50.0 + i * 5},
        format: (v) => v.round().toString(),
      );

  test('a 7 day chart carries its week for the chat', () {
    final f = week().toFigure();
    final w = f['week'] as Map;
    expect(w['days'], hasLength(7));
    expect(w['avg_label'], '65');
  });

  testWidgets('seven day labels, scrub reads the day', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CoachFigure(spec: week().toFigure()),
        ),
      ),
    ));
    await t.pump();
    // The day names are painted on the canvas, so read what the chart was
    // given to paint: weekday over date for each of the seven days.
    final cols = t.widget<ScrubColumns>(find.byType(ScrubColumns));
    expect(cols.xLabels, [
      'Mon\n30', 'Tue\n1', 'Wed\n2', 'Thu\n3', 'Fri\n4', 'Sat\n5', 'Sun\n6', //
    ]);
    expect(find.text('AVG'), findsOneWidget);
    final box = t.getRect(find.byType(ScrubColumns));
    final g = await t.startGesture(Offset(box.left + box.width * .9, box.center.dy));
    await g.moveBy(const Offset(-40, 0));
    await t.pump();
    expect(find.textContaining(RegExp(r'(Mon|Tue|Wed|Thu|Fri|Sat|Sun), \d+ \w+', caseSensitive: false)),
        findsOneWidget);
    await g.up();
  });

  testWidgets('a coach-drawn daily bar chart shows the last seven days', (t) async {
    final days = [for (var i = -3; i < 7; i++) day(i)];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CoachFigure(spec: {
            'type': 'bar',
            'title': 'Strain',
            'x_labels': days,
            'values': [for (var i = 0; i < days.length; i++) 5.0 + i],
          }),
        ),
      ),
    ));
    await t.pump();
    final cols = t.widget<ScrubColumns>(find.byType(ScrubColumns));
    expect(cols.xLabels, hasLength(7));
    expect(cols.xLabels.first, 'Mon\n30');
  });

  testWidgets('with no average handed over, the header still reads it at rest',
      (t) async {
    final spec = week().toFigure();
    (spec['week'] as Map).remove('avg_label');
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: CoachFigure(spec: spec)),
      ),
    ));
    await t.pump();
    expect(find.text('AVG'), findsOneWidget);
    expect(find.text('65'), findsWidgets);
  });
}
