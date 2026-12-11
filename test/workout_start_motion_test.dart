import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/activity_classifier.dart';

/// A day around a run: quiet at [restHr] with a still wrist, then a warm-up
/// from [warmFrom] (moving, heart at [warmHr]), then the bout the detector
/// caught from [boutFrom] (moving, heart at [boutHr]) to [boutTo].
({
  List<int> ts,
  List<int> hr,
  List<double> ax,
  List<double> ay,
  List<double> az,
})
_day({
  required int warmFrom,
  required int boutFrom,
  required int boutTo,
  int restHr = 62,
  int warmHr = 105,
  int boutHr = 150,
  bool wristStill = false,
  int? gapFrom,
  int? gapTo,
}) {
  final ts = <int>[], hr = <int>[];
  final ax = <double>[], ay = <double>[], az = <double>[];
  final rnd = math.Random(7);
  for (var t = boutFrom - 40 * 60; t < boutTo + 10 * 60; t++) {
    if (gapFrom != null && t >= gapFrom && t < gapTo!) continue;
    ts.add(t);
    final moving = !wristStill && t >= warmFrom && t < boutTo;
    hr.add(
      t >= boutFrom && t < boutTo
          ? boutHr
          : t >= warmFrom && t < boutFrom
          ? warmHr
          : restHr,
    );
    // A still wrist barely turns; a moving one swings every second.
    final amp = moving ? .4 : .01;
    ax.add(amp * math.sin(t * 1.7) + rnd.nextDouble() * .005);
    ay.add(amp * math.cos(t * 1.3));
    az.add(1 - amp * .5 * math.sin(t * .9));
  }
  return (ts: ts, hr: hr, ax: ax, ay: ay, az: az);
}

int _run(
  dynamic d,
  int start,
  int end, {
  List<List<int>> excluded = const [],
}) => extendStartByMotion(
  tsSec: d.ts,
  hr: d.hr,
  ax: d.ax,
  ay: d.ay,
  az: d.az,
  startSec: start,
  endSec: end,
  excluded: excluded,
);

void main() {
  const bout = 100000;
  const end = bout + 40 * 60;

  test('a warm-up the heart-rate edge missed moves the start back', () {
    final d = _day(warmFrom: bout - 9 * 60, boutFrom: bout, boutTo: end);
    final start = _run(d, bout, end);
    expect(start, lessThanOrEqualTo(bout - 8 * 60));
    expect(start, greaterThanOrEqualTo(bout - 10 * 60));
  });

  test('never further back than fifteen minutes', () {
    // Warming up for 15½ minutes: the search stops at fifteen.
    final d = _day(warmFrom: bout - 15 * 60 - 30, boutFrom: bout, boutTo: end);
    expect(_run(d, bout, end), bout - kStartLookbackSec);
  });

  test('no warm-up: the start stays', () {
    final d = _day(warmFrom: bout, boutFrom: bout, boutTo: end);
    expect(_run(d, bout, end), bout);
  });

  test('a still wrist (a ride) cannot say, so the start stays', () {
    final d = _day(
      warmFrom: bout - 9 * 60,
      boutFrom: bout,
      boutTo: end,
      wristStill: true,
    );
    expect(_run(d, bout, end), bout);
  });

  test('moving with the heart still at rest is not the workout', () {
    final d = _day(
      warmFrom: bout - 9 * 60,
      boutFrom: bout,
      boutTo: end,
      warmHr: 64,
    );
    expect(_run(d, bout, end), bout);
  });

  test('never into a span kept apart', () {
    final d = _day(warmFrom: bout - 9 * 60, boutFrom: bout, boutTo: end);
    final start = _run(
      d,
      bout,
      end,
      excluded: [
        [bout - 20 * 60, bout - 4 * 60],
      ],
    );
    expect(start, bout - 4 * 60);
  });

  test('a hole in the data ends the search there', () {
    final d = _day(
      warmFrom: bout - 12 * 60,
      boutFrom: bout,
      boutTo: end,
      gapFrom: bout - 6 * 60,
      gapTo: bout - 3 * 60,
    );
    final start = _run(d, bout, end);
    expect(start, greaterThanOrEqualTo(bout - 3 * 60));
  });
}
