// R2 wiring regressions — the numbers the screens were reading wrong.
//
// Each group below pins one bug that shipped, so the fix cannot quietly come
// undone:
//
//  · the cross-day rollup was served VERBATIM, with no version and no date, so
//    every readiness driver, the sleep coach and the body clock could be weeks
//    old under an older algorithm with nothing on screen to say so;
//  · chart points lost their timestamps, so "Today" and "N days ago" were
//    counted off the ARRAY INDEX and a sync gap read as continuous;
//  · the sleep trend captioned itself "vs your need" while subtracting the
//    28-day average;
//  · "days with a derived record in the last month" counted every derived day
//    since install, so anyone past their first month read "30 of 30".

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_analytics/onehz.dart' as ana;
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

/// Local noon of `today - back`, the stamp `getChart` puts on a stored point.
int _noon(int back) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - back, 12).millisecondsSinceEpoch ~/
      1000;
}

String _day(int back) {
  final n = DateTime.now();
  return dayLabelOf(DateTime(n.year, n.month, n.day - back));
}

class _FakeRepo extends LocalRepository {
  final Map<String, dynamic> insights;
  final List<String> days;
  final Map<String, dynamic> today;

  /// day id -> the `daytime_hrv` block `getDayHeart` serves for it.
  final Map<String, Map<String, dynamic>> daytimeHrv;

  /// day id -> the night `getDaySleepV2` serves for it.
  final Map<String, Map<String, dynamic>> nights;

  _FakeRepo(
      {this.insights = const {},
      this.days = const [],
      this.today = const {},
      this.daytimeHrv = const {},
      this.nights = const {}});

  @override
  Future<Map<String, dynamic>> getDayHeart(String date) async => {
        'daytime_hrv': ?daytimeHrv[date],
      };
  @override
  Future<Map<String, dynamic>> getDaySleepV2(String date) async =>
      nights[date] ?? const {};

  @override
  Future<Map<String, dynamic>> getToday() async => today;
  @override
  Future<Map<String, dynamic>> getInsights() async => insights;
  @override
  Future<Map<String, dynamic>> getProfile() async => const {};
  @override
  Future<List<String>> availableDays() async => days;
  @override
  Future<Map<String, dynamic>> getChart(String metric,
          {int? from, int? to, Set<String> signals = const {}}) async =>
      {'points': const []};
  // Health reads the wear block for the night's off-wrist stretches and the
  // day's naps. Absent here on purpose: an empty map is "we never looked",
  // which is what a fake with no fixture is.
  @override
  Future<Map<String, dynamic>> getDayWear(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDayNaps(String date) async => const {};
}

void main() {
  // ── the artifact behind four screens ──
  group('crossDayStaleReason', () {
    Map<String, dynamic> artifact({int? version, String? builtFor}) => {
          'algo_version': version ?? kAlgoVersion,
          'built_for_day': ?builtFor,
          'readiness_glassbox': const {'drivers': []},
        };

    test('an artifact stamped with today and this algo version is served', () {
      expect(
        LocalRepositoryImpl.crossDayStaleReason(
            artifact(builtFor: _day(0)), _day(0)),
        isNull,
      );
    });

    test('yesterday is still fine — the families are multi-day by design', () {
      expect(
        LocalRepositoryImpl.crossDayStaleReason(
            artifact(builtFor: _day(1)), _day(0)),
        isNull,
      );
    });

    test('past the age ceiling it is withheld, with the day it was built for',
        () {
      final r = LocalRepositoryImpl.crossDayStaleReason(
          artifact(
              builtFor: _day(LocalRepositoryImpl.crossDayMaxAgeDays + 1)),
          _day(0));
      expect(r?['kind'], 'stale');
      expect(r?['built_for_day'],
          _day(LocalRepositoryImpl.crossDayMaxAgeDays + 1));
    });

    test('an OLDER algo version is withheld however fresh the day', () {
      // The sharp case: a bump that changes the bundle SHAPE would otherwise be
      // served from the pre-bump artifact for the rest of the day, and the new
      // family silently sees nothing on the very pass the bump existed for.
      final r = LocalRepositoryImpl.crossDayStaleReason(
          artifact(version: kAlgoVersion - 1, builtFor: _day(0)), _day(0));
      expect(r?['kind'], 'algo_version');
    });

    test('an UNSTAMPED artifact cannot be shown to be fresh, so it is not', () {
      expect(
          LocalRepositoryImpl.crossDayStaleReason(
              artifact(builtFor: null), _day(0))?['kind'],
          'unstamped');
      expect(
          LocalRepositoryImpl.crossDayStaleReason(
              {'readiness_glassbox': const {}}, _day(0))?['kind'],
          'algo_version');
    });

    test('a day in the FUTURE is a clock that moved, not freshness', () {
      final n = DateTime.now();
      final ahead = dayLabelOf(DateTime(n.year, n.month, n.day + 40));
      expect(
          LocalRepositoryImpl.crossDayStaleReason(
              artifact(builtFor: ahead), _day(0))?['kind'],
          'stale');
    });
  });

  // ── the seam that dropped `t` ──
  group('chart points keep their date', () {
    test('pointsOf carries t through; seriesOf is still values-only', () {
      final chart = {
        'points': [
          {'t': _noon(2), 'v': 51},
          {'t': _noon(0), 'v': 54.5},
        ],
      };
      expect(pointsOf(chart).map((e) => e.v).toList(), [51.0, 54.5]);
      expect(pointsOf(chart).last.t, _noon(0));
      expect(seriesOf(chart), [51.0, 54.5]);
    });

    test('a point with no timestamp is not a dated point', () {
      expect(pointsOf({'points': [{'v': 51}]}), isEmpty);
    });

    test('a gap is a HOLE, not a shorter line', () {
      // The bug in one assertion: three stored points spread over seven days
      // used to be drawn as three evenly spaced samples, and the line ran
      // straight through the four missing days as though they were measured.
      final dense = denseDays([
        (t: _noon(6), v: 50.0),
        (t: _noon(2), v: 54.0),
        (t: _noon(0), v: 52.0),
      ], 7);
      expect(dense, [50.0, null, null, null, 54.0, null, 52.0]);
      expect(dense.length, 7);
    });

    test('a point outside the window is dropped, not clamped into it', () {
      expect(denseDays([(t: _noon(40), v: 50.0)], 7), List.filled(7, null));
    });

    test('the label counts REAL days, not array positions', () {
      // Two stored points a fortnight apart. Labelling off the index called the
      // older one "1 day ago" and the newer one "Today" whatever their dates.
      expect(axisDay(_noon(0)), 'Today');
      expect(axisDay(_noon(0), todayWord: 'Last night'), 'Last night');
      expect(axisDay(_noon(14)), '14 days ago');
      expect(axisDay(_noon(14), unitWord: 'nights'), '14 nights ago');
      expect(axisDay(null), '');
      expect(daysBehind(_noon(3)), 3);
    });

    test('a day is a calendar day, DST boundary or not', () {
      // Spring forward, America/New_York: local midnight on the 8th to local
      // midnight on the 10th is 47 hours, and `inDays` truncated that to ONE.
      // `denseDays` then wrote the 8th and the 9th into the same slot and the
      // older of the two vanished.
      //
      // These assertions are exact in every zone; they only had teeth in a
      // DST one, which is where the bug was reproduced.
      expect(
          calendarDaysBetween(
              DateTime(2026, 3, 8, 23, 59), DateTime(2026, 3, 10, 0, 1)),
          2);
      expect(
          calendarDaysBetween(DateTime(2026, 3, 9), DateTime(2026, 3, 10)), 1);
      // Autumn back, the 25-hour day.
      expect(
          calendarDaysBetween(DateTime(2026, 11, 1), DateTime(2026, 11, 2)), 1);
      // Time of day never counts: one minute before midnight and one minute
      // after are a whole day apart, not zero.
      expect(
          calendarDaysBetween(
              DateTime(2026, 6, 1, 23, 59), DateTime(2026, 6, 2, 0, 1)),
          1);
    });
  });


  // ── an older night is not today's number ──
  //
  // This used to say the opposite: getToday holds the last scored night over
  // until today's settles, and Home printed it with one sentence naming the
  // night. On a phone the sentence loses — a figure in the today slot reads as
  // today's, so a morning the strap was never worn showed last week's sleep as
  // this morning's. The numbers stop at the loader now and the reason travels
  // in their place.
  group('held-over overnight', () {
    Map<String, dynamic> bundle(String state, {bool prior = true}) => {
          'status': {
            'today_day': '2026-05-20',
            'overnight_state': state,
            'overnight_day': '2026-05-16',
            'showing_prior_overnight': prior,
          },
          'daily': {
            'readiness': {'value': 82, 'confidence': .8, 'tier': 'HIGH'},
            'resting_hr': {'value': 51, 'confidence': .8, 'tier': 'HIGH'},
          },
          'sleep': {
            'duration_min': {'value': 430, 'confidence': .8, 'tier': 'HIGH'},
          },
        };

    test('the three overnight figures are refused', () async {
      final d = await HomeData.load(_FakeRepo(today: bundle('missing')));
      expect(d.readiness.value, isNull);
      expect(d.sleepMin.value, isNull);
      expect(d.rhr.value, isNull);
      // The night is still resolvable — it is just no longer a reading.
      expect(d.heldOverNight, '2026-05-16');
    });

    // A night still computing and a night that never happened are different
    // absences: one resolves itself, the other wants a sync.
    test('the absence says which of the two it is', () async {
      final building = await HomeData.load(_FakeRepo(today: bundle('building')));
      expect(building.readiness.note, contains('still being worked out'));

      final missing = await HomeData.load(_FakeRepo(today: bundle('missing')));
      expect(missing.readiness.note, contains('reached the app'));
    });

    test("today's own night is served as itself", () async {
      final d = await HomeData.load(
          _FakeRepo(today: bundle('ready', prior: false)));
      expect(d.readiness.value, 82);
      expect(d.rhr.value, 51);
      expect(d.heldOverNight, isNull);
    });

    Widget frame(HomeData d) => MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: HomeScreen(data: d, hour: 20)));

    testWidgets('a day with nothing of its own says where the data stops',
        (t) async {
      await t.pumpWidget(frame(
          const HomeData(dayId: '2026-05-20', heldOverNight: '2026-05-16')));
      expect(find.text('Nothing recorded for today'), findsOneWidget);
      expect(find.textContaining('16 May'), findsOneWidget);
    });

    // The same empty screen, on an install that has never scored anything, is
    // a first run and gets the first-run words.
    testWidgets('a genuine first run keeps its own card', (t) async {
      await t.pumpWidget(frame(const HomeData(dayId: '2026-05-20')));
      expect(find.text('CONNECT A DEVICE'), findsOneWidget);
      expect(find.text('No nights scored yet'), findsNothing);
    });

    // A bare day during a live workout is missing COMPUTE, not data: the
    // session holds derivation (DeriveScheduler.setWorkoutActive), so "sync
    // the band" is a false answer — the sync completes and changes nothing.
    // The card must name the workout instead.
    testWidgets('a bare day during a live workout blames the workout, not sync',
        (t) async {
      await t.pumpWidget(MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(
              body: HomeScreen(
                  data: HomeData(
                      dayId: '2026-05-20', heldOverNight: '2026-05-16'),
                  hour: 20,
                  workoutLive: true))));
      expect(find.text('A workout is still running'), findsOneWidget);
      expect(find.text('Nothing recorded for today'), findsNothing);
      expect(find.text('Sync the band'), findsNothing);
    });
  });

  // ── a rebuild the user never hears about is data quietly vanishing ──
  group('dbRebuiltCard', () {
    test('says nothing when nothing was rebuilt', () {
      expect(dbRebuiltCard(null), isNull);
    });

    test('names the EMPTY tables, not just the recovered count', () {
      final card = dbRebuiltCard((
        cause: 'database disk image is malformed',
        quarantinePath: '/data/openstrap.corrupt.1755300000.db',
        salvaged: const {'day_result': 412, 'food_entry': 0, 'med_dose': 0},
      ))!;
      // The reassuring half.
      expect(card.why, contains('day_result 412'));
      // The half that actually tells someone their food log is gone. A summed
      // "412 rows recovered" would have read as good news.
      expect(card.why, contains('Empty:'));
      expect(card.why, contains('food_entry'));
      expect(card.why, contains('med_dose'));
      // And the original is still on disk — never imply a delete.
      expect(card.why, contains('/data/openstrap.corrupt.1755300000.db'));
      expect(card.why, contains('nothing was '));
    });

    test('does not pretend when nothing came back', () {
      final card = dbRebuiltCard((
        cause: 'file is not a database',
        quarantinePath: '/data/x.db',
        salvaged: const {'day_result': 0},
      ))!;
      expect(card.why, contains('Nothing could be read back'));
    });
  });

  // ── the absence diagnostic reaches the user, not just Firebase ──
  //
  // `readiness_absent_diag` is produced on every day readiness comes back
  // absent — which input was missing, how many of your own nights are behind
  // each — and its only destination was a telemetry breadcrumb.
  group('why is this blank', () {
    Future<void> pump(WidgetTester t, Widget w) async {
      t.view.physicalSize = const Size(390 * 3, 2400 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          theme: buildTheme(), home: Scaffold(body: w)));
      await t.pumpAndSettle();
    }

    testWidgets('the empty hero on Home is a door, not a dead end', (t) async {
      await pump(
          t,
          HomeScreen(
              hour: 10,
              data: const HomeData(
                  dayId: '2026-05-20',
                  steps: Metric(
                      value: 4200,
                      unit: 'steps',
                      confidence: .9,
                      tier: MetricTier.high))));
      // The dials stay (with "--"); one short line under them is the door.
      expect(find.text('Recovery is not scored today'), findsNothing);
      expect(find.text('SEE WHAT WAS MISSING'), findsNothing);
      expect(find.text('RECOVERY'), findsOneWidget);
      expect(find.text('Recovery scores after your next sleep'),
          findsOneWidget);
    });

    testWidgets('the detail names each input and QUOTES the pipeline',
        (t) async {
      await pump(
          t,
          const ReadinessDetail(
              data: ReadinessData(
                  readiness: Metric(note: 'need_baseline:have=6,need=14'),
                  absentDiag: {
            'hrv': {'value': true, 'baseline_n': 6, 'baseline_sd': 0.11},
            'rhr': {'value': false, 'baseline_n': 6, 'baseline_sd': 1.2},
            'note': 'need_baseline:have=6,need=14',
          })));
      expect(find.text('What went into it'), findsNothing);
      expect(find.text('What was missing'), findsOneWidget);
      // Presence and history are separate facts, and both are the pipeline's.
      expect(find.textContaining('Measured · 6 of 14 nights'), findsOneWidget);
      expect(find.textContaining('Not measured · 6 of 14 nights'),
          findsOneWidget);
      // The banner says it once, off the note. 14 − 6 = 8.
      expect(find.textContaining('NEED 8 MORE NIGHTS'), findsOneWidget);
      expect(find.textContaining('before readiness can score'), findsNothing);
    });

    testWidgets('a scored day carries no diagnostic at all', (t) async {
      await pump(
          t,
          const ReadinessDetail(
              data: ReadinessData(
                  readiness: Metric(
                      value: 74, confidence: .8, tier: MetricTier.high))));
      expect(find.text('What was missing'), findsNothing);
    });

    const diag = {
      'hrv': {'value': true, 'baseline_n': 6, 'baseline_sd': 0.11},
      'rhr': {'value': true, 'baseline_n': 6, 'baseline_sd': 1.2},
      'note': 'need_inputs:have=1,need=2,weight=0.4,need_weight=0.5',
    };

    testWidgets('a need_baseline note does not print the reason twice',
        (t) async {
      await pump(
          t,
          const ReadinessDetail(
              data: ReadinessData(
                  readiness: Metric(note: 'need_baseline:have=6,need=14'),
                  absentDiag: {
            'hrv': {'value': true, 'baseline_n': 6, 'baseline_sd': 0.11},
            'rhr': {'value': true, 'baseline_n': 6, 'baseline_sd': 1.2},
            'note': 'need_baseline:have=6,need=14',
          })));
      expect(find.textContaining('before readiness can score'), findsNothing);
      expect(find.textContaining('NEED 8 MORE NIGHTS'), findsOneWidget);
    });

    testWidgets('a held-over night still shows the reason once', (t) async {
      await pump(
          t,
          const ReadinessDetail(
              data: ReadinessData(
                  heldOverNight: '2026-05-16', absentDiag: diag)));
      expect(find.textContaining('The last night scored was'), findsOneWidget);
      expect(find.textContaining('before readiness can score'),
          findsOneWidget);
    });
  });

  // ── CV-09: daytime HRV by hour, weekly median, today excluded ──
  //
  // The gate is the feature (an ungated bin of walking enters as low HRV), so
  // the aggregation on top of it must not undo the honesty: never today alone,
  // never a mean an outlier can drag, and an hour with too few quiet stretches
  // behind it is ABSENT rather than drawn.
  group('daytime HRV by hour', () {
    /// One `daytime_hrv` block: bins at [hour] on the day [back] days ago.
    Map<String, dynamic> block(int back, int hour, List<double> vs) {
      final n = DateTime.now();
      final base = DateTime(n.year, n.month, n.day - back, hour)
              .millisecondsSinceEpoch ~/
          1000;
      return {
        'timeline': [
          for (var i = 0; i < vs.length; i++)
            {'t': base + i * 300, 'rmssd': vs[i], 'n': 9},
        ],
      };
    }

    test('an hour needs three stretches, and takes their middle value',
        () async {
      final d = await CircadianData.load(_FakeRepo(
        days: [for (var i = 1; i <= 3; i++) _day(i)],
        daytimeHrv: {
          // 09:00 gets three bins across three days -> drawn, median 40.
          _day(1): block(1, 9, [10, 40]),
          _day(2): block(2, 9, [90]),
          // 14:00 gets two -> not enough, absent.
          _day(3): block(3, 14, [50, 55]),
        },
      ));
      expect(d.hourly[9], 40, reason: 'the middle of 10, 40, 90 — not the mean');
      expect(d.hourly[14], isNull, reason: 'two stretches is not an hour');
      expect(d.hourlyN[9], 3);
      expect(d.hourlyDays, 3);
    });

    test('today is never in it', () async {
      final d = await CircadianData.load(_FakeRepo(
        days: [_day(0), _day(1)],
        daytimeHrv: {
          _day(0): block(0, 9, [10, 10, 10, 10]),
          _day(1): block(1, 20, [30, 30, 30]),
        },
      ));
      expect(d.hourly[9], isNull,
          reason: "today's own bins are a handful of windows, not a median");
      expect(d.hourly[20], 30);
      expect(d.hourlyDays, 1);
    });

    testWidgets('the card refuses to read as a stress meter', (t) async {
      t.view.physicalSize = const Size(390 * 3, 2600 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final data = CircadianData(
        hourly: [for (var h = 0; h < 24; h++) h.isEven ? 40.0 + h : null],
        hourlyN: List<int>.filled(24, 5),
        hourlyDays: 7,
        jetlag: const Metric(value: 1.5, confidence: .6, tier: MetricTier.estimate),
        midFreeH: 4.5,
        midWorkH: 3.0,
        nFree: 3,
        nWork: 9,
      );
      // The hourly chart is a research view now, behind Advanced.
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: CircadianDetail(data: data),
      ));
      await t.pumpAndSettle();
      expect(find.textContaining('still five-minute stretches'), findsNothing);
      expect(find.text('1h 30m later'), findsOneWidget);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: CircadianDetail(data: data, advanced: true),
      ));
      await t.pumpAndSettle();
      expect(find.textContaining('not stress'), findsOneWidget);
      // How deep each drawn hour is, not just a grand total.
      expect(find.textContaining('middle of 5–5 still five-minute stretches'),
          findsOneWidget);
      expect(find.textContaining('12 of 24 hours'), findsOneWidget);
      // The InsightCard this section was paid for with is gone, and its one
      // extra fact — the DIRECTION, which is the sign of free minus work — is
      // on the row it belongs to.
      expect(find.textContaining('free-day clock runs'), findsNothing);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: CircadianDetail(data: data),
      ));
      await t.pumpAndSettle();
      expect(find.text('1h 30m later'), findsOneWidget);
      expect(find.text('3 / 9'), findsOneWidget);
    });
  });

  // ── MIND-11: a shape and a window, and an abstention that must stay ────────
  //
  // The item's own note is that the abstention is what gets quietly removed
  // later if it is not pinned first. So it is pinned first.
  group('alertness forecast', () {
    Future<CircadianData> loadWithNight(int back) {
      final d = DateTime.parse(_day(back));
      final wake = DateTime(d.year, d.month, d.day, 7);
      return CircadianData.load(_FakeRepo(days: [_day(back)], nights: {
        _day(back): {
          'onset_ts': wake.millisecondsSinceEpoch ~/ 1000 - 7 * 3600,
          'wake_ts': wake.millisecondsSinceEpoch ~/ 1000,
          'duration_min': 420,
        },
      }));
    }

    test('last night drives the forecast', () async {
      expect((await loadWithNight(0)).alertness.value, isNotNull);
    });

    test('a weeks-old night is not last night, so no forecast', () async {
      expect((await loadWithNight(9)).alertness.value, isNull);
    });

    Future<void> pumpC(WidgetTester t, CircadianData d,
        {double scale = 1, bool advanced = true}) async {
      t.view.physicalSize = Size(390 * 3, 4000 * 3 * scale);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: MaterialApp(
          theme: buildTheme(),
          // The forecast is a research view, behind Advanced.
          home: CircadianDetail(data: d, advanced: advanced),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('no judged night, no forecast — and no explanation either',
        (t) async {
      await pumpC(t, const CircadianData());
      // Not an empty card, not a placeholder, not "we need more data". The
      // section is absent, because a model prediction nobody asked for is not
      // owed an apology.
      expect(find.text('Today, predicted'), findsNothing);
      expect(find.textContaining('flattest stretch'), findsNothing);
    });

    testWidgets('a shape, a named window, and the refusal on the card',
        (t) async {
      await pumpC(
        t,
        CircadianData(
          alertness: ana.alertnessForecast(
            wakeLocalHour: 7.0,
            sleepDurationHours: 7.5,
            circadianAcrophaseHours: 16.0,
          ),
        ),
      );
      expect(find.text('Today, predicted'), findsOneWidget);
      expect(find.textContaining('flattest stretch lands in'), findsOneWidget);
      // No score, and the chart says why there is no axis to read one off.
      expect(find.textContaining('No scale — the shape is the whole output'),
          findsOneWidget);
      // The safety refusal is COPY, on the card, in both directions.
      expect(find.textContaining('not a fitness-to-drive check'), findsOneWidget);
      expect(find.textContaining('does not say you are impaired'),
          findsOneWidget);
      expect(find.textContaining('A prediction, not a reading'), findsOneWidget);
    });

    testWidgets('the card survives 3.1x text', (t) async {
      // Any RenderFlex overflow anywhere in the pumped page fails this.
      await pumpC(
        t,
        CircadianData(
          alertness: ana.alertnessForecast(
              wakeLocalHour: 7.0, sleepDurationHours: 7.5),
        ),
        scale: 3.1,
      );
      expect(find.textContaining('flattest stretch lands in'), findsOneWidget);
    });

    testWidgets('the jargon battery is behind a tap, not on the screen',
        (t) async {
      await pumpC(
          t,
          const CircadianData(
              rhythmV: {'IS': .62, 'IV': .81, 'RA': .74},
              cosinorV: {'acrophase_hours': 15.2}),
          advanced: false);
      expect(find.text('Day-to-day stability'), findsNothing);
      await t.tap(find.text('SHOW'));
      await t.pumpAndSettle();
      expect(find.text('Day-to-day stability'), findsOneWidget);
    });
  });

  // ── SLP-08: which two nights, and only over pairs the mask accepted ────────
  group('the pair that broke your regularity', () {
    /// The `regularity` envelope as `crossday_pipeline` emits it, with the two
    /// dates it resolves each pair's day index into.
    Map<String, dynamic> reg(List<(String, String, double)> pairs) => {
          'value': {
            'sri': 62.0,
            'days': pairs.length + 1,
            'cases': 1440 * pairs.length,
            'pairs': [
              for (final (a, b, s) in pairs)
                {'prev_date': a, 'date': b, 'sri': s, 'cases': 1440},
            ],
          },
          'tier': 'high',
          'confidence': .8,
        };

    Future<void> pumpR(WidgetTester t, CircadianData d,
        {double scale = 1}) async {
      t.view.physicalSize = Size(390 * 3, 4000 * 3 * scale);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: MaterialApp(
          theme: buildTheme(),
          home: CircadianDetail(data: d),
        ),
      ));
      await t.pumpAndSettle();
    }

    test('the worst accepted pair leads, and a thin pair never gets here',
        () async {
      // The 12→13 pair is the worst of the three the analytics EMITTED. A pair
      // the validity mask left too thin is dropped upstream (phillipsSri's
      // `minPairCases`), so a half-unobserved weekend cannot top this list for
      // having no data — the fixture models that by simply not carrying it.
      final d = await CircadianData.load(_FakeRepo(insights: {
        'regularity': reg(const [
          ('2026-08-10', '2026-08-11', 71.0),
          ('2026-08-12', '2026-08-13', 18.0),
          ('2026-08-14', '2026-08-15', 55.0),
        ]),
      }));
      expect(d.sriPairs.length, 3);
      expect(d.sriPairs.first['date'], '2026-08-13');
      expect(d.sriPairs.first['sri'], 18.0);
    });

    testWidgets('two rows, behind a tap, and never a verdict', (t) async {
      final d = CircadianData(
        regularity: const Metric(
            value: 62, confidence: .8, tier: MetricTier.high),
        sriPairs: const [
          {'prev_date': '2026-08-12', 'date': '2026-08-13', 'sri': 18.0},
          {'prev_date': '2026-08-14', 'date': '2026-08-15', 'sri': 55.0},
        ],
      );
      await pumpR(t, d);
      // Density 2 is unchanged until it is asked for.
      expect(find.text('Schedule consistency'), findsOneWidget);
      expect(find.text('Nights least alike'), findsNothing);

      await t.tap(find.text('WHICH NIGHTS'));
      await t.pumpAndSettle();
      expect(find.text('12 Aug → 13 Aug'), findsOneWidget);
      expect(find.text('18 / 100'), findsOneWidget);
      // The pair that agreed MOST is not on screen — one row's worth of fact,
      // not a ranking of the user's weeks.
      expect(find.textContaining('14 Aug'), findsNothing);
      // The guard the item is mostly made of.
      expect(find.textContaining('The least alike pair'), findsOneWidget);
      expect(find.textContaining('not a worse night'), findsOneWidget);
    });

    testWidgets('no pairs, no tap', (t) async {
      await pumpR(
        t,
        const CircadianData(
            regularity:
                Metric(value: 62, confidence: .8, tier: MetricTier.high)),
      );
      expect(find.text('Schedule consistency'), findsOneWidget);
      expect(find.text('WHICH NIGHTS'), findsNothing);
    });

    testWidgets('the rows survive 3.1x text', (t) async {
      await pumpR(
        t,
        const CircadianData(
          regularity:
              Metric(value: 62, confidence: .8, tier: MetricTier.high),
          sriPairs: [
            {'prev_date': '2026-08-12', 'date': '2026-08-13', 'sri': 18.0},
          ],
        ),
        scale: 3.1,
      );
      await t.tap(find.text('WHICH NIGHTS'));
      await t.pumpAndSettle();
      expect(find.text('12 Aug → 13 Aug'), findsOneWidget);
    });
  });

}
