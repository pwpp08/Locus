// Schema 59 (photo_path/group_id/group_title on entries; saved/usage on food_def) through
// the real ladder, and the new NutritionDb methods.

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/nutrition_store.dart';

Future<String> _dbPath(String name) async =>
    p.join(await databaseFactory.getDatabasesPath(), name);

FoodEntry _e(String id, String label,
        {String date = '2026-12-01',
        String meal = 'lunch',
        double? kcal = 100,
        String? groupId,
        String? groupTitle,
        String? photoPath,
        int? atTs}) =>
    FoodEntry(
      id: id,
      date: date,
      meal: meal,
      label: label,
      kcal: kcal,
      atTs: atTs,
      confirmed: true,
      groupId: groupId,
      groupTitle: groupTitle,
      photoPath: photoPath,
    );

void main() {
  const name = 'migrate_v59_nutrition_test.db';

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDownAll(() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(await _dbPath(name));
  });

  test('v58 database with old nutrition tables upgrades and keeps rows', () async {
    final path = await _dbPath(name);
    await databaseFactory.deleteDatabase(path);
    final seeded = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 58,
        onCreate: (db, _) async {
          await db.execute('''CREATE TABLE food_entry (
            id TEXT PRIMARY KEY, date TEXT NOT NULL, at_ts INTEGER,
            meal TEXT NOT NULL, food_key TEXT, label TEXT NOT NULL,
            quantity REAL, unit TEXT NOT NULL DEFAULT 'g', kcal REAL,
            protein_g REAL, carbs_g REAL, fat_g REAL, fibre_g REAL,
            sugar_g REAL, sat_fat_g REAL, sodium_mg REAL, iron_mg REAL,
            calcium_mg REAL, source TEXT NOT NULL DEFAULT 'manual',
            confirmed INTEGER NOT NULL DEFAULT 0,
            note TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL)''');
          await db.execute('''CREATE TABLE food_def (
            key TEXT PRIMARY KEY, label TEXT NOT NULL,
            brand TEXT NOT NULL DEFAULT '', serving_g REAL,
            serving_label TEXT NOT NULL DEFAULT '', kcal_100 REAL,
            protein_g_100 REAL, carbs_g_100 REAL, fat_g_100 REAL,
            fibre_g_100 REAL, sugar_g_100 REAL, sat_fat_g_100 REAL,
            sodium_mg_100 REAL, iron_mg_100 REAL, calcium_mg_100 REAL,
            source TEXT NOT NULL DEFAULT 'manual', created_at INTEGER NOT NULL)''');
          await db.insert('food_entry', {
            'id': 'old', 'date': '2026-11-01', 'meal': 'lunch', 'label': 'Old',
            'kcal': 300.0, 'created_at': 1, 'updated_at': 1,
          });
        },
      ),
    );
    await seeded.close();

    await LocalDb.close();
    LocalDb.dbName = name;
    final db = await LocalDb.instance;
    expect(LocalDb.schemaVersion, 59);
    expect((await db.rawQuery('PRAGMA user_version')).first.values.first, 59);

    final old = await NutritionDb.entriesForDay(db, '2026-11-01');
    expect(old.single.kcal, 300);
    expect(old.single.photoPath, isNull);
    expect(old.single.groupId, isNull);
    expect(old.single.groupTitle, isNull);

    final cols = {
      for (final r in await db.rawQuery('PRAGMA table_info(food_def)'))
        r['name'],
    };
    expect(cols, containsAll(['saved_at', 'use_count', 'last_used']));
    final ecols = {
      for (final r in await db.rawQuery('PRAGMA table_info(food_entry)'))
        r['name'],
    };
    expect(ecols, containsAll(['group_id', 'group_title']));
  });

  group('new methods', () {
    late dynamic db;
    setUp(() async {
      db = await LocalDb.instance;
      await db.delete('food_entry');
      await db.delete('food_def');
    });

    test('putMeal shares a group id; photo path round-trips; deleteGroup', () async {
      final gid = await NutritionDb.putMeal(db, [
        _e('a1', 'Rice', photoPath: '/x/a.jpg'),
        _e('a2', 'Chicken'),
      ]);
      final g = await NutritionDb.entriesForGroup(db, gid);
      expect(g.map((e) => e.label), unorderedEquals(['Rice', 'Chicken']));
      expect(g.every((e) => e.groupId == gid), isTrue);
      expect(g.firstWhere((e) => e.id == 'a1').photoPath, '/x/a.jpg');
      expect(await NutritionDb.deleteGroup(db, gid), 2);
      expect(await NutritionDb.entriesForDay(db, '2026-12-01'), isEmpty);
    });

    test('group title round-trips through putMeal, replaceGroup and copy', () async {
      final gid = await NutritionDb.putMeal(db, [
        _e('t1', 'Rice', groupTitle: 'Chicken and rice'),
        _e('t2', 'Chicken', groupTitle: 'Chicken and rice'),
      ]);
      var g = await NutritionDb.entriesForGroup(db, gid);
      expect(g.map((e) => e.groupTitle).toSet(), {'Chicken and rice'});
      await NutritionDb.replaceGroup(
          db, gid, [_e('t3', 'Rice', groupTitle: 'Rice bowl')]);
      g = await NutritionDb.entriesForGroup(db, gid);
      expect(g.single.groupTitle, 'Rice bowl');
      await NutritionDb.copyEntries(db, ['t3'], '2026-12-05');
      final copy = await NutritionDb.entriesForDay(db, '2026-12-05');
      expect(copy.single.groupTitle, 'Rice bowl');
    });

    test('putMeal still sanitises an unconfirmed photo estimate', () async {
      final gid = await NutritionDb.putMeal(db, [
        const FoodEntry(
            id: 'p1', date: '2026-12-01', meal: 'lunch', label: 'Pizza',
            kcal: 800, source: FoodSource.photo),
      ]);
      final g = await NutritionDb.entriesForGroup(db, gid);
      expect(g.single.kcal, isNull);
    });

    test('replaceGroup edits a meal as one', () async {
      final gid = await NutritionDb.putMeal(db, [_e('b1', 'A'), _e('b2', 'B')]);
      await NutritionDb.replaceGroup(db, gid, [_e('b3', 'C')]);
      final g = await NutritionDb.entriesForGroup(db, gid);
      expect(g.map((e) => e.label), ['C']);
    });

    test('copyEntries: new ids, new date, meal override, fresh group', () async {
      final at = DateTime(2026, 12, 1, 12, 30).millisecondsSinceEpoch ~/ 1000;
      final gid = await NutritionDb.putMeal(db, [
        _e('c1', 'Soup', atTs: at),
        _e('c2', 'Bread', atTs: at),
      ]);
      final ids = await NutritionDb.copyEntries(db, ['c1', 'c2'], '2026-12-02',
          meal: 'dinner');
      expect(ids, hasLength(2));
      final day = await NutritionDb.entriesForDay(db, '2026-12-02');
      expect(day.map((e) => e.meal).toSet(), {'dinner'});
      expect(day.first.groupId, isNotNull);
      expect(day.first.groupId, isNot(gid));
      expect(day.map((e) => e.groupId).toSet(), hasLength(1));
      final t = DateTime.fromMillisecondsSinceEpoch(day.first.atTs! * 1000);
      expect((t.day, t.hour, t.minute), (2, 12, 30));
      expect((await NutritionDb.entriesForDay(db, '2026-12-01')), hasLength(2));
      expect(await NutritionDb.copyEntries(db, [], '2026-12-03'), isEmpty);
    });

    test('frequent: only repeats, most often first', () async {
      for (var i = 0; i < 3; i++) {
        await NutritionDb.put(db, _e('e$i', 'Oats', date: '2026-12-0${i + 1}'));
      }
      for (var i = 0; i < 2; i++) {
        await NutritionDb.put(db, _e('t$i', 'Toast', date: '2026-12-0${i + 1}'));
      }
      await NutritionDb.put(db, _e('s0', 'Single'));
      final f = await NutritionDb.frequent(db);
      expect(f.map((e) => e.label), ['Oats', 'Toast']);
      expect((await NutritionDb.frequent(db, query: 'toa')).single.label, 'Toast');
    });

    test('saved foods: pin, list, unpin; re-caching keeps the pin', () async {
      await NutritionDb.putFoodDef(db, {'key': 'k1', 'label': 'Granola', 'kcal_100': 450.0});
      expect(await NutritionDb.saved(db), isEmpty);
      await NutritionDb.setSaved(db, 'k1', true);
      expect((await NutritionDb.saved(db)).single['label'], 'Granola');
      await NutritionDb.touchFoodDef(db, 'k1');
      await NutritionDb.putFoodDef(db, {'key': 'k1', 'label': 'Granola', 'kcal_100': 455.0});
      final row = (await NutritionDb.saved(db)).single;
      expect(row['kcal_100'], 455);
      expect(row['use_count'], 1);
      await NutritionDb.setSaved(db, 'k1', false);
      expect(await NutritionDb.saved(db), isEmpty);
      await NutritionDb.setSaved(db, 'nope', true); // no row: no-op, no throw
    });
  });
}
