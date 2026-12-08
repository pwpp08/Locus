// Setup's two optional questions: the country, then the city. Both skip
// without storing anything; what they store is what the profile header reads.
// Renders are written only when SHOTS_OUT names a folder (local review).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/onboarding/profile_setup.dart';
import 'package:openstrap_edge/ui2/profile/my_profile.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> phone(WidgetTester t, Widget page) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: page));
    await t.pumpAndSettle();
  }

  Future<void> next(WidgetTester t) async {
    await t.tap(find.text('NEXT'), warnIfMissed: false);
    await t.pumpAndSettle();
  }

  testWidgets('the country list filters and a tap selects', (t) async {
    Map<String, dynamic>? got;
    await phone(t, CountryPage(onDone: (f) => got = f, onSkip: () {}));
    expect(find.text('AFGHANISTAN'), findsOneWidget);
    // Next holds until something is chosen.
    await next(t);
    expect(got, isNull);

    await t.enterText(find.byType(TextField), 'Uni');
    await t.pumpAndSettle();
    expect(find.text('AFGHANISTAN'), findsNothing);
    expect(find.text('UNITED KINGDOM'), findsOneWidget);
    expect(find.text('UNITED STATES'), findsOneWidget);
    expect(find.text('🇬🇧'), findsOneWidget);

    await t.tap(find.text('UNITED STATES'));
    await t.pumpAndSettle();
    await next(t);
    expect(got, {'country': 'US'});
  });

  testWidgets('skipping the country stores nothing', (t) async {
    Map<String, dynamic>? got;
    var skipped = 0;
    await phone(
        t, CountryPage(onDone: (f) => got = f, onSkip: () => skipped++));
    await t.tap(find.text('SKIP'));
    await t.pumpAndSettle();
    expect(skipped, 1);
    expect(got, isNull);
  });

  testWidgets('the city is what is typed, once it is picked', (t) async {
    Map<String, dynamic>? got;
    await phone(t, CityPage(onDone: (f) => got = f, onSkip: () {}));
    await t.enterText(find.byType(TextField), 'Györ');
    await t.pumpAndSettle();
    expect(find.text('GYÖR'), findsOneWidget);
    // Typed but not picked: Next still holds.
    await next(t);
    expect(got, isNull);
    await t.tap(find.text('GYÖR'));
    await t.pumpAndSettle();
    await next(t);
    expect(got, {'city': 'Györ'});
  });

  testWidgets('skipping the city stores nothing', (t) async {
    var skipped = 0;
    Map<String, dynamic>? got;
    await phone(
        t, CityPage(onDone: (f) => got = f, onSkip: () => skipped++));
    await t.tap(find.text('SKIP'));
    await t.pumpAndSettle();
    expect(skipped, 1);
    expect(got, isNull);
  });

  testWidgets('the whole flow stores country and city together', (t) async {
    Map<String, dynamic>? saved;
    await phone(
        t,
        ProfileSetupView(
            page: 4,
            initial: const {'first_name': 'Max', 'sex': 'm'},
            onSave: (f) async => saved = f));
    await t.enterText(find.byType(TextField), 'Hung');
    await t.pumpAndSettle();
    await t.tap(find.text('HUNGARY'));
    await t.pumpAndSettle();
    await next(t);
    expect(find.text('Which City Do You Live In?'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Budapest');
    await t.pumpAndSettle();
    await t.tap(find.text('BUDAPEST'));
    await t.pumpAndSettle();
    await next(t);
    expect(saved!['country'], 'HU');
    expect(saved!['city'], 'Budapest');
  });

  test('the profile line shows City, CC or the country name', () {
    final today = DateTime(2026, 12, 8);
    expect(profileLine({'username': 'a', 'city': 'Gyor', 'country': 'HU'}, today),
        '@a • Gyor, HU');
    expect(profileLine({'username': 'a', 'country': 'HU'}, today),
        '@a • Hungary');
    expect(profileLine({'username': 'a'}, today), '@a');
  });

  testWidgets('renders (SHOTS_OUT only)', (t) async {
    final out = Platform.environment['SHOTS_OUT'];
    if (out == null) return;
    Directory(out).createSync(recursive: true);
    final cases = <String, (Widget, double)>{
      'country_empty': (CountryPage(onDone: (_) {}, onSkip: () {}), 0),
      'country_search': (
        CountryPage(onDone: (_) {}, onSkip: () {}, query: 'Uni'),
        300
      ),
      'country_selected': (
        CountryPage(
            onDone: (_) {},
            onSkip: () {},
            query: 'Uni',
            initial: const {'country': 'US'}),
        0
      ),
      'city_empty': (CityPage(onDone: (_) {}, onSkip: () {}), 0),
      'city_typed': (CityPage(onDone: (_) {}, onSkip: () {}, query: 'Bud'), 0),
      'city_selected': (
        CityPage(onDone: (_) {}, onSkip: () {}, initial: const {'city': 'Budapest'}),
        0
      ),
    };
    for (final e in cases.entries) {
      final key = GlobalKey();
      t.view.physicalSize = const Size(393, 852);
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(RepaintBoundary(
        key: key,
        child: MediaQuery(
          data: MediaQueryData(
              size: const Size(393, 852),
              padding: const EdgeInsets.only(top: 40),
              viewInsets: EdgeInsets.only(bottom: e.value.$2)),
          child: MaterialApp(theme: buildTheme(), home: e.value.$1),
        ),
      ));
      await t.pumpAndSettle();
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 1.5);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        return bytes!.buffer.asUint8List();
      });
      File('$out/${e.key}.png').writeAsBytesSync(png!);
    }
    t.view.reset();
  });
}
