// The Healthspan Update card in Home's deck: shown when a new Locus Age week
// is ready and the person has not opened it yet. Its picture is the pace
// gauge (a fading arc of bars, this week's pace lit violet-to-blue with a
// marker under it) and its badge wears the healthspan glyph (a ring open at
// the top around a down-up-down stroke), both read off the reference.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../state/prefs.dart';
import '../../theme.dart';
import '../locus_age.dart' show finishedSaturdays;
import '../trend_view.dart' show TrendLoader;
import 'home_daily_cards.dart';

/// The last finished Locus Age week the person has opened (its Saturday).
const String kLocusAgeSeenWeekPref = 'locus_age.seen_week';

/// Called when the Locus Age screen opens: this week's update is seen.
void markLocusAgeWeekSeen(String today) =>
    Prefs.setString(kLocusAgeSeenWeekPref, finishedSaturdays(today, 1).first);

/// The card, or null when there is no finished week with a Locus Age yet or
/// the person already opened this one.
Future<DailyCard?> healthspanCard(TrendLoader loader, String today) async {
  final week = finishedSaturdays(today, 1).first;
  if (Prefs.getString(kLocusAgeSeenWeekPref, '') == week) return null;
  final r = await loader.whoopAge(asOf: week);
  if (r.whoopAge == null) return null;
  return DailyCard(
    DailyCardKind.healthspan,
    'Healthspan Update',
    'Your Locus Age is ready to view. See how you’re progressing '
        'towards a healthier you.',
    pace: r.pace,
  );
}

/// The pace gauge: thirteen bars on a shallow arc, fading at the ends, the
/// bar for [pace] (−1× to 3×) lit and marked. Null pace lights none.
class HealthspanGauge extends StatelessWidget {
  final double? pace;
  const HealthspanGauge(this.pace, {super.key});

  @override
  Widget build(BuildContext c) => SizedBox(
        width: S.x16 + S.x6,
        height: S.x12 + S.x1,
        child: CustomPaint(painter: _GaugePaint(pace)),
      );
}

const int _bars = 13;

/// The bar [pace] lights: −1× at the left end, 3× at the right.
int healthspanBarOf(double pace) =>
    (((pace + 1) / 4) * (_bars - 1)).round().clamp(0, _bars - 1);

class _GaugePaint extends CustomPainter {
  final double? pace;
  _GaugePaint(this.pace);

  @override
  void paint(Canvas canvas, Size s) {
    final step = s.width / _bars;
    final w = step * .55;
    final lit = pace == null ? -1 : healthspanBarOf(pace!);
    final mid = s.height * .42;
    final tall = s.height * .62;
    for (var i = 0; i < _bars; i++) {
      final d = (i - (_bars - 1) / 2).abs() / ((_bars - 1) / 2);
      final x = step * (i + .5);
      if (i == lit) {
        final h = tall * 1.3;
        final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, mid), width: w * 1.15, height: h),
          Radius.circular(w),
        );
        canvas.drawRRect(
          r,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [HS.paceTop, HS.paceFoot],
            ).createShader(r.outerRect),
        );
        // The marker under it.
        final top = mid + h / 2 + s.height * .06;
        final t = s.height * .1;
        canvas.drawPath(
          Path()
            ..moveTo(x, top)
            ..lineTo(x + t * .8, top + t)
            ..lineTo(x - t * .8, top + t)
            ..close(),
          Paint()..color = HS.marker,
        );
        continue;
      }
      // Shorter toward the ends, and the last three fade out.
      final h = tall * (1 - .3 * d * d);
      final fade = d > .65 ? 1 - (d - .65) / .35 * .75 : 1.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, mid), width: w, height: h),
          Radius.circular(w / 2),
        ),
        Paint()..color = HS.bar.withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePaint o) => o.pace != pace;
}

/// The healthspan glyph for the deck's badge: a ring with a gap at the top
/// and, inside, a stroke down, up and down again.
class HealthspanGlyph extends StatelessWidget {
  final Color color;
  final double size;
  const HealthspanGlyph({super.key, required this.color, this.size = I.md});

  @override
  Widget build(BuildContext c) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _GlyphPaint(color)),
      );
}

class _GlyphPaint extends CustomPainter {
  final Color color;
  _GlyphPaint(this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final u = s.width;
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * .055
      ..strokeCap = StrokeCap.round;
    // The ring, open for about a twelfth of the way round, just left of top.
    final c = Offset(u / 2, u / 2);
    final rad = u * .44;
    const gap = math.pi / 6;
    canvas.drawArc(Rect.fromCircle(center: c, radius: rad),
        -math.pi / 2 + gap * .15, 2 * math.pi - gap, false, pen);
    // The stroke: down from upper left, up, and down to lower right.
    canvas.drawPath(
      Path()
        ..moveTo(u * .27, u * .35)
        ..lineTo(u * .35, u * .52)
        ..moveTo(u * .35, u * .68)
        ..lineTo(u * .49, u * .36)
        ..lineTo(u * .66, u * .67),
      pen,
    );
  }

  @override
  bool shouldRepaint(_GlyphPaint o) => o.color != color;
}
