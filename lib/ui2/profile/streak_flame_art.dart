// The streak's big flames, drawn in layers: the gold one (3000 days), the blue
// one (1000) and the ice crystal of a frozen streak. Each is a stack of
// translucent shapes with soft gradients, a bright core and a faint glow, as
// the reference art is. FlamePainter (streak_flame.dart) calls these.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Leans the flame a few degrees at its tip, hinged at its foot (y = [h]):
/// two slow sines, so the sway never settles into a visible loop.
void flameSway(Canvas canvas, double h, double t, {double amp = .03}) {
  final s = amp * (math.sin(t * 1.7) * .6 + math.sin(t * 2.9 + 1.3) * .4);
  canvas.transform((Matrix4.identity()
        ..setEntry(0, 1, -s)
        ..setEntry(0, 3, s * h))
      .storage);
}

/// Height of the bloom's box when it is 100 wide.
const kBloomBoxH = 123.0;

/// Height of the ice crystal's box when it is 100 wide.
const kIceBoxH = 132.0;

Path _cubics(List<List<num>> pts) {
  final p = Path()..moveTo(pts[0][0].toDouble(), pts[0][1].toDouble());
  for (final s in pts.skip(1)) {
    if (s.length == 6) {
      p.cubicTo(s[0].toDouble(), s[1].toDouble(), s[2].toDouble(),
          s[3].toDouble(), s[4].toDouble(), s[5].toDouble());
    } else {
      p.quadraticBezierTo(
          s[0].toDouble(), s[1].toDouble(), s[2].toDouble(), s[3].toDouble());
    }
  }
  return p..close();
}

Path _drop(double cx, double top, double base, double w) {
  final hw = w / 2, h = base - top;
  return Path()
    ..moveTo(cx, top)
    ..cubicTo(cx + hw * .2, top + h * .28, cx + hw, base - h * .46, cx + hw, base - h * .22)
    ..cubicTo(cx + hw, base - h * .04, cx + hw * .45, base, cx, base)
    ..cubicTo(cx - hw * .45, base, cx - hw, base - h * .04, cx - hw, base - h * .22)
    ..cubicTo(cx - hw, base - h * .46, cx - hw * .2, top + h * .28, cx, top)
    ..close();
}

Path _star(double cx, double cy, double r) {
  final k = r * .2;
  return Path()
    ..moveTo(cx, cy - r)
    ..quadraticBezierTo(cx + k, cy - k, cx + r, cy)
    ..quadraticBezierTo(cx + k, cy + k, cx, cy + r)
    ..quadraticBezierTo(cx - k, cy + k, cx - r, cy)
    ..quadraticBezierTo(cx - k, cy - k, cx, cy - r)
    ..close();
}

Path _mirror(Path p) =>
    p.transform((Matrix4.identity()..translateByDouble(100, 0, 0, 1)..scaleByDouble(-1, 1, 1, 1)).storage);

// The outline: a tall left petal, a soft crown, a broad leaf on the right, a
// round bowl with a small cusp at its foot. 100 wide, [kBloomBoxH] high.
final Path _shell = _cubics(const [
  [8.2, 14],
  [10, 24, 14, 36, 16.4, 44],
  [26, 40, 40, 38, 48, 40],
  [56, 41, 60, 42, 62, 44],
  [68, 38, 82, 28, 96.6, 22.7],
  [99, 27, 100, 40, 100, 56],
  [100, 92, 78, 118, 50, 123],
  [22, 118, 0, 92, 0, 56],
  [0, 40, 3, 26, 8.2, 14],
]);

// The centre tongue: rises from the bowl to one pointed tip, so the flame
// ends in a point rather than a flat edge.
final Path _crown = _cubics(const [
  [16, 46],
  [19, 30, 30, 13, 44, 0],
  [51, 11, 66, 23, 75, 40],
  [76, 47, 40, 51, 16, 46],
]);

/// The gold (3000 days) or blue (1000) flame. [lit] false draws it in grey.
void paintBloomFlame(Canvas canvas, Size size,
    {required bool gold, required bool lit, required bool glow, double? t}) {
  final pal = !lit ? FlamePal.grey : gold ? FlamePal.gold : FlamePal.blue;
  canvas.save();
  canvas.scale(size.width / 100, size.height / kBloomBoxH);
  if (t != null && lit) flameSway(canvas, kBloomBoxH, t, amp: .028);
  final pulse = t == null ? 0.0 : math.sin(t * 2.4);
  final box = const Rect.fromLTWH(0, 0, 100, kBloomBoxH);
  canvas.saveLayer(box.inflate(40), Paint());

  if (glow && lit) {
    canvas.drawPath(
      _shell,
      Paint()
        ..color = pal.glow.withValues(alpha: .34 + .1 * pulse)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13),
    );
  }

  // The shell.
  canvas.drawPath(
    _shell,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [pal.shellTop, pal.shellMid, pal.shellMid, pal.shellDeep, pal.shellLow, pal.shellMid],
        stops: const [0, .3, .56, .72, .88, 1],
      ).createShader(box),
  );

  // The tall centre petal, fading out above the crown.
  canvas.drawPath(
    _shell,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..color = pal.edge.withValues(alpha: .4),
  );

  canvas.drawPath(
    _crown,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          pal.shellTop.withValues(alpha: .7),
          pal.shellTop.withValues(alpha: .9),
          pal.shellMid,
          pal.shellMid,
        ],
        stops: const [0, .2, .6, 1],
      ).createShader(const Rect.fromLTWH(0, 0, 100, 48)),
  );
  canvas.drawPath(
    // A sliver of light up the tongue's left edge, to the same point.
    Path()
      ..moveTo(43, 2)
      ..cubicTo(33, 15, 25, 30, 21, 46)
      ..lineTo(32, 46)
      ..cubicTo(32, 31, 36, 16, 43, 2)
      ..close(),
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [pal.hi.withValues(alpha: .15), pal.hi.withValues(alpha: .42)],
      ).createShader(const Rect.fromLTWH(20, 2, 24, 44)),
  );

  canvas.save();
  canvas.clipPath(_shell);
  // Shade down both flanks.
  canvas.drawRect(
    box,
    Paint()
      ..shader = LinearGradient(
        colors: [
          pal.edge.withValues(alpha: .42),
          pal.edge.withValues(alpha: 0),
          pal.edge.withValues(alpha: 0),
          pal.edge.withValues(alpha: .38),
        ],
        stops: const [0, .26, .74, 1],
      ).createShader(box),
  );
  // Light down the left petal.
  canvas.drawPath(
    Path()
      ..moveTo(8.2, 14)
      ..cubicTo(10, 24, 14, 36, 16.4, 44)
      ..lineTo(23, 66)
      ..cubicTo(13, 54, 8, 34, 8.2, 14)
      ..close(),
    Paint()..color = pal.hi.withValues(alpha: .5),
  );
  // The inner petals, left and right, each a shade off the shell.
  final left = Path()
    ..moveTo(26, 44)
    ..cubicTo(38, 52, 38, 76, 27, 88)
    ..cubicTo(14, 92, 5, 74, 9, 60)
    ..cubicTo(11, 50, 19, 44, 26, 44)
    ..close();
  for (final pt in [left, _mirror(left)]) {
    canvas.drawPath(
      pt,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal.petal.withValues(alpha: .62), pal.shellDeep.withValues(alpha: .38)],
        ).createShader(pt.getBounds()),
    );
  }
  // The tall centre petal's outline: two bright bands, fading upward.
  final bandL = Path()
    ..moveTo(29, 121)
    ..cubicTo(25, 104, 26, 84, 31, 64)
    ..cubicTo(34, 54, 37, 47, 41, 40);
  for (final band in [bandL, _mirror(bandL)]) {
    canvas.drawPath(
      band,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = gold ? 2.8 : 1.6
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal.rim.withValues(alpha: 0), pal.rim.withValues(alpha: gold ? .9 : .5)],
        ).createShader(const Rect.fromLTWH(20, 40, 60, 82)),
    );
  }
  // The rim along the foot: broad bright bands that thin as they rise.
  final rimL = Path()
    ..moveTo(3, 74)
    ..cubicTo(7, 98, 30, 118, 52, 121.5);
  final rimL2 = Path()
    ..moveTo(10, 80)
    ..cubicTo(15, 100, 33, 114, 52, 118);
  for (final (pt, w, a, c) in [
    (rimL, 3.2, .95, pal.rim),
    (rimL2, 1.2, .55, pal.rimDim),
  ]) {
    for (final q in [pt, _mirror(pt)]) {
      canvas.drawPath(
        q,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = w
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [c.withValues(alpha: 0), c.withValues(alpha: a)],
            stops: const [0, .55],
          ).createShader(const Rect.fromLTWH(0, 72, 100, 52)),
      );
    }
  }
  // The middle flame and its bright core.
  final mid = gold ? _drop(50, 74, 122, 34) : _drop(50, 62, 122, 44);
  canvas.drawPath(
    mid,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [pal.dropTop, pal.dropLow],
      ).createShader(mid.getBounds()),
  );
  final core0 = gold ? _drop(50, 91, 121.5, 21) : _drop(50, 88, 121.5, 25);
  final k = 1 + .06 * pulse;
  final core = core0.transform((Matrix4.identity()
        ..translateByDouble(50, 121.5, 0, 1)
        ..scaleByDouble(k, 1 + .1 * pulse, 1, 1)
        ..translateByDouble(-50, -121.5, 0, 1))
      .storage);
  if (lit) {
    canvas.drawPath(
      core,
      Paint()
        ..color = pal.core.withValues(alpha: .7 + .2 * pulse)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
    );
  }
  canvas.drawPath(
    core,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, .5),
        radius: .9,
        colors: [pal.core, Color.lerp(pal.core, pal.dropTop, .45)!],
      ).createShader(core.getBounds()),
  );
  canvas.restore();

  if (gold && lit) {
    // Each sparkle twinkles on its own beat.
    final a = t == null ? 1.0 : .55 + .45 * math.sin(t * 3.1).abs();
    final b = t == null ? 1.0 : .55 + .45 * math.sin(t * 2.3 + 1.7).abs();
    canvas.drawPath(_star(44.5, 21, 4.6 * a), Paint()..color = FlamePal.iceWhite.withValues(alpha: .8 * a));
    canvas.drawPath(_star(39.5, 37, 3.0 * b), Paint()..color = pal.rim.withValues(alpha: b));
  }
  canvas.restore();
  canvas.restore();
}

// ── the ice crystal ─────────────────────────────────────────────────────────

Path _crystal(List<List<num>> px) {
  const k = 100 / 795;
  final p = Path();
  for (var i = 0; i < px.length; i++) {
    final x = px[i][0] * k, y = px[i][1] * k;
    i == 0 ? p.moveTo(x.toDouble(), y.toDouble()) : p.lineTo(x.toDouble(), y.toDouble());
  }
  return p..close();
}

/// The frozen streak: a faceted block of ice with a fire caught inside it.
/// Every edge is straight, as the reference's are; the coordinates are the
/// reference crop's pixels (795 wide).
void paintIceFlame(Canvas canvas, Size size, {required bool glow, double? t}) {
  canvas.save();
  canvas.scale(size.width / 100, size.height / kIceBoxH);
  // The reference's crystal sits a touch right of its frame's centre.
  canvas.translate(1.1, 0);
  const box = Rect.fromLTWH(0, 0, 100, kIceBoxH);
  final sil = _crystal(const [
    [390, 35], [538, 385], [568, 205], [638, 395], [676, 343], [730, 565],
    [670, 885], [392, 1015], [115, 885], [58, 548], [193, 312], [218, 402],
  ]);
  final body = _crystal(const [
    [390, 35], [538, 385], [568, 205], [638, 395], [676, 343], [730, 565],
    [716, 585], [658, 862], [392, 985], [128, 860], [90, 615], [58, 548],
    [193, 312], [218, 402],
  ]);
  if (glow) {
    canvas.drawPath(
      sil,
      Paint()
        ..color = FlamePal.iceGlow.withValues(alpha: .3 + (t == null ? 0 : .08 * math.sin(t * 1.5)))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13),
    );
  }
  // The pale rim.
  canvas.drawPath(
    sil,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [FlamePal.iceRim, FlamePal.iceRim, FlamePal.iceRimLow],
      ).createShader(box),
  );
  canvas.save();
  canvas.clipPath(sil);
  void fill(List<List<num>> pts, Color c, {Color? to, double a = 1}) {
    final p = _crystal(pts);
    final b = p.getBounds();
    canvas.drawPath(
      p,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.withValues(alpha: a), (to ?? c).withValues(alpha: a)],
        ).createShader(b),
    );
  }

  canvas.drawPath(
    body,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [FlamePal.iceBodyTop, FlamePal.iceBodyLow],
      ).createShader(box),
  );
  // The cold spikes on the right.
  fill(const [[568, 205], [638, 395], [538, 385]], FlamePal.iceSpike,
      to: FlamePal.iceSpikeSmall);
  fill(const [[676, 343], [730, 565], [640, 600], [638, 395]],
      FlamePal.iceSpikeSmall);
  fill(const [[512, 498], [585, 470], [640, 495], [662, 625], [560, 560]],
      FlamePal.iceSpikeSmall, a: .8);
  // The smoke inside: one big flame of grey.
  fill(const [
    [392, 195], [470, 280], [540, 385], [572, 440], [575, 490], [640, 495],
    [660, 625], [640, 700], [486, 808], [392, 560], [392, 484], [322, 436],
    [322, 300], [347, 262],
  ], FlamePal.iceSmokeTop, to: FlamePal.iceSmokeLow, a: .92);
  fill(const [[392, 520], [560, 600], [610, 690], [486, 808]],
      FlamePal.icePink, a: .35);
  // The white left face down from the tip.
  fill(const [
    [390, 35], [255, 418], [215, 505], [138, 592], [130, 692], [90, 615],
    [58, 548], [193, 312], [218, 402],
  ], FlamePal.iceWhite, to: FlamePal.iceRim);
  fill(const [[195, 314], [220, 402], [200, 440], [180, 420]],
      FlamePal.iceSpikeSmall, to: FlamePal.iceWhite);
  // The peach fire caught in it, its edges cut square.
  fill(const [
    [347, 268], [322, 432], [255, 418], [215, 505], [138, 592], [130, 692],
    [222, 712], [278, 826], [392, 645], [392, 484], [322, 436],
  ], FlamePal.icePeach, to: FlamePal.icePink);
  fill(const [[138, 592], [215, 505], [250, 440], [222, 600], [160, 650]],
      FlamePal.iceWhite, a: .9);
  // The bowl of cold flame at the foot.
  fill(const [
    [88, 618], [130, 692], [224, 713], [278, 828], [392, 558], [486, 808],
    [560, 766], [640, 690], [660, 620], [708, 588], [650, 810], [520, 905],
    [392, 975], [264, 905], [150, 810],
  ], FlamePal.iceBowl, to: FlamePal.iceTongue, a: .88);
  fill(const [[392, 558], [280, 828], [392, 960]], FlamePal.iceBowlLight,
      a: .8);
  fill(const [[392, 558], [486, 808], [430, 960], [392, 960]],
      FlamePal.iceTongueDeep, a: .55);
  fill(const [[300, 765], [252, 860], [335, 935]], FlamePal.iceTongue, a: .6);
  fill(const [[505, 745], [562, 862], [440, 945]], FlamePal.iceTongueDeep,
      a: .5);
  fill(const [[392, 700], [348, 880], [392, 950], [436, 880]],
      FlamePal.iceDrop, to: FlamePal.iceDrop, a: .95);
  fill(const [[392, 790], [366, 900], [392, 940], [418, 900]],
      FlamePal.iceCore);
  // The tears of dark in the spikes.
  fill(const [[583, 325], [602, 340], [598, 418], [588, 392]],
      FlamePal.iceTear, a: .7);
  fill(const [[646, 458], [664, 464], [656, 508]], FlamePal.iceTear, a: .7);
  fill(const [[150, 485], [163, 491], [151, 548], [147, 520]],
      FlamePal.iceTear, a: .7);
  if (t != null) {
    // A slow band of light drifting across the facets, then a pause.
    final u = (t / 4.5) % 1.0;
    final x = -40 + 180 * u;
    canvas.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            FlamePal.iceWhite.withValues(alpha: 0),
            FlamePal.iceWhite.withValues(alpha: .22),
            FlamePal.iceWhite.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTWH(x - 25, 0, 50, kIceBoxH)),
    );
  }
  canvas.restore();
  canvas.restore();
}
