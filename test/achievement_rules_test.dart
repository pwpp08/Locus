import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/whoop_age.dart';
import 'package:openstrap_edge/ui2/profile/achievement_rules.dart';

void main() {
  test('milestone ladder starts at the unlock count, then steps by 50', () {
    expect(milestoneLadder(1).take(8), [1, 5, 10, 25, 50, 100, 150, 200]);
    expect(milestoneLadder(5).take(4), [5, 10, 25, 50]);
  });

  test('stars come with the metals', () {
    expect(starsFor(99), 0);
    expect(starsFor(100), 2);
    expect(starsFor(250), 3);
    expect(starsFor(500), 4);
    expect(starsFor(1000), 5);
  });

  test('a run counts once per full stretch, and a gap breaks it', () {
    final days = {
      for (var d = 1; d <= 15; d++) '2026-03-${d.toString().padLeft(2, '0')}': 95.0,
    }..remove('2026-03-08');
    // 1–7 is one run; 9–15 is another.
    expect(runsOf(days, (v) => v >= 90, 7), ['2026-03-07', '2026-03-15']);
    days['2026-03-10'] = 50;
    expect(runsOf(days, (v) => v >= 90, 7), ['2026-03-07']);
  });

  test('a run of 14 days earns two', () {
    final days = {
      for (var d = 1; d <= 14; d++) '2026-03-${d.toString().padLeft(2, '0')}': 95.0,
    };
    expect(runsOf(days, (v) => v >= 90, 7).length, 2);
  });

  test('an achievement counts its days and finds the next milestone', () {
    final def = kAchievements.firstWhere((d) => !d.years && d.unlockAt == 1);
    final a = Achievement(def, List.filled(27, '2026-01-01'));
    expect(a.count, 27);
    expect(a.unlocked, isTrue);
    expect(a.last, 25);
    expect(a.next, 50);
    expect(Achievement(def, const []).unlocked, isFalse);
  });

  test('years read with a true minus and one decimal', () {
    expect(yearsText(-1.14), '−1.1');
    expect(yearsText(.3), '+0.3');
    expect(yearsText(-1.14, signed: false), '1.1');
  });

  test('every achievement has its own id and name', () {
    final ids = kAchievements.map((d) => d.id).toSet();
    final names = kAchievements.map((d) => d.name).toSet();
    expect(ids.length, kAchievements.length);
    expect(names.length, kAchievements.length);
  });

  test('Lean Machine unlocks at or above target lean mass and stays locked below',
      () {
    Achievement leanFor(double? pct) {
      final age = whoopAge(
        today: '2026-11-07',
        age: 30,
        sex: 'm',
        recovery: {
          for (var i = 0; i < 30; i++)
            '2026-10-${(1 + i).toString().padLeft(2, '0')}': 70.0,
        },
        leanMassPct: pct,
      );
      return achievementsOf(AchievementInputs(age: age))
          .firstWhere((a) => a.def.id == 'hs_lean_mass');
    }

    expect(leanFor(null).unlocked, isFalse);
    expect(leanFor(75).unlocked, isFalse);
    final atTarget = leanFor(80);
    expect(atTarget.unlocked, isTrue);
    expect(atTarget.value, 80);
    expect(leanFor(84).unlocked, isTrue);
  });
}
