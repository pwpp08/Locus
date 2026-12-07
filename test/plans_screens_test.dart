// Every weekly-plan screen builds at normal and at 3.1x text without an
// overflow, at the top and scrolled to the foot.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/weekly_plan.dart';
import 'package:openstrap_edge/data/plan_presets.dart';
import 'package:openstrap_edge/ui2/plans/plan_activities_screen.dart';
import 'package:openstrap_edge/ui2/plans/plan_behavior_screen.dart';
import 'package:openstrap_edge/ui2/plans/plan_data.dart';
import 'package:openstrap_edge/ui2/plans/plan_details_screen.dart';
import 'package:openstrap_edge/ui2/plans/plan_home_card.dart';
import 'package:openstrap_edge/ui2/plans/plan_metrics_screen.dart';
import 'package:openstrap_edge/ui2/plans/plan_overview_screen.dart';
import 'package:openstrap_edge/ui2/plans/plan_results_screen.dart';
import 'package:openstrap_edge/ui2/plans/plan_select_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';
import 'support/plan_fixtures.dart';

Widget _app(Widget screen, double scale) => MediaQuery(
  data: MediaQueryData(
    size: const Size(390, 844),
    padding: const EdgeInsets.only(top: 47, bottom: 34),
    textScaler: TextScaler.linear(scale),
  ),
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: screen,
  ),
);

void main() {
  setUpAll(loadAppFonts);

  final screens = <String, Widget Function()>{
    'select': () => const SelectPlanScreen(),
    'details': () => PlanDetailsScreen(
      plan: fixturePlan,
      inputs: fixtureInputs(),
      now: planToday,
    ),
    'details, empty custom': () => PlanDetailsScreen(
      plan: kPlanCustom,
      suggest: false,
      inputs: fixtureInputs(),
      now: planToday,
    ),
    'metrics': () => MetricGoalsScreen(
      goals: fixturePlan.metrics,
      series: fixtureInputs().series,
      today: '2026-07-29',
    ),
    'behaviors': () => BehaviorGoalScreen(
      goals: const [
        BehaviorGoal('bhv_late_meal', days: 2),
        BehaviorGoal('bhv_screen_in_bed', avoid: false, days: 1),
      ],
      inputs: fixtureInputs(),
      today: '2026-07-29',
    ),
    'activities': () => const ActivityGoalsScreen(
      goals: [ActivityGoal(kNapGoal), ActivityGoal('running', days: 2)],
    ),
    'overview': () => PlanOverviewScreen(
      now: planToday,
      active: fixtureActive,
      inputs: fixtureInputs(),
    ),
    'overview, no data': () => PlanOverviewScreen(
      now: planToday,
      active: fixtureActive,
      inputs: const PlanInputs(),
    ),
    'results': () => const WeeklyResultsScreen(
      result: WeekResult(
        weekStart: planWeek,
        planId: 'sleep',
        planName: 'Sleep Deeper',
        goals: [
          GoalSnap('Avoid Late Meal', 3, 3),
          GoalSnap('88%+ Sleep Performance', 0, 7),
        ],
      ),
    ),
    'home card': () => Scaffold(
      body: ListView(
        children: [
          HomeMyPlan(
            now: planToday,
            active: fixtureActive,
            inputs: fixtureInputs(),
          ),
        ],
      ),
    ),
    'home card, empty': () =>
        Scaffold(body: ListView(children: const [HomeMyPlan()])),
  };

  for (final scale in [1.0, 3.1]) {
    for (final e in screens.entries) {
      testWidgets('${e.key} builds at ${scale}x text', (t) async {
        t.view.physicalSize = const Size(1170, 2532);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        await t.pumpWidget(_app(e.value(), scale));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        final list = find.byType(Scrollable);
        if (list.evaluate().isNotEmpty) {
          final st = t.state<ScrollableState>(list.first);
          st.position.jumpTo(st.position.maxScrollExtent);
          await t.pump();
          expect(t.takeException(), isNull);
        }
      });
    }
  }
}
