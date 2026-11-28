import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/find_band.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  test('the ring runs from as far as it hears to in the hand', () {
    expect(findProximity(-110), 0);
    expect(findProximity(-95), 0);
    expect(findProximity(-70), .5);
    expect(findProximity(-30), 1);
    expect(findWords(findProximity(-90)), 'Far away');
    expect(findWords(findProximity(-48)), 'Right next to you');
  });

  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: w));
    await t.pumpAndSettle();
  }

  testWidgets('near: the words, the signal and the buzz', (t) async {
    var buzzed = 0;
    await pump(t, FindBandView(dbm: -50, onBuzz: () => buzzed++));
    expect(find.text('Right next to you'), findsOneWidget);
    expect(find.text('-50 dBm'), findsOneWidget);
    await t.tap(find.text('BUZZ MY BAND'));
    expect(buzzed, 1);
  });

  testWidgets('out of range says so and cannot buzz', (t) async {
    await pump(t, const FindBandView(connected: false));
    expect(find.text('Not in range'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
