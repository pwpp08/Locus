import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/coach_parts.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

const _text = '**Recovery is middling and sleep ran short, so keep today easy.**\n'
    'You slept **6h 34m** against **7h 50m**.\n\n'
    '## Recovery | 66%, HRV 48 ms\n'
    'HRV is **48 ms** against your usual **52 ms**, and resting heart rate '
    'was **54 bpm** against **52 bpm**.\n\n'
    '## Sleep | 6h 34m of 7h 50m\n'
    'Efficiency was **91%** with **1h 02m** deep.\n\n'
    '## Tonight | 3 things to do\n'
    '- In bed by **22:45**\n- No caffeine after **14:00**\n- A light stretch';

Widget _app(double scale) => MaterialApp(
      theme: buildTheme(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(S.x4),
            child: CoachAnswer(_text, onRegenerate: () {}),
          ),
        ),
      ),
    );

void main() {
  testWidgets('folds open and close', (t) async {
    await t.pumpWidget(_app(1));
    expect(find.text('Recovery'), findsOneWidget);
    expect(find.text('66%, HRV 48 ms'), findsOneWidget);
    expect(find.textContaining('resting heart rate', findRichText: true),
        findsNothing);
    await t.tap(find.text('Recovery'));
    await t.pumpAndSettle();
    expect(find.textContaining('resting heart rate', findRichText: true),
        findsOneWidget);
    expect(find.text('66%, HRV 48 ms'), findsNothing);
    await t.tap(find.text('Recovery'));
    await t.pumpAndSettle();
    expect(find.textContaining('resting heart rate', findRichText: true),
        findsNothing);
    // The copy and answer-again row stays under the answer.
    expect(find.byTooltip('Answer again'), findsNothing);
    expect(find.bySemanticsLabel('Answer again'), findsOneWidget);
  });

  for (final scale in [1.0, 3.1]) {
    testWidgets('no overflow at ${scale}x, closed and open', (t) async {
      t.view.physicalSize = const Size(390 * 2, 844 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(scale));
      for (final name in ['Recovery', 'Sleep', 'Tonight']) {
        await t.ensureVisible(find.text(name));
        await t.pumpAndSettle();
        await t.tap(find.text(name));
        await t.pumpAndSettle();
      }
      expect(t.takeException(), isNull);
    });
  }
}
