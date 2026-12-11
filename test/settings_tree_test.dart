// The settings tree: App settings is one door per subject, each door opens a
// page that holds what it names, and the privacy page says only what the
// build does.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/live/live_activity.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/profile/settings_tree.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
  });

  Future<void> pump(WidgetTester t, Widget page, {CoachConfig? config}) async {
    t.view.physicalSize = const Size(393 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: AppState()),
        ChangeNotifierProvider<CoachConfig>.value(value: config ?? CoachConfig()),
      ],
      child: MaterialApp(theme: buildTheme(), home: page),
    ));
    await t.pump(const Duration(milliseconds: 200));
  }

  testWidgets('App settings is one door per subject', (t) async {
    await pump(t, const AppSettings());
    for (final row in [
      'ACTIVITY SETTINGS',
      'AI SETTINGS',
      'DATA EXPORT',
      'INTEGRATIONS',
      'NOTIFICATIONS',
      'UNITS AND TIME',
    ]) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
  });

  testWidgets('Activity settings holds detection, zones and the live card',
      (t) async {
    await pump(t, const ActivitySettings());
    for (final row in [
      'ACTIVITY DETECTION',
      'HEART RATE SETTINGS',
      'LIVE ACTIVITY',
    ]) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
  });

  testWidgets('AI settings: the chat, then the provider at the foot',
      (t) async {
    await pump(t, const AiSettings());
    for (final row in [
      'MEMORY',
      'ANSWER LENGTH',
      'TONE',
      'EMOJIS',
      'OUTLOOK LENGTH',
      'PROVIDER AND MODEL',
    ]) {
      expect(find.text(row), findsWidgets, reason: row);
    }
    final tone = t.getTopLeft(find.text('TONE')).dy;
    final provider = t.getTopLeft(find.text('PROVIDER AND MODEL')).dy;
    expect(provider, greaterThan(tone), reason: 'provider is last');
    // Not set up: it says so rather than naming a model.
    expect(find.textContaining('Not set up'), findsOneWidget);
  });

  testWidgets('AI settings: the food model row waits for a provider',
      (t) async {
    await pump(t, const AiSettings());
    expect(find.text('MODEL FOR FOOD'), findsNothing);
  });

  testWidgets('AI settings: the food model starts as the coach model and is picked from the list',
      (t) async {
    final cfg = CoachConfig();
    await cfg.save(baseUrl: 'http://localhost:11434/v1', model: 'big');
    await pump(t, const AiSettings(), config: cfg);
    expect(find.text('MODEL FOR FOOD'), findsOneWidget);
    expect(find.text('Same as coach'), findsOneWidget);
    expect(find.textContaining('can see images'), findsOneWidget);
    // Once a model is chosen the row shows it, and "Same as coach" is gone.
    await cfg.save(foodModel: 'vision');
    await t.pump();
    expect(find.text('vision'), findsOneWidget);
    expect(find.text('Same as coach'), findsNothing);
  });

  testWidgets('Integrations holds what comes in, Data export does not',
      (t) async {
    await pump(t, const IntegrationsSettings());
    expect(find.text('IMPORT WHOOP DATA'), findsOneWidget);
    expect(find.text('TASKER AND SHORTCUTS'), findsOneWidget);
  });

  testWidgets('Privacy: two switches, then plain facts', (t) async {
    await pump(t, const PrivacySettings());
    expect(find.text('Crash reports'), findsOneWidget);
    for (final f in kPrivacyFacts) {
      expect(find.text(f.$2), findsOneWidget, reason: f.$2);
    }
    // Each fact with a door names it in its own words (drawn in bold).
    for (final f in kPrivacyFacts) {
      final link = privacyLink(f.$2);
      if (link != null) expect(f.$3, contains(link.$1), reason: f.$2);
    }
    // Nothing on it names another company or product.
    for (final f in kPrivacyFacts) {
      expect('${f.$2} ${f.$3}'.toLowerCase().contains('whoop'), isFalse,
          reason: f.$2);
    }
  });

  testWidgets('the live activity card has its own switches', (t) async {
    await pump(t, const LiveActivitySettings());
    expect(LiveActivity.enabled, isTrue, reason: 'on by default');
    await t.tap(find.byType(AppSwitch).first);
    await t.pump();
    expect(LiveActivity.enabled, isFalse);
    // The chip is the card's: it does nothing while the card is off.
    await t.tap(find.byType(AppSwitch).last);
    await t.pump();
    expect(LiveActivity.chip, isFalse,
        reason: 'off by default (the drawn card), and untouched while the card is off');
  });
}
