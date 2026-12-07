// Nutrition: the day page. Reached from More.
//
// A week strip (swipe a week, tap a day), the hero dial (calories with
// protein / carbs / fat inside it, fibre / sugar / sodium folded under), and
// the day's log grouped by meal. Background meal analyses (FoodJobs) sit at
// the top of the log as cards of their own.
//
// Honest by construction: a figure nobody reported is "—", and calories
// burned are the strap's total day energy or are not shown.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:shared_preferences/shared_preferences.dart';

import '../../ai/food_jobs.dart';
import '../../compute/expenditure.dart' show strapBurnForDay;
import '../../data/day_label.dart';
import '../../data/db.dart' show LocalDb;
import '../../data/nutrition_goals.dart';
import '../../data/nutrition_store.dart';
import '../ui2.dart';
import 'add_food_sheet.dart';
import 'food_result_screen.dart';
import 'nutrition_cards.dart';
import 'nutrition_goals_screen.dart';
import 'nutrition_trends_screen.dart';

/// Everything one day's page needs, read in one go.
class NutritionDayView {
  const NutritionDayView({
    required this.day,
    required this.entries,
    required this.goals,
    this.burned,
    this.weekKcal = const {},
  });

  final String day;
  final List<FoodEntry> entries;
  final NutritionGoals goals;

  /// The strap's total energy for the day (rest + activity), or null.
  final double? burned;

  /// Calories eaten per day label for the week on show (days with no
  /// calorie figure are absent).
  final Map<String, double> weekKcal;
}

typedef NutritionLoader = Future<NutritionDayView> Function(String day);

/// Monday of the week [day] falls in.
DateTime nutritionWeekStart(DateTime day) =>
    DateTime(day.year, day.month, day.day - (day.weekday - 1));

/// The page's own reads, from the app database.
Future<NutritionDayView> loadNutritionDay(String day) async {
  final db = await LocalDb.instance;
  final goals = await NutritionGoals.load();
  final entries = await NutritionDb.entriesForDay(db, day);
  final dt = DateTime.tryParse(day) ?? DateTime.now();
  final mon = nutritionWeekStart(dt);
  final sun = DateTime(mon.year, mon.month, mon.day + 6);
  final byDay = await NutritionDb.entriesSince(db, dayLabelOf(mon));
  final week = <String, double>{};
  final last = dayLabelOf(sun);
  byDay.forEach((d, es) {
    if (d.compareTo(last) > 0) return;
    final t = NutrientTally.of(es, (e) => e.kcal).value;
    if (t != null && t > 0) week[d] = t;
  });
  double? burned;
  try {
    burned = await strapBurnForDay(db, day);
  } catch (_) {
    burned = null;
  }
  return NutritionDayView(
      day: day,
      entries: entries,
      goals: goals,
      burned: burned,
      weekKcal: week);
}

const String kNutritionShowLeftKey = 'nutrition.cal_show_left';

class NutritionScreen extends StatefulWidget {
  const NutritionScreen({
    super.key,
    this.load,
    this.jobs,
    this.now,
    this.initialDay,
  });

  /// Reads a day. Defaults to the database; a test passes its own.
  final NutritionLoader? load;

  /// The background analyses. Defaults to [FoodJobs.instance].
  final FoodJobs? jobs;

  /// The clock, for tests.
  final DateTime? now;
  final String? initialDay;

  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen> {
  late final String _today = dayLabelOf(widget.now ?? DateTime.now());
  late String _day = widget.initialDay ?? _today;
  NutritionDayView? _data;
  bool _loading = true;
  bool _showLeft = false;
  int _token = 0;

  /// Entries that appeared since the last read of the same day: they slide
  /// in with a light on them.
  Set<String> _fresh = const {};

  FoodJobs get _jobs => widget.jobs ?? FoodJobs.instance;

  @override
  void initState() {
    super.initState();
    _jobs.addListener(_onJobs);
    _readPrefs();
    _reload();
  }

  @override
  void didUpdateWidget(NutritionScreen old) {
    super.didUpdateWidget(old);
    if (old.jobs != widget.jobs) {
      (old.jobs ?? FoodJobs.instance).removeListener(_onJobs);
      _jobs.addListener(_onJobs);
    }
  }

  @override
  void dispose() {
    _jobs.removeListener(_onJobs);
    super.dispose();
  }

  void _onJobs() {
    if (mounted) setState(() {});
  }

  Future<void> _readPrefs() async {
    try {
      final sp = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() => _showLeft = sp.getBool(kNutritionShowLeftKey) ?? false);
    } catch (_) {}
  }

  Future<void> _toggleLeft() async {
    setState(() => _showLeft = !_showLeft);
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(kNutritionShowLeftKey, _showLeft);
    } catch (_) {}
  }

  Future<void> _reload() async {
    final t = ++_token;
    final day = _day;
    setState(() => _loading = true);
    NutritionDayView? v;
    try {
      v = await (widget.load ?? loadNutritionDay)(day);
    } catch (_) {
      v = null;
    }
    if (!mounted || t != _token) return;
    setState(() {
      _loading = false;
      if (v != null) {
        final old = _data;
        _fresh = (old != null && old.day == v.day)
            ? {
                for (final e in v.entries)
                  if (!old.entries.any((o) => o.id == e.id)) e.id,
              }
            : const {};
        _data = v;
      }
    });
  }

  void _goDay(String day) {
    if (day == _day) return;
    HapticFeedback.selectionClick();
    setState(() => _day = day);
    _reload();
  }

  Future<void> _calendar() async {
    final now = widget.now ?? DateTime.now();
    final first = DateTime(now.year - 1, now.month, now.day);
    final last = DateTime(now.year, now.month, now.day);
    final picked = await pickDate(
      context,
      initial: DateTime.tryParse(_day) ?? last,
      first: first,
      last: last,
    );
    if (picked != null && mounted) _goDay(dayLabelOf(picked));
  }

  /// One week back or forward, to the same weekday; never past today.
  void _shiftWeek(int dir) {
    final dt = DateTime.tryParse(_day) ?? DateTime.now();
    final now = widget.now ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (dir > 0 && nutritionWeekStart(dt) == nutritionWeekStart(today)) return;
    var to = DateTime(dt.year, dt.month, dt.day + 7 * dir);
    if (to.isAfter(today)) to = today;
    _goDay(dayLabelOf(to));
  }

  static const _weekdays = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
  ];
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December'
  ];

  String get _dayTitle {
    final d = DateTime.tryParse(_day) ?? DateTime.now();
    final now = widget.now ?? DateTime.now();
    final yest = DateTime(now.year, now.month, now.day - 1);
    final date = '${d.day} ${_months[d.month - 1]}';
    if (_day == _today) return 'Today, $date';
    if (_day == dayLabelOf(yest)) return 'Yesterday, $date';
    return '${_weekdays[d.weekday - 1]}, $date';
  }

  Future<void> _add() async {
    await openAddFood(context, date: _day);
    if (mounted) _reload();
  }

  Future<void> _open(LogItem item) async {
    await openFoodResult(context, FoodResultInput.entries(item.entries));
    if (mounted) _reload();
  }

  Future<void> _openJob(FoodJob job) async {
    final done = await openFoodResult(context, FoodResultInput.job(job));
    if (!mounted) return;
    if (done) _jobs.dismiss(job.id, deletePhoto: false);
    _reload();
  }

  Future<void> _goals() async {
    await openNutritionGoals(context);
    if (mounted) _reload();
  }

  Future<void> _trends() async {
    await openNutritionTrends(context);
    if (mounted) _reload();
  }

  void _retry(FoodJob job) {
    _jobs.retry(job.id);
  }

  Future<void> _actions(LogItem item) async {
    final choice = await AppSheet.show<_EntryAction>(
      context,
      title: item.title,
      child: _EntryActions(canCopyToday: _day != _today),
    );
    if (choice == null || !mounted) return;
    final db = await LocalDb.instance;
    final ids = [for (final e in item.entries) e.id];
    switch (choice) {
      case _EntryAction.duplicate:
        await NutritionDb.copyEntries(db, ids, _day);
      case _EntryAction.copyToday:
        await NutritionDb.copyEntries(db, ids, _today);
      case _EntryAction.moveBreakfast:
      case _EntryAction.moveLunch:
      case _EntryAction.moveDinner:
      case _EntryAction.moveSnack:
        final meal = choice.name.substring(4).toLowerCase();
        for (final e in item.entries) {
          await NutritionDb.update(db, e.copyWith(meal: meal));
        }
      case _EntryAction.delete:
        if (!mounted) return;
        final ok = await confirmRemove(context,
            title: 'Delete this entry?',
            body: 'It is removed from ${_day == _today ? 'today' : 'this day'} '
                'and its totals.',
            remove: 'Delete');
        if (!ok) return;
        final g = item.first.groupId;
        if (g != null) {
          await NutritionDb.deleteGroup(db, g);
        } else {
          for (final id in ids) {
            await NutritionDb.delete(db, id);
          }
        }
    }
    if (mounted) _reload();
  }

  // ───────────────────────── build ─────────────────────────

  List<WeekStripDay> _strip(NutritionDayView v) {
    final dt = DateTime.tryParse(_day) ?? DateTime.now();
    final mon = nutritionWeekStart(dt);
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final target = v.goals.kcal;
    final sameWeek =
        nutritionWeekStart(DateTime.tryParse(v.day) ?? dt) == mon;
    return [
      for (var i = 0; i < 7; i++)
        () {
          final d = DateTime(mon.year, mon.month, mon.day + i);
          final label = dayLabelOf(d);
          final kcal = sameWeek ? v.weekKcal[label] : null;
          return WeekStripDay(
            day: label,
            number: d.day,
            letter: letters[i],
            fraction: (kcal == null || target == null || target <= 0)
                ? null
                : kcal / target,
            future: label.compareTo(_today) > 0,
            today: label == _today,
          );
        }(),
    ];
  }

  /// This week's calories as bars: against the target when there is one, else
  /// against the biggest day.
  List<double?> _bars(NutritionDayView v) {
    final strip = _strip(v);
    final t = v.goals.kcal;
    final top = v.weekKcal.values.fold<double>(0, (a, b) => b > a ? b : a);
    final base = (t != null && t > 0) ? t : top;
    return [
      for (final d in strip)
        (base <= 0 || v.weekKcal[d.day] == null)
            ? null
            : v.weekKcal[d.day]! / base,
    ];
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final v = _data;
    final h = MediaQuery.sizeOf(c).height;
    return Scaffold(
      backgroundColor: HT.foot,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [...HT.page, HT.foot],
            stops: [
              for (final dp in HT.pageDepths) (dp / h).clamp(0.0, 1.0),
              1,
            ],
          ),
        ),
        child: SafeArea(
        bottom: false,
        child: Stack(children: [
          Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: NavBar(
                'Nutrition',
                trailing: Pressable(
                  onTap: _goals,
                  semanticLabel: 'Nutrition targets',
                  child: Icon(LucideIcons.target, size: I.lg, color: p.ink),
                ),
              ),
            ),
            Expanded(
              child: v == null
                  ? Center(
                      child: _loading
                          ? const CircularProgressIndicator()
                          : Padding(
                              padding: const EdgeInsets.all(S.x6),
                              child: Text('Could not read the food log.',
                                  textAlign: TextAlign.center,
                                  style: F.cap.copyWith(color: p.ink2)),
                            ),
                    )
                  : _body(c, v),
            ),
          ]),
          Positioned(
            right: S.x4,
            bottom: MediaQuery.paddingOf(c).bottom + S.x4,
            child: NutritionAddButton(onTap: _add),
          ),
        ]),
      ),
      ),
    );
  }

  Widget _body(BuildContext c, NutritionDayView v) {
    final entries = v.entries;
    final goals = v.goals;
    final kcal = NutrientTally.of(entries, (e) => e.kcal);
    MacroCell cell(String label, IconData icon, Color color,
        double? Function(FoodEntry) pick, double? target,
        {String unit = 'g'}) {
      final t = NutrientTally.of(entries, pick);
      return MacroCell(
          label: label,
          icon: icon,
          color: color,
          eaten: t.value,
          target: target,
          unit: unit);
    }

    final first = [
      cell('Protein', LucideIcons.beef, NC.protein, (e) => e.proteinG,
          goals.proteinG),
      cell('Carbs', LucideIcons.wheat, NC.carbs, (e) => e.carbsG,
          goals.carbsG),
      cell('Fat', LucideIcons.droplet, NC.fat, (e) => e.fatG, goals.fatG),
    ];
    final second = [
      cell('Fibre', LucideIcons.leaf, NC.fibre, (e) => e.fibreG,
          goals.fibreG),
      cell('Sugar', LucideIcons.sprout, NC.sugar, (e) => e.sugarG,
          goals.sugarG),
      cell('Sodium', LucideIcons.waves, NC.sodium, (e) => e.sodiumMg,
          goals.sodiumMg,
          unit: 'mg'),
    ];

    final jobs = _jobs.jobsFor(_day);
    final log = groupLog(entries);
    final meals = <String>[
      for (final m in kMeals)
        if (log.any((i) => i.meal == m)) m,
      for (final m in {for (final i in log) i.meal})
        if (!kMeals.contains(m)) m,
    ];
    final isToday = _day == _today;
    var step = 0;
    Widget reveal(Widget w, {Key? key, bool fresh = false}) =>
        CardReveal(key: key, index: fresh ? 0 : step++, fresh: fresh, child: w);

    return ListView(
      padding: EdgeInsets.fromLTRB(
          S.x4, 0, S.x4, MediaQuery.paddingOf(c).bottom + S.x16 + S.x10),
      children: [
        Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Pressable(
                onTap: _calendar,
                semanticLabel: 'Pick a day',
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(_dayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: F.cap.copyWith(
                            color: DC.ink, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: S.x1),
                  Icon(LucideIcons.chevronDown, size: I.sm, color: DC.ink3),
                ]),
              ),
            ),
          ),
          if (!isToday) TextAction('Today', () => _goDay(_today)),
        ]),
        NutritionWeekStrip(
            days: _strip(v),
            selected: _day,
            onDay: _goDay,
            onWeek: _shiftWeek),
        const SizedBox(height: S.x3),
        AnimatedOpacity(
          opacity: _loading ? .5 : 1,
          duration: motion(c, Motion.base),
          child: KeyedSubtree(
            key: ValueKey(v.day),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              reveal(CalorieCard(
                eaten: kcal.value,
                target: goals.kcal,
                burned: v.burned,
                showLeft: _showLeft,
                onToggle: _toggleLeft,
                macros: first,
                more: second,
              )),
              if (!goals.hasTargets) ...[
                const SizedBox(height: S.x2),
                reveal(NutritionLinkCard(
                  icon: LucideIcons.target,
                  title: 'Set your targets',
                  sub: 'See what is left each day and how the rings fill.',
                  onTap: _goals,
                )),
              ],
              const SizedBox(height: S.x4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x1),
                child: Text(isToday ? 'TODAY’S LOG' : 'LOG',
                    style: nutriKicker()),
              ),
              const SizedBox(height: S.x2),
              for (final j in jobs) ...[
                reveal(
                    JobCard(
                      j,
                      onTap: () => _openJob(j),
                      onRetry: () => _retry(j),
                      onDismiss: () => _jobs.dismiss(j.id),
                    ),
                    key: ValueKey('job-${j.id}')),
                const SizedBox(height: S.x2),
              ],
              if (log.isEmpty && jobs.isEmpty)
                reveal(LogEmptyCard(
                    message: isToday
                        ? 'Tap + to log your first meal'
                        : 'Nothing logged this day. Tap + to add a meal')),
              for (final m in meals) ...[
                MealHeader(
                    m,
                    NutrientTally.of(
                        [for (final i in log) if (i.meal == m) ...i.entries],
                        (e) => e.kcal)),
                for (final i in log)
                  if (i.meal == m) ...[
                    reveal(
                        EntryCard(i,
                            onTap: () => _open(i),
                            onLongPress: () => _actions(i)),
                        key: ValueKey('entry-${i.first.id}'),
                        fresh: i.entries.any((e) => _fresh.contains(e.id))),
                    const SizedBox(height: S.x2),
                  ],
              ],
              const SizedBox(height: S.x2),
              reveal(NutritionLinkCard(
                icon: LucideIcons.chartColumn,
                title: 'Trends',
                sub: 'Calories and macros',
                onTap: _trends,
                bars: _bars(v),
              )),
            ]),
          ),
        ),
      ],
    );
  }
}

enum _EntryAction {
  duplicate,
  copyToday,
  moveBreakfast,
  moveLunch,
  moveDinner,
  moveSnack,
  delete,
}

class _EntryActions extends StatelessWidget {
  const _EntryActions({required this.canCopyToday});
  final bool canCopyToday;

  @override
  Widget build(BuildContext c) {
    Widget row(IconData icon, String label, _EntryAction a,
            {bool danger = false}) =>
        _ActionRow(icon, label, () => Navigator.of(c).pop(a), danger: danger);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (canCopyToday) row(LucideIcons.calendarPlus, 'Copy to today', _EntryAction.copyToday),
      row(LucideIcons.copy, 'Duplicate', _EntryAction.duplicate),
      row(LucideIcons.coffee, 'Move to breakfast', _EntryAction.moveBreakfast),
      row(LucideIcons.salad, 'Move to lunch', _EntryAction.moveLunch),
      row(LucideIcons.utensils, 'Move to dinner', _EntryAction.moveDinner),
      row(LucideIcons.apple, 'Move to snacks', _EntryAction.moveSnack),
      row(LucideIcons.trash2, 'Delete', _EntryAction.delete, danger: true),
    ]);
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow(this.icon, this.label, this.onTap, {this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext c) {
    final ink = danger ? C.danger : DC.ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: SizedBox(
        width: double.infinity,
        height: S.tap,
        child: Row(children: [
          Icon(icon, size: I.md, color: ink),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.body.copyWith(color: ink, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }
}
