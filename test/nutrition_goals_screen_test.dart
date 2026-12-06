import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/expenditure.dart';
import 'package:openstrap_edge/compute/nutrition_plan.dart';
import 'package:openstrap_edge/data/nutrition_goals.dart';
import 'package:openstrap_edge/ui2/nutrition/nutrition_goals_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

final _key = GlobalKey();

GoalsInputs _inputs({bool noExp = false, NutritionGoals? goals}) => GoalsInputs(
      goals: goals ?? const NutritionGoals(),
      expenditure:
          noExp ? null : const ExpenditureEstimate(2650, ExpenditureSource.strap, 12),
      weightKg: 80,
    );

Future<void> _loadIcons() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final family = entry['family'] as String;
    if (!family.contains('packages/')) continue;
    final loader = FontLoader(family);
    for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
}

Widget _app(Widget screen, {double scale = 1}) => MediaQuery(
      data: MediaQueryData(
          size: const Size(390, 844), textScaler: TextScaler.linear(scale)),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: RepaintBoundary(key: _key, child: screen),
      ),
    );

Future<void> _shoot(WidgetTester t, String name) async {
  final dir = Platform.environment['NUTRI_SHOTS'];
  if (dir == null) return;
  final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return bytes!.buffer.asUint8List();
  });
  File('$dir/$name.png').writeAsBytesSync(png!);
}

Future<void> _next(WidgetTester t, [String label = 'NEXT']) async {
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await _loadIcons();
  });

  test('plan: budget, pace and end date follow the goal', () {
    final p = planGoal(
        goal: GoalKind.lose,
        rateKgPerWeek: .5,
        expenditureKcal: 2650,
        weightKg: 80,
        targetKg: 76,
        now: DateTime(2026, 12, 6));
    expect(p.budgetKcal, 2100);
    expect(p.paceKgPerWeek, closeTo(-.5, .01));
    expect(p.weeks, closeTo(8, .1));
    expect(p.endDate, DateTime(2027, 1, 31));
    expect(p.limited, isFalse);
    // target on the wrong side: no date, never invented
    expect(
        planGoal(
                goal: GoalKind.lose,
                rateKgPerWeek: .5,
                expenditureKcal: 2650,
                weightKg: 80,
                targetKg: 85)
            .endDate,
        isNull);
    expect(planGoal(goal: GoalKind.lose, rateKgPerWeek: .5).budgetKcal, isNull);
    // a fast pace at low expenditure is held back and says so
    final f = planGoal(
        goal: GoalKind.lose,
        rateKgPerWeek: 1,
        expenditureKcal: 2000,
        weightKg: 70,
        targetKg: 65);
    expect(f.budgetKcal, 1500);
    expect(f.limited, isTrue);
  });

  test('the slider only offers paces the budget can deliver', () {
    // Gaining tops out at 0.5 kg a week, whatever you burn.
    expect(maxRateFor(GoalKind.gain, 2500), .5);
    expect(maxRateFor(GoalKind.gain, null), .5);
    // Losing: a quarter of 2,000 is 500 kcal a day, 0.45 kg a week.
    expect(maxRateFor(GoalKind.lose, 2000), closeTo(.45, 1e-9));
    // At the top pace the plan gives exactly what was asked.
    final p = planGoal(
        goal: GoalKind.lose,
        rateKgPerWeek: maxRateFor(GoalKind.lose, 2000),
        expenditureKcal: 2000);
    expect(p.limited, isFalse);
    final g = planGoal(
        goal: GoalKind.gain, rateKgPerWeek: .5, expenditureKcal: 1500);
    expect(g.limited, isFalse);
    expect(g.paceKgPerWeek, closeTo(.5, .01));
    expect(ratePresetsFor(GoalKind.gain), [0.15, 0.25, 0.5]);
  });

  testWidgets('gaining: one pace on every card', (t) async {
    t.view.physicalSize = const Size(780, 1900);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(NutritionGoalsScreen(
      inputs: _inputs(),
      onSave: (g, tk) async {},
    )));
    await t.pumpAndSettle();
    await t.tap(find.text('Gain weight'));
    await t.pump();
    await _next(t);
    // Standard for gaining is 0.25 kg a week: 275 kcal over 2,650.
    expect(find.text('2,925 kcal'), findsOneWidget);
    expect(find.textContaining('Gaining faster mostly adds fat'), findsOneWidget);
    await _shoot(t, 'nutri_gain_rate');
    await _next(t);
    expect(find.text('+0.25 kg a week'), findsOneWidget);
    expect(find.textContaining('275 kcal a day more than you burn'), findsOneWidget);
    expect(find.textContaining('resting and active together'), findsOneWidget);
    expect(find.textContaining('At 0.25 kg a week'), findsOneWidget);
    expect(find.textContaining('a fifth'), findsNothing);
    await _shoot(t, 'nutri_gain_plan');
  });

  testWidgets('the flow computes, edits and saves', (t) async {
    t.view.physicalSize = const Size(780, 1900);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    NutritionGoals? saved;
    double? savedTarget;
    await t.pumpWidget(_app(NutritionGoalsScreen(
      inputs: _inputs(),
      onSave: (g, tk) async {
        saved = g;
        savedTarget = tk;
      },
    )));
    await t.pumpAndSettle();
    expect(find.text('What is your goal?'), findsOneWidget);
    await _shoot(t, 'nutri_d2_goals_1');
    await t.tap(find.text('Lose weight'));
    await t.pump();
    await _next(t);
    expect(find.text('2,100 kcal'), findsOneWidget);
    expect(find.text('76.0'), findsOneWidget, reason: 'target defaults to 5 % less');
    await _shoot(t, 'nutri_d2_goals_2');
    await _next(t);
    expect(find.text('Estimated end date'.toUpperCase()), findsOneWidget);
    await _shoot(t, 'nutri_d2_goals_3');
    await _next(t);
    expect(find.text('2,100'), findsOneWidget);
    expect(find.text('144'), findsOneWidget);
    await _shoot(t, 'nutri_d2_goals_4');
    // edit calories by hand: the page flips to Manual and keeps the number
    await t.tap(find.text('Calories'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '1800');
    await t.tap(find.text('DONE'));
    await t.pumpAndSettle();
    expect(find.text('1,800'), findsOneWidget);
    expect(find.textContaining('add up to'), findsOneWidget);
    await _next(t, 'SAVE TARGETS');
    expect(saved!.mode, GoalMode.manual);
    expect(saved!.kcal, 1800);
    expect(saved!.proteinG, 144);
    expect(saved!.goal, GoalKind.lose);
    expect(savedTarget, 76);
  });

  testWidgets('default save round-trips through preferences', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(780, 1900);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(NutritionGoalsScreen(inputs: _inputs())));
    await t.pumpAndSettle();
    await _next(t); // maintain: goal -> summary -> targets
    await _next(t);
    await t.runAsync(() async {
      await t.tap(find.text('SAVE TARGETS'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    final g = await t.runAsync(NutritionGoals.load);
    expect(g!.kcal, 2650);
    expect(g.hasTargets, isTrue);
    expect(g.mode, GoalMode.auto);
  });

  testWidgets('no expenditure: nothing invented, manual still works', (t) async {
    t.view.physicalSize = const Size(780, 1900);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(NutritionGoalsScreen(inputs: _inputs(noExp: true))));
    await t.pumpAndSettle();
    await _next(t);
    await _next(t);
    expect(find.text('Set'), findsNWidgets(4));
    expect(find.text('No estimate of what you burn yet'), findsOneWidget);
    await _shoot(t, 'nutri_d2_goals_noexp');
  });

  for (final scale in [3.0, 3.1]) {
    testWidgets('no overflow at ${scale}x text, every step', (t) async {
      t.view.physicalSize = const Size(780, 4800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(
          NutritionGoalsScreen(inputs: _inputs(), onSave: (_, _) async {}),
          scale: scale));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.text('Lose weight'));
      await t.pump();
      for (var i = 0; i < 3; i++) {
        await _next(t);
        expect(t.takeException(), isNull, reason: 'step ${i + 2}');
        if (scale == 3.0) await _shoot(t, 'nutri_d2_goals_3x_${i + 2}');
      }
      await t.tap(find.text('MORE NUTRIENTS'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
