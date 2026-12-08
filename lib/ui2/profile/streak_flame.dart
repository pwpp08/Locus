// The streak's flame, drawn. Orange while a streak is young (a teardrop, then a
// fire, then a big three-tongued one), blue from 1000 days, gold from 3000, an
// ice crystal while the streak is frozen, and grey for a milestone still locked.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../theme.dart';
import 'streak_flame_art.dart';

/// Which fire a streak has earned: its size and its colours.
enum FlameTier {
  small,
  medium,
  large,

  /// 1000 to 2999 days.
  blue,

  /// 3000 days and more.
  gold,

  /// A frozen streak.
  ice;

  /// The tier a streak of [days] is drawn at.
  static FlameTier of(int days, {bool frozen = false}) => frozen
      ? ice
      : days >= 3000
      ? gold
      : days >= 1000
      ? blue
      : days >= 25
      ? large
      : days >= 5
      ? medium
      : small;

  /// The blue and gold ones share one shape.
  bool get bloom => this == blue || this == gold;

  /// Width over height.
  double get aspect => switch (this) {
    small => 100 / 177,
    medium => 100 / 150,
    large => 100 / 142,
    blue || gold => 100 / kBloomBoxH,
    ice => 100 / kIceBoxH,
  };
}

/// A small flame glyph: the mark of the day streak. [size] is its height. Lit
/// it is orange (or [tier]'s own colours), unlit it is grey.
class StreakFlame extends StatelessWidget {
  const StreakFlame({
    super.key,
    this.size = I.lg,
    this.lit = true,
    this.tier = FlameTier.medium,
    this.glow = false,
  });

  /// A soft bloom round the fire, for a big one.
  final bool glow;

  final double size;
  final bool lit;
  final FlameTier tier;

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(size * tier.aspect, size),
      painter: FlamePainter(tier: tier, lit: lit, glow: glow),
    ),
  );
}

/// The flame itself, for a caller that sizes it on its own (the hero).
///
/// Built in layers, as the reference's is: a bloom, the body with its gradient,
/// shading down the sides to give it a belly, the folds of the fire, the
/// lighter flame inside with its own glow, and (on the big one) a loose leaf.
class FlamePainter extends CustomPainter {
  const FlamePainter({
    required this.tier,
    this.lit = true,
    this.foot = false,
    this.glow = false,
    this.phase,
  }) : super(repaint: phase);

  final FlameTier tier;
  final bool lit;

  /// Seconds of idle life. Null draws the flame still. A live value makes it
  /// sway, breathe and (gold, ice) glint; see [FlameLife].
  final ValueListenable<double>? phase;

  /// Fade the lower fifth into the page, where the number sits.
  final bool foot;

  /// A soft bloom round the body.
  final bool glow;

  static const _smallBody = [
    [52, 0],
    [56, 6, 60, 16, 60, 30],
    [60, 50, 100, 70, 100, 118],
    [100, 155, 78, 177, 50, 177],
    [22, 177, 0, 155, 0, 118],
    [0, 72, 38, 52, 38, 30],
    [38, 16, 46, 6, 52, 0],
  ];
  static const _mediumBody = [
    [52, 0],
    [60, 18, 74, 30, 86, 52],
    [96, 72, 100, 94, 94, 112],
    [88, 134, 70, 150, 50, 150],
    [28, 150, 8, 134, 4, 108],
    [0, 84, 10, 66, 24, 52],
    [22, 66, 30, 70, 36, 62],
    [44, 52, 40, 30, 52, 0],
  ];
  static const _largeBody = [
    [3, 18],
    [9, 38, 18, 54, 31, 55],
    [36, 55, 38, 48, 36, 40],
    [34, 30, 40, 18, 45, 8],
    [47, 5, 47, 2, 46, 0],
    [54, 8, 58, 20, 58, 30],
    [59, 42, 68, 46, 74, 52],
    [78, 54, 86, 48, 93, 38],
    [98, 50, 100, 62, 100, 78],
    [100, 118, 76, 142, 50, 142],
    [24, 142, 0, 118, 0, 92],
    [0, 60, 1, 40, 3, 18],
  ];

  static Path _path(List<List<num>> pts) {
    final p = Path()..moveTo(pts[0][0].toDouble(), pts[0][1].toDouble());
    for (final s in pts.skip(1)) {
      p.cubicTo(
        s[0].toDouble(),
        s[1].toDouble(),
        s[2].toDouble(),
        s[3].toDouble(),
        s[4].toDouble(),
        s[5].toDouble(),
      );
    }
    return p..close();
  }

  /// One flame inside, with its foot on [base] and its tip [tipFrac] of the
  /// way down the box of height [h].
  static Path _tongue(double cx, double w, double top, double base) {
    final hw = w / 2, mid = (top + base) / 2;
    return Path()
      ..moveTo(cx, top)
      ..cubicTo(cx + hw * .3, top + (mid - top) * .5, cx + hw, mid, cx + hw, base - (base - mid) * .5)
      ..cubicTo(cx + hw, base - 2, cx + hw * .5, base, cx, base)
      ..cubicTo(cx - hw * .5, base, cx - hw, base - 2, cx - hw, base - (base - mid) * .5)
      ..cubicTo(cx - hw, mid, cx - hw * .3, top + (mid - top) * .5, cx, top)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (tier.bloom) {
      return paintBloomFlame(canvas, size,
          gold: tier == FlameTier.gold, lit: lit, glow: glow, t: phase?.value);
    }
    if (tier == FlameTier.ice) {
      return paintIceFlame(canvas, size, glow: glow, t: phase?.value);
    }
    final t = phase?.value;
    final (body, h) = switch (tier) {
      FlameTier.small => (_path(_smallBody), 177.0),
      FlameTier.medium => (_path(_mediumBody), 150.0),
      _ => (_path(_largeBody), 142.0),
    };
    canvas.save();
    canvas.scale(size.width / 100, size.height / h);
    if (t != null && lit) flameSway(canvas, h, t, amp: .04);
    final pulse = t == null ? 0.0 : math.sin(t * 2.6);
    final box = Rect.fromLTWH(0, 0, 100, h);

    // The bloom: the body again, blurred, in the fire's own colour.
    if (glow && lit) {
      canvas.drawPath(
        body,
        Paint()
          ..color = SK.fireHi.withValues(alpha: .2 + .07 * pulse)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
    }

    // The body.
    final colors = !lit
        ? const [SK.greyTop, SK.greyTop, SK.greyLow]
        : const [SK.fireTip, SK.fireHi, SK.fireLow];
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
          stops: const [0, .45, 1],
        ).createShader(box),
    );

    canvas.save();
    canvas.clipPath(body);
    // A belly: the edges fall into shade, the middle stays bright.
    canvas.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          colors: [
            SK.shade.withValues(alpha: lit ? .16 : .2),
            SK.shade.withValues(alpha: 0),
            SK.shade.withValues(alpha: 0),
            SK.shade.withValues(alpha: lit ? .14 : .16),
          ],
          stops: const [0, .32, .66, 1],
        ).createShader(box),
    );
    if (lit) {
      // A lick of light down the left shoulder.
      canvas.drawPath(
        Path()
          ..moveTo(18, h * .30)
          ..cubicTo(8, h * .48, 8, h * .66, 16, h * .78)
          ..cubicTo(12, h * .62, 14, h * .46, 26, h * .34)
          ..close(),
        Paint()..color = SK.shine.withValues(alpha: .07),
      );
    }
    if (lit && tier != FlameTier.small) {
      // The folds of the fire: two darker, curling strokes.
      final fold = Paint()
        ..color = SK.fireDeep.withValues(alpha: .55)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4;
      canvas.drawPath(
        Path()
          ..moveTo(52, h * .24)
          ..cubicTo(44, h * .38, 64, h * .46, 58, h * .62)
          ..cubicTo(55, h * .70, 62, h * .72, 66, h * .66),
        fold,
      );
      if (tier == FlameTier.large) {
        canvas.drawPath(
          Path()
            ..moveTo(84, h * .42)
            ..cubicTo(78, h * .52, 88, h * .58, 82, h * .70),
          fold..strokeWidth = 3,
        );
      }
    }
    // The lighter flame inside, in two layers with a soft edge.
    final tongues = <Path>[
      _tongue(50, tier == FlameTier.small ? 46 : 56, h * .50, h * .93),
    ];
    for (final t in tongues) {
      final b = t.getBounds();
      canvas.drawPath(
        t,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: !lit
                ? [SK.greyCore.withValues(alpha: 0), SK.greyCore]
                : [SK.fireInner.withValues(alpha: .3), SK.fireInner],
          ).createShader(b)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .5),
      );
      canvas.drawPath(
        t.transform(
          (Matrix4.identity()
                ..translateByDouble(b.center.dx, b.bottom, 0, 1)
                ..scaleByDouble(.52 + .05 * pulse, .56 + .07 * pulse, 1, 1)
                ..translateByDouble(-b.center.dx, -b.bottom, 0, 1))
              .storage,
        ),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: !lit
                ? [SK.greyCore.withValues(alpha: 0), SK.greyTop]
                : [SK.fireCore.withValues(alpha: .2), SK.fireCore],
          ).createShader(b),
      );
    }
    canvas.restore();

    // A loose leaf of fire, off the right shoulder of the big one.
    if (tier == FlameTier.large) {
      canvas.drawPath(
        Path()
          ..moveTo(86, 8)
          ..cubicTo(92, 6, 97, 10, 100, 16)
          ..cubicTo(94, 16, 89, 14, 86, 8)
          ..close(),
        Paint()..color = lit ? SK.fireHi : SK.greyTop,
      );
    }

    if (foot) {
      canvas.drawRect(
        Rect.fromLTWH(-20, h * .88, 140, h * .5),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [SK.ground.withValues(alpha: 0), SK.ground],
            stops: const [0, .8],
          ).createShader(Rect.fromLTWH(-20, h * .88, 140, h * .15)),
      );
    }
    canvas.restore();
  }


  @override
  bool shouldRepaint(FlamePainter old) =>
      old.tier != tier ||
      old.lit != lit ||
      old.foot != foot ||
      old.glow != glow ||
      old.phase != phase;
}
