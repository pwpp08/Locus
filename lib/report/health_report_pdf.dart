// The health report as a PDF: an A4 summary a clinician can read in a minute.
// Header (who, which period), a one-line-per-measure overview table, then a
// section per measure with its daily chart, then flags, lab results and
// medication. Black on white, one accent, the app's own typeface; nothing
// here interprets or diagnoses, it states what was measured.

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../compute/health_report.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
  'Nov', 'Dec',
];

String _date(String day) {
  final d = DateTime.parse(day);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// ASCII for the signs a PDF font might not carry.
String _plain(String s) => s.replaceAll('−', '-').replaceAll('±', '+/-');

final _ink = PdfColor.fromInt(0xFF111418);
final _ink2 = PdfColor.fromInt(0xFF5B6470);
final _line = PdfColor.fromInt(0xFFDDE1E6);
final _accent = PdfColor.fromInt(0xFF3F6E8F);
final _wash = PdfColor.fromInt(0xFFF3F5F7);

Future<Uint8List> buildHealthReportPdf(HealthReport r, {DateTime? now}) async {
  pw.Font? regular, bold;
  try {
    regular = pw.Font.ttf(
        await rootBundle.load('assets/fonts/Figtree/Figtree-400.ttf'));
    bold = pw.Font.ttf(
        await rootBundle.load('assets/fonts/Figtree/Figtree-700.ttf'));
  } catch (_) {
    // Tests without the asset bundle: the PDF's own Helvetica.
  }
  final theme = regular == null
      ? pw.ThemeData.base()
      : pw.ThemeData.withFont(base: regular, bold: bold);
  final made = now ?? DateTime.now();
  final doc = pw.Document(title: 'Health report', author: 'Locus');

  pw.TextStyle t(double size, {bool strong = false, PdfColor? color}) =>
      pw.TextStyle(
          fontSize: size,
          fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color ?? _ink);

  pw.Widget heading(String s) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 8),
        child: pw.Text(s, style: t(13, strong: true)),
      );

  final who = [
    if (r.name != null) r.name!,
    if (r.age != null) '${r.age} years',
    if (r.sex != null) r.sex!,
  ].join(' · ');

  doc.addPage(pw.MultiPage(
    theme: theme,
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(40, 40, 40, 36),
    footer: (ctx) => pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
            'Measured by a consumer wearable. Not a diagnosis; for discussion '
            'with a clinician.',
            style: t(7.5, color: _ink2)),
        pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: t(7.5, color: _ink2)),
      ],
    ),
    build: (ctx) => [
      // ── header
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Health report', style: t(22, strong: true)),
                pw.SizedBox(height: 4),
                pw.Text(
                    '${_date(r.from)} - ${_date(r.to)}  ·  ${r.days} days',
                    style: t(10.5, color: _ink2)),
              ],
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              if (who.isNotEmpty) pw.Text(who, style: t(10.5)),
              pw.Text('Made ${_date(_day(made))}', style: t(8.5, color: _ink2)),
            ],
          ),
        ],
      ),
      pw.SizedBox(height: 10),
      pw.Container(height: 2, color: _accent),

      // ── overview
      if (r.sections.isNotEmpty) ...[
        heading('Overview'),
        pw.TableHelper.fromTextArray(
          border: null,
          headerStyle: t(8.5, strong: true, color: _ink2),
          cellStyle: t(9.5),
          headerDecoration: pw.BoxDecoration(color: _wash),
          rowDecoration: pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: _line, width: .5))),
          cellAlignments: {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerRight,
            2: pw.Alignment.centerRight,
            3: pw.Alignment.centerRight,
            4: pw.Alignment.centerRight,
          },
          headers: ['MEASURE', 'AVERAGE', 'LOWEST', 'HIGHEST', 'CHANGE'],
          data: [
            for (final s in r.sections)
              [
                s.measure.title,
                reportFigure(s, s.mean),
                reportFigure(s, s.min),
                reportFigure(s, s.max),
                s.change == null ? '' : _plain(reportChange(s, s.change!)),
              ],
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Text(
            'Change: the second half of the period against the first.'
            '${r.notMeasured.isEmpty ? '' : ' Not measured in this period: ${r.notMeasured.join(', ')}.'}',
            style: t(8, color: _ink2)),
      ],

      // ── one section per measure
      for (final s in r.sections)
        pw.Container(
          margin: const pw.EdgeInsets.only(top: 14),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(children: [
                pw.Expanded(
                    child: pw.Text(s.measure.title, style: t(11.5, strong: true))),
                pw.Text('Average ${reportFigure(s, s.mean)}',
                    style: t(9.5, color: _ink2)),
              ]),
              pw.SizedBox(height: 2),
              pw.Text(s.measure.about, style: t(8, color: _ink2)),
              pw.SizedBox(height: 6),
              _chart(s, r.from, r.to, t),
            ],
          ),
        ),

      // ── flags
      heading('Flags raised by the app'),
      if (r.flags.isEmpty)
        pw.Text('None in this period.', style: t(9.5, color: _ink2))
      else
        for (final f in r.flags)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Row(children: [
              pw.SizedBox(width: 90, child: pw.Text(_date(f.day), style: t(9.5, color: _ink2))),
              pw.Expanded(child: pw.Text(_plain(f.title), style: t(9.5))),
            ]),
          ),

      // ── labs
      heading('Lab results'),
      if (r.labs.isEmpty)
        pw.Text('None logged in this period.', style: t(9.5, color: _ink2))
      else
        pw.TableHelper.fromTextArray(
          border: null,
          headerStyle: t(8.5, strong: true, color: _ink2),
          cellStyle: t(9.5),
          headerDecoration: pw.BoxDecoration(color: _wash),
          rowDecoration: pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: _line, width: .5))),
          cellAlignments: {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerLeft,
            2: pw.Alignment.centerRight,
          },
          headers: ['DATE', 'MARKER', 'VALUE'],
          data: [
            for (final l in r.labs)
              [
                _date(l.takenOn),
                l.marker,
                '${_num(l.value)}${l.unit.isEmpty ? '' : ' ${l.unit}'}',
              ],
          ],
        ),

      // ── medication
      heading('Medication'),
      if (r.meds.isEmpty)
        pw.Text('None logged in this period.', style: t(9.5, color: _ink2))
      else
        pw.TableHelper.fromTextArray(
          border: null,
          headerStyle: t(8.5, strong: true, color: _ink2),
          cellStyle: t(9.5),
          headerDecoration: pw.BoxDecoration(color: _wash),
          rowDecoration: pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: _line, width: .5))),
          cellAlignments: {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerRight,
            2: pw.Alignment.centerRight,
          },
          headers: ['MEDICATION', 'DOSES TAKEN', 'SKIPPED'],
          data: [
            for (final m in r.meds) [m.name, '${m.taken}', '${m.skipped}'],
          ],
        ),
    ],
  ));
  return doc.save();
}

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String _num(double v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);

DateTime _utcDay(String day) {
  final d = DateTime.parse(day);
  return DateTime.utc(d.year, d.month, d.day);
}

/// A measure's daily values across the whole period: a dot per day joined by
/// a line where days are adjacent, the mean as a dashed rule, the low and
/// high labelled at the left.
pw.Widget _chart(ReportSection s, String from, String to,
    pw.TextStyle Function(double, {bool strong, PdfColor? color}) t) {
  final start = _utcDay(from);
  final span = _utcDay(to).difference(start).inDays.clamp(1, 100000);
  final lo = s.show(s.min), hi = s.show(s.max);
  final pad = (hi - lo).abs() < 1e-9 ? 1.0 : (hi - lo) * .12;
  final a = lo - pad, b = hi + pad;
  const h = 64.0;
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.SizedBox(
        width: 44,
        height: h,
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(reportFigure(s, s.max), style: t(7, color: _ink2)),
            pw.Text(reportFigure(s, s.min), style: t(7, color: _ink2)),
          ],
        ),
      ),
      pw.SizedBox(width: 6),
      pw.Expanded(
        child: pw.Column(children: [
          pw.Container(
            height: h,
            decoration: pw.BoxDecoration(
                border: pw.Border(
                    bottom: pw.BorderSide(color: _line, width: .5))),
            child: pw.CustomPaint(
              size: const PdfPoint(double.infinity, h),
              painter: (g, size) {
                double x(String day) =>
                    size.x *
                    _utcDay(day).difference(start).inDays /
                    span;
                double y(double v) => size.y * (v - a) / (b - a);
                // The mean, dashed.
                g
                  ..setStrokeColor(_line)
                  ..setLineWidth(.6)
                  ..setLineDashPattern(const [3, 2]);
                final my = y(s.show(s.mean));
                g
                  ..moveTo(0, my)
                  ..lineTo(size.x, my)
                  ..strokePath()
                  ..setLineDashPattern();
                // The line, broken over missing days.
                g
                  ..setStrokeColor(_accent)
                  ..setLineWidth(1.1);
                for (var i = 1; i < s.points.length; i++) {
                  final p0 = s.points[i - 1], p1 = s.points[i];
                  final gap = _utcDay(p1.day)
                      .difference(_utcDay(p0.day))
                      .inDays;
                  if (gap > 2) continue;
                  g
                    ..moveTo(x(p0.day), y(s.show(p0.v)))
                    ..lineTo(x(p1.day), y(s.show(p1.v)))
                    ..strokePath();
                }
                g.setFillColor(_accent);
                final r = s.points.length > 120 ? .8 : 1.4;
                for (final p in s.points) {
                  g
                    ..drawEllipse(x(p.day), y(s.show(p.v)), r, r)
                    ..fillPath();
                }
              },
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(_date(from), style: t(7, color: _ink2)),
              pw.Text(_date(to), style: t(7, color: _ink2)),
            ],
          ),
        ]),
      ),
    ],
  );
}
