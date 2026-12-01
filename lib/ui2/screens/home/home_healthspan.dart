// The Healthspan Update card in Home's deck: shown when a new Locus Age week
// is ready and the person has not opened it yet. Its picture is a fixed
// gauge (a fading arc of bars, one lit violet-to-blue with a marker under
// it), read off the reference.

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
  );
}

/// The card's picture, as the reference draws it: fourteen bars on a shallow
/// arc, fading at both ends, the sixth lit violet to blue with a marker under
/// it. A picture, not a reading: the Locus Age screen carries the pace.
class HealthspanGauge extends StatelessWidget {
  const HealthspanGauge({super.key});

  @override
  Widget build(BuildContext c) => SizedBox(
        width: S.x16 + S.x10,
        height: S.x12 + S.x2,
        child: CustomPaint(painter: _GaugePaint()),
      );
}

const int _bars = 14;
const int _lit = 5;

class _GaugePaint extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    // The bars stand round a drum seen from the front: spaced by the sine of
    // their angle, so they crowd and shorten toward the ends, and fade there.
    const reach = 1.25; // radians either side of the front
    final half = s.width * .47;
    final cx = s.width / 2;
    final w = s.width * .052;
    final mid = s.height * .46;
    final tall = s.height * .44;
    for (var i = 0; i < _bars; i++) {
      final a = -reach + 2 * reach * i / (_bars - 1);
      final x = cx + half * math.sin(a);
      final depth = math.cos(a); // 1 at the front, small at the ends
      if (i == _lit) {
        final h = s.height * .66;
        final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, mid), width: w * 1.25, height: h),
          Radius.circular(w),
        );
        canvas.drawRRect(
          r.inflate(w * .22),
          Paint()..color = HS.outline,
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
        final top = mid + h / 2 + s.height * .07;
        final t = s.height * .09;
        canvas.drawPath(
          Path()
            ..moveTo(x, top)
            ..lineTo(x + t * .95, top + t)
            ..lineTo(x - t * .95, top + t)
            ..close(),
          Paint()..color = HS.marker,
        );
        continue;
      }
      final h = tall * (.62 + .38 * depth);
      final fade = depth > .55 ? 1.0 : .25 + .75 * depth / .55;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x, mid + (1 - depth) * s.height * .04),
            width: w * (.7 + .3 * depth),
            height: h,
          ),
          Radius.circular(w / 2),
        ),
        Paint()..color = HS.bar.withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePaint o) => false;
}
