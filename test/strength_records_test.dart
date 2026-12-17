// Set types and records: a warm-up never sets a record or the top set, the
// best estimated one-rep max ignores sets past 12 reps, and the exercise
// page's records card shows them.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/strength_stats.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart';
import 'package:openstrap_edge/ui2/screens/strength_detail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';
import 'support/strength_shots.dart';

const _day = 86400;
LoggedRow _r(String s, String k, int reps, double? kg, int ts,
        [String? kind]) =>
    (session: s, key: k, reps: reps, kg: kg, ts: ts, kind: kind);

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('SetKind round-trips and letters', () {
    for (final k in SetKind.values) {
      expect(SetKind.of(k.name), k);
    }
    expect(SetKind.of(null), SetKind.working);
    expect(SetKind.warmup.letter, 'W');
    expect(SetKind.working.letter, isNull);
  });

  test('a warm-up is never the top set or a record', () {
    final at = DateTime(2026, 12, 1);
    final log = StrengthLog([
      LoggedSet('bench', 5, loadKg: 120, at: at, kind: SetKind.warmup),
      LoggedSet('bench', 5, loadKg: 100, at: at),
    ]);
    expect(log.topSet!.loadKg, 100);
    expect(
        recordOneRepMax(
            LoggedSet('bench', 5, loadKg: 120, at: at, kind: SetKind.warmup)),
        isNull);
    final rows = [
      _r('a', 'bench', 5, 120, 1, 'warmup'),
      _r('a', 'bench', 5, 100, 2),
    ];
    expect(loggedRecords(rows)['bench']!.value, 100);
  });

  test('best one-rep max: Epley, 12 reps at most', () {
    final rows = [
      _r('a', 'bench', 5, 100, 1), // 116.7
      _r('b', 'bench', 20, 90, 2), // ignored, past 12 reps
      _r('c', 'bench', 1, 110, 3), // 113.7
    ];
    expect(bestOneRm(rows)['bench']!.value, closeTo(116.67, .01));
    expect(recordProgress('bench', RecordKind.oneRm, rows).length, 2);
  });

  testWidgets('records card: one-rep max, heaviest, most reps', (t) async {
    final key = exerciseLibrary.first.key;
    final rows = [
      for (var i = 0; i < 6; i++) ...[
        _r('s$i', key, 10, 30, 1795100000 + i * 3 * _day, 'warmup'),
        _r('s$i', key, 8, 60.0 + i * 2.5, 1795100000 + i * 3 * _day + 60),
        _r('s$i', key, 6, 65.0 + i * 2.5, 1795100000 + i * 3 * _day + 180),
      ],
    ];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: RecordsHero(exerciseKey: key, rows: rows)))));
    await t.pumpAndSettle();
    expect(find.text('EST. ONE-REP MAX'), findsOneWidget);
    expect(find.text('HEAVIEST'), findsOneWidget);
    expect(find.text('MOST REPS'), findsOneWidget);
    await shot(t, 'records_detail',
        ExerciseDetailScreen(exerciseKey: key, rows: rows),
        settle: 14, height: 1700);
  });
}
