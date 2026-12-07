// WEEKLY PLAN RESULTS: shown once when a new week starts and the last one had a
// plan. A gauge of tick marks filled by the share of goal-days met, a line by
// tier, the week's goals with their rings, and the two ways on: keep the plan
// for this week, or pick another.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../../data/plan_store.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';
import 'plan_parts.dart';
import 'plan_select_screen.dart';

/// Shows [result] once: marks the week as seen first, so a crash or a back
/// press never brings it round again.
Future<void> openWeeklyResults(BuildContext c, WeekResult result) {
  PlanStore.markResultsSeen(result.weekStart);
  return Navigator.of(c).push<void>(
    themedRoute(
      (_) => WeeklyResultsScreen(result: result),
      name: 'WeeklyResultsScreen',
    ),
  );
}

class WeeklyResultsScreen extends StatelessWidget {
  const WeeklyResultsScreen({super.key, required this.result});
  final WeekResult result;

  @override
  Widget build(BuildContext c) {
    final msg = planResultsMessage(result.fraction);
    return PlanPage(
      title: 'Weekly plan results',
      subtitle: '${result.planName} plan',
      close: true,
      topGap: S.x16 - S.half - S.x2 - S.half,
      footerSpace: PL.footerSpace + S.x16,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlanButton('Continue plan', onTap: () => Navigator.of(c).maybePop()),
          const SizedBox(height: S.x3),
          PlanButton(
            'Change my plan',
            outline: true,
            onTap: () {
              final nav = Navigator.of(c);
              nav.pushReplacement<void, void>(
                themedRoute(
                  (_) => const SelectPlanScreen(),
                  name: 'SelectPlanScreen',
                ),
              );
            },
          ),
        ],
      ),
      children: [
        const SizedBox(height: S.x4),
        Align(heightFactor: .87, child: PlanGauge(fraction: result.fraction)),
        const SizedBox(height: S.x2),
        Semantics(
          header: true,
          child: Text(msg.title, style: PL.title.copyWith(color: PL.ink)),
        ),
        const SizedBox(height: S.x1),
        Text(msg.body, style: PL.lede.copyWith(color: PL.lead)),
        const SizedBox(height: S.x4),
        const _Caret(),
        _GoalList(goals: result.goals),
      ],
    );
  }
}

/// The big arc of tick marks, filled from the left by [fraction], with the
/// figure and its caption inside.
class PlanGauge extends StatelessWidget {
  const PlanGauge({super.key, required this.fraction});
  final double fraction;

  @override
  Widget build(BuildContext c) {
    final pct = (fraction * 100).round();
    return Semantics(
      label: '$pct% of goals accomplished',
      child: SizedBox(
        width: PL.gaugeSize,
        height: PL.gaugeSize,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _GaugePaint(fraction.clamp(0.0, 1.0)),
              ),
            ),
            ExcludeSemantics(
              // At a big text size the figure shrinks to stay inside the ring.
              child: SizedBox(
                width: PL.gaugeSize * .66,
                height: PL.gaugeSize * .66,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '$pct',
                            style: PL.gaugeFigure.copyWith(color: PL.ink),
                          ),
                          const SizedBox(width: S.x1),
                          Text('%', style: PL.gaugePct.copyWith(color: PL.ink)),
                        ],
                      ),
                      const SizedBox(height: S.x3 + S.x3),
                      Text(
                        'GOALS ACCOMPLISHED',
                        style: PL.button.copyWith(color: PL.ink),
                      ),
                      const SizedBox(height: S.x4 + S.hair),
                    ],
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

class _GaugePaint extends CustomPainter {
  const _GaugePaint(this.fraction);
  final double fraction;

  static const _ticks = 96;
  static const _sweep = 264 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final ctr = size.center(Offset.zero);
    final outer = size.width / 2;
    final inner = outer * .76;
    final lit = (fraction * _ticks).round();
    final start = math.pi / 2 + (2 * math.pi - _sweep) / 2;
    for (var i = 0; i < _ticks; i++) {
      final a = start + _sweep * i / (_ticks - 1);
      final dir = Offset(math.cos(a), math.sin(a));
      // Every few ticks one runs a little shorter, as the reference's do.
      final len = outer - inner - ((i * 7) % 5) * S.half;
      final p0 = ctr + dir * outer;
      final p1 = ctr + dir * (outer - len);
      final on = i < lit;
      final col = on ? PL.gaugeDone : PL.gaugeRest;
      final paint = Paint()
        ..strokeWidth = PL.gaugeTick
        ..shader = LinearGradient(
          colors: [col, col.withValues(alpha: 0)],
          stops: const [.5, 1],
        ).createShader(Rect.fromPoints(p0, p1));
      canvas.drawLine(p0, p1, paint);
    }
  }

  @override
  bool shouldRepaint(_GaugePaint old) => old.fraction != fraction;
}

/// The point of the panel that says "this is what the figure is made of".
class _Caret extends StatelessWidget {
  const _Caret();

  @override
  Widget build(BuildContext c) => const Align(
    alignment: Alignment.center,
    child: SizedBox(
      width: S.x4,
      height: S.x2,
      child: CustomPaint(painter: _CaretPaint()),
    ),
  );
}

class _CaretPaint extends CustomPainter {
  const _CaretPaint();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close(),
    Paint()..color = PL.cardTop,
  );

  @override
  bool shouldRepaint(_CaretPaint old) => false;
}

class _GoalList extends StatelessWidget {
  const _GoalList({required this.goals});
  final List<GoalSnap> goals;

  @override
  Widget build(BuildContext c) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: PL.cardPad),
    decoration: const BoxDecoration(
      borderRadius: PL.rCard,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [PL.cardTop, PL.goalFoot],
      ),
    ),
    child: Column(
      children: [
        for (var i = 0; i < goals.length; i++) ...[
          if (i > 0)
            const SizedBox(
              height: S.hair,
              child: ColoredBox(color: PL.hairline),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    goals[i].label,
                    style: PL.goal.copyWith(color: PL.ink),
                  ),
                ),
                const SizedBox(width: S.x3),
                PlanRing(done: goals[i].done, target: goals[i].target),
              ],
            ),
          ),
        ],
        if (goals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x4),
            child: Text(
              'No goals were set.',
              style: PL.goal.copyWith(color: PL.lead),
            ),
          ),
      ],
    ),
  );
}
