// health_report.dart — what the doctor-style report says, before it is
// laid out (report/health_report_pdf.dart). Pure: series in, sections out.
//
// One section per measure: the period's mean, its range, how the second half
// of the period compares with the first, and the daily values for the chart.
// A measure with fewer than [kReportMinDays] values in the period is left
// out; the report says which were not measured rather than printing dashes.

import '../data/day_label.dart' show calendarDaysBetween;

const int kReportMinDays = 3;

/// The periods offered.
const kReportPeriods = [30, 90, 365];

typedef ReportMeasure = ({
  String key,
  String title,
  String unit,
  int decimals,

  /// What it is, in one line a clinician would accept.
  String about,
});

const List<ReportMeasure> kReportMeasures = [
  (key: 'tst_min', title: 'Sleep duration', unit: 'h', decimals: 1,
      about: 'Total sleep per night, from the wearable.'),
  (key: 'resting_hr', title: 'Resting heart rate', unit: 'bpm', decimals: 0,
      about: 'Lowest sustained overnight heart rate.'),
  (key: 'hrv', title: 'Heart rate variability', unit: 'ms', decimals: 0,
      about: 'Overnight RMSSD.'),
  (key: 'recovery', title: 'Recovery', unit: '%', decimals: 0,
      about: 'Morning readiness score from HRV, resting heart rate and sleep.'),
  (key: 'strain', title: 'Daily strain', unit: '', decimals: 1,
      about: 'Cardiovascular load per day, 0 to 21.'),
  (key: 'resp_rate', title: 'Respiratory rate', unit: '/min', decimals: 1,
      about: 'Overnight breaths per minute.'),
  (key: 'spo2', title: 'Blood oxygen (SpO2)', unit: '%', decimals: 0,
      about: 'Overnight average, where the device reports it.'),
  (key: 'skin_temp', title: 'Skin temperature', unit: 'SD', decimals: 1,
      about: 'Overnight deviation from the personal baseline, in standard '
          'deviations.'),
  (key: 'weight', title: 'Body weight', unit: 'kg', decimals: 1,
      about: 'Smoothed trend of logged weights.'),
];

class ReportSection {
  final ReportMeasure measure;

  /// The period's daily values, oldest first.
  final List<({String day, double v})> points;
  final double mean, min, max;

  /// Mean of the second half minus mean of the first; null when either half
  /// is too thin to say.
  final double? change;
  const ReportSection(
      this.measure, this.points, this.mean, this.min, this.max, this.change);

  /// The figure in the measure's unit (minutes of sleep become hours).
  double show(double v) => measure.key == 'tst_min' ? v / 60 : v;
}

class LabLine {
  final String marker, takenOn, unit;
  final double value;
  const LabLine(this.marker, this.takenOn, this.value, this.unit);
}

class MedLine {
  final String name;
  final int taken, skipped;
  const MedLine(this.name, this.taken, this.skipped);
}

class HealthReport {
  final String from, to;
  final int days;
  final List<ReportSection> sections;
  final List<String> notMeasured;

  /// Observations the app raised in the period: (day, title).
  final List<({String day, String title})> flags;
  final List<LabLine> labs;
  final List<MedLine> meds;
  final String? name;
  final int? age;
  final String? sex;
  const HealthReport({
    required this.from,
    required this.to,
    required this.days,
    required this.sections,
    this.notMeasured = const [],
    this.flags = const [],
    this.labs = const [],
    this.meds = const [],
    this.name,
    this.age,
    this.sex,
  });
}

String _shift(String day, int n) {
  final d = DateTime.parse(day);
  final x = DateTime(d.year, d.month, d.day + n, 12);
  return '${x.year.toString().padLeft(4, '0')}-'
      '${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
}

/// The first day of a [days]-day period ending on [to].
String reportFrom(String to, int days) => _shift(to, -(days - 1));

/// One section per measure with enough values between [from] and [to].
({List<ReportSection> sections, List<String> notMeasured}) reportSections(
  String from,
  String to,
  Map<String, Map<String, double>> series, {
  List<ReportMeasure> measures = kReportMeasures,
  String? today,
}) {
  final out = <ReportSection>[];
  final missing = <String>[];
  for (final m in measures) {
    final s = series[m.key] ?? const <String, double>{};
    final pts = [
      for (final e in s.entries)
        if (e.key.compareTo(from) >= 0 &&
            e.key.compareTo(to) <= 0 &&
            e.value.isFinite &&
            // Today's strain is still building; as a day's figure it would be
            // the period's lowest.
            !(m.key == 'strain' && e.key == today))
          (day: e.key, v: e.value),
    ]..sort((a, b) => a.day.compareTo(b.day));
    if (pts.length < kReportMinDays) {
      missing.add(m.title);
      continue;
    }
    final vs = [for (final p in pts) p.v];
    final mean = vs.reduce((a, b) => a + b) / vs.length;
    // Calendar days: a 23 h day in the period must not move the half-way day.
    final span =
        calendarDaysBetween(DateTime.parse(from), DateTime.parse(to)) + 1;
    final mid = _shift(from, span ~/ 2);
    final a = [for (final p in pts) if (p.day.compareTo(mid) < 0) p.v];
    final b = [for (final p in pts) if (p.day.compareTo(mid) >= 0) p.v];
    double? change;
    if (a.length >= 2 && b.length >= 2) {
      change = b.reduce((x, y) => x + y) / b.length -
          a.reduce((x, y) => x + y) / a.length;
    }
    out.add(ReportSection(m, pts, mean, vs.reduce((x, y) => x < y ? x : y),
        vs.reduce((x, y) => x > y ? x : y), change));
  }
  return (sections: out, notMeasured: missing);
}

/// [v] with the measure's decimals and unit: "7.4 h", "52 bpm", "96%".
String reportFigure(ReportSection s, double v) {
  final n = s.show(v).toStringAsFixed(s.measure.decimals);
  final u = s.measure.unit;
  return u.isEmpty ? n : (u == '%' ? '$n%' : '$n $u');
}

/// "+1.2 h" / "−3 bpm" for a change, in the measure's unit.
String reportChange(ReportSection s, double d) {
  final v = s.show(d);
  final n = v.abs().toStringAsFixed(s.measure.decimals);
  // Signed by what is printed: "+0" says nothing moved and that it did.
  final sign = double.parse(n) == 0 ? '±' : (v > 0 ? '+' : '−');
  final u = s.measure.unit;
  return u.isEmpty ? '$sign$n' : (u == '%' ? '$sign$n%' : '$sign$n $u');
}
