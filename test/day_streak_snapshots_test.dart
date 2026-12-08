// Writes PNGs of the streak page (42, 1000 and 3000 days, frozen) and the Home
// header badge, for comparing with the references. Off unless STREAK_OUT names
// a folder.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/day_streak.dart';
import 'package:openstrap_edge/ui2/profile/day_streak_screen.dart';
import 'package:openstrap_edge/ui2/profile/day_streak_share.dart';
import 'package:openstrap_edge/ui2/screens/home/home_header.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

String _l(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

final _today = DateTime(2026, 7, 23, 12); // a Thursday

DayStreak _run(int n) => dayStreakFrom({
  for (var i = 0; i < n; i++) _l(_today.subtract(Duration(days: i))): 900.0,
}, _today);

/// 122 days, then Thursday missed: frozen on Friday.
DayStreak _frozen() {
  final fri = DateTime(2026, 7, 24, 12);
  return dayStreakFrom({
    for (var i = 2; i < 124; i++) _l(fri.subtract(Duration(days: i))): 900.0,
  }, fri);
}

void main() {
  final out = Platform.environment['STREAK_OUT'];
  setUpAll(() async {
    await loadAppFonts();
    // The icon face, so the pictures show real glyphs (the pub cache path is
    // this machine's; the test is opt-in).
    final f = File('C:/pc/hosted/pub.dev/lucide_icons_flutter-3.1.17/assets/'
        'build_font/LucideVariable-w300.ttf');
    if (out != null && f.existsSync()) {
      final l = FontLoader('packages/lucide_icons_flutter/Lucide300')
        ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      await l.load();
    }
  });

  Future<void> shot(WidgetTester t, String name, Widget w, Size size) async {
    t.view.devicePixelRatio = 3;
    t.view.physicalSize = size * 3;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: EdgeInsets.only(top: size.width > 400 ? 62 : 59, bottom: 34),
        ),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: w,
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 200));
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final png = await t.runAsync(() async {
      final img = await b.toImage(pixelRatio: 3);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      return d!.buffer.asUint8List();
    });
    File('$out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!);
  }

  // Each reference is a different phone: the frozen page and the Home header
  // were 393 pt wide, the orange and gold pages 402.
  for (final (name, s, size) in [
    ('s42', _run(42), const Size(402, 874)),
    ('s1000', _run(1000), const Size(402, 874)),
    ('s3000', _run(3000), const Size(402, 874)),
    ('frozen', _frozen(), const Size(393, 852)),
  ]) {
    testWidgets('snapshot $name', skip: out == null, (t) async {
      await shot(t, name, DayStreakScreen(streak: s), size);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('snapshot big flames', skip: out == null, (t) async {
    await shot(
      t,
      'flames',
      Scaffold(
        backgroundColor: SK.ground,
        body: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final tier in FlameTier.values) ...[
                CustomPaint(
                  size: Size(150 * tier.aspect, 150),
                  painter: FlamePainter(tier: tier, glow: true),
                ),
                const SizedBox(width: 20),
              ],
            ],
          ),
        ),
      ),
      const Size(1000, 200),
    );
    expect(t.takeException(), isNull);
  });

  for (final (name, s) in [('share42', _run(42)), ('share3000', _run(3000))]) {
    testWidgets('snapshot $name', skip: out == null, (t) async {
      const size = Size(390, 844);
      t.view.devicePixelRatio = 3;
      t.view.physicalSize = size * 3;
      addTearDown(t.view.reset);
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(
        key: key,
        child: MediaQuery(
          data: const MediaQueryData(
              size: size, padding: EdgeInsets.only(top: 47, bottom: 34)),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: Builder(
              builder: (c) => Scaffold(
                backgroundColor: SK.ground,
                body: Center(
                  child: TextButton(
                    onPressed: () => showDayStreakShare(c, s),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 3);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        return d!.buffer.asUint8List();
      });
      File('$out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('snapshot home badge', skip: out == null, (t) async {
    await shot(
      t,
      'home',
      Scaffold(
        backgroundColor: SK.ground,
        body: Padding(
          padding: const EdgeInsets.fromLTRB(S.x4, 42, S.x4, 0),
          child: SizedBox(
            height: S.tap,
            child: Stack(alignment: Alignment.center, children: [
              Align(
                alignment: Alignment.centerLeft,
                child: HomeAvatar(streak: _run(74)),
              ),
              Center(
                child: DayPager(
                  day: 'Today',
                  today: 'Today',
                  days: const ['Today'],
                  onDay: (_) {},
                  onCalendar: () {},
                ),
              ),
            ]),
          ),
        ),
      ),
      const Size(393, 200),
    );
    expect(t.takeException(), isNull);
  });
}
