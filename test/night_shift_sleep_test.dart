// A night shift: slept 22:19 -> 01:59 and the pipeline scored it (Sleep,
// Recovery). The Sleep screen, the Activities row and the day timeline said
// "no sleep" because of the before-03:00 rule and a discard made at the
// provisional stage, while the trend and the scores had the night. A scored
// night wins everywhere; a discard only hides a stretch still in progress.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/data/sleep_discard.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/home/home_my_day.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_night_shift_sleep_test.db';
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });

  tearDownAll(() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });

  final n = DateTime.now();
  final onset = DateTime(n.year, n.month, n.day - 1, 22, 19);

  Future<LocalRepositoryImpl> seed({
    required bool settled,
    DateTime? onsetAt,
    DateTime? wakeAt,
  }) async {
    final onset = onsetAt ?? DateTime(n.year, n.month, n.day - 1, 22, 19);
    final wake = wakeAt ?? DateTime(n.year, n.month, n.day, 1, 59);
    final edge = wake.millisecondsSinceEpoch ~/ 1000 + (settled ? 2 * 3600 : 300);
    await LocalDb.putDayResult(
      dayId: todayLabel(),
      algoVersion: kAlgoVersion,
      payloadJson: jsonEncode({
        'scalars': {'readiness': 51},
        'sleep': {
          'window': {
            'value': {
              'onset_ms': onset.millisecondsSinceEpoch,
              'offset_ms': wake.millisecondsSinceEpoch,
            },
          },
          'accounting': {
            'value': {'tst_sec': wake.difference(onset).inSeconds - 600},
          },
        },
        'data_edge_sec': edge,
      }),
      windowJson: '{}',
    );
    await LocalDb.refreshComputeFreshness();
    return LocalRepositoryImpl(getProfileMap: () => {});
  }

  test('a scored 22:19-01:59 night is the day\'s sleep, discard or not',
      () async {
    final repo = await seed(settled: true);
    // The false-detection x was tapped while it was still in progress.
    SleepDiscard.add(onset.millisecondsSinceEpoch ~/ 1000,
        onset.millisecondsSinceEpoch ~/ 1000 + 3 * 3600);
    await LocalDb.refreshComputeFreshness();

    final s = await repo.getDaySleepV2(todayLabel());
    expect(s['has_sleep'], true);
    expect(s['in_progress'], isNull);
    expect(s['discarded'], isNull);
    expect(s['duration_min'], isNotNull);
    expect(s['onset_ts'], onset.millisecondsSinceEpoch ~/ 1000);

    final tl = await repo.getDayTimeline(todayLabel());
    expect((tl['sleep'] as List), hasLength(1));
  });

  test('still unsettled, a discard keeps hiding the stretch', () async {
    // Woke five minutes ago, whatever the clock says now: the night has not
    // settled yet (a fixed 01:59 wake reads as settled by the evening).
    final justWoke = DateTime.now().subtract(const Duration(minutes: 5));
    final fellAsleep = justWoke.subtract(const Duration(hours: 3, minutes: 40));
    final repo =
        await seed(settled: false, onsetAt: fellAsleep, wakeAt: justWoke);
    SleepDiscard.add(fellAsleep.millisecondsSinceEpoch ~/ 1000,
        fellAsleep.millisecondsSinceEpoch ~/ 1000 + 3 * 3600);
    final s = await repo.getDaySleepV2(todayLabel());
    expect(s['has_sleep'], false);
  });

  testWidgets('Activities shows the sleep row, not NO SLEEP', (t) async {
    final repo = (await t.runAsync(() => seed(settled: true)))!;
    final night = (await t.runAsync(() => repo.getDaySleepV2(todayLabel())))!;
    t.view.physicalSize = const Size(360 * 3, 1600 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: HomeMyDay(
            day: todayLabel(),
            night: night,
            sessions: const [],
            onExpand: () {},
            onSleep: () {},
            onSession: (_) {},
            onAdd: () {},
            onAddSleep: () {},
          ),
        ),
      ),
    ));
    expect(find.text('NO SLEEP'), findsNothing);
    expect(find.byType(HomeActivityRow), findsOneWidget);
  });
}
