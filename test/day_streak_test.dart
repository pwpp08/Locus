// The day streak: what counts as a worn day, what a gap does, the week row,
// the milestones and the stage of the message.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/day_streak.dart';

String _l(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// [days] ending [last], each worn [min] minutes; [skip] days-back left out.
Map<String, double> _run(DateTime last, int days,
    {double min = 900, Set<int> skip = const {}}) =>
    {
      for (var i = 0; i < days; i++)
        if (!skip.contains(i)) _l(last.subtract(Duration(days: i))): min,
    };

void main() {
  final wed = DateTime(2026, 7, 22, 15); // a Wednesday

  test('today worn enough counts and starts the run', () {
    final s = dayStreakFrom(_run(wed, 1), wed);
    expect(s.current, 1);
    expect(s.max, 1);
    expect(s.started, DateTime(2026, 7, 22));
  });

  test('today not yet worn enough does not break the run through yesterday', () {
    final s = dayStreakFrom({
      ..._run(wed.subtract(const Duration(days: 1)), 5),
      _l(wed): 40,
    }, wed);
    expect(s.current, 5);
    expect(s.started, DateTime(2026, 7, 17));
    expect(s.week[2], StreakDay.pending);
  });

  test('a missed day freezes the streak and holds the count', () {
    final m = _run(wed, 20, skip: {3});
    final s = dayStreakFrom(m, wed);
    // 16 worn, one missed, then 3 worn: still restoring.
    expect(s.frozen, isTrue);
    expect(s.current, 16);
    expect(s.restoreDays, 3);
    expect(s.max, 16);
    expect(s.started, DateTime(2026, 7, 3));
  });

  test('yesterday missed freezes the run; today open does not break it', () {
    final s = dayStreakFrom(_run(wed.subtract(const Duration(days: 2)), 9), wed);
    expect(s.frozen, isTrue);
    expect(s.current, 9);
    expect(s.restoreDays, 0);
    expect(s.max, 9);
    expect(s.started, DateTime(2026, 7, 12));
    expect(s.week[1], StreakDay.missed);
    expect(s.week[2], StreakDay.pending);
  });

  test('a pending today never counts as a miss', () {
    final s = dayStreakFrom({
      ..._run(wed.subtract(const Duration(days: 1)), 30),
      _l(wed): 10,
    }, wed);
    expect(s.frozen, isFalse);
    expect(s.current, 30);
  });

  test('wearing the band 7 days in a row after a miss restores the count', () {
    // 20 days worn, one missed, then 7 worn ending today.
    final m = {
      ..._run(wed.subtract(const Duration(days: 8)), 20),
      ..._run(wed, 7),
    };
    final s = dayStreakFrom(m, wed);
    expect(s.frozen, isFalse);
    expect(s.current, 27); // 20 held + 7 restoring days
    expect(s.max, 27);
    expect(s.started, DateTime(2026, 6, 25));
  });

  test('restore progress counts the worn days since the miss', () {
    for (final n in [0, 1, 4, 6]) {
      final m = {
        ..._run(wed.subtract(Duration(days: n < 1 ? 2 : n + 1)), 20),
        if (n > 0) ..._run(wed, n),
      };
      final s = dayStreakFrom(m, wed);
      expect(s.frozen, isTrue, reason: '$n days in');
      expect(s.current, 20);
      expect(s.restoreDays, n);
    }
  });

  test('a miss while restoring ends the streak', () {
    // 20 worn, miss, 3 worn, miss, 3 worn (ending today).
    final m = {
      ..._run(wed.subtract(const Duration(days: 8)), 20),
      ..._run(wed.subtract(const Duration(days: 4)), 3),
      ..._run(wed, 3),
    };
    final s = dayStreakFrom(m, wed);
    expect(s.frozen, isFalse);
    expect(s.current, 3); // a new run began after the loss
    expect(s.max, 20);
    expect(s.started, DateTime(2026, 7, 20));
  });

  test('two misses in a row end the streak', () {
    final m = _run(wed.subtract(const Duration(days: 3)), 25);
    final s = dayStreakFrom(m, wed);
    expect(s.frozen, isFalse);
    expect(s.current, 0);
    expect(s.started, isNull);
    expect(s.max, 25);
  });

  test('a restored streak can freeze again', () {
    // 10, miss, 7 restoring (=17), miss yesterday, today open.
    final m = {
      ..._run(wed.subtract(const Duration(days: 10)), 10),
      ..._run(wed.subtract(const Duration(days: 2)), 7),
    };
    final s = dayStreakFrom(m, wed);
    expect(s.frozen, isTrue);
    expect(s.current, 17);
    expect(s.max, 17);
  });

  test('total days worn counts every worn day on record', () {
    final m = _run(wed, 20, skip: {3, 9});
    expect(dayStreakFrom(m, wed).totalWorn, 18);
    expect(dayStreakFrom({_l(wed): kStreakWornMinutes - 1}, wed).totalWorn, 0);
    expect(DayStreak.empty.totalWorn, 0);
  });

  test('the week row marks a missed day while frozen', () {
    final s = dayStreakFrom({
      _l(DateTime(2026, 7, 20)): 800,
      _l(DateTime(2026, 7, 21)): 800,
      _l(DateTime(2026, 7, 22)): 0,
    }, DateTime(2026, 7, 23, 9));
    expect(s.frozen, isTrue);
    expect(s.week.take(4), [
      StreakDay.worn,
      StreakDay.worn,
      StreakDay.missed,
      StreakDay.pending,
    ]);
  });

  test('a day under the wear floor does not count', () {
    final s = dayStreakFrom({_l(wed): kStreakWornMinutes - 1}, wed);
    expect(s.current, 0);
    expect(dayStreakFrom({_l(wed): kStreakWornMinutes}, wed).current, 1);
  });

  test('the week row runs Monday to Sunday', () {
    final s = dayStreakFrom({
      _l(DateTime(2026, 7, 20)): 0,
      _l(DateTime(2026, 7, 21)): 800,
      _l(wed): 800,
    }, wed);
    expect(s.week, [
      StreakDay.missed,
      StreakDay.worn,
      StreakDay.worn,
      StreakDay.future,
      StreakDay.future,
      StreakDay.future,
      StreakDay.future,
    ]);
  });

  test('on a Sunday the whole week is behind', () {
    final sun = DateTime(2026, 7, 26, 9);
    final s = dayStreakFrom(_run(sun, 3), sun);
    expect(s.week.last, StreakDay.worn);
    expect(s.week.first, StreakDay.missed);
    expect(s.week.contains(StreakDay.future), isFalse);
  });

  test('milestones: 5 ... 365, every 100 to 1000, every 1000 after', () {
    expect([for (final d in [0, 4, 5, 9, 10, 24, 25, 49, 50, 99, 100, 364, 365])
      milestoneReached(d)], [0, 0, 5, 5, 10, 10, 25, 25, 50, 50, 100, 250, 365]);
    expect([for (final d in [0, 5, 42, 100, 250, 365, 400, 450, 999])
      milestoneAfter(d)], [5, 10, 50, 150, 365, 400, 500, 500, 1000]);
    // Past a thousand the steps are a thousand wide.
    expect([for (final d in [1000, 1999, 2000, 3000])
      milestoneReached(d)], [1000, 1000, 2000, 3000]);
    expect([for (final d in [1000, 2500, 3000])
      milestoneAfter(d)], [2000, 3000, 4000]);
  });

  test('progress runs from the last milestone to the next', () {
    final s = dayStreakFrom(_run(wed, 42), wed);
    expect(s.milestone, 25);
    expect(s.nextMilestone, 50);
    expect(s.daysToNext, 8);
    expect(s.progress, closeTo(17 / 25, 1e-9));
    final one = dayStreakFrom(_run(wed, 1), wed);
    expect(one.daysToNext, 4);
    expect(one.progress, closeTo(.2, 1e-9));
  });

  test('every stage has its own words', () {
    final seen = <String>{};
    for (final d in [0, 1, 5, 7, 25, 50, 100, 1000]) {
      final m = streakMessageOf(streakStageOf(d));
      expect(m.title, isNotEmpty);
      expect(m.body, isNotEmpty);
      seen.add(m.title);
    }
    expect(seen.length, 8);
    expect(streakStageOf(4), StreakStage.started);
    expect(streakStageOf(6), StreakStage.fewDays);
    expect(streakStageOf(24), StreakStage.week);
    expect(streakStageOf(99), StreakStage.fifty);
  });
}
