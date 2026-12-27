// The hormonal store: pregnancies and lab tests round-trip, and the
// postpartum "Hide metrics" switch reaches Home only while Hormonal Insights
// is on in postpartum mode.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/hormonal_store.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_hormonal_store_test.db';
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
  });

  tearDownAll(() async => LocalDb.close());

  setUp(() async {
    final db = await LocalDb.instance;
    await db.delete('pregnancy');
    await db.delete('lab_test');
    await db.delete('lab_result');
    HormonalPrefs.save(const HormonalSettings());
    HormonalPrefs.setHideScores(false);
  });

  test('a pregnancy round-trips and is the current one', () async {
    final g = HormonalStore.newPregnancy('2027-04-30');
    await HormonalStore.savePregnancy(g);
    final cur = await HormonalStore.current();
    expect(cur?.id, g.id);
    expect(cur?.dueOn, '2027-04-30');
    await HormonalStore.savePregnancy(g.copyWith(archived: true));
    expect(await HormonalStore.current(), isNull);
    expect((await HormonalStore.pregnancies()).length, 1);
  });

  test('"Hide metrics" hides scores only in postpartum mode', () async {
    final g = HormonalStore.newPregnancy(
      '2026-11-01',
    ).copyWith(deliveredOn: '2026-11-03', hideMetrics: true);
    await HormonalStore.savePregnancy(g);
    // Insights off: nothing hidden.
    expect(HormonalPrefs.scoresHidden, isFalse);
    HormonalPrefs.save(
      const HormonalSettings().copyWith(on: true, mode: 'postpartum'),
    );
    expect(HormonalPrefs.scoresHidden, isTrue);
    expect(HormonalPrefs.scoresHiddenListenable.value, isTrue);
    // Back to cycle tracking: shown again.
    HormonalPrefs.save(
      const HormonalSettings().copyWith(on: true, mode: 'menstruating'),
    );
    expect(HormonalPrefs.scoresHidden, isFalse);
    // Deleting the pregnancy clears the switch.
    HormonalPrefs.save(
      const HormonalSettings().copyWith(on: true, mode: 'postpartum'),
    );
    await HormonalStore.deletePregnancy(g.id);
    expect(HormonalPrefs.scoresHidden, isFalse);
  });

  test('a lab test round-trips with its unconfirmed values', () async {
    final t = HormonalStore.newLabTest(
      name: 'Health Check',
      takenOn: '2026-04-04',
    );
    await HormonalStore.saveLabTest(
      t.copyWith(
        status: 'review',
        pending: {'ferritin': 42, 'hematocrit': 39.5},
      ),
    );
    final back = await HormonalStore.labTest(t.id);
    expect(back?.name, 'Health Check');
    expect(back?.status, 'review');
    expect(back?.pending['ferritin'], 42);
    await HormonalStore.deleteLabTest(back!);
    expect(await HormonalStore.labTests(), isEmpty);
  });

  test('deleting a lab test preserves markers shared with another same-day test',
      () async {
    final t1 = await HormonalStore.confirmLabTest(
      const LabTest(
        id: 'lt_shared_a',
        name: 'Panel A',
        takenOn: '2026-05-01',
        createdAt: 1,
      ),
      values: {'ferritin': 45, 'tsh': 2.1},
      units: {'ferritin': 'ng/mL', 'tsh': 'mIU/L'},
    );
    final t2 = await HormonalStore.confirmLabTest(
      const LabTest(
        id: 'lt_shared_b',
        name: 'Panel B',
        takenOn: '2026-05-01',
        createdAt: 2,
      ),
      values: {'ferritin': 45, 'vitamin_d': 38},
      units: {'ferritin': 'ng/mL', 'vitamin_d': 'ng/mL'},
    );

    await HormonalStore.deleteLabTest(t1);
    final db = await LocalDb.instance;
    final afterFirst = await db.query(
      'lab_result',
      columns: ['marker'],
      where: 'taken_on = ?',
      whereArgs: ['2026-05-01'],
    );
    expect(
      {for (final r in afterFirst) r['marker']},
      {'ferritin', 'vitamin_d'},
    );

    await HormonalStore.deleteLabTest(t2);
    final afterSecond = await db.query(
      'lab_result',
      columns: ['marker'],
      where: 'taken_on = ?',
      whereArgs: ['2026-05-01'],
    );
    expect(afterSecond, isEmpty);
  });
}
