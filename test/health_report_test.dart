// Health report: sections from the period's series, what was not measured,
// figures in each measure's unit, a PDF that builds; and the printed lab
// date replacing the upload-day default.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/health_report.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/report/health_report_pdf.dart';
import 'package:openstrap_edge/ui2/hormonal/labs.dart' show labDateToUse;

const _to = '2026-12-17';
String _d(int n) {
  final d = DateTime.parse(_to);
  return dayLabelOf(DateTime(d.year, d.month, d.day + n, 12));
}

void main() {
  final series = {
    'tst_min': {for (var i = 0; i < 30; i++) _d(-i): i < 15 ? 480.0 : 420.0},
    'resting_hr': {for (var i = 0; i < 30; i++) _d(-i): 52.0},
    'hrv': {_d(-1): 60.0}, // too few
  };

  test('sections, change, not measured', () {
    final s = reportSections(reportFrom(_to, 30), _to, series);
    expect([for (final x in s.sections) x.measure.key], ['tst_min', 'resting_hr']);
    final sleep = s.sections.first;
    expect(reportFigure(sleep, sleep.mean), '7.5 h');
    expect(sleep.change, closeTo(60, .01));
    expect(reportChange(sleep, sleep.change!), '+1.0 h');
    expect(s.notMeasured, contains('Heart rate variability'));
  });

  test('the PDF builds', () async {
    final s = reportSections(reportFrom(_to, 30), _to, series);
    final bytes = await buildHealthReportPdf(HealthReport(
      from: reportFrom(_to, 30),
      to: _to,
      days: 30,
      sections: s.sections,
      notMeasured: s.notMeasured,
      flags: [(day: _d(-3), title: 'Resting heart rate has been raised')],
      labs: const [LabLine('vitamin_d', '2026-12-01', 32, 'ng/mL')],
      meds: const [MedLine('Iron', 20, 2)],
      name: 'Test Person',
      age: 30,
      sex: 'Male',
    ));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    // A copy to look at, only when renders are asked for.
    final out = Platform.environment['SHOTS_OUT'];
    if (out != null) File('$out/health_report.pdf').writeAsBytesSync(bytes);
    expect(bytes.length, greaterThan(2000));
  });

  test('sections across spring-forward DST split evenly and build PDF',
      () async {
    // 2026-03-08 (US) and 2026-03-29 (EU) both fall in this 30-day window.
    const to = '2026-04-05';
    final from = reportFrom(to, 30);
    final dstSeries = {
      'resting_hr': {
        for (var i = 0; i < 30; i++)
          dayLabelOf(DateTime(2026, 4, 5 - i, 12)): i < 15 ? 50.0 : 60.0,
      },
    };
    final s = reportSections(from, to, dstSeries);
    expect(s.sections.single.change, closeTo(-10.0, 0.01));
    final bytes = await buildHealthReportPdf(HealthReport(
      from: from,
      to: to,
      days: 30,
      sections: s.sections,
    ));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('printed lab date', () {
    final made = DateTime(2026, 12, 17, 9).millisecondsSinceEpoch;
    expect(labDateToUse('2026-11-30', '2026-12-17', made), '2026-11-30');
    // A date the user picked stays.
    expect(labDateToUse('2026-11-30', '2026-12-10', made), isNull);
    expect(labDateToUse('', '2026-12-17', made), isNull);
    expect(labDateToUse('2099-01-01', '2026-12-17', made), isNull);
  });
}
