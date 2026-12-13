// Small pieces the add-food flow shares: the AI gate and its neutral card,
// number text (null is a dash, never a zero), the chip, and the helpers that
// turn a search row or a model's guess into a logged entry.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ai/food_ai.dart';
import '../../coach/coach_config.dart';
import '../../coach/coach_engine.dart' show CoachException;
import '../../data/db.dart' show LocalDb;
import '../../data/day_label.dart';
import '../../data/nutrition_store.dart';
import '../../data/off_lookup.dart';
import '../../state/ai_master.dart';
import '../profile/settings_tree.dart' show AiSettings, InfoCard;
import '../screens/coach.dart' show CoachSetup, coachReadyNow;
import '../screens/coach_here.dart' show CoachPill;
import '../screens/home_screen.dart' show go;
import '../ui2.dart';

/// A test seam: true/false forces the answer of [foodAiReady].
@visibleForTesting
bool? foodAiReadyOverride;

/// Whether the food flows may talk to a model: the master switch is on and a
/// provider is set up. Event handlers only (it reads, it does not listen).
bool foodAiReady(BuildContext c) =>
    foodAiReadyOverride ?? (AiMaster.on && coachReadyNow(c));

/// The user's provider config, or a blank one when there is none above (a
/// test). Callers check [foodAiReady] first.
CoachConfig foodConfigOf(BuildContext c) {
  try {
    return c.read<CoachConfig>();
  } catch (_) {
    return CoachConfig();
  }
}

/// Where the neutral "AI is off" card leads: the switch when it is off, the
/// provider setup when there is no key yet.
void openAiSetup(BuildContext c) =>
    go(c, AiMaster.on ? const CoachSetup() : const AiSettings());

/// The neutral card that stands where an AI action would be.
class FoodAiOffCard extends StatelessWidget {
  final String what;
  const FoodAiOffCard({super.key, this.what = 'Photo and text logging'});

  @override
  Widget build(BuildContext c) => InfoCard(
        AiMaster.on ? 'No AI provider set up' : 'AI features are off',
        '$what needs an AI model. Everything else here works without one.',
        link: AiMaster.on ? 'Set up AI' : 'Open AI settings',
        icon: LucideIcons.cpu,
        onLink: () => openAiSetup(c),
      );
}

// ── words and numbers ───────────────────────────────────────────────────────

String mealName(String meal) => switch (meal) {
      'breakfast' => 'Breakfast',
      'lunch' => 'Lunch',
      'dinner' => 'Dinner',
      _ => 'Snacks',
    };

/// A figure without a trailing ".0"; null is a dash.
String fmtNum(double? v, {int dec = 0}) {
  if (v == null || !v.isFinite) return '—';
  if (dec == 0) return v.round().toString();
  final s = v.toStringAsFixed(dec);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

/// Grams of a macro: whole from 100 up, one decimal below.
String fmtG(double? v) => v == null
    ? '—'
    : '${fmtNum(v, dec: v >= 100 ? 0 : 1)} g';

int? stampFor(String date, [DateTime? now]) {
  final n = now ?? DateTime.now();
  return date == todayLabel(n) ? n.millisecondsSinceEpoch ~/ 1000 : null;
}

/// A glyph for a food, from its name; the meal's own glyph when the name says
/// nothing. One vocabulary for the day log, search rows and the result head.
IconData foodGlyph(String name, {String? meal}) {
  final n = name.toLowerCase();
  bool has(List<String> w) => w.any(n.contains);
  if (has(['egg', 'omelet', 'omelette', 'avocado'])) return ActIcons.fEgg;
  if (has(['chicken', 'turkey', 'wing'])) return ActIcons.fDrumstick;
  if (has(['beef', 'steak', 'pork', 'bacon', 'sausage', 'ham', 'lamb', 'meat'])) {
    return ActIcons.fSteak;
  }
  if (has(['fish', 'salmon', 'tuna', 'shrimp', 'prawn', 'cod', 'sushi'])) {
    return ActIcons.fFish;
  }
  if (has(['milk', 'yogurt', 'yoghurt', 'cheese', 'kefir', 'protein shake',
      'whey'])) {
    return ActIcons.fDairy;
  }
  if (has(['pizza'])) return ActIcons.fPizza;
  if (has(['burger'])) return ActIcons.fBurger;
  if (has(['toast', 'bread', 'bagel'])) return ActIcons.fBread;
  if (has(['sandwich', 'wrap', 'sub'])) return ActIcons.fSandwich;
  if (has(['croissant', 'pastry', 'bakery'])) return ActIcons.fCroissant;
  if (has(['salad', 'lettuce', 'broccoli', 'spinach', 'vegetable', 'veg'])) {
    return ActIcons.fSalad;
  }
  if (has(['carrot'])) return ActIcons.fCarrot;
  if (has(['banana'])) return ActIcons.fBanana;
  if (has(['berry', 'berries', 'cherry', 'grape'])) return ActIcons.fCherries;
  if (has(['apple', 'pear', 'orange', 'fruit', 'peach'])) return ActIcons.fApple;
  if (has(['soup', 'stew', 'curry', 'ramen', 'rice', 'pasta', 'noodle', 'oat',
      'cereal', 'granola', 'porridge', 'quinoa', 'bowl'])) {
    return ActIcons.fBowl;
  }
  if (has(['cake', 'brownie', 'muffin', 'pancake', 'waffle'])) {
    return ActIcons.fCake;
  }
  if (has(['cookie', 'biscuit', 'chocolate', 'candy', 'sweet'])) {
    return ActIcons.fCookie;
  }
  if (has(['ice cream', 'gelato'])) return ActIcons.fIceCream;
  if (has(['nut', 'almond', 'peanut', 'seed', 'bean', 'lentil', 'chickpea',
      'tofu'])) {
    return ActIcons.fNut;
  }
  if (has(['coffee', 'tea', 'latte'])) return ActIcons.fCup;
  if (has(['juice', 'soda', 'cola', 'smoothie', 'shake'])) return ActIcons.fGlass;
  if (has(['beer'])) return ActIcons.fBeer;
  if (has(['wine'])) return ActIcons.fWine;
  return switch (meal) {
    'breakfast' => ActIcons.fCup,
    'lunch' => ActIcons.fBowl,
    'snack' => ActIcons.fApple,
    _ => ActIcons.fCutlery,
  };
}

// ── chip ────────────────────────────────────────────────────────────────────

/// A small choice pill: the chosen one in ink, the rest on the field ground.
class FoodChip extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback? onTap;
  final IconData? icon;
  const FoodChip(this.label, {super.key, this.on = false, this.onTap, this.icon});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = on ? p.bg : p.ink2;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
        decoration: BoxDecoration(
          color: on ? p.ink : HM.card,
          borderRadius: R.rPill,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: I.sm, color: ink),
            const SizedBox(width: S.x1),
          ],
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(color: ink, fontWeight: FontWeight.w700)),
          ),
        ]),
      ),
    );
  }
}

/// The four meals as chips.
class FoodMealChips extends StatelessWidget {
  final String meal;
  final ValueChanged<String> onPick;
  const FoodMealChips({super.key, required this.meal, required this.onPick});

  @override
  Widget build(BuildContext c) => Wrap(spacing: S.x2, runSpacing: S.x1, children: [
        for (final m in kMeals)
          FoodChip(mealName(m), on: m == meal, onTap: () => onPick(m)),
      ]);
}

// ── data helpers ────────────────────────────────────────────────────────────

/// A product at [grams] (its default portion when null) as a model-shaped
/// guess: every figure scaled from per-100 g, absent stays absent.
FoodGuess guessOfProduct(OffProduct p, {double? grams}) {
  final g = grams ?? p.defaultPortionG;
  double? s(double? v) => v == null ? null : v * g / 100;
  return FoodGuess(
    name: p.label,
    grams: g,
    portion: p.servingLabel,
    kcal: s(p.kcal),
    proteinG: s(p.proteinG),
    carbsG: s(p.carbsG),
    fatG: s(p.fatG),
    fibreG: s(p.fibreG),
    sugarG: s(p.sugarG),
    satFatG: s(p.satFatG),
    sodiumMg: s(p.sodiumMg),
  );
}

/// One logged entry as a guess, at the quantity it was logged with. Null when
/// the entry has no gram quantity (a quick add), since it cannot be scaled.
FoodGuess guessOfEntry(FoodEntry e) {
  final scalable = e.quantity != null && (e.unit == 'g' || e.unit == 'ml');
  return FoodGuess(
    name: e.label,
    grams: scalable ? e.quantity! : 0,
    kcal: e.kcal,
    proteinG: e.proteinG,
    carbsG: e.carbsG,
    fatG: e.fatG,
    fibreG: e.fibreG,
    sugarG: e.sugarG,
    satFatG: e.satFatG,
    sodiumMg: e.sodiumMg,
  );
}

FoodSource sourceOfDef(Object? s) => switch (s) {
      'verified' => FoodSource.verified,
      'barcode' => FoodSource.barcode,
      _ => FoodSource.manual,
    };

/// Log earlier entries again on [date] as a new meal: new ids, the clock set
/// to now on today (no time on another day), the photo left behind.
Future<void> repeatEntries(
  List<FoodEntry> entries, {
  required String date,
  String? meal,
}) async {
  if (entries.isEmpty) return;
  final db = await LocalDb.instance;
  final now = DateTime.now();
  final at = stampFor(date, now);
  final stamp = now.microsecondsSinceEpoch;
  final m = meal ?? mealForHour(now.hour);
  final items = [
    for (var i = 0; i < entries.length; i++)
      FoodEntry(
        id: 'f${stamp + i}',
        date: date,
        meal: m,
        label: entries[i].label,
        atTs: at,
        foodKey: entries[i].foodKey,
        quantity: entries[i].quantity,
        unit: entries[i].unit,
        kcal: entries[i].kcal,
        proteinG: entries[i].proteinG,
        carbsG: entries[i].carbsG,
        fatG: entries[i].fatG,
        fibreG: entries[i].fibreG,
        sugarG: entries[i].sugarG,
        satFatG: entries[i].satFatG,
        sodiumMg: entries[i].sodiumMg,
        source: FoodSource.repeat,
        confirmed: true,
      ),
  ];
  if (items.length == 1) {
    await NutritionDb.put(db, items.first);
  } else {
    await NutritionDb.putMeal(db, items);
  }
}

/// The picture of a photo meal: bytes in hand, or the saved file. Nothing
/// (not even a gap) when there is neither or the file is gone.
Widget foodPhoto(Uint8List? bytes, String? path, {BoxFit fit = BoxFit.cover}) {
  Widget gap(BuildContext c, Object e, StackTrace? s) => const SizedBox.shrink();
  if (bytes != null) return Image.memory(bytes, fit: fit, errorBuilder: gap);
  if (path != null) return Image.file(File(path), fit: fit, errorBuilder: gap);
  return const SizedBox.shrink();
}

// ── analysing, with a wait the person can see ───────────────────────────────

/// A test seam for the describe / generate request.
Future<FoodEstimate> Function({
  required CoachConfig config,
  String text,
  List<Uint8List> photos,
}) foodAnalyzeImpl = analyzeFood;

/// Runs [work] under the analyzing pill (non-dismissible), the same light
/// that runs round the coach button.
Future<T?> foodBusy<T>(
  BuildContext c,
  String text,
  Future<T> Function() work,
) async {
  final nav = Navigator.of(c);
  showDialog<void>(
    context: c,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      // A dialog has no Material of its own: without one the text gets
      // Flutter's yellow "no text style" underline.
      child: Material(
        type: MaterialType.transparency,
        child: Center(child: FoodAnalyzingPill(caption: text)),
      ),
    ),
  );
  try {
    return await work();
  } finally {
    if (nav.mounted) nav.pop();
  }
}

/// A one-button message.
Future<void> foodNotice(BuildContext c, String title, String body) =>
    AppDialog.show(c, title: title, body: body, primary: 'OK');

/// Ask the model about [text] and/or [photos] with a visible wait. Null when it
/// failed or found no food (the person was told why).
Future<FoodEstimate?> analyzeWithNotice(
  BuildContext c, {
  String text = '',
  List<Uint8List> photos = const [],
  String busy = 'Analyzing',
}) async {
  final cfg = foodConfigOf(c);
  String? problem;
  final est = await foodBusy<FoodEstimate?>(c, busy, () async {
    try {
      return await foodAnalyzeImpl(config: cfg, text: text, photos: photos);
    } on CoachException catch (e) {
      problem = e.message;
    } catch (_) {
      problem = 'Could not reach the AI model. Try again.';
    }
    return null;
  });
  if (!c.mounted) return null;
  if (est == null) {
    await foodNotice(c, 'Could not analyze', problem ?? 'Try again.');
    return null;
  }
  if (est.isEmpty) {
    await foodNotice(c, 'No food found',
        'The model could not find any food in that. Try describing it differently.');
    return null;
  }
  return est;
}

// ── the look of Home and Health ─────────────────────────────────────────────

/// The Health tab's page: slate under the title, darkening to near-black by the
/// cards, at fixed depths. Wrap a screen's body in it.
class FoodPage extends StatelessWidget {
  final Widget child;

  /// False when the page's first thing is a picture that runs under the status
  /// bar (the result's hero).
  final bool safeTop;
  const FoodPage({super.key, required this.child, this.safeTop = true});

  @override
  Widget build(BuildContext c) {
    final h = MediaQuery.sizeOf(c).height;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: HT.foot,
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
      child: SafeArea(top: safeTop, child: child),
    );
  }
}

/// A Health-tab card: the white veil, the 13 pt radius, its padding.
class FoodCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final EdgeInsets pad;
  const FoodCard({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.pad = const EdgeInsets.symmetric(horizontal: HT.padX, vertical: S.x3),
  });

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: semanticLabel,
        child: Container(
          width: double.infinity,
          padding: pad,
          decoration: const BoxDecoration(
            color: HM.card,
            borderRadius: BorderRadius.all(Radius.circular(HT.radius)),
          ),
          child: child,
        ),
      );
}

/// A card's small caps title, as the Health cards set it.
class FoodKicker extends StatelessWidget {
  final String text;
  const FoodKicker(this.text, {super.key});

  @override
  Widget build(BuildContext c) => Text(text.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: HM.kicker.copyWith(color: DC.pure));
}

/// A macro letter in its colour (letters only, never the figures).
TextSpan foodLetter(BuildContext c, String letter, Color tone) => TextSpan(
    text: letter,
    style: TextStyle(color: P.of(c).on(tone), fontWeight: FontWeight.w800));

/// "146 kcal · P 14 C 6 F 8": the figures in muted ink, each letter in its
/// macro's colour. A missing figure is a dash.
TextSpan foodMacroSpan(
  BuildContext c,
  double? kcal,
  double? protein,
  double? carbs,
  double? fat,
) =>
    TextSpan(children: [
      TextSpan(text: '${kcal == null ? '—' : fmtNum(kcal)} kcal  ·  '),
      foodLetter(c, 'P', NC.protein),
      TextSpan(text: ' ${fmtNum(protein)}  '),
      foodLetter(c, 'C', NC.carbs),
      TextSpan(text: ' ${fmtNum(carbs)}  '),
      foodLetter(c, 'F', NC.fat),
      TextSpan(text: ' ${fmtNum(fat)}'),
    ]);

/// A round glyph in a tone: solid with a soft glow (the add sheet's tiles, a
/// result with no photo), or [soft], a wash of the tone with the glyph in it
/// (a search row).
class FoodGlyphDisc extends StatelessWidget {
  final IconData icon;
  final Color tone;
  final double size;
  final bool soft;
  const FoodGlyphDisc(
    this.icon,
    this.tone, {
    super.key,
    this.size = S.x8,
    this.soft = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final fill = p.fill(tone);
    final glyph = size >= S.x10 ? I.lg : I.md;
    // Soft is the app's neutral glyph disc (the log's): a faint wash of ink
    // and the glyph in muted ink. Only the add sheet's tiles keep a colour.
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: soft ? p.ink.withValues(alpha: .08) : fill,
        shape: BoxShape.circle,
        boxShadow: soft
            ? null
            : [
                BoxShadow(
                  color: fill.withValues(alpha: .4),
                  blurRadius: S.x4,
                  spreadRadius: -S.x1,
                ),
              ],
      ),
      child: Icon(icon, size: glyph, color: soft ? p.ink2 : p.inkOn(fill)),
    );
  }
}

/// A thin bar split by protein, carbs and fat in their colours: what a food
/// is made of, at a glance. Empty (the track) when it has no macro figures.
class FoodSplitBar extends StatelessWidget {
  final double? protein, carbs, fat;
  const FoodSplitBar({super.key, this.protein, this.carbs, this.fat});

  @override
  Widget build(BuildContext c) {
    final parts = [
      (protein ?? 0, NC.protein),
      (carbs ?? 0, NC.carbs),
      (fat ?? 0, NC.fat),
    ].where((e) => e.$1 > 0).toList();
    return ClipRRect(
      borderRadius: R.rPill,
      child: SizedBox(
        height: S.x1,
        child: parts.isEmpty
            ? const ColoredBox(color: NC.track)
            : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < parts.length; i++) ...[
                  if (i > 0) const SizedBox(width: S.half / 2),
                  Expanded(
                    flex: (parts[i].$1 * 100).round().clamp(1, 1 << 20),
                    child: ColoredBox(color: parts[i].$2),
                  ),
                ],
              ]),
      ),
    );
  }
}

/// One way in on the add sheet: a glowing glyph disc in its own tone (or
/// [art], a picture standing in for it), a title and a one-line hint. It
/// slides up and fades in by [index] when the sheet opens, and squeezes under
/// a finger.
class FoodActionTile extends StatelessWidget {
  final IconData icon;
  final Color tone;
  final String title, hint;
  final VoidCallback onTap;
  final int index;

  /// A picture for the top of the tile instead of the glyph disc.
  final Widget? art;
  const FoodActionTile({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.hint,
    required this.onTap,
    this.index = 0,
    this.art,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: motion(c, Motion.slow + Motion.fast * index),
      curve: Ease.standard,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - t) * S.x4), child: child),
      ),
      child: Pressable(
        onTap: onTap,
        pressScale: .95,
        semanticLabel: title,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(S.x3),
          decoration: const BoxDecoration(
            color: HM.card,
            borderRadius: BorderRadius.all(Radius.circular(HT.radius)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            art ?? FoodGlyphDisc(icon, tone, size: S.x10),
            const SizedBox(height: S.x3),
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            Text(hint,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(color: p.ink3)),
          ]),
        ),
      ),
    );
  }
}

/// An empty list's words, centred under a soft glyph disc (or [art], a
/// picture in its place).
class FoodEmpty extends StatelessWidget {
  final String text;
  final IconData icon;
  final Widget? art;
  const FoodEmpty(this.text, {super.key, required this.icon, this.art});

  @override
  Widget build(BuildContext c) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x6),
      child: Column(children: [
        art ?? FoodGlyphDisc(icon, NC.food, size: S.x12, soft: true),
        const SizedBox(height: S.x3),
        Text(text,
            textAlign: TextAlign.center,
            style: F.cap.copyWith(color: P.of(c).ink3, height: 1.5)),
      ]),
    );
  }
}

/// "Analyzing…": the coach button's pill, light running round its edge.
class FoodAnalyzingPill extends StatefulWidget {
  final String? caption;

  /// The words in the pill and a quiet line under them; with [expand] the
  /// pill takes the width it is given at [side] tall (a row of the log).
  final String? label, sub;
  final bool expand;
  final double side;
  const FoodAnalyzingPill({
    super.key,
    this.caption,
    this.label,
    this.sub,
    this.expand = false,
    this.side = S.x12 + S.x2,
  });

  @override
  State<FoodAnalyzingPill> createState() => _FoodAnalyzingPillState();
}

class _FoodAnalyzingPillState extends State<FoodAnalyzingPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _sweep = AnimationController(vsync: this, duration: Motion.lap)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed && mounted && Motion.enabled(context)) {
          _sweep.forward(from: 0);
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started && Motion.enabled(context)) {
      _started = true;
      _sweep.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final side = widget.side;
    final cap = widget.caption;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: widget.expand ? double.infinity : side * 2.9,
        height: side,
        child: CoachPill(
            sweep: _sweep,
            analyzing: true,
            side: side,
            label: widget.label,
            sub: widget.sub),
      ),
      if (cap != null && cap.isNotEmpty) ...[
        const SizedBox(height: S.x3),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x6),
          child: Text(cap,
              textAlign: TextAlign.center,
              style: F.cap.copyWith(color: DC.pure, fontWeight: FontWeight.w600)),
        ),
      ],
    ]);
  }
}

/// A short confirmation that outlives the screen that raised it.
void foodToast(BuildContext c, String text) {
  final m = ScaffoldMessenger.maybeOf(c);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(content: Text(text)));
}
