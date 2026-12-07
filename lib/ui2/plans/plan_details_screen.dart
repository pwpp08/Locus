// PLAN DETAILS: the plan's name and what it is for, then its metric goals (your
// 30-day average beside this week's target), its behavior goals and its
// activity goals, and START PLAN pinned to the foot. Every section's EDIT goes
// to the editor for it. Opened to start a plan, or (with [editing]) to change
// the one in force.

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../../data/day_label.dart';
import '../../data/plan_catalogue.dart';
import '../../data/plan_store.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../activity/catalogue.dart' show activityByName, kUnknownActivityIcon;
import '../screens/home_screen.dart' show repoOf;
import '../ui2.dart';
import 'plan_activities_screen.dart';
import 'plan_behavior_screen.dart';
import 'plan_data.dart';
import 'plan_metrics_screen.dart';
import 'plan_overview_screen.dart';
import 'plan_parts.dart';

class PlanDetailsScreen extends StatefulWidget {
  const PlanDetailsScreen({
    super.key,
    required this.plan,
    this.suggest = false,
    this.editing = false,
    this.now,
    this.inputs,
  });

  /// The plan as offered (or as it stands, when [editing]).
  final WeeklyPlan plan;

  /// Set each metric's target from the person's own 30 days, a modest step up.
  final bool suggest;

  /// Changing the plan in force: SAVE PLAN keeps the day it began.
  final bool editing;
  final DateTime? now;

  /// The days the figures are read from; read from the repository when null.
  final PlanInputs? inputs;

  @override
  State<PlanDetailsScreen> createState() => _PlanDetailsScreenState();
}

class _PlanDetailsScreenState extends State<PlanDetailsScreen> {
  late WeeklyPlan _plan = widget.plan;
  PlanInputs _in = const PlanInputs();
  late final String _today = todayLabel(widget.now);
  bool _suggested = false;

  @override
  void initState() {
    super.initState();
    if (widget.inputs != null) {
      _in = widget.inputs!;
      _applySuggestions();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    final got = await loadPlanInputs(
      repo,
      _plan,
      from: planShift(_today, -30),
      to: _today,
      today: _today,
    );
    if (!mounted) return;
    setState(() => _in = got);
    _applySuggestions();
  }

  /// A modest step up from the person's own 30 days, once.
  void _applySuggestions() {
    if (!widget.suggest || _suggested || !mounted) return;
    _suggested = true;
    setState(
      () => _plan = _plan.copyWith(
        metrics: [
          for (final g in _plan.metrics)
            if (planMetric(g.metric) case final m?)
              g.withTarget(m.suggest(planAverage(_in.series[m.id], _today)))
            else
              g,
        ],
      ),
    );
  }

  /// A metric added later has no series loaded yet.
  Future<void> _reloadSeries() async {
    if (widget.inputs != null) return;
    final repo = repoOf(context);
    final got = await loadPlanInputs(
      repo,
      _plan,
      from: planShift(_today, -30),
      to: _today,
      today: _today,
    );
    if (mounted) setState(() => _in = got);
  }

  Future<void> _editMetrics() async {
    final next = await Navigator.of(context).push<List<MetricGoal>>(
      themedRoute(
        (_) => MetricGoalsScreen(
          goals: _plan.metrics,
          series: _in.series,
          today: _today,
        ),
        name: 'MetricGoalsScreen',
      ),
    );
    if (next == null || !mounted) return;
    setState(() => _plan = _plan.copyWith(metrics: next));
    await _reloadSeries();
  }

  Future<void> _editBehaviors() async {
    final next = await Navigator.of(context).push<List<BehaviorGoal>>(
      themedRoute(
        (_) => BehaviorGoalScreen(
          goals: _plan.behaviors,
          today: _today,
          inputs: widget.inputs,
        ),
        name: 'BehaviorGoalScreen',
      ),
    );
    if (next == null || !mounted) return;
    setState(() => _plan = _plan.copyWith(behaviors: next));
  }

  Future<void> _editActivities() async {
    final next = await Navigator.of(context).push<List<ActivityGoal>>(
      themedRoute(
        (_) => ActivityGoalsScreen(goals: _plan.activities),
        name: 'ActivityGoalsScreen',
      ),
    );
    if (next == null || !mounted) return;
    setState(() => _plan = _plan.copyWith(activities: next));
  }

  void _start() {
    final nav = Navigator.of(context);
    if (widget.editing) {
      final old = PlanStore.active();
      PlanStore.setActive(ActivePlan(_plan, old?.startedOn ?? _today));
      PlanStore.addToJournal([for (final b in _plan.behaviors) b.key]);
      nav.pop(true);
      return;
    }
    PlanStore.start(_plan, _today);
    nav.pushAndRemoveUntil<void>(
      themedRoute(
        (_) => PlanOverviewScreen(now: widget.now),
        name: 'PlanOverviewScreen',
      ),
      (r) => r.isFirst,
    );
  }

  void _about(String key) {
    final q = planBehaviorQuestion(key, _in.custom);
    AppSheet.show<void>(
      context,
      title: planBehaviorName(key, _in.custom),
      child: Text(q, style: PL.lede.copyWith(color: PL.lead)),
    );
  }

  Future<void> _rename() async {
    if (_plan.id != 'custom') return;
    final ctl = TextEditingController(text: _plan.name);
    final name = await AppSheet.show<String>(
      context,
      title: 'Plan name',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppField(
            label: 'Name',
            controller: ctl,
            textInputAction: TextInputAction.done,
          ),
          const SizedBox(height: S.x4),
          BigButton('Save', onTap: () => Navigator.of(context).pop(ctl.text)),
        ],
      ),
    );
    ctl.dispose();
    final n = name?.trim() ?? '';
    if (n.isNotEmpty && mounted) {
      setState(() => _plan = _plan.copyWith(name: n));
    }
  }

  @override
  Widget build(BuildContext c) {
    final custom = _in.custom;
    final big = bigText(c);
    return PlanPage(
      title: 'Plan details',
      gutter: PL.gutterDetails,
      footer: PlanButton(
        widget.editing ? 'Save plan' : 'Start plan',
        onTap: _plan.isEmpty ? null : _start,
      ),
      children: [
        const SizedBox(height: S.x1),
        Pressable(
          onTap: _plan.id == 'custom' ? _rename : null,
          semanticLabel: _plan.id == 'custom' ? 'Rename plan' : null,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(_plan.name, style: PL.title.copyWith(color: PL.ink)),
          ),
        ),
        const SizedBox(height: S.x2),
        Text(_plan.description, style: PL.lede.copyWith(color: PL.lead)),
        PlanSectionHead(
          'Metrics',
          count: _plan.metrics.length,
          onEdit: _editMetrics,
          top: S.x8,
        ),
        if (_plan.metrics.isEmpty)
          _EmptySlot(
            title: 'Select your metrics',
            action: 'Add metrics',
            onTap: _editMetrics,
          )
        else ...[
          const Padding(
            padding: EdgeInsets.only(top: S.x1, bottom: S.x2),
            child: PlanLegend(),
          ),
          for (final g in _plan.metrics)
            if (planMetric(g.metric) case final m?) ...[
              _MetricCard(
                metric: m,
                target: g.target,
                avg: planAverage(_in.series[m.id], _today),
              ),
              const SizedBox(height: S.x3),
            ],
        ],
        PlanSectionHead(
          'Behaviors',
          count: _plan.behaviors.length,
          onEdit: _editBehaviors,
          top: S.x6 - S.hair,
        ),
        if (_plan.behaviors.isEmpty)
          _EmptySlot(
            title: 'Select your behaviors',
            action: 'Add behaviors',
            onTap: _editBehaviors,
          )
        else
          for (final b in _plan.behaviors) ...[
            _GoalRow(
              name: planBehaviorName(b.key, custom),
              info: () => _about(b.key),
              value: b.avoid ? 'Avoid ${_days(b.days)}' : _days(b.days),
              stacked: big,
            ),
            const SizedBox(height: S.x3),
          ],
        PlanSectionHead(
          'Activities',
          count: _plan.activities.length,
          onEdit: _editActivities,
          top: S.x3 + S.hair,
        ),
        if (_plan.activities.isEmpty)
          _EmptySlot(
            title: 'Select your activities',
            action: 'Add activities',
            onTap: _editActivities,
          )
        else
          for (final a in _plan.activities) ...[
            _GoalRow(
              name: planActivityName(a.type),
              icon:
                  activityByName(a.type)?.icon ??
                  (a.type == kNapGoal ? LucideIcons.bed : kUnknownActivityIcon),
              value: _days(a.days),
              stacked: big,
            ),
            const SizedBox(height: S.x3),
          ],
      ],
    );
  }
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

/// A metric's card: your 30-day average, a run of chevrons, this week's target.
class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.metric,
    required this.target,
    required this.avg,
  });
  final PlanMetric metric;
  final double target;
  final double? avg;

  @override
  Widget build(BuildContext c) {
    final tier = avg == null ? null : metric.tierOf(avg!);
    return PlanCard(
      pad: const EdgeInsets.fromLTRB(
        PL.cardPad,
        S.x4,
        PL.cardPad,
        S.x4 + S.hair,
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
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PL.caps.copyWith(color: PL.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x4 + S.x1),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Figure(
                  value: avg == null ? null : metric.number(avg!),
                  unit: avg == null ? '' : _unitOf(metric),
                  label: '30-day avg.',
                  color: planTierColor(tier),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: S.x1),
                child: SizedBox(
                  width: PL.chevW,
                  height: PL.chevH,
                  child: CustomPaint(painter: PlanChevrons()),
                ),
              ),
              Expanded(
                child: _Figure(
                  value: metric.number(target),
                  unit: _unitOf(metric),
                  label: "This week's target",
                  color: PL.ink,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _unitOf(PlanMetric m) => switch (m.unit) {
  PlanUnit.percent => '%',
  PlanUnit.measure => ' ${m.suffix}',
  _ => '',
};

class _Figure extends StatelessWidget {
  const _Figure({
    required this.value,
    required this.unit,
    required this.label,
    required this.color,
  });
  final String? value;
  final String unit, label;
  final Color color;

  @override
  Widget build(BuildContext c) => Column(
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(value ?? '--', style: PL.figure.copyWith(color: color)),
            if (unit.isNotEmpty)
              Text(unit, style: PL.figureUnit.copyWith(color: color)),
          ],
        ),
      ),
      const SizedBox(height: S.x1 + S.half),
      Text(
        label.toUpperCase(),
        textAlign: TextAlign.center,
        style: PL.kicker.copyWith(
          color: color == PL.ink ? PL.ink : PL.labelOnCard,
        ),
      ),
    ],
  );
}

/// The ">>>" between the two numbers: three chevrons from dim to bright.
class PlanChevrons extends CustomPainter {
  const PlanChevrons();

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final w = size.width / 3;
    for (var i = 0; i < 3; i++) {
      final x = i * w;
      final p = Paint()
        ..color = Color.lerp(PL.chevDim, PL.chevBright, i / 2)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = S.half + S.hair / 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
        Path()
          ..moveTo(x + w * .2, h * .08)
          ..lineTo(x + w * .78, h / 2)
          ..lineTo(x + w * .2, h * .92),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(PlanChevrons old) => false;
}

/// A goal on a line: its name, and how often.
class _GoalRow extends StatelessWidget {
  const _GoalRow({
    required this.name,
    required this.value,
    this.info,
    this.icon,
    this.stacked = false,
  });
  final String name, value;
  final VoidCallback? info;
  final IconData? icon;

  /// At a big text size the value goes under the name.
  final bool stacked;

  @override
  Widget build(BuildContext c) {
    final label = Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: I.md, color: PL.ink),
          const SizedBox(width: S.x3),
        ],
        Flexible(
          child: Text(
            name.toUpperCase(),
            style: PL.caps.copyWith(color: PL.ink),
          ),
        ),
        if (info != null) ...[
          const SizedBox(width: S.x2),
          PlanInfoMark(onTap: info, size: I.md),
        ],
      ],
    );
    final val = Text(
      value.toUpperCase(),
      textAlign: TextAlign.end,
      style: PL.caps.copyWith(color: PL.rowValue),
    );
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: PL.rowH),
      padding: const EdgeInsets.symmetric(
        horizontal: PL.cardPad,
        vertical: S.x3,
      ),
      decoration: const BoxDecoration(
        color: PL.rowCard,
        borderRadius: PL.rCard,
      ),
      alignment: Alignment.center,
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label,
                const SizedBox(height: S.x1),
                val,
              ],
            )
          : Row(
              children: [
                Expanded(child: label),
                const SizedBox(width: S.x3),
                val,
              ],
            ),
    );
  }
}

/// "SELECT YOUR ACTIVITIES" over a "+ ADD ACTIVITIES" box.
class _EmptySlot extends StatelessWidget {
  const _EmptySlot({
    required this.title,
    required this.action,
    required this.onTap,
  });
  final String title, action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(
      PL.cardPad - S.half,
      S.x4,
      PL.cardPad - S.half,
      S.x3,
    ),
    decoration: const BoxDecoration(color: PL.rowCard, borderRadius: PL.rCard),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: S.x1),
          child: Text(
            title.toUpperCase(),
            style: PL.caps.copyWith(color: PL.ink),
          ),
        ),
        const SizedBox(height: S.x3),
        PlanAddBox(label: action, onTap: onTap, color: PL.slot),
      ],
    ),
  );
}

/// "+ ADD ACTIVITIES": the soft box that adds to a list.
class PlanAddBox extends StatelessWidget {
  const PlanAddBox({
    super.key,
    required this.label,
    required this.onTap,
    this.color,
  });
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: label,
    child: Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: PL.slotH),
      padding: const EdgeInsets.symmetric(vertical: S.x2),
      decoration: BoxDecoration(
        color: color ?? PL.addBox,
        borderRadius: PL.rSlot,
      ),
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(LucideIcons.plus, size: I.md, color: PL.ink),
          const SizedBox(width: S.x3),
          Flexible(
            child: Text(
              label.toUpperCase(),
              style: PL.caps.copyWith(color: PL.ink),
            ),
          ),
        ],
      ),
    ),
  );
}
