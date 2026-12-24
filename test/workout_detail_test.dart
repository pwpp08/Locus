// A workout's screen and the day's heart rate, from My Day.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart' show LoggedSet, StrengthLog;
import 'package:openstrap_edge/ui2/screens/day_heart.dart';
import 'package:openstrap_edge/ui2/screens/workout_detail.dart';
import 'package:openstrap_edge/ui2/screens/window_editor.dart' show HrPoint;
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

WorkoutDetail _detail() {
  final start = DateTime(2026, 10, 26, 7, 21).millisecondsSinceEpoch ~/ 1000;
  final end = start + 640;
  final from = start - 60, to = end + 60;
  final hr = <({int t, double v})>[];
  for (var t = from; t <= to; t += 5) {
    final f = (t - start) / 640;
    final v = f < 0
        ? 85.0
        : f < .45
            ? 90 + 60 * math.sin(f * 3.4) + 4 * math.sin(t / 7)
            : f < .55
                ? 100 + 4 * math.sin(t / 5)
                : 150 + 5 * math.sin(t / 9);
    hr.add((t: t, v: v));
  }
  final lo = [112, 139, 152, 165, 178];
  int zoneOf(double v) {
    for (var i = 4; i >= 0; i--) {
      if (v >= lo[i]) return i;
    }
    return -1;
  }

  final sec = [0, 0, 0, 0, 0];
  final runs = <List<(int, int)>>[[], [], [], [], []];
  for (final e in hr) {
    if (e.t < start || e.t >= end) continue;
    final z = zoneOf(e.v);
    if (z < 0) continue;
    sec[z] += 5;
    final r = runs[z];
    if (r.isNotEmpty && e.t - r.last.$2 <= 5) {
      r[r.length - 1] = (r.last.$1, e.t + 5);
    } else {
      r.add((e.t, e.t + 5));
    }
  }
  final pts = [
    for (var i = 0; i < 40; i++)
      RoutePoint(
          seq: i,
          tsMs: (start + i * 16) * 1000,
          lat: 47.885 - i * .001 + .0003 * math.sin(i),
          lng: 17.26 + i * .0002,
          alt: 120 + (i % 10).toDouble()),
  ];
  return WorkoutDetail(
    id: 'x',
    type: 'Cycling',
    activity: activityByName('Cycling')!,
    start: start,
    end: end,
    strain: 5.6,
    calories: 79,
    avgHr: 129,
    maxHr: 157,
    hr: hr,
    from: from,
    to: to,
    zoneLo: lo,
    zoneSec: sec,
    zoneRuns: runs,
    avg: const SportAverage(
        strain: 6.9,
        calories: 115,
        avgHr: 139,
        maxHr: 167,
        durationSec: 713,
        typical: [(.15, .2), (.15, .3), (.3, .42), null, null]),
    route: WorkoutRoute(
        sessionId: 'x',
        points: pts,
        hr: const [],
        distanceMeters: 4430,
        movingSec: 640,
        splitsKm: const [],
        splitsMi: const []),
  );
}


/// A 100-minute lift or a 36-minute run with a busy, spiky heart rate, for
/// the renders and the tabs.
WorkoutDetail _session({required bool lift}) {
  final start = DateTime(2025, 5, lift ? 21 : 14, lift ? 16 : 17, lift ? 17 : 16)
          .millisecondsSinceEpoch ~/
      1000;
  final end = start + (lift ? 100 : 36) * 60;
  final pad = (end - start) ~/ 12;
  final from = start - pad, to = end + pad;
  final rnd = math.Random(7);
  final lo = lift ? [110, 138, 151, 165, 178] : [110, 138, 151, 164, 178];
  final hr = <({int t, double v})>[];
  final n = 420;
  for (var i = 0; i <= n; i++) {
    final t = from + (to - from) * i ~/ n;
    final f = (t - start) / (end - start);
    double v;
    if (f < 0 || f > 1) {
      v = 84 + 30 * rnd.nextDouble();
    } else if (lift) {
      v = 112 +
          22 * math.sin(f * 61) * math.sin(f * 9) +
          38 * math.exp(-math.pow((f - .12) / .05, 2)) +
          62 * math.exp(-math.pow((f - .84) / .04, 2)) +
          66 * math.exp(-math.pow((f - .92) / .03, 2)) +
          26 * (rnd.nextDouble() - .5);
    } else {
      v = 128 + 52 * math.sin(f * 45).abs() * (f < .55 ? 1 : .5) +
          16 * (rnd.nextDouble() - .5);
    }
    hr.add((t: t, v: v));
  }
  final sec = [0, 0, 0, 0, 0];
  var z0 = 0;
  final runs = <List<(int, int)>>[[], [], [], [], []];
  for (var i = 0; i + 1 < hr.length; i++) {
    final e = hr[i];
    if (e.t < start || e.t >= end) continue;
    final dt = hr[i + 1].t - e.t;
    var z = -1;
    for (var k = 4; k >= 0; k--) {
      if (e.v >= lo[k]) {
        z = k;
        break;
      }
    }
    if (z < 0) {
      z0 += dt;
      continue;
    }
    sec[z] += dt;
    final r = runs[z];
    if (r.isNotEmpty && e.t - r.last.$2 <= 5) {
      r[r.length - 1] = (r.last.$1, e.t + dt);
    } else {
      r.add((e.t, e.t + dt));
    }
  }
  final at = DateTime.fromMillisecondsSinceEpoch(start * 1000);
  final sets = [
    for (final (k, kg, reps) in [
      ('fx:Power_Clean', 60.0, 4),
      ('fx:Power_Clean', 60.0, 4),
      ('fx:Power_Clean', 62.5, 4),
      ('bench_press', 50.0, 5),
      ('bench_press', 50.0, 5),
      ('bench_press', 52.5, 5),
    ])
      LoggedSet(k, reps, loadKg: kg, at: at),
  ];
  return WorkoutDetail(
    id: 'x',
    type: lift ? 'Weightlifting' : 'Running',
    activity: activityByName(lift ? 'Weightlifting' : 'Running')!,
    start: start,
    end: end,
    strain: lift ? 18.9 : 12.1,
    calories: 612,
    avgHr: 128,
    maxHr: 192,
    hr: hr,
    from: from,
    to: to,
    zoneLo: lo,
    zoneSec: sec,
    zone0Sec: z0,
    zoneRuns: runs,
    avg: SportAverage(
      strain: lift ? 13.6 : 12.1,
      calories: 590,
      avgHr: 131,
      maxHr: 185,
      durationSec: 5400,
      typical: const [(.1, .3), (.15, .3), (.1, .2), (.0, .05), null],
    ),
    strength: lift ? StrengthLog(sets) : StrengthLog.empty,
    strengthPr: lift ? const [false, false, true, false, false, true] : const [],
  );
}

Future<void> _t24(WidgetTester t) async =>
    t.platformDispatcher.alwaysUse24HourFormatTestValue = true;

Future<void> _iconFonts() async {
  final cache = Platform.environment['PUB_CACHE'] ?? 'C:/pc';
  final lucide = Directory('$cache/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .firstWhere((d) => d.path.contains('lucide_icons_flutter-'));
  for (final (family, path) in [
    ('LocusActivity', 'assets/fonts/ActivityIcons/LocusActivity.ttf'),
    (
      'packages/lucide_icons_flutter/Lucide300',
      '${lucide.path}/assets/build_font/LucideVariable-w300.ttf'
    ),
  ]) {
    final l = FontLoader(family);
    final bytes = File(path).readAsBytesSync();
    l.addFont(Future.value(ByteData.sublistView(bytes)));
    await l.load();
  }
}

Future<void> _shot(WidgetTester t, GlobalKey key, String path) async {
  final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: 3);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return bytes!.buffer.asUint8List();
  });
  File(path).writeAsBytesSync(png!);
}

void main() {
  test('the 30 day average is the 30 days before that workout', () {
    final start = DateTime(2026, 10, 1).millisecondsSinceEpoch ~/ 1000;
    expect(isInPriorMonth(start - 86400, start), isTrue);
    expect(isInPriorMonth(start - 31 * 86400, start), isFalse);
    expect(isInPriorMonth(start + 86400, start), isFalse);
    expect(isInPriorMonth(start, start), isFalse);
    expect(isInPriorMonth(null, start), isFalse);
  });

  test('a lit zone is coloured exactly where the drawn line is inside it', () {
    // Zone 2 is 121-140 bpm. The line climbs 110 → 130 over 0..100 s, holds,
    // then climbs to 150 by 300 s.
    const lo = [100, 121, 141, 162, 182];
    final pts = <HrPoint>[
      (t: 0, v: 110.0),
      (t: 100, v: 130.0),
      (t: 200, v: 130.0),
      (t: 300, v: 150.0),
    ];
    final spans = zoneSpans(pts, lo, 1)!;
    expect(spans, hasLength(1), reason: 'one unbroken stretch of the line');
    expect(spans.single.$1, closeTo(55, 1e-9), reason: 'crosses 121 at 55 s');
    expect(spans.single.$2, closeTo(255, 1e-9), reason: 'leaves at 141 at 255 s');
    // The top zone has no upper edge.
    final z5 = zoneSpans([(t: 0, v: 170.0), (t: 10, v: 190.0)], lo, 4)!;
    expect(z5.single.$1, closeTo(6, 1e-9));
    expect(z5.single.$2, 10);
    expect(zoneSpans(pts, null, 1), isNull, reason: 'no edges, no claim');
  });

  test('a peak the averaged line hides is still lit from its seconds', () {
    const lo = [100, 121, 141, 162, 182];
    // 24 s buckets: the line tops out at 158, under zone 4's 162, while the
    // band's own seconds spent 22 s up there.
    final pts = <HrPoint>[(t: 0, v: 150.0), (t: 24, v: 158.0), (t: 48, v: 150.0)];
    const runs = [(20, 42)];
    expect(zoneSpans(pts, lo, 3), isEmpty);
    expect(litSpans(pts, lo, runs, 3, 0, 100), [(20.0, 42.0)]);
    // Out of view: nothing.
    expect(litSpans(pts, lo, runs, 3, 50, 100), isEmpty);
    // Where the line does reach the zone, the line's own crossing wins.
    final high = <HrPoint>[(t: 0, v: 160.0), (t: 24, v: 166.0), (t: 48, v: 160.0)];
    expect(litSpans(high, lo, runs, 3, 0, 100), hasLength(1));
    expect(litSpans(high, lo, runs, 3, 0, 100).single.$1, closeTo(8, 1e-9));
  });

  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('marks closer than the gap share one group, in order', () {
    final g = clusterMarks([100.0, 10.0, 30.0, 200.0, 215.0], (x) => x, gap: 40);
    expect(g, [
      [10.0, 30.0],
      [100.0],
      [200.0, 215.0],
    ]);
  });

  testWidgets('a zone lights its own stretches; an unreached one is inert',
      (t) async {
    t.view.physicalSize = const Size(390 * 2, 2600 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: WorkoutDetailScreen(session: const {}, data: _detail()),
    ));
    await t.pumpAndSettle();
    expect(find.text('5.6'), findsOneWidget);
    expect(find.text('ACTIVITY STRAIN'), findsOneWidget);
    expect(find.text('178+ BPM'), findsOneWidget);
    expect(find.text('ROUTE'), findsOneWidget);
    expect(find.text('4.43'), findsOneWidget);
    expect(find.textContaining('milestone'), findsNothing,
        reason: 'an activity carries no milestone badge');
    // Zone 3 opens; zone 5 was never reached and is not a door.
    expect(find.bySemanticsLabel(RegExp('^Zone 3')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Zone 5')), findsNothing);
    await t.tap(find.text('ZONE 3'));
    await t.pumpAndSettle();
    await t.tap(find.text('ZONE 3'));
    await t.pumpAndSettle();
  });

  testWidgets('a finger on the chart reads the minute; two fingers zoom it',
      (t) async {
    t.view.physicalSize = const Size(390 * 2, 2600 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: WorkoutDetailScreen(session: const {}, data: _detail()),
    ));
    await t.pumpAndSettle();
    final chart = find.byType(Scrubber).first;
    final c = t.getCenter(chart);

    // A touch swaps the strain for the reading under it, and lifting restores it.
    // (Two key figures carry a bpm of their own.)
    final unit = t.widgetList(find.text('bpm')).length;
    final g = await t.startGesture(c + const Offset(20, 0));
    await t.pump();
    expect(find.text('bpm'), findsNWidgets(unit + 1));
    expect(find.text('ACTIVITY STRAIN'), findsNothing);
    await g.up();
    await t.pump();
    expect(find.text('bpm'), findsNWidgets(unit));
    expect(find.text('ACTIVITY STRAIN'), findsOneWidget);

    // Spread two fingers: zoomed, with a way back.
    expect(find.text('RESET'), findsNothing);
    final a = await t.startGesture(c - const Offset(20, 0));
    final b = await t.startGesture(c + const Offset(20, 0), pointer: 8);
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await a.up();
    await b.up();
    await t.pump();
    expect(find.text('RESET'), findsOneWidget);
    await t.tap(find.text('RESET'));
    await t.pump();
    expect(find.text('RESET'), findsNothing);
  });

  testWidgets('a workout with no route draws no map', (t) async {
    final d = _detail();
    final bare = WorkoutDetail(
        id: d.id,
        type: d.type,
        activity: d.activity,
        start: d.start,
        end: d.end,
        from: d.from,
        to: d.to);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: WorkoutDetailScreen(session: const {}, data: bare),
    ));
    await t.pumpAndSettle();
    expect(find.text('ROUTE'), findsNothing);
    expect(find.text('--'), findsWidgets);
  });

  testWidgets('the chart is heart rate alone; strain is read under the finger',
      (t) async {
    t.view.physicalSize = const Size(390 * 2, 2600 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final base = _detail();
    final curve = [
      for (var m = 1; m <= 11; m++)
        (t: base.start + m * 60, v: 5.6 * m / 11),
    ];
    final d = WorkoutDetail(
      id: base.id,
      type: base.type,
      activity: base.activity,
      start: base.start,
      end: base.end,
      strain: base.strain,
      hr: base.hr,
      strainCurve: curve,
      from: base.from,
      to: base.to,
    );
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: WorkoutDetailScreen(session: const {}, data: d),
    ));
    await t.pumpAndSettle();
    expect(find.text('STRAIN'), findsNothing);
    expect(find.text('HEART RATE'), findsNothing);
    // Half way through, the strain read off the curve, not the headline.
    expect(d.strainAt(base.start + 330), closeTo(5.6 * 5 / 11, 1e-9));
    expect(d.strainAt(base.start - 60), isNull,
        reason: 'before the session there is no session strain');
  });

  testWidgets('activities too close together show as a count', (t) async {
    t.view.physicalSize = const Size(844 * 2, 390 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    int at(int h, int m) =>
        DateTime(2026, 10, 26, h, m).millisecondsSinceEpoch ~/ 1000;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: DayHeartScreen(
        day: '2026-10-26',
        sessions: [
          {'type': 'Running', 'start_ts': at(15, 30), 'end_ts': at(16, 50), 'strain': 13.6},
          {'type': 'Gardening', 'start_ts': at(16, 55), 'end_ts': at(17, 10), 'strain': 3.0},
          {'type': 'Cycling', 'start_ts': at(9, 0), 'end_ts': at(9, 30), 'strain': 6.8},
        ],
        strain: 18.5,
        hr: (a, b) async => const [],
        now: DateTime(2026, 10, 26, 23),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.byType(MarkCount), findsOneWidget);
    expect(find.text('6.8'), findsOneWidget);
    expect(find.text('13.6'), findsNothing);
    expect(find.text('18.5'), findsOneWidget);
  });

  testWidgets('a lifting session has its exercises and zones as two tabs',
      (t) async {
    t.view.physicalSize = const Size(393 * 2, 2800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: WorkoutDetailScreen(session: const {}, data: _session(lift: true)),
    ));
    await t.pumpAndSettle();
    expect(find.text('EXERCISES'), findsOneWidget);
    expect(find.text('2 Exercises'), findsOneWidget);
    expect(find.text('6 Sets'), findsOneWidget);
    expect(find.text('CARDIO'), findsOneWidget);
    expect(find.text('ZONE 5'), findsNothing);
    await t.tap(find.text('HR ZONES'));
    await t.pumpAndSettle();
    expect(find.text('ZONE 5'), findsOneWidget);
    expect(find.text('ZONE 0'), findsOneWidget);
    expect(find.text('TYPICAL RANGE'), findsOneWidget);
    // A run has no tabs: its zones sit under the chart.
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: WorkoutDetailScreen(
          key: const ValueKey('run'),
          session: const {}, data: _session(lift: false)),
    ));
    await t.pumpAndSettle();
    expect(find.text('HR ZONES'), findsNothing);
    expect(find.text('ZONE 5'), findsOneWidget);
    expect(find.text('CARDIO'), findsNothing);
  });

  testWidgets('renders (SHOTS_OUT only)', (t) async {
    final out = Platform.environment['SHOTS_OUT'];
    if (out == null) return;
    Directory(out).createSync(recursive: true);
    await _t24(t);
    await _iconFonts();
    final cases = <String, (WorkoutDetail, int, double)>{
      'lift_card': (_session(lift: true), 2, 852),
      'lift_exercises': (_session(lift: true), 0, 852),
      'lift_zones': (_session(lift: true), 1, 852),
      'run': (_session(lift: false), 0, 852),
      'lift_exercises_full': (_session(lift: true), 0, 2300),
      'lift_zones_full': (_session(lift: true), 1, 2300),
      'run_full': (_session(lift: false), 0, 2000),
    };
    for (final e in cases.entries) {
      final key = GlobalKey();
      t.view.physicalSize = Size(393, e.value.$3);
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(RepaintBoundary(
        key: key,
        child: MediaQuery(
          data: MediaQueryData(
              size: Size(393, e.value.$3),
              padding: const EdgeInsets.only(top: 47)),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: WorkoutDetailScreen(session: const {}, data: e.value.$1),
          ),
        ),
      ));
      await t.pumpAndSettle();
      if (e.value.$2 == 2) {
        await t.drag(find.byType(PageView), const Offset(-300, 0));
        await t.pumpAndSettle();
      }
      if (e.value.$2 == 1) {
        await t.tap(find.text('HR ZONES'));
        await t.pumpAndSettle();
      }
      await _shot(t, key, '$out/${e.key}.png');
    }
    t.view.reset();
  });
}
