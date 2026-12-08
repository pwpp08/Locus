// The full-screen popup for a new streak milestone: the new flame blooms in,
// the count rolls up to the milestone, then the fire idles.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show HapticFeedback;

import '../../compute/day_streak.dart';
import '../../state/prefs.dart';
import '../ui2.dart';
import 'day_streak_share.dart';
import 'streak_flame.dart';
import 'streak_flame_life.dart';

/// What to do about [s] given the last milestone celebrated ([stored], -1 when
/// nothing has been stored yet): the value to store, and whether to show.
({int store, bool show}) streakCelebration(int stored, DayStreak s) {
  // A frozen streak is not a thing to celebrate; leave the record alone.
  if (s.frozen) return (store: stored, show: false);
  final m = milestoneReached(s.current);
  // First run: whatever is already reached is old news.
  if (stored < 0) return (store: m, show: false);
  // The streak restarted, so its milestones are new again.
  if (m < stored) return (store: m, show: false);
  return (store: m, show: m > stored);
}

/// Shows the milestone popup over [context] when [s] has reached one that has
/// not been celebrated yet. Safe to call on every load.
void celebrateStreak(BuildContext context, DayStreak s) {
  final r = streakCelebration(Prefs.getInt(Prefs.streakCelebrated, -1), s);
  final m = milestoneReached(s.current);
  if (r.show) {
    // Only over a page that is in front; try again at the next load otherwise.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    Prefs.setInt(Prefs.streakCelebrated, r.store);
    Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => StreakMilestoneScreen(streak: s, milestone: m),
    ));
  } else if (r.store != Prefs.getInt(Prefs.streakCelebrated, -1)) {
    Prefs.setInt(Prefs.streakCelebrated, r.store);
  }
}

class StreakMilestoneScreen extends StatefulWidget {
  const StreakMilestoneScreen(
      {super.key, required this.streak, required this.milestone});

  final DayStreak streak;
  final int milestone;

  @override
  State<StreakMilestoneScreen> createState() => _StreakMilestoneState();
}

// Seconds of the entrance.
const _bloomEnd = 1.0, _countFrom = .35, _countEnd = 1.8;
const _textFrom = 1.3, _buttonFrom = 1.7, _fadeLen = .5;

double _ramp(double t, double from, double len) =>
    ((t - from) / len).clamp(0.0, 1.0);

class _StreakMilestoneState extends State<StreakMilestoneScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((d) {
    _t.value = d.inMicroseconds / Duration.microsecondsPerSecond;
    if (!_landed && _t.value >= _countEnd) {
      _landed = true;
      HapticFeedback.mediumImpact();
    }
  });
  bool _landed = false;
  final _t = ValueNotifier<double>(0);
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = !Motion.enabled(context);
    if (_still) {
      _ticker.stop();
      _t.value = 99;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final tier = FlameTier.of(widget.milestone);
    final ty = SKType.gold;
    final size = MediaQuery.sizeOf(c);
    // The flame is the hero: about 200 wide, never more than 38 % of the page.
    final h = math.min(200 / tier.aspect, size.height * .38);
    final fw = h * tier.aspect;
    final tone = switch (tier) {
      FlameTier.gold => FlamePal.gold.glow,
      FlameTier.blue => FlamePal.blue.glow,
      _ => SK.fireHi,
    };
    final spark = switch (tier) {
      FlameTier.gold => FlamePal.gold.rim,
      FlameTier.blue => FlamePal.blue.rim,
      _ => SK.fireTip,
    };
    final kind = switch (tier) {
      FlameTier.gold => _Spark.glint,
      FlameTier.blue => _Spark.dot,
      FlameTier.ice => _Spark.crystal,
      _ => _Spark.dot,
    };
    final bottom = MediaQuery.paddingOf(c).bottom;
    final m = widget.milestone;
    return Scaffold(
      backgroundColor: SK.skyOrangeLow,
      body: Semantics(
        label: '$m day streak. New milestone unlocked.',
        child: AnimatedBuilder(
          animation: _t,
          builder: (c, _) {
            final t = _t.value;
            final bloom = Curves.easeOutCubic.transform(_ramp(t, 0, _bloomEnd));
            // The glow swells past its resting strength, then settles.
            final swell = math.sin(_ramp(t, 0, 1.6) * math.pi) * .25;
            final count = Curves.easeOutCubic
                .transform(_ramp(t, _countFrom, _countEnd - _countFrom));
            final shown = (m * count).round();
            return Container(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -.2),
                  radius: 1.0,
                  colors: [
                    Color.lerp(SK.skyOrangeLow, tone,
                        ((.22 + swell) * bloom).clamp(0.0, 1.0))!,
                    SK.skyOrangeLow,
                  ],
                ),
              ),
              child: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: fw,
                                height: h,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Positioned(
                                      left: -fw * .7,
                                      right: -fw * .7,
                                      top: -h * .3,
                                      bottom: -h * .1,
                                      child: CustomPaint(
                                        painter: _FxPainter(
                                          t: t,
                                          tone: tone,
                                          spark: spark,
                                          kind: kind,
                                          fw: fw,
                                          h: h,
                                          lift: h * .3,
                                        ),
                                      ),
                                    ),
                                    Opacity(
                                      opacity: bloom,
                                      child: Transform.scale(
                                        scale: .6 + .4 * bloom,
                                        child: FlameLife(tier: tier, height: h),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: S.x6),
                              Opacity(
                                opacity: _ramp(t, .15, .4),
                                child: MediaQuery(
                                  data: MediaQuery.of(c).copyWith(
                                      textScaler: TextScaler.noScaling),
                                  child: Text('$shown',
                                      style:
                                          ty.heroNum.copyWith(color: SK.ink)),
                                ),
                              ),
                              SizedBox(height: ty.capGap),
                              Opacity(
                                opacity: _ramp(t, _textFrom - .3, _fadeLen),
                                child: Text('DAY STREAK',
                                    style: ty.heroCap.copyWith(color: SK.ink)),
                              ),
                              const SizedBox(height: S.x4),
                              Opacity(
                                opacity: _ramp(t, _textFrom, _fadeLen),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: S.x8),
                                  child: Text(
                                    'New milestone unlocked. Keep it going.',
                                    textAlign: TextAlign.center,
                                    style: F.body.copyWith(
                                        color: SK.ink.withValues(alpha: .8)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Opacity(
                      opacity: _ramp(t, _buttonFrom, _fadeLen),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                            S.x4, 0, S.x4, bottom > 0 ? S.x2 : S.x4),
                        child: Column(
                          children: [
                            BigButton('Continue',
                                onTap: () => Navigator.of(c).maybePop()),
                            const SizedBox(height: S.x2),
                            BigButton('Share',
                                outline: true,
                                onTap: () =>
                                    showDayStreakShare(c, widget.streak)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

enum _Spark { dot, glint, crystal }

/// One soft ring when the number lands, and a few sparks rising behind the
/// flame for about a second and a half. Draws nothing before its time.
class _FxPainter extends CustomPainter {
  const _FxPainter({
    required this.t,
    required this.tone,
    required this.spark,
    required this.kind,
    required this.fw,
    required this.h,
    required this.lift,
  });

  final double t, fw, h, lift;
  final Color tone, spark;
  final _Spark kind;

  static const _n = 26;

  @override
  void paint(Canvas canvas, Size size) {
    final o = Offset(size.width / 2, lift + h / 2);
    // The ring, from the flame outward.
    final r = _ramp(t, _countEnd, 1.0);
    if (r > 0 && r < 1) {
      final e = Curves.easeOutCubic.transform(r);
      canvas.drawCircle(
        o,
        fw * .5 + (h * .5 + S.x4 - fw * .5) * e,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = S.x1 * (1 - e) + S.x1 / 2
          ..color = tone.withValues(alpha: .7 * (1 - r)),
      );
    }
    // The sparks: each its own start, drift and size, from fixed arithmetic.
    for (var i = 0; i < _n; i++) {
      final start = .4 + i * .045;
      final u = _ramp(t, start, 1.2);
      if (u <= 0 || u >= 1) continue;
      final f = (i * 0.618034) % 1.0;
      final g = (i * 0.414214 + .3) % 1.0;
      final x = o.dx + (f - .5) * fw * .95 + math.sin(u * 3 + i) * S.x2;
      final y = o.dy + h * .28 - u * h * (.7 + .3 * g);
      final a = math.sin(u * math.pi);
      final rad = S.half * 3 + S.x1 * g;
      final paint = Paint()..color = spark.withValues(alpha: .9 * a);
      switch (kind) {
        case _Spark.dot:
          canvas.drawCircle(Offset(x, y), rad, paint);
        case _Spark.glint:
          final k = rad * 2.2;
          canvas.drawPath(
            Path()
              ..moveTo(x, y - k)
              ..quadraticBezierTo(x + rad * .3, y - rad * .3, x + k, y)
              ..quadraticBezierTo(x + rad * .3, y + rad * .3, x, y + k)
              ..quadraticBezierTo(x - rad * .3, y + rad * .3, x - k, y)
              ..quadraticBezierTo(x - rad * .3, y - rad * .3, x, y - k)
              ..close(),
            paint,
          );
        case _Spark.crystal:
          final k = rad * 1.8;
          canvas.drawPath(
            Path()
              ..moveTo(x, y - k)
              ..lineTo(x + k * .6, y)
              ..lineTo(x, y + k)
              ..lineTo(x - k * .6, y)
              ..close(),
            paint,
          );
      }
    }
  }

  @override
  bool shouldRepaint(_FxPainter old) => old.t != t;
}
