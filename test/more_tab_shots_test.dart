// Pictures of the More tab and its tab bar marks, for a person to set beside
// the reference. Skipped unless SHOTS=1: writes build/shots/<name>.png.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

final _on = Platform.environment['SHOTS'] == '1';
final _shot = GlobalKey();

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final family = entry['family'] as String;
    for (final name in [family, if (family == 'Manrope') '.SF Pro Text']) {
      final loader = FontLoader(name);
      for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(f['asset'] as String));
      }
      await loader.load();
    }
  }
}

void main() {
  testWidgets('More tab picture', (t) async {
    await _loadFonts();
    // The reference's phone: 1216 px across at 3.5 px a point.
    t.view.physicalSize = const Size(1216, 2640);
    t.view.devicePixelRatio = 1216 / 347.4;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      key: _shot,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(
                  padding: const EdgeInsets.only(top: 47, bottom: 34),
                  // The owner's phone runs its system text at 85%.
                  textScaler: const TextScaler.linear(.85)),
          child: child!,
        ),
        home: const Scaffold(
            body: ProfileHomeView(tab: true, version: '0.11.2460')),
      ),
    ));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      final b = _shot.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 1216 / 347.4);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/shots/more_tab.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, skip: !_on);
}
