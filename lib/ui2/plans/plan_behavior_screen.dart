// BEHAVIOR GOAL: the editor behind Plan Details' Behaviors. One card for each
// journal question the plan asks, with a switch to keep it, a box that says
// whether it is something to avoid or something to do, and how many days a
// week. The impact chip is the person's own measured effect on their next
// morning's Recovery and is left out until there are enough days to say.

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../../data/day_label.dart';
import '../../data/journal_fields.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../screens/custom_journal_field_sheet.dart'
    show showCustomJournalFieldSheet;
import '../screens/home_screen.dart' show repoOf;
import '../screens/select_behaviors_sheet.dart' show openSelectBehaviors;
import '../ui2.dart';
import 'plan_data.dart';
import 'plan_parts.dart';

/// The behaviors a plan can ask: the journal's yes/no questions.
bool planBehaviorOffered(JournalBehavior b) =>
    b.key.startsWith('bhv_') ||
    (b.category == JournalBehaviorCategory.custom && b.question.endsWith('?'));

class BehaviorGoalScreen extends StatefulWidget {
  const BehaviorGoalScreen({
    super.key,
    required this.goals,
    this.today,
    this.inputs,
  });
  final List<BehaviorGoal> goals;
  final String? today;

  /// Read from the repository when null.
  final PlanInputs? inputs;

  @override
  State<BehaviorGoalScreen> createState() => _BehaviorGoalScreenState();
}

class _Row {
  _Row(this.goal);
  BehaviorGoal goal;
  bool on = true;
}

class _BehaviorGoalScreenState extends State<BehaviorGoalScreen> {
  late final List<_Row> _rows = [for (final g in widget.goals) _Row(g)];
  List<JournalFieldSpec> _custom = const [];
  Map<String, double> _impacts = const {};
  late final String _today = widget.today ?? todayLabel();

  @override
  void initState() {
    super.initState();
    final given = widget.inputs;
    if (given != null) {
      _custom = given.custom;
      _impacts = given.impacts;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) return;
    try {
      final specs = [
        for (final f in await repo.getJournalFields())
          if (f.custom) f,
      ];
      final impacts = await loadBehaviorImpacts(repo, _today);
      if (!mounted) return;
      setState(() {
        _custom = specs;
        _impacts = impacts;
      });
    } catch (_) {
      /* no impact to show */
    }
  }

  Future<JournalFieldSpec?> _writeOwn(BuildContext from) async {
    final spec = await showCustomJournalFieldSheet(
      from,
      existingKeys: {
        for (final f in _custom) f.key,
        for (final b in kJournalBehaviors) b.key,
      },
    );
    if (spec == null || !mounted) return null;
    final repo = context.read<AppState>().repo;
    try {
      await repo?.postCustomJournalField(spec);
    } catch (_) {
      return null;
    }
    if (mounted) setState(() => _custom = [..._custom, spec]);
    return spec;
  }

  Future<void> _add() async {
    final next = await openSelectBehaviors(
      context,
      selected: [for (final r in _rows) r.goal.key],
      custom: _custom,
      onWriteOwn: _writeOwn,
      where: planBehaviorOffered,
    );
    if (next == null || !mounted) return;
    setState(() {
      _rows.removeWhere((r) => !next.contains(r.goal.key));
      for (final k in next) {
        if (!_rows.any((r) => r.goal.key == k)) {
          _rows.add(_Row(BehaviorGoal(k)));
        }
      }
    });
  }

  void _about(String key) {
    AppSheet.show<void>(
      context,
      title: planBehaviorName(key, _custom),
      child: Text(
        planBehaviorQuestion(key, _custom),
        style: PL.lede.copyWith(color: PL.lead),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    return PlanPage(
      title: 'Behavior goal',
      topGap: S.x4 + S.hair,
      footer: PlanButton(
        'Save behaviors',
        onTap: () {
          Navigator.of(c).pop([
            for (final r in _rows)
              if (r.on) r.goal,
          ]);
        },
      ),
      children: [
        const SizedBox(height: S.x1),
        Semantics(
          header: true,
          child: Text(
            'Set Your Weekly Behavior Goals',
            style: PL.title.copyWith(color: PL.ink),
          ),
        ),
        const SizedBox(height: S.x2),
        Text(
          'Each behavior is asked in your Journal every day. Answer it to '
          'earn credit toward your plan.',
          style: PL.lede.copyWith(color: PL.lead),
        ),
        const SizedBox(height: S.x6 + S.x3 + S.half),
        const _ImpactKey(),
        const SizedBox(height: S.x2 + S.half),
        for (var i = 0; i < _rows.length; i++) ...[
          _BehaviorCard(
            key: ValueKey(_rows[i].goal.key),
            name: planBehaviorName(_rows[i].goal.key, _custom),
            question: planBehaviorQuestion(_rows[i].goal.key, _custom),
            goal: _rows[i].goal,
            on: _rows[i].on,
            impact: _impacts[_rows[i].goal.key],
            onInfo: () => _about(_rows[i].goal.key),
            onOn: (v) => setState(() => _rows[i].on = v),
            onGoal: (g) => setState(() => _rows[i].goal = g),
          ),
          const SizedBox(height: S.x3),
        ],
        const SizedBox(height: S.x3 - S.hair),
        Pressable(
          onTap: _add,
          semanticLabel: 'Add behaviors',
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: PL.addH),
            padding: const EdgeInsets.symmetric(
              horizontal: PL.cardPad,
              vertical: S.x3,
            ),
            decoration: const BoxDecoration(
              color: PL.addBox,
              borderRadius: PL.rCard,
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.plus, size: I.lg, color: PL.chevDim),
                const SizedBox(width: S.x4),
                Expanded(
                  child: Text(
                    'ADD BEHAVIORS',
                    style: PL.caps.copyWith(color: PL.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: S.x12 + S.x1 + S.hair),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x2),
          child: Text(
            'Behaviors you add here are asked in your Journal every day.',
            textAlign: TextAlign.center,
            style: PL.lede.copyWith(color: PL.footnote),
          ),
        ),
      ],
    );
  }
}

/// "YOUR BEHAVIORS            ▲▼ RECOVERY IMPACT".
class _ImpactKey extends StatelessWidget {
  const _ImpactKey();

  @override
  Widget build(BuildContext c) => Row(
    children: [
      Expanded(
        child: Text(
          'YOUR BEHAVIORS',
          style: PL.kicker.copyWith(color: PL.label),
        ),
      ),
      const SizedBox(width: S.x2),
      const SizedBox(
        width: PL.impactKeyW,
        height: PL.impactKeyH,
        child: CustomPaint(painter: _ImpactKeyPaint()),
      ),
      const SizedBox(width: S.x2),
      Text('YOUR RECOVERY IMPACT', style: PL.kicker.copyWith(color: PL.label)),
    ],
  );
}

class _ImpactKeyPaint extends CustomPainter {
  const _ImpactKeyPaint();

  @override
  void paint(Canvas canvas, Size size) {
    final half = size.width / 2;
    final r = RRect.fromRectAndCorners(
      Rect.fromLTWH(0, 0, half, size.height),
      topLeft: const Radius.circular(R.sm),
      bottomLeft: const Radius.circular(R.sm),
    );
    canvas.drawRRect(r, Paint()..color = PL.helpChip);
    final r2 = RRect.fromRectAndCorners(
      Rect.fromLTWH(half, 0, half, size.height),
      topRight: const Radius.circular(R.sm),
      bottomRight: const Radius.circular(R.sm),
    );
    canvas.drawRRect(r2, Paint()..color = PL.harmChip);
    void tri(double cx, bool up, Color col) {
      final cy = size.height / 2;
      const w = S.x1 + S.half / 2;
      final p = Path();
      if (up) {
        p
          ..moveTo(cx, cy - w * .6)
          ..lineTo(cx + w * .8, cy + w * .5)
          ..lineTo(cx - w * .8, cy + w * .5);
      } else {
        p
          ..moveTo(cx, cy + w * .6)
          ..lineTo(cx + w * .8, cy - w * .5)
          ..lineTo(cx - w * .8, cy - w * .5);
      }
      canvas.drawPath(p..close(), Paint()..color = col);
    }

    tri(half / 2, true, PL.helpInk);
    tri(half * 1.5, false, PL.harmInk);
  }

  @override
  bool shouldRepaint(_ImpactKeyPaint old) => false;
}

class _BehaviorCard extends StatelessWidget {
  const _BehaviorCard({
    super.key,
    required this.name,
    required this.question,
    required this.goal,
    required this.on,
    required this.impact,
    required this.onInfo,
    required this.onOn,
    required this.onGoal,
  });
  final String name, question;
  final BehaviorGoal goal;
  final bool on;
  final double? impact;
  final VoidCallback onInfo;
  final ValueChanged<bool> onOn;
  final ValueChanged<BehaviorGoal> onGoal;

  @override
  Widget build(BuildContext c) {
    final accent = goal.avoid ? PL.avoid : PL.doIt;
    final chip = planImpactText(impact);
    final harm = (impact ?? 0) < 0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        PL.cardPad,
        PL.cardPad,
        PL.cardPad,
        on ? S.x3 : PL.cardPad,
      ),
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
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name.toUpperCase(),
                            style: PL.caps.copyWith(color: PL.ink),
                          ),
                        ),
                        const SizedBox(width: S.x1),
                        PlanInfoMark(onTap: onInfo, size: I.md),
                      ],
                    ),
                    Text(question, style: PL.cardText.copyWith(color: PL.body)),
                    if (chip != null) ...[
                      const SizedBox(height: S.x1 + S.half),
                      _ImpactChip(text: chip, harm: harm),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: S.x3),
              PlanToggle(
                on: on,
                color: accent,
                semanticLabel: 'Keep $name in the plan',
                onChanged: onOn,
              ),
            ],
          ),
          if (on) ...[
            const SizedBox(height: S.x2),
            Pressable(
              onTap: () => onGoal(goal.copyWith(avoid: !goal.avoid)),
              semanticLabel: 'Avoid $name',
              child: Row(
                children: [
                  _Box(checked: goal.avoid),
                  const SizedBox(width: S.x4),
                  Expanded(
                    child: Text(
                      'AVOID ${name.toUpperCase()}',
                      style: PL.caps.copyWith(color: PL.ink),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: S.x3 - S.hair),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'DAYS PER WEEK',
                    style: PL.capsSmall.copyWith(color: PL.ink),
                  ),
                ),
                Text(
                  '${goal.avoid ? 'AVOID ' : ''}${goal.days} '
                  '${goal.days == 1 ? 'DAY' : 'DAYS'}',
                  style: PL.capsSmall.copyWith(color: accent),
                ),
              ],
            ),
            const SizedBox(height: S.x1 + S.half),
            Row(
              children: [
                for (var d = 1; d <= kPlanWeekDays; d++) ...[
                  if (d > 1) const SizedBox(width: S.x2),
                  Expanded(
                    child: Pressable(
                      onTap: () => onGoal(goal.copyWith(days: d)),
                      semanticLabel: '$d days a week',
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: PL.dayChipH,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: d == goal.days ? accent : PL.dayChip,
                          borderRadius: PL.rSlot,
                        ),
                        child: Text(
                          '$d',
                          style: PL.goal.copyWith(
                            color: d == goal.days ? PL.onAccent : PL.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ImpactChip extends StatelessWidget {
  const _ImpactChip({required this.text, required this.harm});
  final String text;
  final bool harm;

  @override
  Widget build(BuildContext c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.half),
    decoration: BoxDecoration(
      color: harm ? PL.harmChip : PL.helpChip,
      borderRadius: PL.rChip,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          harm ? LucideIcons.arrowDown : LucideIcons.arrowUp,
          size: I.sm - S.half,
          color: harm ? PL.harmInk : PL.helpInk,
        ),
        const SizedBox(width: S.x1),
        Flexible(
          child: Text(
            text,
            style: PL.chip.copyWith(color: harm ? PL.harmInk : PL.helpInk),
          ),
        ),
      ],
    ),
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.checked});
  final bool checked;

  @override
  Widget build(BuildContext c) => Container(
    width: PL.boxSide,
    height: PL.boxSide,
    decoration: BoxDecoration(
      color: checked ? PL.ink : const Color(0x00000000),
      borderRadius: PL.rSlot,
      border: checked ? null : Border.all(color: PL.ink, width: S.half),
    ),
    child: checked
        ? const Icon(LucideIcons.checkHeavy, size: I.md, color: PL.onLight)
        : null,
  );
}

/// The switch: a track in the goal's colour and a white thumb.
class PlanToggle extends StatelessWidget {
  const PlanToggle({
    super.key,
    required this.on,
    required this.color,
    required this.onChanged,
    this.semanticLabel,
  });
  final bool on;
  final Color color;
  final ValueChanged<bool> onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext c) => Semantics(
    toggled: on,
    label: semanticLabel,
    child: Pressable(
      onTap: () => onChanged(!on),
      child: AnimatedContainer(
        duration: motion(c, Motion.fast),
        width: PL.toggleW,
        height: PL.toggleH,
        padding: const EdgeInsets.all(S.half),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: on ? color : PL.dayChip,
          borderRadius: R.rPill,
        ),
        child: Container(
          width: PL.toggleH - S.x1,
          height: PL.toggleH - S.x1,
          decoration: const BoxDecoration(
            color: PL.ink,
            shape: BoxShape.circle,
          ),
        ),
      ),
    ),
  );
}
