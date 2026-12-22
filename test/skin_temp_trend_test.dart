// The skin temperature chart drew WHOOP 4 nights from before algo v126, whose
// stored mean is a sensor count and not a temperature, in one line with real
// nights. It hides them now, and moves from SD to °C once there are enough
// °C nights. Read through the real store, so the keys are pinned too.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _today = '2026-12-22';

class _Fixed extends TrendLoader {
  final ({TrendMetric metric, Map<String, double> daily}) nights;
  _Fixed(this.nights) : super(null);

  @override
  Future<({TrendMetric metric, Map<String, double> daily})> skinTemp() async =>
      nights;

  @override
  Future<String?> firstDay() async => null;
}

void main() {
  group('through the store', () {
    late String dir;
    final repo = LocalRepositoryImpl(getProfileMap: () => const {});

    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      LocalDb.dbName = 'openstrap_skin_temp_trend_test.db';
      dir = await databaseFactory.getDatabasesPath();
      await LocalDb.close();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    });

    tearDown(() async {
      await LocalDb.close();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    });

    Future<void> night(String day, {double? z, double? mean, double? devC}) =>
        LocalDb.putDayResult(
          dayId: day,
          algoVersion: 126,
          payloadJson: jsonEncode({
            'scalars': {'skin_temp_z': z, 'skin_temp_dev_c': ?devC},
          }),
          windowJson: '{}',
          series: {'skin_temp_z': z, 'skin_temp_adc': mean},
        );

    test('old-unit nights are hidden, kept in the store; SD until °C fills',
        () async {
      // Up to Dec 17 the old count; from Dec 18 centi-°C, z from the 4th.
      for (var i = 5; i < 30; i++) {
        await night(shiftDay(_today, -i), z: -.5, mean: 805);
      }
      for (var i = 2; i < 5; i++) {
        await night(shiftDay(_today, -i), mean: 3450);
      }
      await night(shiftDay(_today, -1), z: .5, mean: 3460);
      await night(_today, z: .3, mean: 3455);

      final r = await TrendLoader(repo).skinTemp();
      expect(r.metric.unit, 'SD');
      expect(r.daily, {shiftDay(_today, -1): .5, _today: .3});
      expect((await LocalDb.metricSeries('skin_temp_z')).length, 27);
    });

    test('°C from the seventh °C night', () async {
      Future<String?> unitWith(int devNights) async {
        for (var i = 0; i < 20; i++) {
          await night(shiftDay(_today, -i),
              z: .4, mean: 3450, devC: i < devNights ? .2 : null);
        }
        return (await TrendLoader(repo).skinTemp()).metric.unit;
      }

      expect(await unitWith(6), 'SD');
      expect(await unitWith(7), '°C');
    });
  });

  test('a device with no °C figure keeps its recent nights', () {
    final dev = {for (var i = 5; i < 20; i++) shiftDay(_today, -i): .1};
    final sd = {for (var i = 0; i < 20; i++) shiftDay(_today, -i): .4};
    final r = skinTempNights(
      sd: sd,
      meanCenti: {for (final d in sd.keys) d: 3500},
      devC: dev,
    );
    expect(r.metric.unit, 'SD');
    expect(r.daily, sd);
  });

  testWidgets('the chart is labelled in the unit it draws', (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    t.view.physicalSize = const Size(393 * 3, 883 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    for (final (metric, other) in [
      (kSkinTempTrend, '°C'),
      (kSkinTempTrendC, 'SD'),
    ]) {
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: TrendViewScreen(
          key: UniqueKey(),
          initial: 'skin_temp',
          today: _today,
          loader: _Fixed((
            metric: metric,
            daily: {for (var i = 0; i < 10; i++) shiftDay(_today, -i): .3},
          )),
        ),
      ));
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // Short labels only: the explanation under the chart names both units.
      Finder label(String unit) => find.byWidgetPredicate((w) {
            final text = w is RichText ? w.text.toPlainText() : '';
            return text.length < 20 && text.contains(unit);
          });
      expect(label(metric.unit!), findsWidgets);
      expect(label(other), findsNothing);
    }
  });
}
