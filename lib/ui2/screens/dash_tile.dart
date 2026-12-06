// The pictures on My Dashboard's 1×1 and 2×1 tiles, and the readings behind
// them (the user, 2026-12-06: "make them custom and not boring", the layout of
// a grid whose vitals sit on a bar between your own low and high).
//
//   heart rate variability, resting heart rate, respiratory rate
//       a range bar: your usual low on the left, high on the right, a knob at
//       today's reading. Only with a real range (the Health Monitor's: the
//       middle half of the last 30 nights, 14 at the least); with none the
//       tile says "Building your normal" and draws its week instead.
//   steps                   a flat arc toward the goal
//   recovery, sleep         a flat arc to 100 in the metric's own colour
//   VO₂ max                 five segments centred on the age-and-sex target
//   calories                today's bar against yesterday's
//   everything else         `DashTileArt` (tile_art.dart)
//
// Decorative: the tile's own semantics carry the figure and the status.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/whoop_scores.dart' show whoopMonitorReading;
import '../ui2.dart';
import 'trend_view.dart' show shiftDay;

/// Where a reading sits against your own usual range.
enum DashSide { below, within, above }

/// A reading, its usual range, and which side of it the reading is on.
typedef DashNormal = ({
  double value,
  double lo,
  double hi,
  DashSide side,
});

/// The metrics whose usual range this app works out nightly.
const kDashNormalIds = {'hrv', 'resting_hr', 'resp_rate'};

/// The newest day within the week that has a value, as the tile's figure is.
String? dashNewestDay(Map<String, double> daily, String today) {
  for (var i = 0; i < 7; i++) {
    final d = shiftDay(today, -i);
    if (daily[d] != null) return d;
  }
  return null;
}

/// The figure against its own usual range, or null when there is no figure or
/// no range yet: the range is the Health Monitor's ([whoopMonitorReading], the
/// middle half of the 30 nights before the figure's night) and needs 14 of
/// them. Never a guessed range.
DashNormal? dashNormalOf(String id, Map<String, double> daily, String today) {
  if (!kDashNormalIds.contains(id)) return null;
  final day = dashNewestDay(daily, today);
  final v = day == null ? null : daily[day];
  if (day == null || v == null) return null;
  final nights = [
    for (final e in daily.entries)
      if (e.key.compareTo(day) < 0 && e.value.isFinite) e,
  ]..sort((a, b) => a.key.compareTo(b.key));
  final r = whoopMonitorReading(
    v,
    [for (final e in nights) e.value],
    harmfulUp: id != 'hrv',
  );
  if (r == null) return null;
  return (
    value: v,
    lo: r.lo,
    hi: r.hi,
    side: v < r.lo
        ? DashSide.below
        : v > r.hi
            ? DashSide.above
            : DashSide.within,
  );
}

/// The words under a figure that has a range.
String dashSideWords(DashSide s) => switch (s) {
      DashSide.below => 'Below your normal',
      DashSide.within => 'Within your normal',
      DashSide.above => 'Above your normal',
    };

/// A figure against what it usually is (the mean of the 7 days before it, or
/// last week's total for a weekly metric): above, the same (within 2 %), below.
String? dashUsualWords(double? value, double? against, {required bool weekly}) {
  if (value == null || against == null) return null;
  final same = (value - against).abs() <= against.abs() * .02;
  if (weekly) {
    return same
        ? 'Same as last week'
        : value > against
            ? 'Up on last week'
            : 'Down on last week';
  }
  return same
      ? 'Same as usual'
      : value > against
          ? 'Above your usual'
          : 'Below your usual';
}

/// VO₂ max against the target for the person's age and sex (WHOOP's Table 1,
/// `whoopVo2Target`): which of five steps it falls in, centred on the target.
({int step, String words}) dashVo2Band(double v, double target) {
  final r = v / target;
  if (r < .85) return (step: 0, words: 'Well below target');
  if (r < .95) return (step: 1, words: 'Below target');
  if (r < 1.05) return (step: 2, words: 'On target');
  if (r < 1.20) return (step: 3, words: 'Above target');
  return (step: 4, words: 'Well above target');
}

// ── the range bar ──────────────────────────────────────────────────────────

/// Your usual low and high at the two ends of a bar, a knob at where the
/// reading sits. A reading outside the range rests on the end it is past.
class DashRangeBar extends StatelessWidget {
  final double lo, hi, value;

  /// The two ends, written as the figure is.
  final String loText, hiText;
  final Color color;

  const DashRangeBar({
    super.key,
    required this.lo,
    required this.hi,
    required this.value,
    required this.loText,
    required this.hiText,
    required this.color,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final end = F.num(F.cap).copyWith(color: p.ink3, fontWeight: FontWeight.w600);
    final frac = hi > lo ? ((value - lo) / (hi - lo)).clamp(0.0, 1.0) : .5;
    return ExcludeSemantics(
      child: Row(children: [
        Text(loText, style: end),
        const SizedBox(width: S.x2),
        Expanded(
          child: SizedBox(
            height: DW.knob,
            child: CustomPaint(
              painter: _RangeBarPainter(
                frac: frac,
                color: color,
                track: p.track,
                well: p.bg,
                ink: p.ink,
              ),
            ),
          ),
        ),
        const SizedBox(width: S.x2),
        Text(hiText, style: end),
      ]),
    );
  }
}

class _RangeBarPainter extends CustomPainter {
  final double frac;
  final Color color, track, well, ink;
  _RangeBarPainter({
    required this.frac,
    required this.color,
    required this.track,
    required this.well,
    required this.ink,
  });

  @override
  void paint(Canvas cv, Size s) {
    if (s.width <= DW.knob || s.height <= 0) return;
    final r = DW.knob / 2;
    final cy = s.height / 2;
    final x = r + frac * (s.width - 2 * r);
    final bar = RRect.fromLTRBR(0, cy - DW.track / 2, s.width,
        cy + DW.track / 2, const Radius.circular(DW.track / 2));
    // The track and its fill, with a round bite out of both round the knob.
    cv.saveLayer(Offset.zero & s, Paint());
    cv.drawRRect(bar, Paint()..color = track);
    cv.save();
    cv.clipRRect(bar);
    cv.drawRect(Rect.fromLTRB(0, 0, x, s.height), Paint()..color = color);
    cv.restore();
    cv.drawCircle(Offset(x, cy), r + DW.cut, Paint()..blendMode = BlendMode.clear);
    cv.restore();
    // The knob: a ring in the metric's colour round a dark well and a dot.
    cv.drawCircle(
        Offset(x, cy),
        r - DW.ring / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = DW.ring
          ..color = color);
    cv.drawCircle(Offset(x, cy), r - DW.ring, Paint()..color = well);
    cv.drawCircle(Offset(x, cy), DW.dot / 2, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_RangeBarPainter o) =>
      o.frac != frac ||
      o.color != color ||
      o.track != track ||
      o.well != well ||
      o.ink != ink;
}

// ── the flat arc ───────────────────────────────────────────────────────────

/// A shallow arc, as wide as its box, filled from the left to [fraction]: a
/// goal reached (steps) or a score out of 100 (recovery, sleep).
class DashArcMeter extends StatelessWidget {
  /// 0–1; over 1 is a full arc.
  final double fraction;
  final Color color;

  const DashArcMeter({super.key, required this.fraction, required this.color});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: SizedBox(
          height: DW.arcHeight,
          width: double.infinity,
          child: CustomPaint(
            painter: _ArcPainter(
                fraction.clamp(0.0, 1.0), color, P.of(c).track, P.of(c).ink),
          ),
        ),
      );
}

class _ArcPainter extends CustomPainter {
  final double frac;
  final Color color, track, ink;
  _ArcPainter(this.frac, this.color, this.track, this.ink);

  @override
  void paint(Canvas cv, Size s) {
    if (s.width <= DW.arc * 2 || s.height <= DW.arc) return;
    // A chord as wide as the box (less the caps) and as tall as it lets the
    // arc rise, never past a half circle.
    final chord = s.width - DW.arc;
    final rise = math.min(s.height - DW.arc, chord / 2);
    final r = (chord * chord / 4 + rise * rise) / (2 * rise);
    final half = math.asin((chord / 2 / r).clamp(0.0, 1.0));
    final centre = Offset(s.width / 2, DW.arc / 2 + r);
    final rect = Rect.fromCircle(center: centre, radius: r);
    final start = -math.pi / 2 - half;
    Paint stroke(Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = DW.arc
      ..color = c;
    cv.drawArc(rect, start, half * 2, false, stroke(track));
    if (frac <= 0) return;
    cv.drawArc(rect, start, half * 2 * frac, false, stroke(color));
    final tip = start + half * 2 * frac;
    cv.drawCircle(centre + Offset(math.cos(tip), math.sin(tip)) * r,
        DW.arc / 4, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_ArcPainter o) =>
      o.frac != frac || o.color != color || o.track != track || o.ink != ink;
}

// ── segments ───────────────────────────────────────────────────────────────

/// A row of equal segments lit up to [step] (0-based): a level on a scale.
class DashSegments extends StatelessWidget {
  final int count, step;
  final Color color;

  const DashSegments({
    super.key,
    this.count = 5,
    required this.step,
    required this.color,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ExcludeSemantics(
      child: Row(children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: DW.segGap),
          Expanded(
            child: Container(
              height: DW.seg,
              decoration: BoxDecoration(
                borderRadius: R.rPill,
                color: i == step
                    ? color
                    : i < step
                        ? color.withValues(alpha: .45)
                        : p.track,
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

// ── two bars ───────────────────────────────────────────────────────────────

/// Two bars on one scale: [value] over [other], each named at its left.
class DashPairBars extends StatelessWidget {
  final double value, other;
  final String name, otherName;
  final Color color;

  const DashPairBars({
    super.key,
    required this.value,
    required this.other,
    this.name = 'Today',
    this.otherName = 'Yest.',
    required this.color,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final top = math.max(value, other);
    Widget row(String label, double v, Color fill) => Row(children: [
          SizedBox(
            width: S.x10 + S.x1,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(label.toUpperCase(),
                  style: F.over.copyWith(color: p.ink3, fontWeight: FontWeight.w700)),
            ),
          ),
          Expanded(
            child: Container(
              height: DW.pair,
              decoration: BoxDecoration(borderRadius: R.rPill, color: p.track),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: top <= 0 ? 0 : (v / top).clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(borderRadius: R.rPill, color: fill),
                ),
              ),
            ),
          ),
        ]);
    return ExcludeSemantics(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        row(name, value, color),
        const SizedBox(height: S.x1),
        row(otherName, other, color.withValues(alpha: .45)),
      ]),
    );
  }
}
