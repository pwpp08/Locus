// The add food sheet: four ways in as round buttons (Scan food, Barcode,
// Describe, Search), and one card of rows for Quick add, Saved foods and
// copying yesterday's meal, in the nutrition page's neutral style.
//
// Photo meals analyse in the background (the day page shows the card), a
// barcode or a label looks up and opens the result, a description is analysed
// here with a visible wait. Without AI the two AI tiles are replaced by a
// neutral card; everything else works.

import 'package:flutter/material.dart';

import '../../ai/food_ai.dart';
import '../../ai/food_jobs.dart';
import '../../coach/coach_engine.dart' show CoachException;
import '../../data/day_label.dart';
import '../../data/db.dart' show LocalDb;
import '../../data/nutrition_store.dart';
import '../../data/off_lookup.dart';
import '../../data/usda_lookup.dart';
import '../ui2.dart';
import 'food_camera.dart';
import 'food_parts.dart';
import 'food_result_screen.dart';
import 'food_search_screen.dart';
import 'quick_add_sheet.dart';

/// A test seam: the barcode lookup.
@visibleForTesting
Future<({OffResult result, bool usda})> Function(String code) barcodeLookupImpl =
    (code) => lookupBarcode(code);

/// Opens the add sheet and carries out whatever it picked. Completes when the
/// whole flow it started is over.
Future<void> openAddFood(
  BuildContext c, {
  required String date,
  String? meal,
}) async {
  final out = await AppSheet.show<_Out>(
    c,
    title: 'Add food',
    child: _AddSheet(date: date, meal: meal),
  );
  if (out == null || !c.mounted) return;
  switch (out) {
    case _OutCamera(:final mode):
      await _camera(c, date, meal, mode);
    case _OutSearch(:final tab):
      await openFoodSearch(c, date: date, meal: meal, tab: tab);
    case _OutQuick():
      await openQuickAdd(c, date: date, meal: meal);
    case _OutDescribed(:final estimate):
      await openFoodResult(
        c,
        FoodResultInput.estimate(estimate, date: date, meal: meal),
      );
    case _OutCopied():
      break;
  }
}

sealed class _Out {
  const _Out();
}

class _OutCamera extends _Out {
  final FoodCameraMode mode;
  const _OutCamera(this.mode);
}

class _OutSearch extends _Out {
  final FoodSearchTab tab;
  const _OutSearch(this.tab);
}

class _OutQuick extends _Out {
  const _OutQuick();
}

class _OutDescribed extends _Out {
  final FoodEstimate estimate;
  const _OutDescribed(this.estimate);
}

class _OutCopied extends _Out {
  const _OutCopied();
}

// ── camera, barcode, label ──────────────────────────────────────────────────

Future<void> _camera(
  BuildContext c,
  String date,
  String? meal,
  FoodCameraMode mode,
) async {
  final shot = await openFoodCamera(c, initial: mode);
  if (shot == null || !c.mounted) return;
  if (shot.kind == FoodShotKind.barcode) {
    await runBarcode(c, shot.code!, date: date, meal: meal);
    return;
  }
  final photo = shot.photo!;
  if (!foodAiReady(c)) {
    await foodNotice(c, 'AI is not set up',
        'Reading a photo needs an AI model. Turn it on in AI settings, or scan the barcode instead.');
    return;
  }
  if (shot.label) {
    // A label is read now: the numbers are on the pack, the wait is short.
    final small = await downscalePhoto(photo);
    if (!c.mounted) return;
    final est = await analyzeWithNotice(
      c,
      text: 'This is a photo of a nutrition label.',
      photos: [small],
      busy: 'Reading the label',
    );
    if (est == null || !c.mounted) return;
    await openFoodResult(
      c,
      FoodResultInput.estimate(est, date: date, meal: meal),
    );
    return;
  }
  // A plate: in the background, the day page shows the analyzing card.
  FoodJobs.instance.start(
    config: foodConfigOf(c),
    date: date,
    meal: meal,
    photo: photo,
  );
}

/// Looks a barcode up (the local cache first, then the network) and opens the
/// result, or says plainly why it could not.
Future<void> runBarcode(
  BuildContext c,
  String code, {
  required String date,
  String? meal,
}) async {
  OffProduct? product;
  var outcome = OffOutcome.notFound;
  final found = await foodBusy<bool>(c, 'Looking up the barcode', () async {
    final db = await LocalDb.instance;
    final cached = await NutritionDb.foodDef(db, code);
    if (cached != null) {
      product = OffProduct.fromDefRow(cached);
      return true;
    }
    final r = await barcodeLookupImpl(code);
    outcome = r.result.outcome;
    final p = r.result.product;
    if (r.result.outcome == OffOutcome.ok && p != null) {
      product = p;
      await NutritionDb.putFoodDef(db, p.toDefRow());
      return true;
    }
    return false;
  });
  if (!c.mounted) return;
  final p = product;
  if (found == true && p != null) {
    await openFoodResult(c, FoodResultInput.product(p, date: date, meal: meal));
    return;
  }
  final (title, body) = switch (outcome) {
    OffOutcome.refused => (
        'Barcode lookup is off',
        'Turn it on in Privacy settings to look products up, or search for the food by name.'
      ),
    OffOutcome.unreachable => (
        'Could not reach the database',
        'Check your connection and scan again, or search for the food by name.'
      ),
    OffOutcome.flagged => (
        'Data looks wrong',
        'The database flags this product\'s numbers as wrong, so none are shown. Search for the food by name instead.'
      ),
    _ => (
        'Product not found',
        'This barcode is not in the database. Search for the food by name, or describe it.'
      ),
  };
  await foodNotice(c, title, body);
}

// ── the sheet ───────────────────────────────────────────────────────────────

class _AddSheet extends StatefulWidget {
  final String date;
  final String? meal;
  const _AddSheet({required this.date, this.meal});

  @override
  State<_AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<_AddSheet> {
  bool _describing = false;
  bool _busy = false;
  String? _error;
  final _text = TextEditingController();
  List<FoodEntry> _yesterday = const [];

  late final String _meal = widget.meal ?? mealForHour(DateTime.now().hour);

  @override
  void initState() {
    super.initState();
    _loadYesterday();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadYesterday() async {
    final y = dayLabelBefore(widget.date, 1);
    if (y == null) return;
    final db = await LocalDb.instance;
    final all = await NutritionDb.entriesForDay(db, y);
    if (!mounted) return;
    setState(() => _yesterday = [
          for (final e in all)
            if (e.meal == _meal) e,
        ]);
  }

  Future<void> _copy() async {
    final db = await LocalDb.instance;
    await NutritionDb.copyEntries(
      db,
      [for (final e in _yesterday) e.id],
      widget.date,
      meal: _meal,
    );
    if (mounted) {
      foodToast(context,
          'Copied ${_yesterday.length} ${_yesterday.length == 1 ? 'item' : 'items'} to ${mealName(_meal)}');
      Navigator.of(context).pop(const _OutCopied());
    }
  }

  Future<void> _describe() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final est = await foodAnalyzeImpl(config: foodConfigOf(context), text: text);
      if (!mounted) return;
      if (est.isEmpty) {
        setState(() {
          _busy = false;
          _error = 'No food found in that. Try describing it differently.';
        });
        return;
      }
      Navigator.of(context).pop(_OutDescribed(est));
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

  /// A list row in the log's style: a soft disc, the label (and a hint),
  /// and a chevron.
  Widget _row(BuildContext c, IconData icon, String label, VoidCallback onTap,
      {String? hint, String? trailing}) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(children: [
          FoodGlyphDisc(icon, p.ink, soft: true),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
              if (hint != null)
                Text(hint,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F.cap.copyWith(color: p.ink3)),
            ]),
          ),
          if (trailing != null) ...[
            const SizedBox(width: S.x2),
            Text(trailing, style: F.cap.copyWith(color: p.ink3)),
          ],
          const SizedBox(width: S.x1),
          Icon(LucideIcons.chevronRight, size: I.md, color: p.ink3),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    if (_busy) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: S.x8),
        child: Center(child: FoodAnalyzingPill(caption: 'Working out what you ate')),
      );
    }
    if (_describing) return _describeView(c);
    final ai = foodAiReady(c);
    final ways = <({IconData icon, String title, String hint, VoidCallback onTap})>[
      if (ai)
        (
          icon: LucideIcons.camera,
          title: 'Scan food',
          hint: 'Snap your plate',
          onTap: () => Navigator.of(c).pop(const _OutCamera(FoodCameraMode.food)),
        ),
      (
        icon: LucideIcons.scanBarcode,
        title: 'Barcode',
        hint: 'Scan a package',
        onTap: () => Navigator.of(c).pop(const _OutCamera(FoodCameraMode.barcode)),
      ),
      if (ai)
        (
          icon: LucideIcons.pencil,
          title: 'Describe',
          hint: 'Type what you ate',
          onTap: () => setState(() => _describing = true),
        ),
      (
        icon: LucideIcons.search,
        title: 'Search',
        hint: 'Find a food',
        onTap: () => Navigator.of(c).pop(const _OutSearch(FoodSearchTab.search)),
      ),
    ];
    Widget divider() => Divider(height: S.hair, thickness: S.hair, color: p.line);
    final rows = <Widget>[
      // Large text has no room for a row of round buttons: the ways in
      // join the list instead, each with its hint.
      if (bigText(c))
        for (final w in ways)
          _row(c, w.icon, w.title, w.onTap, hint: w.hint),
      _row(c, LucideIcons.zap, 'Quick add',
          () => Navigator.of(c).pop(const _OutQuick()),
          hint: 'Just the calories and macros'),
      _row(c, LucideIcons.bookmark, 'Saved foods',
          () => Navigator.of(c).pop(const _OutSearch(FoodSearchTab.saved)),
          hint: 'Foods and meals you saved'),
      if (_yesterday.isNotEmpty)
        _row(
          c,
          LucideIcons.copy,
          "Copy yesterday's ${mealName(_meal).toLowerCase()}",
          _copy,
          trailing:
              '${_yesterday.length} ${_yesterday.length == 1 ? 'item' : 'items'}',
        ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!bigText(c)) ...[
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < ways.length; i++)
            Expanded(
              child: _Way(
                icon: ways[i].icon,
                label: ways[i].title,
                onTap: ways[i].onTap,
                index: i,
              ),
            ),
        ]),
        const SizedBox(height: S.x5),
      ],
      if (!ai) ...[
        const FoodAiOffCard(),
        const SizedBox(height: S.x3),
      ],
      FoodCard(
        pad: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) divider(),
            rows[i],
          ],
        ]),
      ),
    ]);
  }

  Widget _describeView(BuildContext c) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Say what you ate, with amounts if you know them.',
          style: F.cap.copyWith(color: p.ink3, height: 1.5)),
      const SizedBox(height: S.x3),
      AppField(
        controller: _text,
        hint: '2 slices of toast with peanut butter',
        minLines: 3,
        maxLines: 5,
        autofocus: true,
        enabled: !_busy,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
      ),
      if (_error != null) ...[
        const SizedBox(height: S.x3),
        ErrorLine(_error!),
      ],
      const SizedBox(height: S.x4),
      BigButton(
        _busy ? 'Analyzing' : 'Analyze',
        busy: _busy,
        onTap: _text.text.trim().isEmpty || _busy ? null : _describe,
      ),
      const SizedBox(height: S.x2),
      TextAction('Back', _busy ? null : () => setState(() => _describing = false)),
    ]);
  }
}

/// One way in, money-app style: a round soft button with its name under it.
/// They rise in one after another when the sheet opens.
class _Way extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int index;
  const _Way({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.index,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: motion(c, Motion.slow + Motion.fast * index),
      curve: Ease.emphasized,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - t) * S.x3),
          child: Transform.scale(scale: .85 + .15 * t, child: child),
        ),
      ),
      child: Pressable(
        onTap: onTap,
        pressScale: .92,
        semanticLabel: label,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: S.x12 + S.x1,
            height: S.x12 + S.x1,
            decoration: BoxDecoration(
              color: p.ink.withValues(alpha: .1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: I.lg, color: p.ink),
          ),
          const SizedBox(height: S.x2),
          Text(label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}
