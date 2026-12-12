// The Strava flow photographed on a 390 × 844 phone, to lay beside its
// reference (Whoop/refs/strava_flow). A camera, not a golden: off by default.
//
//   SHOTS=1 flutter test test/strava_shots_test.dart
//
// PNGs land in build/strava_shots/<name>.png (480 px wide).
@Tags(['snapshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/import/strava_import.dart';
import 'package:openstrap_edge/ui2/profile/strava_screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ratio = 480 / 390;
final _on = Platform.environment['SHOTS'] == '1';
final _shot = GlobalKey();

class _Mem implements TokenStore {
  _Mem(this.m);
  final Map<String, String> m;
  @override
  Future<String?> read(String k) async => m[k];
  @override
  Future<void> write(String k, String v) async => m[k] = v;
  @override
  Future<void> delete(String k) async => m.remove(k);
}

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
  setUpAll(() async {
    if (_on) await _loadFonts();
  });

  Future<void> shoot(WidgetTester t, String name, Widget screen) async {
    SharedPreferences.setMockInitialValues({
      'strava_share_on': true,
      'strava_share_types': ['running', 'walking', 'cycling', 'yoga'],
    });
    await t.binding.setSurfaceSize(const Size(390, 844));
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(RepaintBoundary(
      key: _shot,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(padding: const EdgeInsets.only(top: 59, bottom: 34)),
          child: child!,
        ),
        home: screen,
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.runAsync(() async {
      final b =
          _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: _ratio);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('build/strava_shots/$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  StravaAccount acct({bool on = false}) => StravaAccount(
        store: _Mem({
          if (on) 'strava_refresh': 'r',
          if (on) 'strava_scope': 'activity:read,activity:write',
        }),
      );

  testWidgets('shot integrations', (t) async {
    await shoot(
        t,
        'integrations',
        IntegrationsScreen(
          storeName: 'Health Connect',
          healthStore: const SizedBox(),
          account: acct(),
        ));
  }, skip: !_on);
  testWidgets('shot strava_intro', (t) async {
    await shoot(t, 'strava_intro', StravaScreen(account: acct()));
  }, skip: !_on);
  testWidgets('shot strava_connected', (t) async {
    await shoot(t, 'strava_connected', StravaScreen(account: acct(on: true)));
  }, skip: !_on);
  testWidgets('shot strava_pick', (t) async {
    await shoot(t, 'strava_pick',
        const StravaActivitiesScreen(initial: {'running', 'cycling'}));
  }, skip: !_on);
}
