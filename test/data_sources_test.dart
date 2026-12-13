// The Data sources lists (the user, 2026-12-03): Sleep, Workouts and the rest
// of the day, each a fallback chain. The first device on a list that recorded
// the stretch supplies it whole; the next one fills in when it was off; two
// devices are never averaged.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/inputs/canonical.dart';
import 'package:openstrap_edge/compute/inputs/source_order.dart';
import 'package:openstrap_edge/compute/substrate.dart';
import 'package:openstrap_edge/data/coverage_resolver.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/ui2/profile/data_sources.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const SourceDevice _band = (id: '', adapter: 'gen4');
const SourceDevice _watch = (id: 'w1', adapter: 'health_connect');
const SourceDevice _ring = (id: 'r1', adapter: 'oura');
const SourceDevice _strap = (id: 'h1', adapter: 'polar_pmd');

Substrate _sub(List<int> ts) => Substrate.fromJson({
      'ts_sec': ts,
      'hr': [for (final _ in ts) 60],
    });

void main() {
  group('the order a list resolves to', () {
    final devices = [_watch, _band, _strap, _ring];

    test('by default the band leads sleep and the day; a strap leads workouts',
        () {
      expect(sourceOrderOf(SourceUse.sleep, devices, const []),
          ['', 'w1', 'r1']);
      expect(sourceOrderOf(SourceUse.day, devices, const []), ['', 'w1', 'r1']);
      expect(sourceOrderOf(SourceUse.workout, devices, const []),
          ['h1', '', 'w1', 'r1']);
    });

    test('a strap fits only Workouts', () {
      expect(sourceFits(SourceUse.sleep, _strap), isFalse);
      expect(sourceFits(SourceUse.day, _strap), isFalse);
      expect(sourceFits(SourceUse.workout, _strap), isTrue);
    });

    test('the stored order is kept; a forgotten device drops out', () {
      expect(
          sourceOrderOf(SourceUse.workout, devices, ['w1', 'gone', 'h1', '']),
          ['w1', 'h1', '', 'r1']);
    });

    test('a device paired after the user arranged a list goes to its '
        'default place', () {
      expect(sourceOrderOf(SourceUse.workout, devices, ['w1', '']),
          ['h1', 'w1', '', 'r1'],
          reason: 'a new strap still leads Workouts');
      expect(sourceOrderOf(SourceUse.day, devices, ['w1', '']),
          ['w1', '', 'r1'],
          reason: 'a new wearable follows the ones already placed');
    });

    test('the devices ahead of the band', () {
      expect(aheadOfBand(['w1', '', 'r1']), {'w1'});
      expect(aheadOfBand(['', 'w1']), isEmpty);
      expect(aheadOfBand(['w1', 'r1']), {'w1', 'r1'});
      expect(firstRecorded(['', 'w1', 'r1'], (id) => id == 'r1'), 'r1');
      expect(firstRecorded(['', 'w1'], (_) => false), isNull);
    });
  });

  group('the walk down a list', () {
    Future<Substrate> load((String, String) w) async =>
        w.$1 == 'r1' ? _sub([100, 101]) : Substrate.empty;
    bool rec(Substrate s) => !s.isEmpty;

    test('a day the band recorded is the band\'s while it leads the list',
        () async {
      expect(
          await pickDaySource([_band, _watch, _ring],
              bandRecorded: true, load: load, recorded: rec),
          isNull);
    });

    test('a day the band missed falls to the first wearable that recorded it',
        () async {
      final pick = await pickDaySource([_band, _watch, _ring],
          bandRecorded: false, load: load, recorded: rec);
      expect(pick?.$1, ('r1', 'oura'),
          reason: 'the watch recorded nothing, so the ring');
    });

    test('a wearable above the band takes the days it recorded', () async {
      final pick = await pickDaySource([_ring, _band],
          bandRecorded: true, load: load, recorded: rec);
      expect(pick?.$1.$1, 'r1');
    });

    test('a night the band was off for is the next device\'s', () async {
      final pick = await pickNightSource([_band, _watch, _ring],
          dayWearable: null, bandRecorded: false, load: load);
      expect(pick?.$1.$1, 'r1');
      expect(
          await pickNightSource([_band, _ring],
              dayWearable: null, bandRecorded: true, load: load),
          isNull);
    });
  });

  group('which device a minute came from', () {
    const day = 1000000 * 60;
    test('owner spans, minute by minute', () {
      final s = minuteSources([
        (start: day, end: day + 600, deviceId: ''),
        (start: day + 600, end: day + 1200, deviceId: 'w1'),
      ], dayStartSec: day);
      expect(sourceAtMinute(s, 5), '');
      expect(sourceAtMinute(s, 12), 'w1');
      expect(sourceAtMinute(s, 30), isNull);
    });

    test('a band-only day names nothing; a wearable\'s day names it', () {
      expect(
          minuteSources([(start: day, end: day + 60, deviceId: '')],
              dayStartSec: day),
          isEmpty);
      expect(minuteSources(const [], dayStartSec: day, dayDeviceId: 'w1'),
          [(0, 1440, 'w1')]);
    });
  });

  group('stored lists', () {
    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await LocalDb.close();
      LocalDb.dbName = 'data_sources_test.db';
      final dir = await databaseFactory.getDatabasesPath();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
      await LocalDb.upsertDevice(id: 'g1', adapterId: 'garmin', label: 'watch');
      await LocalDb.upsertDevice(id: 'o1', adapterId: 'oura', label: 'ring');
      await LocalDb.upsertDevice(id: 'h1', adapterId: 'ble_hrs', label: 'strap');
      await LocalDb.upsertDevice(
          id: 'hc:com.ouraring.oura',
          adapterId: 'health_connect',
          label: 'Oura');
      await LocalDb.upsertDevice(
          id: 'hc:com.sec.android.app.shealth',
          adapterId: 'health_connect',
          label: 'Samsung Health');
      onWearableDaysChanged = null;
    });

    tearDownAll(() async {
      await LocalDb.close();
      final dir = await databaseFactory.getDatabasesPath();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    });

    test('a flag-off device is on no chain', () async {
      expect([for (final d in await sourceChain(SourceUse.day)) d.id], ['']);
      await setSourceOn((id: 'g1', adapter: 'garmin'), true);
      expect([for (final d in await sourceChain(SourceUse.day)) d.id],
          ['', 'g1']);
    });

    test('the first wearable on each list becomes the day\'s and the night\'s',
        () async {
      await setSourceOn((id: 'o1', adapter: 'oura'), true);
      await setSourceOrder(SourceUse.sleep, ['', 'o1', 'g1']);
      await setSourceOrder(SourceUse.day, ['', 'g1', 'o1']);
      expect((await activeWearable())?.$1, 'g1');
      expect((await sleepWearable())?.$1, 'o1');
      expect(await sleepAheadOfBand(), isEmpty);
      await setSourceOrder(SourceUse.sleep, ['o1', '', 'g1']);
      expect(await sleepAheadOfBand(), {'o1'});
    });

    test('two Health Connect devices switch on and off one at a time',
        () async {
      const oura = (id: 'hc:com.ouraring.oura', adapter: 'health_connect');
      const galaxy =
          (id: 'hc:com.sec.android.app.shealth', adapter: 'health_connect');
      await setSourceOn(oura, true);
      await setSourceOn(galaxy, true);
      expect(await sourceOn(oura), isTrue);
      expect(await sourceOn(galaxy), isTrue);
      await setSourceOn(oura, false);
      expect(await sourceOn(oura), isFalse);
      expect(await sourceOn(galaxy), isTrue,
          reason: 'they share an adapter, not a switch');
      final day = [for (final d in await sourceChain(SourceUse.day)) d.id];
      expect(day, contains(galaxy.id));
      expect(day, isNot(contains(oura.id)));
      // Back on, and out of the way of the tests below.
      await setSourceOn(oura, true);
      await setSourceOn(oura, false);
      await setSourceOn(galaxy, false);
    });

    test('a strap supplies band-day workouts only while it is ahead of the '
        'band', () async {
      await setSourceOn((id: 'h1', adapter: 'ble_hrs'), true);
      expect(LocalDb.sessionSensorsOverBand, {'ble_hrs'});
      await setSourceOrder(SourceUse.workout, ['', 'h1', 'g1', 'o1']);
      expect(LocalDb.sessionSensorsOverBand, isEmpty);
      expect(LocalDb.sessionSensorSources, {'ble_hrs'},
          reason: 'still used on a wearable\'s day');
    });
  });

  testWidgets('the page draws the three lists and the switches', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: const DataSourcesView(lists: {
        SourceUse.sleep: [
          (id: '', label: 'WHOOP', icon: DeviceGlyph.band, on: true),
          (id: 'w1', label: 'Galaxy Watch', icon: DeviceGlyph.watch, on: true),
        ],
        SourceUse.workout: [
          (id: 'w1', label: 'Galaxy Watch', icon: DeviceGlyph.watch, on: true),
        ],
        SourceUse.day: [
          (id: '', label: 'WHOOP', icon: DeviceGlyph.band, on: true),
        ],
      }, devices: [
        (id: 'w1', label: 'Galaxy Watch', icon: DeviceGlyph.watch, on: true),
      ]),
    ));
    await t.pumpAndSettle();
    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('Workouts'), findsOneWidget);
    expect(find.text('Main'), findsNWidgets(3));
    expect(find.text('If the one above was off'), findsOneWidget);
  });
}
