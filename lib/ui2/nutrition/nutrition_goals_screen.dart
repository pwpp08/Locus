// NUTRITION TARGETS — a short flow: goal (lose, maintain, gain), then for a
// weight goal the target weight and pace, a summary that says in plain words
// what the pace and the daily budget mean, and finally the numbers themselves
// (calories, protein, carbs, fat, and fibre, sugar and sodium under "More
// nutrients"), every one editable.
//
// AUTO works the calorie budget out from the expenditure estimate
// (compute/expenditure.dart) and the goal's pace; protein is 1.8 g per kg,
// fat at least a quarter of calories, carbs the rest (NutritionGoals.compute).
// MANUAL keeps whatever is typed. A figure that cannot be worked out because
// an input is missing stays empty ("Set") rather than being guessed.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../compute/expenditure.dart';
import '../../compute/nutrition_plan.dart';
import '../../data/day_label.dart';
import '../../data/db.dart';
import '../../data/journal_fields.dart' show weightTrendEwma;
import '../../data/nutrition_goals.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';
import 'nutrition_trends_screen.dart'
    show nutritionImperial, nutritionPage, nutritionVeil;

/// Opens the targets flow.
Future<void> openNutritionGoals(BuildContext c) => Navigator.of(c).push(
      themedRoute((_) => const NutritionGoalsScreen(),
          name: 'NutritionGoalsScreen'),
    );

const String kTargetWeightKey = 'nutrition.target_weight_kg';
const double _kgPerLb = 0.45359237;

/// What the flow needs to know before it starts.
class GoalsInputs {
  const GoalsInputs({
    required this.goals,
    this.expenditure,
    this.weightKg,
    this.targetKg,
  });

  /// The targets saved so far (unset defaults the first time).
  final NutritionGoals goals;
  final ExpenditureEstimate? expenditure;

  /// The smoothed journal weight when there is a recent one, else the weight
  /// in the profile, else null.
  final double? weightKg;
  final double? targetKg;
}

Future<GoalsInputs> loadGoalsInputs() async {
  final goals = await NutritionGoals.load();
  final sp = await SharedPreferences.getInstance();
  final target = sp.getDouble(kTargetWeightKey);
  ExpenditureEstimate? est;
  double? weight;
  try {
    final db = await LocalDb.instance;
    est = await estimateExpenditure(db);
    final now = DateTime.now();
    final since = dayLabelOf(DateTime(now.year, now.month, now.day - 120));
    final rows = await db.query('journal_metric',
        where: "field = 'weight_kg' AND date >= ?", whereArgs: [since]);
    final raw = <String, double>{
      for (final r in rows)
        if ((r['value'] as num?) != null && (r['value'] as num) > 0)
          r['date'] as String: (r['value'] as num).toDouble(),
    };
    final trend = weightTrendEwma(raw);
    if (trend.isNotEmpty) {
      final k = (trend.keys.toList()..sort()).last;
      if (calendarDaysBetween(DateTime.parse(k), now).abs() <= 30) {
        weight = trend[k];
      }
    }
  } catch (_) {
    // No database: the flow still works with typed numbers.
  }
  if (weight == null) {
    try {
      final raw = sp.getString('local_profile_json');
      if (raw != null) {
        final w = (jsonDecode(raw) as Map)['weight_kg'];
        if (w is num && w > 0) weight = w.toDouble();
      }
    } catch (_) {}
  }
  return GoalsInputs(
    goals: goals,
    expenditure: est,
    weightKg: weight,
    targetKg: target != null && target > 0 ? target : null,
  );
}

const String _kAutoRefreshedKey = 'nutrition.goals.auto_refreshed';

/// The saved goals, with an AUTO plan brought up to date first. AUTO means the
/// budget follows what you burn, but the numbers used to be worked out once,
/// at setup, and then kept: a burn estimate that moved (weeks more band data,
/// a food log long enough for the adaptive one) never reached the target. Now
/// once a day the plan is worked out again from the current estimate and the
/// saved goal, pace and protein. MANUAL numbers are never touched.
Future<NutritionGoals> refreshAutoGoals(
    {DateTime? now, Future<GoalsInputs> Function()? inputs}) async {
  final g = await NutritionGoals.load();
  if (g.mode != GoalMode.auto || !g.hasTargets) return g;
  final sp = await SharedPreferences.getInstance();
  final today = dayLabelOf(now ?? DateTime.now());
  if (sp.getString(_kAutoRefreshedKey) == today) return g;
  final i = await (inputs ?? loadGoalsInputs)();
  await sp.setString(_kAutoRefreshedKey, today);
  final est = i.expenditure;
  final w = i.weightKg;
  if (est == null || w == null) return g;
  final n = NutritionGoals.compute(
    expenditureKcal: est.kcal,
    weightKg: w,
    goal: g.goal,
    rateKgPerWeek: math.min(g.rateKgPerWeek, maxRateFor(g.goal, est.kcal)),
    proteinGPerKg: g.proteinGPerKg,
  ).copyWith(sugarG: g.sugarG, clearSugar: g.sugarG == null);
  if (n.toJson().toString() == g.toJson().toString()) return g;
  await n.save();
  return n;
}

Future<void> _saveDefault(NutritionGoals g, double? targetKg) async {
  await g.save();
  final sp = await SharedPreferences.getInstance();
  if (targetKg == null) {
    await sp.remove(kTargetWeightKey);
  } else {
    await sp.setDouble(kTargetWeightKey, targetKg);
  }
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _date(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

String _int(double? v) {
  if (v == null || !v.isFinite) return '—';
  final r = v.round();
  final s = r.abs().toString();
  final b = StringBuffer(r < 0 ? '−' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

enum _Step { goal, rate, summary, targets }

enum _T { kcal, protein, carbs, fat, fibre, sugar, sodium }

// ══════════════════ the screen ══════════════════

class NutritionGoalsScreen extends StatefulWidget {
  /// Inputs to start from instead of reading the database (tests, gallery).
  final GoalsInputs? inputs;

  /// Where Save goes. Defaults to [NutritionGoals.save] and the target-weight
  /// preference.
  final Future<void> Function(NutritionGoals goals, double? targetKg)? onSave;

  const NutritionGoalsScreen({super.key, this.inputs, this.onSave});

  @override
  State<NutritionGoalsScreen> createState() => _NutritionGoalsScreenState();
}

class _NutritionGoalsScreenState extends State<NutritionGoalsScreen> {
  GoalsInputs? _in;
  GoalKind _goal = GoalKind.maintain;
  double _rate = 0.5;
  double? _targetKg;
  GoalMode _mode = GoalMode.auto;
  final Map<_T, double?> _v = {};
  final Set<_T> _dirty = {};
  int _stepIdx = 0;
  bool _more = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.inputs != null) {
      _apply(widget.inputs!);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final i = await loadGoalsInputs();
        if (mounted) setState(() => _apply(i));
      });
    }
  }

  void _apply(GoalsInputs i) {
    _in = i;
    final g = i.goals;
    _goal = g.goal;
    _rate = clampRate(
        g.rateKgPerWeek, maxRateFor(g.goal, i.expenditure?.kcal));
    _mode = g.mode;
    _targetKg = i.targetKg ??
        (i.weightKg == null || g.goal == GoalKind.maintain
            ? null
            : defaultTargetKg(i.weightKg!, g.goal));
    _v
      ..[_T.kcal] = g.kcal
      ..[_T.protein] = g.proteinG
      ..[_T.carbs] = g.carbsG
      ..[_T.fat] = g.fatG
      ..[_T.fibre] = g.fibreG
      ..[_T.sugar] = g.sugarG
      ..[_T.sodium] = g.sodiumMg;
    if (g.hasTargets) {
      // Editing what is already set: start on the numbers.
      _stepIdx = _steps.length - 1;
    } else if (_mode == GoalMode.auto) {
      _recompute();
    }
  }

  // ── derived ──

  List<_Step> get _steps => _goal == GoalKind.maintain
      ? const [_Step.goal, _Step.summary, _Step.targets]
      : const [_Step.goal, _Step.rate, _Step.summary, _Step.targets];

  _Step get _step => _steps[_stepIdx.clamp(0, _steps.length - 1)];

  double? get _weight => _in?.weightKg;

  /// The slider's end: the fastest pace the budget can really deliver.
  double get _maxRate => maxRateFor(_goal, _in?.expenditure?.kcal);

  /// The presets this goal offers, only those the plan can deliver.
  List<double> get _presets =>
      [for (final r in ratePresetsFor(_goal)) if (r <= _maxRate + 1e-9) r];

  GoalPlan get _plan => planGoal(
        goal: _goal,
        rateKgPerWeek: _rate,
        expenditureKcal: _in?.expenditure?.kcal,
        weightKg: _weight,
        targetKg: _targetKg,
      );

  bool get _hasAll =>
      _v[_T.kcal] != null &&
      _v[_T.protein] != null &&
      _v[_T.carbs] != null &&
      _v[_T.fat] != null;

  /// Auto numbers from the goal. Values the person typed are kept.
  void _recompute() {
    final i = _in;
    if (i == null || _mode != GoalMode.auto) return;
    final est = i.expenditure;
    if (est == null) return;
    final w = _weight;
    if (w == null) {
      if (!_dirty.contains(_T.kcal)) {
        _v[_T.kcal] = planGoal(
                goal: _goal,
                rateKgPerWeek: _rate,
                expenditureKcal: est.kcal)
            .budgetKcal;
      }
      return;
    }
    final g = NutritionGoals.compute(
      expenditureKcal: est.kcal,
      weightKg: w,
      goal: _goal,
      rateKgPerWeek: _rate,
      proteinGPerKg: i.goals.proteinGPerKg,
    );
    void put(_T k, double? v) {
      if (!_dirty.contains(k)) _v[k] = v;
    }

    put(_T.kcal, g.kcal);
    put(_T.protein, g.proteinG);
    put(_T.carbs, g.carbsG);
    put(_T.fat, g.fatG);
    put(_T.fibre, g.fibreG);
    put(_T.sodium, g.sodiumMg);
  }

  void _set(_T k, double? v) => setState(() {
        _v[k] = v;
        _dirty.add(k);
        _mode = GoalMode.manual;
      });

  void _setMode(GoalMode m) => setState(() {
        _mode = m;
        if (m == GoalMode.auto) {
          _dirty.clear();
          _recompute();
        }
      });

  void _pickGoal(GoalKind g) => setState(() {
        if (g != _goal && g != GoalKind.maintain) {
          // Gaining and losing have their own paces: start on Standard.
          _rate = clampRate(ratePresetsFor(g)[1], maxRateFor(g, _in?.expenditure?.kcal));
        }
        _goal = g;
        final w = _weight;
        if (g == GoalKind.maintain) {
          _targetKg = null;
        } else if (w != null) {
          final t = _targetKg;
          final wrongSide = t == null ||
              (g == GoalKind.lose ? t >= w : t <= w);
          if (wrongSide) _targetKg = defaultTargetKg(w, g);
        }
        _recompute();
      });

  void _setRate(double r) => setState(() {
        _rate = clampRate(r, _maxRate);
        _recompute();
      });

  bool get _canNext => switch (_step) {
        _Step.targets => _hasAll,
        _ => true,
      };

  Future<void> _next() async {
    if (_step != _Step.targets) {
      setState(() {
        _stepIdx++;
        if (_step == _Step.targets) _recompute();
      });
      return;
    }
    if (!_hasAll || _saving) return;
    setState(() => _saving = true);
    final old = _in!.goals;
    final w = _weight;
    final p = _v[_T.protein];
    final g = NutritionGoals(
      mode: _mode,
      goal: _goal,
      rateKgPerWeek: _rate,
      proteinGPerKg: p != null && w != null && w > 0
          ? (p / w * 100).round() / 100
          : old.proteinGPerKg,
      kcal: _v[_T.kcal],
      proteinG: p,
      carbsG: _v[_T.carbs],
      fatG: _v[_T.fat],
      fibreG: _v[_T.fibre],
      sugarG: _v[_T.sugar],
      sodiumMg: _v[_T.sodium],
    );
    try {
      await (widget.onSave ?? _saveDefault)(
          g, _goal == GoalKind.maintain ? null : _targetKg);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _back() {
    if (_stepIdx > 0) {
      setState(() => _stepIdx--);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  // ── build ──

  @override
  Widget build(BuildContext c) {
    if (_in == null) {
      return nutritionPage(
        c,
        Column(children: [
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: S.x4),
              child: NavBar('Targets')),
          const Expanded(
              child: Center(child: CircularProgressIndicator.adaptive())),
        ]),
      );
    }
    final imperial = nutritionImperial(c);
    final last = _step == _Step.targets;
    return PopScope(
      canPop: _stepIdx == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: nutritionPage(
        c,
        Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: NavBar('Targets', onBack: _back),
            ),
            _Progress(count: _steps.length, at: _stepIdx),
            Expanded(
              child: ListView(
                padding:
                    const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x4),
                children: [
                  switch (_step) {
                    _Step.goal => _goalStep(c),
                    _Step.rate => _rateStep(c, imperial),
                    _Step.summary => _summaryStep(c),
                    _Step.targets => _targetsStep(c),
                  },
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
              child: BigButton(
                last ? 'Save targets' : 'Next',
                soft: !_canNext,
                busy: _saving,
                onTap: _canNext ? _next : null,
              ),
            ),
          ]),
      ),
    );
  }

  Widget _title(BuildContext c, String t, [String? sub]) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t, style: F.t2.copyWith(color: p.ink)),
        if (sub != null) ...[
          const SizedBox(height: S.x1),
          Text(sub, style: F.cap.copyWith(color: p.ink2, height: 1.4)),
        ],
      ]),
    );
  }

  // ── 1 · goal ──

  Widget _goalStep(BuildContext c) {
    final opts = [
      (GoalKind.lose, LucideIcons.trendingDown, 'Lose weight',
          'Eat a little under what you burn'),
      (GoalKind.maintain, LucideIcons.minus, 'Maintain weight',
          'Eat about what you burn'),
      (GoalKind.gain, LucideIcons.trendingUp, 'Gain weight',
          'Eat a little over what you burn'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _title(c, 'What is your goal?'),
      for (final (g, icon, name, line) in opts) ...[
        _GoalCard(
          icon: icon,
          title: name,
          line: line,
          selected: _goal == g,
          onTap: () => _pickGoal(g),
        ),
        const SizedBox(height: S.x2),
      ],
    ]);
  }

  // ── 2 · target weight and pace ──

  double _u(double kg, bool imperial) => imperial ? kg / _kgPerLb : kg;
  double _kg(double v, bool imperial) => imperial ? v * _kgPerLb : v;

  Widget _rateStep(BuildContext c, bool imperial) {
    final p = P.of(c);
    final plan = _plan;
    final unit = imperial ? 'lb' : 'kg';
    final w = _weight;
    final preset = presetOf(_rate, _goal);
    final maxRate = _maxRate;
    final span = maxRate - kRateMin;
    String amount(double kg) =>
        _u(kg, imperial).toStringAsFixed(imperial ? 1 : 2);
    String pct(double kg) =>
        w == null ? '—' : '${ratePercent(kg, w).toStringAsFixed(1)}%';
    final frac = span <= 0 ? 1.0 : (_rate - kRateMin) / span;

    Widget chip(String big, String small) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(S.x3),
            decoration: BoxDecoration(
                color: HM.card, borderRadius: R.rLg),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(big,
                        style: F
                            .num(F.head)
                            .copyWith(color: p.ink, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: S.half),
                  Text(small,
                      style: F.over.copyWith(color: p.ink3),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ]),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        chip(plan.budgetKcal == null ? '—' : '${_int(plan.budgetKcal)} kcal',
            'daily budget'),
        const SizedBox(width: S.x2),
        chip(plan.endDate == null ? '—' : _date(plan.endDate!),
            'projected end date'),
      ]),
      const SizedBox(height: S.x5),
      _title(c, 'Target weight'),
      _Stepper(
        value: _targetKg == null
            ? null
            : _u(_targetKg!, imperial).toStringAsFixed(1),
        unit: unit,
        hint: w == null ? 'Add your weight in the journal' : null,
        onMinus: () => setState(() {
          final base = _targetKg ?? w;
          if (base != null) {
            _targetKg = _kg(
                (_u(base, imperial) * 2).round() / 2 - (imperial ? 1 : .5),
                imperial);
          }
        }),
        onPlus: () => setState(() {
          final base = _targetKg ?? w;
          if (base != null) {
            _targetKg = _kg(
                (_u(base, imperial) * 2).round() / 2 + (imperial ? 1 : .5),
                imperial);
          }
        }),
        onTap: () async {
          final r = await _askNumber(
              c, 'Target weight', unit,
              _targetKg == null ? null : _u(_targetKg!, imperial),
              decimals: 1);
          if (r != null && r.value != null && r.value! > 0) {
            setState(() => _targetKg = _kg(r.value!, imperial));
          }
        },
      ),
      if (_targetKg != null && w != null && plan.endDate == null && plan.budgetKcal != null)
        Padding(
          padding: const EdgeInsets.only(top: S.x2),
          child: Text(
            _goal == GoalKind.lose
                ? 'Your target is not below your current weight, so there is no end date.'
                : 'Your target is not above your current weight, so there is no end date.',
            style: F.cap.copyWith(color: p.ink3),
            textAlign: TextAlign.center,
          ),
        ),
      const SizedBox(height: S.x5),
      _title(c, 'Goal rate'),
      Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x1),
          decoration: BoxDecoration(color: p.card2, borderRadius: R.rSm),
          child: Text(
            preset == null
                ? 'Custom'
                : preset == 1
                    ? '${kRateNames[1]} · recommended'
                    : kRateNames[preset],
            style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w700),
          ),
        ),
      ),
      const SizedBox(height: S.x2),
      Scrubber(
        value: frac.clamp(0.0, 1.0),
        label: 'Goal rate',
        describe: (f) =>
            '${amount(clampRate(kRateMin + f * span, maxRate))} $unit per week',
        step: span <= 0 ? 1.0 : kRateStep / span,
        onChanged: (f) => _setRate(kRateMin + f * span),
        child: SizedBox(
          height: S.tap,
          width: double.infinity,
          child: CustomPaint(
            painter: _SliderPainter(
              v: frac.clamp(0.0, 1.0),
              marks: [
                for (final r in _presets)
                  if (span > 0) (r - kRateMin) / span,
              ],
              track: p.track,
              fill: p.ink,
              ring: p.bg,
            ),
          ),
        ),
      ),
      const SizedBox(height: S.x2),
      Row(children: [
        for (var i = 0; i < _presets.length; i++) ...[
          if (i > 0) const SizedBox(width: S.x2),
          Expanded(
            child: _PresetChip(
              label: kRateNames[i],
              selected: preset == i,
              onTap: () => _setRate(_presets[i]),
            ),
          ),
        ],
      ]),
      const SizedBox(height: S.x2),
      Text(
        _goal == GoalKind.gain
            ? 'Up to ${amount(kGainRateMax)} $unit a week. Gaining faster mostly adds fat.'
            : maxRate < kRateMax
                ? 'Up to ${amount(maxRate)} $unit a week for you. Faster would cut more than a quarter of what you burn, or take the budget under 1,200 kcal.'
                : 'Up to ${amount(maxRate)} $unit a week.',
        style: F.cap.copyWith(color: p.ink3),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: S.x4),
      _RateTable(
        unit: unit,
        week: (amount(_rate), pct(_rate)),
        month: (amount(_rate * kWeeksPerMonth), pct(_rate * kWeeksPerMonth)),
      ),
    ]);
  }

  // ── 3 · summary ──

  String _sourceLine(ExpenditureEstimate e) => switch (e.source) {
        ExpenditureSource.adaptive =>
          'worked out from your food log and weight trend over ${e.days} days',
        ExpenditureSource.strap =>
          'measured by your band over ${e.days} days',
        ExpenditureSource.formula =>
          'estimated from your age, height, weight and sex',
      };

  Widget _summaryStep(BuildContext c) {
    final imperial = nutritionImperial(c);
    final unit = imperial ? 'lb' : 'kg';
    final plan = _plan;
    final est = _in?.expenditure;
    final maintain = _goal == GoalKind.maintain;
    final pace = plan.paceKgPerWeek;
    String amount(double kg) =>
        _u(kg.abs(), imperial).toStringAsFixed(imperial ? 1 : 2);
    final w = _weight;

    // One pace on every card: the one the budget really gives.
    final shown = pace?.abs() ?? _rate;
    final daily = plan.budgetKcal != null && est != null
        ? (plan.budgetKcal! - est.kcal).abs()
        : _rate * kKcalPerKg / 7;
    final rateValue = maintain
        ? 'Hold weight'
        : '${_goal == GoalKind.lose ? '−' : '+'}${amount(shown)} $unit a week';
    final rateLine = maintain
        ? 'Your budget matches what you burn, so your weight should stay about where it is. It will still wander a little from day to day.'
        : '${w == null ? 'The pace you picked' : 'That is ${ratePercent(shown, w).toStringAsFixed(1)}% of your body weight a week'}. '
            'To get there you eat about ${_int(daily)} kcal a day ${_goal == GoalKind.lose ? 'less' : 'more'} than you burn. '
            'Real progress depends on how closely you follow it.';

    String budgetLine;
    if (plan.budgetKcal == null || est == null) {
      budgetLine =
          'There is no estimate of what you burn yet. Wear your band for a few days, or add your age, height, weight and sex to your profile. You can still type your own numbers on the next page.';
    } else {
      final diff = plan.budgetKcal! - est.kcal;
      budgetLine =
          'You burn about ${_int(est.kcal)} kcal a day, resting and active together, ${_sourceLine(est)}. '
          '${maintain ? 'Your budget matches it.' : 'Your budget is that ${diff < 0 ? 'minus' : 'plus'} ${_int(diff.abs())} kcal.'}';
    }

    String endLine;
    if (plan.endDate != null && _targetKg != null) {
      endLine =
          'At ${amount(shown)} $unit a week you reach ${_u(_targetKg!, imperial).toStringAsFixed(1)} $unit in around ${plan.weeks!.round()} weeks. Weight does not move in a straight line, so treat this as a rough guide.';
    } else if (_targetKg == null || w == null) {
      endLine =
          'Add a target weight, and your weight in the journal, and the date is worked out here.';
    } else {
      endLine = 'There is no date because the target is on the wrong side of your current weight, or the pace is too small to reach it.';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _title(c, 'Your plan', 'Here is what the numbers mean.'),
      _SummaryCard(title: 'Goal rate', value: rateValue, line: rateLine),
      const SizedBox(height: S.x2),
      _SummaryCard(
        title: 'Daily budget',
        value: plan.budgetKcal == null ? '—' : '${_int(plan.budgetKcal)} kcal',
        line: budgetLine,
      ),
      if (!maintain) ...[
        const SizedBox(height: S.x2),
        _SummaryCard(
          title: 'Estimated end date',
          value: plan.endDate == null ? '—' : _date(plan.endDate!),
          line: endLine,
        ),
      ],
    ]);
  }

  // ── 4 · the numbers ──

  Widget _targetsStep(BuildContext c) {
    final p = P.of(c);
    final kcal = _v[_T.kcal];
    final auto = _mode == GoalMode.auto;
    final w = _weight;
    final noBasis = auto && _in?.expenditure == null && !_hasAll;

    double? share(double? g, double per) =>
        kcal == null || g == null || kcal <= 0 ? null : g * per / kcal;
    String pctOf(double? s) => s == null ? '' : '${(s * 100).round()}% of calories';

    final rows = <_TargetRow>[
      _TargetRow(
        label: 'Calories',
        unit: 'kcal',
        value: kcal,
        color: p.ink,
        icon: LucideIcons.flame,
        frac: kcal == null ? 0 : 1,
        sub: auto && !_dirty.contains(_T.kcal) && kcal != null ? 'From your goal' : '',
        onTap: () => _edit(c, _T.kcal, 'Calories', 'kcal'),
      ),
      _TargetRow(
        label: 'Protein',
        unit: 'g',
        value: _v[_T.protein],
        color: NC.protein,
        icon: LucideIcons.beef,
        frac: share(_v[_T.protein], 4) ?? 0,
        sub: auto && w != null && !_dirty.contains(_T.protein)
            ? '${(_in!.goals.proteinGPerKg).toStringAsFixed(1)} g per kg body weight'
            : pctOf(share(_v[_T.protein], 4)),
        onTap: () => _edit(c, _T.protein, 'Protein', 'g'),
      ),
      _TargetRow(
        label: 'Carbs',
        unit: 'g',
        value: _v[_T.carbs],
        color: NC.carbs,
        icon: LucideIcons.wheat,
        frac: share(_v[_T.carbs], 4) ?? 0,
        sub: pctOf(share(_v[_T.carbs], 4)),
        onTap: () => _edit(c, _T.carbs, 'Carbs', 'g'),
      ),
      _TargetRow(
        label: 'Fat',
        unit: 'g',
        value: _v[_T.fat],
        color: NC.fat,
        icon: LucideIcons.droplet,
        frac: share(_v[_T.fat], 9) ?? 0,
        sub: pctOf(share(_v[_T.fat], 9)),
        onTap: () => _edit(c, _T.fat, 'Fat', 'g'),
      ),
    ];
    final more = <_TargetRow>[
      _TargetRow(
        label: 'Fibre',
        unit: 'g',
        value: _v[_T.fibre],
        color: NC.fibre,
        icon: LucideIcons.leaf,
        frac: _v[_T.fibre] == null ? 0 : 1,
        sub: 'At least',
        onTap: () => _edit(c, _T.fibre, 'Fibre', 'g', optional: true),
      ),
      _TargetRow(
        label: 'Sugar',
        unit: 'g',
        value: _v[_T.sugar],
        color: NC.sugar,
        icon: LucideIcons.apple,
        frac: _v[_T.sugar] == null ? 0 : 1,
        sub: 'Up to',
        onTap: () => _edit(c, _T.sugar, 'Sugar', 'g', optional: true),
      ),
      _TargetRow(
        label: 'Sodium',
        unit: 'mg',
        value: _v[_T.sodium],
        color: NC.sodium,
        icon: LucideIcons.zap,
        frac: _v[_T.sodium] == null ? 0 : 1,
        sub: 'Up to',
        onTap: () => _edit(c, _T.sodium, 'Sodium', 'mg', optional: true),
      ),
    ];

    // Do the macros add up to the calories?
    final pv = _v[_T.protein], cv = _v[_T.carbs], fv = _v[_T.fat];
    double? macroKcal;
    if (pv != null && cv != null && fv != null) {
      macroKcal = pv * 4 + cv * 4 + fv * 9;
    }
    final off = kcal != null && macroKcal != null && kcal > 0
        ? macroKcal - kcal
        : null;
    final mismatch = off != null && off.abs() / kcal! > .05;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _title(c, 'Your daily targets'),
      RangeSegments(
        const ['Auto', 'Manual'],
        auto ? 0 : 1,
        (i) => _setMode(i == 0 ? GoalMode.auto : GoalMode.manual),
        width: null,
      ),
      Padding(
        padding: const EdgeInsets.only(top: S.x3, bottom: S.x3),
        child: Text(
          auto
              ? 'Calories come from your goal and what you burn. Protein is set by body weight, fat is at least a quarter of calories and carbs take the rest. Tap any number to change it.'
              : 'Type the numbers you want. Nothing is changed for you.',
          style: F.cap.copyWith(color: p.ink2, height: 1.4),
        ),
      ),
      if (noBasis)
        Padding(
          padding: const EdgeInsets.only(bottom: S.x3),
          child: StatusCard(
            'No estimate of what you burn yet',
            'Auto needs it to work out calories. Wear your band for a few days, or type your own numbers.',
            fix: 'Type my own',
            icon: LucideIcons.activity,
            onFix: () => _setMode(GoalMode.manual),
          ),
        ),
      nutritionVeil(
        pad: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Container(height: S.hair, color: p.line),
            rows[i],
          ],
          if (_more)
            for (final r in more) ...[
              Container(height: S.hair, color: p.line),
              r,
            ],
        ]),
      ),
      Center(
        child: TextAction(
          _more ? 'Fewer nutrients' : 'More nutrients',
          () => setState(() => _more = !_more),
          icon: _more ? LucideIcons.chevronUp : LucideIcons.chevronDown,
        ),
      ),
      if (mismatch) ...[
        Padding(
          padding: const EdgeInsets.only(top: S.x1),
          child: Text(
            'Protein, carbs and fat add up to ${_int(macroKcal)} kcal, '
            '${_int(off.abs())} ${off > 0 ? 'more' : 'less'} than your calories.',
            textAlign: TextAlign.center,
            style: F.cap.copyWith(color: p.ink3, height: 1.4),
          ),
        ),
        Center(
          child: TextAction('Split macros for these calories', _split),
        ),
      ],
    ]);
  }

  /// Protein stays, fat goes to a quarter of calories, carbs take the rest.
  void _split() {
    final kcal = _v[_T.kcal];
    final w = _weight;
    final protein = _v[_T.protein] ?? (w == null ? null : _in!.goals.proteinGPerKg * w);
    if (kcal == null || protein == null) return;
    final fat = (.25 * kcal / 9).roundToDouble();
    final carbs = ((kcal - protein * 4 - fat * 9) / 4).clamp(0, 1e9).roundToDouble();
    setState(() {
      _v[_T.protein] = protein.roundToDouble();
      _v[_T.fat] = fat;
      _v[_T.carbs] = carbs;
      _dirty.addAll([_T.protein, _T.fat, _T.carbs]);
      _mode = GoalMode.manual;
    });
  }

  Future<void> _edit(BuildContext c, _T k, String name, String unit,
      {bool optional = false}) async {
    final r = await _askNumber(c, name, unit, _v[k],
        decimals: 0, canClear: optional && _v[k] != null);
    if (r == null) return;
    if (r.value == null) {
      _set(k, null);
    } else if (r.value! >= 0) {
      _set(k, r.value!.roundToDouble());
    }
  }
}

// ══════════════════ number entry ══════════════════

class _NumResult {
  final double? value;
  const _NumResult(this.value);
}

Future<_NumResult?> _askNumber(
  BuildContext c,
  String title,
  String unit,
  double? initial, {
  required int decimals,
  bool canClear = false,
}) =>
    AppSheet.show<_NumResult>(
      c,
      title: title,
      child: _NumberSheet(
        unit: unit,
        initial: initial,
        decimals: decimals,
        canClear: canClear,
      ),
    );

class _NumberSheet extends StatefulWidget {
  final String unit;
  final double? initial;
  final int decimals;
  final bool canClear;
  const _NumberSheet({
    required this.unit,
    required this.initial,
    required this.decimals,
    required this.canClear,
  });

  @override
  State<_NumberSheet> createState() => _NumberSheetState();
}

class _NumberSheetState extends State<_NumberSheet> {
  late final TextEditingController _c = TextEditingController(
      text: widget.initial == null
          ? ''
          : widget.initial!.toStringAsFixed(widget.decimals));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() {
    final v = double.tryParse(_c.text.trim().replaceAll(',', '.'));
    if (v == null || v < 0) return;
    Navigator.of(context).pop(_NumResult(v));
  }

  @override
  Widget build(BuildContext c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            label: widget.unit,
            controller: _c,
            autofocus: true,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
          ),
          const SizedBox(height: S.x4),
          BigButton('Done', onTap: _done),
          if (widget.canClear) ...[
            const SizedBox(height: S.x2),
            Center(
              child: TextAction('Clear this target',
                  () => Navigator.of(context).pop(const _NumResult(null))),
            ),
          ],
        ],
      );
}

// ══════════════════ pieces ══════════════════

class _Progress extends StatelessWidget {
  final int count, at;
  const _Progress({required this.count, required this.at});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Semantics(
      label: 'Step ${at + 1} of $count',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Row(children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: S.x1 + S.half),
            Expanded(
              child: Container(
                height: S.x1,
                decoration: BoxDecoration(
                  color: i <= at ? p.ink : p.line,
                  borderRadius: R.rPill,
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final IconData icon;
  final String title, line;
  final bool selected;
  final VoidCallback onTap;
  const _GoalCard({
    required this.icon,
    required this.title,
    required this.line,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$title. $line',
      child: Container(
        constraints: const BoxConstraints(minHeight: S.x16),
        padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
        decoration: BoxDecoration(
          color: selected
              ? Color.alphaBlend(p.ink.withValues(alpha: .12), HM.card)
              : HM.card,
          borderRadius: const BorderRadius.all(Radius.circular(HT.radius)),
        ),
        child: Row(children: [
          IconChip(icon, p.ink2, neutral: true),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      style: F.body
                          .copyWith(color: p.ink, fontWeight: FontWeight.w700)),
                  Text(line, style: F.cap.copyWith(color: p.ink3)),
                ]),
          ),
          const SizedBox(width: S.x3),
          Container(
            width: S.x6,
            height: S.x6,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? p.ink : null,
              border: selected
                  ? null
                  : Border.all(color: p.ink3, width: S.half),
            ),
            child: selected
                ? Icon(LucideIcons.check, size: I.sm, color: p.bg)
                : null,
          ),
        ]),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  final String? value;
  final String unit;
  final String? hint;
  final VoidCallback onMinus, onPlus, onTap;
  const _Stepper({
    required this.value,
    required this.unit,
    required this.onMinus,
    required this.onPlus,
    required this.onTap,
    this.hint,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget btn(IconData icon, String label, VoidCallback f) => Pressable(
          onTap: f,
          semanticLabel: label,
          child: Container(
            width: S.x10,
            height: S.x10,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
            child: Icon(icon, size: I.md, color: p.ink),
          ),
        );
    return nutritionVeil(
      pad: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
      child: Row(children: [
        btn(LucideIcons.minus, 'Lower target weight', onMinus),
        Expanded(
          child: Pressable(
            onTap: onTap,
            semanticLabel: 'Target weight, tap to type',
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(value ?? '—',
                          style: F.n34.copyWith(
                              color: p.ink, fontWeight: FontWeight.w700)),
                      const SizedBox(width: S.x1),
                      Text(unit,
                          style: F.head.copyWith(
                              color: p.ink2, fontWeight: FontWeight.w600)),
                    ]),
              ),
              if (hint != null)
                Text(hint!,
                    textAlign: TextAlign.center,
                    style: F.over.copyWith(color: p.ink3)),
            ]),
          ),
        ),
        btn(LucideIcons.plus, 'Raise target weight', onPlus),
      ]),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _PresetChip(
      {required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$label pace',
      child: Container(
        height: S.x10,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? p.ink : p.ink.withValues(alpha: .09),
          borderRadius: R.rLg,
        ),
        child: Text(label,
            maxLines: 1,
            style: F.cap.copyWith(
                color: selected ? p.bg : p.ink2, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

class _SliderPainter extends CustomPainter {
  final double v;
  final List<double> marks;
  final Color track, fill, ring;
  _SliderPainter({
    required this.v,
    required this.marks,
    required this.track,
    required this.fill,
    required this.ring,
  });

  @override
  void paint(Canvas canvas, Size s) {
    final y = s.height / 2;
    const th = S.x1;
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = th;
    canvas.drawLine(Offset(0, y), Offset(s.width, y), line..color = track);
    canvas.drawLine(Offset(0, y), Offset(s.width * v, y), line..color = fill);
    for (final m in marks) {
      canvas.drawCircle(Offset(s.width * m, y), S.half,
          Paint()..color = m <= v ? ring : fill.withValues(alpha: .55));
    }
    final x = s.width * v;
    canvas.drawCircle(Offset(x, y), S.x3 + S.half, Paint()..color = ring);
    canvas.drawCircle(Offset(x, y), S.x3, Paint()..color = fill);
  }

  @override
  bool shouldRepaint(_SliderPainter o) =>
      o.v != v || o.track != track || o.fill != fill || o.ring != ring;
}

class _RateTable extends StatelessWidget {
  final String unit;
  final (String, String) week, month;
  const _RateTable(
      {required this.unit, required this.week, required this.month});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget cell(String t, {bool head = false}) => SizedBox(
          width: S.x16 + S.x4,
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(head ? t.toUpperCase() : t,
                  style: head
                      ? F.over.copyWith(color: p.ink3)
                      : F.num(F.body).copyWith(
                          color: p.ink, fontWeight: FontWeight.w700)),
            ),
          ),
        );
    Widget row(String label, (String, String) v) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: S.x10),
          child: Row(children: [
            Expanded(
              child: Text(label,
                  style: F.body
                      .copyWith(color: p.ink, fontWeight: FontWeight.w600)),
            ),
            cell('${v.$1} $unit'),
            cell('${v.$2} BW'),
          ]),
        );
    return nutritionVeil(
      pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
      child: Column(children: [
        row('Per week', week),
        Container(height: S.hair, color: p.line),
        row('Per month', month),
      ]),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title, value, line;
  const _SummaryCard(
      {required this.title, required this.value, required this.line});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return nutritionVeil(
      pad: const EdgeInsets.all(S.x4),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 2,
                child: Text(title.toUpperCase(),
                    style: HM.kicker.copyWith(color: DC.pure)),
              ),
              Expanded(
                flex: 3,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(value,
                        style: F.num(F.head).copyWith(
                            color: p.ink, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: S.x2),
            Text(line, style: F.cap.copyWith(color: p.ink2, height: 1.5)),
          ]),
    );
  }
}

class _TargetRow extends StatelessWidget {
  final String label, unit, sub;
  final double? value;
  final Color color;
  final IconData icon;
  final double frac;
  final VoidCallback onTap;
  const _TargetRow({
    required this.label,
    required this.unit,
    required this.value,
    required this.color,
    required this.icon,
    required this.frac,
    required this.sub,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final set = value != null;
    return Pressable(
      onTap: onTap,
      semanticLabel: '$label target, ${set ? '${_int(value)} $unit' : 'not set'}',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: S.x16),
        child: Row(children: [
          SizedBox(
            width: S.x10,
            height: S.x10,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: Ring(frac.clamp(0.0, 1.0), color, NC.track,
                      stroke: S.x1, solid: true, softEnds: true),
                ),
              ),
              Icon(icon, size: I.sm, color: p.ink2),
            ]),
          ),
          const SizedBox(width: S.x3),
          Expanded(
            flex: 3,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label,
                      style: F.body
                          .copyWith(color: p.ink, fontWeight: FontWeight.w700)),
                  if (sub.isNotEmpty)
                    Text(sub, style: F.over.copyWith(color: p.ink3)),
                ]),
          ),
          const SizedBox(width: S.x2),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: set
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                            Text(_int(value),
                                style: F.n24.copyWith(
                                    color: p.ink, fontWeight: FontWeight.w700)),
                            const SizedBox(width: S.x1),
                            Text(unit,
                                style: F.cap.copyWith(color: p.ink3)),
                          ])
                    : Text('Set',
                        style: F.cap.copyWith(
                            color: p.ink2, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          const SizedBox(width: S.x1),
          Icon(LucideIcons.pencil, size: I.sm, color: p.ink3),
        ]),
      ),
    );
  }
}
