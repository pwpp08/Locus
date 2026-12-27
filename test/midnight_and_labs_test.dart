// Midnight keeps last night on the dials; a tiny strain still draws; the labs
// list's A to Z is not the status order.

import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/data/lab_catalogue.dart';
import 'package:openstrap_edge/data/lab_status.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/hormonal/labs.dart';
import 'package:openstrap_edge/ui2/screens/home/home_data.dart';
import 'package:openstrap_edge/ui2/screens/home/home_dials.dart';

void main() {
  group('midnight', () {
    const today = HomeData(strain: Metric(value: 0.2));
    const yesterday = HomeData(
      readiness: Metric(value: 71),
      sleepMin: Metric(value: 452),
      sleepPerformance: Metric(value: 88),
      rhr: Metric(value: 52),
      strain: Metric(value: 14.3),
      steps: Metric(value: 12000),
    );

    test('an empty morning carries last night until noon', () {
      expect(HomeData.carriesLastNight(today, DateTime(2026, 12, 12, 0, 5)),
          isTrue);
      expect(HomeData.carriesLastNight(today, DateTime(2026, 12, 12, 11, 59)),
          isTrue);
      expect(HomeData.carriesLastNight(today, DateTime(2026, 12, 12, 12)),
          isFalse);
    });

    test('a scored night, or one being scored, is never covered', () {
      final at = DateTime(2026, 12, 12, 7);
      expect(
          HomeData.carriesLastNight(
              const HomeData(sleepMin: Metric(value: 400)), at),
          isFalse);
      expect(
          HomeData.carriesLastNight(
              const HomeData(readiness: Metric(value: 60)), at),
          isFalse);
      expect(
          HomeData.carriesLastNight(
              const HomeData(recoveryState: 'night_in_progress'), at),
          isFalse);
    });

    test('sleep and recovery come from last night; strain stays today', () {
      final d = today.withLastNight(yesterday, '2026-12-11');
      expect(d.lastNight, '2026-12-11');
      expect(d.readiness.value, 71);
      expect(d.sleepMin.value, 452);
      expect(d.sleepPerformance.value, 88);
      expect(d.rhr.value, 52);
      expect(d.strain.value, 0.2);
      expect(d.steps.value, isNull);
    });

    test("today's own resting heart rate wins", () {
      const t = HomeData(rhr: Metric(value: 49));
      expect(t.withLastNight(yesterday, '2026-12-11').rhr.value, 49);
    });
  });

  group('strain arc', () {
    test('nothing for zero, a visible sliver for a tiny strain', () {
      expect(strainArc(0), 0);
      expect(strainArc(0.2), greaterThanOrEqualTo(.035));
      expect(strainArc(10.5), closeTo(.5, 1e-9));
      expect(strainArc(21), 1);
    });

    test('strainBand hides target unless today has its own scored recovery',
        () {
      const target = {'value': 12.6, 'low': 10.5, 'high': 14.7};
      expect(
        strainBand(const HomeData(strainTarget: target)),
        isNull,
        reason: 'missing readiness must not draw a stale target band',
      );
      expect(
        strainBand(const HomeData(
          readiness: Metric(value: 72),
          recoveryState: 'night_in_progress',
          strainTarget: target,
        )),
        isNull,
      );
      expect(
        strainBand(const HomeData(
          readiness: Metric(value: 72),
          lastNight: '2026-12-11',
          strainTarget: target,
        )),
        isNull,
      );
      expect(
        strainBand(const HomeData(
          readiness: Metric(value: 72),
          heldOverNight: '2026-12-11',
          strainTarget: target,
        )),
        isNull,
      );
      final band = strainBand(const HomeData(
        readiness: Metric(value: 72),
        strainTarget: target,
      ));
      expect(band, isNotNull);
      expect(band!.band.$1, closeTo(0.5, 1e-9));
      expect(band.band.$2, closeTo(0.7, 1e-9));
      expect(band.optimal, closeTo(0.6, 1e-9));
    });
  });

  group('labs A to Z', () {
    final markers = [...kLabMarkers]
      ..sort((a, b) => a.label.compareTo(b.label));
    LabStatus none(LabMarker _) => LabStatus.noData;

    test('groups by first letter, unlike the status order', () {
      final az = labGroups(markers, LabSort.az,
          searching: false, statusOf: none);
      final byStatus = labGroups(markers, LabSort.status,
          searching: false, statusOf: none);
      expect(byStatus.map((g) => g.$1), ['No Data Available']);
      expect(az.length, greaterThan(1));
      for (final (letter, list) in az) {
        expect(letter.length, 1);
        expect(list.every((m) => m.label.toUpperCase().startsWith(letter)),
            isTrue);
      }
      expect(az.expand((g) => g.$2).length, markers.length);
    });

    test('a search is one Results list', () {
      final g = labGroups(markers.take(3).toList(), LabSort.az,
          searching: true, statusOf: none);
      expect(g.single.$1, 'Results');
    });
  });
}
