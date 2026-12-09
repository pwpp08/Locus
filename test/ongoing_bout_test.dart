import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/ongoing_bout.dart';
import 'package:openstrap_edge/notify/notification_event.dart';
import 'package:openstrap_edge/notify/tap_router.dart';
import 'package:openstrap_edge/state/workout_controller.dart';

void main() {
  backfillTests();
  const now = 1000000;

  group('boutState', () {
    test('a bout ending at the edge of fresh data may still be going', () {
      // The rest between two sets: the detector ended the bout 3 minutes
      // ago, and the data stops there.
      expect(
          boutState(endSec: now - 180, dataEdgeSec: now - 10, nowSec: now),
          BoutState.ongoing);
    });

    test('ten calm minutes after the end settle it', () {
      expect(
          boutState(
              endSec: now - 700, dataEdgeSec: now - 10, nowSec: now),
          BoutState.settled);
    });

    test('an old edge that has not run past the bout says nothing yet', () {
      // Synced an hour ago, the bout ended just before: it may be over or not.
      expect(
          boutState(
              endSec: now - 3700, dataEdgeSec: now - 3600, nowSec: now),
          BoutState.settled,
          reason: 'over 45 minutes back is over whatever the edge says');
      expect(
          boutState(
              endSec: now - 1200, dataEdgeSec: now - 900, nowSec: now),
          BoutState.unknown);
    });

    test('a bout far behind the edge is settled', () {
      expect(
          boutState(
              endSec: now - 86400, dataEdgeSec: now - 5, nowSec: now),
          BoutState.settled);
    });
  });

  group('the in-progress prompt', () {
    test('rides the prompt class and carries its bout', () {
      final route = workoutOngoingRoute('workout:123');
      final e = NotificationEvent(
        dedupeKey: 'd:activity-live:workout:123',
        category: NotifCategory.reminders,
        title: 'Workout in progress?',
        body: '',
        date: 'd',
        route: route,
      );
      expect(classOf(e), NotifClass.prompt);
      expect(routeId(route), 'workout:123');
      expect(routePath(route), kRouteWorkoutOngoing);
      expect(resolveTapRoute(route).screen, route);
    });

    test('the Track it button arrives asking to start', () {
      final route = workoutOngoingRoute('workout:123', track: true);
      expect(Uri.parse(route).queryParameters['track'], '1');
    });
  });
}

/// A session that starts on a bout already under way.
void backfillTests() {
  group('a session started on a bout already under way', () {
    test('the seconds so far fill its zones, minutes and peak', () {
      final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
      final start = now.subtract(const Duration(minutes: 10));
      final w = LiveWorkoutState(startTime: start, targetKcal: 0);
      final t0 = start.millisecondsSinceEpoch ~/ 1000;
      // Six minutes at 120, a gap of two, then two minutes at 150.
      final samples = <(int, int)>[
        for (var i = 0; i < 360; i++) (t0 + i, 120),
        for (var i = 480; i < 600; i++) (t0 + i, 150),
      ];
      w.backfill(samples, now, (hr) => hr >= 140 ? 3 : 2);
      expect(w.zoneSeconds[2], 360);
      expect(w.zoneSeconds[3], 120);
      expect(w.maxHrSeen, greaterThanOrEqualTo(145));
      final minutes = w.perMinuteHrDense();
      expect(minutes.length, greaterThanOrEqualTo(8));
      expect(minutes[0], 120);
      expect(minutes[6], isNull, reason: 'a gap stays a gap');
      expect(minutes[8], 150);
    });
  });
}
