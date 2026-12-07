// SELECT A WEEKLY PLAN: three plans to start from, tinted by what they are for,
// and a blank one to build yourself. Laid out off the user's reference.

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../../data/plan_presets.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';
import 'plan_details_screen.dart';
import 'plan_parts.dart';

/// Opens the screen from anywhere a plan is chosen.
Future<void> openSelectPlan(BuildContext c) => Navigator.of(c).push<void>(
  themedRoute((_) => const SelectPlanScreen(), name: 'SelectPlanScreen'),
);

class SelectPlanScreen extends StatelessWidget {
  const SelectPlanScreen({super.key, this.now});

  /// The clock, for tests.
  final DateTime? now;

  void _open(BuildContext c, WeeklyPlan plan) {
    Navigator.of(c).push<void>(
      themedRoute(
        (_) => PlanDetailsScreen(
          plan: plan,
          suggest: plan.id != kPlanCustom.id,
          now: now,
        ),
        name: 'PlanDetailsScreen',
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    return PlanPage(
      title: 'Select a plan',
      topGap: S.x6 + S.x1 - S.hair,
      children: [
        const SizedBox(height: S.x1),
        Semantics(
          header: true,
          child: Text(
            'Select a Weekly Plan',
            style: PL.title.copyWith(color: PL.ink),
          ),
        ),
        const SizedBox(height: S.x2),
        Text(
          'Pick one of the plans below or build your own. A plan sets your '
          'goals for the week and keeps count of them for you.',
          style: PL.lede.copyWith(color: PL.lead),
        ),
        const SizedBox(height: S.x8),
        const PlanRule('Choose a plan'),
        const SizedBox(height: S.x3 + S.half),
        for (final p in kBuiltInPlans) ...[
          _ChoiceCard(plan: p, onTap: () => _open(c, p)),
          const SizedBox(height: S.x3),
        ],
        const SizedBox(height: S.x6),
        const PlanRule('Custom'),
        const SizedBox(height: S.x3 + S.half),
        _ChoiceCard(plan: kPlanCustom, onTap: () => _open(c, kPlanCustom)),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.plan, required this.onTap});
  final WeeklyPlan plan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final t = planTint(plan.tint);
    return Pressable(
      onTap: onTap,
      semanticLabel: plan.name,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(
          S.x4 - S.half,
          S.x4 - S.half,
          S.x4,
          S.x4 - S.half,
        ),
        decoration: BoxDecoration(
          borderRadius: PL.rCard,
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [t.hi, t.lo],
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: PL.choiceIcon,
              child: Icon(planIcon(plan.icon), size: I.lg, color: t.ink),
            ),
            const SizedBox(width: S.x4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(plan.name, style: PL.cardName.copyWith(color: t.title)),
                  const SizedBox(height: S.x1),
                  Text(
                    plan.description,
                    style: PL.cardText.copyWith(color: PL.body),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
