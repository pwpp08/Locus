// A camera for Trend View: every metric on W, M and 6M, written as PNGs so the
// screen can be set beside the design references and looked at. Nothing is
// compared. Off unless TREND_SHOTS is set:
//
//   TREND_SHOTS=out/dir TREND_ONLY='hrv|steps' flutter test test/trend_view_shots_test.dart
@Tags(['snapshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/vo2_norms.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _today = '2026-09-01';
final _env = Platform.environment;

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

class _Loader extends TrendLoader {
  _Loader() : super(null);
  final _rnd = math.Random(7);

  /// A day's wobble in [-1, 1], stable per (id, day).
  double _w(String id, int i) =>
      math.sin(i * 1.7 + id.length * 3.1) * .55 +
      math.sin(i * .37 + id.codeUnitAt(0)) * .45;

  Map<String, double> _series(String id, double base, double amp,
      {int days = 220, double drift = 0, double? lo, double? hi, double keep = 1}) {
    final out = <String, double>{};
    for (var i = 0; i < days; i++) {
      if (_rnd.nextDouble() > keep) continue;
      var v = base + amp * _w(id, i) - drift * i / days;
      if (lo != null && v < lo) v = lo;
      if (hi != null && v > hi) v = hi;
      out[shiftDay(_today, -i)] = v;
    }
    return out;
  }

  late final Map<String, Map<String, double>> _d = {
    'strain': _series('strain', 9, 5, lo: 1, hi: 20),
    'steps': _series('steps', 7600, 3500, lo: 1500),
    'avg_hr': _series('avg_hr', 74, 6),
    'calories': _series('calories', 2300, 400),
    'vo2max': {
      for (var i = 0; i < 200; i++)
        shiftDay(_today, -i): 39.0 + (i < 30 ? 0 : i < 90 ? -.6 : -1.2),
    },
    'pace_of_aging': _series('pace_of_aging', .2, .8),
    'recovery': _series('recovery', 62, 28, lo: 3, hi: 99),
    'hrv': _series('hrv', 66, 20, lo: 22),
    'resting_hr': _series('resting_hr', 54, 4),
    'resp_rate': _series('resp_rate', 15, 1.1),
    'sleep_perf': _series('sleep_perf', 80, 14, hi: 100),
    'time_in_bed': _series('time_in_bed', 470, 70, keep: .95),
    'consistency': _series('consistency', 72, 18, hi: 100),
    'efficiency': _series('efficiency', 90, 6, hi: 100),
    'sleep_debt': _series('sleep_debt', 60, 50, lo: 0),
    'hvn_pct': _series('hvn_pct', 88, 14),
    'strength_time': _sparse('strength_time', 52, 32),
    'volume_load': _sparse('volume_load', 5200, 3000),
    'skin_temp': _series('skin_temp', .1, .5),
    'weight': _series('weight', 78, 1),
  };

  Map<String, double> _sparse(String id, double base, double amp) => {
        for (var i = 0; i < 220; i++)
          if ((i * 7 + id.length) % 3 == 0)
            shiftDay(_today, -i): math.max(10, base + amp * _w(id, i)),
      };

  late final _need = _series('need', 520, 40);
  late final _got = _series('got', 400, 80);
  late final _z = [
    _series('z1', 28, 20, lo: 0, keep: .9),
    _series('z2', 12, 10, lo: 0, keep: .9),
    _series('z3', 11, 10, lo: 0, keep: .9),
    _series('z4', 4, 4, lo: 0, keep: .9),
    _series('z5', 1.5, 1.5, lo: 0, keep: .9),
  ];

  @override
  Future<Map<String, double>> daily(TrendMetric m) async {
    switch (m.id) {
      case 'hvn_hours':
        return {
          for (final e in _got.entries)
            if (_need.containsKey(e.key)) e.key: e.value - _need[e.key]!,
        };
      case 'zones_13':
        return _sum(_z.sublist(0, 3));
      case 'zones_45':
        return _sum(_z.sublist(3));
      case 'zones_all':
        return _sum(_z);
      case 'day_stress' || 'non_activity_stress' || 'sleep_stress':
        return _series(m.id, 180, 60, lo: 20);
      case 'restorative_hours' || 'restorative_pct':
        final a = _series('rem', 90, 30, lo: 20);
        return {
          for (final e in a.entries)
            e.key: m.id == 'restorative_pct' ? 36 + e.value / 8 : e.value + 70,
        };
      default:
        return _d[m.id] ?? const {};
    }
  }

  Map<String, double> _sum(List<Map<String, double>> ls) => {
        for (final k in ls.first.keys)
          k: ls.fold<double>(0, (a, l) => a + (l[k] ?? 0)),
      };

  @override
  Future<List<Map<String, double>>> layers(TrendMetric m) async {
    switch (m.id) {
      case 'zones_13':
        return _z.sublist(0, 3);
      case 'zones_45':
        return _z.sublist(3);
      case 'zones_all':
        return _z;
      case 'hvn_hours':
        return [_need, _got];
      case 'day_stress' || 'non_activity_stress' || 'sleep_stress':
        final lo = _series('sl', 480, 120, lo: 100);
        return [
          lo,
          {for (final k in lo.keys) k: 300 + 60 * _w('sm', k.hashCode % 90)},
          {for (final k in lo.keys) k: 150 + 70 * _w('sh', k.hashCode % 70)},
        ];
      case 'restorative_hours' || 'restorative_pct':
        final rem = _series('rem', 90, 30, lo: 20);
        return [rem, {for (final e in rem.entries) e.key: 70 + e.value * .4}];
      default:
        return const [];
    }
  }

  @override
  Future<Map<String, ({double bed, double wake})>> sleepSpans() async => {
        for (var i = 0; i < 220; i++)
          shiftDay(_today, -i): (
            bed: 600 + 40 * _w('bed', i),
            wake: 600 + 40 * _w('bed', i) + 470 + 50 * _w('wk', i)
          ),
      };

  @override
  Future<Vo2Level?> cardioLevel() async =>
      vo2Level(age: 33, sex: NormSex.male, vo2: 44);

  @override
  Future<String?> firstDay() async => shiftDay(_today, -400);

  @override
  Future<TrendIntra?> intraday(TrendMetric m, String day) async => null;
}

final _shot = GlobalKey();

void main() {
  final dir = _env['TREND_SHOTS'];
  final only = _env['TREND_ONLY'] == null ? null : RegExp(_env['TREND_ONLY']!);
  final ranges = (_env['TREND_RANGES'] ?? 'W,M,6M').split(',');
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    if (dir != null) await _loadFonts();
  });

  testWidgets('trend view shots', skip: dir == null, (t) async {
    await Prefs.ensureLoaded();
    final h = double.parse(_env['TREND_H'] ?? '883');
    t.view.physicalSize = Size(393 * 3, h * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Directory(dir!).createSync(recursive: true);
    final ids = [
      for (final m in kTrendCatalogue)
        if (m.absent == null && (only == null || only.hasMatch(m.id))) m.id,
    ];
    for (final id in ids) {
      for (final r in ranges) {
        await t.pumpWidget(RepaintBoundary(
          key: _shot,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: TrendViewScreen(key: UniqueKey(), initial: id, today: _today, loader: _Loader()),
          ),
        ));
        await t.pump();
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        final tab = find.text(r);
        if (tab.evaluate().isEmpty) continue;
        if (r != 'W' || id == 'vo2max') {
          await t.tap(tab.first);
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
        }
        final b = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final png = await t.runAsync(() async {
          final img = await b.toImage(pixelRatio: 3);
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          return bytes!.buffer.asUint8List();
        });
        File('$dir/${id}_$r.png').writeAsBytesSync(png!);
        final ex = t.takeException();
        if (ex != null) File('$dir/${id}_$r.err.txt').writeAsStringSync('$ex');
      }
    }
  });
}
