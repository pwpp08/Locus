// The result screen: one food, or one meal of several items, shown with its
// numbers before anything is written. The same page reviews a photo or text
// estimate, a barcode product, a saved or searched food, and edits a meal that
// is already logged (then the button reads Save and there is a delete).
//
// The AI proposes, the person confirms: nothing is logged until the primary
// button is pressed, and a photo estimate only carries numbers because the
// person looked at them here.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../ai/food_ai.dart';
import '../../ai/food_jobs.dart' show FoodJob;
import '../../coach/coach_config.dart';
import '../../coach/coach_engine.dart' show CoachException;
import '../../data/db.dart' show LocalDb;
import '../../data/nutrition_goals.dart';
import '../../data/nutrition_store.dart';
import '../../data/off_lookup.dart';
import '../../state/clock_format.dart' show formatClock;
import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';
import 'food_parts.dart';
import 'food_search_screen.dart' show pickIngredient;
import 'nutrition_goals_screen.dart' show openNutritionGoals;

/// A test seam for the fix request.
@visibleForTesting
Future<FoodEstimate> Function({
  required CoachConfig config,
  required FoodEstimate previous,
  required String correction,
  List<Uint8List> photos,
}) foodFixImpl = fixFood;

/// Which way a result screen was opened.
enum FoodResultKind { estimate, product, entries, repeat }

/// What the result screen opens on.
class FoodResultInput {
  const FoodResultInput._({
    required this.kind,
    required this.date,
    this.meal,
    this.estimate,
    this.photo,
    this.photoPath,
    this.product,
    this.defKey,
    this.defSource = FoodSource.barcode,
    this.saved = false,
    this.entries = const [],
  });

  /// A model's estimate (a photo, a description, a label), with the photo.
  FoodResultInput.estimate(
    FoodEstimate e, {
    Uint8List? photo,
    String? photoPath,
    required String date,
    String? meal,
  }) : this._(
          kind: FoodResultKind.estimate,
          date: date,
          meal: meal,
          estimate: e,
          photo: photo,
          photoPath: photoPath,
        );

  /// A scanned or searched product (nutrition per 100 g).
  FoodResultInput.product(
    OffProduct p, {
    required String date,
    String? meal,
  }) : this._(kind: FoodResultKind.product, date: date, meal: meal, product: p);

  /// A `food_def` row (a saved or cached food).
  FoodResultInput.food(
    Map<String, Object?> row, {
    required String date,
    String? meal,
  }) : this._(
          kind: FoodResultKind.product,
          date: date,
          meal: meal,
          product: OffProduct.fromDefRow(row),
          defKey: row['key'] as String?,
          defSource: sourceOfDef(row['source']),
          saved: row['saved_at'] != null,
        );

  /// A finished background analysis (photo or description), ready to review.
  FoodResultInput.job(FoodJob job)
      : this._(
          kind: FoodResultKind.estimate,
          date: job.date,
          meal: job.meal,
          estimate: job.result ?? const FoodEstimate(title: '', items: []),
          photo: job.photo,
          photoPath: job.photoPath,
        );

  /// Logged entries to edit as one meal: the button reads Save.
  FoodResultInput.entries(List<FoodEntry> entries)
      : this._(
          kind: FoodResultKind.entries,
          date: entries.first.date,
          meal: entries.first.meal,
          entries: entries,
        );

  /// Earlier entries to log again as a new meal.
  FoodResultInput.again(
    List<FoodEntry> entries, {
    required String date,
    String? meal,
  }) : this._(
          kind: FoodResultKind.repeat,
          date: date,
          meal: meal,
          entries: entries,
        );

  final FoodResultKind kind;
  final String date;
  final String? meal;
  final FoodEstimate? estimate;
  final Uint8List? photo;
  final String? photoPath;
  final OffProduct? product;
  final String? defKey;
  final FoodSource defSource;
  final bool saved;
  final List<FoodEntry> entries;
}

/// Opens the result screen. True when something was logged, saved or deleted.
Future<bool> openFoodResult(BuildContext c, FoodResultInput input) async =>
    await Navigator.of(c).push<bool>(themedRoute<bool>(
      (_) => FoodResultScreen(input: input),
      name: 'FoodResultScreen',
    )) ??
    false;

/// One food or ingredient on the page. [base] holds its figures at the amount
/// it arrived with; [grams] is the amount now (figures follow by ratio).
class _Item {
  _Item({
    this.id,
    required this.name,
    required this.base,
    double? grams,
    this.unit = 'g',
    this.servingG,
    this.servingLabel = '',
    this.foodKey,
    this.source = FoodSource.manual,
  }) : grams = grams ?? base.grams;

  final String? id;
  String name;
  final FoodGuess base;
  double grams;
  String unit;
  final double? servingG;
  final String servingLabel;
  final String? foodKey;
  final FoodSource source;

  bool get scalable => base.grams > 0;

  bool get liquid =>
      unit == 'ml' ||
      RegExp(r'\b(ml|cl|dl|fl\.? ?oz|cup)\b', caseSensitive: false)
          .hasMatch(servingLabel);

  /// The figures at the current amount times [servings].
  FoodGuess at(double servings) =>
      scalable ? base.at(grams * servings) : base;
}

const _kOz = 28.3495;
const _kCup = 240.0;

class FoodResultScreen extends StatefulWidget {
  final FoodResultInput input;
  const FoodResultScreen({super.key, required this.input});

  @override
  State<FoodResultScreen> createState() => _FoodResultScreenState();
}

class _FoodResultScreenState extends State<FoodResultScreen> {
  late List<_Item> _items;
  late String _estTitle;
  late String _meal;
  late String _date;
  int? _atTs;
  double _servings = 1;
  bool _saved = false;
  bool _busy = false;
  bool _done = false;
  int _pulse = 1;
  bool _more = false;
  final _sc = ScrollController();
  String? _defKey;
  String? _error;
  NutritionGoals _goals = const NutritionGoals();

  FoodResultInput get _in => widget.input;
  bool get _editing => _in.kind == FoodResultKind.entries;
  bool get _multi => _items.length > 1;

  String? get _photoPath =>
      _in.photoPath ??
      [for (final e in _in.entries) e.photoPath].whereType<String>().firstOrNull;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = _in.date;
    _meal = _in.meal ?? mealForHour(now.hour);
    _defKey = _in.defKey;
    _saved = _in.saved;
    switch (_in.kind) {
      case FoodResultKind.estimate:
        final e = _in.estimate!;
        _estTitle = e.title;
        final src = _in.photo != null || _in.photoPath != null
            ? FoodSource.photo
            : FoodSource.estimate;
        _items = [
          for (final g in e.items) _Item(name: g.name, base: g, source: src),
        ];
        _atTs = stampFor(_date, now);
      case FoodResultKind.product:
        final p = _in.product!;
        _estTitle = p.label;
        _defKey ??= p.barcode;
        _items = [
          _Item(
            name: p.label,
            base: guessOfProduct(p, grams: p.servingG ?? 100),
            servingG: p.servingG,
            servingLabel: p.servingLabel,
            foodKey: p.barcode,
            source: _in.defSource,
          ),
        ];
        _atTs = stampFor(_date, now);
      case FoodResultKind.entries:
      case FoodResultKind.repeat:
        _items = [
          for (final e in _in.entries)
            _Item(
              id: _editing ? e.id : null,
              name: e.label,
              base: guessOfEntry(e),
              unit: e.unit == 'ml' ? 'ml' : 'g',
              foodKey: e.foodKey,
              source: _editing ? e.source : FoodSource.repeat,
            ),
        ];
        _estTitle = _items.length == 1
            ? _items.first.name
            : (_in.entries.first.groupTitle?.trim().isNotEmpty ?? false)
                ? _in.entries.first.groupTitle!
                : _items.map((i) => i.name).join(', ');
        if (_editing) {
          final ts = _in.entries.first.atTs;
          _atTs = ts;
          _defKey = _in.entries.first.foodKey;
        } else {
          _atTs = stampFor(_date, now);
        }
    }
    NutritionGoals.load().then((g) {
      if (mounted) setState(() => _goals = g);
    });
    _loadSaved();
    _loadLastServing();
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  int _amountSeed = 0;
  String? _unitOverride;

  /// A food eaten before opens at the amount it was last logged with.
  Future<void> _loadLastServing() async {
    if (_in.kind != FoodResultKind.product) return;
    final key = _items.first.foodKey;
    if (key == null) return;
    final db = await LocalDb.instance;
    final rows = await db.query('food_entry',
        columns: ['quantity', 'unit'],
        where: 'food_key = ? AND quantity IS NOT NULL AND unit IN (?, ?)',
        whereArgs: [key, 'g', 'ml'],
        orderBy: 'created_at DESC',
        limit: 1);
    if (!mounted || rows.isEmpty) return;
    final q = (rows.first['quantity'] as num?)?.toDouble();
    if (q == null || q <= 0) return;
    setState(() {
      _items.first.grams = q;
      _items.first.unit = rows.first['unit'] == 'ml' ? 'ml' : 'g';
      _unitOverride = _items.first.unit;
      _amountSeed++;
    });
  }

  Future<void> _loadSaved() async {
    final key = _defKey;
    if (key == null || _saved) return;
    final db = await LocalDb.instance;
    final row = await NutritionDb.foodDef(db, key);
    if (mounted && row != null && row['saved_at'] != null) {
      setState(() => _saved = true);
    }
  }

  // ── figures ───────────────────────────────────────────────────────────────

  String get _title => _items.length == 1 ? _items.first.name : _estTitle;

  double? _tot(double? Function(FoodGuess) f) {
    double? t;
    for (final i in _items) {
      final v = f(i.at(_servings));
      if (v != null) t = (t ?? 0) + v;
    }
    return t;
  }

  double? get _kcal => _tot((g) => g.kcal);
  double? get _protein => _tot((g) => g.proteinG);
  double? get _carbs => _tot((g) => g.carbsG);
  double? get _fat => _tot((g) => g.fatG);
  double? get _fibre => _tot((g) => g.fibreG);
  double? get _sugar => _tot((g) => g.sugarG);
  double? get _sodium => _tot((g) => g.sodiumMg);

  int get _unknownKcal =>
      _items.where((i) => i.at(_servings).kcal == null).length;

  bool get _isAi =>
      _in.kind == FoodResultKind.estimate ||
      _items.any((i) =>
          i.source == FoodSource.photo || i.source == FoodSource.estimate);

  // ── actions ───────────────────────────────────────────────────────────────

  Future<void> _pickTime() async {
    final t = _atTs == null
        ? TimeOfDay.now()
        : TimeOfDay.fromDateTime(
            DateTime.fromMillisecondsSinceEpoch(_atTs! * 1000));
    final got = await pickTime(context, initial: t, title: 'Time eaten');
    if (got == null || !mounted) return;
    final d = DateTime.tryParse(_date) ?? DateTime.now();
    setState(() => _atTs = DateTime(d.year, d.month, d.day, got.hour, got.minute)
            .millisecondsSinceEpoch ~/
        1000);
  }

  Future<void> _rename() async {
    final ctl = TextEditingController(text: _title);
    final got = await AppSheet.show<String>(
      context,
      title: 'Change name',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            controller: ctl,
            hint: 'Name',
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: S.x4),
          Builder(
            builder: (c) => BigButton('Update',
                onTap: () => Navigator.of(c).pop(ctl.text.trim())),
          ),
        ],
      ),
    );
    ctl.dispose();
    if (got == null || got.isEmpty || !mounted) return;
    setState(() => _items.first.name = got);
  }

  Future<void> _toggleSaved() async {
    final db = await LocalDb.instance;
    final next = !_saved;
    var key = _defKey;
    if (next) {
      if (key == null || await NutritionDb.foodDef(db, key) == null) {
        key ??= 's${DateTime.now().microsecondsSinceEpoch}';
        final p = _in.product;
        await NutritionDb.putFoodDef(
          db,
          p != null && key == p.barcode && !_editedProduct
              ? p.toDefRow()
              : _defRow(key),
        );
      }
      _defKey = key;
      await NutritionDb.setSaved(db, key, true);
    } else if (key != null) {
      await NutritionDb.setSaved(db, key, false);
    }
    if (mounted) setState(() => _saved = next);
  }

  bool get _editedProduct =>
      _in.product == null || _multi || _items.first.name != _in.product!.label;

  /// The whole page as one reusable food: per 100 g of its total weight.
  Map<String, Object?> _defRow(String key) {
    final grams = _items
        .where((i) => i.scalable)
        .fold<double>(0, (s, i) => s + i.at(_servings).grams);
    double? per(double? v) => v == null || grams <= 0 ? null : v * 100 / grams;
    return {
      'key': key,
      'label': _title,
      'brand': '',
      'serving_g': grams > 0 ? grams : null,
      'serving_label': _multi ? '1 meal' : '',
      'kcal_100': per(_kcal),
      'protein_g_100': per(_protein),
      'carbs_g_100': per(_carbs),
      'fat_g_100': per(_fat),
      'fibre_g_100': per(_fibre),
      'sugar_g_100': per(_sugar),
      'sat_fat_g_100': per(_tot((g) => g.satFatG)),
      'sodium_mg_100': per(_sodium),
      'source': 'manual',
    };
  }

  List<FoodEntry> _entries() {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final photo = _photoPath;
    return [
      for (var i = 0; i < _items.length; i++)
        () {
          final it = _items[i];
          final g = it.at(_servings);
          return FoodEntry(
            id: it.id ?? 'f${stamp + i}',
            date: _date,
            meal: _meal,
            label: it.name,
            atTs: _atTs,
            foodKey: it.foodKey,
            quantity: it.scalable ? g.grams : null,
            unit: it.unit,
            kcal: g.kcal,
            proteinG: g.proteinG,
            carbsG: g.carbsG,
            fatG: g.fatG,
            fibreG: g.fibreG,
            sugarG: g.sugarG,
            satFatG: g.satFatG,
            sodiumMg: g.sodiumMg,
            source: it.source,
            // Reviewed on this page: the portion is the person's.
            confirmed: true,
            photoPath: photo,
            groupTitle: _items.length > 1 && _estTitle.trim().isNotEmpty
                ? _estTitle.trim()
                : null,
          );
        }(),
    ];
  }

  Future<void> _commit() async {
    if (_items.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final db = await LocalDb.instance;
      final es = _entries();
      if (_editing) {
        final gid = _in.entries.first.groupId;
        if (gid != null) {
          await NutritionDb.replaceGroup(db, gid, es);
        } else if (es.length == 1 && es.first.id == _in.entries.first.id) {
          await NutritionDb.update(db, es.first);
        } else {
          await NutritionDb.delete(db, _in.entries.first.id);
          if (es.length == 1) {
            await NutritionDb.put(db, es.first);
          } else {
            await NutritionDb.putMeal(db, es);
          }
        }
      } else if (es.length == 1) {
        await NutritionDb.put(db, es.first);
      } else {
        await NutritionDb.putMeal(db, es);
      }
      for (final it in _items) {
        final k = it.foodKey;
        if (k != null && await NutritionDb.foodDef(db, k) != null) {
          await NutritionDb.touchFoodDef(db, k);
        }
      }
      if (mounted) {
        final k = _kcal;
        foodToast(
            context,
            '${_editing ? 'Saved' : 'Logged'} to ${mealName(_meal)}'
            '${k == null ? '' : ' · ${fmtNum(k)} kcal'}');
        HapticFeedback.lightImpact();
        // The button squeezes, a check morphs in, then the page closes.
        setState(() {
          _busy = false;
          _done = true;
          _pulse = 0;
        });
        await Future<void>.delayed(motion(context, Motion.fast));
        if (!mounted) return;
        setState(() => _pulse = 1);
        await Future<void>.delayed(motion(context, Motion.slow));
        if (mounted) Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save this meal. Try again.';
        });
      }
    }
  }

  Future<void> _delete() async {
    final ok = await AppDialog.show(
      context,
      title: 'Delete this meal?',
      body: 'It is removed from the day and its totals.',
      destructive: 'Delete',
      secondary: 'Cancel',
    );
    if (ok != DialogChoice.destructive || !mounted) return;
    final db = await LocalDb.instance;
    final gid = _in.entries.first.groupId;
    if (gid != null) {
      await NutritionDb.deleteGroup(db, gid);
    } else {
      await NutritionDb.delete(db, _in.entries.first.id);
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _addIngredient() async {
    final g = await pickIngredient(context, date: _date, meal: _meal);
    if (g == null || !mounted) return;
    setState(() => _items.add(_Item(name: g.name, base: g, source: FoodSource.manual)));
  }

  Future<void> _editItem(_Item it) async {
    final removed = await AppSheet.show<bool>(
      context,
      title: it.name,
      child: _IngredientEditor(item: it, servings: _servings),
    );
    if (!mounted) return;
    setState(() {
      if (removed == true) _items.remove(it);
    });
  }

  Future<void> _fix() async {
    final est = FoodEstimate(
      title: _title,
      items: [
        for (final i in _items)
          i.at(_servings).named(i.name),
      ],
    );
    final next = await Navigator.of(context).push<FoodEstimate>(
      themedRoute<FoodEstimate>(
        (_) => FoodFixPage(
          previous: est,
          photo: _in.photo,
        ),
        name: 'FoodFixPage',
      ),
    );
    if (next == null || !mounted) return;
    final src = _in.photo != null || _photoPath != null
        ? FoodSource.photo
        : FoodSource.estimate;
    setState(() {
      _estTitle = next.title;
      _servings = 1;
      _items = [
        for (final g in next.items) _Item(name: g.name, base: g, source: src),
      ];
    });
  }

  // ── build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext c) {
    final hasPhoto = _in.photo != null || _photoPath != null;
    final page = _page(c, hasPhoto);
    return Scaffold(
      backgroundColor: HT.foot,
      // A photo runs under the status bar and fades into one flat ground.
      body: hasPhoto
          ? ColoredBox(color: HT.foot, child: SafeArea(top: false, child: page))
          : FoodPage(child: page),
    );
  }

  Widget _page(BuildContext c, bool hasPhoto) {
    final p = P.of(c);
    final single = _items.length == 1 ? _items.first : null;
    final showFix = _isAi && foodAiReady(c);
    final big = bigText(c);
    // The fix button and its caution dock above Log; at large text sizes they
    // scroll with the page so the buttons never eat the screen.
    final dockFix = showFix && !big;
    final caution = _isAi
        ? Text('AI can make mistakes, check the numbers.',
            textAlign: TextAlign.center, style: F.cap.copyWith(color: p.ink3))
        : null;
    final list = ListView(
      controller: _sc,
      physics: hasPhoto
          ? const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())
          : null,
      padding: const EdgeInsets.only(bottom: S.x6),
      children: [
        if (hasPhoto) _hero(c) else _plainHead(c),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: S.x3),
            FoodMealChips(meal: _meal, onPick: (m) => setState(() => _meal = m)),
            if (single != null && single.scalable) ...[
              const SizedBox(height: S.x3),
              _AmountEditor(
                key: ValueKey('${identityHashCode(single)}-$_amountSeed'),
                grams: single.grams,
                liquid: single.liquid,
                servingG: single.servingG,
                servingLabel: single.servingLabel,
                initialUnit: _unitOverride ??
                    (single.servingG != null && _in.kind == FoodResultKind.product
                        ? 'serving'
                        : (single.unit == 'ml' ? 'ml' : 'g')),
                onGrams: (g) => setState(() => single.grams = g),
                onUnit: (u) => single.unit = u,
              ),
            ],
            const SizedBox(height: S.x4),
            _ringsCard(c),
            if (_unknownKcal > 0 && _items.isNotEmpty) ...[
              const SizedBox(height: S.x2),
              Text(
                _items.length == 1
                    ? 'No calorie figure for this food.'
                    : '$_unknownKcal of ${_items.length} items have no calorie figure.',
                textAlign: TextAlign.center,
                style: F.cap.copyWith(color: p.ink3),
              ),
            ],
            const SizedBox(height: S.x2),
            _moreRow(c),
            if (_multi || (single == null && _items.isEmpty)) ...[
              const SizedBox(height: S.x4),
              _ingredients(c),
            ] else if (single != null) ...[
              const SizedBox(height: S.x2),
              Align(
                alignment: Alignment.centerLeft,
                child: TextAction('Add ingredient', _addIngredient,
                    icon: LucideIcons.plus),
              ),
            ],
            if (showFix && !dockFix) ...[
              const SizedBox(height: S.x4),
              BigButton('Fix results',
                  icon: LucideIcons.sparkles, outline: true, onTap: _fix),
            ] else if (!showFix && _isAi && _in.kind == FoodResultKind.estimate) ...[
              const SizedBox(height: S.x4),
              const FoodAiOffCard(what: 'Fixing results'),
            ],
            if (caution != null && !dockFix) ...[
              const SizedBox(height: S.x3),
              caution,
            ],
            if (_in.kind == FoodResultKind.product &&
                _in.defSource == FoodSource.barcode) ...[
              const SizedBox(height: S.x3),
              Text(kOffAttribution,
                  textAlign: TextAlign.center,
                  style: F.cap.copyWith(color: p.ink3)),
            ],
            if (_error != null) ...[
              const SizedBox(height: S.x3),
              ErrorLine(_error!),
            ],
            // With a photo the delete sits in the glass pane over it; without
            // one it is a quiet line at the foot (the bar keeps one icon, so
            // its title stays centred).
            if (_editing && !hasPhoto) ...[
              const SizedBox(height: S.x3),
              Pressable(
                onTap: _delete,
                semanticLabel: 'Delete meal',
                child: ExcludeSemantics(
                  child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: S.tap),
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.trash2, size: I.md, color: C.danger),
                        const SizedBox(width: S.x2),
                        Text('Delete meal',
                            style: F.cap.copyWith(
                                color: C.danger, fontWeight: FontWeight.w700)),
                      ]),
                ),
                ),
              ),
            ],
          ]),
        ),
      ],
    );
    // One footer: a hairline over it, the outlined secondary action, the
    // caution as a centred caption, then the primary button.
    final dock = DecoratedBox(
      decoration: BoxDecoration(
          border: Border(top: BorderSide(color: p.line, width: S.hair))),
      child: Padding(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (dockFix) ...[
          BigButton('Fix results',
              icon: LucideIcons.sparkles, outline: true, onTap: _fix),
          if (caution != null) ...[
            const SizedBox(height: S.x2),
            caution,
          ],
          const SizedBox(height: S.x3),
        ],
        AnimatedScale(
          scale: _pulse == 0 ? .94 : 1,
          duration: motion(c, Motion.fast),
          curve: Ease.emphasized,
          child: AnimatedSwitcher(
            duration: motion(c, Motion.base),
            switchInCurve: Ease.emphasized,
            transitionBuilder: (w, a) => FadeTransition(
                opacity: a, child: ScaleTransition(scale: a, child: w)),
            child: BigButton(
              _done ? (_editing ? 'Saved' : 'Logged') : (_editing ? 'Save' : 'Log'),
              key: ValueKey(_done),
              busy: _busy,
              icon: _done ? LucideIcons.check : null,
              onTap: _items.isEmpty || _busy || _done ? null : _commit,
            ),
          ),
        ),
      ]),
    ));
    return Column(children: [
      if (!hasPhoto)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: NavBar(
            _editing ? 'Edit meal' : 'Add food',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              _barIcon(c, LucideIcons.bookmark, _toggleSaved,
                  _saved ? 'Remove from saved foods' : 'Save food',
                  on: _saved),
            ]),
          ),
        ),
      Expanded(
        child: hasPhoto
            ? Stack(children: [
                Positioned.fill(child: list),
                Positioned(top: 0, left: 0, right: 0, child: _heroNav(c)),
              ])
            : list,
      ),
      dock,
    ]);
  }

  Widget _barIcon(BuildContext c, IconData icon, VoidCallback onTap,
      String label, {bool on = false}) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: SizedBox.square(
        dimension: S.x12,
        child: Center(
            child: Icon(icon, size: I.lg, color: on ? p.ink : p.ink2)),
      ),
    );
  }

  // ── the head ──────────────────────────────────────────────────────────────

  /// Round glass buttons over the photo: back, and bookmark (with delete when
  /// editing). Two panes of glass on the page, no more.
  Widget _heroNav(BuildContext c) {
    final p = P.of(c);
    Widget glass(List<(IconData, VoidCallback, String, bool)> items) => Glass(
          radius: R.rPill,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (icon, tap, label, on) in items)
              Pressable(
                onTap: tap,
                semanticLabel: label,
                child: SizedBox.square(
                  dimension: S.x10,
                  child: Center(
                      child: Icon(icon,
                          size: I.md, color: on ? p.ink : p.ink2)),
                ),
              ),
          ]),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(
          S.x4, MediaQuery.paddingOf(c).top + S.x2, S.x4, 0),
      child: Row(children: [
        glass([
          (LucideIcons.chevronLeft, () => Navigator.maybePop(c), 'Back', true),
        ]),
        const Spacer(),
        glass([
          (
            LucideIcons.bookmark,
            _toggleSaved,
            _saved ? 'Remove from saved foods' : 'Save food',
            _saved
          ),
          if (_editing) (LucideIcons.trash2, _delete, 'Delete meal', false),
        ]),
      ]),
    );
  }

  /// The photo, full width from the top of the screen, fading into the page;
  /// the name, time and servings sit on its lower edge.
  Widget _hero(BuildContext c) {
    final p = P.of(c);
    final h = MediaQuery.paddingOf(c).top + S.x16 * 4 + S.x8;
    return AnimatedBuilder(
      animation: _sc,
      builder: (_, _) {
        final off = _sc.hasClients ? _sc.offset : 0.0;
        // Pulled down the picture stretches to fill the gap; scrolled up it
        // trails the page a little.
        final stretch = off < 0 ? 1 + (-off / h) * 1.2 : 1.0;
        final lag = off > 0 ? off * .35 : 0.0;
        final box = SizedBox(
          height: h,
          child: Stack(fit: StackFit.expand, children: [
            Transform.translate(
              offset: Offset(0, lag),
              child: Transform.scale(
                scale: stretch,
                alignment: Alignment.bottomCenter,
                child: ColoredBox(
                    color: p.card2, child: foodPhoto(_in.photo, _photoPath)),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    NC.camShade,
                    NC.camShade.withValues(alpha: 0),
                    HT.foot.withValues(alpha: 0),
                    HT.foot,
                  ],
                  stops: const [0, .26, .45, 1],
                ),
              ),
            ),
            Positioned(
              left: S.x4,
              right: S.x4,
              bottom: S.x1,
              child: _titleBlock(c),
            ),
          ]),
        );
        return off > 0 ? ClipRect(child: box) : box;
      },
    );
  }

  /// With no photo: a food glyph disc beside the same name, time and servings.
  Widget _plainHead(BuildContext c) => Padding(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x1, S.x4, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: S.half),
            child: FoodGlyphDisc(
                foodGlyph(_title, meal: _meal), NC.food,
                size: S.x10, soft: true),
          ),
          const SizedBox(width: S.x3),
          Expanded(child: _titleBlock(c)),
        ]),
      );

  Widget _titleBlock(BuildContext c) {
    final p = P.of(c);
    final at = _atTs == null
        ? 'Add a time'
        : formatClock(
            DateTime.fromMillisecondsSinceEpoch(_atTs! * 1000).hour,
            DateTime.fromMillisecondsSinceEpoch(_atTs! * 1000).minute);
    final nameText = Text(
      _title.isEmpty ? 'Tap to name' : _title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: F.t2.copyWith(color: _title.isEmpty ? p.ink3 : p.ink),
    );
    final brand = _items.length == 1 && _in.product != null
        ? _in.product!.brand
        : '';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _items.length == 1
          ? Pressable(
              onTap: _rename,
              semanticLabel: 'Change name',
              child: Row(children: [
                Flexible(child: nameText),
                const SizedBox(width: S.x2),
                Icon(LucideIcons.pencil, size: I.sm, color: p.ink3),
              ]),
            )
          : nameText,
      if (brand.isNotEmpty)
        Text(brand, style: F.cap.copyWith(color: p.ink3)),
      const SizedBox(height: S.x2),
      Row(children: [
        // The time is a plain tappable line, not a second chip next to the
        // meal chips below it.
        Flexible(
          child: Pressable(
            onTap: _pickTime,
            semanticLabel: 'Change time',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: S.x8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.clock, size: I.sm, color: p.ink3),
                const SizedBox(width: S.x1),
                Flexible(
                  child: Text(at,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.cap.copyWith(
                          color: p.ink2, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
          ),
        ),
        const Spacer(),
        if (_multi)
          _Stepper(
            value: _servings,
            onChanged: (v) => setState(() => _servings = v),
          ),
      ]),
    ]);
  }

  // ── the four rings ────────────────────────────────────────────────────────

  Future<void> _setTargets() async {
    await openNutritionGoals(context);
    final g = await NutritionGoals.load();
    if (mounted) setState(() => _goals = g);
  }

  /// Calories, protein, carbs and fat in one row: each ring is this food's
  /// share of the day's target, with the amount in it.
  Widget _ringsCard(BuildContext c) {
    final p = P.of(c);
    final rings = [
      _RingStat('Calories', _kcal, _goals.kcal, p.ink, 'kcal'),
      _RingStat('Protein', _protein, _goals.proteinG, NC.protein, 'g'),
      _RingStat('Carbs', _carbs, _goals.carbsG, NC.carbs, 'g'),
      _RingStat('Fat', _fat, _goals.fatG, NC.fat, 'g'),
    ];
    Widget row(List<Widget> ws) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final w in ws) Expanded(child: w)]);
    return FoodCard(
      pad: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x4),
      child: Column(children: [
        if (bigText(c)) ...[
          row(rings.sublist(0, 2)),
          const SizedBox(height: S.x3),
          row(rings.sublist(2)),
        ] else
          row(rings),
        const SizedBox(height: S.x3),
        if (_goals.hasTargets)
          Text("Share of today's targets",
              textAlign: TextAlign.center,
              style: F.cap.copyWith(color: p.ink3))
        else
          TextAction('Set targets', _setTargets),
      ]),
    );
  }

  Widget _macroTile(BuildContext c, String label, double? v, Color dot,
      {bool mg = false}) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
      decoration: const BoxDecoration(
        color: HM.card,
        borderRadius: BorderRadius.all(Radius.circular(HT.radius)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: S.x2,
            height: S.x2,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: S.x2),
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(color: p.ink2)),
          ),
        ]),
        const SizedBox(height: S.x2),
        Text(
          v == null ? '—' : (mg ? '${fmtNum(v)} mg' : fmtG(v)),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: F.nRow.copyWith(color: p.ink),
        ),
      ]),
    );
  }

  Widget _tiles(BuildContext c, List<Widget> tiles) {
    if (bigText(c)) {
      return Column(children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(height: S.x2),
          tiles[i],
        ],
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < tiles.length; i++) ...[
        if (i > 0) const SizedBox(width: S.x2),
        Expanded(child: tiles[i]),
      ],
    ]);
  }

  Widget _moreRow(BuildContext c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
        alignment: Alignment.centerLeft,
        child: TextAction(
          _more ? 'Hide fibre, sugar, sodium' : 'Fibre, sugar, sodium',
          () => setState(() => _more = !_more),
          icon: _more ? LucideIcons.chevronUp : LucideIcons.chevronDown,
        ),
      ),
      if (_more)
        _tiles(c, [
          _macroTile(c, 'Fibre', _fibre, NC.fibre),
          _macroTile(c, 'Sugar', _sugar, NC.sugar),
          _macroTile(c, 'Sodium', _sodium, NC.sodium, mg: true),
        ]),
    ]);
  }

  Widget _ingredients(BuildContext c) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Expanded(child: FoodKicker('Ingredients')),
        TextAction('Add', _addIngredient, icon: LucideIcons.plus),
      ]),
      const SizedBox(height: S.x1),
      FoodCard(
        pad: const EdgeInsets.symmetric(horizontal: S.x3),
        child: Column(children: [
          for (var i = 0; i < _items.length; i++) ...[
            if (i > 0) Divider(height: S.hair, thickness: S.hair, color: p.line),
            _ingredientRow(c, _items[i]),
          ],
        ]),
      ),
    ]);
  }

  /// Name with its calories under it, the amount flush right, and a thin
  /// protein / carbs / fat bar under the row.
  Widget _ingredientRow(BuildContext c, _Item it) {
    final p = P.of(c);
    final g = it.at(_servings);
    return Pressable(
      onTap: () => _editItem(it),
      semanticLabel: 'Edit ${it.name}',
      child: Padding(
        padding: const EdgeInsets.only(top: S.x1, bottom: S.x3),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              flex: 3,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F.body.copyWith(color: p.ink)),
                Text(g.kcal == null ? '— kcal' : '${fmtNum(g.kcal)} kcal',
                    style: F.cap.copyWith(color: p.ink3)),
              ]),
            ),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  it.scalable ? '${fmtNum(g.grams, dec: 1)} ${it.unit}' : '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.nSmall.copyWith(color: p.ink2),
                ),
              ),
            ),
            Pressable(
              onTap: () => setState(() => _items.remove(it)),
              semanticLabel: 'Remove ${it.name}',
              child: Icon(LucideIcons.x, size: I.md, color: p.ink3),
            ),
          ]),
          FoodSplitBar(protein: g.proteinG, carbs: g.carbsG, fat: g.fatG),
        ]),
      ),
    );
  }
}

// ── one ring ────────────────────────────────────────────────────────────────

/// One of the four rings: the share of the day's target as a glowing arc, the
/// amount counting up inside it, the name and the percentage under it. With no
/// target the track stays empty and only the amount shows.
class _RingStat extends StatelessWidget {
  final String label, unit;
  final double? value, target;
  final Color tone;
  const _RingStat(this.label, this.value, this.target, this.tone, this.unit);

  static const _size = S.x16 + S.x1;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final goal = target != null && target! > 0 ? target : null;
    final v = value;
    Widget face(double shown) {
      final text = v == null
          ? '—'
          : fmtNum(shown, dec: unit == 'g' && shown < 100 ? 1 : 0);
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox.square(
          dimension: _size,
          child: Stack(alignment: Alignment.center, children: [
            v == null || goal == null
                ? CustomPaint(
                    size: const Size.square(_size),
                    painter: _FoodRing(0, tone))
                : TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: v / goal),
                    duration: motion(c, Motion.roll ~/ 2),
                    curve: Ease.emphasized,
                    builder: (_, f, _) => CustomPaint(
                      size: const Size.square(_size),
                      painter: _FoodRing(f, tone),
                    ),
                  ),
            Padding(
              padding: const EdgeInsets.all(S.x3),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(text, maxLines: 1, style: F.nRow.copyWith(color: p.ink)),
                  const SizedBox(height: S.half),
                  Text(unit, style: F.nTiny.copyWith(color: p.ink3)),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: S.x2),
        Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: F.cap.copyWith(color: p.ink2)),
        Text(
          goal == null || v == null ? '' : '${(v / goal * 100).round()}%',
          maxLines: 1,
          style: F.nTiny.copyWith(color: p.ink3),
        ),
      ]);
    }

    if (v == null) return face(0);
    // The numerals count up smoothly; the arc runs on its own clock with an
    // overshoot that settles. Both re-run from where they are when the amount
    // changes.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: v),
      duration: motion(c, Motion.roll ~/ 2),
      curve: Ease.standard,
      builder: (_, shown, _) => face(shown),
    );
  }
}

/// A track and a round-ended arc that brightens along its length, with a soft
/// glow under it. A share past the whole turn stays a full ring.
class _FoodRing extends CustomPainter {
  final double frac;
  final Color tone;
  const _FoodRing(this.frac, this.tone);

  static const _stroke = S.x1 + S.hair;

  @override
  void paint(Canvas cv, Size s) {
    final c = Offset(s.width / 2, s.height / 2);
    final r = math.min(s.width, s.height) / 2 - _stroke / 2;
    cv.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..color = NC.track);
    final f = frac.clamp(0.0, 1.0);
    if (f <= 0) return;
    final sweep = 2 * math.pi * f;
    final rect = Rect.fromCircle(center: c, radius: r);
    cv.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..strokeCap = StrokeCap.round
          ..color = tone.withValues(alpha: .35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, S.x2));
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round;
    if (sweep < .2) {
      arc.color = tone;
    } else {
      arc.shader = SweepGradient(
        startAngle: 0,
        endAngle: sweep,
        colors: [tone.withValues(alpha: .5), tone],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);
    }
    cv.drawArc(rect, -math.pi / 2, sweep, false, arc);
  }

  @override
  bool shouldRepaint(_FoodRing o) => o.frac != frac || o.tone != tone;
}

// ── servings stepper ────────────────────────────────────────────────────────

class _Stepper extends StatelessWidget {
  final double value;
  final ValueChanged<double> onChanged;
  const _Stepper({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      decoration: BoxDecoration(color: p.card2, borderRadius: R.rPill),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Pressable(
          onTap: value > .5 ? () => onChanged(value - .5) : null,
          semanticLabel: 'Fewer servings',
          child: Icon(LucideIcons.minus,
              size: I.md, color: value > .5 ? p.ink : p.ink3),
        ),
        Text(fmtNum(value, dec: 1),
            style: F.nRow.copyWith(color: p.ink), maxLines: 1),
        Pressable(
          onTap: value < 20 ? () => onChanged(value + .5) : null,
          semanticLabel: 'More servings',
          child: Icon(LucideIcons.plus, size: I.md, color: p.ink),
        ),
      ]),
    );
  }
}

// ── amount + unit ───────────────────────────────────────────────────────────

/// Unit chips (g, oz, serving, ml, cup when they make sense) and the amount
/// field. Reports the amount in grams.
class _AmountEditor extends StatefulWidget {
  final double grams;
  final bool liquid;
  final double? servingG;
  final String servingLabel, initialUnit;
  final ValueChanged<double> onGrams;
  final ValueChanged<String> onUnit;
  const _AmountEditor({
    super.key,
    required this.grams,
    required this.liquid,
    required this.servingG,
    required this.servingLabel,
    required this.initialUnit,
    required this.onGrams,
    required this.onUnit,
  });

  @override
  State<_AmountEditor> createState() => _AmountEditorState();
}

class _AmountEditorState extends State<_AmountEditor> {
  late String _unit = widget.initialUnit;
  late double _grams = widget.grams;
  late final TextEditingController _ctl;

  List<String> get _units => [
        'g',
        'oz',
        if (widget.servingG != null) 'serving',
        if (widget.liquid) ...['ml', 'cup'],
      ];

  double _factor(String u) => switch (u) {
        'oz' => _kOz,
        'cup' => _kCup,
        'serving' => widget.servingG ?? 100,
        _ => 1,
      };

  String _show(double grams, String u) {
    final v = grams / _factor(u);
    return fmtNum(v, dec: u == 'g' || u == 'ml' ? 1 : 2);
  }

  @override
  void initState() {
    super.initState();
    if (!_units.contains(_unit)) _unit = 'g';
    _ctl = TextEditingController(text: _show(_grams, _unit));
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _typed(String s) {
    final v = double.tryParse(s.trim().replaceAll(',', '.'));
    if (v == null || v <= 0 || !v.isFinite) return;
    _grams = (v * _factor(_unit)).clamp(.1, 20000);
    widget.onGrams(_grams);
    setState(() {});
  }

  void _pick(String u) {
    setState(() {
      _unit = u;
      _ctl.text = _show(_grams, u);
    });
    widget.onUnit(u == 'ml' || u == 'cup' ? 'ml' : 'g');
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: S.x2, runSpacing: S.x1, children: [
        for (final u in _units)
          FoodChip(
            u == 'serving' && widget.servingLabel.isNotEmpty
                ? 'serving'
                : u,
            on: u == _unit,
            onTap: () => _pick(u),
          ),
      ]),
      const SizedBox(height: S.x2),
      AppField(
        controller: _ctl,
        label: _unit == 'serving' && widget.servingLabel.isNotEmpty
            ? 'Amount (1 serving = ${widget.servingLabel})'
            : 'Amount ($_unit)',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textStyle: F.head,
        onChanged: _typed,
      ),
      if (_unit != 'g' && _unit != 'ml')
        Padding(
          padding: const EdgeInsets.only(top: S.x1),
          child: Text('= ${fmtNum(_grams, dec: 1)} g',
              textAlign: TextAlign.end, style: F.cap.copyWith(color: p.ink3)),
        ),
    ]);
  }
}

// ── ingredient sheet ────────────────────────────────────────────────────────

class _IngredientEditor extends StatefulWidget {
  final _Item item;
  final double servings;
  const _IngredientEditor({required this.item, required this.servings});

  @override
  State<_IngredientEditor> createState() => _IngredientEditorState();
}

class _IngredientEditorState extends State<_IngredientEditor> {
  late final TextEditingController _name;

  _Item get _it => widget.item;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: _it.name);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final g = _it.at(widget.servings);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppField(
        controller: _name,
        label: 'Name',
        textCapitalization: TextCapitalization.sentences,
        onChanged: (v) {
          if (v.trim().isNotEmpty) _it.name = v.trim();
        },
      ),
      if (_it.scalable) ...[
        const SizedBox(height: S.x3),
        _AmountEditor(
          grams: _it.grams * widget.servings,
          liquid: _it.liquid,
          servingG: _it.servingG,
          servingLabel: _it.servingLabel,
          initialUnit: _it.unit == 'ml' ? 'ml' : 'g',
          onGrams: (v) => setState(() => _it.grams = v / widget.servings),
          onUnit: (u) => _it.unit = u,
        ),
      ],
      const SizedBox(height: S.x3),
      Text(
        '${g.kcal == null ? '—' : fmtNum(g.kcal)} kcal  ·  '
        'P ${fmtNum(g.proteinG)}  C ${fmtNum(g.carbsG)}  F ${fmtNum(g.fatG)}',
        textAlign: TextAlign.center,
        style: F.cap.copyWith(color: p.ink3),
      ),
      const SizedBox(height: S.x4),
      BigButton('Done', onTap: () => Navigator.of(c).pop(false)),
      const SizedBox(height: S.x2),
      BigButton('Remove ingredient',
          soft: true, onTap: () => Navigator.of(c).pop(true)),
    ]);
  }
}

// ── fix page ────────────────────────────────────────────────────────────────

/// "Fix result": say what is wrong in a sentence, the model re-estimates with
/// the previous items in hand. Pops the new estimate.
class FoodFixPage extends StatefulWidget {
  final FoodEstimate previous;
  final Uint8List? photo;
  const FoodFixPage({super.key, required this.previous, this.photo});

  @override
  State<FoodFixPage> createState() => _FoodFixPageState();
}

class _FoodFixPageState extends State<FoodFixPage> {
  final _ctl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _update() async {
    final text = _ctl.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await foodFixImpl(
        config: foodConfigOf(context),
        previous: widget.previous,
        correction: text,
        photos: widget.photo == null ? const [] : [widget.photo!],
      );
      if (!mounted) return;
      if (identical(next, widget.previous)) {
        setState(() {
          _busy = false;
          _error = 'That change could not be applied. Try wording it differently.';
        });
        return;
      }
      Navigator.of(context).pop(next);
    } on CoachException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not reach the AI model. Try again.';
        });
      }
    }
  }

  /// What is being fixed: the name, what it holds and its calories, so the
  /// words typed below have something to point at.
  Widget _summary(BuildContext c) {
    final p = P.of(c);
    final est = widget.previous;
    double? kcal;
    for (final i in est.items) {
      if (i.kcal != null) kcal = (kcal ?? 0) + i.kcal!;
    }
    return FoodCard(
      pad: const EdgeInsets.all(S.x4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const FoodGlyphDisc(LucideIcons.sparkles, NC.tileDescribe,
            size: S.x10, soft: true),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(est.title.isEmpty ? 'Meal' : est.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: F.body.copyWith(
                    color: p.ink, fontWeight: FontWeight.w700)),
            Text(
              [for (final i in est.items) i.name].join(', '),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: F.cap.copyWith(color: p.ink3),
            ),
          ]),
        ),
        const SizedBox(width: S.x3),
        Text(kcal == null ? '—' : '${fmtNum(kcal)} kcal',
            maxLines: 1, style: F.nSmall.copyWith(color: p.ink)),
      ]),
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ready = foodAiReady(c);
    return Scaffold(
      backgroundColor: HT.foot,
      body: FoodPage(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: const NavBar('Fix result'),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x6),
              children: [
                _summary(c),
                const SizedBox(height: S.x4),
                if (!ready)
                  const FoodAiOffCard(what: 'Fixing results')
                else if (_busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: S.x8),
                    child: Center(
                        child: FoodAnalyzingPill(caption: 'Updating the estimate')),
                  )
                else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: S.x4, vertical: S.x2),
                    decoration: const BoxDecoration(
                        color: HM.card, borderRadius: R.rMd),
                    child: AppField(
                      controller: _ctl,
                      bare: true,
                      hint: 'Describe what needs to be fixed',
                      semanticLabel: 'What needs to be fixed',
                      minLines: 3,
                      maxLines: 6,
                      autofocus: true,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(height: S.x3),
                  Text(
                    'Example: it was 2 eggs, not 3, and there was no butter.',
                    textAlign: TextAlign.center,
                    style: F.cap.copyWith(color: p.ink3, height: 1.5),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: S.x3),
                    ErrorLine(_error!),
                  ],
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
            child: BigButton(
              'Update',
              busy: _busy,
              onTap: ready && _ctl.text.trim().isNotEmpty && !_busy
                  ? _update
                  : null,
            ),
          ),
        ]),
      ),
    );
  }
}
