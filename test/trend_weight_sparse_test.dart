// Weight is logged on some days only. Trend View must draw every logged day
// (a dot each), join them across the empty days, and give every month with a
// reading its average. Set TREND_SHOTS to a folder to also write W / M / 6M
// PNGs of it.
@Tags(['snapshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _today = '2026-12-08';
final _out = Platform.environment['TREND_SHOTS'];

/// Days back from today with a weight, newest first, and the figure.
const _logged = <int, double>{
  0: 69.4,
  2: 69.9,
  6: 70.3,
  11: 70.1,
  19: 70.8,
  27: 71.0,
  33: 71.2,
  40: 71.0,
  55: 71.6,
  90: 72.1,
  120: 72.4,
};

class _Loader extends TrendLoader {
  _Loader() : super(null);

  @override
  Future<Map<String, double>> daily(TrendMetric m) async => {
        for (final e in _logged.entries) shiftDay(_today, -e.key): e.value,
      };

  @override
  Future<String?> firstDay() async => shiftDay(_today, -400);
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

final _shot = GlobalKey();

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    if (_out != null) await _loadFonts();
  });

  test('weight bars carry every logged day of the month', () {
    final daily = {
      for (final e in _logged.entries) shiftDay(_today, -e.key): e.value,
    };
    final bars = trendBars(kWeightTrend, daily, TrendRange.month, _today);
    expect(bars.length, 30);
    expect(bars.where((b) => b.v != null).length,
        _logged.keys.where((d) => d < 30).length);
  });

  testWidgets('weight W, M and 6M draw all readings', (t) async {
    await Prefs.ensureLoaded();
    t.view.physicalSize = const Size(393 * 3, 883 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    if (_out != null) Directory(_out!).createSync(recursive: true);

    await t.pumpWidget(RepaintBoundary(
      key: _shot,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: TrendViewScreen(
            key: UniqueKey(),
            initial: 'weight',
            today: _today,
            loader: _Loader()),
      ),
    ));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }

    Future<void> shoot(String name) async {
      if (_out == null) return;
      final b = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 3);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        return bytes!.buffer.asUint8List();
      });
      File('$_out/weight_$name.png').writeAsBytesSync(png!);
    }

    Future<void> open(String tab) async {
      await t.tap(find.text(tab).first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    // Week: the days logged in the last seven.
    var line = t.widget<ScrubLine>(find.byType(ScrubLine));
    expect(line.values.length, 7);
    expect(line.values.whereType<double>().length,
        _logged.keys.where((d) => d < 7).length);
    await shoot('W');

    // Month: every day with a reading is a point, joined across the gaps.
    await open('M');
    line = t.widget<ScrubLine>(find.byType(ScrubLine));
    expect(line.sparse, isTrue);
    expect(line.values.length, 30);
    expect(line.values.whereType<double>().length,
        _logged.keys.where((d) => d < 30).length);
    expect(line.values.last, closeTo(69.4, 1e-9));
    await shoot('M');

    // Six months: each month that has readings has its average, others none.
    await open('6M');
    final months = t.widget<ScrubMonths>(find.byType(ScrubMonths));
    expect(months.sparse, isTrue);
    expect(months.days.whereType<double>().length,
        _logged.keys.where((d) => d < 180).length);
    final withValue = months.months.where((m) => m.value != null).toList();
    final expectMonths = {
      for (final d in _logged.keys)
        if (d > 0) shiftDay(_today, -d).substring(0, 7),
    }..add('2026-12');
    // Today is left out of an average: December's comes from the 2nd and 6th.
    expect(withValue.length, expectMonths.length);
    expect(withValue.every((m) => m.text.isNotEmpty), isTrue);
    await shoot('6M');
  });
}
