// Bug hunt, recovery area: what the repository says about a day with no
// skin-temperature deviation.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late LocalRepositoryImpl repo;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_bughunt_recovery_repo_test.db';
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
    repo = LocalRepositoryImpl(getProfileMap: () => const {});
  });

  tearDownAll(() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });

  setUp(() async {
    final db = await LocalDb.instance;
    await db.delete('day_result');
    await db.delete('metric_series');
  });

  Future<void> day(String date) => LocalDb.putDayResult(
        dayId: date,
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode({
          'date': date,
          'device_family': 'gen4',
          'scalars': <String, dynamic>{},
        }),
        windowJson: '{}',
        finalized: true,
      );

  Future<String?> noteOn(String date) async =>
      ((await repo.getDayHeart(date))['skin_temp'] as Map)['note'] as String?;

  test(
      'nights that stored no temperature, and the day itself, do not count '
      'toward the skin temperature baseline', () async {
    await day('2026-08-20');
    // Before v126 a WHOOP 4 night stored a sensor count, not a temperature.
    for (var d = 1; d <= 9; d++) {
      await LocalDb.putMetricSeriesValue('2026-08-0$d', 'skin_temp_adc', 800);
    }
    await LocalDb.putMetricSeriesValue('2026-08-19', 'skin_temp_adc', 3300);
    await LocalDb.putMetricSeriesValue('2026-08-20', 'skin_temp_adc', 3310);
    expect(await noteOn('2026-08-20'), 'need_baseline:have=1,need=3');
  });

  test('with a full baseline a missing reading does not ask for more nights',
      () async {
    await day('2026-08-20');
    for (var d = 1; d <= 9; d++) {
      await LocalDb.putMetricSeriesValue('2026-08-0$d', 'skin_temp_adc', 3300);
    }
    expect(await noteOn('2026-08-20'), isNot(startsWith('need_baseline')));
  });
}
