// A picture of the labs empty card, for a person to set beside the
// reference. Skipped unless SHOTS=1: writes build/shots/labs_card.png.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/ui2/hormonal/health_cards.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

final _on = Platform.environment['SHOTS'] == '1';
final _shot = GlobalKey();

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final family = entry['family'] as String;
    final loader = FontLoader(family);
    for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
}

void main() {
  testWidgets('labs card picture', (t) async {
    await _loadFonts();
    const dpr = 3.055;
    t.view.physicalSize = const Size(1215, 760);
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (c, child) => MediaQuery(
        // The owner's phone runs its system text at 85%.
        data: MediaQuery.of(c)
            .copyWith(textScaler: const TextScaler.linear(.85)),
        child: child!,
      ),
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 15.7, 18, 0),
            child: RepaintBoundary(
              key: _shot,
              child: const ColoredBox(
                color: Color(0xFF151B1F),
                child: SizedBox(width: 1103 / dpr, child: LabsEmptyCard()),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      final b = _shot.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: dpr);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/shots/labs_card.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, skip: !_on);
}
