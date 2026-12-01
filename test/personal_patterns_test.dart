import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/personal_patterns.dart';
import 'package:openstrap_edge/data/day_label.dart';

void main() {
  const today = '2026-11-29'; // a Sunday
  String back(int n) => dayLabelOf(DateTime(2026, 11, 29 - n));

  test('weekday rhythm finds the best and worst day', () {
    // Twelve weeks: Mondays 55, Sundays 75, the rest 65.
    final s = <String, double>{
      for (var i = 0; i < 84; i++)
        back(i): switch (DateTime.parse(back(i)).weekday) {
          DateTime.monday => 55,
          DateTime.sunday => 75,
          _ => 65,
        },
    };
    final r = weekdayRhythm(PatternMetric.recovery, s, today)!;
    expect(r.best, DateTime.sunday);
    expect(r.worst, DateTime.monday);
    expect(r.byWeekday[0], 55);
  });

  test('a flat week names no best day, and too few days say nothing', () {
    final flat = {for (var i = 0; i < 84; i++) back(i): 64.0};
    expect(weekdayRhythm(PatternMetric.recovery, flat, today)!.best, isNull);
    final thin = {for (var i = 0; i < 6; i++) back(i): 64.0};
    expect(weekdayRhythm(PatternMetric.recovery, thin, today), isNull);
  });

  test('training times: the usual slot and the next mornings', () {
    int at(int d, int h) => DateTime(2026, 11, d, h).millisecondsSinceEpoch ~/ 1000;
    final starts = [
      for (final d in [2, 4, 6, 9]) at(d, 7),
      for (final d in [11, 13, 16, 18, 20]) at(d, 19),
    ];
    final rec = <String, double>{
      for (final d in [3, 5, 7, 10]) dayLabelOf(DateTime(2026, 11, d)): 70,
      for (final d in [12, 14, 17, 19, 21]) dayLabelOf(DateTime(2026, 11, d)): 60,
    };
    final t = trainingTimes(starts, rec)!;
    expect(t.usual, TrainSlot.evening);
    expect(t.counts[TrainSlot.morning], 4);
    expect(t.morningNext, 70);
    expect(t.eveningNext, 60);
  });

  test('this week against the usual', () {
    final s = {
      for (var i = 0; i < 7; i++) back(i): 50.0,
      for (var i = 7; i < 40; i++) back(i): 62.0,
    };
    final w = weekVsUsual(PatternMetric.recovery, s, today)!;
    expect(w.week, 50);
    expect(w.usual, 62);
  });
}
