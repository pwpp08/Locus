// PLAN OVERVIEW: the week of the plan in force. A week navigator over the weeks
// since it began, the plan itself, My Progress (goal-days met over goal-days
// asked for), and a card for each goal: a metric's days as circles over a bar
// chart with the goal drawn across it, a behavior's or an activity's days as
// a row of circles. Measured off the user's reference.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../../data/day_label.dart';
import '../../data/journal_fields.dart' show JournalFieldSpec;
import '../../data/plan_catalogue.dart';
import '../../data/plan_store.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../screens/home_screen.dart' show monthShortName, repoOf;
import '../ui2.dart';
import 'plan_activities_screen.dart';
import 'plan_behavior_screen.dart';
import 'plan_data.dart';
import 'plan_details_screen.dart';
import 'plan_metrics_screen.dart';
import 'plan_parts.dart';
import 'plan_select_screen.dart';

class PlanOverviewScreen extends StatefulWidget {
  const PlanOverviewScreen({
    super.key,
    this.now,
    this.active,
    this.inputs,
    this.week,
  });

  /// The clock, for tests.
  final DateTime? now;

  /// The plan and its days, for tests; read from the store and the repository
  /// when null.
  final ActivePlan? active;
  final PlanInputs? inputs;

  /// The week (its Monday) to open on; this week when null.
  final String? week;

  @override
  State<PlanOverviewScreen> createState() => _PlanOverviewScreenState();
}

class _PlanOverviewScreenState extends State<PlanOverviewScreen> {
  ActivePlan? _active;
  PlanInputs _in = const PlanInputs();
  late final String _today = todayLabel(widget.now);
  late String _week = widget.week ?? planWeekStart(_today);
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _active = widget.active ?? PlanStore.active();
    if (widget.inputs != null) {
      _in = widget.inputs!;
      _loaded = true;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    final a = _active;
    if (a == null) return;
    final got = await loadPlanInputs(
      repoOf(context),
      a.plan,
      from: planWeekStart(a.startedOn),
      to: planShift(planWeekStart(_today), 6),
      today: _today,
    );
    if (mounted) {
      setState(() {
        _in = got;
        _loaded = true;
      });
    }
  }

  String get _first => planWeekStart(_active!.startedOn);
  String get _current => planWeekStart(_today);

  WeekProgress get _progress => evaluateWeek(
    plan: _active!.plan,
    startedOn: _active!.startedOn,
    weekStart: _week,
    today: _today,
    series: _in.series,
    answers: _in.answers,
    activityDays: _in.activityDays,
  );

  void _save(WeeklyPlan p) {
    final a = _active!;
    final next = ActivePlan(p, a.startedOn);
    PlanStore.setActive(next);
    PlanStore.addToJournal([for (final b in p.behaviors) b.key]);
    setState(() => _active = next);
    _load();
  }

  Future<void> _editMetrics() async {
    final p = _active!.plan;
    final next = await Navigator.of(context).push<List<MetricGoal>>(
      themedRoute(
        (_) => MetricGoalsScreen(
          goals: p.metrics,
          series: _in.series,
          today: _today,
        ),
        name: 'MetricGoalsScreen',
      ),
    );
    if (next != null && mounted) _save(p.copyWith(metrics: next));
  }

  Future<void> _editBehaviors() async {
    final p = _active!.plan;
    final next = await Navigator.of(context).push<List<BehaviorGoal>>(
      themedRoute(
        (_) => BehaviorGoalScreen(
          goals: p.behaviors,
          today: _today,
          inputs: widget.inputs,
        ),
        name: 'BehaviorGoalScreen',
      ),
    );
    if (next != null && mounted) _save(p.copyWith(behaviors: next));
  }

  Future<void> _editActivities() async {
    final p = _active!.plan;
    final next = await Navigator.of(context).push<List<ActivityGoal>>(
      themedRoute(
        (_) => ActivityGoalsScreen(goals: p.activities),
        name: 'ActivityGoalsScreen',
      ),
    );
    if (next != null && mounted) _save(p.copyWith(activities: next));
  }

  void _about(String key) {
    AppSheet.show<void>(
      context,
      title: planBehaviorName(key, _in.custom),
      child: Text(
        planBehaviorQuestion(key, _in.custom),
        style: PL.lede.copyWith(color: PL.lead),
      ),
    );
  }

  /// The plan card's pencil: edit its goals, pick another plan, or end it.
  Future<void> _planMenu() async {
    final nav = Navigator.of(context);
    final pick = await AppSheet.show<String>(
      context,
      title: 'Your plan',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MenuRow(
            icon: LucideIcons.pencil,
            label: 'Edit goals',
            onTap: () => Navigator.of(context).pop('edit'),
          ),
          _MenuRow(
            icon: LucideIcons.notebookPen,
            label: 'Change plan',
            onTap: () => Navigator.of(context).pop('change'),
          ),
          _MenuRow(
            icon: LucideIcons.x,
            label: 'End plan',
            onTap: () => Navigator.of(context).pop('end'),
          ),
        ],
      ),
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'edit':
        final changed = await nav.push<bool>(
          themedRoute(
            (_) => PlanDetailsScreen(
              plan: _active!.plan,
              editing: true,
              now: widget.now,
              inputs: widget.inputs,
            ),
            name: 'PlanDetailsScreen',
          ),
        );
        if (changed == true && mounted) {
          setState(() => _active = PlanStore.active());
          _load();
        }
      case 'change':
        await openSelectPlan(context);
        if (mounted) {
          setState(() => _active = PlanStore.active());
          _load();
        }
      case 'end':
        final sure = await AppDialog.show(
          context,
          title: 'End this plan?',
          body:
              'Your weeks so far are kept. You can start a plan again '
              'whenever you like.',
          destructive: 'End plan',
          secondary: 'Keep it',
        );
        if (sure == DialogChoice.destructive) {
          PlanStore.setActive(null);
          if (mounted) nav.maybePop();
        }
    }
  }

  @override
  Widget build(BuildContext c) {
    final a = _active;
    if (a == null) {
      return PlanPage(
        title: 'Plan overview',
        children: [
          const SizedBox(height: S.x8),
          Text('No plan yet', style: PL.title.copyWith(color: PL.ink)),
          const SizedBox(height: S.x2),
          Text(
            'Pick a plan to see your week here.',
            style: PL.lede.copyWith(color: PL.lead),
          ),
          const SizedBox(height: S.x6),
          PlanButton('Select a plan', onTap: () => openSelectPlan(c)),
        ],
      );
    }
    final l = AppLocalizations.of(c);
    final p = _progress;
    final plan = a.plan;
    final custom = _in.custom;
    final days = planWeekDays(_week);
    return PlanPage(
      title: 'Plan overview',
      topGap: S.x6,
      footerSpace: S.x16,
      children: [
        _WeekNav(
          label: _weekLabel(days.first, days.last, l),
          canBack: _week.compareTo(_first) > 0,
          canForward: _week.compareTo(_current) < 0,
          onBack: () => setState(() => _week = planShift(_week, -7)),
          onForward: () => setState(() => _week = planShift(_week, 7)),
        ),
        _PlanCard(plan: plan, onEdit: _planMenu),
        const SizedBox(height: S.x6 + S.x1),
        Padding(
          padding: const EdgeInsets.only(left: S.half),
          child: Semantics(
            header: true,
            child: Text('My Progress', style: PL.title.copyWith(color: PL.ink)),
          ),
        ),
        const SizedBox(height: S.x3),
        Padding(
          padding: const EdgeInsets.only(left: S.half),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${p.percent}%',
                  style: PL.progressFigure.copyWith(color: PL.ink),
                ),
                TextSpan(
                  text: ' GOALS ACCOMPLISHED',
                  style: PL.capsSmall.copyWith(color: PL.lead),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: S.x2 - S.hair),
        _Bar(fraction: p.fraction),
        for (final g in p.goals)
          if (g.kind == PlanGoalKind.metric) ...[
            PlanSectionHead(
              planMetric(g.id)?.label ?? g.id,
              onEdit: _editMetrics,
              top: S.x6,
              bottom: S.half,
            ),
            _MetricGoalCard(
              metric: planMetric(g.id)!,
              target: plan.metrics.firstWhere((e) => e.metric == g.id).target,
              goal: g,
              series: _in.series[g.id],
              days: days,
              today: _today,
            ),
          ],
        if (p.goals.any((g) => g.kind == PlanGoalKind.activity)) ...[
          PlanSectionHead(
            'Activities',
            onEdit: _editActivities,
            top: S.x6,
            bottom: S.half,
          ),
          for (final g in p.goals.where((g) => g.kind == PlanGoalKind.activity))
            Padding(
              padding: const EdgeInsets.only(bottom: S.x3),
              child: _DaysCard(
                title: planActivityName(g.id),
                goal: g,
                days: days,
              ),
            ),
        ],
        if (p.goals.any((g) => g.kind == PlanGoalKind.behavior)) ...[
          PlanSectionHead(
            'Behaviors',
            onEdit: _editBehaviors,
            top: S.x6,
            bottom: S.half,
          ),
          for (final g in p.goals.where((g) => g.kind == PlanGoalKind.behavior))
            Padding(
              padding: const EdgeInsets.only(bottom: S.x3),
              child: _DaysCard(
                title: _behaviorTitle(plan, g, custom),
                goal: g,
                days: days,
                onInfo: () => _about(g.id),
              ),
            ),
        ],
        if (!_loaded) const SizedBox(height: S.x4),
      ],
    );
  }
}

String _behaviorTitle(
  WeeklyPlan plan,
  GoalProgress g,
  List<JournalFieldSpec> custom,
) {
  final avoid =
      plan.behaviors.where((b) => b.key == g.id).firstOrNull?.avoid ?? true;
  final name = planBehaviorName(g.id, custom);
  return avoid ? 'Avoided $name' : name;
}

String _weekLabel(String from, String to, AppLocalizations? l) {
  final a = DateTime.parse(from), b = DateTime.parse(to);
  String m(DateTime d) => monthShortName(d.month, l).toUpperCase();
  final yy = (b.year % 100).toString().padLeft(2, '0');
  return '${m(a)} ${a.day} - ${m(b)} ${b.day}, $yy';
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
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
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x3),
      child: Row(
        children: [
          Icon(icon, size: I.md, color: PL.ink),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(label, style: PL.goal.copyWith(color: PL.ink)),
          ),
        ],
      ),
    ),
  );
}

class _WeekNav extends StatelessWidget {
  const _WeekNav({
    required this.label,
    required this.canBack,
    required this.canForward,
    required this.onBack,
    required this.onForward,
  });
  final String label;
  final bool canBack, canForward;
  final VoidCallback onBack, onForward;

  @override
  Widget build(BuildContext c) {
    Widget arrow(IconData i, bool on, VoidCallback f, String s) => Pressable(
      onTap: on ? f : null,
      semanticLabel: s,
      child: Icon(i, size: I.lg, color: on ? PL.ink : PL.navOff),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x1),
      child: Row(
        children: [
          arrow(LucideIcons.chevronLeft, canBack, onBack, 'Earlier week'),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: PL.caps.copyWith(color: PL.ink),
            ),
          ),
          arrow(LucideIcons.chevronRight, canForward, onForward, 'Later week'),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.onEdit});
  final WeeklyPlan plan;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext c) => Container(
    width: double.infinity,
    padding: const EdgeInsets.only(left: PL.cardPad, right: S.x1),
    constraints: const BoxConstraints(minHeight: PL.planCardH),
    decoration: const BoxDecoration(
      borderRadius: PL.rCard,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [PL.curTop, PL.curFoot],
      ),
    ),
    child: Row(
      children: [
        Icon(planIcon(plan.icon), size: I.lg, color: PL.lead),
        const SizedBox(width: S.x4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('CURRENT PLAN', style: PL.kicker.copyWith(color: PL.label)),
              const SizedBox(height: S.x1),
              Text(plan.name, style: PL.goal.copyWith(color: PL.ink)),
            ],
          ),
        ),
        Pressable(
          onTap: onEdit,
          semanticLabel: 'Change this plan',
          child: const Icon(LucideIcons.pencil, size: I.md, color: PL.ink),
        ),
      ],
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction});
  final double fraction;

  @override
  Widget build(BuildContext c) => ClipRRect(
    borderRadius: R.rPill,
    child: SizedBox(
      height: PL.barThick,
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: PL.track)),
          FractionallySizedBox(
            widthFactor: fraction.clamp(0.0, 1.0),
            child: const ColoredBox(color: PL.ringDone),
          ),
        ],
      ),
    ),
  );
}

// ── a metric goal: circles over a bar chart ───────────────────────────────

class _MetricGoalCard extends StatelessWidget {
  const _MetricGoalCard({
    required this.metric,
    required this.target,
    required this.goal,
    required this.series,
    required this.days,
    required this.today,
  });
  final PlanMetric metric;
  final double target;
  final GoalProgress goal;
  final Map<String, double>? series;
  final List<String> days;
  final String today;

  @override
  Widget build(BuildContext c) {
    final avg = planWeekAverage(series, days, today);
    final verb = metric.lowerBetter ? 'Keep' : 'Get';
    final each = metric.night ? 'night' : 'day';
    final caption =
        '$verb ${metric.goalTitle(target)} each $each to complete '
        'your goal.'
        '${avg == null ? '' : ' Your current average for this week is ${metric.text(avg)}.'}';
    final ti = goal.cells.indexWhere((e) => e.state == PlanDayState.today);
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        borderRadius: PL.rCard,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [PL.goalTop, PL.goalFoot],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(
        PL.cardPad,
        S.x4,
        PL.cardPad,
        S.x3 + S.x1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  metric.goalTitle(target).toUpperCase(),
                  style: PL.caps.copyWith(color: PL.ink),
                ),
              ),
              const SizedBox(width: S.x2),
              PlanRing(done: goal.done, target: goal.target),
            ],
          ),
          const SizedBox(height: S.x6 + S.x3 - S.hair),
          _WeekChart(
            metric: metric,
            target: target,
            goal: goal,
            todayColumn: ti,
          ),
          const SizedBox(height: S.x5),
          Text(caption, style: PL.caption.copyWith(color: PL.label)),
        ],
      ),
    );
  }
}

/// The weekday names, the circles and the bars for one metric, with today's
/// column lit behind them.
class _WeekChart extends StatelessWidget {
  const _WeekChart({
    required this.metric,
    required this.target,
    required this.goal,
    required this.todayColumn,
  });
  final PlanMetric metric;
  final double target;
  final GoalProgress goal;
  final int todayColumn;

  @override
  Widget build(BuildContext c) {
    final values = [for (final e in goal.cells) e.value];
    final axis = planAxisMax(metric, target, values);
    return LayoutBuilder(
      builder: (c, box) {
        final colW = (box.maxWidth - 2 * PL.colInset) / kPlanWeekDays;
        return Stack(
          children: [
            if (todayColumn >= 0)
              Positioned(
                left: PL.colInset + colW * todayColumn + (colW - PL.colW) / 2,
                width: PL.colW,
                top: -S.x3 - S.hair,
                bottom: -S.x2,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: PL.column,
                    borderRadius: PL.rChip,
                  ),
                ),
              ),
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PL.colInset),
                  child: Row(
                    children: [
                      for (var i = 0; i < kPlanWeekDays; i++)
                        Expanded(
                          child: Center(
                            child: Text(
                              kPlanDayNames[i],
                              maxLines: 1,
                              style: PL.weekday.copyWith(
                                color: i == todayColumn ? PL.ink : PL.label,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: S.x3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PL.colInset),
                  child: Row(
                    children: [
                      for (final cell in goal.cells)
                        Expanded(
                          child: Center(
                            child: PlanDayCircle(
                              planCircleOf(cell, metric: true),
                              size: PL.metricCell,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: S.x5 + S.x1),
                SizedBox(
                  height: PL.chartH,
                  width: double.infinity,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: PlanChartPaint(
                            metric: metric,
                            target: target,
                            values: values,
                            todayColumn: todayColumn,
                            axisMax: axis,
                            inset: PL.colInset,
                            scaler: MediaQuery.textScalerOf(c),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: PL.chartH * (1 - target / axis) - PL.goalTagH / 2,
                        child: Container(
                          height: PL.goalTagH,
                          padding: const EdgeInsets.symmetric(
                            horizontal: S.x2 + S.half,
                          ),
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: PL.goalTag,
                            borderRadius: PL.rChip,
                          ),
                          child: Text(
                            'GOAL',
                            style: PL.capsSmall.copyWith(color: PL.onLight),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// The top of a metric's chart: 100 for a percentage, otherwise a round number
/// above the target and every value.
double planAxisMax(PlanMetric m, double target, List<double?> values) {
  if (m.unit == PlanUnit.percent) return 100;
  var hi = target;
  for (final v in values) {
    if (v != null && v > hi) hi = v;
  }
  final step = switch (m.unit) {
    PlanUnit.clock => 60.0,
    PlanUnit.count => 2000.0,
    PlanUnit.decimal => 3.0,
    _ => 10.0,
  };
  return math.max(step * 2, (hi * 1.15 / step).ceilToDouble() * step);
}

/// The chart under the circles: gridlines, the goal as a dashed line, then the
/// bars over it and their values. The goal is drawn first so it runs BEHIND
/// the bars.
class PlanChartPaint extends CustomPainter {
  PlanChartPaint({
    required this.metric,
    required this.target,
    required this.values,
    required this.todayColumn,
    required this.axisMax,
    required this.inset,
    required this.scaler,
  });
  final PlanMetric metric;
  final double target;
  final List<double?> values;
  final int todayColumn;
  final double axisMax, inset;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final grid = Paint()
      ..color = PL.grid
      ..strokeWidth = S.hair;
    for (var i = 0; i <= 4; i++) {
      final y = h * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    // The goal, dashed, to the tag.
    final gy = h * (1 - target / axisMax);
    final dash = Paint()
      ..color = PL.goalLine
      ..strokeWidth = S.hair;
    final endX = size.width - PL.goalTagW;
    for (var x = 0.0; x < endX; x += S.x2 - S.half / 2) {
      canvas.drawLine(
        Offset(x, gy),
        Offset(math.min(x + S.x1 - S.half / 2, endX), gy),
        dash,
      );
    }
    final colW = (size.width - 2 * inset) / kPlanWeekDays;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) continue;
      final top = h * (1 - (v / axisMax).clamp(0.0, 1.0));
      final x = inset + colW * i + (colW - PL.barW) / 2;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, top, PL.barW, h - top),
        topLeft: const Radius.circular(R.sm / 2),
        topRight: const Radius.circular(R.sm / 2),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = i == todayColumn ? PL.barToday : PL.barPast,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: metric.unit == PlanUnit.percent
              ? '${v.round()}%'
              : metric.number(v),
          style: PL.barValue.copyWith(
            color: i == todayColumn ? PL.barLabelToday : PL.barLabel,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      tp.paint(
        canvas,
        Offset(x + PL.barW / 2 - tp.width / 2, top - tp.height - S.half),
      );
    }
  }

  @override
  bool shouldRepaint(PlanChartPaint old) =>
      old.values != values ||
      old.target != target ||
      old.axisMax != axisMax ||
      old.todayColumn != todayColumn;
}

// ── a behavior or an activity: a title and seven circles ──────────────────

class _DaysCard extends StatelessWidget {
  const _DaysCard({
    required this.title,
    required this.goal,
    required this.days,
    this.onInfo,
  });
  final String title;
  final GoalProgress goal;
  final List<String> days;
  final VoidCallback? onInfo;

  @override
  Widget build(BuildContext c) {
    final ti = goal.cells.indexWhere((e) => e.state == PlanDayState.today);
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        borderRadius: PL.rCard,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [PL.goalTop, PL.goalFoot],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(
        PL.cardPad,
        S.x3,
        PL.cardPad,
        S.x3 + S.x1,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: PL.goal.copyWith(color: PL.ink),
                      ),
                    ),
                    if (onInfo != null) ...[
                      const SizedBox(width: S.x2),
                      PlanInfoMark(onTap: onInfo),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: S.x2),
              PlanRing(done: goal.done, target: goal.target),
            ],
          ),
          const SizedBox(height: S.x2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x1),
            child: Row(
              children: [
                for (var i = 0; i < kPlanWeekDays; i++)
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          kPlanDayNames[i].toUpperCase(),
                          maxLines: 1,
                          style: PL.weekdayCaps.copyWith(
                            color: i == ti ? PL.ink : PL.label,
                          ),
                        ),
                        const SizedBox(height: S.x2),
                        PlanDayCircle(
                          planCircleOf(goal.cells[i], metric: false),
                          size: PL.dayCell,
                        ),
                      ],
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
