import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/body_clock.dart';
import 'package:openstrap_edge/compute/travel_plan.dart';
import 'package:openstrap_edge/state/travel_store.dart';
import 'package:openstrap_edge/ui2/screens/travel_plan_screen.dart';

import 'support/fonts.dart';

// Midnight UTC, 2026-12-01.
const _day0 = 1795996800;

/// [n] nights from 23:00 to 07:00 at [offsetMin], ending on day [first]..
List<TravelNight> _nights(int first, int n,
    {int offsetMin = 60, double eff = 90}) => [
      for (var i = 0; i < n; i++)
        TravelNight(
          _day0 + (first + i) * 86400 - 3600 - offsetMin * 60,
          _day0 + (first + i) * 86400 + 7 * 3600 - offsetMin * 60,
          efficiency: eff + (i % 3) - 1,
        ),
    ];

void main() {
  test('the clock entrains: CBTmin lands in the late night on 23–07 sleep', () {
    var s = ClockState.midnight16L8D;
    double lux(int sec) {
      final h = (sec ~/ 3600) % 24;
      return (h >= 23 || h < 7) ? 0 : 250;
    }

    final lows = <int>[];
    s = runClock(s, _day0, _day0 + 21 * 86400, lux, cbtMins: lows);
    final last = lows.where((t) => t > _day0 + 14 * 86400).toList();
    expect(last, isNotEmpty);
    for (final t in last) {
      final h = (t % 86400) / 3600;
      // About two to four hours before waking.
      expect(h, inInclusiveRange(2.0, 6.0));
    }
  });

  test('which way the clock goes', () {
    expect(travelShift(60, 540), (ShiftWay.earlier, 480)); // Budapest→Tokyo
    expect(travelShift(60, -300), (ShiftWay.later, 360)); // Budapest→New York
    expect(travelShift(60, 660), (ShiftWay.later, 840)); // 10 h east: go west
  });

  test('a trip east plans earlier nights and light after the low', () {
    // Home UTC+1, flying to UTC+4 on day 16, landing the same evening.
    final usual = _nights(0, 14);
    final plan = buildTravelPlan(
      usual: usual,
      since: const [],
      ticks: const {},
      homeOffsetMin: 60,
      destOffsetMin: 240,
      departSec: _day0 + 16 * 86400 + 8 * 3600,
      arriveSec: _day0 + 16 * 86400 + 14 * 3600,
    )!;
    expect(plan.way, ShiftWay.earlier);
    expect(plan.shiftMin, 180);
    expect(plan.days, isNotEmpty);
    expect(plan.days.length, lessThanOrEqualTo(kTravelMaxDays));
    // Before the flight the bed moves earlier at home.
    final home = plan.days.where((d) => d.beforeFlight).toList();
    expect(home, isNotEmpty);
    final first = home.first;
    final bedClock = ((first.bedSec ~/ 60) + 60) % 1440;
    expect(bedClock, 22 * 60); // 23:00 less an hour
    // The light to seek falls after the low, the dimness before it.
    for (final d in plan.days) {
      if (d.seek != null && d.cbtMinSec != null) {
        expect(d.seek!.fromSec, greaterThanOrEqualTo(d.cbtMinSec!));
      }
      if (d.avoid != null && d.cbtMinSec != null) {
        expect(d.avoid!.toSec, lessThanOrEqualTo(d.cbtMinSec!));
      }
      expect(d.caffeineCutSec, d.bedSec - 6 * 3600);
    }
  });

  test('too few nights: no plan', () {
    expect(
        buildTravelPlan(
          usual: _nights(0, 5),
          since: const [],
          ticks: const {},
          homeOffsetMin: 60,
          destOffsetMin: 240,
          departSec: _day0 + 10 * 86400,
          arriveSec: _day0 + 10 * 86400 + 6 * 3600,
        ),
        isNull);
  });

  test('adapted after two good nights at the destination', () {
    final usual = _nights(0, 14);
    final arrive = _day0 + 16 * 86400 + 14 * 3600;
    final plan = buildTravelPlan(
      usual: usual,
      since: const [],
      ticks: const {},
      homeOffsetMin: 60,
      destOffsetMin: 240,
      departSec: arrive - 6 * 3600,
      arriveSec: arrive,
    )!;
    // Two nights 23–07 in UTC+4 after landing.
    final there = _nights(17, 2, offsetMin: 240, eff: 93);
    expect(adaptedOn(plan, there, arrive, 240), isNotNull);
    // One short night breaks the run.
    final short = [
      there.first,
      TravelNight(there.last.onsetSec + 3 * 3600, there.last.wakeSec,
          efficiency: 90),
    ];
    expect(adaptedOn(plan, short, arrive, 240), isNull);
  });

  test('adherence: on time with both tasks is 100, two hours off is 25', () {
    const day = TravelDay(
      label: 'x',
      wakeSec: 100000,
      bedSec: 160000,
      cbtMinSec: null,
      seek: TimeWindow(100000, 110000),
      avoid: TimeWindow(120000, 130000),
      caffeineCutSec: 0,
      lastMealSec: 0,
      flying: false,
      beforeFlight: false,
    );
    const ticks = TravelTicks(sought: true, avoided: true);
    expect(travelAdherence(day, null, const TravelNight(70000, 100000), ticks),
        100);
    expect(
        travelAdherence(day, null, const TravelNight(77200, 107200),
            const TravelTicks(sought: true, avoided: true)),
        25);
    expect(travelAdherence(day, null, null, ticks), isNull);
  });

  group('the page', () {
    setUpAll(loadAppFonts);
    for (final scale in [1.0, 3.1]) {
      testWidgets('draws a day without overflow at ${scale}x and ticks', (t) async {
        await t.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final dep = _day0 + 16 * 86400 + 9 * 3600, arr = dep + 11 * 3600;
        final plan = buildTravelPlan(
          usual: _nights(0, 14),
          since: const [],
          ticks: const {},
          homeOffsetMin: 60,
          destOffsetMin: 540,
          departSec: dep,
          arriveSec: arr,
        );
        final ticked = <String>[];
        await t.pumpWidget(MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
                size: const Size(390, 844),
                textScaler: TextScaler.linear(scale)),
            child: TravelPlanView(
              trip: Trip(
                zone: 'Asia/Tokyo',
                place: 'Tokyo',
                homeOffsetMin: 60,
                destOffsetMin: 540,
                departSec: dep,
                arriveSec: arr,
                protectFrom: '2026-12-14',
                protectTo: '2026-12-26',
              ),
              plan: plan,
              adapted: '2026-12-21',
              nowSec: arr + 2 * 86400,
              onTick: (d, {sought, avoided}) => ticked.add('$sought $avoided'),
              onFinish: () {},
              onCancel: () {},
            ),
          ),
        ));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Tokyo'), findsOneWidget);
        await t.scrollUntilVisible(find.text('GET BRIGHT LIGHT'), 200,
            scrollable: find.byType(Scrollable).first);
        await t.ensureVisible(find.text('GET BRIGHT LIGHT'));
        await t.pumpAndSettle();
        await t.tap(find.text('GET BRIGHT LIGHT'));
        expect(ticked, ['true null']);
      });
    }
  });
}
