// The Strength Trainer hub, drawn at the reference's own size (480 x 1040 px,
// 393 pt wide) for a side-by-side with refs/strength. Writes PNGs only when
// SHOTS_OUT names a folder; otherwise each case is a quick smoke render.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/strength_stats.dart';
import 'package:openstrap_edge/data/strength_store.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/strength_info.dart';
import 'package:openstrap_edge/ui2/screens/strength_intro.dart';
import 'package:openstrap_edge/ui2/screens/strength_record.dart';
import 'package:openstrap_edge/ui2/screens/strength_trainer.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

const _dpr = 480 / 393;

int _daysAgo(int n) {
  final d = DateTime.now();
  return DateTime(d.year, d.month, d.day - n, 10).millisecondsSinceEpoch ~/ 1000;
}

LoggedRow _set(String k, int reps, double? kg, int ts) =>
    (session: 's$ts', key: k, reps: reps, kg: kg, ts: ts);

Future<void> _shot(WidgetTester t, String name, Widget home) async {
  await _mount(t, home);
  await _snap(t, name);
}

late GlobalKey _key;

Future<void> _mount(WidgetTester t, Widget home) async {
  t.view.physicalSize = const Size(480, 1040);
  t.view.devicePixelRatio = _dpr;
  addTearDown(t.view.reset);
  _key = GlobalKey();
  await t.pumpWidget(RepaintBoundary(
    key: _key,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(
            padding: const EdgeInsets.only(top: 59),
            viewPadding: const EdgeInsets.only(top: 59)),
        child: child!,
      ),
      home: home,
    ),
  ));
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _snap(WidgetTester t, String name) async {
  await _settle(t);
  final out = Platform.environment['SHOTS_OUT'];
  if (out == null) return;
  final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: _dpr);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return bytes!.buffer.asUint8List();
  });
  Directory(out).createSync(recursive: true);
  File('$out/$name.png').writeAsBytesSync(png!);
}

final _full = (
  rows: [
    _set('bench_press', 5, 5, _daysAgo(0)),
    _set('glute_bridge', 15, null, _daysAgo(0)),
    _set('chair_squat', 15, null, _daysAgo(0)),
    _set('push_up', 10, null, _daysAgo(0)),
    _set('pull_up', 10, null, _daysAgo(0)),
  ],
  typed: const <TypedRecord>[],
  workouts: [
    StrengthWorkout.fresh('Legs & Glutes - Aug 31 (10m)', const []),
    StrengthWorkout.fresh('Upper Body Push', const []),
  ],
);

const _none = (
  rows: <LoggedRow>[],
  typed: <TypedRecord>[],
  workouts: <StrengthWorkout>[],
);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    // The icon font, so the shots show glyphs and not boxes.
    for (final root in [Platform.environment['PUB_CACHE'], 'C:/pc']) {
      if (root == null) continue;
      final dir = Directory('$root/hosted/pub.dev');
      if (!dir.existsSync()) continue;
      for (final d in dir.listSync().whereType<Directory>()) {
        final f = File('${d.path}/assets/build_font/LucideVariable-w300.ttf');
        if (d.path.contains('lucide_icons_flutter') && f.existsSync()) {
          final loader = FontLoader('packages/lucide_icons_flutter/Lucide300')
            ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
          await loader.load();
        }
      }
    }
    SharedPreferences.setMockInitialValues({'strength_intro_seen': true});
    await Prefs.ensureLoaded();
  });

  testWidgets('intro 1', (t) async {
    await _shot(t, 'intro_1', const StrengthIntroScreen());
  });

  testWidgets('intro 2 and 3', (t) async {
    await _mount(t, const StrengthIntroScreen());
    await t.tap(find.bySemanticsLabel('Get started'));
    await _snap(t, 'intro_2');
    await t.tap(find.bySemanticsLabel('Next'));
    await _snap(t, 'intro_3');
  });

  testWidgets('hub: progress, empty, with the coach mark', (t) async {
    await _shot(t, 'progress_empty_mark',
        const StrengthTrainerScreen(data: _none, guides: true));
  });

  testWidgets('hub: progress, empty', (t) async {
    Prefs.setBool('strength_coach_mark_seen', true);
    await _shot(t, 'progress_empty', const StrengthTrainerScreen(data: _none));
    Prefs.setBool('strength_coach_mark_seen', false);
  });

  testWidgets('hub: progress with sets', (t) async {
    await _shot(t, 'progress_m', StrengthTrainerScreen(data: _full));
  });

  testWidgets('hub: progress 6M', (t) async {
    await _mount(t, StrengthTrainerScreen(data: _full));
    await t.tap(find.text('6M'));
    await _snap(t, 'progress_6m');
  });

  testWidgets('hub: my workouts', (t) async {
    await _shot(t, 'workouts', StrengthTrainerScreen(tab: 1, data: _full));
  });

  testWidgets('hub: my workouts, empty', (t) async {
    await _shot(t, 'workouts_empty',
        const StrengthTrainerScreen(tab: 1, data: _none));
  });

  testWidgets('hub: library', (t) async {
    await _shot(t, 'library', const StrengthTrainerScreen(tab: 2, data: _none));
  });

  testWidgets('info', (t) async {
    await _shot(t, 'info', const StrengthInfoScreen());
  });

  testWidgets('record', (t) async {
    await _shot(
        t,
        'record',
        StrengthRecordScreen(
            exerciseKey: 'glute_bridge',
            data: (rows: _full.rows, typed: const <TypedRecord>[])));
  });
}
