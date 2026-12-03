// The picture on a Home dashboard tile (1×1 and 2×1): each metric draws its
// week its own way instead of the same seven columns (the user, 2026-12-03:
// "a bit boring, something custom for each metric"). The week is seven
// values, oldest first, today last; a day that was not measured is a gap.
//
//   time in bed         seven pill tracks, filled from the bottom
//   hours vs. needed    columns up and down from a zero line
//   recovery, sleep %   a ring filled to today's value
//   day strain          a dial of ticks, lit to today's strain of 21
//   heart rate variab.  a soft area wave
//   resting heart rate  a trace with today's dot and the week's mean dashed
//   respiratory rate    a wave that breathes faster as the rate rises
//   steps               a grid of dots, one per 2,000 steps
//   zones, stress       a meter of segments
//   anything else       lollipops
//
// Decorative: the tile's own semantics carry the figure.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui2.dart';

class DashTileArt extends StatelessWidget {
  /// The metric's id (`trend_view.dart`'s catalogue).
  final String id;

  /// Seven days, oldest first; null is a day with no reading.
  final List<double?> week;
  final Color color;

  /// A value's own colour (a recovery in its band's), else [color].
  final Color Function(double v)? colorOf;

  /// The scale's ceiling when it has one (strain 21, percentages 100).
  final double? max;

  const DashTileArt({
    super.key,
    required this.id,
    required this.week,
    required this.color,
    this.colorOf,
    this.max,
  });

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: CustomPaint(
          size: Size.infinite,
          painter: _TilePainter(id, week, color, colorOf, max,
              P.of(c).ink3.withValues(alpha: .35)),
        ),
      );
}

class _TilePainter extends CustomPainter {
  final String id;
  final List<double?> week;
  final Color color, dim;
  final Color Function(double v)? colorOf;
  final double? max;

  _TilePainter(this.id, this.week, this.color, this.colorOf, this.max, this.dim);

  double? get _today => week.isEmpty ? null : week.last;
  Iterable<double> get _have => week.whereType<double>();

  Color _ink(double v) => colorOf?.call(v) ?? color;

  @override
  void paint(Canvas cv, Size s) {
    if (s.width <= 0 || s.height <= 0 || _have.isEmpty) return;
    switch (id) {
      case 'time_in_bed':
        _pills(cv, s);
      case 'hvn_hours' || 'hvn_pct':
        _diverging(cv, s);
      case 'recovery' || 'sleep_perf':
        _ring(cv, s);
      case 'strain':
        _dial(cv, s);
      case 'hrv':
        _wave(cv, s);
      case 'resting_hr':
        _trace(cv, s);
      case 'resp_rate':
        _breath(cv, s);
      case 'steps':
        _dots(cv, s);
      case 'zones_13' || 'zones_45' || 'zones_all' || 'day_stress':
        _meter(cv, s);
      default:
        _lollipops(cv, s);
    }
  }

  // ── helpers ───────────────────────────────────────────────────────────

  /// 0–1 against the scale's ceiling, or the week's own range.
  double _frac(double v) {
    final top = max ?? _have.reduce(math.max);
    return top <= 0 ? 0 : (v / top).clamp(0.0, 1.0);
  }

  Paint _fill(Color c) => Paint()..color = c;

  // ── the pictures ──────────────────────────────────────────────────────

  void _pills(Canvas cv, Size s) {
    final n = week.length;
    final gap = s.width / n * .3;
    final w = (s.width - gap * (n - 1)) / n;
    final top = math.max(10.0, _have.reduce(math.max));
    for (var i = 0; i < n; i++) {
      final x = i * (w + gap);
      final r = Radius.circular(w / 2);
      final track = RRect.fromRectAndRadius(Rect.fromLTWH(x, 0, w, s.height), r);
      cv.drawRRect(
          track,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = dim);
      final v = week[i];
      if (v == null) continue;
      final h = math.max(w, s.height * (v / top).clamp(0.0, 1.0));
      cv.save();
      cv.clipRRect(track);
      cv.drawRect(Rect.fromLTWH(x, s.height - h, w, h),
          _fill(i == n - 1 ? color : color.withValues(alpha: .45)));
      cv.restore();
    }
  }

  void _diverging(Canvas cv, Size s) {
    final n = week.length;
    final gap = s.width / n * .3;
    final w = (s.width - gap * (n - 1)) / n;
    final big = _have.map((v) => v.abs()).reduce(math.max);
    if (big <= 0) return;
    final mid = s.height / 2;
    cv.drawLine(Offset(0, mid), Offset(s.width, mid),
        Paint()
          ..color = dim
          ..strokeWidth = 1);
    for (var i = 0; i < n; i++) {
      final v = week[i];
      if (v == null) continue;
      final h = math.max(2.0, (v.abs() / big) * (mid - 1));
      final x = i * (w + gap);
      final up = v >= 0;
      final c = up ? C.optimal : C.poor;
      final rect = up
          ? Rect.fromLTWH(x, mid - h, w, h)
          : Rect.fromLTWH(x, mid, w, h);
      cv.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
          _fill(i == n - 1 ? c : c.withValues(alpha: .5)));
    }
  }

  void _ring(Canvas cv, Size s) {
    final v = _today ?? _have.last;
    final d = math.min(s.width, s.height);
    final stroke = math.max(4.0, d * .14);
    final rect = Rect.fromCenter(
        center: s.center(Offset.zero),
        width: d - stroke,
        height: d - stroke);
    cv.drawArc(
        rect,
        0,
        math.pi * 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = dim.withValues(alpha: .25));
    cv.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * _frac(v),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = stroke
          ..color = _ink(v));
  }

  void _dial(Canvas cv, Size s) {
    final v = _today ?? _have.last;
    const ticks = 21;
    final c = Offset(s.width / 2, s.height * .95);
    final r = math.min(s.width / 2, s.height * .95);
    final lit = (_frac(v) * ticks).round();
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.5, r * .045);
    for (var i = 0; i < ticks; i++) {
      final a = math.pi + math.pi * (i / (ticks - 1));
      final dir = Offset(math.cos(a), math.sin(a));
      p.color = i < lit ? color : dim.withValues(alpha: .5);
      cv.drawLine(c + dir * (r * .72), c + dir * r, p);
    }
  }

  List<Offset> _points(Size s, {double inset = 3}) {
    final lo = _have.reduce(math.min), hi = _have.reduce(math.max);
    final span = hi - lo < 1e-9 ? 1.0 : hi - lo;
    final n = week.length;
    return [
      for (var i = 0; i < n; i++)
        if (week[i] != null)
          Offset(
            n == 1 ? s.width / 2 : i * s.width / (n - 1),
            inset + (1 - (week[i]! - lo) / span) * (s.height - inset * 2),
          ),
    ];
  }

  Path _smooth(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      final mx = (a.dx + b.dx) / 2;
      path.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    return path;
  }

  void _wave(Canvas cv, Size s) {
    final pts = _points(s, inset: 5);
    if (pts.length < 2) return _lollipops(cv, s);
    final line = _smooth(pts);
    final area = Path.from(line)
      ..lineTo(pts.last.dx, s.height)
      ..lineTo(pts.first.dx, s.height)
      ..close();
    cv.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: .45), color.withValues(alpha: 0)],
          ).createShader(Offset.zero & s));
    cv.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = color);
    cv.drawCircle(pts.last, 3, _fill(color));
  }

  void _trace(Canvas cv, Size s) {
    final pts = _points(s, inset: 5);
    final mean = _have.reduce((a, b) => a + b) / _have.length;
    final lo = _have.reduce(math.min), hi = _have.reduce(math.max);
    final span = hi - lo < 1e-9 ? 1.0 : hi - lo;
    final my = 5 + (1 - (mean - lo) / span) * (s.height - 10);
    for (var x = 0.0; x < s.width; x += 6) {
      cv.drawLine(
          Offset(x, my),
          Offset(math.min(x + 3, s.width), my),
          Paint()
            ..color = dim
            ..strokeWidth = 1);
    }
    if (pts.length < 2) return _lollipops(cv, s);
    // Straight legs, as a monitor draws a pulse.
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    cv.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round
          ..color = color.withValues(alpha: .6));
    for (final p in pts) {
      cv.drawCircle(p, 2, _fill(color.withValues(alpha: .6)));
    }
    cv.drawCircle(pts.last, 3.5, _fill(color));
  }

  void _breath(Canvas cv, Size s) {
    final v = _today ?? _have.last;
    final lo = _have.reduce(math.min), hi = _have.reduce(math.max);
    // Cycles across the tile: the more breaths a minute, the more waves.
    final cycles = 2 + 3 * (hi - lo < 1e-9 ? .5 : (v - lo) / (hi - lo));
    final path = Path();
    for (var x = 0.0; x <= s.width; x += 1) {
      final y = s.height / 2 +
          math.sin(x / s.width * cycles * math.pi * 2) * (s.height * .32);
      x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    cv.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = color);
  }

  void _dots(Canvas cv, Size s) {
    // One dot per 2,000 steps, up to ten a day.
    const per = 2000.0, rows = 5;
    final n = week.length;
    final cell = math.min(s.width / n, s.height / rows);
    final r = cell * .3;
    final x0 = (s.width - cell * n) / 2;
    for (var i = 0; i < n; i++) {
      final v = week[i];
      final lit = v == null ? 0 : (v / per).round().clamp(0, rows * 2);
      for (var j = 0; j < rows; j++) {
        final fill = (lit - j * 2).clamp(0, 2);
        final c = Offset(x0 + i * cell + cell / 2,
            s.height - (j + .5) * (s.height / rows));
        cv.drawCircle(
            c,
            r,
            _fill(fill == 0
                ? dim.withValues(alpha: .18)
                : (i == n - 1 ? color : color.withValues(alpha: .5))
                    .withValues(alpha: fill == 1 ? .55 : 1)));
      }
    }
  }

  void _meter(Canvas cv, Size s) {
    const segs = 6;
    final n = week.length;
    final gap = s.width / n * .3;
    final w = (s.width - gap * (n - 1)) / n;
    final hi = max ?? _have.reduce(math.max);
    final segH = (s.height - 2 * (segs - 1)) / segs;
    for (var i = 0; i < n; i++) {
      final v = week[i];
      final lit = v == null || hi <= 0
          ? 0
          : (v / hi * segs).ceil().clamp(v > 0 ? 1 : 0, segs);
      for (var j = 0; j < segs; j++) {
        final y = s.height - (j + 1) * segH - j * 2;
        final on = j < lit;
        cv.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(i * (w + gap), y, w, segH),
                const Radius.circular(1.5)),
            _fill(on
                ? (i == n - 1 ? color : color.withValues(alpha: .5))
                : dim.withValues(alpha: .18)));
      }
    }
  }

  void _lollipops(Canvas cv, Size s) {
    final n = week.length;
    final step = s.width / n;
    const r = 3.0;
    final lo = _have.reduce(math.min), hi = _have.reduce(math.max);
    final span = hi - lo < 1e-9 ? 1.0 : hi - lo;
    for (var i = 0; i < n; i++) {
      final v = week[i];
      if (v == null) continue;
      final x = i * step + step / 2;
      // The lowest day keeps a stem a third tall, so no day vanishes.
      final h = s.height * (.3 + .7 * ((v - lo) / span));
      final today = i == n - 1;
      final c = today ? _ink(v) : _ink(v).withValues(alpha: .45);
      cv.drawLine(Offset(x, s.height), Offset(x, s.height - h + r),
          Paint()
            ..color = c
            ..strokeWidth = 1.5
            ..strokeCap = StrokeCap.round);
      cv.drawCircle(Offset(x, s.height - h + r), today ? r + 1 : r, _fill(c));
    }
  }

  @override
  bool shouldRepaint(_TilePainter o) =>
      o.id != id ||
      o.color != color ||
      o.max != max ||
      !_same(o.week, week);

  static bool _same(List<double?> a, List<double?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
