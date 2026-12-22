import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/workout_alerts.dart';

void main() {
  test('the strain target buzzes once, when reached', () {
    final a = WorkoutAlerts(strainGoal: 10);
    expect(a.onTick(elapsedSec: 60, strain: 9.9), isNull);
    expect(a.onTick(elapsedSec: 61, strain: 10), WorkoutBuzz.strainGoal);
    expect(a.onTick(elapsedSec: 62, strain: 11), isNull);
  });

  test('no strain, no buzz', () {
    final a = WorkoutAlerts(strainGoal: 10);
    expect(a.onTick(elapsedSec: 600), isNull);
  });

  test('a countdown warns a minute before and buzzes at the end', () {
    final a = WorkoutAlerts(timerSec: 15 * 60);
    expect(a.onTick(elapsedSec: 14 * 60 - 1), isNull);
    expect(a.onTick(elapsedSec: 14 * 60), WorkoutBuzz.timerWarning);
    expect(a.onTick(elapsedSec: 14 * 60 + 1), isNull);
    expect(a.onTick(elapsedSec: 15 * 60), WorkoutBuzz.timerDone);
    expect(a.onTick(elapsedSec: 15 * 60 + 1), isNull);
  });

  test('a short countdown has no warning', () {
    final a = WorkoutAlerts(timerSec: 120);
    expect(a.onTick(elapsedSec: 60), isNull);
    expect(a.onTick(elapsedSec: 120), WorkoutBuzz.timerDone);
  });

  test('a resumed session does not buzz again for what passed', () {
    final a = WorkoutAlerts(
      strainGoal: 8,
      timerSec: 600,
      resumed: true,
      elapsedSec: 700,
      strain: 9,
    );
    expect(a.onTick(elapsedSec: 701, strain: 9.5), isNull);
  });

  test('a countdown only applies to the activity it was set for', () {
    expect(WorkoutAlerts.timerFor('sauna|15', 'sauna'), 900);
    expect(WorkoutAlerts.timerFor('sauna|15', 'running'), isNull);
    expect(WorkoutAlerts.timerFor('', 'sauna'), isNull);
    expect(WorkoutAlerts.timerFor('sauna|0', 'sauna'), isNull);
  });

  test('the distance target buzzes once, when the route reaches it', () {
    final a = WorkoutAlerts(distanceGoalKm: 5);
    expect(a.onTick(elapsedSec: 60, distanceKm: 4.9), isNull);
    expect(a.onTick(elapsedSec: 61, distanceKm: 5.0), WorkoutBuzz.distanceGoal);
    expect(a.onTick(elapsedSec: 62, distanceKm: 5.2), isNull);
  });

  test('the time-in-zones target buzzes once its minutes are in', () {
    final a = WorkoutAlerts(zoneGoalSec: 600, zoneGoalZone: 3);
    expect(a.onTick(elapsedSec: 900, zoneSec: 599), isNull);
    expect(a.onTick(elapsedSec: 901, zoneSec: 600), WorkoutBuzz.zoneGoal);
    expect(a.onTick(elapsedSec: 902, zoneSec: 601), isNull);
    expect(WorkoutAlerts.zoneGoalOf('3|20'), (3, 1200));
    expect(WorkoutAlerts.zoneGoalOf(''), isNull);
    expect(WorkoutAlerts.zoneGoalOf('6|20'), isNull);
  });

  test('half way buzzes once for time and distance, only when asked', () {
    final off = WorkoutAlerts(timerSec: 1800, distanceGoalKm: 5);
    expect(off.onTick(elapsedSec: 900, distanceKm: 2.5), isNull);

    final a = WorkoutAlerts(
      timerSec: 1800, distanceGoalKm: 5, timerHalf: true, distanceHalf: true);
    expect(a.onTick(elapsedSec: 899, distanceKm: 2.49), isNull);
    // Both at once: one a tick, neither lost.
    expect(a.onTick(elapsedSec: 900, distanceKm: 2.5), WorkoutBuzz.timerHalf);
    expect(a.onTick(elapsedSec: 901, distanceKm: 2.5), WorkoutBuzz.distanceHalf);
    expect(a.onTick(elapsedSec: 902, distanceKm: 2.6), isNull);
    expect(a.onTick(elapsedSec: 903, distanceKm: 5), WorkoutBuzz.distanceGoal);

    final back = WorkoutAlerts(
      timerSec: 1800, distanceGoalKm: 5, timerHalf: true, distanceHalf: true,
      resumed: true, elapsedSec: 1000, distanceKm: 3);
    expect(back.onTick(elapsedSec: 1001, distanceKm: 3), isNull);
  });
}
