import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/gestures/device_action.dart';
import 'package:openstrap_edge/gestures/gesture_dispatcher.dart';
import 'package:openstrap_edge/gestures/gesture_settings.dart';
import 'package:openstrap_edge/state/gesture_controller.dart';

void main() {
  late DateTime now;
  late DateTime Function() originalNow;

  setUp(() {
    now = DateTime(2026, 10, 5, 12);
    originalNow = GestureDispatcher.now;
    GestureDispatcher.now = () => now;
  });

  tearDown(() {
    GestureDispatcher.now = originalNow;
  });

  test('routes live events through one dispatcher bound to its settings', () {
    final settings = GestureSettings()..doubleTap = DeviceAction.markMoment;
    var momentCalls = 0;
    var workoutCalls = 0;
    var waterCalls = 0;
    final controller = GestureController(
      settings: settings,
      log: (_) {},
      onMarkMoment: () async {
        momentCalls++;
      },
      onWorkoutToggle: () async {
        workoutCalls++;
      },
      onLogWater: () async {
        waterCalls++;
      },
    );

    controller.onEvent(14, now.millisecondsSinceEpoch ~/ 1000, 'first');
    expect(momentCalls, 1);
    expect(workoutCalls, 0);
    expect(waterCalls, 0);

    controller.onEvent(14, now.millisecondsSinceEpoch ~/ 1000, 'duplicate');
    expect(momentCalls, 1);

    now = now.add(const Duration(seconds: 2));
    settings.doubleTap = DeviceAction.workoutToggle;
    controller.onEvent(14, now.millisecondsSinceEpoch ~/ 1000, 'second');
    expect(momentCalls, 1);
    expect(workoutCalls, 1);

    now = now.add(const Duration(seconds: 2));
    settings.doubleTap = DeviceAction.logWater;
    controller.onEvent(14, now.millisecondsSinceEpoch ~/ 1000, 'third');
    expect(waterCalls, 1);
  });

  test('a tap that is acted on is felt once; stale, debounced and unmapped '
      'taps are not', () async {
    final settings = GestureSettings()..doubleTap = DeviceAction.markMoment;
    var felt = 0;
    final controller = GestureController(
      settings: settings,
      log: (_) {},
      onMarkMoment: () async {},
      onWorkoutToggle: () async {},
      onLogWater: () async {},
      onFired: (ok) {
        expect(ok, isTrue);
        felt++;
      },
    );
    int ts() => now.millisecondsSinceEpoch ~/ 1000;

    controller.onEvent(14, ts(), 'tap');
    // The answer comes once the action has run.
    await Future<void>.delayed(Duration.zero);
    expect(felt, 1);
    controller.onEvent(14, ts(), 'the same tap again');
    expect(felt, 1, reason: 'debounced');
    now = now.add(const Duration(seconds: 3));
    controller.onEvent(14, ts() - 60, 'drained from flash');
    expect(felt, 1, reason: 'stale');
    settings.doubleTap = DeviceAction.none;
    controller.onEvent(14, ts(), 'mapped to nothing');
    await Future<void>.delayed(Duration.zero);
    expect(felt, 1, reason: 'nothing to confirm');
  });

  test('a failed action is answered as one, and the switch silences both',
      () async {
    final settings = GestureSettings()..doubleTap = DeviceAction.logWater;
    final answers = <bool>[];
    final controller = GestureController(
      settings: settings,
      log: (_) {},
      onMarkMoment: () async {},
      onWorkoutToggle: () async {},
      onLogWater: () async => throw StateError('no journal'),
      onFired: answers.add,
    );
    controller.onEvent(14, now.millisecondsSinceEpoch ~/ 1000, 'tap');
    await Future<void>.delayed(Duration.zero);
    expect(answers, [false]);

    settings.confirmBuzz = false;
    now = now.add(const Duration(seconds: 3));
    controller.onEvent(14, now.millisecondsSinceEpoch ~/ 1000, 'tap');
    await Future<void>.delayed(Duration.zero);
    expect(answers, [false], reason: 'buzz to confirm is off');
  });
}
