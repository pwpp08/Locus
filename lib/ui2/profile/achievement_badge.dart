// The achievement badge: a framed shape (one per category) holding a twisted
// vortex of fine lines in its tone, with the achievement's icon floating in a
// dark well at its heart and, once the count climbs, stars over its top edge.
// Locked, it is a near-black tile with a grey rim and a padlock.
//
// Drawn, not an image, so it is crisp at every size: the grid, the profile
// row, the milestones and the page's hero. Every length is a share of
// [AchievementBadge.size].

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../ui2.dart';

/// The outline of a category's badge.
enum BadgeShape { hexagon, shield, diamond, pebble, octagon, rosette }

class AchievementBadge extends StatelessWidget {
  const AchievementBadge({
    super.key,
    required this.shape,
    required this.tone,
    this.glyph,
    this.locked = false,
    this.stars = 0,
    this.seed = 0,
    this.size = ACH.grid,
  });

  final BadgeShape shape;

  /// Rim light, body middle, deep inside ([ACH.sleep] and the like).
  final List<Color> tone;
  final IconData? glyph;
  final bool locked;

  /// 0, or 2 to 5 for the metal tiers.
  final int stars;

  /// Turns the vortex a different way per achievement, so a row of the same
  /// shape does not read as one stamp.
  final int seed;
  final double size;

  @override
  Widget build(BuildContext c) => RepaintBoundary(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _BadgePainter(
          shape: shape,
          tone: locked ? ACH.locked : tone,
          glyph: glyph,
          locked: locked,
          stars: locked ? 0 : stars,
          seed: seed,
        ),
      ),
    ),
  );
}

/// The shape's outline in a box from -1 to 1 on both axes.
Path badgeOutline(BadgeShape s) => switch (s) {
  BadgeShape.hexagon => _rounded([
    for (var k = 0; k < 6; k++)
      Offset(
        math.cos(-math.pi / 2 + k * math.pi / 3) * .99,
        math.sin(-math.pi / 2 + k * math.pi / 3) * .99,
      ),
  ], .16),
  BadgeShape.diamond => _rounded(const [
    Offset(0, -1),
    Offset(1, 0),
    Offset(0, 1),
    Offset(-1, 0),
  ], .2),
  BadgeShape.octagon => _rounded([
    for (var k = 0; k < 8; k++)
      Offset(
        math.cos(math.pi / 8 + k * math.pi / 4) * .97,
        math.sin(math.pi / 8 + k * math.pi / 4) * .97,
      ),
  ], .18),
  BadgeShape.shield => _shield(),
  BadgeShape.pebble => _pebble(),
  BadgeShape.rosette => _rosette(),
};

/// A polygon with each corner cut [cut] of the way along both edges and
/// bent round through the corner.
Path _rounded(List<Offset> v, double cut) {
  final p = Path();
  for (var i = 0; i < v.length; i++) {
    final a = v[(i - 1 + v.length) % v.length], b = v[i], n = v[(i + 1) % v.length];
    final inA = Offset.lerp(b, a, cut)!, outB = Offset.lerp(b, n, cut)!;
    i == 0 ? p.moveTo(inA.dx, inA.dy) : p.lineTo(inA.dx, inA.dy);
    p.quadraticBezierTo(b.dx, b.dy, outB.dx, outB.dy);
  }
  return p..close();
}

/// Flat top with round shoulders, straight sides, then a soft point.
Path _shield() {
  const w = .84, top = -.92, r = .2, side = .12;
  return Path()
    ..moveTo(-w + r, top)
    ..lineTo(w - r, top)
    ..quadraticBezierTo(w, top, w, top + r)
    ..lineTo(w, side)
    ..cubicTo(w, .52, .34, .82, .07, .99)
    ..quadraticBezierTo(0, 1.03, -.07, .99)
    ..cubicTo(-.34, .82, -w, .52, -w, side)
    ..lineTo(-w, top + r)
    ..quadraticBezierTo(-w, top, -w + r, top)
    ..close();
}

/// A rounded square bulging to a circle: a superellipse.
Path _pebble() {
  final p = Path();
  const n = 3.2, r = .93;
  for (var i = 0; i <= 96; i++) {
    final t = i / 96 * 2 * math.pi;
    final c = math.cos(t), s = math.sin(t);
    final x = r * c.sign * math.pow(c.abs(), 2 / n);
    final y = r * s.sign * math.pow(s.abs(), 2 / n);
    i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
  }
  return p..close();
}

/// A circle with a scalloped edge, like a rosette.
Path _rosette() {
  final p = Path();
  const lobes = 18, r = .94, a = .045;
  for (var i = 0; i <= 360; i++) {
    final t = i / 360 * 2 * math.pi;
    final k = r - a * math.pow(math.sin(lobes * t / 2).abs(), 1.6);
    final x = k * math.cos(t), y = k * math.sin(t);
    i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
  }
  return p..close();
}

class _BadgePainter extends CustomPainter {
  _BadgePainter({
    required this.shape,
    required this.tone,
    required this.glyph,
    required this.locked,
    required this.stars,
    required this.seed,
  });

  final BadgeShape shape;
  final List<Color> tone;
  final IconData? glyph;
  final bool locked;
  final int stars;
  final int seed;

  Color get _rim => tone[0];
  Color get _mid => tone[1];
  Color get _deep => tone[2];

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.width / 2;
    final unit = badgeOutline(shape);
    // The badge fills .9 of the box, leaving room for the stars and the rim.
    final k = h * .9;
    Path at(double s) => unit.transform(
      (Matrix4.identity()
            ..translateByDouble(h, h, 0, 1)
            ..scaleByDouble(k * s, k * s, 1, 1))
          .storage,
    );

    final outer = at(1);
    final bounds = outer.getBounds();

    // The shadow it casts on the page.
    canvas.drawPath(
      outer.shift(Offset(0, h * .05)),
      Paint()
        ..color = ACH.shadow
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * .08),
    );

    // The body: the tone deep at the middle, lifting toward the edge.
    canvas.drawPath(
      outer,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(h, h * .9),
          h,
          locked
              ? [ACH.hole, _deep, _mid.withValues(alpha: .7)]
              : [ACH.hole, ACH.hole, Color.lerp(ACH.hole, _deep, .55)!],
          const [0, .5, 1],
        ),
    );

    final inner = at(.9);
    // The rosette's scallops would shimmer when nested, so its lines are
    // circles.
    final lines = shape == BadgeShape.rosette
        ? (Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: .97)))
        : unit;
    if (!locked) _vortex(canvas, lines, inner, h, k * .9);

    _rims(canvas, outer, inner, bounds, h);

    if (locked) {
      _padlock(canvas, h);
    } else if (glyph != null) {
      _glyph(canvas, h, Offset(h, h));
    }
    if (stars > 0) _stars(canvas, bounds, h);
  }

  /// String art: copies of the outline, each one the last pulled a little
  /// out of square. Two opposite corners chase their neighbours faster than
  /// the other two, so every copy is turned, shrunk and skewed a little
  /// more, and the corners trace the two S-shaped arms of the reference
  /// badges, with the dark opening between them where the icon sits.
  void _vortex(Canvas canvas, Path unit, Path inner, double h, double k) {
    canvas.save();
    canvas.clipPath(inner);
    final rnd = math.Random(seed * 7919 + shape.index);
    // Which pair of corners leads, and which way the arms turn.
    final swap = rnd.nextBool();
    final mirror = rnd.nextBool() ? -1.0 : 1.0;
    // Dense, hair-thin lines, as on the reference: they read as a fine
    // weave at a small size and part into strands at a large one.
    const n = 64;
    const fast = .062, slow = .024;
    // The copy's two axes: [ax] where the top corner went, [bx] where the
    // right one went. A point (x, y) of the outline lands at x·bx − y·ax.
    var ax = const Offset(0, -1), bx = Offset(mirror, 0);
    // The arms start from two opposite corners: turn the frame so those
    // sit at its top and bottom.
    final phi = switch (shape) {
      BadgeShape.shield || BadgeShape.pebble => math.pi / 4,
      BadgeShape.octagon => math.pi / 8,
      _ => 0.0,
    };
    final cs = math.cos(phi), sn = math.sin(phi);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(h * .0065, .4)
      ..isAntiAlias = true;
    for (var i = 0; i < n; i++) {
      final t = i / (n - 1);
      // Bright at the frame, gone by the middle, where the dark opens.
      pen.color = Color.lerp(_rim, _mid, t)!
          .withValues(alpha: math.pow(1 - t, 1.9).toDouble());
      // R(φ) · [bx | −ax] · R(−φ), scaled to the badge.
      final d00 = bx.dx, d01 = -ax.dx, d10 = bx.dy, d11 = -ax.dy;
      final e00 = cs * d00 - sn * d10, e01 = cs * d01 - sn * d11;
      final e10 = sn * d00 + cs * d10, e11 = sn * d01 + cs * d11;
      final m = Matrix4.identity()
        ..setEntry(0, 0, k * (e00 * cs - e01 * sn))
        ..setEntry(0, 1, k * (e00 * sn + e01 * cs))
        ..setEntry(1, 0, k * (e10 * cs - e11 * sn))
        ..setEntry(1, 1, k * (e10 * sn + e11 * cs))
        ..setEntry(0, 3, h)
        ..setEntry(1, 3, h);
      canvas.drawPath(unit.transform(m.storage), pen);
      // Each corner moves toward the one before it.
      final fa = swap ? slow : fast, fb = swap ? fast : slow;
      final na = ax + (-bx - ax) * fa;
      final nb = bx + (ax - bx) * fb;
      ax = na;
      bx = nb;
    }
    canvas.restore();
  }

  void _rims(Canvas canvas, Path outer, Path inner, Rect b, double h) {
    // The frame: a bright line in the tone, a dark gap, and a finer line
    // inside it, as on the reference.
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * (locked ? .03 : .045)
        ..strokeJoin = StrokeJoin.round
        ..shader = ui.Gradient.linear(
          b.topLeft,
          b.bottomRight,
          locked
              ? [_rim, _mid, _rim.withValues(alpha: .8)]
              : [_rim, Color.lerp(_rim, _mid, .5)!, _rim],
          const [0, .55, 1],
        ),
    );
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * .035
        ..color = ACH.hole,
    );
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(h * .02, .7)
        ..color = _rim.withValues(alpha: locked ? .25 : .9),
    );
  }

  /// The icon as a small object in the dark: its face in grey metal over a
  /// darker edge, and a soft shadow under it.
  void _glyph(Canvas canvas, double h, Offset centre) {
    final g = glyph!;
    final fs = h * .46;
    TextPainter tp(Paint fg) => TextPainter(
      text: TextSpan(
        text: String.fromCharCode(g.codePoint),
        style: ACH.glyphStyle(g, fs, fg),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // The dark it sits in, soft at the edge, so no line runs through it.
    canvas.drawCircle(
      centre,
      h * .42,
      Paint()
        ..shader = ui.Gradient.radial(
          centre,
          h * .42,
          [ACH.hole, ACH.hole.withValues(alpha: .85), ACH.hole.withValues(alpha: 0)],
          const [0, .5, 1],
        ),
    );
    Offset at(TextPainter p, double dy) =>
        centre - Offset(p.width / 2, p.height / 2) + Offset(0, dy);
    final shade = tp(Paint()
      ..color = ACH.hole
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * .035));
    shade.paint(canvas, at(shade, h * .07));
    // One darker copy just under the face gives it an edge.
    final side = tp(Paint()..color = Color.lerp(ACH.glyphShade, _deep, .5)!);
    side.paint(canvas, at(side, h * .022));
    final top = centre.dy - fs / 2;
    final face = tp(Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, top),
        Offset(0, top + fs),
        [ACH.glyph, Color.lerp(ACH.glyph, _rim, .3)!, Color.lerp(ACH.glyphShade, _mid, .3)!],
        const [0, .45, 1],
      ));
    face.paint(canvas, at(face, 0));
  }

  /// A round padlock: the shackle, then the body over it with its keyhole.
  void _padlock(Canvas canvas, double h) {
    final c = Offset(h, h * 1.02);
    final r = h * .2;
    final shackle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * .085
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(
        Offset(0, c.dy - r * 2.1),
        Offset(0, c.dy),
        const [ACH.lockTop, ACH.lockFoot],
      );
    final sr = r * .62, top = c.dy - r * 1.55;
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - sr, c.dy - r * .4)
        ..lineTo(c.dx - sr, top)
        ..arcToPoint(Offset(c.dx + sr, top), radius: Radius.circular(sr))
        ..lineTo(c.dx + sr, c.dy - r * .4),
      shackle,
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          c - Offset(r * .35, r * .45),
          r * 1.5,
          const [ACH.lockTop, ACH.lockFoot],
        ),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: c + Offset(0, r * .12), width: r * .2, height: r * .55),
        Radius.circular(r * .1),
      ),
      Paint()..color = ACH.lockKey,
    );
  }

  /// [stars] small stars across the top edge, the middle ones highest.
  void _stars(Canvas canvas, Rect b, double h) {
    final r = h * .085, gap = r * 2.05;
    final y0 = b.top - r * .15;
    final fill = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, y0 - r),
        Offset(0, y0 + r),
        [_rim, _mid],
      );
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(h * .014, .6)
      ..color = ACH.hole.withValues(alpha: .85);
    for (var i = 0; i < stars; i++) {
      final dx = (i - (stars - 1) / 2) * gap;
      final rise = (stars - 1) / 2 - (i - (stars - 1) / 2).abs();
      final at = Offset(h + dx, y0 - rise * r * .18 + (dx.abs() / h) * r * .4);
      final p = _star(at, r);
      canvas.drawPath(p, edge);
      canvas.drawPath(p, fill);
    }
  }

  Path _star(Offset at, double outer) {
    final inner = outer * .45;
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rad = i.isEven ? outer : inner;
      final x = at.dx + rad * math.cos(a), y = at.dy + rad * math.sin(a);
      i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
    }
    return p..close();
  }

  @override
  bool shouldRepaint(_BadgePainter o) =>
      o.shape != shape ||
      o.tone != tone ||
      o.glyph != glyph ||
      o.locked != locked ||
      o.stars != stars ||
      o.seed != seed;
}
