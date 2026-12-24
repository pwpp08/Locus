// The health report's sheet: pick 30 days, 90 days or a year, then the PDF
// is built on the phone (report/health_report_pdf.dart) and handed to the
// share sheet. Nothing leaves the phone unless the user sends it.

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../compute/findings.dart';
import '../../compute/health_report.dart';
import '../../data/day_label.dart';
import '../../data/db.dart';
import '../../data/lab_catalogue.dart';
import '../../data/local_repository.dart';
import '../../report/health_report_pdf.dart';
import '../../sync/background_sync.dart' show loadHeadlessProfile;
import '../ui2.dart';
import 'home_screen.dart' show repoOf;
import 'trend_view.dart' show TrendLoader, kWeightTrend;

Future<void> openHealthReport(BuildContext c) => AppSheet.show<void>(c,
    title: 'Health report', child: const HealthReportPicker());

/// Everything the report reads for the [days] up to [today].
Future<HealthReport> loadHealthReport(
    LocalRepository? repo, String today, int days) async {
  final from = reportFrom(today, days);
  final loader = TrendLoader(repo);
  final series = <String, Map<String, double>>{
    for (final m in kReportMeasures)
      if (m.key != 'weight') m.key: await loader.series(m.key),
    'weight': await loader.daily(kWeightTrend),
  };
  final s = reportSections(from, today, series, today: today);
  bool inside(String? d) =>
      d != null && d.compareTo(from) >= 0 && d.compareTo(today) <= 0;

  final flags = <({String day, String title})>[];
  try {
    final cd = await LocalDb.crossDayStats();
    if (cd != null) {
      for (final f in findingsHistory(cd)) {
        if (f.medical && inside(f.date)) {
          flags.add((day: f.date, title: f.title));
        }
      }
    }
  } catch (_) {}
  // Rhythm flags are not in the rollup; they live in the metric series.
  try {
    for (final r in await LocalDb.metricSeries('irregular_rhythm_flag')) {
      final d = r['date'] as String?;
      if (inside(d) && ((r['value'] as num?) ?? 0) > 0) {
        flags.add((
          day: d!,
          title: Finding(FindingKind.irregularRhythm, d).title,
        ));
      }
    }
  } catch (_) {}
  // Newest first, as the rollup's flags already are.
  flags.sort((a, b) => b.day.compareTo(a.day));

  final labs = <LabLine>[];
  try {
    final custom = {
      for (final d in await LocalDb.labMarkerDefs())
        '${d['key']}': '${d['label']}',
    };
    for (final r in await LocalDb.labResults()) {
      final d = r['taken_on'] as String?;
      final v = (r['value'] as num?)?.toDouble();
      if (inside(d) && v != null) {
        final key = '${r['marker']}';
        final label = labMarker(key)?.label ?? custom[key] ?? key;
        labs.add(LabLine(label, d!, v, '${r['unit'] ?? ''}'));
      }
    }
  } catch (_) {}

  final meds = <MedLine>[];
  try {
    final db = await LocalDb.instance;
    for (final r in await db.rawQuery('''
      SELECT COALESCE(m.label, d.med_key) AS name,
             SUM(CASE WHEN d.taken_ts IS NOT NULL THEN 1 ELSE 0 END) AS taken,
             SUM(CASE WHEN d.skipped = 1 THEN 1 ELSE 0 END) AS skipped
      FROM med_dose d LEFT JOIN med_def m ON m.key = d.med_key
      WHERE d.date >= ? AND d.date <= ?
      GROUP BY name ORDER BY name
    ''', [from, today])) {
      meds.add(MedLine('${r['name']}', (r['taken'] as num?)?.toInt() ?? 0,
          (r['skipped'] as num?)?.toInt() ?? 0));
    }
  } catch (_) {}

  String? name;
  int? age;
  String? sex;
  try {
    final p = await repo?.getProfile();
    final n = p?['name'];
    if (n is String && n.trim().isNotEmpty) name = n.trim();
  } catch (_) {}
  try {
    final p = await loadHeadlessProfile();
    age = p.ageYears?.round();
    sex = switch ((p.sex ?? '').toLowerCase()) {
      'm' || 'male' => 'Male',
      'f' || 'female' => 'Female',
      _ => null,
    };
  } catch (_) {}

  return HealthReport(
    from: from,
    to: today,
    days: days,
    sections: s.sections,
    notMeasured: s.notMeasured,
    flags: flags,
    labs: labs,
    meds: meds,
    name: name,
    age: age,
    sex: sex,
  );
}

class HealthReportPicker extends StatefulWidget {
  const HealthReportPicker({super.key});

  @override
  State<HealthReportPicker> createState() => _HealthReportPickerState();
}

class _HealthReportPickerState extends State<HealthReportPicker> {
  int _i = 1;
  bool _busy = false;

  Future<void> _make() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final repo = repoOf(context);
    try {
      final days = kReportPeriods[_i];
      final r = await loadHealthReport(repo, todayLabel(), days);
      final bytes = await buildHealthReportPdf(r);
      await Share.shareXFiles([
        XFile.fromData(bytes,
            mimeType: 'application/pdf',
            name: 'health-report-${r.from}-to-${r.to}.pdf'),
      ]);
    } catch (e) {
      messenger.showSnackBar(
          const SnackBar(content: Text('The report could not be made.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'A summary of your sleep, heart, recovery and other measures with a '
          'chart for each, plus any flags, lab results and medication. Made on '
          'your phone; you choose who gets it.',
          textAlign: TextAlign.center,
          style: F.cap.copyWith(color: p.ink2, height: 1.4),
        ),
        const SizedBox(height: S.x4),
        RangeSegments(
          const ['30 DAYS', '90 DAYS', '1 YEAR'],
          _i,
          (i) => setState(() => _i = i),
          width: null,
        ),
        const SizedBox(height: S.x4),
        BigButton(_busy ? 'Making the PDF…' : 'Create PDF',
            fill: true,
            icon: LucideIcons.fileText,
            onTap: _busy ? null : _make),
        const SizedBox(height: S.x2),
      ],
    );
  }
}
