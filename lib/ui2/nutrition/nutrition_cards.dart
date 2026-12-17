// The pieces of the Nutrition day page: week strip, calories card, macro
// cards, the log (entry cards, meal headers, background-job cards) and the
// empty state.
//
// Everything here is drawn from plain values the page hands in. Nothing reads
// the database. A figure that is not known is null and reads "—"; totals add
// up what is known.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../ai/food_ai.dart' show FoodEstimate;
import '../../ai/food_jobs.dart';
import '../../data/nutrition_store.dart';
import '../ui2.dart';
import 'food_parts.dart' show FoodAnalyzingPill, foodGlyph;

// ══════════════════ the ground ══════════════════

/// A card's ground, the Health tab's: a veil of white over the page, the
/// same corner. Every card on the day page stands on this.
const BoxDecoration kNutriCard = BoxDecoration(
  color: HM.card,
  borderRadius: BorderRadius.all(Radius.circular(HT.radius)),
);

/// The Health tab's card heading: tracked capitals, white.
TextStyle nutriKicker() => HM.kicker.copyWith(color: DC.pure);

Widget _card(
  Widget child, {
  VoidCallback? onTap,
  VoidCallback? onLongPress,
  String? label,
  EdgeInsets pad = const EdgeInsets.fromLTRB(
      S.x4, S.x3, S.x4, S.x3 + S.half),
}) {
  final box = Container(
    width: double.infinity,
    padding: pad,
    decoration: kNutriCard,
    child: child,
  );
  return onTap == null && onLongPress == null
      ? box
      : Pressable(
          onTap: onTap,
          onLongPress: onLongPress,
          semanticLabel: label,
          child: box);
}

// ══════════════════ numbers ══════════════════

/// "1,676". Null is "—".
String nutriInt(double? v) {
  if (v == null || !v.isFinite) return '—';
  final s = v.round().abs().toString();
  final b = StringBuffer(v.round() < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// One nutrient summed over some entries, honest about what it could not see.
///
/// [value] is null when entries exist but none reported the nutrient; it is 0
/// only when there is nothing logged at all. [floor] means some entries did
/// not report it, so the figure is a minimum.
class NutrientTally {
  const NutrientTally(this.value, {this.floor = false});
  final double? value;
  final bool floor;

  static NutrientTally of(
      Iterable<FoodEntry> entries, double? Function(FoodEntry) pick) {
    var total = 0.0;
    var known = 0, unknown = 0;
    for (final e in entries) {
      final v = pick(e);
      if (v == null) {
        unknown++;
      } else {
        total += v;
        known++;
      }
    }
    if (known + unknown == 0) return const NutrientTally(0);
    if (known == 0) return const NutrientTally(null);
    return NutrientTally(total, floor: unknown > 0);
  }
}

// ══════════════════ the log, grouped ══════════════════

/// One card of the log: a single entry, or the items of one logged meal
/// (they share a group id) shown as ONE card.
class LogItem {
  const LogItem(this.entries);
  final List<FoodEntry> entries;

  FoodEntry get first => entries.first;
  String get meal => first.meal;
  bool get isGroup => entries.length > 1;

  String get title {
    final g = first.groupTitle?.trim();
    if (isGroup && g != null && g.isNotEmpty) return g;
    final labels = [
      for (final e in entries)
        if (e.label.trim().isNotEmpty) e.label.trim(),
    ];
    return labels.isEmpty ? 'Food' : labels.join(', ');
  }

  /// First entry that has a picture.
  String? get photoPath {
    for (final e in entries) {
      final p = e.photoPath;
      if (p != null && p.isNotEmpty) return p;
    }
    return null;
  }

  int? get atTs {
    for (final e in entries) {
      if (e.atTs != null) return e.atTs;
    }
    return null;
  }

  NutrientTally get kcal => NutrientTally.of(entries, (e) => e.kcal);
  NutrientTally get protein => NutrientTally.of(entries, (e) => e.proteinG);
  NutrientTally get carbs => NutrientTally.of(entries, (e) => e.carbsG);
  NutrientTally get fat => NutrientTally.of(entries, (e) => e.fatG);
}

/// The day's entries as log cards, in time order: grouped entries collapse
/// into one card, placed where their first item is.
List<LogItem> groupLog(List<FoodEntry> entries) {
  final out = <LogItem>[];
  final at = <String, int>{};
  final buckets = <List<FoodEntry>>[];
  for (final e in entries) {
    final g = e.groupId;
    if (g == null) {
      buckets.add([e]);
    } else if (at.containsKey(g)) {
      buckets[at[g]!].add(e);
    } else {
      at[g] = buckets.length;
      buckets.add([e]);
    }
  }
  for (final b in buckets) {
    out.add(LogItem(b));
  }
  return out;
}

String mealName(String meal) => switch (meal) {
      'breakfast' => 'Breakfast',
      'lunch' => 'Lunch',
      'dinner' => 'Dinner',
      'snack' => 'Snacks',
      _ => meal.isEmpty ? 'Other' : meal[0].toUpperCase() + meal.substring(1),
    };

IconData mealIcon(String meal) => switch (meal) {
      'breakfast' => LucideIcons.coffee,
      'lunch' => LucideIcons.salad,
      'snack' => LucideIcons.apple,
      _ => LucideIcons.utensils,
    };

// ══════════════════ motion ══════════════════

/// A ring's sweep: out fast, a few percent past the mark, then settled.
/// (Ease.emphasized overshoots about twice as far; an arc wants less.)
const Curve _settle = Cubic(.2, .9, .3, 1.14);


/// A card arriving: it fades in and rises a few points. [index] staggers a
/// run of cards (capped, so a long log does not crawl in). A [fresh] card, one
/// just logged, takes a little longer and a soft light that fades off it.
/// Reduced motion shows it at once ([motion] collapses the duration).
class CardReveal extends StatefulWidget {
  const CardReveal(
      {super.key, required this.child, this.index = 0, this.fresh = false});
  final Widget child;
  final int index;
  final bool fresh;

  @override
  State<CardReveal> createState() => _CardRevealState();
}

class _CardRevealState extends State<CardReveal>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctl;
  late Animation<double> _rise;
  late Animation<double> _glow;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctl != null) return;
    final ctl = AnimationController(
        vsync: this,
        duration: motion(context, widget.fresh ? Motion.hero : Motion.slow));
    final begin = widget.fresh ? 0.0 : math.min(widget.index, 6) * .09;
    _rise = CurvedAnimation(
        parent: ctl,
        curve: Interval(begin, math.min(1.0, begin + (widget.fresh ? .5 : .6)),
            curve: Ease.standard));
    _glow = CurvedAnimation(
        parent: ctl, curve: const Interval(.25, 1, curve: Curves.easeInOut));
    _ctl = ctl;
    ctl.forward();
    if (widget.fresh) HapticFeedback.lightImpact();
  }

  @override
  void dispose() {
    _ctl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return AnimatedBuilder(
      animation: _ctl!,
      child: widget.child,
      builder: (c, child) => Opacity(
        opacity: _rise.value,
        child: Transform.translate(
          offset: Offset(0, widget.fresh ? 0 : (1 - _rise.value) * S.x3),
          child: Transform.scale(
            scale: widget.fresh ? .96 + .04 * _rise.value : 1,
            child: widget.fresh
                ? DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: kNutriCard.borderRadius,
                      color: p.ink.withValues(
                          alpha: .08 * math.sin(math.pi * _glow.value)),
                      border: Border.all(
                          color: p.ink.withValues(
                              alpha: .45 * math.sin(math.pi * _glow.value)),
                          width: S.half),
                    ),
                    child: child,
                  )
                : child,
          ),
        ),
      ),
    );
  }
}

/// A figure that counts up from nothing when it first shows and rolls to its
/// new value when that changes. Null is "—".
class _Count extends StatelessWidget {
  const _Count(this.value, this.style, {this.suffix = ''});
  final double? value;
  final TextStyle style;
  final String suffix;

  @override
  Widget build(BuildContext c) {
    final v = value;
    if (v == null || !v.isFinite) {
      return Text('—', maxLines: 1, style: style);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: v),
      duration: motion(c, Motion.roll),
      curve: Curves.easeOutQuart,
      builder: (c, x, _) =>
          Text('${nutriInt(x)}$suffix', maxLines: 1, style: style),
    );
  }
}

// ══════════════════ week strip ══════════════════

/// One day of the strip: its short name ([letter], "Mon") over its date in a
/// rounded pill. [fraction] is eaten over target (null: nothing logged, or no
/// target); the trends bars read it.
class WeekStripDay {
  const WeekStripDay({
    required this.day,
    required this.number,
    required this.letter,
    this.fraction,
    this.future = false,
    this.today = false,
  });
  final String day;
  final int number;
  final String letter;
  final double? fraction;
  final bool future;
  final bool today;
}

/// The week as seven day pills, the open one filled white with a bar under
/// it. Swipe it to move a week; tap a day to open it. Today carries a dot;
/// days to come are outlined and do not open.
class NutritionWeekStrip extends StatefulWidget {
  const NutritionWeekStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.onDay,
    this.onWeek,
  });

  final List<WeekStripDay> days;
  final String selected;
  final ValueChanged<String> onDay;

  /// A swipe: -1 for the week before, 1 for the week after.
  final ValueChanged<int>? onWeek;

  @override
  State<NutritionWeekStrip> createState() => _NutritionWeekStripState();
}

class _NutritionWeekStripState extends State<NutritionWeekStrip> {
  int _dir = 1;
  double _travel = 0;

  void _release(double v) {
    final lead = _travel.abs() > v.abs() / 20 ? _travel : v;
    if (_travel.abs() < S.x6 && v.abs() < 400) return;
    final dir = lead < 0 ? 1 : -1;
    setState(() => _dir = dir);
    widget.onWeek?.call(dir);
  }

  @override
  Widget build(BuildContext c) {
    final key = ValueKey(widget.days.first.day);
    final row = Row(children: [
      for (final d in widget.days)
        Expanded(
          child: _StripDay(
              d,
              selected: d.day == widget.selected,
              onTap: d.future ? null : () => widget.onDay(d.day)),
        ),
    ]);
    return SideDrag(
      onStart: () => _travel = 0,
      onDrag: (dx) => _travel += dx,
      onRelease: _release,
      child: AnimatedSwitcher(
        duration: motion(c, Motion.base),
        transitionBuilder: (child, a) {
          final incoming = child.key == key;
          final from = Offset((incoming ? _dir : -_dir) * .3, 0);
          return FadeTransition(
            opacity: a,
            child: SlideTransition(
                position: Tween<Offset>(begin: from, end: Offset.zero)
                    .animate(a),
                child: child),
          );
        },
        child: KeyedSubtree(key: key, child: row),
      ),
    );
  }
}

class _StripDay extends StatelessWidget {
  const _StripDay(this.d, {required this.selected, this.onTap});
  final WeekStripDay d;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    const faint = NU.ink3;
    return Pressable(
      onTap: onTap,
      semanticLabel: '${d.letter} ${d.number}${d.today ? ', today' : ''}',
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(d.letter,
            maxLines: 1,
            style: (selected ? NU.dayNameOn : NU.dayName).copyWith(
                color: d.future ? faint : (selected ? p.ink : NU.ink2))),
        const SizedBox(height: S.x2),
        AnimatedContainer(
          duration: motion(c, Motion.base),
          width: NU.pill,
          height: NU.pill,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: NU.pillR,
            color: selected
                ? NU.pillOn
                : (d.future ? const Color(0x00000000) : NU.pillFill),
            border: d.future ? Border.all(color: NU.pillEdge) : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('${d.number}',
                maxLines: 1,
                style: NU.dayNum.copyWith(
                    color: selected
                        ? NU.pillOnInk
                        : (d.future ? faint : p.ink))),
          ),
        ),
        const SizedBox(height: S.x1 + S.half),
        // Under the open day, a short bar; under today, when another day is
        // open, a dot.
        AnimatedContainer(
          duration: motion(c, Motion.base),
          width: selected ? NU.mark.width : S.x1,
          height: selected ? NU.mark.height : S.x1,
          decoration: BoxDecoration(
            borderRadius: R.rPill,
            color: selected || d.today ? p.ink : const Color(0x00000000),
          ),
        ),
      ]),
    );
  }
}

// ══════════════════ hero: calories and macros ══════════════════

class MacroCell {
  const MacroCell({
    required this.label,
    required this.icon,
    required this.color,
    required this.eaten,
    this.target,
    this.unit = 'g',
  });
  final String label;
  final IconData icon;
  final Color color;
  final double? eaten;
  final double? target;
  final String unit;

  double get fraction {
    final t = target, e = eaten;
    if (t == null || t <= 0 || e == null) return 0;
    return (e / t).clamp(0, 1).toDouble();
  }
}

/// The page's hero, laid out as a money app shows a balance: the day's
/// calories large and centred, what is left in a pill under them (it opens
/// the targets), then the macros as one split card ([_MacroSplit]).
class CalorieCard extends StatefulWidget {
  const CalorieCard({
    super.key,
    required this.eaten,
    this.target,
    this.burned,
    this.onEdit,
    this.macros = const [],
    this.more = const [],
  });

  /// Calories eaten; null when foods are logged but none carries calories.
  final double? eaten;

  final double? target;

  /// The strap's measured day calories.
  final double? burned;

  /// The pencil beside the target: open the targets page.
  final VoidCallback? onEdit;

  /// Protein, carbs, fat (three), and fibre, sugar, sodium under "More".
  final List<MacroCell> macros, more;

  @override
  State<CalorieCard> createState() => _CalorieCardState();
}

class _CalorieCardState extends State<CalorieCard> {
  bool _more = false;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = widget.target;
    final e = widget.eaten;
    final has = t != null && t > 0 && e != null;
    final over = has && e > t;
    final String pill = !has
        ? (t == null ? 'Set a target' : 'No calories logged')
        : over
            ? '${nutriInt(e - t)} over ${nutriInt(t)}'
            : '${nutriInt(t - e)} left of ${nutriInt(t)}';

    // The balance: a label, the day's figure large with its unit small
    // beside it, and what is left in a pill that opens the targets.
    final hero = Column(children: [
      Text('Eaten today',
          maxLines: 1, style: NU.heroLabel.copyWith(color: NU.ink2)),
      const SizedBox(height: S.x1),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            _Count(e, NU.heroKcal.copyWith(color: p.ink)),
            Text(' kcal',
                maxLines: 1, style: NU.heroUnit.copyWith(color: p.ink)),
          ],
        ),
      ),
      const SizedBox(height: S.x3),
      Pressable(
        onTap: widget.onEdit,
        semanticLabel: widget.onEdit == null ? null : 'Nutrition targets',
        child: AnimatedContainer(
          duration: motion(c, Motion.base),
          padding: const EdgeInsets.symmetric(
              horizontal: S.x4, vertical: S.x2),
          decoration: BoxDecoration(
              color: over ? p.wash(C.poor) : NU.heroPillFill,
              borderRadius: R.rPill),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Text(pill,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NU.heroPill.copyWith(color: p.ink)),
            ),
            if (widget.onEdit != null) ...[
              const SizedBox(width: S.x1 + S.half),
              Icon(LucideIcons.pencil, size: I.sm, color: NU.ink2),
            ],
          ]),
        ),
      ),
      if (widget.burned != null) ...[
        const SizedBox(height: S.x2),
        _Count(widget.burned, NU.macroSub.copyWith(color: NU.ink3),
            suffix: ' burned'),
      ],
    ]);

    final macros = widget.macros.take(3).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: S.x2),
      hero,
      if (macros.isNotEmpty) ...[
        const SizedBox(height: S.x6),
        _MacroSplit(
          macros,
          more: widget.more,
          open: _more,
          onMore: widget.more.isEmpty
              ? null
              : () => setState(() => _more = !_more),
        ),
      ],
    ]);
  }
}

/// The macros as one card, as a money app shows where a balance sits: the
/// title, the grams eaten, ONE bar split by each macro's share of the
/// calories with a legend under it, then a row per macro with its own thin
/// bar and what is left. Fibre, sugar and sodium fold out at the foot.
class _MacroSplit extends StatelessWidget {
  const _MacroSplit(this.cells,
      {this.more = const [], this.open = false, this.onMore});
  final List<MacroCell> cells, more;
  final bool open;
  final VoidCallback? onMore;

  /// kcal per gram, by the macro's position: protein, carbs, fat.
  static const _kcalPerGram = [4.0, 4.0, 9.0];

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final kcal = [
      for (var i = 0; i < cells.length; i++)
        (cells[i].eaten ?? 0) * _kcalPerGram[i.clamp(0, 2)],
    ];
    final total = kcal.fold<double>(0, (a, b) => a + b);
    final grams =
        cells.fold<double>(0, (a, m) => a + (m.eaten ?? 0));
    String pct(int i) =>
        total <= 0 ? '0%' : '${(kcal[i] / total * 100).round()}%';

    final bar = SizedBox(
      height: NU.split,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: motion(c, Motion.roll),
        curve: _settle,
        builder: (c, v, _) => total <= 0
            ? const DecoratedBox(
                decoration:
                    BoxDecoration(color: NC.track, borderRadius: NU.barR))
            : Row(children: [
                for (var i = 0; i < cells.length; i++)
                  if (kcal[i] > 0) ...[
                    if (i > 0) const SizedBox(width: NU.splitGap),
                    Expanded(
                      flex: (kcal[i] / total * 1000).round().clamp(1, 1000),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: v,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                                color: cells[i].color,
                                borderRadius: NU.barR),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                  ],
              ]),
      ),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(NU.pad, NU.pad, NU.pad, S.x2),
      decoration: const BoxDecoration(color: HM.card, borderRadius: NU.r),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Macros',
            maxLines: 1, style: NU.cardTitle.copyWith(color: NU.ink2)),
        const SizedBox(height: S.x1),
        _Count(grams, NU.cardFigure.copyWith(color: p.ink), suffix: ' g'),
        const SizedBox(height: S.x4),
        bar,
        const SizedBox(height: S.x3),
        Wrap(spacing: S.x4, runSpacing: S.x1, children: [
          for (var i = 0; i < cells.length; i++)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: NU.dot,
                height: NU.dot,
                decoration: BoxDecoration(
                    color: cells[i].color, shape: BoxShape.circle),
              ),
              const SizedBox(width: S.x1 + S.half),
              Flexible(
                child: Text('${cells[i].label} ${pct(i)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NU.legend.copyWith(color: NU.ink2)),
              ),
            ]),
        ]),
        const SizedBox(height: S.x3),
        const Divider(color: NU.line, height: S.hair, thickness: S.hair),
        for (final m in cells) _MacroRow(m),
        AnimatedSize(
          duration: motion(c, Motion.base),
          curve: Ease.standard,
          alignment: Alignment.topCenter,
          child: open
              ? Column(children: [for (final m in more.take(3)) _MacroRow(m)])
              : const SizedBox(width: double.infinity),
        ),
        if (onMore != null)
          Pressable(
            onTap: onMore,
            semanticLabel: open ? 'Hide more nutrients' : 'More nutrients',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: S.tap),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(open ? 'Fewer nutrients' : 'More nutrients',
                    maxLines: 1,
                    style: NU.macroSub.copyWith(color: p.ink)),
                const SizedBox(width: S.x1),
                AnimatedRotation(
                  turns: open ? .5 : 0,
                  duration: motion(c, Motion.base),
                  child: Icon(LucideIcons.chevronDown,
                      size: I.sm, color: p.ink3),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// One macro of the split card: its glyph in a soft round, the name and what
/// is left under it, the grams over the target at the end, and a thin bar.
class _MacroRow extends StatelessWidget {
  const _MacroRow(this.cell);
  final MacroCell cell;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = cell.target, e = cell.eaten;
    final String foot;
    if (t == null || t <= 0) {
      foot = 'No target';
    } else if (e == null) {
      foot = 'Not reported';
    } else if (e > t) {
      foot = '${nutriInt(e - t)}${cell.unit} over';
    } else {
      foot = '${nutriInt(t - e)}${cell.unit} left';
    }
    final value = e == null
        ? '—'
        : t == null
            ? '${nutriInt(e)}${cell.unit}'
            : '${nutriInt(e)} / ${nutriInt(t)}${cell.unit}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x3),
      child: Row(children: [
        Container(
          width: S.x10,
          height: S.x10,
          decoration: BoxDecoration(
              color: p.wash(cell.color), shape: BoxShape.circle),
          child: Icon(cell.icon, size: I.sm, color: cell.color),
        ),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // At large text the figure takes a line of its own.
            if (bigText(c)) ...[
              Text(cell.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NU.macroName.copyWith(color: p.ink)),
              Text(value,
                  maxLines: 2, style: NU.macroVal.copyWith(color: p.ink)),
            ] else
              Row(children: [
                Expanded(
                  child: Text(cell.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NU.macroName.copyWith(color: p.ink)),
                ),
                const SizedBox(width: S.x2),
                Text(value,
                    maxLines: 1, style: NU.macroVal.copyWith(color: p.ink)),
              ]),
            const SizedBox(height: S.x1 + S.half),
            ClipRRect(
              borderRadius: NU.barR,
              child: SizedBox(
                height: NU.thin,
                width: double.infinity,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: cell.fraction),
                  duration: motion(c, Motion.hero),
                  curve: Ease.standard,
                  builder: (c, v, _) => ColoredBox(
                    color: NC.track,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: v,
                        child: ColoredBox(
                            color: cell.color,
                            child: const SizedBox.expand()),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: S.x1 + S.half),
            Text(foot,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NU.macroSub.copyWith(color: NU.ink3)),
          ]),
        ),
      ]),
    );
  }
}

// ══════════════════ the log ══════════════════

/// The food's picture: the photo in a rounded tile, or its silhouette on one.
class _Tile extends StatelessWidget {
  const _Tile({this.path, this.bytes, required this.icon, this.round = false});
  final String? path;

  /// The log's rows: a round avatar, as a statement's rows have.
  final bool round;
  final Uint8List? bytes;
  final IconData icon;

  @override
  Widget build(BuildContext c) {
    final shape = round
        ? const BorderRadius.all(Radius.circular(NU.avatar / 2))
        : NU.tileR;
    final glyph = DecoratedBox(
      decoration: BoxDecoration(color: NU.tileFill, borderRadius: shape),
      child: Center(child: Icon(icon, size: NU.tileGlyph, color: NU.tileInk)),
    );
    final path = this.path, b = bytes;
    final Widget? image = b != null
        ? Image.memory(b,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (context, error, stack) => glyph)
        : path != null
            ? Image.file(File(path),
                fit: BoxFit.cover,
                cacheWidth: 160,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) => glyph)
            : null;
    return SizedBox.square(
      dimension: round ? NU.avatar : NU.tile,
      child: image == null
          ? glyph
          : ClipRRect(borderRadius: shape, child: image),
    );
  }
}

String _grams(NutrientTally t) =>
    t.value == null ? '—' : '${nutriInt(t.value)}g';

/// "Today's food": the day's meals and foods as rows of one card, in time
/// order, each a picture, its name, P / C / F pills, the time, calories and
/// a cross to remove it.
class FoodLogCard extends StatelessWidget {
  const FoodLogCard(this.items,
      {super.key, this.onTap, this.onLongPress, this.onRemove, this.fresh});
  final List<LogItem> items;
  final ValueChanged<LogItem>? onTap, onLongPress, onRemove;

  /// Rows just logged: they slide in with a light on them.
  final bool Function(LogItem)? fresh;

  @override
  Widget build(BuildContext c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: NU.pad),
      decoration: const BoxDecoration(color: HM.card, borderRadius: NU.r),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0)
            const Divider(color: NU.line, height: S.hair, thickness: S.hair),
          CardReveal(
            key: ValueKey('entry-${items[i].first.id}'),
            index: i,
            fresh: fresh?.call(items[i]) ?? false,
            child: _FoodRow(items[i],
                onTap: onTap == null ? null : () => onTap!(items[i]),
                onLongPress:
                    onLongPress == null ? null : () => onLongPress!(items[i]),
                onRemove: onRemove == null ? null : () => onRemove!(items[i])),
          ),
        ],
      ]),
    );
  }
}

class _FoodRow extends StatelessWidget {
  const _FoodRow(this.item, {this.onTap, this.onLongPress, this.onRemove});
  final LogItem item;
  final VoidCallback? onTap, onLongPress, onRemove;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ts = item.atTs;
    final time = ts == null
        ? ''
        : MaterialLocalizations.of(c).formatTimeOfDay(
            TimeOfDay.fromDateTime(
                DateTime.fromMillisecondsSinceEpoch(ts * 1000)),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(c));
    // One grey line under the name, as a statement row has: the time, then
    // the macros that were reported. A food with no figures says what to do.
    final parts = [
      if (time.isNotEmpty) time,
      if (item.protein.value != null) 'P ${_grams(item.protein)}',
      if (item.carbs.value != null) 'C ${_grams(item.carbs)}',
      if (item.fat.value != null) 'F ${_grams(item.fat)}',
    ];
    final k = item.kcal.value;
    final noFigures = k == null &&
        item.protein.value == null &&
        item.carbs.value == null &&
        item.fat.value == null;
    final name = Text(item.title,
        maxLines: bigText(c) ? 3 : 1,
        overflow: TextOverflow.ellipsis,
        style: NU.rowName.copyWith(color: p.ink));
    final sub = Text(
        noFigures
            ? (time.isEmpty ? 'Tap to add numbers' : '$time · Tap to add numbers')
            : parts.join(' · '),
        maxLines: bigText(c) ? 3 : 2,
        overflow: TextOverflow.ellipsis,
        style: NU.rowSub.copyWith(color: NU.ink3));
    final amount = k == null
        ? null
        : Text('${nutriInt(k)} kcal',
            maxLines: 1, style: NU.rowAmount.copyWith(color: p.ink));
    final cross = onRemove == null
        ? null
        : Pressable(
            onTap: onRemove,
            semanticLabel: 'Remove ${item.title}',
            child: SizedBox(
              width: S.x6 + S.x1,
              height: S.x10,
              child: Align(
                alignment: Alignment.centerRight,
                child: Icon(LucideIcons.x, size: I.sm, color: p.ink3),
              ),
            ),
          );
    final Widget body = bigText(c)
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            name,
            const SizedBox(height: S.x1),
            sub,
            Row(children: [const Spacer(), ?amount, ?cross]),
          ])
        : Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [name, const SizedBox(height: S.half), sub],
              ),
            ),
            const SizedBox(width: S.x3),
            ?amount,
            ?cross,
          ]);
    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      semanticLabel: item.title,
      pressScale: 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: NU.rowPad),
        child: Row(children: [
          _Tile(
              path: item.photoPath,
              round: true,
              icon: foodGlyph(item.title, meal: item.meal)),
          const SizedBox(width: S.x3 + S.half),
          Expanded(child: body),
        ]),
      ),
    );
  }
}

/// A background analyze job: analyzing (ring), ready to review, or failed.
class JobCard extends StatelessWidget {
  const JobCard(this.job, {super.key, this.onTap, this.onRetry, this.onDismiss});
  final FoodJob job;

  /// Open the result (only when the job is ready).
  final VoidCallback? onTap;
  final VoidCallback? onRetry;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final FoodEstimate? est = job.result;
    final (String title, String sub) = switch (job.state) {
      FoodJobState.analyzing => (
          'Analyzing…',
          'You can leave this screen, we will keep going.'
        ),
      FoodJobState.ready => (
          (est?.title.trim().isNotEmpty ?? false) ? est!.title.trim() : 'Meal',
          est == null
              ? 'Ready to review'
              : 'Ready to review · ${est.items.length} '
                  '${est.items.length == 1 ? 'food' : 'foods'}'
        ),
      FoodJobState.failed => (
          'Couldn’t analyze',
          ((job.error?.trim().isNotEmpty ?? false) &&
                  !job.error!.startsWith('Could not analyze'))
              ? job.error!.trim()
              : 'Tap retry or add it by hand'
        ),
    };

    Widget tap(IconData icon, VoidCallback? f, String label) => Pressable(
          onTap: f,
          semanticLabel: label,
          child: Icon(icon, size: I.md, color: p.ink3),
        );

    final trailing = switch (job.state) {
      FoodJobState.analyzing => const SizedBox.shrink(),
      FoodJobState.ready => Row(mainAxisSize: MainAxisSize.min, children: [
          tap(LucideIcons.x, onDismiss, 'Discard'),
          Icon(LucideIcons.chevronRight, size: I.md, color: p.ink3),
        ]),
      FoodJobState.failed => Row(mainAxisSize: MainAxisSize.min, children: [
          tap(LucideIcons.refreshCw, onRetry, 'Try again'),
          tap(LucideIcons.x, onDismiss, 'Dismiss'),
        ]),
    };

    if (job.state == FoodJobState.analyzing) {
      // One row of the log: the photo if there is one, then the coach's
      // analysing pill at full width, with the shimmer.
      final words = job.text.trim();
      final label = job.photo != null
          ? (job.labelPhoto ? 'Reading your label…' : 'Analyzing your photo…')
          : (words.isEmpty ? 'Analyzing…' : 'Estimating “$words”…');
      return Row(children: [
        if (job.photo != null) ...[
          SizedBox.square(
            dimension: S.x16,
            child: ClipRRect(
              borderRadius: R.rMd,
              child: Image.memory(job.photo!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (context, error, stack) =>
                      const ColoredBox(color: HM.card)),
            ),
          ),
          const SizedBox(width: S.x2),
        ],
        Expanded(
          child: FoodAnalyzingPill(
              expand: true,
              side: bigText(c) ? S.x16 * 2.5 : S.x16,
              label: label,
              sub: 'Keeps going if you leave'),
        ),
      ]);
    }

    return _card(
      onTap: job.state == FoodJobState.ready ? onTap : null,
      label: title,
      pad: const EdgeInsets.all(S.x3),
      Row(children: [
          _Tile(
            bytes: job.photo,
            icon: job.state == FoodJobState.failed
                ? LucideIcons.circleAlert
                : foodGlyph(title),
          ),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.body.copyWith(
                        color: p.ink, fontWeight: FontWeight.w700)),
                const SizedBox(height: S.half),
                Text(sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F.cap.copyWith(color: p.ink3)),
              ],
            ),
          ),
          const SizedBox(width: S.x2),
          trailing,
        ]),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder(this.color);
  final Color color;

  @override
  void paint(Canvas cv, Size s) {
    final rr = RRect.fromRectAndRadius(
        Offset.zero & s, const Radius.circular(R.xl));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addRRect(rr);
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        cv.drawPath(m.extractPath(d, math.min(d + 6, m.length)), paint);
        d += 11;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder o) => o.color != color;
}

/// The log of a day with nothing in it.
class LogEmptyCard extends StatelessWidget {
  const LogEmptyCard(
      {super.key, this.message = 'Tap + to log your first meal', this.art});
  final String message;

  /// A picture in place of the plate glyph (a clay illustration). It is
  /// shown at 96 pt high; null keeps the glyph.
  final Widget? art;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return CustomPaint(
      painter: _DashedBorder(p.ink.withValues(alpha: .22)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
            horizontal: S.x4, vertical: S.x6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (art != null)
            SizedBox(height: S.x16 + S.x8, child: art)
          else
            Container(
              width: S.x10,
              height: S.x10,
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: p.ink.withValues(alpha: .08)),
              child: Icon(LucideIcons.utensils, size: I.md, color: p.ink3),
            ),
          const SizedBox(height: S.x3),
          Text(message,
              textAlign: TextAlign.center,
              style: F.cap.copyWith(color: p.ink2)),
        ]),
      ),
    );
  }
}

/// A neutral card with a line and a chevron: "Set your targets", "Trends".
class NutritionLinkCard extends StatelessWidget {
  const NutritionLinkCard({
    super.key,
    required this.icon,
    required this.title,
    this.sub = '',
    this.onTap,
    this.bars,
  });
  final IconData icon;
  final String title, sub;
  final VoidCallback? onTap;

  /// Seven days as a small bar chart (1.0 is the day's target; null is a day
  /// with nothing logged): the door to Trends carries this week's shape.
  final List<double?>? bars;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return _card(
      onTap: onTap,
      label: title,
      Row(children: [
        Icon(icon, size: I.md, color: p.ink2),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.cap.copyWith(
                      color: p.ink, fontWeight: FontWeight.w700)),
              if (sub.isNotEmpty)
                Text(sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F.over.copyWith(
                        color: p.ink3,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w500)),
            ],
          ),
        ),
        if (bars != null) ...[
          const SizedBox(width: S.x3),
          _MiniBars(bars!),
        ],
        const SizedBox(width: S.x2),
        Icon(LucideIcons.chevronRight, size: I.md, color: p.ink3),
      ]),
    );
  }
}

/// Seven thin bars on a baseline, the day's calories against its target.
class _MiniBars extends StatelessWidget {
  const _MiniBars(this.v);
  final List<double?> v;

  static const _h = S.x8;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return SizedBox(
      height: _h,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < v.length; i++) ...[
            if (i > 0) const SizedBox(width: S.half * 3),
            Container(
              width: S.x1 + S.half,
              height: v[i] == null
                  ? S.x1 - S.half
                  : (_h * v[i]!.clamp(.12, 1.0)).toDouble(),
              decoration: BoxDecoration(
                color: v[i] == null
                    ? NC.track
                    : (v[i]! > 1 ? C.poor : p.ink2),
                borderRadius: R.rPill,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The floating + at the foot of the day page.
class NutritionAddButton extends StatelessWidget {
  const NutritionAddButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Add food',
      child: Container(
        width: S.x12 + S.x2,
        height: S.x12 + S.x2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: p.ink,
          boxShadow: p.el(2),
        ),
        child: Icon(LucideIcons.plus, size: I.lg, color: p.bg),
      ),
    );
  }
}
