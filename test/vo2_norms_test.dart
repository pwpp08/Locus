// The cardio fitness level places a VO2 max among people of the same age and
// sex from the published FRIEND treadmill table (compute/vo2_norms.dart).

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/vo2_norms.dart';

void main() {
  test('no band without an age, a sex and a figure', () {
    expect(vo2Level(age: null, sex: NormSex.male, vo2: 45), isNull);
    expect(vo2Level(age: 35, sex: null, vo2: 45), isNull);
    expect(vo2Level(age: 35, sex: NormSex.female, vo2: null), isNull);
    expect(vo2Level(age: 35, sex: NormSex.female, vo2: 0), isNull);
    expect(vo2Level(age: 15, sex: NormSex.female, vo2: 40), isNull);
  });

  test('the table\'s own points land on their percentile', () {
    // Men 30-39: 50th percentile 39.7, 80th 50.0, 20th 29.8.
    expect(vo2Level(age: 35, sex: NormSex.male, vo2: 39.7)!.percentile, 50);
    expect(vo2Level(age: 35, sex: NormSex.male, vo2: 50.0)!.percentile, 80);
    expect(vo2Level(age: 35, sex: NormSex.male, vo2: 29.8)!.percentile, 20);
  });

  test('bands follow the 20th, 40th, 60th and 80th percentiles', () {
    Vo2Band at(double v) =>
        vo2Level(age: 45, sex: NormSex.female, vo2: v)!.band;
    // Women 40-49: P20 19.7, P40 23.9, P60 27.7, P80 33.0.
    expect(at(18), Vo2Band.poor);
    expect(at(22), Vo2Band.fair);
    expect(at(25), Vo2Band.good);
    expect(at(30), Vo2Band.excellent);
    expect(at(40), Vo2Band.superior);
  });

  test('the same figure reads differently by age and sex', () {
    final young = vo2Level(age: 25, sex: NormSex.male, vo2: 40)!;
    final older = vo2Level(age: 65, sex: NormSex.male, vo2: 40)!;
    final woman = vo2Level(age: 25, sex: NormSex.female, vo2: 40)!;
    expect(young.percentile, lessThan(older.percentile));
    expect(woman.percentile, greaterThan(young.percentile));
    expect(older.band, Vo2Band.superior);
  });

  test('a band knows its own range, open at both ends', () {
    final low = vo2Level(age: 35, sex: NormSex.male, vo2: 20)!;
    expect(low.lo, isNull);
    expect(low.hi, 29.8);
    final top = vo2Level(age: 35, sex: NormSex.male, vo2: 60)!;
    expect(top.hi, isNull);
    expect(top.lo, 50.0);
    expect(top.topPercent, lessThanOrEqualTo(20));
    expect(top.edges.length, 6);
    expect(top.edges.first, lessThan(top.edges[1]));
  });

  test('ages outside the table use its first and last group', () {
    final a = vo2Level(age: 18, sex: NormSex.male, vo2: 46.5)!;
    expect(a.percentile, 50);
    final b = vo2Level(age: 95, sex: NormSex.male, vo2: 17.6)!;
    expect(b.percentile, 50);
  });
}
