// Regressions for the alarm, import and restore fixes of the December bug hunt.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart'
    show kAlgoVersion;
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/import/whoop_import.dart';
import 'package:openstrap_edge/models/alarm_item.dart';
import 'package:openstrap_edge/state/alarm_manager.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('alarm times', () {
    test('a ring-once alarm and a weekly one land on the next calendar day',
        () {
      const once = AlarmItem(id: 'o', hour: 7, minute: 0);
      const sunday = AlarmItem(id: 's', hour: 7, minute: 0, days: {7});
      // Every evening of a year, so both clock changes are in it wherever
      // this runs.
      for (var i = 0; i < 366; i++) {
        final from = DateTime(2026, 1, 1 + i, 23, 30);
        final next = once.nextOccurrence(from)!;
        expect(next, DateTime(2026, 1, 2 + i, 7), reason: '$from');
        final s = sunday.nextOccurrence(from)!;
        expect(s.weekday, DateTime.sunday);
        expect(s.hour, 7, reason: '$from');
        expect(s.difference(from).inDays, lessThan(7), reason: '$from');
      }
    });

    test('a ring-once alarm follows the clock time, not the old instant', () {
      // Stamped somewhere the same wall time was five hours earlier.
      final a = AlarmItem(
        id: 'o',
        hour: 7,
        minute: 0,
        onceLocal: '2026-03-10 07:00',
        onceAt: DateTime(2026, 3, 10, 2).millisecondsSinceEpoch,
      );
      expect(a.nextOccurrence(DateTime(2026, 3, 9, 22)),
          DateTime(2026, 3, 10, 7));
      expect(a.spentAt(DateTime(2026, 3, 10, 3)), isFalse);
      final back = AlarmItem.fromJson(a.toJson());
      expect(back.onceLocal, a.onceLocal);
      // A new time is stamped afresh.
      final moved = a.copyWith(hour: 9).stampedAt(DateTime(2026, 3, 9, 8));
      expect(moved.onceLocal, '2026-03-09 09:00');
    });

    test('"tomorrow\'s alarm" switches on an alarm for that day', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final m = AlarmManager()
        ..debugSetAlarms([
          const AlarmItem(
              id: 'w', hour: 6, minute: 0, enabled: false, days: {4}),
        ]);
      // 2026-03-11 is a Wednesday.
      expect(await m.enableFor(DateTime.thursday, DateTime(2026, 3, 11, 20)),
          isTrue);
      expect(m.alarms.single.enabled, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AlarmManager.kUserEdit), isTrue);
      expect(await m.enableFor(DateTime.monday, DateTime(2026, 3, 11, 20)),
          isFalse);
    });
  });

  group('imports and restores', () {
    late Directory tmp;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (_) async => tmp.path);
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      LocalDb.dbName = 'openstrap_swarm_storage_test.db';
      final dir = await databaseFactory.getDatabasesPath();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
      tmp = Directory.systemTemp.createTempSync('swarm_storage');
    });

    tearDownAll(() async {
      await LocalDb.close();
      tmp.deleteSync(recursive: true);
    });

    String workouts(String name) {
      final f = File(p.join(tmp.path, name));
      f.writeAsStringSync(
        'Cycle timezone,Workout start time,Workout end time,Activity name\n'
        'UTC+05:00,2026-03-05 18:00:00,2026-03-05 19:00:00,Running\n',
      );
      return f.path;
    }

    test('a WHOOP workout is read in the zone its row names, once', () async {
      final path = workouts('a.csv');
      await WhoopImporter.importFiles([path]);
      final start = DateTime.utc(2026, 3, 5, 13).millisecondsSinceEpoch ~/ 1000;
      final id = 'whoop_$start';
      expect((await LocalDb.session(id))?['start_ts'], start);

      final db = await LocalDb.instance;
      await db.update('sessions', {'type': 'cycling', 'private': 1},
          where: 'id = ?', whereArgs: [id]);
      await WhoopImporter.importFiles([path]);
      final kept = await LocalDb.session(id);
      expect(kept?['type'], 'cycling');
      expect(kept?['private'], 1);
    });

    test('a WHOOP workout over one Locus recorded is left out', () async {
      final db = await LocalDb.instance;
      await db.delete('sessions');
      final start = DateTime.utc(2026, 3, 5, 13).millisecondsSinceEpoch ~/ 1000;
      await LocalDb.putSession({
        'id': 'mine',
        'start_ts': start + 60,
        'end_ts': start + 3000,
        'type': 'running',
        'status': 'done',
        'source': 'manual',
        'created_at': 0,
      });
      await WhoopImporter.importFiles([workouts('b.csv')]);
      expect(await db.query('sessions'), hasLength(1));
    });

    test('a restore brings back a measured day over an imported one', () async {
      Future<void> day(String payload, double rhr) => LocalDb.putDayResult(
            dayId: '2026-03-01',
            algoVersion: kAlgoVersion,
            payloadJson: payload,
            windowJson: '{}',
            finalized: true,
            rhr: rhr,
            series: {'rhr': rhr},
          );
      await day('{"date":"2026-03-01"}', 50);
      final backup = await LocalDb.exportCopy();
      final db = await LocalDb.instance;
      await db.delete('day_result');
      await db.delete('metric_series');
      await day('{"date":"2026-03-01","imported":true}', 70);

      await LocalDb.importFromDbFile(backup);

      expect(await LocalDb.isMeasuredDay('2026-03-01'), isTrue);
      final rows = await db.query('metric_series',
          where: "date = '2026-03-01' AND key = 'rhr'");
      expect(rows.single['value'], 50);
    });
  });
}
