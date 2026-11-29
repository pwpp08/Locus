// The body clock as a macroscopic oscillator: Hannay, Booth & Forger (2019),
// "Macroscopic Models for Human Circadian Rhythms", J Biol Rhythms 34(6),
// the single-population model with its light process. An amplitude R, a
// phase Psi and the photoreceptors' used-up fraction n, driven by light in
// lux, time in hours. The core body temperature minimum (CBTmin) is where
// Psi passes pi; dim-light melatonin onset sits 7 h before it.
//
// Parameters are the published fit, as the open reference implementation
// (Arcascope `circadian`, class Hannay19) carries them.
//
// Pure and isolate-safe: no clock, no I/O.

import 'dart:math' as math;

/// One state of the clock.
class ClockState {
  final double r, psi, n;
  const ClockState(this.r, this.psi, this.n);

  /// Entrained to lights on 08:00–24:00, at local midnight (the reference
  /// implementation's default).
  static const midnight16L8D = ClockState(0.82041911, 1.71383697, 0.52318122);
}

/// The published single-population parameters.
class _P {
  static const tau = 23.84;
  static const k = 0.06358;
  static const gamma = 0.024;
  static const beta1 = -0.09318;
  static const a1 = 0.3855;
  static const a2 = 0.1977;
  static const betaL1 = -0.0026;
  static const betaL2 = -0.957756;
  static const sigma = 0.0400692;
  static const g = 33.75;
  static const alpha0 = 0.05;
  static const delta = 0.0075;
  static const p = 1.5;
  static const i0 = 9325.0;
}

/// Hours from CBTmin back to dim-light melatonin onset.
const double kCbtToDlmoH = 7.0;

/// The model's derivative at [s] under [lux].
List<double> _derv(double r, double psi, double n, double lux) {
  final lp = math.pow(lux, _P.p).toDouble();
  final alpha = _P.alpha0 * lp / (lp + _P.i0);
  final bhat = _P.g * (1 - n) * alpha;
  final r4 = math.pow(r, 4).toDouble(), r8 = r4 * r4;
  final lightAmp = _P.a1 * .5 * bhat * (1 - r4) * math.cos(psi + _P.betaL1) +
      _P.a2 * .5 * bhat * r * (1 - r8) * math.cos(2 * psi + _P.betaL2);
  final lightPhase = _P.sigma * bhat -
      _P.a1 * bhat * .5 * (r * r * r + 1 / r) * math.sin(psi + _P.betaL1) -
      _P.a2 * bhat * .5 * (1 + r8) * math.sin(2 * psi + _P.betaL2);
  return [
    -_P.gamma * r + _P.k * math.cos(_P.beta1) / 2 * r * (1 - r4) + lightAmp,
    2 * math.pi / _P.tau + _P.k / 2 * math.sin(_P.beta1) * (1 + r4) + lightPhase,
    60 * (alpha * (1 - n) - _P.delta * n),
  ];
}

/// One RK4 step of [dtH] hours under constant [lux].
ClockState stepClock(ClockState s, double lux, double dtH) {
  List<double> f(double r, double psi, double n) => _derv(r, psi, n, lux);
  final k1 = f(s.r, s.psi, s.n);
  final k2 = f(s.r + dtH / 2 * k1[0], s.psi + dtH / 2 * k1[1], s.n + dtH / 2 * k1[2]);
  final k3 = f(s.r + dtH / 2 * k2[0], s.psi + dtH / 2 * k2[1], s.n + dtH / 2 * k2[2]);
  final k4 = f(s.r + dtH * k3[0], s.psi + dtH * k3[1], s.n + dtH * k3[2]);
  double mix(int i) => dtH / 6 * (k1[i] + 2 * k2[i] + 2 * k3[i] + k4[i]);
  return ClockState(s.r + mix(0), s.psi + mix(1), s.n + mix(2));
}

/// The model's step: six minutes, as the reference integrates.
const int kClockStepSec = 360;

/// Runs the clock from [state] at [fromSec] to [toSec] (epoch seconds) under
/// [lux] (lux at an epoch second), and records every CBTmin passed into
/// [cbtMins] (epoch seconds, interpolated within the step).
ClockState runClock(
  ClockState state,
  int fromSec,
  int toSec,
  double Function(int sec) lux, {
  List<int>? cbtMins,
}) {
  var s = state;
  for (var t = fromSec; t < toSec; t += kClockStepSec) {
    final step = math.min(kClockStepSec, toSec - t);
    final next = stepClock(s, lux(t), step / 3600);
    if (cbtMins != null) {
      // Psi runs upward; a CBTmin is each pass of pi (mod 2 pi).
      final a = _turnsPastPi(s.psi), b = _turnsPastPi(next.psi);
      if (b > a) {
        final target = math.pi + 2 * math.pi * b;
        final f = ((target - s.psi) / (next.psi - s.psi)).clamp(0.0, 1.0);
        cbtMins.add(t + (f * step).round());
      }
    }
    s = next;
  }
  return s;
}

int _turnsPastPi(double psi) => ((psi - math.pi) / (2 * math.pi)).floor();

/// The next CBTmin after [fromSec] if the lights stayed at [lux] (dark by
/// default): where the night's low falls as things stand. Null if none
/// within [withinH] hours.
int? nextCbtMin(ClockState s, int fromSec,
    {double lux = 0, int withinH = 30}) {
  final found = <int>[];
  runClock(s, fromSec, fromSec + withinH * 3600, (_) => lux, cbtMins: found);
  return found.isEmpty ? null : found.first;
}
