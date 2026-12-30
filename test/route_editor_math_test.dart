import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/route_editor.dart';
import 'package:openstrap_edge/ui2/activity/tiles.dart';

void main() {
  group('RouteFrame project/unproject', () {
    test('round-trips coordinates accurately', () {
      final frame = routeFrame(
        loLat: 47.48,
        hiLat: 47.52,
        loLng: 19.01,
        hiLng: 19.07,
        width: 800,
        height: 600,
        scale: 2,
      )!;
      const orig = (47.4979, 19.0402);
      final px = frame.project(orig.$1, orig.$2);
      final back = frame.unproject(px);
      expect(back.$1, closeTo(orig.$1, 1e-5));
      expect(back.$2, closeTo(orig.$2, 1e-5));
    });
  });

  group('Manual route builders', () {
    test('buildManualRoutePoints spaces timestamps inside session window and keeps GPS fields null', () {
      final pts = buildManualRoutePoints(
        const [
          (47.4979, 19.0402),
          (47.5010, 19.0450),
          (47.5040, 19.0500),
        ],
        startSec: 1000,
        endSec: 1600,
      );
      expect(pts, hasLength(3));
      expect(pts.first.tsMs, 1000 * 1000);
      expect(pts[1].tsMs, 1300 * 1000);
      expect(pts.last.tsMs, 1600 * 1000);
      for (final p in pts) {
        expect(p.alt, isNull);
        expect(p.accuracy, isNull);
        expect(p.speed, isNull);
      }
      expect(
        polylineDistanceMeters(const [
          (47.4979, 19.0402),
          (47.5010, 19.0450),
        ]),
        greaterThan(400),
      );
    });

    test('canActivityHaveRoute identifies GPS-trackable activities', () {
      final run = activityByName('Running')!;
      final hike = activityByName('Hiking')!;
      final walk = activityByName('Walking')!;
      final bike = activityByName('Cycling')!;
      final lift = activityByName('Weightlifting')!;
      expect(canActivityHaveRoute(run), isTrue);
      expect(canActivityHaveRoute(hike), isTrue);
      expect(canActivityHaveRoute(walk), isTrue);
      expect(canActivityHaveRoute(bike), isTrue);
      expect(canActivityHaveRoute(lift), isFalse);
      // Sanity check Icons imported cleanly.
      expect(const SizedBox.shrink(), isA<Widget>());
    });
  });
}
