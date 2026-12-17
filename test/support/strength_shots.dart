// Writes a widget to a PNG at the reference's size (393 x 852 pt, drawn at
// 480 px wide, so it lays over the reference screens 1 : 1). Only when the
// SHOTS_OUT environment variable names a folder.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/theme.dart';

bool _fontsLoaded = false;

/// The app's real fonts, so a shot reads like the device and not like the
/// test engine's block glyphs.
Future<void> loadShotFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
}

String? get shotsOut => Platform.environment['SHOTS_OUT'];

Future<void> shot(WidgetTester t, String name, Widget page,
    {double top = 59, double bottom = 34, double keyboard = 0, int settle = 0,
    double height = 852}) async {
  final out = shotsOut;
  if (out == null) return;
  Directory(out).createSync(recursive: true);
  await loadShotFonts();
  final key = GlobalKey();
  t.view.physicalSize = Size(393, height);
  t.view.devicePixelRatio = 1;
  await t.pumpWidget(RepaintBoundary(
    key: key,
    child: MediaQuery(
      data: MediaQueryData(
          size: Size(393, height),
          padding: EdgeInsets.only(top: top, bottom: bottom),
          viewInsets: EdgeInsets.only(bottom: keyboard)),
      child: MaterialApp(
          debugShowCheckedModeBanner: false, theme: buildTheme(), home: page),
    ),
  ));
  if (settle > 0) {
    for (var i = 0; i < settle; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  } else {
    await t.pumpAndSettle();
  }
  // Let the photos' real file reads finish before the picture is taken.
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
  await t.pump(const Duration(milliseconds: 100));
  final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: 480 / 393);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return bytes!.buffer.asUint8List();
  });
  File('$out/$name.png').writeAsBytesSync(png!);
  t.view.reset();
}
