// The Stress Monitor screen: what it reads out, what it says when it cannot,
// and that a finger on the chart moves the gauge.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/stress_monitor.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/clock_format.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart' show activityByName;
import 'package:openstrap_edge/ui2/screens/stress_monitor.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart' show shiftDay;
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

const today = '2026-05-22';

/// Fifteen believable days: calm mornings, a workout at five, a noisy
/// afternoon today, and a night either side.
class _Repo extends LocalRepository {
  final int days;
  _Repo({this.days = 15});

  int _ts(String day, int h, int m) {
    final d = DateTime.parse(day);
    return DateTime(d.year, d.month, d.day, h, m).millisecondsSinceEpoch ~/ 1000;
  }

  @override
  Future<Map<String, dynamic>> getDayTimeline(String date) async {
    final ago = DateTime.parse(today).difference(DateTime.parse(date)).inDays;
    if (ago < 0 || ago >= days) return const {};
    final hr = <Map<String, num>>[], hrv = <Map<String, num>>[], act = <Map<String, num>>[];
    final end = date == today ? 22 * 60 + 41 : 23 * 60;
    for (var m = 0; m <= end; m++) {
      final asleep = m < 6 * 60 + 30;
      final workout = m >= 17 * 60 && m < 18 * 60;
      final rough = date == today && m >= 13 * 60 && m < 14 * 60 + 30;
      final h = asleep ? 52 : workout ? 128 : rough ? 84 : 64 + (m % 7);
      final v = asleep ? 95 : workout ? 30 : rough ? 38 : 70 - (m % 5);
      final t = _ts(date, m ~/ 60, m % 60);
      hr.add({'t': t, 'v': h});
      hrv.add({'t': t, 'v': v});
      if (m % 5 == 0) act.add({'t': t, 'v': workout ? .6 : asleep ? 0 : .02});
    }
    return {
      'date': date,
      'hr': hr,
      'hrv': hrv,
      'activity': act,
      'sleep': [
        {'onset_ts': _ts(shiftDay(date, -1), 23, 0), 'wake_ts': _ts(date, 6, 30)},
      ],
    };
  }

  @override
  Future<List<Map<String, dynamic>>> getSessions(
          {int? from, int? to, bool includeDetected = true}) async =>
      [
        // One ride a day at five, for every day the window covers.
        for (var t = from!; t < to!; t += 86400)
          {
            'start_ts': t + 17 * 3600,
            'end_ts': t + 18 * 3600,
            'type': 'Cycling',
          },
      ];
}

Future<void> _show(WidgetTester t, LocalRepository repo) async {
  t.view.physicalSize = const Size(390 * 3, 2200 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(),
    home: StressMonitorScreen(source: StressSource(repo), today: today),
  ));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  testWidgets('the day is read out, scored, and compared with a typical one',
      (t) async {
    await _show(t, _Repo());
    expect(find.text('STRESS MONITOR'), findsOneWidget);
    expect(find.text('FRI, MAY 22'), findsOneWidget);
    // The last reading of the day is the evening, at rest: low.
    expect(find.text(formatClockMinute(22 * 60 + 41)), findsWidgets);
    expect(find.text('LOW'), findsWidgets);
    // Total day, then its two parts, as the reference lays them out.
    expect(find.text('TOTAL DAY'), findsOneWidget);
    expect(find.text('NON ACTIVITY'), findsOneWidget);
    expect(find.text('SLEEP'), findsOneWidget);
    expect(find.textContaining('VS. TYPICAL DAY'), findsNWidgets(3));
    expect(find.text('SEE TRENDS'), findsNWidgets(3));
    expect(t.takeException(), isNull);
  });

  testWidgets('a finger on the afternoon moves the gauge to that minute',
      (t) async {
    await _show(t, _Repo());
    final box = t.getRect(find.byType(ScrubLine));
    // The plot runs 00:00 to 22:41; 13:45 is 60.6 % of the way along it.
    const gutter = S.x10, right = S.x2;
    final x = box.left + gutter + (box.width - gutter - right) * (13 * 60 + 45) / (22 * 60 + 41);
    final g = await t.startGesture(Offset(x, box.center.dy));
    await t.pump();
    expect(find.text(formatClockMinute(13 * 60 + 45)), findsWidgets);
    await g.up();
    await t.pump();
    expect(find.text(formatClockMinute(22 * 60 + 41)), findsWidgets);
  });

  testWidgets('sleep and the workout are each marked by their own icon',
      (t) async {
    await _show(t, _Repo());
    // The night is the shaded stretch at the start of the day; the cycling
    // session is the one at five. Each has its icon over the middle of it.
    // (The Sleep card's own icon is the second moon.)
    expect(find.byIcon(LucideIcons.moon), findsNWidgets(2));
    expect(find.byIcon(ActIcons.cycling), findsOneWidget);
  });

  testWidgets('close marks are a number, and their own icons once zoomed in',
      (t) async {
    const d = StressMonitorData(
      day: today,
      scores: [],
      baseline: null,
      sleep: [(40, 490), (570, 580)],
      naps: {(570, 580)},
      sessions: [StressSession(585, 610, 'Walking')],
    );
    Future<void> show(int from, int to) => t.pumpWidget(MaterialApp(
          theme: buildTheme(),
          home: Center(
            child: SizedBox(
              width: 340,
              height: 200,
              child: StressMarks(d, from: from, to: to, gutter: S.x10),
            ),
          ),
        ));
    final walk = activityByName('Walking')!.icon;
    await show(0, 651);
    expect(find.byIcon(LucideIcons.moon), findsOneWidget);
    expect(t.widget<MarkCount>(find.byType(MarkCount)).count, 2);
    expect(find.byIcon(ActIcons.nap), findsNothing);

    await show(471, 651);
    expect(find.byType(MarkCount), findsNothing);
    // Each straight over the middle of its own stretch.
    final box = t.getRect(find.byType(StressMarks));
    for (final (icon, mid) in [(ActIcons.nap, 575), (walk, 597.5)]) {
      expect(
        t.getCenter(find.byIcon(icon)).dx,
        closeTo(
            box.left + S.x10 + (mid - 471) / 180 * (box.width - S.x10 - S.x2), .6),
      );
    }
  });

  testWidgets('two fingers zoom the day in and out again', (t) async {
    await _show(t, _Repo());
    final box = t.getRect(find.byType(ScrubLine));
    StressMarks marks() => t.widget(find.byType(StressMarks));
    final whole = marks().to;
    Future<void> pinch(double a, double b) async {
      final g1 = await t.startGesture(box.center - Offset(a, 0));
      final g2 = await t.startGesture(box.center + Offset(a, 0), pointer: 9);
      for (var i = 1; i <= 5; i++) {
        final x = a + (b - a) * i / 5;
        await g1.moveTo(box.center - Offset(x, 0));
        await g2.moveTo(box.center + Offset(x, 0));
        await t.pump();
      }
      await g1.up();
      await g2.up();
      await t.pump(const Duration(milliseconds: 500));
    }

    await pinch(20, 120);
    expect(marks().to - marks().from, lessThan(whole / 4));
    await pinch(120, 10);
    expect((marks().from, marks().to), (0, whole));
    expect(t.takeException(), isNull);
  });

  testWidgets('with too little history it says it is still calibrating',
      (t) async {
    await _show(t, _Repo(days: 2));
    expect(find.text('CALIBRATING'), findsOneWidget);
    expect(find.textContaining('more day'), findsOneWidget);
    expect(find.text('TOTAL DAY'), findsNothing);
    expect(find.text('--'), findsWidgets);
  });

  testWidgets('paging back a day loads that day', (t) async {
    await _show(t, _Repo());
    // The nav bar has its own back chevron; the pager's is the second.
    await t.tap(find.byIcon(LucideIcons.chevronLeft).last);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('THU, MAY 21'), findsOneWidget);
    expect(find.text('TOTAL DAY'), findsOneWidget);
    expect(dayLabelOf(DateTime(2026, 5, 21)), '2026-05-21');
  });

  test('the night is scored on the waking baseline, and Sleep stress too',
      () async {
    final src = StressSource(_Repo());
    final night = (await src.sleepStressOf(today))!;
    final d = await src.load(today);
    // The night began at 23:00 the evening before, an hour ahead of midnight:
    // the monitor draws the same readings Sleep stress counts.
    for (final m in [30, 200, 380]) {
      expect(d.scores[m], night.curve[night.curveLead + 60 + m], reason: '$m');
    }
    // Its first hour is on yesterday: shaded there.
    final y = await src.load(shiftDay(today, -1));
    expect(y.sleep.last, (23 * 60, 1440));
    final input = StressDayInput.fromTimeline(
        today, await _Repo().getDayTimeline(today));
    expect(d.scores, stressScores(input, d.baseline!));
    expect(d.minutes, stressMinutes(d.scores));
  });

  test('the 30-day axis squeezes the stress levels no day reaches', () {
    // A calm month: nothing above 1.4, so 1-2 is full and 2-3 squeezed.
    final calm = StressAxis.of([0.4, 1.4, 0.9]);
    expect(calm.weights, [1.0, 1.0, StressAxis.squeezed]);
    expect(calm.share, closeTo((2 + StressAxis.squeezed) / 3, 1e-9));
    // The axis still runs 0 to 3, and a used level keeps its full share.
    expect(calm.fraction(0), 0);
    expect(calm.fraction(3), closeTo(1, 1e-9));
    expect(calm.fraction(1), closeTo(1 / (2 + StressAxis.squeezed), 1e-9));
    // A stressful day uses every level: an even axis, full height.
    final hard = StressAxis.of([2.6]);
    expect(hard.weights, [1.0, 1.0, 1.0]);
    expect(hard.share, 1);
    expect(hard.fraction(1.5), closeTo(.5, 1e-9));
  });

  test('the trend axis tops out just above the tallest column', () {
    final calm = stressTrendAxis([0.4, 1.4, 0.9]);
    expect((calm.lo, calm.hi), (0.0, 1.5));
    expect(calm.ticks, [0.0, .5, 1.0, 1.5]);
    expect(stressTrendAxis([1.5]).hi, 1.5);
    expect(stressTrendAxis([1.6]).hi, 2.0);
    final high = stressTrendAxis([0.5, 2.2]);
    expect(high.hi, 3.0);
    expect(high.ticks, [0.0, 1.0, 2.0, 3.0]);
    expect(stressTrendAxis(const []).hi, 1.5);
  });

  testWidgets('the trend card switches between 7 and 30 days, on its first frame',
      (t) async {
    t.view.physicalSize = const Size(390 * 3, 2200 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final data = {
      for (var i = 0; i < 30; i++) shiftDay(today, -i): .4 + (i % 4) * .3,
    };
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: ListView(children: [
          StressTrendCard(day: today, today: today, data: data),
        ]),
      ),
    ));
    // No pump after the first frame: the card is already drawn, on a week.
    expect(find.text('7-DAY TREND'), findsOneWidget);
    expect(find.text('30-DAY TREND'), findsNothing);
    var cols = t.widget<ScrubColumns>(find.byType(ScrubColumns));
    expect(cols.values.length, 7);
    expect(cols.hi, 1.5);
    expect(cols.ticks, [0.0, .5, 1.0, 1.5]);
    // A week names its days, as Trend View does.
    expect(cols.xLabels.last, 'Fri\n22');

    await t.tap(find.text('30D'));
    await t.pump();
    expect(find.text('30-DAY TREND'), findsOneWidget);
    cols = t.widget<ScrubColumns>(find.byType(ScrubColumns));
    expect(cols.values.length, 30);

    await t.tap(find.text('7D'));
    await t.pump();
    expect(find.text('7-DAY TREND'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the parts split the day: non activity and sleep leave the '
      'workout and each other out', (t) async {
    final src = StressSource(_Repo());
    final d = await t.runAsync(() => src.load(today));
    expect(d, isNotNull);
    int total(({int low, int medium, int high}) m) => m.low + m.medium + m.high;
    // 00:00-06:30 is asleep, 17:00-18:00 a workout, the day ends 22:41.
    expect(total(d!.asleep), inInclusiveRange(380, 391));
    expect(total(d.nonActivity), lessThan(total(d.minutes) - total(d.asleep)));
    expect(total(d.nonActivity) + total(d.asleep), lessThan(total(d.minutes)));
    expect(d.typicalSleep, isNotNull);
    expect(d.typicalNonActivity, isNotNull);
    final sleepByDay = await t.runAsync(() =>
        src.minutesByDay([today, shiftDay(today, -1)], part: StressPart.sleep));
    expect(sleepByDay!.keys, contains(today));
  });
}
