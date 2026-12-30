// alarm_wake_guard.dart — harder alarm dismissal & 5-minute post-alarm
// movement verification (pure, isolate-safe).

import 'dart:math' as math;

/// Wait this long after an alarm fires or is dismissed before checking whether
/// the wearer has actually gotten up and moved.
const Duration kAlarmRecheckDelay = Duration(minutes: 5);

/// Maximum number of automatic re-vibrate cycles before giving up.
const int kAlarmMaxRechecks = 3;

/// Fractional acceleration magnitude deviation from learned rest that counts
/// as real body movement (well above breathing, band buzz, or stillness).
const double kWakeMovementDeltaG = 0.22;

/// Number of active samples needed inside the 5-minute window to prove real
/// wake movement (~15 seconds of movement at 100 Hz).
const int kWakeMovementActiveSamples = 1500;

/// Minimum step increase inside the 5-minute window that proves the wearer got
/// up, even if the IMU stream was unavailable.
const int kWakeMovementMinSteps = 20;

/// Number of arithmetic problems required by the hard dismiss challenge.
const int kWakeChallengeCount = 3;

/// Duration the user must hold the final confirmation button after solving the
/// challenge.
const Duration kWakeHoldDuration = Duration(milliseconds: 1500);

/// One arithmetic challenge for hard alarm dismissal.
class WakeMathProblem {
  final int a;
  final int b;
  final bool subtract;

  const WakeMathProblem({
    required this.a,
    required this.b,
    required this.subtract,
  });

  int get answer => subtract ? a - b : a + b;
  String get prompt => subtract ? '$a − $b = ?' : '$a + $b = ?';
}

/// Generates [count] two-digit addition/subtraction problems with positive answers.
List<WakeMathProblem> generateWakeChallenges({
  int count = kWakeChallengeCount,
  math.Random? random,
}) {
  final rng = random ?? math.Random();
  return List.generate(count, (_) {
    final subtract = rng.nextBool();
    if (subtract) {
      final b = 12 + rng.nextInt(38); // 12..49
      final a = b + 11 + rng.nextInt(45); // always > b + 10
      return WakeMathProblem(a: a, b: b, subtract: true);
    } else {
      final a = 14 + rng.nextInt(46); // 14..59
      final b = 13 + rng.nextInt(37); // 13..49
      return WakeMathProblem(a: a, b: b, subtract: false);
    }
  });
}

/// Tracks post-alarm movement from 100 Hz IMU samples and optional step counts
/// to decide whether to re-vibrate the band after [kAlarmRecheckDelay].
class AlarmMovementMonitor {
  final int requiredActiveSamples;
  final int requiredSteps;
  final double deltaThresholdG;

  static const double _restAlpha = 0.002;

  double? _rest;
  int _totalSamples = 0;
  int _activeSamples = 0;
  int? _startSteps;
  int _latestSteps = 0;
  double _peakDelta = 0;

  AlarmMovementMonitor({
    this.requiredActiveSamples = kWakeMovementActiveSamples,
    this.requiredSteps = kWakeMovementMinSteps,
    this.deltaThresholdG = kWakeMovementDeltaG,
  });

  int get totalSamples => _totalSamples;
  int get activeSamples => _activeSamples;
  double get peakDelta => _peakDelta;
  bool get hadImuData => _totalSamples > 0;

  int get stepDelta =>
      _startSteps == null ? 0 : math.max(0, _latestSteps - _startSteps!);

  /// 0.0 .. 1.0 progress toward proven wake movement.
  double get progress {
    final imuFrac = requiredActiveSamples <= 0
        ? 0.0
        : (_activeSamples / requiredActiveSamples).clamp(0.0, 1.0);
    final stepFrac =
        requiredSteps <= 0 ? 0.0 : (stepDelta / requiredSteps).clamp(0.0, 1.0);
    return math.max(imuFrac, stepFrac);
  }

  /// True once the wearer has demonstrated sustained movement or walked enough
  /// steps since the alarm.
  bool get hasProperMovement =>
      _activeSamples >= requiredActiveSamples || stepDelta >= requiredSteps;

  void reset({int? initialSteps}) {
    _rest = null;
    _totalSamples = 0;
    _activeSamples = 0;
    _startSteps = initialSteps;
    _latestSteps = initialSteps ?? 0;
    _peakDelta = 0;
  }

  /// Updates the observed cumulative step count.
  void updateSteps(int? totalSteps) {
    if (totalSteps == null || totalSteps < 0) return;
    _startSteps ??= totalSteps;
    _latestSteps = totalSteps;
  }

  /// Feeds a batch of acceleration magnitudes (g) from the live IMU stream.
  void addAccelMags(List<double> mags) {
    if (mags.isEmpty) return;
    if (_rest == null) {
      final sorted = [...mags]..sort();
      _rest = sorted[sorted.length ~/ 2].clamp(0.25, 4.0);
    }
    for (final m in mags) {
      if (!m.isFinite || m <= 0) continue;
      final rest = _rest!;
      final delta = (m - rest).abs() / rest;
      if (delta > _peakDelta) _peakDelta = delta;
      _rest = rest + (m - rest) * _restAlpha;
      _totalSamples++;
      if (delta >= deltaThresholdG) {
        _activeSamples++;
      }
    }
  }

  /// Human-readable one-line summary for alarm diagnostics.
  String summary({required bool revibrated}) {
    final pct = (progress * 100).round();
    final parts = <String>[
      if (hadImuData) 'motion $pct% (${(_activeSamples / 100).toStringAsFixed(1)}s)' else 'no IMU frames',
      if (_startSteps != null) '+$stepDelta steps',
      revibrated ? 're-vibrated' : 'awake confirmed',
    ];
    return parts.join(' · ');
  }
}
