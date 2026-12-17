// Each set on the strength card carries the same set from the same weekday a
// week ago (the user, 2026-12-17), "Last week 80 kg × 8 reps", and nothing
// when that day had no such set.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final at = DateTime(2026, 12, 10, 18);

  setUp(() async {
    SharedPreferences.setMockInitialValues(const {});
    await Prefs.ensureLoaded();
    weekAgoSets
      ..clear()
      ..['bench_press'] = [
        LoggedSet('bench_press', 8, loadKg: 80, at: at),
        LoggedSet('bench_press', 7, loadKg: 82.5, at: at),
      ]
      ..['pull_up'] = [LoggedSet('pull_up', 9, at: at)];
  });

  test('set by set, in kilograms or pounds', () {
    expect(weekAgoRef('bench_press', 0, imperial: false),
        'Last week 80 kg × 8 reps');
    expect(weekAgoRef('bench_press', 1, imperial: false),
        'Last week 82.5 kg × 7 reps');
    expect(weekAgoRef('bench_press', 0, imperial: true),
        'Last week 176 lb × 8 reps');
    expect(weekAgoRef('pull_up', 0, imperial: false), 'Last week 9 reps');
  });

  test('no reference past last week\'s sets, or for a new lift', () {
    expect(weekAgoRef('bench_press', 2, imperial: false), isNull);
    expect(weekAgoRef('squat', 0, imperial: false), isNull);
  });

  test('the card carries it', () {
    final n = strengthNotice('bench_press', row: 1, of: 3, reps: 8, kg: 82.5);
    expect(n.ref, 'Last week 82.5 kg × 7 reps');
    expect(strengthNotice('squat', row: 0, of: 3, reps: 5, kg: 100).ref, isNull);
  });
}
