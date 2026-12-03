// Setup's order (the user, 2026-12-03): the device picked on the first page is
// set up right after it; the name, birthday and body come later.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/onboarding/flow_pages.dart';
import 'package:openstrap_edge/ui2/onboarding/flow_parts.dart';
import 'package:openstrap_edge/ui2/onboarding/setup_flow.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const SetupFlow()));
    await t.pumpAndSettle();
  }

  testWidgets('a WHOOP goes straight to choosing the band', (t) async {
    await open(t);
    await t.tap(find.byType(FlowPill));
    await t.pumpAndSettle();
    expect(find.byType(FlowChooseBandView), findsOneWidget);
    expect(find.text('Welcome to Locus!'), findsNothing);
  });

  testWidgets('another device goes straight to the phone\'s health store',
      (t) async {
    await open(t);
    await t.tap(find.byType(FlowLink));
    await t.pumpAndSettle();
    expect(find.byType(FlowHealthView), findsOneWidget);
  });
}
