// Home dashboard tiles draw each metric its own way (the user, 2026-12-03),
// Locus Age reads "<18.0" under the floor, its blob is round at a slow pace,
// and VO₂ max has no week chart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/whoop_age.dart';
import 'package:openstrap_edge/ui2/screens/locus_age.dart';
import 'package:openstrap_edge/ui2/screens/tile_art.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  const ids = [
    'time_in_bed', 'hvn_hours', 'recovery', 'sleep_perf', 'strain', 'hrv',
    'resting_hr', 'resp_rate', 'steps', 'zones_13', 'day_stress', 'calories',
  ];

  for (final id in ids) {
    testWidgets('$id draws its week without a hole or an error', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Center(
          child: SizedBox(
            width: 90,
            height: 48,
            child: DashTileArt(
              id: id,
              week: const [5, null, 7, 6, 8, null, 9],
              color: C.dialStrain,
            ),
          ),
        ),
      ));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a week with one day, or none, draws nothing and never throws',
      (t) async {
    for (final week in <List<double?>>[
      const [null, null, null, null, null, null, 4],
      const [null, null, null, null, null, null, null],
    ]) {
      for (final id in ids) {
        await t.pumpWidget(MaterialApp(
          theme: buildTheme(),
          home: SizedBox(
              width: 90, height: 48, child: DashTileArt(id: id, week: week, color: C.dialStrain)),
        ));
        expect(t.takeException(), isNull, reason: id);
      }
    }
  });

  test('under the floor Locus Age reads <18.0', () {
    expect(locusAgeText(17.2), '<18.0');
    expect(locusAgeText(30.84), '30.8');
  });

  test('the blob is green under the floor, teal a year younger, amber older',
      () {
    final under = locusTones(const WhoopAgeResult(whoopAge: 16.5, age: 25, pace: .4));
    expect(under.$1, AC.greenTop);
    final year = locusTones(const WhoopAgeResult(whoopAge: 29.8, age: 30.8, pace: 1.7));
    expect(year.$1, AC.blobEvenTop);
    final older = locusTones(const WhoopAgeResult(whoopAge: 41.3, age: 33.8, pace: .5));
    expect(older.$1, AC.blobOldTop);
  });

  test('a slow pace is a round edge, a fast one is lumpy', () {
    double rough(double pace) =>
        locusRoughness(WhoopAgeResult(whoopAge: 30, age: 30, pace: pace));
    expect(rough(.4), 0);
    expect(rough(1.0), inExclusiveRange(0, rough(1.7)));
    expect(rough(2.5), greaterThan(rough(1.7)));
  });
}
