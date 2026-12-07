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

  test('a missed day resets the streak; the longest run is kept', () {
    final m = _run(wed, 20, skip: {3});
    final s = dayStreakFrom(m, wed);
    expect(s.current, 3);
    expect(s.max, 16);
    expect(s.started, DateTime(2026, 7, 20));
  });

  test('a gap of yesterday and today leaves nothing', () {
    final s = dayStreakFrom(_run(wed.subtract(const Duration(days: 2)), 9), wed);
    expect(s.current, 0);
    expect(s.started, isNull);
    expect(s.max, 9);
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

  test('milestones: 5, 10, 25, 50, 100, 150, 200, 250, 365, then every 100', () {
    expect([for (final d in [0, 4, 5, 9, 10, 24, 25, 49, 50, 99, 100, 364, 365])
      milestoneReached(d)], [0, 0, 5, 5, 10, 10, 25, 25, 50, 50, 100, 250, 365]);
    expect([for (final d in [0, 5, 42, 100, 250, 365, 400, 450])
      milestoneAfter(d)], [5, 10, 50, 150, 365, 400, 500, 500]);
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
    for (final d in [0, 1, 5, 7, 25, 50, 100]) {
      final m = streakMessageOf(streakStageOf(d));
      expect(m.title, isNotEmpty);
      expect(m.body, isNotEmpty);
      seen.add(m.title);
    }
    expect(seen.length, 7);
    expect(streakStageOf(4), StreakStage.started);
    expect(streakStageOf(6), StreakStage.fewDays);
    expect(streakStageOf(24), StreakStage.week);
    expect(streakStageOf(99), StreakStage.fifty);
  });
}
