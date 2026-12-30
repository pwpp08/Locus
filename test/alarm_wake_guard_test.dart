import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/alarm_shake.dart';
import 'package:openstrap_edge/state/alarm_wake_guard.dart';

void main() {
  group('WakeMathProblem challenges', () {
    test('generates deterministic positive-answer challenges', () {
      final items = generateWakeChallenges(count: 3, random: math.Random(42));
      expect(items, hasLength(3));
      for (final p in items) {
        expect(p.answer, greaterThan(0));
        expect(p.prompt, contains('= ?'));
      }
    });
  });

  group('AlarmMovementMonitor', () {
    test('stays false when samples stay near rest', () {
      final mon = AlarmMovementMonitor(requiredActiveSamples: 100, requiredSteps: 20);
      mon.reset(initialSteps: 100);
      mon.addAccelMags(List.filled(500, 1.0));
      mon.updateSteps(105);
      expect(mon.hasProperMovement, isFalse);
      expect(mon.stepDelta, 5);
    });

    test('triggers when sustained active IMU movement occurs', () {
      final mon = AlarmMovementMonitor(requiredActiveSamples: 50, requiredSteps: 20);
      mon.reset();
      // Seed rest at 1.0 g, then feed sustained motion.
      mon.addAccelMags(List.filled(50, 1.0));
      mon.addAccelMags(List.filled(60, 1.45));
      expect(mon.hasProperMovement, isTrue);
      expect(mon.progress, 1.0);
    });

    test('triggers when step delta reaches threshold without IMU frames', () {
      final mon = AlarmMovementMonitor(requiredActiveSamples: 500, requiredSteps: 20);
      mon.reset(initialSteps: 200);
      mon.updateSteps(225);
      expect(mon.hadImuData, isFalse);
      expect(mon.hasProperMovement, isTrue);
      expect(mon.summary(revibrated: false), contains('+25 steps'));
    });
  });

  group('AlarmShakeDetector hard mode', () {
    test('requires more jolts in hard mode than standard mode', () {
      final std = AlarmShakeDetector();
      final hard = AlarmShakeDetector()..setHardMode(true);
      // Warm up both detectors at 1.0 g.
      for (var t = 0; t < 2500; t += 100) {
        std.add(List.filled(10, 1.0), t);
        hard.add(List.filled(10, 1.0), t);
      }
      // Feed 4 strong jolts spaced 200 ms apart.
      var stdFired = false;
      var hardFired = false;
      for (var j = 0; j < 4; j++) {
        final t = 3000 + j * 200;
        stdFired = stdFired || std.add([2.4, 1.0, 1.0], t);
        hardFired = hardFired || hard.add([2.4, 1.0, 1.0], t);
      }
      expect(stdFired, isTrue);
      expect(hardFired, isFalse);
    });
  });
}
