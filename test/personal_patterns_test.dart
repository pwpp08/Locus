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

  group('the fun ones', () {
    Map<String, double> series(double Function(int i) f, [int n = 84]) =>
        {for (var i = 0; i < n; i++) back(i): f(i)};

    test('recovery after hard days against easy ones', () {
      // Strain alternates hard (16) and easy (6); the next morning's recovery
      // is 50 after hard and 80 after easy.
      final strain = series((i) => i.isEven ? 16 : 6);
      final rec = series((i) => back(i + 1) == back(i + 1) && (i + 1).isEven ? 50 : 80);
      final g = recoveryAfterStrain(strain, rec, today)!;
      expect(g.a, 50);
      expect(g.b, 80);
      expect(g.na, greaterThanOrEqualTo(kGroupMinDays));
    });

    test('too few of either kind of day says nothing', () {
      final strain = series((i) => 8); // never hard
      expect(recoveryAfterStrain(strain, series((i) => 60), today), isNull);
      expect(sleepWeekdayVsWeekend(series((i) => 420, 3), today), isNull);
    });

    test('weekday and weekend sleep split on the day the night ended', () {
      final sleep = series((i) =>
          DateTime.parse(back(i)).weekday >= 6 ? 480 : 420);
      final g = sleepWeekdayVsWeekend(sleep, today)!;
      expect((g.a, g.b), (420, 480));
    });

    test('recovery by the night before it', () {
      final sleep = series((i) => i.isEven ? 450 : 360);
      final rec = series((i) => i.isEven ? 75 : 45);
      final g = recoveryBySleep(sleep, rec, today)!;
      expect((g.a, g.b), (75, 45));
    });

    test('the strain mix counts days by band and waits for two weeks', () {
      expect(strainMix(series((i) => 12, 10), today), isNull);
      final m = strainMix(series((i) => [5.0, 12.0, 16.0, 19.0][i % 4], 40), today)!;
      expect(m, [10, 10, 10, 10]);
    });

    test('twelve weekly means, oldest first, a thin week left out', () {
      final w = weeklyMeans(series((i) => i < 7 ? 70 : 50), today)!;
      expect(w.length, kPatternWeeks);
      expect(w.last, 70);
      expect(w.first, 50);
      expect(weeklyMeans(series((i) => 60, 10), today), isNull);
    });
  });
}
