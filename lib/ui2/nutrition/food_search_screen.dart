// Find a food to log: one search over what was eaten before (recent, frequent),
// what was saved, the cached dictionary and the online database, in tabs
// (Search, Saved, Meals, Quick add). A round + on a row logs it straight to the
// day with its default serving; tapping the row opens the result screen.
//
// A query nothing matches can be generated with the person's AI model.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../ai/food_ai.dart';
import '../../data/db.dart' show LocalDb;
import '../../data/nutrition_store.dart';
import '../../data/off_lookup.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';
import 'food_parts.dart';
import 'food_result_screen.dart';
import 'quick_add_sheet.dart';

enum FoodSearchTab { search, saved, meals, quick }

/// Opens the search screen. True when something was logged.
Future<bool> openFoodSearch(
  BuildContext c, {
  required String date,
  String? meal,
  FoodSearchTab tab = FoodSearchTab.search,
}) async =>
    await Navigator.of(c).push<bool>(themedRoute<bool>(
      (_) => FoodSearchScreen(date: date, meal: meal, tab: tab),
      name: 'FoodSearchScreen',
    )) ??
    false;

/// The same screen as a picker: a tap (or the +) returns the food at its
/// default serving instead of logging it.
Future<FoodGuess?> pickIngredient(
  BuildContext c, {
  required String date,
  String? meal,
}) =>
    Navigator.of(c).push<FoodGuess>(themedRoute<FoodGuess>(
      (_) => FoodSearchScreen(date: date, meal: meal, pick: true),
      name: 'FoodSearchPicker',
    ));

/// One row: a food, a logged thing, or a whole meal.
class _Cand {
  _Cand.product(OffProduct p, {this.row})
      : name = p.label,
        brand = p.brand,
        product = p,
        entries = const [],
        kcal = p.kcal == null ? null : p.kcal! * p.defaultPortionG / 100,
        protein = p.proteinG == null ? null : p.proteinG! * p.defaultPortionG / 100,
        carbs = p.carbsG == null ? null : p.carbsG! * p.defaultPortionG / 100,
        fat = p.fatG == null ? null : p.fatG! * p.defaultPortionG / 100,
        serving = p.servingLabel.isNotEmpty
            ? p.servingLabel
            : '${fmtNum(p.defaultPortionG)} g';

  _Cand.entries(this.entries)
      : name = entries.length == 1
            ? entries.first.label
            : entries.map((e) => e.label).join(', '),
        brand = '',
        product = null,
        row = null,
        kcal = _sumOf(entries.map((e) => e.kcal)),
        protein = _sumOf(entries.map((e) => e.proteinG)),
        carbs = _sumOf(entries.map((e) => e.carbsG)),
        fat = _sumOf(entries.map((e) => e.fatG)),
        serving = entries.length > 1
            ? '${entries.length} items'
            : (entries.first.quantity == null
                ? ''
                : '${fmtNum(entries.first.quantity)} ${entries.first.unit}');

  final String name, brand, serving;
  final OffProduct? product;
  final Map<String, Object?>? row;
  final List<FoodEntry> entries;
  final double? kcal, protein, carbs, fat;

  bool get isMeal => entries.length > 1;

  String get key => product != null
      ? 'p:${product!.barcode}'
      : 'e:${entries.map((e) => e.id).join(',')}';

  FoodResultInput input(String date, String? meal) {
    if (row != null) return FoodResultInput.food(row!, date: date, meal: meal);
    if (product != null) {
      return FoodResultInput.product(product!, date: date, meal: meal);
    }
    return FoodResultInput.again(entries, date: date, meal: meal);
  }

  FoodGuess guess() {
    if (product != null) return guessOfProduct(product!);
    if (entries.length == 1) return guessOfEntry(entries.first);
    // A whole meal as one ingredient: the sum of its parts.
    double? s(double? Function(FoodEntry) f) => _sumOf(entries.map(f));
    return FoodGuess(
      name: name,
      grams: 0,
      kcal: s((e) => e.kcal),
      proteinG: s((e) => e.proteinG),
      carbsG: s((e) => e.carbsG),
      fatG: s((e) => e.fatG),
      fibreG: s((e) => e.fibreG),
      sugarG: s((e) => e.sugarG),
      satFatG: s((e) => e.satFatG),
      sodiumMg: s((e) => e.sodiumMg),
    );
  }

  /// Log it as-is: the default serving, no review.
  Future<void> quickLog(String date, String? meal) async {
    final db = await LocalDb.instance;
    final p = product;
    if (p == null) {
      await repeatEntries(entries, date: date, meal: meal);
      return;
    }
    final now = DateTime.now();
    final g = guessOfProduct(p);
    final existing = await NutritionDb.foodDef(db, p.barcode);
    if (existing == null) await NutritionDb.putFoodDef(db, p.toDefRow());
    final src = row == null ? FoodSource.barcode : sourceOfDef(row!['source']);
    await NutritionDb.put(
      db,
      FoodEntry(
        id: NutritionDb.newId(),
        date: date,
        meal: meal ?? mealForHour(now.hour),
        label: p.label,
        atTs: stampFor(date, now),
        foodKey: p.barcode,
        quantity: g.grams,
        unit: 'g',
        kcal: g.kcal,
        proteinG: g.proteinG,
        carbsG: g.carbsG,
        fatG: g.fatG,
        fibreG: g.fibreG,
        sugarG: g.sugarG,
        satFatG: g.satFatG,
        sodiumMg: g.sodiumMg,
        source: src,
        confirmed: true,
      ),
    );
    await NutritionDb.touchFoodDef(db, p.barcode);
  }
}

double? _sumOf(Iterable<double?> vs) {
  double? t;
  for (final v in vs) {
    if (v != null) t = (t ?? 0) + v;
  }
  return t;
}

class FoodSearchScreen extends StatefulWidget {
  final String date;
  final String? meal;
  final FoodSearchTab tab;
  final bool pick;
  const FoodSearchScreen({
    super.key,
    required this.date,
    this.meal,
    this.tab = FoodSearchTab.search,
    this.pick = false,
  });

  @override
  State<FoodSearchScreen> createState() => _FoodSearchScreenState();
}

class _FoodSearchScreenState extends State<FoodSearchScreen> {
  final _query = TextEditingController();
  late FoodSearchTab _tab = widget.tab;
  Timer? _debounce;
  int _token = 0;
  bool _logged = false;
  final _added = <String>{};

  // What is shown with an empty query, loaded once.
  List<_Cand> _picks = const [], _recent = const [], _frequent = const [];
  List<_Cand> _saved = const [], _meals = const [];

  // For a query.
  List<_Cand> _localRecent = const [], _localSaved = const [], _dict = const [];
  List<_Cand> _online = const [];
  bool _onlineBusy = false;
  bool _loaded = false;

  String get _q => _query.text.trim();

  @override
  void initState() {
    super.initState();
    _loadBase();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  List<_Cand> _ofEntries(List<FoodEntry> es) =>
      [for (final e in es) _Cand.entries([e])];

  Future<void> _loadBase() async {
    final db = await LocalDb.instance;
    final recent = await NutritionDb.recent(db, limit: 14);
    final frequent = await NutritionDb.frequent(db, limit: 8);
    final saved = await NutritionDb.saved(db);
    final wide = await NutritionDb.recent(db, limit: 80);
    final hour = DateTime.now().hour;
    int near(FoodEntry e) {
      final ts = e.atTs;
      if (ts == null) return 99;
      final h = DateTime.fromMillisecondsSinceEpoch(ts * 1000).hour;
      final d = (h - hour).abs();
      return d > 12 ? 24 - d : d;
    }

    final picks = wide.where((e) => near(e) <= 2).take(5).toList();
    final rows = await db.query('food_entry',
        where: 'group_id IS NOT NULL', orderBy: 'created_at DESC', limit: 300);
    final groups = <String, List<FoodEntry>>{};
    for (final r in rows) {
      final e = FoodEntry.fromRow(r);
      (groups[e.groupId!] ??= []).add(e);
    }
    final meals = [
      for (final g in groups.values.take(20))
        _Cand.entries(
          [...g]..sort((a, b) => (a.atTs ?? 0).compareTo(b.atTs ?? 0)),
        ),
    ];
    if (!mounted) return;
    setState(() {
      _picks = _ofEntries(picks);
      _recent = _ofEntries(recent);
      _frequent = _ofEntries(frequent);
      _saved = [
        for (final r in saved) _Cand.product(OffProduct.fromDefRow(r), row: r),
      ];
      _meals = meals;
      _loaded = true;
    });
  }

  void _onQuery(String _) {
    _debounce?.cancel();
    final q = _q;
    final tok = ++_token;
    if (q.length < 2) {
      setState(() {
        _localRecent = const [];
        _localSaved = const [];
        _dict = const [];
        _online = const [];
        _onlineBusy = false;
      });
      return;
    }
    _local(q, tok);
    setState(() => _onlineBusy = offLookupAllowed);
    _debounce = Timer(Motion.slow, () => _remote(q, tok));
  }

  Future<void> _local(String q, int tok) async {
    final db = await LocalDb.instance;
    final recent = await NutritionDb.recent(db, limit: 10, query: q);
    final dict = await NutritionDb.searchFoods(db, q, limit: 15);
    if (!mounted || tok != _token) return;
    final low = q.toLowerCase();
    setState(() {
      _localRecent = _ofEntries(recent);
      _localSaved = [
        for (final c in _saved)
          if (c.name.toLowerCase().contains(low)) c,
      ];
      _dict = [
        for (final r in dict) _Cand.product(OffProduct.fromDefRow(r), row: r),
      ];
    });
  }

  Future<void> _remote(String q, int tok) async {
    final found = await searchOffFoods(q);
    if (!mounted || tok != _token) return;
    setState(() {
      _online = [for (final p in found) _Cand.product(p)];
      _onlineBusy = false;
    });
  }

  // ── actions ───────────────────────────────────────────────────────────────

  Future<void> _open(_Cand c) async {
    if (widget.pick) {
      Navigator.of(context).pop(c.guess());
      return;
    }
    final done = await openFoodResult(context, c.input(widget.date, widget.meal));
    if (done && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _plus(_Cand c) async {
    if (widget.pick) {
      Navigator.of(context).pop(c.guess());
      return;
    }
    await c.quickLog(widget.date, widget.meal);
    if (!mounted) return;
    HapticFeedback.lightImpact();
    setState(() {
      _added.add(c.key);
      _logged = true;
    });
    foodToast(context,
        'Logged to ${mealName(widget.meal ?? mealForHour(DateTime.now().hour))}');
  }

  Future<void> _generate() async {
    final est = await analyzeWithNotice(context,
        text: _q, busy: 'Estimating "$_q"');
    if (est == null || !mounted) return;
    if (widget.pick) {
      final g = est.items.first;
      Navigator.of(context).pop(est.items.length == 1
          ? g
          : FoodGuess(
              name: est.title,
              grams: 0,
              kcal: _sumOf(est.items.map((i) => i.kcal)),
              proteinG: _sumOf(est.items.map((i) => i.proteinG)),
              carbsG: _sumOf(est.items.map((i) => i.carbsG)),
              fatG: _sumOf(est.items.map((i) => i.fatG)),
            ));
      return;
    }
    final done = await openFoodResult(
      context,
      FoodResultInput.estimate(est, date: widget.date, meal: widget.meal),
    );
    if (done && mounted) Navigator.of(context).pop(true);
  }

  // ── build ─────────────────────────────────────────────────────────────────

  List<FoodSearchTab> get _tabs => widget.pick
      ? const [FoodSearchTab.search, FoodSearchTab.saved]
      : FoodSearchTab.values;

  static String _tabName(FoodSearchTab t) => switch (t) {
        FoodSearchTab.search => 'Search',
        FoodSearchTab.saved => 'Saved',
        FoodSearchTab.meals => 'Meals',
        FoodSearchTab.quick => 'Quick',
      };

  @override
  Widget build(BuildContext c) {
    return Scaffold(
      backgroundColor: HT.foot,
      body: FoodPage(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(
              widget.pick ? 'Add ingredient' : 'Add food',
              onBack: () => Navigator.of(c).pop(widget.pick ? null : _logged),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x2),
            // Four short labels fit a 360 dp row; larger text scrolls instead.
            child: bigText(c)
                ? SubTabs(
                    [for (final t in _tabs) _tabName(t)],
                    _tabs.indexOf(_tab),
                    (i) => setState(() => _tab = _tabs[i]),
                  )
                : RangeSegments(
                    [for (final t in _tabs) _tabName(t)],
                    _tabs.indexOf(_tab),
                    (i) => setState(() => _tab = _tabs[i]),
                    width: null,
                  ),
          ),
          if (_tab == FoodSearchTab.search)
            Padding(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x1, S.x4, S.x2),
              // The app's resting search field: a card-ground box with a
              // glyph, no outline of its own.
              child: Container(
                constraints: const BoxConstraints(minHeight: S.tap),
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                decoration: const BoxDecoration(
                    color: HM.card, borderRadius: R.rMd),
                child: Row(children: [
                  Icon(LucideIcons.search, size: I.md, color: P.of(c).ink3),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: AppField(
                      controller: _query,
                      bare: true,
                      hint: 'Search foods',
                      semanticLabel: 'Search foods',
                      textInputAction: TextInputAction.search,
                      onChanged: _onQuery,
                      autocorrect: false,
                      autofocus: true,
                    ),
                  ),
                ]),
              ),
            ),
          Expanded(child: _body(c)),
          if (!widget.pick && _added.isNotEmpty)
            _DoneBar(
              count: _added.length,
              onTap: () => Navigator.of(c).pop(true),
            ),
        ]),
      ),
    );
  }

  Widget _body(BuildContext c) {
    final p = P.of(c);
    switch (_tab) {
      case FoodSearchTab.quick:
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x6),
          child: QuickAddForm(
            date: widget.date,
            meal: widget.meal,
            onLogged: () => Navigator.of(c).pop(true),
          ),
        );
      case FoodSearchTab.saved:
        final q = _q.toLowerCase();
        final rows = [
          for (final s in _saved)
            if (q.isEmpty || s.name.toLowerCase().contains(q)) s,
        ];
        return _list(c, [
          if (rows.isEmpty)
            _empty(c, LucideIcons.bookmark, _loaded
                ? 'Tap the bookmark on any food to save it here.'
                : ''),
          for (final r in rows) _rowFor(c, r),
        ]);
      case FoodSearchTab.meals:
        return _list(c, [
          if (_meals.isEmpty)
            _empty(c, LucideIcons.layers, _loaded
                ? 'Meals you log with more than one item show up here, ready to log again.'
                : ''),
          for (final m in _meals) _rowFor(c, m),
        ]);
      case FoodSearchTab.search:
        break;
    }
    if (_q.length < 2) {
      final empty =
          _picks.isEmpty && _recent.isEmpty && _frequent.isEmpty && _saved.isEmpty;
      // What this person usually has around now, named for the meal.
      final label =
          '${mealName(widget.meal ?? mealForHour(DateTime.now().hour))} picks';
      return _list(c, [
        if (empty)
          _empty(c, LucideIcons.utensils, _loaded
              ? 'Nothing logged yet. Search above for a food, or scan one.'
              : ''),
        ..._section(c, label, _picks),
        ..._section(c, 'Recent', _recent),
        ..._section(c, 'Frequent', _frequent),
        ..._section(c, 'Saved', _saved.take(5).toList()),
      ]);
    }
    final seen = <String>{};
    List<_Cand> fresh(List<_Cand> l) => [
          for (final x in l)
            if (seen.add(x.name.toLowerCase())) x,
        ];
    final recent = fresh(_localRecent);
    final saved = fresh(_localSaved);
    final dict = fresh(_dict);
    final online = fresh(_online);
    final none = recent.isEmpty && saved.isEmpty && dict.isEmpty && online.isEmpty;
    final ai = foodAiReady(c);
    return _list(c, [
      ..._section(c, 'Recent', recent),
      ..._section(c, 'Saved', saved),
      ..._section(c, 'Foods', dict),
      ..._section(c, 'Online', online),
      if (_onlineBusy)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x4),
          child: Center(
            child: SizedBox.square(
              dimension: I.md,
              child: CircularProgressIndicator(strokeWidth: 2, color: p.ink3),
            ),
          ),
        ),
      if (online.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: S.x2),
          child: Text(kOffAttribution,
              textAlign: TextAlign.center,
              style: F.cap.copyWith(color: p.ink3)),
        ),
      if (!_onlineBusy && none) ...[
        _empty(c, LucideIcons.search, offLookupAllowed
            ? 'No matches for "$_q".'
            : 'No matches for "$_q". Online search is off in Privacy settings.'),
      ],
      if (_q.length >= 3 && ai && !_onlineBusy) ...[
        const SizedBox(height: S.x3),
        _generateRow(c),
      ] else if (!_onlineBusy && none && !ai) ...[
        const SizedBox(height: S.x3),
        const FoodAiOffCard(what: 'Generating a food'),
      ],
    ]);
  }

  Widget _list(BuildContext c, List<Widget> children) => ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(S.x4, S.x1, S.x4, S.x8),
        children: children,
      );

  Widget _empty(BuildContext c, IconData icon, String text) =>
      FoodEmpty(text, icon: icon);

  List<Widget> _section(BuildContext c, String title, List<_Cand> rows) {
    if (rows.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(S.x1, S.x4, S.x1, S.x2),
        child: FoodKicker(title),
      ),
      for (final r in rows) _rowFor(c, r),
    ];
  }

  Widget _rowFor(BuildContext c, _Cand r) => Padding(
        padding: const EdgeInsets.only(bottom: S.x2),
        child: _FoodRow(
          cand: r,
          added: _added.contains(r.key),
          pick: widget.pick,
          onOpen: () => _open(r),
          onPlus: () => _plus(r),
        ),
      );

  /// The coach's look: the violet-navy ground under a hairline edge, the orb
  /// at the left (the sparkle of AI in the coach's own colours).
  Widget _generateRow(BuildContext c) {
    return Pressable(
      onTap: _generate,
      semanticLabel: 'Generate with AI',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(HT.radius)),
          border: Border.all(color: C.aiEdge, width: S.hair),
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [C.aiPillA, C.aiPillB],
          ),
        ),
        child: Row(children: [
          const AiOrb(size: S.x10),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Generate with AI',
                  style: F.body.copyWith(
                      color: C.white, fontWeight: FontWeight.w700)),
              Text('Estimate "$_q" with your AI model',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: F.cap.copyWith(color: C.aiWordDim)),
            ]),
          ),
          const Icon(LucideIcons.chevronRight, size: I.md, color: C.aiWordDim),
        ]),
      ),
    );
  }
}

/// A food glyph disc, the name, "146 kcal · P 14 C 6 F 8 · 1 pot (150 g)" with
/// the macro letters in their colours, and a round + that logs it as it is.
class _FoodRow extends StatelessWidget {
  final _Cand cand;
  final bool added, pick;
  final VoidCallback onOpen, onPlus;
  const _FoodRow({
    required this.cand,
    required this.added,
    required this.pick,
    required this.onOpen,
    required this.onPlus,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final detail = TextSpan(children: [
      foodMacroSpan(c, cand.kcal, cand.protein, cand.carbs, cand.fat),
      if (cand.serving.isNotEmpty) TextSpan(text: '  ·  ${cand.serving}'),
    ]);
    return FoodCard(
      pad: const EdgeInsets.fromLTRB(S.x3, S.x1, S.x1, S.x1),
      onTap: onOpen,
      semanticLabel: cand.name,
      child: Row(children: [
        FoodGlyphDisc(
            cand.isMeal ? LucideIcons.layers : foodGlyph(cand.name),
            NC.food,
            size: S.x10,
            soft: true),
        const SizedBox(width: S.x3),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cand.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
              Text.rich(detail,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: F.cap.copyWith(color: p.ink3)),
              if (cand.brand.isNotEmpty)
                Text(cand.brand,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.cap.copyWith(color: p.ink3)),
            ]),
          ),
        ),
        Pressable(
          onTap: added ? null : onPlus,
          semanticLabel: pick ? 'Use ${cand.name}' : 'Log ${cand.name}',
          child: AnimatedContainer(
            duration: motion(c, Motion.base),
            width: S.x8,
            height: S.x8,
            decoration: BoxDecoration(
                color: added ? p.ink : HM.card, shape: BoxShape.circle),
            child: AnimatedSwitcher(
              duration: motion(c, Motion.base),
              switchInCurve: Ease.emphasized,
              transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
              child: Icon(added ? LucideIcons.check : LucideIcons.plus,
                  key: ValueKey(added),
                  size: I.md,
                  color: added ? p.bg : p.ink),
            ),
          ),
        ),
      ]),
    );
  }
}

/// The docked Done bar once something is logged: its count pops each time it
/// grows.
class _DoneBar extends StatelessWidget {
  final int count;
  final VoidCallback onTap;
  const _DoneBar({required this.count, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: motion(c, Motion.slow),
      curve: Ease.standard,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - t) * S.x6), child: child),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
        child: Pressable(
          onTap: onTap,
          semanticLabel: 'Done, $count added',
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: S.x12 + S.x2),
            padding: const EdgeInsets.symmetric(horizontal: S.x5, vertical: S.x3),
            decoration: BoxDecoration(color: p.ink, borderRadius: R.rButton),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('DONE',
                      style: F.body.copyWith(
                          color: p.bg,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4)),
                  const SizedBox(width: S.x3),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: S.x2, vertical: S.x1),
                    decoration: BoxDecoration(
                        color: p.bg.withValues(alpha: .12), borderRadius: R.rPill),
                    child: AnimatedSwitcher(
                      duration: motion(c, Motion.base),
                      switchInCurve: Ease.emphasized,
                      transitionBuilder: (w, a) =>
                          ScaleTransition(scale: a, child: w),
                      child: Text('$count added',
                          key: ValueKey(count),
                          style: F.cap.copyWith(
                              color: p.bg, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ]),
          ),
        ),
      ),
    );
  }
}
