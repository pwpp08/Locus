// The Heart Screener's shared parts: where readings come from, what a
// category says in words, the result tiles and rows, the ECG paper and the
// trace. Everything here is the BAND'S result shown back; nothing on the phone
// classifies a waveform.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../data/db.dart' show LocalDb;
import '../../../ecg/ecg_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/theme_switcher.dart' show themedRoute;
import '../../ui2.dart';

/// A gap in a waveform (a missing second): the painter lifts its pen there.
const int kEcgGap = -32768;

/// Pushes [w] as a themed route; the future completes when it is popped.
Future<void> ecgPush(BuildContext c, Widget w) => Navigator.of(c)
    .push<void>(themedRoute<void>((_) => w, name: w.runtimeType.toString()));

// ───────────────────────────── the data ─────────────────────────────

/// Saved readings and their waveforms. The default reads the local database;
/// a render or a test passes its own.
abstract class EcgSource {
  const EcgSource();

  /// Newest first, without waveforms.
  Future<List<EcgReading>> readings({int limit = 200});

  /// The accepted samples of [id], one packet after another; a placeholder
  /// packet is a second of [kEcgGap].
  Future<Int16List> waveform(String id);

  Future<void> delete(String id);
}

class LocalDbEcgSource extends EcgSource {
  const LocalDbEcgSource();

  @override
  Future<List<EcgReading>> readings({int limit = 200}) async => [
    for (final r in await LocalDb.listEcgReadings(limit: limit))
      ?EcgReading.fromRow(r),
  ];

  @override
  Future<Int16List> waveform(String id) async {
    final out = <int>[];
    for (final row in await LocalDb.ecgReadingPackets(id)) {
      final p = EcgPacketCodec.fromRow(row);
      if (p.placeholder) {
        out.addAll(List.filled(kEcgSampleRateHz, kEcgGap));
      } else {
        out.addAll(p.samples);
      }
    }
    return Int16List.fromList(out);
  }

  @override
  Future<void> delete(String id) => LocalDb.deleteEcgReading(id);
}

// ───────────────────────────── the words ─────────────────────────────

enum EcgTone { ok, warn, none }

/// One line of a result: what was looked for and how it came out.
class EcgRow {
  final String label;
  final EcgTone tone;
  const EcgRow(this.label, this.tone);
}

/// The tile a whole reading wears: green for a normal rhythm, amber for a
/// finding, grey when the band could not say.
EcgTone ecgToneOf(EcgCategory c) => switch (c) {
  EcgCategory.sinusRhythm => EcgTone.ok,
  EcgCategory.inconclusive || EcgCategory.unreadable => EcgTone.none,
  _ => EcgTone.warn,
};

/// The four lines under a result: AFib, high rate, low rate, sinus rhythm.
List<EcgRow> ecgRows(AppLocalizations l, EcgCategory c) {
  final afibNot = EcgRow(l.ecgRowAfibNot, EcgTone.ok);
  final afib = EcgRow(l.ecgRowAfibPossible, EcgTone.warn);
  final afibUnk = EcgRow(l.ecgRowAfibUnknown, EcgTone.none);
  final highNot = EcgRow(l.ecgRowHighNot, EcgTone.ok);
  final high = EcgRow(l.ecgRowHigh, EcgTone.warn);
  final highUnk = EcgRow(l.ecgRowHighUnknown, EcgTone.none);
  final lowNot = EcgRow(l.ecgRowLowNot, EcgTone.ok);
  final low = EcgRow(l.ecgRowLow, EcgTone.warn);
  final lowUnk = EcgRow(l.ecgRowLowUnknown, EcgTone.none);
  final sinus = EcgRow(l.ecgRowSinus, EcgTone.ok);
  final sinusNot = EcgRow(l.ecgRowSinusNot, EcgTone.none);
  final sinusUnk = EcgRow(l.ecgRowSinusUnknown, EcgTone.none);
  return switch (c) {
    EcgCategory.sinusRhythm => [afibNot, highNot, lowNot, sinus],
    EcgCategory.lowHeartRate => [afibNot, highNot, low, sinusNot],
    EcgCategory.possibleAfib => [afib, highNot, lowNot, sinusNot],
    EcgCategory.afibHighHeartRate => [afib, high, lowNot, sinusNot],
    EcgCategory.highHeartRate => [afibUnk, high, lowNot, sinusNot],
    EcgCategory.highHeartRateNoAfib => [afibNot, high, lowNot, sinusNot],
    EcgCategory.inconclusive ||
    EcgCategory.unreadable => [afibUnk, highUnk, lowUnk, sinusUnk],
  };
}

/// The result as a title: "Normal sinus rhythm", "Possible AFib" …
String ecgTitleOf(AppLocalizations l, EcgCategory c) => switch (c) {
  EcgCategory.sinusRhythm => l.ecgNormalSinus,
  EcgCategory.lowHeartRate => l.ecgCategoryLowHr,
  EcgCategory.possibleAfib => l.ecgCategoryPossibleAfib,
  EcgCategory.afibHighHeartRate => l.ecgCategoryAfibHighHr,
  EcgCategory.highHeartRate => l.ecgCategoryHighHr,
  EcgCategory.highHeartRateNoAfib => l.ecgCategoryHighHrNoAfib,
  EcgCategory.inconclusive => l.ecgCategoryInconclusive,
  EcgCategory.unreadable => l.ecgCategoryUnreadable,
};

/// The Health card's headline: what the reading did NOT find, when it found
/// nothing, else the finding.
String ecgHeadlineOf(AppLocalizations l, EcgCategory c) =>
    c == EcgCategory.sinusRhythm ? l.ecgRowAfibNot : ecgTitleOf(l, c);

String ecgExplainOf(AppLocalizations l, EcgCategory c) => switch (c) {
  EcgCategory.sinusRhythm => l.ecgExplainSinus,
  EcgCategory.lowHeartRate => l.ecgExplainLowHr,
  EcgCategory.possibleAfib => l.ecgExplainPossibleAfib,
  EcgCategory.afibHighHeartRate => l.ecgExplainAfibHighHr,
  EcgCategory.highHeartRate => l.ecgExplainHighHr,
  EcgCategory.highHeartRateNoAfib => l.ecgExplainHighHrNoAfib,
  EcgCategory.inconclusive => l.ecgExplainInconclusive,
  EcgCategory.unreadable => l.ecgExplainUnreadable,
};

/// "0 minutes ago", "3 hours ago", "169 days ago".
String ecgAgo(AppLocalizations l, DateTime when, DateTime now) {
  final d = now.difference(when);
  if (d.inMinutes < 1) return l.ecgJustNow;
  if (d.inHours < 1) return l.ecgMinutesAgo(d.inMinutes);
  if (d.inDays < 1) return l.ecgHoursAgo(d.inHours);
  return l.ecgDaysAgo(d.inDays);
}

DateTime ecgWhen(EcgReading r) =>
    DateTime.fromMillisecondsSinceEpoch(r.startTs * 1000);

// ───────────────────────────── the parts ─────────────────────────────

/// The page: back or close on the left, the title in spaced caps, an optional
/// action on the right.
class EcgHeader extends StatelessWidget {
  final String title;
  final bool close;
  final VoidCallback? onBack;
  final Widget? trailing;
  const EcgHeader(
    this.title, {
    super.key,
    this.close = false,
    this.onBack,
    this.trailing,
  });

  @override
  Widget build(BuildContext c) => SizedBox(
    height: S.x12 + S.x2,
    child: Row(
      children: [
        Pressable(
          semanticLabel: close
              ? (AppLocalizations.of(c)?.ecgClose ?? 'Close')
              : 'Back',
          onTap: onBack ?? () => Navigator.of(c).maybePop(),
          child: SizedBox(
            width: S.x12 + S.x4,
            height: S.x12,
            child: Icon(
              close ? LucideIcons.x : LucideIcons.arrowLeft,
              size: I.lg,
              color: EG.ink,
            ),
          ),
        ),
        Expanded(
          child: Text(
            title.toUpperCase(),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: EG.title.copyWith(color: EG.ink),
          ),
        ),
        SizedBox(
          width: S.x12 + S.x4,
          child: Align(alignment: Alignment.centerRight, child: trailing),
        ),
      ],
    ),
  );
}

/// The ⓘ that opens an explanation: a thin ring with a bold slab-serif "i",
/// as the reference draws it (white on the details page, grey on the hub).
class EcgInfoButton extends StatelessWidget {
  final VoidCallback onTap;
  final Color color;
  const EcgInfoButton(this.onTap, {super.key, this.color = SH.soft});

  @override
  Widget build(BuildContext c) => Pressable(
    semanticLabel: 'Info',
    onTap: onTap,
    child: SizedBox(
      width: S.x12,
      height: S.x12,
      child: Center(
        child: SizedBox.square(
          dimension: S.x8 - S.half,
          child: CustomPaint(painter: _InfoMark(color)),
        ),
      ),
    ),
  );
}

class _InfoMark extends CustomPainter {
  final Color color;
  const _InfoMark(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 30;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(u);
    canvas.drawCircle(
      Offset.zero,
      14,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = color,
    );
    final fill = Paint()..color = color;
    Rect r(double l, double t, double rr, double b) =>
        Rect.fromLTRB(l, t, rr, b);
    // The dot, the stem, its flag at the top left and its foot.
    canvas.drawRRect(
        RRect.fromRectAndRadius(r(-1.9, -7.4, 1.7, -3.8), const Radius.circular(.4)),
        fill);
    canvas.drawRect(r(-1.8, -2.4, 1.8, 5.4), fill);
    canvas.drawRect(r(-3.2, -2.4, 1.8, -1.1), fill);
    canvas.drawRect(r(-3.2, 4.6, 3.2, 6.1), fill);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InfoMark o) => o.color != color;
}

/// The page behind every Heart Screener screen.
class EcgPage extends StatelessWidget {
  final Widget child;
  const EcgPage({super.key, required this.child});

  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: EG.foot,
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: EG.page,
          stops: EG.pageStops,
        ),
      ),
      child: SafeArea(bottom: false, child: child),
    ),
  );
}

/// A square tile: a tick on green, a warning on amber, a dash on grey.
class EcgTile extends StatelessWidget {
  final EcgTone tone;
  final double size;
  const EcgTile(this.tone, {super.key, this.size = 23});

  @override
  Widget build(BuildContext c) {
    final (bg, fg, icon) = switch (tone) {
      EcgTone.ok => (EG.okTile, EG.ok, LucideIcons.check),
      EcgTone.warn => (EG.warnTile, EG.warn, LucideIcons.triangleAlert),
      EcgTone.none => (EG.mutedTile, EG.mutedMark, LucideIcons.minus),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, borderRadius: R.rSm),
      child: Icon(icon, size: I.sm - S.half, color: fg),
    );
  }
}

/// The four result lines, a tile each.
class EcgResultRows extends StatelessWidget {
  final List<EcgRow> rows;
  final TextStyle style;
  final double gap;
  final double tile;
  const EcgResultRows(
    this.rows, {
    super.key,
    required this.style,
    this.gap = S.x2,
    this.tile = S.x5,
  });

  @override
  Widget build(BuildContext c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, r) in rows.indexed) ...[
        if (i > 0) SizedBox(height: gap),
        Row(
          children: [
            EcgTile(r.tone, size: tile),
            const SizedBox(width: S.x4),
            Expanded(
              child: Text(
                r.label,
                style: style.copyWith(color: EG.ink),
              ),
            ),
          ],
        ),
      ],
    ],
  );
}

/// A rounded row that opens something: a tile or glyph, two lines, a chevron.
class EcgRowCard extends StatelessWidget {
  final Widget lead;
  final String title;
  final String? sub;
  final VoidCallback? onTap;
  final bool caps;
  final Color fill;
  final double minHeight;
  const EcgRowCard({
    super.key,
    required this.lead,
    required this.title,
    this.sub,
    this.onTap,
    this.caps = false,
    this.fill = EG.cardOlder,
    this.minHeight = 73,
  });

  @override
  Widget build(BuildContext c) => Pressable(
    semanticLabel: sub == null ? title : '$title. $sub',
    onTap: onTap,
    child: Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
      decoration: BoxDecoration(color: fill, borderRadius: R.rXl),
      child: Row(
        children: [
          lead,
          const SizedBox(width: S.x4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  caps ? title.toUpperCase() : title,
                  style: (caps ? EG.rowCaps : EG.cardTitle).copyWith(
                    color: EG.ink,
                  ),
                ),
                if (sub != null) ...[
                  const SizedBox(height: S.half),
                  Text(sub!, style: EG.cardSub.copyWith(color: EG.sub)),
                ],
              ],
            ),
          ),
          const Icon(LucideIcons.chevronRight, size: I.lg, color: EG.chevron),
        ],
      ),
    ),
  );
}

// ───────────────────────────── the drawing ─────────────────────────────

/// The mean and the half-range (µV) a trace is fitted to: the 99th percentile
/// of the distance from the mean, so one spike does not flatten the rest.
({double mid, double half}) ecgFit(Int16List s, {double floor = 150}) {
  var n = 0;
  var sum = 0.0;
  for (final v in s) {
    if (v == kEcgGap) continue;
    n++;
    sum += v;
  }
  if (n == 0) return (mid: 0, half: floor);
  final mid = sum / n;
  final d = <double>[
    for (final v in s)
      if (v != kEcgGap) (v - mid).abs(),
  ]..sort();
  final p = d[((d.length - 1) * .995).floor()];
  return (mid: mid, half: math.max(p * 1.15, floor));
}

/// The paper: a square grid, with a stronger line every [majorEvery] cells.
class EcgPaperPainter extends CustomPainter {
  final double cell;
  final int majorEvery;
  final Color minor, major;
  final double dx;
  const EcgPaperPainter({
    this.cell = 39,
    this.majorEvery = 1,
    this.minor = EG.paperLine,
    this.major = EG.paperLine,
    this.dx = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..strokeWidth = 1;
    var i = 0;
    for (var x = dx % cell; x <= size.width; x += cell, i++) {
      p.color = i % majorEvery == 0 ? major : minor;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    i = 0;
    for (var y = 0.0; y <= size.height; y += cell, i++) {
      p.color = i % majorEvery == 0 ? major : minor;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(EcgPaperPainter o) =>
      o.cell != cell ||
      o.majorEvery != majorEvery ||
      o.minor != minor ||
      o.major != major ||
      o.dx != dx;
}

/// A trace: [samples] left to right at [pxPerSample], fitted to [half] µV about
/// [mid] across [fill] of the height. A [kEcgGap] lifts the pen.
class EcgTracePainter extends CustomPainter {
  final Int16List samples;
  final double pxPerSample, mid, half;
  final double fill;
  final Color color;
  final double stroke;

  /// Draw from the right edge backwards (a live window pinned to the right).
  final bool pinRight;
  const EcgTracePainter({
    required this.samples,
    required this.pxPerSample,
    required this.mid,
    required this.half,
    this.fill = .8,
    this.color = EG.purple,
    this.stroke = 1.6,
    this.pinRight = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty) return;
    final path = Path();
    final x0 = pinRight ? size.width - samples.length * pxPerSample : 0.0;
    var pen = false;
    final amp = size.height / 2 * fill / half;
    for (var i = 0; i < samples.length; i++) {
      final v = samples[i];
      if (v == kEcgGap) {
        pen = false;
        continue;
      }
      final x = x0 + i * pxPerSample;
      if (x < -2 || x > size.width + 2) {
        pen = false;
        continue;
      }
      final y = size.height / 2 - (v - mid) * amp;
      if (pen) {
        path.lineTo(x, y);
      } else {
        path.moveTo(x, y);
        pen = true;
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(EcgTracePainter o) =>
      !identical(o.samples, samples) ||
      o.pxPerSample != pxPerSample ||
      o.mid != mid ||
      o.half != half ||
      o.color != color;
}

/// A trace fitted to its own box with faint grid lines, fading out at the
/// right end: the hub's preview of the last reading.
class EcgPreview extends StatelessWidget {
  final Int16List samples;
  final double height;
  const EcgPreview(this.samples, {super.key, this.height = S.x16 + S.x4});

  @override
  Widget build(BuildContext c) {
    // About four seconds from the middle of the recording.
    const want = kEcgSampleRateHz * 4;
    final start = samples.length > want * 2 ? samples.length ~/ 3 : 0;
    final seg = Int16List.sublistView(
      samples,
      start,
      math.min(samples.length, start + want),
    );
    final fit = ecgFit(seg);
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (var i = 0; i < 3; i++)
                const Divider(height: 1, color: EG.paperFaint),
            ],
          ),
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => const LinearGradient(
              colors: [EG.ink, EG.ink, EG.fade],
              stops: [0, .72, 1],
            ).createShader(r),
            child: LayoutBuilder(
              builder: (c, box) => CustomPaint(
                painter: EcgTracePainter(
                  samples: seg,
                  pxPerSample: seg.isEmpty ? 1 : box.maxWidth / seg.length,
                  mid: fit.mid,
                  half: fit.half,
                  fill: .9,
                  stroke: 1.8,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
