import 'dart:math' as math;
// MY PLAN on Home: the plan in force with its goals and their rings, folding
// up under its chevron; or, with no plan, a card that leads to Select a Weekly
// Plan. Also the one place a finished week's results are brought up, once, when
// the app is next open in a new week.

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../../data/day_label.dart';
import '../../data/plan_store.dart';
import '../../state/prefs.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../screens/home/home_my_day.dart' show HomeSectionHead;
import '../screens/home_screen.dart' show repoOf;
import '../ui2.dart';
import 'plan_data.dart';
import 'plan_overview_screen.dart';
import 'plan_parts.dart';
import 'plan_results_screen.dart';
import 'plan_select_screen.dart';

const _collapsedPref = 'plan.card_collapsed';

class HomeMyPlan extends StatefulWidget {
  const HomeMyPlan({
    super.key,
    this.now,
    this.active,
    this.inputs,
    this.results = true,
  });

  /// The clock, for tests.
  final DateTime? now;

  /// The plan and its days, for tests; read from the store when null.
  final ActivePlan? active;
  final PlanInputs? inputs;

  /// Bring up last week's results when they are due.
  final bool results;

  @override
  State<HomeMyPlan> createState() => _HomeMyPlanState();
}

class _HomeMyPlanState extends State<HomeMyPlan> with WidgetsBindingObserver {
  ActivePlan? _active;
  PlanInputs _in = const PlanInputs();
  late String _today = todayLabel(widget.now);
  late bool _collapsed = Prefs.getBool(_collapsedPref, false);
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PlanStore.revision.addListener(_reload);
    _active = widget.active ?? PlanStore.active();
    if (widget.inputs != null) {
      _in = widget.inputs!;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PlanStore.revision.removeListener(_reload);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  void _reload() {
    if (!mounted || widget.active != null) return;
    setState(() {
      _today = todayLabel(widget.now);
      _active = PlanStore.active();
    });
    _load();
  }

  Future<void> _load() async {
    final a = _active;
    if (a == null || _loading || widget.inputs != null) return;
    _loading = true;
    try {
      final due = planResultsDue(a, _today, PlanStore.resultsSeen());
      final cur = planWeekStart(_today);
      final got = await loadPlanInputs(
        repoOf(context),
        a.plan,
        from: due ?? cur,
        to: planShift(cur, 6),
        today: _today,
      );
      if (!mounted) return;
      setState(() => _in = got);
      if (due != null && widget.results) _results(a, due, got);
    } finally {
      _loading = false;
    }
  }

  void _results(ActivePlan a, String week, PlanInputs got) {
    final p = evaluateWeek(
      plan: a.plan,
      startedOn: a.startedOn,
      weekStart: week,
      today: _today,
      series: got.series,
      answers: got.answers,
      activityDays: got.activityDays,
    );
    // A week that asked for nothing has nothing to report.
    if (p.total == 0) {
      PlanStore.markResultsSeen(week);
      return;
    }
    final r = planResultOf(a.plan, p, got.custom);
    PlanStore.addResult(r);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        openWeeklyResults(context, r);
      }
    });
  }

  void _toggle() {
    setState(() => _collapsed = !_collapsed);
    Prefs.setBool(_collapsedPref, _collapsed);
  }

  @override
  Widget build(BuildContext c) {
    final a = _active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HomeSectionHead('My Plan'),
        if (a == null)
          _EmptyCard(onTap: () => openSelectPlan(c))
        else
          _ActiveCard(
            plan: a.plan,
            progress: evaluateWeek(
              plan: a.plan,
              startedOn: a.startedOn,
              weekStart: planWeekStart(_today),
              today: _today,
              series: _in.series,
              answers: _in.answers,
              activityDays: _in.activityDays,
            ),
            custom: _in,
            daysLeft: 7 - DateTime.parse(_today).weekday,
            collapsed: _collapsed,
            onToggle: _toggle,
            onOpen: () => Navigator.of(c).push<void>(
              themedRoute(
                (_) => PlanOverviewScreen(
                  now: widget.now,
                  active: widget.active,
                  inputs: widget.inputs,
                ),
                name: 'PlanOverviewScreen',
              ),
            ),
          ),
      ],
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: 'Explore plans',
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(PL.cardPad, S.x5, S.x2, S.x5),
      decoration: const BoxDecoration(
        borderRadius: PL.rCard,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [PL.emptyTop, PL.emptyFoot],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Build your best self',
                  style: PL.goal.copyWith(color: PL.ink),
                ),
                const SizedBox(height: S.x2),
                Text(
                  'Set goals, track progress, and turn small habits into '
                  'lasting ones.',
                  style: PL.cardText.copyWith(color: PL.body),
                ),
                const SizedBox(height: S.x3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'EXPLORE PLANS',
                        style: PL.capsSmall.copyWith(color: PL.link),
                      ),
                    ),
                    const SizedBox(width: S.x2),
                    const Icon(
                      LucideIcons.arrowRight,
                      size: I.sm,
                      color: PL.link,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: S.x2),
          const SizedBox(width: PL.artW, height: PL.artH, child: _Rings()),
        ],
      ),
    ),
  );
}

/// The three rings beside the empty card's words.
class _Rings extends StatelessWidget {
  const _Rings();

  @override
  Widget build(BuildContext c) => Stack(
    children: const [
      Positioned(
        left: S.x8 + S.x1,
        top: S.hair,
        child: _RingIcon(LucideIcons.moon, PL.artBig, .85),
      ),
      Positioned(
        left: S.hair,
        top: S.x6 + S.x1 - S.hair,
        child: _RingIcon(LucideIcons.heart, PL.artSmall, .15),
      ),
      Positioned(
        left: S.x6,
        top: S.x12 + S.x1 + S.half,
        child: _RingIcon(LucideIcons.dumbbell, PL.artMid, .55),
      ),
    ],
  );
}

/// A dark disc with an icon, ringed by dashes that are lit [lit] of the way
/// round.
class _RingIcon extends StatelessWidget {
  const _RingIcon(this.icon, this.size, this.lit);
  final IconData icon;
  final double size;
  final double lit;

  @override
  Widget build(BuildContext c) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(
      painter: _DashRing(lit),
      child: Center(
        child: Icon(icon, size: size * .42, color: PL.lead),
      ),
    ),
  );
}

class _DashRing extends CustomPainter {
  const _DashRing(this.lit);
  final double lit;

  static const _dashes = 14;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.center(Offset.zero);
    final stroke = size.width * .055;
    final r = size.width / 2 - stroke / 2;
    canvas.drawCircle(mid, r - stroke * 1.6, Paint()..color = PL.artDisc);
    final box = Rect.fromCircle(center: mid, radius: r);
    const slot = 2 * math.pi / _dashes;
    final on = (lit * _dashes).round();
    for (var i = 0; i < _dashes; i++) {
      canvas.drawArc(
        box,
        -math.pi / 2 + i * slot,
        slot * .58,
        false,
        Paint()
          ..color = i < on ? PL.ringDone : PL.artTrack
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_DashRing old) => old.lit != lit;
}

class _ActiveCard extends StatelessWidget {
  const _ActiveCard({
    required this.plan,
    required this.progress,
    required this.custom,
    required this.daysLeft,
    required this.collapsed,
    required this.onToggle,
    required this.onOpen,
  });
  final WeeklyPlan plan;
  final WeekProgress progress;
  final PlanInputs custom;
  final int daysLeft;
  final bool collapsed;
  final VoidCallback onToggle, onOpen;

  @override
  Widget build(BuildContext c) {
    final name = plan.name.toUpperCase();
    final title = name.endsWith('PLAN') ? name : '$name PLAN';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        PL.cardPad,
        S.x3 + S.half,
        PL.cardPad,
        S.x4,
      ),
      decoration: const BoxDecoration(
        borderRadius: PL.rCard,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [PL.homeCardTop, PL.homeCardFoot],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PL.caps.copyWith(color: PL.ink),
                ),
              ),
              // Pressable keeps a 44 pt hit box; the row stays the icon's height.
              SizedBox(
                width: S.x6,
                height: I.md,
                child: OverflowBox(
                  minHeight: 0,
                  maxHeight: S.tap,
                  maxWidth: S.tap,
                  child: Pressable(
                    onTap: onToggle,
                    semanticLabel: collapsed ? 'Show my plan' : 'Hide my plan',
                    child: Icon(
                      collapsed
                          ? LucideIcons.chevronDown
                          : LucideIcons.chevronUp,
                      size: I.md,
                      color: PL.lead,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Text(
            daysLeft == 1 ? '1 day left' : '$daysLeft days left',
            style: PL.cardText.copyWith(color: PL.lead),
          ),
          const SizedBox(height: S.x3 - S.half),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${progress.percent}%',
                  style: PL.progressFigure.copyWith(color: PL.ink),
                ),
                TextSpan(
                  text: ' ACCOMPLISHED',
                  style: PL.capsSmall.copyWith(color: PL.lead),
                ),
              ],
            ),
          ),
          const SizedBox(height: S.x1),
          ClipRRect(
            borderRadius: R.rPill,
            child: SizedBox(
              width: double.infinity,
              height: PL.barThick,
              child: Stack(
                children: [
                  const Positioned.fill(child: ColoredBox(color: PL.homeBar)),
                  FractionallySizedBox(
                    widthFactor: progress.fraction.clamp(0.0, 1.0),
                    child: const ColoredBox(color: PL.ringDone),
                  ),
                ],
              ),
            ),
          ),
          if (!collapsed) ...[
            const SizedBox(height: S.x4),
            for (final g in progress.goals)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: S.x2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        planGoalLabel(plan, g, custom.custom),
                        style: PL.goal.copyWith(color: PL.ink),
                      ),
                    ),
                    const SizedBox(width: S.x3),
                    PlanRing(done: g.done, target: g.target),
                  ],
                ),
              ),
            const SizedBox(height: S.x3),
            Pressable(
              onTap: onOpen,
              semanticLabel: 'View my plan',
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: PL.homeButtonH),
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: PL.homeButton,
                  borderRadius: PL.rSlot,
                ),
                child: Text(
                  'VIEW MY PLAN',
                  style: PL.capsSmall.copyWith(color: PL.ink),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
