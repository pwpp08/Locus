// The level badge: a metal strap with the level's number on it, in a thin ring
// with stars at its foot once the level is far enough up (bronze and above).
// Locked, it is a dark tile with a padlock. Drawn, not an image, so it is
// crisp at every size: the Levels grid, the hero and the profile card.
//
// Every length below is a share of the strap's height ([LevelBadge.size]),
// measured off the reference, so the one painter serves them all.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/levels.dart';
import '../ui2.dart';

/// The badge of one level.
///
/// [size] is the height of the strap itself (the grid uses [LV.gridBadge],
/// the hero [LV.heroBadge]); the ring and stars are drawn around it, so the
/// widget is a square [LevelBadge.boxOf] on a side, the strap in the middle.
/// With [ring] false it is just the strap.
///
/// [unlocked] draws the metal, the number and a lit ring; locked, a dark tile
/// with a padlock. [current] marks the person's level (for screen readers; the
/// reference draws it as any unlocked level).
class LevelBadge extends StatelessWidget {
  const LevelBadge({
    super.key,
    required this.level,
    required this.unlocked,
    this.current = false,
    this.size = LV.gridBadge,
    this.ring = true,
  }) : _outline = false;

  /// The strap as a line drawing: the "next level" mark at the end of the
  /// progress bar.
  const LevelBadge.outline({super.key, this.size = LV.glyphBadge})
    : level = 1,
      unlocked = false,
      current = false,
      ring = false,
      _outline = true;

  /// 1 to 30.
  final int level;
  final bool unlocked;
  final bool current;
  final double size;
  final bool ring;
  final bool _outline;

  /// The side of the square the badge occupies (the strap's width and height
  /// when [ring] is false).
  static Size boxOf(double size, {bool ring = true}) =>
      ring ? Size.square(size * LV.box) : Size(size * LV.strapW, size);

  @override
  Widget build(BuildContext context) {
    final m = materialOf(level);
    final label = _outline
        ? 'Next level'
        : 'Level $level, ${m.label}'
              '${unlocked ? (current ? ', your level' : '') : ', locked'}';
    return Semantics(
      label: label,
      image: true,
      excludeSemantics: true,
      child: CustomPaint(
        size: boxOf(size, ring: ring),
        painter: _BadgePainter(
          level: level.clamp(1, kMaxLevel),
          unlocked: unlocked,
          ring: ring,
          outline: _outline,
        ),
      ),
    );
  }
}

/// The stars' offsets along the ring's foot (in strap heights) and their
/// widths, by how many there are.
const _starX = <List<double>>[
  [],
  [0],
  [-.11, .11],
  [-.2, 0, .2],
  [-.33, -.11, .11, .33],
  [-.37, -.21, 0, .21, .37],
];
const _starW = <List<double>>[
  [],
  [.2],
  [.17, .17],
  [.15, .2, .15],
  [.14, .17, .17, .14],
  [.11, .15, .2, .15, .11],
];

class _BadgePainter extends CustomPainter {
  const _BadgePainter({
    required this.level,
    required this.unlocked,
    required this.ring,
    required this.outline,
  });

  final int level;
  final bool unlocked, ring, outline;

  @override
  void paint(Canvas canvas, Size size) {
    final mat = materialOf(level);
    final tone = LV.tones[mat.index];
    // h is the strap's height: the box is h * LV.box tall with a ring, h tall
    // without.
    final h = ring ? size.height / LV.box : size.height;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2 - h / 2);

    if (outline) {
      _outlineStrap(canvas, h);
      canvas.restore();
      return;
    }
    if (ring && mat.ringed) _rings(canvas, h, mat, tone);
    if (mat == LevelMaterial.diamond) {
      _gem(canvas, h, tone);
    } else if (unlocked) {
      _strap(canvas, h, tone);
    } else {
      _tile(canvas, h, tone);
    }
    if (unlocked) {
      _number(canvas, h, tone, mat == LevelMaterial.diamond);
    } else {
      _padlock(canvas, h);
    }
    if (ring && mat.ringed) _stars(canvas, h, mat, tone);
    canvas.restore();
  }

  // ── the strap ──────────────────────────────────────────────────────────

  RRect _body(double h) => RRect.fromLTRBR(
    -LV.bodyW * h / 2, 0, LV.bodyW * h / 2, h, Radius.circular(h * .06));

  /// The two flaps either side of the body.
  List<RRect> _flaps(double h) {
    final out = LV.strapW * h / 2, inn = LV.bodyW * h / 2 - h * .02;
    final r = Radius.circular(h * .035);
    return [
      RRect.fromLTRBAndCorners(-out, h * .092, -inn, h * .905,
          topLeft: r, bottomLeft: r),
      RRect.fromLTRBAndCorners(inn, h * .092, out, h * .905,
          topRight: r, bottomRight: r),
    ];
  }

  void _strap(Canvas c, double h, LVTone t) {
    final rect = Rect.fromLTWH(-LV.strapW * h / 2, 0, LV.strapW * h, h);
    Shader shade(List<Color> cols) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: cols,
      stops: LV.bodyStops,
    ).createShader(rect);
    final lifted = [
      for (final k in t.body) Color.lerp(k, LV.glint, t.flapLift)!,
    ];
    for (final f in _flaps(h)) {
      c.drawRRect(f, Paint()..shader = shade(lifted));
    }
    final body = _body(h);
    c.drawRRect(body, Paint()..shader = shade(t.body));
    // the body's rim, where it lies over the flaps
    c.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(h * .006, .5)
        ..color = LV.shade,
    );

    // the strip across the foot, with the light running over it
    final bw = LV.bodyW * h;
    final strip = Rect.fromLTWH(-bw / 2, h * .749, bw, h * .156);
    c.drawRect(strip, Paint()..color = t.strip);
    c.save();
    c.clipRect(strip);
    final lean = strip.height * .9;
    Path band(double from, double to) => Path()
      ..moveTo(strip.left + bw * from, strip.bottom)
      ..lineTo(strip.left + bw * to, strip.bottom)
      ..lineTo(strip.left + bw * to + lean, strip.top)
      ..lineTo(strip.left + bw * from + lean, strip.top)
      ..close();
    c.drawPath(
      band(.0, .26),
      Paint()
        ..shader = LinearGradient(
          colors: [
            LV.glint.withValues(alpha: t.sheen),
            LV.glint.withValues(alpha: t.sheen * .25),
          ],
        ).createShader(strip),
    );
    c.drawPath(
      band(.40, .50),
      Paint()..color = LV.glint.withValues(alpha: t.sheen * .45),
    );
    c.restore();
    // our own mark, engraved, where the size can carry it
    if (h >= 80) {
      final mh = strip.height * .8;
      c.save();
      c.translate(-mh / 2, strip.center.dy - mh / 2);
      c.clipRect(Rect.fromLTWH(0, 0, mh, mh));
      const LocusMarkPainter(ink: LV.engrave).paint(c, Size(mh, mh));
      c.restore();
    }
  }

  /// A locked strap: the same shape, one dark tile, a faint glint at its foot.
  void _tile(Canvas c, double h, LVTone t) {
    final rect = Rect.fromLTWH(-LV.strapW * h / 2, 0, LV.strapW * h, h);
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: t.locked,
      stops: const [0, .3, 1],
    ).createShader(rect);
    for (final f in _flaps(h)) {
      c.drawRRect(f, Paint()..shader = shader);
    }
    c.drawRRect(_body(h), Paint()..shader = shader);
    final bw = LV.bodyW * h;
    c.save();
    c.clipRRect(_body(h));
    final y = h * .86, lean = h * .1;
    c.drawPath(
      Path()
        ..moveTo(-bw * .46, y + h * .06)
        ..lineTo(-bw * .1, y + h * .06)
        ..lineTo(-bw * .1 + lean, y - h * .02)
        ..lineTo(-bw * .46 + lean, y - h * .02)
        ..close(),
      Paint()..color = LV.glint.withValues(alpha: .035),
    );
    c.restore();
  }

  /// The diamond level's gem, lit or dark.
  void _gem(Canvas c, double h, LVTone t) {
    final w = h * 1.14, g = h * .95;
    final cy = h / 2 + h * .03;
    final top = cy - g / 2;
    final path = Path()
      ..moveTo(-w * .345, top)
      ..lineTo(w * .345, top)
      ..lineTo(w * .5, top + g * .26)
      ..lineTo(0, top + g)
      ..lineTo(-w * .5, top + g * .26)
      ..close();
    if (!unlocked) {
      c.drawPath(path, Paint()..color = t.locked.first);
      return;
    }
    final gem = t.gem!;
    c.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gem,
        ).createShader(Rect.fromLTWH(-w / 2, top, w, g)),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(h * .008, .5)
      ..color = LV.glint.withValues(alpha: .4);
    c.drawPath(
      Path()
        ..moveTo(-w * .5, top + g * .26)
        ..lineTo(w * .5, top + g * .26)
        ..moveTo(-w * .345, top)
        ..lineTo(-w * .17, top + g * .26)
        ..lineTo(0, top + g)
        ..moveTo(w * .345, top)
        ..lineTo(w * .17, top + g * .26)
        ..lineTo(0, top + g)
        ..moveTo(0, top)
        ..lineTo(-w * .17, top + g * .26)
        ..moveTo(0, top)
        ..lineTo(w * .17, top + g * .26),
      line,
    );
  }

  void _number(Canvas c, double h, LVTone t, bool gem) {
    final text = '$level';
    final fs = h * (text.length > 1 ? .42 : .48);
    TextPainter tp(TextStyle s) => TextPainter(
      text: TextSpan(text: text, style: s),
      textDirection: TextDirection.ltr,
    )..layout();
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(h * .026, 1)
      ..color = gem ? t.body.last : t.outline;
    final back = tp(LV.numeral(fs, paint: edge));
    final front = tp(LV.numeral(fs, color: LV.ink));
    final cy = gem ? h * .5 + h * .03 : h * .425;
    final at = Offset(-front.width / 2, cy - front.height / 2);
    back.paint(c, at);
    front.paint(c, at);
  }

  void _padlock(Canvas c, double h) {
    final stroke = math.max(h * .033, 1.2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = LV.lockInk;
    final mid = h * .5;
    final body = Offset(0, mid + h * .02);
    final r = h * .18;
    c.drawCircle(body, r, p);
    final sr = h * .105, sy = mid - h * .2085;
    c.drawPath(
      Path()
        ..moveTo(-sr, mid - h * .15)
        ..lineTo(-sr, sy)
        ..arcToPoint(Offset(sr, sy), radius: Radius.circular(sr))
        ..lineTo(sr, mid - h * .15),
      p,
    );
    c.drawLine(Offset(0, body.dy - h * .04), Offset(0, body.dy + h * .035), p);
  }

  void _outlineStrap(Canvas c, double h) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = S.hair
      ..color = LV.glyph;
    final bw = LV.bodyW * h;
    c.drawRRect(_body(h), p);
    for (final f in _flaps(h)) {
      c.drawRRect(f, p);
    }
    for (final y in [h * .749, h * .905]) {
      c.drawLine(Offset(-bw / 2, y), Offset(bw / 2, y), p);
    }
  }

  // ── the ring and its stars ─────────────────────────────────────────────

  void _rings(Canvas c, double h, LevelMaterial mat, LVTone t) {
    final centre = Offset(0, h / 2);
    Paint pen(Color k, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(w * h, 1)
      ..color = k;
    final dim = t.ring;
    // [radius, width] of each ring, the outermost lit first
    final lit = switch (mat) {
      LevelMaterial.gold || LevelMaterial.platinum => .915,
      LevelMaterial.diamond => .87,
      _ => .77,
    };
    if (mat == LevelMaterial.diamond) {
      c.drawCircle(centre, h * .957, pen(t.ringFaint!, .016));
    }
    if (mat != LevelMaterial.bronze && mat != LevelMaterial.silver) {
      c.drawCircle(centre, h * .673,
          pen(unlocked ? Color.lerp(dim, t.arcTo, .4)! : dim, .013));
    }
    // the ring with its gap for the stars
    final single = mat == LevelMaterial.bronze || mat == LevelMaterial.silver;
    final w = _starX[mat.stars]
        .fold<double>(0, (a, b) => math.max(a, b.abs()));
    final half = single
        ? math.asin(((w + _starW[mat.stars].last / 2 + .08) / lit).clamp(0, 1))
        : 0.0;
    final r = h * lit;
    final rect = Rect.fromCircle(center: centre, radius: r);
    final base = pen(dim, .02);
    final foot = math.pi / 2;
    if (half == 0) {
      c.drawCircle(centre, r, base);
    } else {
      c.drawArc(rect, foot + half, 2 * math.pi - 2 * half, false, base);
    }
    if (unlocked) {
      final from = 17 * math.pi / 180;
      final to = half == 0 ? foot : foot - half;
      final y0 = centre.dy + r * math.sin(from), y1 = centre.dy + r * math.sin(to);
      final arc = pen(LV.glint, .02)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [t.arcFrom, t.arcTo],
        ).createShader(Rect.fromLTRB(-r, y0, r, y1));
      c.drawArc(rect, from, to - from, false, arc);
      c.drawArc(rect, math.pi - to, to - from, false, arc);
      if (half == 0) {
        c.drawArc(rect, foot, 1e-3, false, arc);
      }
    }
  }

  void _stars(Canvas c, double h, LevelMaterial mat, LVTone t) {
    final n = mat.stars;
    final centre = Offset(0, h / 2);
    final r = h * .75;
    final paint = Paint()..color = unlocked ? t.star : t.starLocked;
    // locked, the lower materials' stars are drawn smaller
    final k = unlocked || n > 2 ? 1.0 : .75;
    for (var i = 0; i < n; i++) {
      final dx = _starX[n][i] * h;
      final y = centre.dy + math.sqrt(math.max(r * r - dx * dx, 0));
      _star(c, Offset(dx, y), _starW[n][i] * h * k / 1.902, paint);
    }
  }

  void _star(Canvas c, Offset at, double outer, Paint p) {
    final inner = outer * .42;
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rad = i.isEven ? outer : inner;
      final x = at.dx + rad * math.cos(a), y = at.dy + rad * math.sin(a);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    path.close();
    c.drawPath(
      path,
      p
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BadgePainter old) =>
      old.level != level ||
      old.unlocked != unlocked ||
      old.ring != ring ||
      old.outline != outline;
}
