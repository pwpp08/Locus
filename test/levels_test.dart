import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/levels.dart';

void main() {
  test('thresholds and levelFor', () {
    expect(kLevelThresholds.length, 30);
    expect(levelFor(0), 1);
    expect(levelFor(3), 1);
    expect(levelFor(4), 2);
    expect(levelFor(43), 7);
    expect(levelFor(2999), 29);
    expect(levelFor(3000), 30);
    expect(levelFor(99999), 30);
    for (var l = 1; l <= 30; l++) {
      expect(levelFor(thresholdOf(l)), l);
    }
  });

  test('materials and stars', () {
    expect(materialOf(1), LevelMaterial.carbon);
    expect(materialOf(5), LevelMaterial.titanium);
    expect(materialOf(6), LevelMaterial.bronze);
    expect(materialOf(10), LevelMaterial.bronze);
    expect(materialOf(11), LevelMaterial.silver);
    expect(materialOf(20), LevelMaterial.gold);
    expect(materialOf(25), LevelMaterial.platinum);
    expect(materialOf(30), LevelMaterial.diamond);
    expect([1, 5, 6, 11, 16, 21, 26].map(starsOf), [0, 0, 1, 2, 3, 4, 5]);
  });

  test('progress', () {
    expect(levelProgress(0), 0);
    expect(levelProgress(2), .5);
    expect(levelProgress(43), closeTo(3 / 10, 1e-9));
    expect(levelProgress(5000), 1);
    expect(nextThreshold(43), 50);
    expect(nextThreshold(3000), isNull);
    const s = LevelStanding(43);
    expect(s.level, 7);
    expect(s.toNext, 7);
    expect(s.isTop, false);
  });
}
