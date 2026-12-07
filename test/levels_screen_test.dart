import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/levels_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

Widget _app(int n, double scale) => MediaQuery(
  data: MediaQueryData(
    size: const Size(390, 844),
    padding: const EdgeInsets.only(top: 47, bottom: 34),
    textScaler: TextScaler.linear(scale),
  ),
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: LevelsScreen(recoveries: n),
  ),
);

void main() {
  setUpAll(loadAppFonts);

  for (final scale in [1.0, 3.1]) {
    for (final n in [0, 43, 3200]) {
      testWidgets('renders at ${scale}x with $n recoveries', (t) async {
        await t.pumpWidget(_app(n, scale));
        await t.pump();
        expect(find.text('LEVELS'), findsOneWidget);
        await t.drag(find.byType(ListView), const Offset(0, -6000));
        await t.pump();
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('help sheet opens', (t) async {
    await t.pumpWidget(_app(43, 1));
    await t.tap(find.text('?'));
    await t.pumpAndSettle();
    expect(find.text('How levels work'), findsWidgets);
    expect(find.textContaining('recovery score'), findsOneWidget);
  });

  testWidgets('captions', (t) async {
    await t.pumpWidget(_app(43, 1));
    expect(find.text('7 more Recoveries to Level 8'), findsOneWidget);
    expect(find.text('First day'), findsOneWidget);
    expect(find.text('LEVEL 7'), findsWidgets);
  });
}
