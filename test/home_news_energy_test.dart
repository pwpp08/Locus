// Home, 2026-12-13: the "Your Patterns is now in Locus" card (a link that
// opens the page, a cross that puts it away for good) and the energy reserve
// a long press folds to its bar. Renders only when SHOTS_OUT names a folder.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/energy_reserve.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/home/home_energy.dart';
import 'package:openstrap_edge/ui2/screens/home/home_news_card.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';
import 'support/strength_shots.dart';

const _midnight = 1760000000 ~/ 86400 * 86400;

EnergyReserve _reserve() => EnergyReserve(
      level: 55,
      wokeLevel: 80,
      wokeTs: _midnight + 7 * 3600,
      charged: 4,
      drained: 29,
      points: [
        for (var h = 7; h <= 15; h++)
          (_midnight + h * 3600, 80.0 - (h - 7) * 3),
      ],
      activities: const [],
    );

Widget _page(Widget child) => Scaffold(
    body: ListView(padding: const EdgeInsets.all(S.x4), children: [child]));

void main() {
  setUpAll(loadAppFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    Prefs.setBool(kPatternsNewsPref, false);
    Prefs.setBool(kEnergyCompactPref, false);
  });

  testWidgets('the patterns card goes for good with its cross', (t) async {
    await t.pumpWidget(
        MaterialApp(theme: buildTheme(), home: _page(const PatternsNewsCard())));
    expect(find.text('VIEW YOUR PATTERNS'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Hide this card'));
    await t.pump();
    expect(find.text('VIEW YOUR PATTERNS'), findsNothing);
    expect(Prefs.getBool(kPatternsNewsPref, false), isTrue);
  });

  testWidgets('a long press folds the energy reserve to its bar', (t) async {
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: _page(EnergyReserveCard(data: _reserve(), midnight: _midnight))));
    await t.pumpAndSettle();
    expect(find.byType(Scrubber), findsOneWidget);
    await t.longPress(find.text('ENERGY RESERVE'));
    await t.pumpAndSettle();
    await t.tap(find.text('BAR ONLY'));
    await t.pumpAndSettle();
    expect(find.byType(Scrubber), findsNothing);
    expect(find.text('CHARGED'), findsNothing);
    expect(find.text('55%'), findsOneWidget);
    expect(Prefs.getBool(kEnergyCompactPref, false), isTrue);
  });

  testWidgets('renders (SHOTS_OUT only)', (t) async {
    if (shotsOut == null) return;
    await shot(t, 'home_news_card', _page(const PatternsNewsCard()));
    Prefs.setBool(kEnergyCompactPref, true);
    await shot(t, 'energy_compact',
        _page(EnergyReserveCard(data: _reserve(), midnight: _midnight)));
  });
}
