// Setup's order (the user, 2026-12-17): the story opens setup and ends on
// "Your turn". Each of its three ways writes the profile first, then goes on:
// Set up Locus to the band, "I already have data" to the phone's health
// store, "Try it without a band" to the account with no device at all.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/onboarding/flow_parts.dart';
import 'package:openstrap_edge/ui2/onboarding/profile_setup.dart';
import 'package:openstrap_edge/ui2/onboarding/setup_flow.dart';
import 'package:openstrap_edge/ui2/onboarding/story.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/strength_shots.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const SetupFlow()));
    await t.pumpAndSettle();
  }

  testWidgets('setup opens on the story and Continue walks it', (t) async {
    await open(t);
    expect(find.byType(FlowStoryView), findsOneWidget);
    for (final title in ['You sleep.', 'You wake.', 'You move.', 'Your turn.']) {
      await t.tap(find.text('CONTINUE'));
      await t.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('SET UP LOCUS'), findsOneWidget);
    expect(find.text('EXAMPLE'), findsNothing,
        reason: 'the last page has no dial');
  });

  testWidgets('Skip goes to Your turn', (t) async {
    await open(t);
    await t.tap(find.byType(FlowCorner));
    await t.pumpAndSettle();
    expect(find.text('Your turn.'), findsOneWidget);
  });

  testWidgets('every way in starts with the profile', (t) async {
    for (final way in ['SET UP LOCUS', 'I already have data',
        'Try it without a band']) {
      await t.pumpWidget(const SizedBox());
      await open(t);
      await t.tap(find.byType(FlowCorner));
      await t.pumpAndSettle();
      await t.tap(find.text(way));
      await t.pumpAndSettle();
      // The profile page reads AppState, which this test does not build;
      // that it was reached is the point.
      expect(t.takeException(), isA<Exception>());
      expect(find.byType(ProfileSetupScreen), findsOneWidget, reason: way);
    }
  });

  testWidgets('renders (SHOTS_OUT only)', (t) async {
    if (shotsOut == null) return;
    for (var i = 0; i < 5; i++) {
      await shot(t, 'story_$i',
          FlowStoryView(animate: false, initialPage: i), settle: 20);
    }
  });
}
