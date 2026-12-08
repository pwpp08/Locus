// The coach's choice card and the attachment chip: taps, Confirm, Other, the
// answered state, and a render of each.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_files.dart';
import 'package:openstrap_edge/ui2/screens/coach_ask.dart';
import 'package:openstrap_edge/ui2/screens/coach_parts.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

// Renders are written only when SHOTS_OUT names a folder (local review).
final _out = Platform.environment['SHOTS_OUT'];

Widget _host(Widget child, {GlobalKey? key}) => MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: RepaintBoundary(
          key: key,
          child: CoachGround(
            child: Padding(
              padding: const EdgeInsets.all(S.x4),
              child: Align(alignment: Alignment.topCenter, child: child),
            ),
          ),
        ),
      ),
    );

Future<void> _png(WidgetTester t, GlobalKey key, String name) async {
  if (_out == null) return;
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$_out/$name.png').writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('single choice: Confirm waits for a pick, sends it', (t) async {
    t.view.physicalSize = const Size(390 * 2, 520 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    List<String>? got;
    var other = 0;
    await t.pumpWidget(_host(
        CoachAskCard(
          question: 'Which day do you mean?',
          options: const ['Today', 'Yesterday', 'The last 7 days'],
          onConfirm: (p) => got = p,
          onOther: () => other++,
        ),
        key: key));
    await t.tap(find.text('CONFIRM'), warnIfMissed: false);
    expect(got, isNull);
    await t.tap(find.text('TODAY'));
    await t.pump();
    await t.tap(find.text('YESTERDAY'));
    await t.pump();
    await _png(t, key, 'choice_card');
    await t.tap(find.text('CONFIRM'));
    expect(got, ['Yesterday']);
    await t.tap(find.text('OTHER…'));
    await t.pump();
    expect(other, 1);
    expect(find.textContaining('message box'), findsOneWidget);
  });

  testWidgets('multi choice returns every pick, in order', (t) async {
    List<String>? got;
    await t.pumpWidget(_host(CoachAskCard(
      question: 'Which charts?',
      options: const ['Stress', 'Heart rate', 'HRV'],
      multi: true,
      onConfirm: (p) => got = p,
    )));
    await t.tap(find.text('HRV'));
    await t.tap(find.text('STRESS'));
    await t.pump();
    await t.tap(find.text('CONFIRM'));
    expect(got, ['Stress', 'HRV']);
  });

  testWidgets('answered: read-only, shows the choice or their own words',
      (t) async {
    await t.pumpWidget(_host(const CoachAskCard(
      question: 'Which day?',
      options: ['Today', 'Yesterday'],
      answer: ['Today'],
    )));
    expect(find.text('CONFIRM'), findsNothing);
    expect(find.text('OTHER…'), findsNothing);
    await t.pumpWidget(_host(const CoachAskCard(
      question: 'Which day?',
      options: ['Today', 'Yesterday'],
      answer: [],
      other: 'Last Tuesday',
    )));
    expect(find.text('LAST TUESDAY'), findsOneWidget);
    await t.pumpWidget(_host(const CoachAskCard(
      question: 'Which day?',
      options: ['Today', 'Yesterday'],
      answer: [],
    )));
    expect(find.text('No answer given.'), findsOneWidget);
  });

  testWidgets('attachment chips: type icon, name, size; unreadable warns',
      (t) async {
    t.view.physicalSize = const Size(390 * 2, 300 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    var removed = 0;
    await t.pumpWidget(_host(
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const CoachUserBubble('Summarise my blood panel', files: [
            CoachFileChip('Blood panel Dec 2026.pdf', 2400000, CoachFileKind.pdf),
            CoachFileChip('training-log.xlsx', 14000, CoachFileKind.sheet),
          ]),
          Wrap(spacing: S.x2, runSpacing: S.x2, children: [
            CoachFileChipView(
                file: const CoachFileChip('notes.docx', 812, CoachFileKind.word),
                onRemove: () => removed++),
            const CoachFileChipView(
                file: CoachFileChip(
                    'scan.pdf', 90000, CoachFileKind.pdf, 'no text')),
          ]),
        ]),
        key: key));
    expect(find.text('2.3 MB'), findsOneWidget);
    expect(find.text('14 KB'), findsOneWidget);
    expect(find.text('812 B'), findsOneWidget);
    expect(find.text('Could not be read'), findsOneWidget);
    await _png(t, key, 'attachment_chips');
    await t.tap(find.bySemanticsLabel('Remove notes.docx'));
    expect(removed, 1);
  });
}
