// The doctor-style health report: today's running strain, the sign of a change
// that rounds to nothing, the half-way day across a clock change, and what
// loadHealthReport reads from the store (rhythm flags, lab names).

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/health_report.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/ui2/screens/health_report_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _to = '2026-12-17';
String _d(int n) => dayLabelBefore(_to, -n)!;

void main() {
  test("today's strain is still running and is not the period's lowest", () {
    final s = reportSections(reportFrom(_to, 30), _to, {
      'strain': {for (var i = 1; i < 10; i++) _d(-i): 12.0, _to: 0.4},
    }, today: _to);
    expect(s.sections.single.min, 12);
    expect(s.sections.single.mean, 12);
  });

  test('a change that rounds to nothing carries no sign', () {
    final s = reportSections(reportFrom(_to, 30), _to, {
      'resting_hr': {for (var i = 0; i < 30; i++) _d(-i): i < 15 ? 52.2 : 52.0},
    });
    final x = s.sections.single;
    expect(reportChange(x, x.change!), '±0 bpm');
  });

  // Fails only in a zone with a spring-forward in these days
  // (TZ=Europe/London); passes everywhere else either way.
  test('the second half starts on the same day across a clock change', () {
    // 14 days, 20 Mar to 2 Apr 2026: the second half starts 27 Mar.
    final s = reportSections('2026-03-20', '2026-04-02', {
      'hrv': {
        '2026-03-20': 10, '2026-03-21': 10, //
        '2026-03-26': 40,
        '2026-03-27': 20, '2026-03-28': 20,
      },
    });
    expect(s.sections.single.change, closeTo(20 - 20, .001));
  });

  test('rhythm flags and lab names come out of the store', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'bughunt_reports_health_report.db';
    await databaseFactory.deleteDatabase(
        '${await getDatabasesPath()}/${LocalDb.dbName}');
    final db = await LocalDb.instance;
    await db.insert('metric_series',
        {'date': _d(-3), 'key': 'irregular_rhythm_flag', 'value': 1.0});
    await db.insert('metric_series',
        {'date': _d(-4), 'key': 'irregular_rhythm_flag', 'value': 0.0});
    await db.insert('lab_result', {
      'marker': 'vitamin_d',
      'taken_on': _d(-5),
      'value': 32.0,
      'unit': 'ng/mL',
      'updated_at': 0,
    });

    final r = await loadHealthReport(null, _to, 30);
    expect(r.flags.map((f) => f.day), [_d(-3)]);
    expect(r.flags.single.title, contains('Irregular'));
    expect(r.labs.single.marker, 'Vitamin D (25-OH)');
    await LocalDb.close();
  });
}
