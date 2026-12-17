// "What stood out": Home's card of the few numbers furthest from the user's
// own usual (compute/stood_out.dart). Each row draws the last 30 days' range
// as a track, the usual (one swing either side of the mean) as a band on it,
// and today's value as a dot that slides in from the middle of the band.

import 'package:flutter/material.dart';

import '../../../compute/stood_out.dart';
import '../../ui2.dart';

class StoodOutCard extends StatelessWidget {
  final List<StoodOut> items;

  /// Opens the metric's trend, by its getChart key.
  final void Function(String key)? onOpen;
  const StoodOutCard({super.key, required this.items, this.onOpen});

  @override
  Widget build(BuildContext c) {
    if (items.isEmpty) return const SizedBox.shrink();
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x2),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('WHAT STOOD OUT', style: F.caps.copyWith(color: p.ink3)),
          const SizedBox(height: S.x2),
          for (final (i, o) in items.indexed) ...[
            if (i > 0)
              Divider(height: S.hair, color: p.ink.withValues(alpha: .06)),
            _Row(o, i, onOpen == null ? null : () => onOpen!(o.metric.key)),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final StoodOut o;
  final int index;
  final VoidCallback? onTap;
  const _Row(this.o, this.index, this.onTap);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final tone = switch (o.better) {
      true => C.optimal,
      false => C.rose,
      null => C.dialStrain,
    };
    return Pressable(
      onTap: onTap,
      semanticLabel: '${o.metric.label}, ${stoodOutFigure(o.metric, o.value)}, '
          '${stoodOutLine(o)}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic, children: [
            Expanded(
              child: Text(o.metric.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.body.copyWith(color: p.ink)),
            ),
            const SizedBox(width: S.x2),
            Text(stoodOutFigure(o.metric, o.value),
                style: F.body.copyWith(
                    color: p.ink, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: S.half),
          Row(children: [
            Icon(o.above ? LucideIcons.arrowUp : LucideIcons.arrowDown,
                size: I.sm, color: tone),
            const SizedBox(width: S.x1),
            Expanded(
              child: Text(stoodOutLine(o),
                  style: F.cap.copyWith(color: p.ink3)),
            ),
          ]),
          const SizedBox(height: S.x2),
          // Each row starts a beat after the one above it.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: motion(c, Motion.hero) * (1 + index * .35),
            curve: Ease.standard,
            builder: (c, t, _) => SizedBox(
              height: S.x3,
              child: CustomPaint(
                size: Size.infinite,
                painter: StoodOutBar(o, t,
                    track: p.ink.withValues(alpha: .08),
                    band: p.ink.withValues(alpha: .22),
                    dot: tone,
                    ring: p.card),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The range bar: track, usual band, today's dot. [t] runs 0 → 1: the band
/// fades in and the dot travels from the mean to today's value.
class StoodOutBar extends CustomPainter {
  final StoodOut o;
  final double t;
  final Color track, band, dot, ring;
  StoodOutBar(this.o, this.t,
      {required this.track,
      required this.band,
      required this.dot,
      required this.ring});

  @override
  void paint(Canvas cv, Size s) {
    final span = o.hi - o.lo;
    if (span <= 0) return;
    const r = 5.0, h = 6.0;
    final w = s.width - r * 2;
    double x(double v) => r + w * ((v - o.lo) / span).clamp(0.0, 1.0);
    final cy = s.height / 2;
    final rect = Rect.fromLTRB(r, cy - h / 2, s.width - r, cy + h / 2);
    // Squared ends with soft corners, as the Home dials.
    const corner = Radius.circular(2);
    cv.drawRRect(RRect.fromRectAndRadius(rect, corner), Paint()..color = track);
    final a = x(o.mean - o.sd), b = x(o.mean + o.sd);
    cv.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(a, rect.top, b, rect.bottom), corner),
        Paint()..color = band.withValues(alpha: band.a * t));
    final at = x(o.mean) + (x(o.value) - x(o.mean)) * t;
    cv.drawCircle(Offset(at, cy), r + 2, Paint()..color = ring);
    cv.drawCircle(Offset(at, cy), r, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(StoodOutBar old) => old.t != t || old.o != o;
}
