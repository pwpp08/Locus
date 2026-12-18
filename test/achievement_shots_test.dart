// Pictures of the achievement badges, for a person to set beside the
// references. Skipped unless SHOTS_OUT names a folder.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:math' as math;

import 'package:openstrap_edge/compute/whoop_age.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/ui2/profile/achievement_badge.dart';
import 'package:openstrap_edge/ui2/profile/achievement_rules.dart';
import 'package:openstrap_edge/ui2/profile/achievements.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/strength_shots.dart';

Future<void> _png(WidgetTester t, String name, Widget w, Size size,
    {double dpr = 3}) async {
  final out = shotsOut!;
  Directory(out).createSync(recursive: true);
  await loadShotFonts();
  final key = GlobalKey();
  t.view.physicalSize = size * dpr;
  t.view.devicePixelRatio = dpr;
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: RepaintBoundary(key: key, child: w),
  ));
  await t.pumpAndSettle();
  final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: dpr);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return bytes!.buffer.asUint8List();
  });
  File('$out/$name.png').writeAsBytesSync(png!);
  t.view.reset();
}

/// Two years of made-up days and sessions, for the pictures.
List<Achievement> sample() {
  final r = math.Random(4);
  final series = <String, Map<String, double>>{
    for (final k in kAchievementSeries) k: {},
  };
  final start = DateTime(2025, 1, 1);
  final sessions = <Map<String, dynamic>>[];
  for (var i = 0; i < 715; i++) {
    final d = DateTime(start.year, start.month, start.day + i);
    final day = dayLabelOf(d);
    series['sleep_performance']![day] = (60 + r.nextDouble() * 45).clamp(0, 100);
    series['sleep_consistency']![day] = 70 + r.nextDouble() * 25;
    series['tst_min']![day] = 360 + r.nextDouble() * 200;
    series['recovery']![day] = 20 + r.nextDouble() * 80;
    series['strain']![day] = 6 + r.nextDouble() * 12;
    series['steps']![day] = 4000 + r.nextDouble() * 9000;
    series['worn_min']![day] = 1100 + r.nextDouble() * 300;
    void add(String type, double strain) {
      final t = d.add(const Duration(hours: 18)).millisecondsSinceEpoch ~/ 1000;
      sessions.add({'type': type, 'start_ts': t, 'end_ts': t + 3600, 'strain': strain});
    }
    if (i % 5 == 0) add('Cycling', 11);
    if (i % 23 == 0) add('Running', 12);
    if (i % 140 == 0) add('Weightlifting', 9);
    if (i % 90 == 0) add('Yoga', 4);
  }
  return achievementsOf(
    AchievementInputs(
      series: series,
      sessions: sessions,
      age: const WhoopAgeResult(
        whoopAge: 31.4,
        age: 34.6,
        parts: {
          'sleep_hours': (value: 7.6, target: 8, years: -.6),
          'steps': (value: 8200, target: 10000, years: .3),
          'resting_hr': (value: 52, target: 55, years: -1.1),
        },
      ),
    ),
  );
}

void main() {
  testWidgets('achievement pages', (t) async {
    final all = sample();
    await shot(t, 'ach_grid', AchievementsScreen(achievements: all), height: 3400);
    Achievement by(String id) => all.firstWhere((a) => a.def.id == id);
    await shot(t, 'ach_detail_bronze', AchievementScreen(by('act_cycling')), height: 1100);
    await shot(t, 'ach_detail_common', AchievementScreen(by('rec_charged')), height: 1100);
    await shot(t, 'ach_detail_locked', AchievementScreen(by('sleep_clock')));
    await shot(t, 'ach_detail_years', AchievementScreen(by('hs_resting_hr')));
    await shot(t, 'ach_profile_row',
        Scaffold(backgroundColor: ACH.page, body: Padding(
          padding: const EdgeInsets.all(16),
          child: ProfileAchievements(achievements: all))), height: 300);
  }, skip: shotsOut == null);

  testWidgets('badge sheet', (t) async {
    const tones = [
      (BadgeShape.hexagon, ACH.sleep, ActIcons.mSleepPerf),
      (BadgeShape.shield, ACH.recovery, ActIcons.mRecovery),
      (BadgeShape.diamond, ACH.strain, ActIcons.mStrain),
      (BadgeShape.pebble, ACH.healthspan, ActIcons.mAging),
      (BadgeShape.octagon, ACH.other, ActIcons.mConsistency),
      (BadgeShape.rosette, ACH.activity, ActIcons.cycling),
    ];
    const metals = [
      (ACH.bronze, 2),
      (ACH.silver, 3),
      (ACH.gold, 4),
      (ACH.prism, 5),
      (ACH.red, 0),
    ];
    Widget cell(Widget b) => Padding(padding: const EdgeInsets.all(10), child: b);
    await _png(
      t,
      'ach_badges',
      ColoredBox(
        color: ACH.page,
        child: Column(children: [
          for (final (shape, tone, icon) in tones)
            Row(children: [
              cell(AchievementBadge(shape: shape, tone: tone, glyph: icon, size: 96)),
              for (final (m, s) in metals)
                cell(AchievementBadge(
                    shape: shape, tone: m, glyph: icon, stars: s, seed: s, size: 96)),
              cell(AchievementBadge(shape: shape, tone: tone, locked: true, size: 96)),
            ]),
        ]),
      ),
      const Size(7 * 116, 6 * 116),
    );
  }, skip: shotsOut == null);
}
