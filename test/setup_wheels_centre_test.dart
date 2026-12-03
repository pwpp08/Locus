// The setup wheels sit where the eye expects them on any phone (the user,
// 2026-12-03): height and weight centred under IMPERIAL and METRIC, the
// birthday's three wheels centred and whole on a narrow screen; the name
// page keeps its size with the keyboard up.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/onboarding/profile_setup.dart';
import 'package:openstrap_edge/ui2/onboarding/setup_parts.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void _view(WidgetTester t, double width) {
  t.view.physicalSize = Size(width * 3, 860 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

void main() {
  for (final width in [360.0, 393.0, 430.0]) {
    testWidgets('height and weight under their halves at $width dp',
        (t) async {
      _view(t, width);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: BodyPage(onDone: (_) {}),
      ));
      await t.pumpAndSettle();
      final imperial = t.getCenter(find.text('IMPERIAL')).dx;
      final metric = t.getCenter(find.text('METRIC')).dx;
      expect(t.getCenter(find.text('HEIGHT')).dx, closeTo(imperial, 1));
      expect(t.getCenter(find.text('WEIGHT')).dx, closeTo(metric, 1));
      expect(t.getCenter(find.text('170 cm')).dx, closeTo(imperial, 1));
      expect(t.getCenter(find.text('70 kg')).dx, closeTo(metric, 1));
    });

    testWidgets('the birthday wheels are centred and whole at $width dp',
        (t) async {
      _view(t, width);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: BirthdayPage(onDone: (_) {}, now: DateTime(2026, 12, 3)),
      ));
      await t.pumpAndSettle();
      final wheels = find.byType(SetupWheel);
      final left = t.getTopLeft(wheels.first).dx;
      final right = t.getTopRight(wheels.last).dx;
      final row = t.getRect(find.byType(SetupWheels));
      expect(left, greaterThanOrEqualTo(row.left));
      expect(right, lessThanOrEqualTo(row.right));
      expect(left - row.left, closeTo(row.right - right, 1));
    });
  }

  testWidgets('the name page keeps its size with the keyboard up', (t) async {
    _view(t, 360);
    t.view.physicalSize = const Size(360 * 3, 640 * 3);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: NamePage(onDone: (_) {}),
    ));
    await t.pumpAndSettle();
    final field = find.byType(TextField).first;
    await t.tap(field);
    await t.pump();
    final before = t.getRect(field).height;
    t.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    await t.pumpAndSettle();
    expect(t.getRect(field).height, closeTo(before, .5));
    expect(find.text('Welcome to Locus!'), findsOneWidget);
  });
}
