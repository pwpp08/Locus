// The Sleep Planner adds nothing to the model: every number is read off the
// cross-day rollup's sleep coach, and the breakdown must add up to the need it
// explains.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/sleep_planner.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Map<String, dynamic> _insights({
  double needSec = 523 * 60,
  double bed = 21 * 60 + 4,
  double wake = 6 * 60 + 50,
  double? osdH = 8.5,
  int? strain = 12,
  int? nap = 20,
  int? habitBed,
  int? habitWake,
}) =>
    {
      'sleep_coach': {
        'need': {'value': {'need_sec': needSec}},
        'bedtime': {'value': {'bedtime_min_of_day': bed}},
        'wake': {'value': {'wake_min_of_day': wake}},
        'strain_bonus_min': strain,
        'nap_credit_min': nap,
        'habit_bed_min': habitBed,
        'habit_wake_min': habitWake,
      },
      'sleep_debt': {'value': {'osd_hours': osdH}},
    };

void main() {
  test('with no alarm, the wake time is the last three nights averaged', () {
    int ts(int h, int m, [int day = 20]) =>
        DateTime(2026, 12, day, h, m).millisecondsSinceEpoch ~/ 1000;
    final windows = [
      {'date': 'd', 'wake_ts': ts(6, 30)},
      {'date': 'c', 'wake_ts': null}, // a night with no sleep is skipped
      {'date': 'b', 'wake_ts': ts(7, 0)},
      {'date': 'a', 'wake_ts': ts(7, 30)},
      {'date': 'z', 'wake_ts': ts(11, 0)}, // a fourth night does not count
    ];
    final p = SleepPlan.of(_insights(habitWake: 410), windows: windows);
    expect(p.recentWakeMin, 7 * 60);
    expect(SleepPlan.averageRecentWakeMin(const []), isNull);
    // Either side of midnight averages to midnight, not to noon.
    expect(
        SleepPlan.averageRecentWakeMin([
          {'wake_ts': ts(23, 50, 19)},
          {'wake_ts': ts(0, 10)},
        ]),
        0);
  });

  test('the parts add up to the need', () {
    final p = SleepPlan.of(_insights());
    expect(p.needMin, 523);
    expect(p.baselineMin, 510);
    expect(p.baselineMin! + p.strainMin! + p.debtMin! - p.napMin!, p.needMin);
    expect(p.debtMin, 21);
  });

  test('time in bed spans midnight, and awake is in bed less sleep', () {
    final p = SleepPlan.of(_insights());
    expect(p.inBedMin, 586); // 21:04 → 06:50
    expect(p.awakeMin, 63);
    expect(p.usualWakeMin, 410);
  });

  test('bedtime is the chosen wake less time in bed, across midnight', () {
    final p = SleepPlan.of(_insights());
    expect(p.bedtimeFor(5 * 60 + 50), 20 * 60 + 4);
    expect(p.bedtimeFor(null), isNull);
  });

  test('your usual bedtime is the one you keep, not the optimal one', () {
    final p = SleepPlan.of(_insights(habitBed: 23 * 60 + 40, habitWake: 410));
    expect(p.usualBedMin, 23 * 60 + 40);
    expect(p.optimalBedMin, 21 * 60 + 4,
        reason: 'the optimal night still covers the whole need');
    // Fewer than three nights: no habit yet, and the optimal one stands in.
    expect(SleepPlan.of(_insights()).usualBedMin, 21 * 60 + 4);
  });

  test('the baseline is clamped the way the pipeline clamps it', () {
    expect(SleepPlan.of(_insights(osdH: 5.6)).baselineMin, 420);
    expect(SleepPlan.of(_insights(osdH: 11)).baselineMin, 570);
  });

  test('no coach: every part is absent, never zero', () {
    final p = SleepPlan.of(const {});
    expect(p.needMin, isNull);
    expect(p.debtMin, isNull);
    expect(p.awakeMin, isNull);
    expect(p.bedtimeFor(420), isNull);
  });

  test('an unmeasured strain or nap stays a dash', () {
    final p = SleepPlan.of(_insights(strain: null, nap: null));
    expect(p.strainMin, isNull);
    expect(p.napMin, isNull);
    expect(hMm(p.strainMin, sign: true), '--');
  });

  test('hMm formats like the planner', () {
    expect(hMm(523), '8:43');
    expect(hMm(0, sign: true), '+0:00');
    expect(hMm(-5, sign: true), '−0:05');
  });

  group('the optimal window on the night bar', () {
    // Bed 23:49, wake 06:55, drawn from x 50 to 350 on a bar 10..390 wide.
    double? at(int? t, {int? lead}) => nightBarX(t,
        bed: 23 * 60 + 49,
        wake: 6 * 60 + 55,
        xl: 50,
        xr: 350,
        min: 10,
        max: 390,
        lead: lead ?? 6 * 60);

    test('a bedtime far before bed sits left of the wake time, not wrapped', () {
      // A big need (after a hard day) asks for 13 h in bed: 17:25, which is
      // over six hours before the bed on the bar. It used to wrap round to
      // the right of the wake time and the window vanished, with a message
      // that said three nights were needed.
      final from = at(17 * 60 + 25, lead: 12 * 60), to = at(6 * 60 + 55);
      expect(from, 10, reason: 'off the left edge, held at it');
      expect(to! > from!, isTrue);
    });

    test('an ordinary optimal bedtime lands where it belongs', () {
      final from = at(23 * 60, lead: 12 * 60); // 49 min before bed
      expect(from, greaterThan(10));
      expect(from, lessThan(at(23 * 60 + 49)!));
    });

    test('no bed, no wake or no time puts nothing on the bar', () {
      expect(at(null), isNull);
      expect(
          nightBarX(600,
              bed: null, wake: 400, xl: 0, xr: 1, min: 0, max: 1),
          isNull);
    });
  });

  testWidgets('the recommendation sheet shows the breakdown', (t) async {
    final plan = SleepPlan.of(_insights());
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (c) => Scaffold(
          body: Center(
            child: TextButton(
                onPressed: () => showSleepRecommendation(c, plan),
                child: const Text('open')),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Your sleep recommendation'), findsOneWidget);
    expect(find.text('9:46'), findsOneWidget);
    expect(find.text('+1:03'), findsOneWidget);
    expect(find.text('−0:20'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
