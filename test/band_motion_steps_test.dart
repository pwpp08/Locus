// The band's own step estimate: minutes that look like walking in its 1 Hz
// motion, times the cadence the day's counted minutes ran at. Abstains rather
// than guesses.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/band_motion_steps.dart';

const _t0 = 1800000000 - 1800000000 % 86400;

BandMotionMinute _m(int i, double amp) =>
    (startSec: _t0 + i * 60, samples: 60, dynAmp: amp);

void main() {
  test('learns walking and cadence from counted minutes and counts the '
      'walks the phone missed', () {
    final minutes = [
      for (var i = 0; i < 120; i++) _m(i, .01), // sitting
      for (var i = 120; i < 140; i++) _m(i, .08), // walk, phone counted
      for (var i = 140; i < 200; i++) _m(i, .01),
      for (var i = 200; i < 230; i++) _m(i, .08), // walk, phone on a desk
    ];
    final spans = [
      [_t0 + 120 * 60, _t0 + 140 * 60, 20 * 110],
    ];
    final e = bandMotionStepEstimate(minutes, spans);
    expect(e['cadence_spm'], 110);
    expect(e['walking_min'], 50);
    expect(e['value'], 50 * 110);
    expect(e['calibration_min'], 20);
    expect(e['method'], kBandMotionStepsMethod);
  });

  test('too little counted walking: abstains with the reason', () {
    final e = bandMotionStepEstimate([
      for (var i = 0; i < 60; i++) _m(i, i < 5 ? .08 : .01),
    ], [
      [_t0, _t0 + 5 * 60, 500],
    ]);
    expect(e['value'], isNull);
    expect(e['reason'], 'too_little_counted_walking');
  });

  test('motion that does not separate walking from sitting: abstains', () {
    final e = bandMotionStepEstimate([
      for (var i = 0; i < 60; i++) _m(i, .02),
    ], [
      [_t0, _t0 + 20 * 60, 2000],
    ]);
    expect(e['value'], isNull);
    expect(e['reason'], 'walking_not_separable');
  });

  test('a minute with too few samples is not read', () {
    final e = bandMotionStepEstimate([
      for (var i = 0; i < 60; i++)
        (startSec: _t0 + i * 60, samples: 10, dynAmp: .08),
    ], const []);
    expect(e['value'], isNull);
    expect(e['reason'], 'no_band_motion');
  });
}
