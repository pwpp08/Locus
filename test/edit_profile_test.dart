import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/ui2/profile/edit_profile_view.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

const _initial = {
  'name': 'Vince Papp', 'first_name': 'Vince', 'last_name': 'Papp',
  'username': 'PappVince', 'sex': 'm', 'birth_date': '2008-08-19',
  'city': 'Mosonmagyarovar', 'country': 'HU',
  'height_cm': 182.0, 'weight_kg': 65.0,
};

Widget _view(void Function(Map<String, dynamic>) onSave,
        {UnitsController? units, double scale = 1}) =>
    MediaQuery(
      data: MediaQueryData(
          size: const Size(412, 1400),
          textScaler: TextScaler.linear(scale)),
      child: MaterialApp(
        theme: buildTheme(),
        home: EditProfileView(
          initial: _initial,
          units: units,
          onSave: (f) async => onSave(f),
        ),
      ),
    );

Future<void> _tall(WidgetTester t) async {
  t.view.physicalSize = const Size(412, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('save is dim until something changes, then saves city and country',
      (t) async {
    await _tall(t);
    Map<String, dynamic>? saved;
    await t.pumpWidget(_view((f) => saved = f));
    await t.pump();
    await t.tap(find.text('SAVE'));
    await t.pump();
    expect(saved, isNull);

    await t.enterText(find.widgetWithText(TextFormField, 'Mosonmagyarovar'), 'Gyor');
    await t.pump();
    await t.tap(find.text('SAVE'));
    await t.pump();
    expect(saved, isNotNull);
    expect(saved!['city'], 'Gyor');
    expect(saved!['country'], 'HU');
    expect(saved!['username'], 'PappVince');
    expect(saved!['height_cm'], 182.0);
    expect(saved!['sex'], 'm');
  });

  testWidgets('gender sheet offers only Man and Woman', (t) async {
    await _tall(t);
    Map<String, dynamic>? saved;
    await t.pumpWidget(_view((f) => saved = f));
    await t.pump();
    await t.tap(find.text('Man'));
    await t.pumpAndSettle();
    expect(find.text('WOMAN'), findsOneWidget);
    expect(find.text('MAN'), findsOneWidget);
    expect(find.text('NON-BINARY'), findsNothing);
    await t.tap(find.text('WOMAN'));
    await t.pump();
    await t.tap(find.text('CONFIRM'));
    await t.pumpAndSettle();
    await t.tap(find.text('SAVE'));
    await t.pump();
    expect(saved!['sex'], 'f');
  });

  testWidgets('units switch converts the boxes and keeps the stored value',
      (t) async {
    await _tall(t);
    final u = UnitsController.seed(UnitSystem.metric);
    Map<String, dynamic>? saved;
    await t.pumpWidget(_view((f) => saved = f, units: u));
    await t.pump();
    await t.tap(find.text('IMPERIAL'));
    await t.pump();
    expect(u.isImperial, isTrue);
    expect(find.text('lb'), findsOneWidget);
    expect(find.text('in'), findsOneWidget);
    // Switching units is not an edit of the profile.
    await t.tap(find.text('SAVE'));
    await t.pump();
    expect(saved, isNull);
  });

  testWidgets('country picker is searchable', (t) async {
    await _tall(t);
    Map<String, dynamic>? saved;
    await t.pumpWidget(_view((f) => saved = f));
    await t.pump();
    await t.tap(find.text('Hungary'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'Search'), 'austr');
    await t.pump();
    expect(find.text('AUSTRALIA'), findsOneWidget);
    expect(find.text('AUSTRIA'), findsOneWidget);
    await t.tap(find.text('AUSTRIA'));
    await t.pumpAndSettle();
    await t.tap(find.text('SAVE'));
    await t.pump();
    expect(saved!['country'], 'AT');
  });

  for (final s in [1.0, 3.1]) {
    testWidgets('no overflow at ${s}x', (t) async {
      await _tall(t);
      await t.pumpWidget(_view((_) {}, scale: s));
      await t.pump();
      expect(t.takeException(), isNull);
    });
  }
}
