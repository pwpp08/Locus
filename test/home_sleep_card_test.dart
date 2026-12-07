import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/notify/sleep_notice.dart';

void main() {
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
