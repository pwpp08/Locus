// The coach's Stress Monitor tool: the app's own 0-3 minute scores, for the
// day asked, honest when there is nothing behind a day.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_figure_spec.dart';
import 'package:openstrap_edge/coach/coach_intraday.dart';
import 'package:openstrap_edge/data/local_repository.dart';

const today = '2026-05-22';
final now = DateTime(2026, 5, 22, 22, 41);

class _Repo extends LocalRepository {
  final int days = 15;
  _Repo();

  int _ts(String day, int h, int m) {
    final d = DateTime.parse(day);
    return DateTime(d.year, d.month, d.day, h, m).millisecondsSinceEpoch ~/ 1000;
  }

  @override
  Future<Map<String, dynamic>> getDayTimeline(String date) async {
    final ago = DateTime.parse(today).difference(DateTime.parse(date)).inDays;
    if (ago < 0 || ago >= days) return const {};
    final hr = <Map<String, num>>[], hrv = <Map<String, num>>[];
    final end = date == today ? 22 * 60 + 41 : 23 * 60;
    for (var m = 0; m <= end; m++) {
      final asleep = m < 6 * 60 + 30;
      final rough = date == today && m >= 13 * 60 && m < 14 * 60 + 30;
      final h = asleep ? 52 : rough ? 84 : 64 + (m % 7);
      final v = asleep ? 95 : rough ? 38 : 70 - (m % 5);
      final t = _ts(date, m ~/ 60, m % 60);
      hr.add({'t': t, 'v': h});
      hrv.add({'t': t, 'v': v});
    }
    return {'date': date, 'hr': hr, 'hrv': hrv, 'activity': <Map>[], 'sleep': []};
  }

  @override
  Future<List<Map<String, dynamic>>> getSessions(
          {int? from, int? to, bool includeDetected = true}) async =>
      [];
}

void main() {
  test('two days of stress: 0-3 rows, minutes, axis, honest scale', () async {
    final r = await coachIntraday(
        _Repo(), {'metric': 'stress', 'dates': ['2026-05-21', today]},
        now: now);
    final j = jsonDecode(r.text) as Map<String, dynamic>;
    expect(j['scale'], contains('0 (calm) to 3'));
    final days = (j['days'] as List).cast<Map>();
    expect(days.map((d) => d['state']), ['ok', 'ok']);
    final m = days.last['minutes'] as Map;
    expect(m['low'] + m['medium'] + m['high'], days.last['scored_minutes']);
    expect(days.last['peak']['at'], matches(RegExp(r'^\d\d:\d\d$')));
    expect(r.rows, hasLength(288));
    expect(r.rows!.first.keys, containsAll(['time', '2026-05-21', today]));
    expect(r.rows!.first['time'], '00:00');
    // later than the data ends: no score, not a zero
    expect(r.rows!.last[today], isNull);
    for (final row in r.rows!) {
      for (final d in ['2026-05-21', today]) {
        final v = row[d] as double?;
        if (v != null) expect(v, inInclusiveRange(0, 3));
      }
    }
    expect(r.axis, (min: 0.0, max: 3.0, ticks: 4));
    expect(j['chart'], contains('"time"'));
  });

  test('a day with nothing says so and draws nothing', () async {
    final r = await coachIntraday(
        _Repo(), {'metric': 'stress', 'dates': ['2026-04-01']}, now: now);
    final j = jsonDecode(r.text) as Map<String, dynamic>;
    final d = (j['days'] as List).single as Map;
    expect(d['state'], anyOf('calibrating', 'no_data'));
    expect(d['why'], isNotNull);
    expect(r.rows, isNull);
    expect(j['chart'], contains('Nothing to draw'));
    final hr = await coachIntraday(
        _Repo(), {'metric': 'heart_rate', 'dates': ['2026-04-01']}, now: now);
    expect(hr.rows, isNull);
  });

  test('heart rate buckets and the step', () async {
    final r = await coachIntraday(
        _Repo(), {'metric': 'heart_rate', 'dates': [today], 'step_minutes': 30},
        now: now);
    expect(r.rows, hasLength(48));
    expect(r.unit, 'bpm');
    expect(r.axis, isNull);
    expect(r.rows![1]['time'], '00:30');
    expect(r.rows!.first[today], 52);
  });

  test('bad requests are answered, not thrown', () async {
    for (final args in [
      {'metric': 'mood', 'dates': [today]},
      {'metric': 'stress', 'dates': ['yesterday']},
      {'metric': 'stress', 'dates': ['2026-05-23']},
      {'metric': 'stress', 'dates': ['2026-05-20', '2026-05-21', today]},
    ]) {
      final r = await coachIntraday(_Repo(), args, now: now);
      expect(jsonDecode(r.text)['error'], isNotNull, reason: '$args');
      expect(r.rows, isNull);
    }
  });

  test('a stress figure gets the 0-3 axis and clock labels', () async {
    final r = await coachIntraday(
        _Repo(), {'metric': 'stress', 'dates': ['2026-05-21', today]},
        now: now);
    final book = FigureBook();
    final out = book.noteQuery(r.text, r.rows, axis: r.axis, unit: r.unit);
    final id = (jsonDecode(out) as Map)['query_id'];
    final fig = book.prepare({
      'type': 'multi_series',
      'title': 'Stress, yesterday and today',
      'data': {
        'query': id,
        'x': 'time',
        'y': ['2026-05-21', today],
        'names': ['Yesterday', 'Today'],
      },
    });
    expect(fig.error, isNull);
    expect(fig.spec!['axis'], {'min': 0.0, 'max': 3.0, 'ticks': 4});
    expect((fig.spec!['x_labels'] as List).first, '00:00');
    expect((fig.spec!['x_labels'] as List)[144], '12:00');
  });

  test('epoch-second and minute x columns read as clock times', () {
    final t = DateTime(2026, 5, 22, 7, 5).millisecondsSinceEpoch ~/ 1000;
    expect(clockLabels('t', [t, t + 3600]), ['07:05', '08:05']);
    expect(clockLabels('minute', [0, 660, 1320]), ['00:00', '11:00', '22:00']);
    expect(clockLabels('value', [0, 660]), isNull);
    expect(clockLabels('date', ['2026-05-22']), isNull);
  });
}
