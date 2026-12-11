import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ai/lab_ai.dart';
import 'package:openstrap_edge/data/lab_catalogue.dart';
import 'package:openstrap_edge/hormonal/cycle_model.dart';
import 'package:openstrap_edge/hormonal/pregnancy_model.dart';

Set<String> _run(String start, int days) => {
  for (var i = 0; i < days; i++) dayKey(plusDays(dayOf(start), i)),
};

void main() {
  group('cycle model', () {
    final model = CycleModel.from(
      period: {
        ..._run('2026-01-01', 5),
        ..._run('2026-01-29', 4),
        ..._run('2026-02-28', 5),
      },
    );

    test('runs of period days become cycles with their lengths', () {
      expect(model.cycles.length, 3);
      expect(model.cycles[0].length, 28);
      expect(model.cycles[1].length, 30);
      expect(model.cycles[2].current, isTrue);
      expect(model.cycles[1].periodDays, 4);
    });

    test('the typical length is the median of finished cycles', () {
      expect(model.cycleLength, 29);
      expect(model.periodLength, 5);
      expect(model.variation, 2);
    });

    test('phases: menstrual, follicular, ovulatory, luteal', () {
      expect(model.phaseOn(dayOf('2026-01-03')), CyclePhase.menstrual);
      expect(model.phaseOn(dayOf('2026-01-08')), CyclePhase.follicular);
      // 28-day cycle: estimated ovulation on day 14, ±1 day ovulatory.
      expect(model.phaseOn(dayOf('2026-01-14')), CyclePhase.ovulatory);
      expect(model.phaseOn(dayOf('2026-01-20')), CyclePhase.luteal);
      expect(model.phaseOn(dayOf('2025-12-20')), isNull);
    });

    test('a logged ovulation moves the estimate', () {
      final m = CycleModel.from(
        period: _run('2026-01-01', 5),
        ovulation: {'2026-01-18'},
      );
      expect(m.phaseOn(dayOf('2026-01-14')), CyclePhase.follicular);
      expect(m.phaseOn(dayOf('2026-01-18')), CyclePhase.ovulatory);
    });

    test('hormonal contraception: only period days have a phase', () {
      final m = CycleModel.from(period: _run('2026-01-01', 5), phases: false);
      expect(m.phaseOn(dayOf('2026-01-02')), CyclePhase.menstrual);
      expect(m.phaseOn(dayOf('2026-01-14')), isNull);
    });

    test('a hidden cycle is left out', () {
      final m = CycleModel.from(
        period: {..._run('2026-01-01', 5), ..._run('2026-01-29', 5)},
        hidden: {'2026-01-01'},
      );
      expect(m.cycles.length, 1);
      expect(dayKey(m.cycles.single.start), '2026-01-29');
    });

    test('the next period is a window around the typical length', () {
      final (a, b) = model.nextPeriod()!;
      expect(a.isBefore(b), isTrue);
      final mid = plusDays(dayOf('2026-02-28'), model.cycleLength);
      expect(!a.isAfter(mid) && !b.isBefore(mid), isTrue);
    });

    test('fewer than two finished cycles use the setup answer', () {
      final m = CycleModel.from(
        period: _run('2026-01-01', 5),
        settingLength: 32,
      );
      expect(m.cycleLength, 32);
      expect(m.variation, isNull);
    });
  });

  group('pregnancy model', () {
    final due = dayOf('2026-10-07');

    test('weeks count from 280 days before the due date', () {
      expect(pregnancyWeek(due, conceptionOf(due)), 1);
      expect(pregnancyWeek(due, plusDays(conceptionOf(due), 7)), 2);
      expect(pregnancyWeek(due, due), 41);
      expect(weeksRemaining(due, plusDays(due, -14)), 2);
      expect(weeksRemaining(due, plusDays(due, 3)), 0);
    });

    test('trimesters', () {
      expect(trimesterOf(13), 1);
      expect(trimesterOf(14), 2);
      expect(trimesterOf(27), 2);
      expect(trimesterOf(28), 3);
      expect(trimesterOrdinal(3), '3rd');
    });

    test('the expected trend: RHR rises, HRV falls, both return', () {
      expect(expectedShift(PregMetric.rhr, 0), closeTo(0, .5));
      expect(expectedShift(PregMetric.rhr, 33), greaterThan(8));
      expect(expectedShift(PregMetric.hrv, 33), lessThan(-.1));
      expect(expectedShift(PregMetric.rhr, 52).abs(), lessThan(2));
    });
  });

  group('lab report parsing', () {
    test('known markers, converted to the catalogue unit', () {
      final r = parseLabAi('''
Here you go:
{"name": "Annual check", "date": "2026-03-22", "results": [
  {"key": "ferritin", "value": "42", "unit": "ug/L"},
  {"key": "vitamin_d", "value": 75, "unit": "nmol/L"},
  {"key": "unknown_marker", "value": 3, "unit": "x"},
  {"key": "hemoglobin", "value": -1, "unit": "g/dL"}
]}''');
      expect(r.name, 'Annual check');
      expect(r.date, '2026-03-22');
      expect(r.values['ferritin'], closeTo(42, .01));
      expect(r.values['vitamin_d'], closeTo(75 / 2.496, .1));
      expect(r.values.containsKey('unknown_marker'), isFalse);
      expect(r.values.containsKey('hemoglobin'), isFalse);
    });

    test('a unit with no known conversion is dropped, not guessed', () {
      final m = kLabMarkersByKey['ferritin']!;
      expect(toCatalogueUnit(m, 10, 'furlongs'), isNull);
      expect(toCatalogueUnit(m, 10, m.unit), 10);
    });

    test('garbage and a bad date give an empty reading', () {
      expect(parseLabAi('not json').values, isEmpty);
      expect(parseLabAi('{"date": "22/03/2026", "results": []}').date, '');
    });
  });
}
