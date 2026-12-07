// METRIC GOALS: the editor behind Plan Details' Metrics. One card per metric,
// the person's own 30-day average beside a stepper for this week's target,
// and a way to add the metrics not yet in the plan.

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../../data/plan_catalogue.dart';
import '../ui2.dart';
import 'plan_details_screen.dart' show PlanAddBox;
import 'plan_parts.dart';

class MetricGoalsScreen extends StatefulWidget {
  const MetricGoalsScreen({
    super.key,
    required this.goals,
    required this.series,
    required this.today,
  });
  final List<MetricGoal> goals;

  /// Metric id → day → value, for the 30-day averages.
  final Map<String, Map<String, double>> series;
  final String today;

  @override
  State<MetricGoalsScreen> createState() => _MetricGoalsScreenState();
}

class _MetricGoalsScreenState extends State<MetricGoalsScreen> {
  late final List<MetricGoal> _goals = [...widget.goals];

  double? _avg(PlanMetric m) => planAverage(widget.series[m.id], widget.today);

  void _step(int i, int dir) {
    final g = _goals[i];
    final m = planMetric(g.metric);
    if (m == null) return;
    final t = (g.target + dir * m.step).clamp(m.floor, m.ceiling).toDouble();
    setState(() => _goals[i] = g.withTarget(t));
  }

  Future<void> _add() async {
    final have = {for (final g in _goals) g.metric};
    final left = [
      for (final m in kPlanMetrics)
        if (!have.contains(m.id)) m,
    ];
    if (left.isEmpty) return;
    final pick = await AppSheet.show<PlanMetric>(
      context,
      title: 'Add metrics',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final m in left)
            Pressable(
              onTap: () => Navigator.of(context).pop(m),
              semanticLabel: m.label,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: S.x3),
                child: Row(
                  children: [
                    Icon(planMetricIcon(m.id), size: I.md, color: PL.ink),
                    const SizedBox(width: S.x3),
                    Expanded(
                      child: Text(
                        m.label,
                        style: PL.goal.copyWith(color: PL.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    setState(() => _goals.add(MetricGoal(pick.id, pick.suggest(_avg(pick)))));
  }

  @override
  Widget build(BuildContext c) {
    return PlanPage(
      title: 'Metric goals',
      topGap: S.x4 + S.hair,
      footer: PlanButton(
        'Save metrics',
        onTap: () => Navigator.of(c).pop(List<MetricGoal>.of(_goals)),
      ),
      children: [
        const SizedBox(height: S.x1),
        Semantics(
          header: true,
          child: Text(
            'Set Your Weekly Metric Goals',
            style: PL.title.copyWith(color: PL.ink),
          ),
        ),
        const SizedBox(height: S.x2),
        Text(
          'Each day that reaches the target counts toward your plan. Set '
          'the target a little above where you are now.',
          style: PL.lede.copyWith(color: PL.lead),
        ),
        const SizedBox(height: S.x6),
        for (var i = 0; i < _goals.length; i++)
          if (planMetric(_goals[i].metric) case final m?) ...[
            _MetricEditor(
              metric: m,
              target: _goals[i].target,
              avg: _avg(m),
              onStep: (d) => _step(i, d),
              onRemove: () => setState(() => _goals.removeAt(i)),
            ),
            const SizedBox(height: S.x3),
          ],
        if (_goals.length < kPlanMetrics.length)
          PlanAddBox(label: 'Add metrics', onTap: _add),
      ],
    );
  }
}

class _MetricEditor extends StatelessWidget {
  const _MetricEditor({
    required this.metric,
    required this.target,
    required this.avg,
    required this.onStep,
    required this.onRemove,
  });
  final PlanMetric metric;
  final double target;
  final double? avg;
  final ValueChanged<int> onStep;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext c) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(PL.cardPad),
      decoration: const BoxDecoration(
        borderRadius: PL.rCard,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [PL.behTop, PL.behFoot],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(planMetricIcon(metric.id), size: I.md, color: PL.ink),
              const SizedBox(width: S.x3),
              Expanded(
                child: Text(
                  metric.label.toUpperCase(),
                  style: PL.caps.copyWith(color: PL.ink),
                ),
              ),
              Pressable(
                onTap: onRemove,
                semanticLabel: 'Remove ${metric.label}',
                child: const Icon(LucideIcons.x, size: I.md, color: PL.label),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          Text(
            avg == null
                ? 'No days yet to compare with.'
                : 'Your last 30 days: ${metric.text(avg!)}',
            style: PL.cardText.copyWith(color: PL.lead),
          ),
          const SizedBox(height: S.x3),
          Row(
            children: [
              _StepButton(
                icon: LucideIcons.minus,
                label: 'Lower the target',
                onTap: () => onStep(-1),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      metric.text(target),
                      style: PL.figure.copyWith(color: PL.ink),
                    ),
                    const SizedBox(height: S.x1),
                    Text(
                      "THIS WEEK'S TARGET",
                      style: PL.kicker.copyWith(color: PL.labelOnCard),
                    ),
                  ],
                ),
              ),
              _StepButton(
                icon: LucideIcons.plus,
                label: 'Raise the target',
                onTap: () => onStep(1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: label,
    child: Container(
      width: PL.stepSize,
      height: PL.stepSize,
      decoration: const BoxDecoration(
        color: PL.dayChip,
        borderRadius: PL.rSlot,
      ),
      child: Icon(icon, size: I.md, color: PL.ink),
    ),
  );
}
