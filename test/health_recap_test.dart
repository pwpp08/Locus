// The recap, the sick period and the Your Patterns cards read off stored
// series: what each figure is on a known stretch of days, and that thin data
// gives null rather than a number.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/health_recap.dart';
import 'package:openstrap_edge/compute/period_report.dart';

import 'support/recap_fixtures.dart';

void main() {
  test('a healthy month against the one before', () {
    final r = periodRecap(
      span: ReportSpan.month,
      day: '2026-11-10',
      today: recapToday,
      series: recapSeries(),
      sessions: recapSessionList(),
      sick: recapSick(),
    );
    expect(r.sickMode, isFalse);
    expect(r.from, '2026-11-01');
    // Nov 1 and Nov 30 2026 are a lone Sunday and a lone Monday: too little
    // of a week to stand as one.
    expect(r.weeks.first.from, '2026-11-02');
    expect(r.weeks.last.to, '2026-11-29');
    expect(r.weeks, hasLength(4));
    expect(r.green + r.yellow + r.red, 30);
    expect(r.hoursNow, greaterThan(0));
    expect(r.time.first.$1, 'weightlifting');
    expect(r.now['recovery'], isNotNull);
    expect(r.before['recovery'], isNotNull);
  });

  test('a month holding an illness is told against the normal before it', () {
    final r = periodRecap(
      span: ReportSpan.month,
      day: '2026-10-10',
      today: recapToday,
      series: recapSeries(),
      sessions: recapSessionList(),
      sick: recapSick(),
    );
    expect(r.sickMode, isTrue);
    expect(r.sickFrom, '2026-10-05');
    expect(r.sickTo, '2026-10-27');
    expect(r.sick.length, 23);
    // Only the 8 healthy mornings are counted.
    expect(r.green + r.yellow + r.red, 8);
    expect(r.now['hrv']! < r.before['hrv']!, isTrue);
    expect(r.worst['resting_hr'], isNotNull);
    expect(r.bounce, isNotNull);
    expect(r.bounce!.days, hasLength(3));
  });

  test('nothing stored is null, not zero', () {
    final r = periodRecap(
      span: ReportSpan.week,
      day: '2026-11-10',
      today: recapToday,
      series: const {},
      sessions: const [],
      sick: const {},
    );
    expect(r.isEmpty, isTrue);
    expect(r.now['recovery'], isNull);
    expect(r.lowest, isNull);
  });

  test('the forecast finds strain lowering and sleep raising recovery', () {
    final m = fitForecast(
        series: recapSeries(), sick: recapSick(), before: recapToday)!;
    expect(m.bs, lessThan(0));
    expect(m.bh, greaterThan(0));
    final ch = m.chances(70);
    expect(ch.red + ch.yellow + ch.green, closeTo(1, 1e-6));
    expect(ch.green, greaterThan(ch.red));
    final check = checkForecast(
        series: recapSeries(), sick: recapSick(), today: recapToday)!;
    expect(check.points, hasLength(14));
    expect(check.offBy, lessThan(check.offByAverage));
  });

  test('the forecast waits for enough mornings', () {
    final s = recapSeries();
    final thin = {
      for (final e in s.entries)
        e.key: {
          for (final d in e.value.entries)
            if (d.key.compareTo(shiftLabel(recapToday, -10)) > 0) d.key: d.value
        }
    };
    expect(fitForecast(series: thin, sick: const {}, before: recapToday),
        isNull);
  });

  test('what moves HRV: every session type and rest', () {
    final s = recapSeries();
    final rows = movesAfter(
      outcome: s['hrv']!,
      groups: sessionGroups(recapSessionList(),
          today: recapToday,
          isRecovery: (t) => t == 'sauna',
          dataDays: s['hrv']!.keys.toSet()),
      sick: recapSick(),
    );
    final keys = rows.map((r) => r.key).toSet();
    expect(keys, containsAll(['weightlifting', 'cycling', 'rest']));
    expect(keys, isNot(contains('sauna')));
    for (var i = 1; i < rows.length; i++) {
      expect(rows[i].delta >= rows[i - 1].delta, isTrue);
    }
  });

  test('twelve Monday weeks of hours by type', () {
    final w = weeklyHours(recapSessionList(), today: recapToday);
    expect(w, hasLength(12));
    expect(DateTime.parse(w.first.$1).weekday, DateTime.monday);
    expect(w.last.$1, '2026-12-14');
    expect(topTypes(w).first, 'weightlifting');
  });

  test('a sick period: its window, its normal and the mornings after', () {
    final st = sickStats(
      from: '2026-10-05',
      to: '2026-10-27',
      today: recapToday,
      series: recapSeries(),
      sick: recapSick(),
    );
    expect(DateTime.parse(st.window.first).weekday, DateTime.monday);
    expect(st.window.first.compareTo('2026-10-05') < 0, isTrue);
    expect(st.normals['recovery'], isNotNull);
    expect(st.during['resting_hr']! > st.normals['resting_hr']!.mean, isTrue);
    expect(st.bounce!.days.first.day, '2026-10-28');
  });
}
