import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/notify/sleep_notice.dart';
import 'package:openstrap_edge/ui2/screens/home/home_dials.dart';

void main() {
  test('sleep card shows while the night is in progress', () {
    expect(
        showSleepCard(recoveryState: 'night_in_progress', endedToday: false),
        isTrue);
    expect(showSleepCard(recoveryState: 'night_in_progress', endedToday: true),
        isTrue);
  });

  test('sleep card goes once a wake is detected', () {
    expect(showSleepCard(recoveryState: 'provisional', endedToday: false),
        isFalse);
  });

  test('no card for a settled or unknown night', () {
    expect(showSleepCard(recoveryState: 'final', endedToday: false), isFalse);
    expect(showSleepCard(recoveryState: null, endedToday: true), isFalse);
  });

  test('sleep notification follows the night', () {
    expect(
        sleepInProgress(
            recoveryState: 'night_in_progress',
            handStarted: false,
            endedToday: false),
        isTrue);
    expect(
        sleepInProgress(
            recoveryState: 'provisional',
            handStarted: false,
            endedToday: false),
        isFalse);
    expect(
        sleepInProgress(
            recoveryState: 'night_in_progress',
            handStarted: true,
            endedToday: true),
        isFalse);
  });
}
