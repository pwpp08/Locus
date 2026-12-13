// Pictures of Health Connect setup with several devices in it, for a person
// to look at. Skipped unless SHOTS=1: writes build/shots/hc_<name>.png.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/compute/inputs/source_order.dart';
import 'package:openstrap_edge/ui2/onboarding/flow_pages.dart';
import 'package:openstrap_edge/ui2/profile/data_sources.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

final _on = Platform.environment['SHOTS'] == '1';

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

const List<FoundDevice> _found = [
  (pkg: 'com.sec.android.app.shealth', name: 'Samsung Health', readings: 4120),
  (pkg: 'com.ouraring.oura', name: 'Oura', readings: 2210),
  (pkg: 'com.garmin.android.apps.connectmobile', name: 'Garmin Connect',
      readings: 960),
];

SourceRowData _row(String id, String label, DeviceKind k, {bool on = true}) =>
    (id: id, label: label, icon: DeviceGlyph(k), on: on);

Future<void> _shoot(WidgetTester t, String name, Widget page) async {
  final key = GlobalKey();
  t.view.physicalSize = const Size(1216, 2640);
  t.view.devicePixelRatio = 1216 / 347.4;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
    key: key,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(
            padding: const EdgeInsets.only(top: 47, bottom: 34),
            textScaler: const TextScaler.linear(.85)),
        child: child!,
      ),
      home: page,
    ),
  ));
  // The pages' entry motion, settled without waiting on looping art.
  for (var i = 0; i < 40; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
  expect(t.takeException(), isNull);
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1216 / 347.4);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/shots').createSync(recursive: true);
    File('build/shots/hc_$name.png')
        .writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('the health step', (t) async {
    await _shoot(t, '1_ask', FlowHealthView(onContinue: () {}, onNotSetUp: () {}));
  }, skip: !_on);

  testWidgets('Health Connect not set up', (t) async {
    await _shoot(t, '2_setup',
        FlowHcSetupView(missing: true, onGet: () {}, onLater: () {}));
  }, skip: !_on);

  testWidgets('three devices found', (t) async {
    await _shoot(
        t,
        '3_found',
        FlowCapabilitiesView(
            phone: 'Galaxy S24',
            devices: _found,
            others: const ['Google Fit'],
            onMain: (_) {}));
  }, skip: !_on);

  testWidgets('Data sources with three devices', (t) async {
    final galaxy = _row('hc:com.sec.android.app.shealth', 'Samsung Health',
        DeviceKind.watch);
    final oura = _row('hc:com.ouraring.oura', 'Oura', DeviceKind.ring);
    final garmin = _row('hc:com.garmin.android.apps.connectmobile',
        'Garmin Connect', DeviceKind.watch);
    await _shoot(
        t,
        '4_sources',
        DataSourcesView(lists: {
          SourceUse.sleep: [oura, galaxy, garmin],
          SourceUse.workout: [garmin, galaxy, oura],
          SourceUse.day: [galaxy, oura, garmin],
        }, devices: [
          galaxy,
          oura,
          garmin,
        ]));
  }, skip: !_on);
}
