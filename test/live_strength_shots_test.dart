// The live strength session at the reference's size (480 x 1040 px, 393 pt
// wide) for a side-by-side with refs/strength/completing_a_workout_*,
// adding_weight_* and discarding_a_workout_*. PNGs are written only when
// SHOTS_OUT names a folder; otherwise each case is a quick smoke render.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/live_strength_parts.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

const _dpr = 480 / 393;
late GlobalKey _key;

const _feed = LiveFeed(
  hr: 141,
  zoneLowerBpm: [105, 125, 140, 158, 175],
  zoneMaxHr: 190,
  bandConnected: true,
);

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
            padding: const EdgeInsets.only(top: 59, bottom: 34),
            viewPadding: const EdgeInsets.only(top: 59, bottom: 34)),
        child: child!,
      ),
      home: home,
    ),
  ));
  await _settle(t);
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

Future<void> _tapText(WidgetTester t, String s) async {
  await t.tap(find.text(s.toUpperCase()).first);
  await _settle(t);
}

void _begin({List<String> plan = const ['glute_bridge', 'push_up'], bool groups = false, bool routine = false}) {
  final a = activityByName('weight_training')!;
  LiveDraft.begin(a);
  LiveDraft.current!.put('workout_name', 'Legs & Glutes - Aug 31 (10m)');
  LiveDraft.current!.put('exercise_plan', plan);
  LiveDraft.current!.put('planned', {
    for (final k in plan)
      k: [
        {'reps': 15, 'kg': null},
        {'reps': 15, 'kg': null},
      ],
  });
  if (routine) LiveDraft.current!.put('routine_id', 'sw1');
  if (groups) {
    LiveDraft.current!.put('groups', {plan[plan.length - 2]: 1, plan.last: 1});
  }
}

Widget _live({LiveFeed feed = _feed}) => LiveStrength(
    activityByName('weight_training')!,
    feed: () => feed,
    onSaveRoutine: (_, _) async {});

void main() {
  setUpAll(() async {
    await loadAppFonts();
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
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({kStrengthExercisesMark: true});
    await Prefs.ensureLoaded();
    LiveDraft.clear();
  });
  tearDown(LiveDraft.clear);

  testWidgets('warmup', (t) async {
    _begin();
    await _mount(t, _live(feed: const LiveFeed(hr: 75, zoneLowerBpm: [105, 125, 140, 158, 175], zoneMaxHr: 190, bandConnected: true)));
    await _snap(t, 'warmup');
  });

  testWidgets('rest, cooldown', (t) async {
    _begin(plan: ['glute_bridge'], routine: true);
    await _mount(t, _live());
    await _tapText(t, 'Complete set');
    await _snap(t, 'rest');
    await _tapText(t, 'Complete set');
    await _snap(t, 'cooldown');
    // END WORKOUT asks how it was.
    await _tapText(t, 'End workout');
    await _snap(t, 'rpe_empty');
    await t.tapAt(t.getCenter(find.byType(Slider)) + const Offset(-35, 0));
    await _settle(t);
    await _snap(t, 'rpe_set');
  });

  testWidgets('exercises tab, keypad, superset, ticks, swipe', (t) async {
    final sem = t.ensureSemantics();
    _begin(plan: ['chair_squat', 'glute_bridge', 'push_up'], groups: true);
    await _mount(t, _live());
    await t.tap(find.text('EXERCISES'));
    await _settle(t);
    await _snap(t, 'exercises_start');
    await t.tap(find.text('--').first);
    await _settle(t);
    await t.tap(find.text('5'));
    await _snap(t, 'exercises_keypad');
    await t.tap(find.text('Done'));
    await _settle(t);
    await _tapText(t, 'Complete set');
    await _snap(t, 'exercises_done');
    // The last set of the squat: it folds, the superset after it opens.
    await _tapText(t, 'Complete set');
    await _snap(t, 'exercises_advance');
    await t.tap(find.textContaining('Chair').first);
    await _settle(t);
    // A row swiped left shows its Delete.
    await t.drag(find.bySemanticsLabel(RegExp('^Set 2 done')).first,
        const Offset(-150, 0));
    await _snap(t, 'exercises_swipe');
    sem.dispose();
  });

  testWidgets('coach mark on the exercises tab', (t) async {
    // Prefs keeps its first store: clear the flag on it, not a new one.
    Prefs.setBool(kStrengthExercisesMark, false);
    _begin();
    await _mount(t, _live());
    await t.tap(find.text('EXERCISES'));
    await _snap(t, 'exercises_mark');
  });

  testWidgets('menu and discard', (t) async {
    final sem = t.ensureSemantics();
    _begin(plan: ['glute_bridge']);
    await _mount(t, _live());
    await _tapText(t, 'Complete set');
    await t.tap(find.bySemanticsLabel('More'));
    await _snap(t, 'menu');
    await t.tap(find.text('DISCARD WORKOUT'));
    await _snap(t, 'discard');
    sem.dispose();
  });

  testWidgets('saving and saved', (t) async {
    final saved = ValueNotifier(false);
    await _mount(t, SwSavingPage(saved: saved));
    await t.pump(const Duration(milliseconds: 800));
    await _snap(t, 'saving');
    saved.value = true;
    await _snap(t, 'saved');
  });
}
