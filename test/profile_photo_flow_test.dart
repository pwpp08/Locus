import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:openstrap_edge/ui2/profile/profile_sheets.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

Uint8List _png() {
  final i = img.Image(width: 400, height: 300);
  img.fill(i, color: img.ColorRgb8(200, 120, 60));
  return Uint8List.fromList(img.encodePng(i));
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('upload cuts the circle and returns an image', (t) async {
    t.view.physicalSize = const Size(412, 892);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Uint8List? cut;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (c) => Scaffold(
          body: Pressable(
            onTap: () async => cut = await AppSheet.open<Uint8List>(c,
                bare: true,
                scroll: true,
                builder: (_) => SetPhotoSheet(bytes: _png())),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Set your photo'), findsOneWidget);
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    await t.tap(find.text('UPLOAD'));
    await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await t.pumpAndSettle();
    expect(cut, isNotNull);
    final out = img.decodeJpg(cut!)!;
    expect(out.width, out.height);
    expect(out.width, greaterThan(300));
  });

  testWidgets('saved screen keeps the picture then shows the tick', (t) async {
    Uint8List? kept;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: PhotoSavedScreen(bytes: _png(), save: (b) async => kept = b),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(kept, isNotNull);
    expect(find.text('DONE'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });
}
