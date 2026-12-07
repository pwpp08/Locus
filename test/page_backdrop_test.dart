// The page backdrop and the card veil (measured off the reference), the My
// dashboard cards' flat fill and radius, and the stress card's scrub header.
// BACKDROP_OUT=<folder> also writes PNGs of a page for comparing.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home/home_calibrating.dart';
import 'package:openstrap_edge/ui2/screens/home/home_dashboard_edit.dart';
import 'package:openstrap_edge/ui2/screens/stress_monitor.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

BoxDecoration _veil(WidgetTester t, Finder f) {
  final box = t.widget<Container>(
      find.descendant(of: f, matching: find.byType(Container)).first);
  return box.decoration! as BoxDecoration;
}

void main() {
  final out = Platform.environment['BACKDROP_OUT'];
  setUpAll(loadAppFonts);

  test('the backdrop falls from #283238 to #0F1317 down the screen', () {
    final g = PageBackdrop.gradient;
    expect(g.colors.first, const Color(0xFF283238));
    expect(g.colors.last, const Color(0xFF0F1317));
    expect(g.begin, Alignment.topCenter);
    expect(g.end, Alignment.bottomCenter);
    expect(g.stops!.length, g.colors.length);
  });

  testWidgets('an ordinary card is a flat 5 % veil, a dashboard card 10 %',
      (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Column(children: [
        const Surface(key: Key('plain'), child: Text('a')),
        PanelScope(
          tone: PanelTone.lift,
          child: const Surface(key: Key('lift'), child: Text('b')),
        ),
      ]),
    ));
    final plain = _veil(t, find.byKey(const Key('plain')));
    final lift = _veil(t, find.byKey(const Key('lift')));
    expect(plain.gradient, isNull);
    expect(lift.gradient, isNull);
    expect(plain.color!.a, closeTo(.05, .005));
    expect(lift.color!.a, closeTo(.10, .005));
    expect(plain.borderRadius, R.rCard);
    expect(lift.borderRadius, R.rCard);
  });

  testWidgets('My dashboard cards are flat, lifted and 12 across the corner',
      (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: DashboardGrid(items: [
          DashItem('a', const Surface(key: Key('card'), child: Text('card'))),
        ]),
      ),
    ));
    final d = _veil(t, find.byKey(const Key('card')));
    expect(d.gradient, isNull);
    expect(d.color!.a, closeTo(.10, .005));
    expect(d.borderRadius, R.rCard);
    expect(R.card, 12);
  });

  testWidgets('scrubbing the home stress line reads that minute, lift returns',
      (t) async {
    final scores = <double?>[
      for (var i = 0; i < 600; i++) i < 300 ? 0.5 : 2.5,
    ];
    final data = StressMonitorData(
      day: '2026-07-23',
      scores: scores,
      baseline: null,
    );
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: HomeStressCard(
            data: data,
            onOpen: () {},
            now: DateTime(2026, 7, 23, 10, 0),
          ),
        ),
      ),
    ));
    expect(find.text('Last updated 9:59 AM'), findsOneWidget);
    expect(find.text('2.5'), findsOneWidget);
    final line = find.byType(ScrubLine);
    final box = t.getRect(line);
    // Near the left of the plot: a minute well before 300 (score 0.5).
    final g = await t.startGesture(Offset(box.left + box.width * .3, box.center.dy));
    await t.pump(const Duration(milliseconds: 500));
    await g.moveBy(const Offset(2, 0));
    await t.pump();
    expect(find.textContaining('Last updated'), findsNothing);
    expect(find.text('0.5'), findsOneWidget);
    await g.up();
    await t.pump();
    expect(find.text('Last updated 9:59 AM'), findsOneWidget);
    expect(find.text('2.5'), findsOneWidget);
  });

  testWidgets('renders a page over the backdrop', (t) async {
    if (out == null) return;
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(412, 892) * 2;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: Scaffold(
          body: SafeArea(
            child: DashboardGrid(items: [
              for (final n in [
                'TIME IN BED',
                'RESTING HEART RATE',
                'DAY STRAIN',
                'HEART RATE VARIABILITY',
                'HOURS VS. NEEDED',
                'AVERAGE HEART RATE',
                'CALORIES',
                'STEPS',
              ])
                DashItem(
                  n,
                  Surface(
                      pad: const EdgeInsets.all(S.x5),
                      child: SizedBox(
                          height: 44,
                          child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(n,
                                  style: F.cap.copyWith(color: const P().ink))))),
                ),
            ]),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 200));
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final png = await t.runAsync(() async {
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      return d!.buffer.asUint8List();
    });
    File('$out/after_dashboard.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!);
  });
}
