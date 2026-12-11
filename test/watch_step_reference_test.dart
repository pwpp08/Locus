// The phone's step count, corrected toward the user's other watch: one factor
// learned from the days both counted properly.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/step_calibration.dart';
import 'package:openstrap_edge/health/watch_step_reference.dart';

void main() {
  test('a phone that counts 1.1x the watch learns a factor under one', () {
    final p = estimatePhoneStepReference([
      for (var i = 0; i < 14; i++) (watch: 10000, phone: 11000),
    ]);
    expect(p.isCalibrated, isTrue);
    expect(p.deviceFamily, kPhoneStepRefFamily);
    // 14 days of 0.909 shrunk toward 1 by one pseudo-day.
    expect(p.factor, closeTo((14 * 10000 / 11000 + 1) / 15, 1e-9));
    expect(p.factor, lessThan(1));
  });

  test('under three good days nothing is learned', () {
    final p = estimatePhoneStepReference([
      (watch: 10000, phone: 11000),
      (watch: 9000, phone: 9900),
    ]);
    expect(p.isCalibrated, isFalse);
    expect(p.factor, 1);
  });

  test('a day one of them half-missed is left out', () {
    expect(stepRefDayAdmissible((watch: 10000, phone: 11000)), isTrue);
    expect(stepRefDayAdmissible((watch: 400, phone: 9000)), isFalse,
        reason: 'the watch was on the charger');
    expect(stepRefDayAdmissible((watch: 12000, phone: 3000)), isFalse,
        reason: 'the phone sat in a drawer');
  });

  test('a phone in a pocket against a wrist watch reaches the watch, and '
      'a day the watch ran flat does not drag it down', () {
    // The owner's hand count: the watch at 13,384, the phone at 10,321
    // (1.30), and two days the watch went flat by the afternoon.
    final p = estimatePhoneStepReference([
      for (var i = 0; i < 6; i++) (watch: 13384, phone: 10321),
      (watch: 6200, phone: 9800),
      (watch: 5900, phone: 10100),
    ]);
    expect(p.factor, greaterThan(1.25));
    expect(p.factor, lessThanOrEqualTo(kPhoneRefFactorMax));
  });

  test('the factor stays inside its band', () {
    final p = estimatePhoneStepReference([
      for (var i = 0; i < 60; i++) (watch: 6000, phone: 10000),
    ]);
    expect(p.factor, greaterThanOrEqualTo(kPhoneRefFactorMin));
  });
}
