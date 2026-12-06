// The food camera. The plugin itself needs a phone, so this pins what does not:
// a still is shrunk to something small and upright, the page says plainly when
// there is no camera, and it offers the four modes.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/nutrition/food_camera.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);
  // The test host has no camera plugin; say there are none.
  setUp(() => foodCameraList = () async => const []);

  group('shrinkPhoto', () {
    Uint8List jpeg(int w, int h) => Uint8List.fromList(
        img.encodeJpg(img.Image(width: w, height: h), quality: 90));

    test('a wide still keeps its shape and loses its size', () {
      final out = img.decodeJpg(shrinkPhoto(jpeg(3000, 2000)))!;
      expect(out.width, kFoodPhotoEdge);
      expect(out.height, closeTo(kFoodPhotoEdge * 2 / 3, 1));
    });

    test('a tall still is limited on its tall side', () {
      final out = img.decodeJpg(shrinkPhoto(jpeg(1500, 3000)))!;
      expect(out.height, kFoodPhotoEdge);
      expect(out.width, closeTo(kFoodPhotoEdge / 2, 1));
    });

    test('a small picture is not blown up', () {
      final out = img.decodeJpg(shrinkPhoto(jpeg(400, 300)))!;
      expect([out.width, out.height], [400, 300]);
    });

    test('bytes that are not a picture come back untouched', () {
      final junk = Uint8List.fromList([1, 2, 3]);
      expect(shrinkPhoto(junk), junk);
    });
  });

  group('FoodShot', () {
    test('a photo is a plate unless it says it is a label', () {
      final b = Uint8List.fromList([1]);
      expect(FoodShot.photo(b).label, isFalse);
      expect(FoodShot.photo(b, label: true).label, isTrue);
      expect(FoodShot.photo(b).kind, FoodShotKind.photo);
      expect(const FoodShot.barcode('123').code, '123');
      expect(const FoodShot.barcode('123').kind, FoodShotKind.barcode);
    });
  });

  group('the page', () {
    Future<void> open(WidgetTester t, {double scale = 1}) async {
      t.view.physicalSize = const Size(390 * 3, 844 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => openFoodCamera(c),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    testWidgets('the four mode chips and the close button render',
        (t) async {
      await open(t);
      for (final m in ['Scan food', 'Barcode', 'Food label']) {
        expect(find.text(m), findsOneWidget);
      }
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      expect(find.bySemanticsLabel('Open gallery'), findsOneWidget);
    });

    testWidgets('no camera on this device is said plainly, with the gallery '
        'as the way out', (t) async {
      await open(t);
      expect(find.text('The camera did not start'), findsOneWidget);
      expect(find.text('CHOOSE FROM GALLERY'), findsOneWidget);
      // No flash button without a camera.
      expect(find.bySemanticsLabel('Flash off'), findsNothing);
    });

    testWidgets('the tips pager shows once and the ? button reopens it',
        (t) async {
      SharedPreferences.setMockInitialValues({});
      await Prefs.ensureLoaded();
      await open(t);
      expect(find.text('Get the best scan'), findsOneWidget);
      await t.tap(find.text('NEXT'));
      await t.pumpAndSettle();
      expect(find.text('For highest accuracy'), findsOneWidget);
      await t.tap(find.text('SCAN NOW'));
      await t.pumpAndSettle();
      expect(find.text('Get the best scan'), findsNothing);
      expect(Prefs.getBool(kCamTipsSeen, false), isTrue);
      await t.tap(find.bySemanticsLabel('Scanning tips'));
      await t.pumpAndSettle();
      expect(find.text('Get the best scan'), findsOneWidget);
    });

    testWidgets('close pops the page with nothing', (t) async {
      await open(t);
      await t.tap(find.bySemanticsLabel('Close'));
      await t.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('the chips and message do not overflow at 3.1x text',
        (t) async {
      await open(t, scale: 3.1);
      expect(t.takeException(), isNull);
    });
  });
}
