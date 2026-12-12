// Pictures of the AI provider page, for a person to look at. Skipped unless
// SHOTS=1: writes build/coach_shots/<name>.png.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/ui2/screens/coach.dart';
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

Future<void> _shoot(WidgetTester t, String name, {double scroll = 0}) async {
  t.view.physicalSize = const Size(390 * 2, 844 * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(ChangeNotifierProvider<CoachConfig>.value(
    value: CoachConfig(),
    child: RepaintBoundary(
      key: _shot,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(padding: const EdgeInsets.only(top: 47, bottom: 34)),
          child: child!,
        ),
        home: const CoachSetup(),
      ),
    ),
  ));
  await t.pumpAndSettle();
  if (scroll > 0) {
    t.state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(scroll);
    await t.pumpAndSettle();
  }
  await t.runAsync(() async {
    final b = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('build/coach_shots/$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (_on) await _loadFonts();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  testWidgets('shot provider_top', (t) => _shoot(t, 'provider_top'),
      skip: !_on);
  testWidgets('shot provider_bottom',
      (t) => _shoot(t, 'provider_bottom', scroll: 600),
      skip: !_on);
}
