// A night-shift day: an early sleep and a main sleep after the morning. The
// energy line must run from midnight, not from the main sleep's onset.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/energy_reserve.dart';

void main() {
  final midnight = DateTime(2026, 12, 7).millisecondsSinceEpoch ~/ 1000;
  int at(int h, [int m = 0]) => midnight + h * 3600 + m * 60;
  List<(int, double)> hrFrom(int from, int to, double bpm) =>
      [for (var t = from; t < to; t += 60) (t, bpm)];

  EnergyReserve nightShiftToday() => energyReserve(
        hr: hrFrom(midnight, at(24), 62),
        onsetTs: at(9, 30),
        wakeTs: at(15, 8),
        recovery: 60,
        restingHr: 55,
        maxHr: 190,
        midnight: midnight,
        naps: [(at(3), at(5, 30))],
        onsetLevel: 40,
      )!;

  test('the line starts at midnight, with the early sleep charging', () {
    // Yesterday's run to today's onset (yesterday woke 20:00 the day before).
    final yday = energyReserve(
      hr: hrFrom(midnight - 4 * 3600, at(24), 62),
      onsetTs: midnight - 12 * 3600,
      wakeTs: midnight - 4 * 3600,
      recovery: 60,
      restingHr: 55,
      maxHr: 190,
      midnight: midnight - 86400,
      naps: [(at(3), at(5, 30))],
      until: at(9, 30),
      countFrom: midnight,
    )!;
    final today = nightShiftToday();
    expect(today.points.first.$1, at(9, 30), reason: 'the bug: starts at onset');

    final all = carryEnergyFromMidnight(today, yday, midnight);
    expect(all.points.first.$1, lessThan(midnight + 400));
    expect(all.points.first.$1, greaterThanOrEqualTo(midnight));
    expect(all.points.first.$1, lessThan(all.points.last.$1));
    // Sorted, and nothing doubled where the two runs meet.
    for (var i = 1; i < all.points.length; i++) {
      expect(all.points[i].$1, greaterThan(all.points[i - 1].$1));
    }
    // The nap put charge back inside 03:00-05:30.
    double levelAt(int t) =>
        all.points.firstWhere((p) => p.$1 >= t).$2;
    expect(levelAt(at(5, 30)), greaterThan(levelAt(at(3))));
    // Today counts the morning's minutes once.
    expect(all.charged, greaterThanOrEqualTo(today.charged));
    expect(all.drained, greaterThanOrEqualTo(today.drained));
    expect(all.level, today.level);
  });

  test('yesterday counts only from midnight, not its own day', () {
    final yday = energyReserve(
      hr: hrFrom(midnight - 4 * 3600, at(24), 62),
      onsetTs: midnight - 12 * 3600,
      wakeTs: midnight - 4 * 3600,
      recovery: 60,
      restingHr: 55,
      maxHr: 190,
      midnight: midnight - 86400,
      until: at(9, 30),
      countFrom: midnight,
    )!;
    // 9.5 h awake at a calm pulse: well under what a night's 60+ would add.
    expect(yday.charged, lessThan(30));
  });

  test('a normal night starting before midnight is unchanged', () {
    final today = energyReserve(
      hr: hrFrom(at(6), at(12), 62),
      onsetTs: midnight - 2 * 3600,
      wakeTs: at(6),
      recovery: 70,
      restingHr: 55,
      maxHr: 190,
      midnight: midnight,
      onsetLevel: 30,
    )!;
    final yday = energyReserve(
      hr: hrFrom(midnight - 14 * 3600, midnight - 2 * 3600, 62),
      onsetTs: midnight - 22 * 3600,
      wakeTs: midnight - 16 * 3600,
      recovery: 60,
      restingHr: 55,
      maxHr: 190,
      midnight: midnight - 86400,
      until: midnight - 2 * 3600,
      countFrom: midnight,
    )!;
    final all = carryEnergyFromMidnight(today, yday, midnight);
    expect(all.points, today.points);
    expect(all.charged, today.charged);
    expect(all.drained, today.drained);
  });
}
