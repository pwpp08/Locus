// The longest sleep of the day is its main sleep, every other one a nap, and
// nothing is deleted. A manual sleep only replaces the detected window where
// the two overlap. Editing a sleep re-derives that day at once.

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:openstrap_edge/compute/main_sleep_rule.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';

/// Today's night as the detector left it: 03:46-05:39.
class _DetectedNight implements LocalRepository {
  _DetectedNight(this.onset, this.wake);
  final int onset;
  final int wake;

  @override
  Future<Map<String, dynamic>> getDaySleepV2(String date) async =>
      {'has_sleep': true, 'onset_ts': onset, 'wake_ts': wake};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  int t(int h, [int m = 0]) =>
      DateTime(2026, 12, 6, h, m).millisecondsSinceEpoch ~/ 1000;
  DateTime d(int h, [int m = 0]) => DateTime(2026, 12, 6, h, m);

  group('planManualSleep', () {
    test('no main sleep yet: the manual window is the main sleep', () {
      expect(planManualSleep(onsetSec: t(8), offsetSec: t(15)),
          ManualSleepPlan.replace);
    });

    test('overlapping the detected window replaces it', () {
      expect(
        planManualSleep(
          onsetSec: t(3),
          offsetSec: t(7),
          existingOnsetSec: t(3, 46),
          existingOffsetSec: t(5, 39),
        ),
        ManualSleepPlan.replace,
      );
    });

    test('separate and longer: becomes the main sleep', () {
      expect(
        planManualSleep(
          onsetSec: t(8),
          offsetSec: t(15),
          existingOnsetSec: t(3, 46),
          existingOffsetSec: t(5, 39),
        ),
        ManualSleepPlan.becomeMain,
      );
    });

    test('separate and shorter: becomes a nap', () {
      expect(
        planManualSleep(
          onsetSec: t(13),
          offsetSec: t(14),
          existingOnsetSec: t(1),
          existingOffsetSec: t(7),
        ),
        ManualSleepPlan.becomeNap,
      );
    });

    test('touching windows do not overlap', () {
      expect(
        planManualSleep(
          onsetSec: t(5, 39),
          offsetSec: t(12),
          existingOnsetSec: t(3, 46),
          existingOffsetSec: t(5, 39),
        ),
        ManualSleepPlan.becomeMain,
      );
    });
  });

  group('AppState.setSleepOverride', () {
    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      LocalDb.dbName = 'openstrap_main_sleep_rule_test.db';
      final dir = await databaseFactory.getDatabasesPath();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    });

    tearDownAll(() async {
      await LocalDb.close();
      final dir = await databaseFactory.getDatabasesPath();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    });

    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<AppState> app(String day) async {
      final a = AppState.forTesting();
      addTearDown(a.dispose);
      a.repo = _DetectedNight(t(3, 46), t(5, 39));
      await LocalDb.deleteSleepOverride(day);
      for (final n in await LocalDb.napEdits(day)) {
        await LocalDb.deleteNapEdit(day, n['start_ts'] as int);
      }
      return a;
    }

    test('a longer separate sleep becomes main; the detected one is a nap',
        () async {
      const day = '2026-12-06';
      final a = await app(day);
      final plan = await a.setSleepOverride(day, d(8), d(15));
      expect(plan, ManualSleepPlan.becomeMain);
      final ov = await LocalDb.getSleepOverride(day);
      expect(ov?['onset_ts'], t(8));
      expect(ov?['offset_ts'], t(15));
      final naps = await LocalDb.napEdits(day);
      expect(naps, hasLength(1));
      expect(naps.single['start_ts'], t(3, 46));
      expect(naps.single['end_ts'], t(5, 39));
      expect(naps.single['source'], 'manual');
    });

    test('a shorter separate sleep is kept as a nap; the main one stays',
        () async {
      const day = '2026-12-06';
      final a = await app(day);
      final plan = await a.setSleepOverride(day, d(13), d(14));
      expect(plan, ManualSleepPlan.becomeNap);
      expect(await LocalDb.getSleepOverride(day), isNull);
      final naps = await LocalDb.napEdits(day);
      expect(naps.single['start_ts'], t(13));
      expect(naps.single['end_ts'], t(14));
    });

    test('an overlapping sleep replaces the detected one, no nap added',
        () async {
      const day = '2026-12-06';
      final a = await app(day);
      final plan = await a.setSleepOverride(day, d(3), d(7));
      expect(plan, ManualSleepPlan.replace);
      final ov = await LocalDb.getSleepOverride(day);
      expect(ov?['onset_ts'], t(3));
      expect(ov?['offset_ts'], t(7));
      expect(await LocalDb.napEdits(day), isEmpty);
    });

    test('replace: true edits the main window even when it moves away',
        () async {
      const day = '2026-12-06';
      final a = await app(day);
      await a.setSleepOverride(day, d(8), d(15), replace: true);
      expect((await LocalDb.getSleepOverride(day))?['onset_ts'], t(8));
      expect(await LocalDb.napEdits(day), isEmpty);
    });

    test('a past day follows the same rule', () async {
      const day = '2026-11-20';
      final a = await app(day);
      final on = DateTime(2026, 11, 20, 8);
      final off = DateTime(2026, 11, 20, 15);
      a.repo = _DetectedNight(
        DateTime(2026, 11, 20, 3, 46).millisecondsSinceEpoch ~/ 1000,
        DateTime(2026, 11, 20, 5, 39).millisecondsSinceEpoch ~/ 1000,
      );
      expect(await a.setSleepOverride(day, on, off), ManualSleepPlan.becomeMain);
      expect(await LocalDb.napEdits(day), hasLength(1));
    });

    test('an edit re-derives and refreshes the screens before it returns',
        () async {
      const day = '2026-12-06';
      final a = await app(day);
      final before = a.insightsRevision.value;
      final sw = Stopwatch()..start();
      await a.setSleepOverride(day, d(3), d(7));
      expect(a.reanalyzing, isFalse);
      expect(a.insightsRevision.value, greaterThan(before),
          reason: 'screens reload as soon as the edit is derived');
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });
}
