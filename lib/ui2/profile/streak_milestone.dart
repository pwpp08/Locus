// The popup for a new streak milestone. It lies over Home, which stays visible
// behind a heavy scrim (no blur: the glass budget is for the tab bar): the new flame blooms in, the count rolls up to the
// milestone, the card shows the way to the next one, then the fire idles.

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
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: Motion.base,
      reverseTransitionDuration: Motion.base,
      pageBuilder: (_, _, _) =>
          StreakMilestoneScreen(streak: s, milestone: m),
      transitionsBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a, child: child),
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
const _textFrom = 1.1, _cardFrom = 1.4, _buttonFrom = 1.7, _fadeLen = .5;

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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Motion.enabled(context)) {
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
    final size = MediaQuery.sizeOf(c);
    // The emblem: about 170 tall, never more than 22 % of the screen.
    final h = math.min(170.0, size.height * .22);
    final fw = h * tier.aspect;
    final tone = switch (tier) {
      FlameTier.gold => FlamePal.gold.glow,
      FlameTier.blue => FlamePal.blue.glow,
      _ => SK.fireHi,
    };
    final sparkTone = switch (tier) {
      FlameTier.gold => FlamePal.gold.rim,
      FlameTier.blue => FlamePal.blue.rim,
      _ => SK.fireTip,
    };
    final accent = _accent(tier);
    final kind = switch (tier) {
      FlameTier.gold => _Spark.glint,
      FlameTier.blue => _Spark.dot,
      FlameTier.ice => _Spark.crystal,
      _ => _Spark.dot,
    };
    final m = widget.milestone;
    final bottom = MediaQuery.paddingOf(c).bottom;
    final key = SK.ink.withValues(alpha: .8);
    return Semantics(
      label: '$m day streak. New milestone unlocked.',
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Home, dimmed hard behind.
            ColoredBox(color: SK.ground.withValues(alpha: .8)),
            SafeArea(
              bottom: false,
              child: SingleChildScrollView(
                reverse: true,
                padding: EdgeInsets.fromLTRB(
                    S.x4, S.x4, S.x4, bottom > 0 ? S.x2 + bottom : S.x4),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      minHeight: size.height -
                          MediaQuery.paddingOf(c).top -
                          S.x4 -
                          (bottom > 0 ? S.x2 + bottom : S.x4)),
                  child: AnimatedBuilder(
                    animation: _t,
                    builder: (c, _) {
                      final t = _t.value;
                      final bloom =
                          Curves.easeOutCubic.transform(_ramp(t, 0, _bloomEnd));
                      final count = Curves.easeOutCubic.transform(
                          _ramp(t, _countFrom, _countEnd - _countFrom));
                      final shown = (m * count).round();
                      return Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // The flame, centred, with room above for its tips
                          // and sparks; the count sits under it.
                          const SizedBox(height: S.x8),
                          Center(
                            child: SizedBox(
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
                                        spark: sparkTone,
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
                                      alignment: Alignment.bottomCenter,
                                      child: FlameLife(tier: tier, height: h),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: S.x3),
                          Opacity(
                            opacity: _ramp(t, .15, .4),
                            child: MediaQuery(
                              data: MediaQuery.of(c)
                                  .copyWith(textScaler: TextScaler.noScaling),
                              child: Text(
                                '$shown',
                                textAlign: TextAlign.center,
                                style: SK.heroNum.copyWith(color: SK.ink),
                              ),
                            ),
                          ),
                          const SizedBox(height: S.x4),
                          Opacity(
                            opacity: _ramp(t, _textFrom, _fadeLen),
                            child: Column(
                              children: [
                                Text('$m Day Streak',
                                    textAlign: TextAlign.center,
                                    style: SK.title.copyWith(
                                        color: SK.ink,
                                        fontWeight: FontWeight.w400)),
                                const SizedBox(height: S.x2),
                                Text.rich(
                                  textAlign: TextAlign.center,
                                  TextSpan(
                                    style: F.body.copyWith(
                                        color: key,
                                        fontWeight: FontWeight.w400,
                                        letterSpacing: 0),
                                    children: [
                                      const TextSpan(text: "You've worn your band "),
                                      TextSpan(
                                        text: '$m days in a row',
                                        style: TextStyle(
                                            color: SK.ink,
                                            fontWeight: FontWeight.w700),
                                      ),
                                      const TextSpan(text: '.'),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: S.x5),
                          Opacity(
                            opacity: _ramp(t, _cardFrom, _fadeLen),
                            child: _NextCard(
                                streak: widget.streak, accent: accent),
                          ),
                          const SizedBox(height: S.x5),
                          Opacity(
                            opacity: _ramp(t, _buttonFrom, _fadeLen),
                            child: Row(
                              children: [
                                Expanded(
                                  child: BigButton('Close',
                                      outline: true,
                                      slim: true,
                                      onTap: () =>
                                          Navigator.of(c).maybePop()),
                                ),
                                const SizedBox(width: S.x3),
                                Expanded(
                                  child: BigButton('Share',
                                      slim: true,
                                      onTap: () => showDayStreakShare(
                                          c, widget.streak)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The colour of the count and the bar for [tier]: amber for the orange
/// flames, then the gold, blue and ice ones' own light.
Color _accent(FlameTier tier) => switch (tier) {
      FlameTier.gold => FlamePal.gold.rim,
      FlameTier.blue => FlamePal.blue.rim,
      FlameTier.ice => SK.iceRim,
      _ => SK.spark,
    };

/// The way to the next milestone: its flame, "30/60", the days left and a
/// thin bar.
class _NextCard extends StatelessWidget {
  const _NextCard({required this.streak, required this.accent});

  final DayStreak streak;
  final Color accent;

  @override
  Widget build(BuildContext c) {
    final next = streak.nextMilestone;
    final left = streak.daysToNext;
    final frac = (streak.current / next).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(S.x4),
      decoration: BoxDecoration(
        color: SK.card,
        borderRadius: SK.rCard,
        border: Border.all(color: SK.hairline, width: S.hair),
      ),
      child: Row(
        children: [
          Container(
            width: S.x12 + S.x2,
            height: S.x12 + S.x2,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: SK.ground,
              borderRadius: R.rLg,
            ),
            child: StreakFlame(
                size: S.x10, tier: FlameTier.of(next), glow: true),
          ),
          const SizedBox(width: S.x4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(
                  TextSpan(
                    style: F.head.copyWith(
                        fontWeight: FontWeight.w700, letterSpacing: 0),
                    children: [
                      TextSpan(
                          text: '${streak.current}',
                          style: TextStyle(color: accent)),
                      TextSpan(
                          text: '/$next', style: TextStyle(color: SK.ink)),
                    ],
                  ),
                ),
                const SizedBox(height: S.x1),
                Text(
                  '$left more ${left == 1 ? 'day' : 'days'} until your next '
                  'milestone',
                  style: SK.cardBody.copyWith(color: SK.sub),
                ),
                const SizedBox(height: S.x3),
                ClipRRect(
                  borderRadius: R.rPill,
                  child: SizedBox(
                    height: S.x1,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: SK.track),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: frac,
                          child: ColoredBox(color: accent),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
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
