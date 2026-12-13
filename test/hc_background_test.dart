// Health Connect read with the app closed (the user, 2026-12-13): the native
// worker wakes the app's engine and asks it to read; a wake reads only while a
// Health Connect device is connected and the background read is allowed.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/health/hc_background.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await LocalDb.close();
    LocalDb.dbName = 'hc_background_test.db';
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });

  tearDownAll(() async {
    await LocalDb.close();
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });

  var reads = 0;
  Future<bool> read() async {
    reads++;
    return true;
  }

  test('with no Health Connect device a wake does nothing', () async {
    reads = 0;
    expect(await HcBackgroundRead.hasHcDevice(), isFalse);
    expect(
        await HcBackgroundRead.handle(
            authorized: () async => true, read: read),
        HcWakeOutcome.off);
    expect(reads, 0);
  });

  test('a band or other device does not count as Health Connect', () async {
    await LocalDb.upsertDevice(id: 'o1', adapterId: 'oura', label: 'Ring');
    expect(await HcBackgroundRead.hasHcDevice(), isFalse);
  });

  group('with a Health Connect device', () {
    setUpAll(() => LocalDb.upsertDevice(
        id: 'hc:com.ouraring.oura',
        adapterId: 'health_connect',
        label: 'Oura'));

    test('it is found', () async {
      expect(await HcBackgroundRead.hasHcDevice(), isTrue);
    });

    test('without the background permission nothing is read', () async {
      reads = 0;
      expect(
          await HcBackgroundRead.handle(
              authorized: () async => false, read: read),
          HcWakeOutcome.denied);
      expect(reads, 0);
    });

    test('with it every device is read', () async {
      reads = 0;
      expect(
          await HcBackgroundRead.handle(
              authorized: () async => true, read: read),
          HcWakeOutcome.ok);
      expect(reads, 1);
    });

    test('a read already running covers the wake', () async {
      expect(
          await HcBackgroundRead.handle(
              authorized: () async => true, read: () async => false),
          HcWakeOutcome.busy);
    });

    test('a failing permission check is an error, never a throw', () async {
      expect(
          await HcBackgroundRead.handle(
              authorized: () async => throw StateError('no Health Connect'),
              read: read),
          HcWakeOutcome.error);
    });
  });
}
