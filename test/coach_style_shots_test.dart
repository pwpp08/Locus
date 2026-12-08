// A camera for the coach's look beside the feature-page review. Off unless
// COACH_SHOTS is set:
//
//   COACH_SHOTS=out/dir flutter test test/coach_style_shots_test.dart
@Tags(['snapshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/coach_ask.dart';
import 'package:openstrap_edge/ui2/screens/coach_figures.dart';
import 'package:openstrap_edge/ui2/screens/coach_here.dart';
import 'package:openstrap_edge/ui2/screens/coach_parts.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _env = Platform.environment;

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final family = entry['family'] as String;
    for (final name in [family, if (family == 'Manrope') '.SF Pro Text']) {
      final loader = FontLoader(name);
      for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(f['asset'] as String));
      }
      await loader.load();
    }
  }
}

final _shot = GlobalKey();

const _review =
    'Recovery came in at 67%, a step up on your week. HRV held near 62 ms '
    'and your resting heart rate sat at 54, so tonight an easy evening and '
    'an early bed would keep it climbing.';

const _answer =
    'Your **recovery is 67%**, up from **58%** yesterday. Two things lifted '
    'it: **HRV 62 ms** and a calm **resting heart rate of 54 bpm**.\n\n'
    '- Sleep ran 7 h 42 min, close to your need\n'
    '- Strain yesterday was moderate, 11.4\n\n'
    '> Keep tonight light and aim for bed by 22:30.';

Widget _page(Widget child) => RepaintBoundary(
      key: _shot,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: child,
      ),
    );

Widget _reviewPage() => Scaffold(
      backgroundColor: Colors.transparent,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF283238),
              Color(0xFF1A2227),
              Color(0xFF12161A),
              Color(0xFF0F1317)
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(S.gutter),
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Recovery review',
                    style: TextStyle(color: Colors.white54)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 56,
                  child: CoachPill(
                      sweep: const AlwaysStoppedAnimation(0),
                      analyzing: false,
                      text: _review,
                      side: 56),
                ),
                const SizedBox(height: 24),
                const Text('Analyzing',
                    style: TextStyle(color: Colors.white54)),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 56 * 2.9,
                    height: 56,
                    child: CoachPill(
                        sweep: const AlwaysStoppedAnimation(.3),
                        analyzing: true,
                        side: 56),
                  ),
                ),
              ]),
        ),
      ),
    );

Widget _chatPage() {
  const spec = {
    'type': 'line',
    'title': 'HRV, last 7 days',
    'unit': 'ms',
    'x_labels': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    'series': [
      {
        'name': 'hrv',
        'values': [55, 58, 52, 60, 63, 59, 62]
      }
    ],
  };
  return Scaffold(
    backgroundColor: Colors.transparent,
    body: CoachGround(
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x2, S.x1),
            child: Row(children: [
              const CoachTag('Gemini 2.5 Flash'),
              const Spacer(),
              const SizedBox.square(
                dimension: S.tap,
                child: Icon(LucideIcons.history, size: I.lg, color: C.white),
              ),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
              children: [
                const CoachUserBubble('How is my recovery looking today?'),
                const CoachAnswer(_answer, actions: true, model: 'Flash'),
                const Padding(
                  padding: EdgeInsets.only(bottom: S.x5),
                  child: CoachCard(
                    padding: EdgeInsets.all(S.x3),
                    child: CoachFigure(spec: spec),
                  ),
                ),
                CoachAskCard(
                  question: 'What would you like to focus on?',
                  options: const ['Sleep', 'Training load'],
                  onConfirm: (_) {},
                  onOther: () {},
                ),
              ],
            ),
          ),
          CoachReplyChips(const ['Why did HRV rise?', 'Plan my evening'],
              onTap: (_) {}),
          const SizedBox(height: S.x2),
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x1, S.x4, S.x3),
            child: Row(children: [
              Container(
                width: S.tap + S.x1,
                height: S.tap + S.x1,
                decoration: const BoxDecoration(
                    color: C.coachPlus, borderRadius: R.rLg),
                child:
                    const Icon(LucideIcons.plus, size: I.lg, color: C.white),
              ),
              const SizedBox(width: S.x3),
              const Expanded(
                child: CoachMessageBox(
                  child: Row(children: [
                    Expanded(
                        child: Text('Ask Locus anything',
                            style: TextStyle(color: Colors.white38))),
                    SizedBox.square(
                      dimension: S.tap,
                      child: Icon(LucideIcons.arrowUp,
                          size: I.md, color: Colors.white38),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ),
  );
}

void main() {
  final dir = _env['COACH_SHOTS'];
  final tag = _env['COACH_TAG'] ?? 'before';
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    if (dir != null) await _loadFonts();
  });

  testWidgets('coach style shots', skip: dir == null, (t) async {
    await Prefs.ensureLoaded();
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Directory(dir!).createSync(recursive: true);
    for (final (name, page) in [('review', _reviewPage()), ('chat', _chatPage())]) {
      await t.pumpWidget(_page(page));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final b = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 3);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        return bytes!.buffer.asUint8List();
      });
      File('$dir/${name}_$tag.png').writeAsBytesSync(png!);
      final ex = t.takeException();
      if (ex != null) File('$dir/${name}_$tag.err.txt').writeAsStringSync('$ex');
    }
  });
}
