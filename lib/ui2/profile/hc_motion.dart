// The Health Connect setup as a short loop, played three times: the device's app shares into
// Health Connect, Locus is allowed to read, the data flows through and Locus
// takes it in. Three tiles, two links, one caption that follows along.
//
// [HcSetupFrame] draws one moment of it from a phase 0–1, so a test can put
// any frame on a sheet; [HcSetupMotion] runs the phase in a loop, and stands
// still on its last frame under reduced motion.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../health/health_import_state.dart' show storeName;
import '../../l10n/display_text.dart';
import '../ui2.dart';

/// Where [t] is inside [a, b], 0 to 1, eased.
double _span(double t, double a, double b) =>
    Curves.easeInOut.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

class HcSetupMotion extends StatefulWidget {
  /// The device's own app ("Oura").
  final String app;

  /// What the device is, drawn on its tile.
  final DeviceKind device;
  const HcSetupMotion(
      {super.key, required this.app, this.device = DeviceKind.watch});

  @override
  State<HcSetupMotion> createState() => _HcSetupMotionState();
}

/// Rounds the loop plays before it rests on its last frame: enough to be
/// read, and a page left open does not animate for ever.
const kSetupLoopRounds = 3;

/// The phase the loop rests on: every step done, the picture still in.
const double kSetupRestPhase = .92;

class _HcSetupMotionState extends State<HcSetupMotion>
    with SingleTickerProviderStateMixin {
  var _rounds = 0;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Motion.setupLoop)
        ..addStatusListener((s) {
          if (s != AnimationStatus.completed || !mounted) return;
          if (++_rounds < kSetupLoopRounds && Motion.enabled(context)) {
            _c.forward(from: 0);
          } else {
            _c.value = kSetupRestPhase;
          }
        });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.enabled(context)) {
      if (!_c.isAnimating) _c.forward(from: 0);
    } else {
      _c.stop();
      _c.value = kSetupRestPhase;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) =>
            HcSetupFrame(app: widget.app, device: widget.device, t: _c.value),
      );
}

/// One moment of the loop, at phase [t].
class HcSetupFrame extends StatelessWidget {
  final String app;
  final double t;
  final DeviceKind device;
  const HcSetupFrame(
      {super.key,
      required this.app,
      required this.t,
      this.device = DeviceKind.watch});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final share = _span(t, .06, .16);
    final flow1 = _span(t, .18, .40);
    final allow = _span(t, .44, .54);
    final flow2 = _span(t, .56, .76);
    final mark = _span(t, .70, .90);
    // Which tile is being worked on: the app, then Health Connect, then Locus.
    final lit1 = _span(t, .02, .08) * (1 - _span(t, .38, .44));
    final lit2 = _span(t, .38, .44) * (1 - _span(t, .64, .70));
    final lit3 = _span(t, .64, .70);
    // The whole picture fades out and back in across the loop's seam.
    final fade = t > .95 ? 1 - (t - .95) / .05 : (t < .03 ? t / .03 : 1.0);
    final step = t < .42
        ? 0
        : t < .66
            ? 1
            : 2;
    final captions = [
      'Turn on sharing in $app',
      'Allow Locus to read',
      'Locus works it out',
    ];

    // A step's tick, once what it started has reached the next tile.
    final done1 = _span(t, .38, .44), done2 = _span(t, .74, .80);

    Widget tile(Widget glyph, String name, double lit,
            {double? toggle, double done = 0}) =>
        SizedBox(
          width: S.x16 + S.x8,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                width: S.x16,
                height: S.x16,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Color.lerp(
                      p.card2, C.dialStrain.withValues(alpha: .22), lit),
                  borderRadius: R.rLg,
                  border: Border.all(
                      color: Color.lerp(p.line, C.dialStrain, lit)!,
                      width: S.hair),
                  // The tile being worked on glows a little.
                  boxShadow: [
                    BoxShadow(
                        color: C.dialStrain.withValues(alpha: .35 * lit),
                        blurRadius: S.x4),
                  ],
                ),
                child: glyph,
              ),
              if (done > 0)
                Positioned(
                  right: -S.x1,
                  top: -S.x1,
                  child: Transform.scale(
                    scale: done,
                    child: Container(
                      width: S.x5,
                      height: S.x5,
                      decoration: BoxDecoration(
                        color: C.dialStrain,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.bg, width: S.half),
                      ),
                      child: const Icon(LucideIcons.check,
                          size: S.x3, color: C.white),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: S.x2),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w700)),
            if (toggle != null) ...[
              const SizedBox(height: S.x2),
              _Toggle(toggle),
            ] else
              const SizedBox(height: S.x2 + S.x5),
          ]),
        );

    return Opacity(
      opacity: fade.clamp(0.0, 1.0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(children: [
          // The two links behind the tiles, with what flows along them.
          Positioned.fill(
            child: CustomPaint(
              painter: _Links(
                  flow1: flow1, flow2: flow2, line: p.line, dot: C.dialStrain),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              tile(DeviceIcon(device, size: I.xl, color: p.ink), app, lit1,
                  toggle: share, done: done1),
              tile(Icon(LucideIcons.heartPulse, size: I.xl, color: p.ink),
                  storeName, lit2,
                  toggle: allow, done: done2),
              tile(
                  SizedBox.square(
                    dimension: S.x10,
                    child: CustomPaint(
                      painter: LocusMarkPainter(
                          draw: mark, base: p.ink.withValues(alpha: .12)),
                    ),
                  ),
                  'Locus',
                  lit3),
            ],
          ),
        ]),
        const SizedBox(height: S.x3),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: S.x1),
            Container(
              width: i == step ? S.x4 : S.x1 + S.half,
              height: S.x1 + S.half,
              decoration: BoxDecoration(
                color: i == step ? C.dialStrain : p.line,
                borderRadius: R.rPill,
              ),
            ),
          ],
        ]),
        const SizedBox(height: S.x2),
        Text(uiText(c, '${step + 1}. ${captions[step]}'),
            textAlign: TextAlign.center,
            style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// A small switch, [on] 0 (off) to 1 (on), drawn rather than tapped.
class _Toggle extends StatelessWidget {
  final double on;
  const _Toggle(this.on);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    const w = S.x8 + S.x1, h = S.x5;
    return Container(
      width: w,
      height: h,
      padding: const EdgeInsets.all(S.half),
      decoration: BoxDecoration(
        color: Color.lerp(p.track, C.dialStrain, on),
        borderRadius: R.rPill,
      ),
      child: Align(
        alignment: Alignment(-1 + 2 * on, 0),
        child: Container(
          width: h - 2 * S.half,
          height: h - 2 * S.half,
          decoration: const BoxDecoration(color: C.white, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// The links between the tiles' middles, and a few dots running along one
/// while it carries ([flow1] first link, [flow2] second, 0–1 each).
class _Links extends CustomPainter {
  final double flow1, flow2;
  final Color line, dot;
  _Links(
      {required this.flow1,
      required this.flow2,
      required this.line,
      required this.dot});

  @override
  void paint(Canvas canvas, Size size) {
    const tileW = S.x16 + S.x8, box = S.x16;
    final y = box / 2;
    final x0 = tileW / 2 + box / 2;
    final xm1 = size.width / 2 - box / 2;
    final xm2 = size.width / 2 + box / 2;
    final x3 = size.width - tileW / 2 - box / 2;
    final stroke = Paint()
      ..color = line
      ..strokeWidth = S.half
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x0 + S.x2, y), Offset(xm1 - S.x2, y), stroke);
    canvas.drawLine(Offset(xm2 + S.x2, y), Offset(x3 - S.x2, y), stroke);
    // What has passed along a link stays lit behind the dots.
    final lit = Paint()
      ..color = dot
      ..strokeWidth = S.half
      ..strokeCap = StrokeCap.round;
    void fill(double from, double to, double f) {
      if (f <= 0) return;
      canvas.drawLine(Offset(from, y),
          Offset(from + (to - from) * f.clamp(0.0, 1.0), y), lit);
    }

    fill(x0 + S.x2, xm1 - S.x2, flow1);
    fill(xm2 + S.x2, x3 - S.x2, flow2);
    void dots(double from, double to, double f) {
      if (f <= 0 || f >= 1) return;
      final paint = Paint()..color = dot;
      for (var i = 0; i < 4; i++) {
        final s = f * 1.6 - i * .2;
        if (s < 0 || s > 1) continue;
        final alpha = math.sin(s * math.pi);
        canvas.drawCircle(Offset(from + (to - from) * s, y), S.x1 - S.half / 2,
            paint..color = dot.withValues(alpha: alpha));
      }
    }

    dots(x0 + S.x2, xm1 - S.x2, flow1);
    dots(xm2 + S.x2, x3 - S.x2, flow2);
  }

  @override
  bool shouldRepaint(_Links o) => o.flow1 != flow1 || o.flow2 != flow2;
}
