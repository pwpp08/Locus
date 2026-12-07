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
  const _Count(this.value, this.style, {this.prefix = '', this.suffix = ''});
  final double? value;
  final TextStyle style;
  final String prefix, suffix;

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
          Text('$prefix${nutriInt(x)}$suffix', maxLines: 1, style: style),
    );
  }
}

// ══════════════════ week strip ══════════════════

/// One day of the strip. [fraction] is eaten over target (null: nothing
/// logged, or no target), drawn as a ring round the date.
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

/// The week as seven rings. Swipe it to move a week; tap a day to open it.
/// Today carries a dot; days to come are dimmed and do not open.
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

  static const _disc = S.x8 + S.x2;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final dim = p.ink3.withValues(alpha: .5);
    final f = d.fraction?.clamp(0, 1).toDouble();
    return Pressable(
      onTap: onTap,
      semanticLabel: '${d.letter} ${d.number}${d.today ? ', today' : ''}',
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(d.letter,
            maxLines: 1,
            style: F.over.copyWith(
                color: d.future ? dim : (d.today || selected ? p.ink : p.ink3))),
        const SizedBox(height: S.x1),
        SizedBox.square(
          dimension: _disc,
          child: Stack(alignment: Alignment.center, children: [
            AnimatedContainer(
              duration: motion(c, Motion.base),
              width: _disc - S.x2,
              height: _disc - S.x2,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? p.ink.withValues(alpha: .16)
                      : const Color(0x00000000)),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: f ?? 0),
              duration: motion(c, Motion.roll),
              curve: _settle,
              builder: (c, v, _) => CustomPaint(
                size: const Size.square(_disc),
                painter: Ring(v, p.ink,
                    f == null ? const Color(0x00000000) : NC.track,
                    stroke: 3, solid: true, softEnds: true),
              ),
            ),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('${d.number}',
                    maxLines: 1,
                    style: F.nSmall.copyWith(
                        color: d.future ? dim : p.ink,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600))),
          ]),
        ),
        const SizedBox(height: S.x1),
        Container(
          width: S.x1,
          height: S.x1,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: d.today ? p.ink : const Color(0x00000000)),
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

/// Four fractions eased together, so the dial's arcs sweep as one.
class _Fracs extends Tween<List<double>> {
  _Fracs({super.begin, super.end});

  @override
  List<double> lerp(double t) {
    final a = begin!, b = end!;
    return [for (var i = 0; i < b.length; i++) a[i] + (b[i] - a[i]) * t];
  }
}

/// The dial: calories as the outer ring, then protein, carbs and fat as three
/// thin rings inside it. Drawn with the Home dials' [Ring].
class _DialPainter extends CustomPainter {
  _DialPainter(this.fracs, this.colors);
  final List<double> fracs;
  final List<Color> colors;

  static const outer = 10.0;
  static const thin = 4.0;
  static const first = outer + S.x1;
  static const pitch = thin + S.x1 - S.hair;

  /// How far in from the dial's edge the innermost ring ends.
  static const reach = first + 2 * pitch + thin;

  @override
  void paint(Canvas cv, Size s) {
    void ring(double inset, double stroke, double v, Color color) {
      final d = s.shortestSide - 2 * inset;
      if (d <= 0) return;
      cv.save();
      cv.translate(inset, inset);
      Ring(v, color, NC.track, stroke: stroke, solid: true, softEnds: true)
          .paint(cv, Size.square(d));
      cv.restore();
    }

    ring(0, outer, fracs[0], colors[0]);
    for (var i = 1; i < 4; i++) {
      ring(first + (i - 1) * pitch, thin, fracs[i], colors[i]);
    }
    // The second lap: what was eaten past the target, over the full ring.
    if (fracs.length > 4 && fracs[4] > 0) {
      final d = s.shortestSide;
      Ring(fracs[4], C.poor, Colors.transparent,
              stroke: outer, solid: true, softEnds: true)
          .paint(cv, Size.square(d));
    }
  }

  @override
  bool shouldRepaint(_DialPainter o) {
    for (var i = 0; i < fracs.length; i++) {
      if (o.fracs[i] != fracs[i]) return true;
      if (i < 4 && o.colors[i] != colors[i]) return true;
    }
    return false;
  }
}

class _MacroRow extends StatelessWidget {
  const _MacroRow(this.cell);
  final MacroCell cell;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = cell.target;
    final dot = Container(
      width: S.x2,
      height: S.x2,
      decoration: BoxDecoration(shape: BoxShape.circle, color: cell.color),
    );
    final label = Text(cell.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: F.cap.copyWith(color: p.ink2));
    final value = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        _Count(cell.eaten, F.nSmall.copyWith(color: p.ink)),
        Text(t == null ? ' ${cell.unit}' : ' / ${nutriInt(t)} ${cell.unit}',
            maxLines: 1, style: F.nTiny.copyWith(color: p.ink3)),
      ],
    );
    // At large text the name takes a line and the figures the next.
    if (bigText(c)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x1),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [dot, const SizedBox(width: S.x2), Expanded(child: label)]),
          const SizedBox(height: S.x1),
          Align(alignment: Alignment.centerRight, child: value),
        ]),
      );
    }
    return SizedBox(
      height: S.x6 + S.x1,
      child: Row(children: [
        dot,
        const SizedBox(width: S.x2),
        Expanded(child: label),
        const SizedBox(width: S.x2),
        Flexible(
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: value),
        ),
      ]),
    );
  }
}

/// A macro row with a thin bar under it: the second page of nutrients.
class _MoreRow extends StatelessWidget {
  const _MoreRow(this.cell);
  final MacroCell cell;

  @override
  Widget build(BuildContext c) {
    final f = cell.fraction;
    return Column(children: [
      _MacroRow(cell),
      if (cell.target != null)
        ClipRRect(
          borderRadius: R.rPill,
          child: SizedBox(
            height: S.half + S.hair,
            width: double.infinity,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: f),
              duration: motion(c, Motion.hero),
              curve: Ease.standard,
              builder: (c, v, _) => ColoredBox(
                color: NC.track,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: v,
                    child: ColoredBox(color: cell.color, child: const SizedBox.expand()),
                  ),
                ),
              ),
            ),
          ),
        ),
      const SizedBox(height: S.x1),
    ]);
  }
}

/// The page's hero: a dial with the day's calories and, inside it, three thin
/// rings for protein, carbs and fat; beside it the three in grams, what the
/// strap burned, and a fold-out for fibre, sugar and sodium. Tapping the dial
/// swaps eaten and left. Over target the ring stays full and the figure reads
/// "+N over": no alarm, just the number.
class CalorieCard extends StatefulWidget {
  const CalorieCard({
    super.key,
    required this.eaten,
    this.target,
    this.burned,
    this.showLeft = false,
    this.onToggle,
    this.macros = const [],
    this.more = const [],
  });

  /// Calories eaten; null when foods are logged but none carries calories.
  final double? eaten;

  final double? target;

  /// The strap's measured day calories.
  final double? burned;

  /// Show what is left instead of what was eaten (needs a target).
  final bool showLeft;
  final VoidCallback? onToggle;

  /// Protein, carbs, fat (three), and fibre, sugar, sodium under "More".
  final List<MacroCell> macros, more;

  @override
  State<CalorieCard> createState() => _CalorieCardState();
}

class _CalorieCardState extends State<CalorieCard> {
  bool _more = false;

  static const _dial = S.x16 * 2 + S.x8 + S.x2;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = widget.target;
    final e = widget.eaten;
    final left = widget.showLeft && t != null && e != null;
    final over = left && e > t;
    final double? big = left ? (over ? e - t : t - e) : e;
    final String caption = left
        ? (over ? 'over' : 'kcal left')
        : (t == null ? 'kcal eaten' : 'of ${nutriInt(t)} kcal');
    // Past the target the ring keeps its weight: the lap is full in ink and
    // the overshoot runs on top of it as a second, amber lap.
    final overshoot = (t != null && t > 0 && e != null && e > t)
        ? (e / t - 1).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final overLine = (!left && t != null && e != null && e > t)
        ? '${nutriInt(e - t)} over'
        : null;
    final macros = widget.macros.take(3).toList();
    final fracs = [
      (t == null || t <= 0 || e == null) ? 0.0 : (e / t).clamp(0, 1).toDouble(),
      for (var i = 0; i < 3; i++) i < macros.length ? macros[i].fraction : 0.0,
      overshoot,
    ];
    final colors = [
      p.ink,
      for (var i = 0; i < 3; i++)
        i < macros.length ? macros[i].color : NC.track,
    ];

    final dial = Pressable(
      onTap: t != null ? widget.onToggle : null,
      semanticLabel: t != null ? 'Calories: switch eaten and left' : null,
      child: SizedBox.square(
        dimension: _dial,
        child: TweenAnimationBuilder<List<double>>(
          tween: _Fracs(begin: const [0, 0, 0, 0, 0], end: fracs),
          duration: motion(c, Motion.roll),
          curve: _settle,
          builder: (c, f, _) => CustomPaint(
            painter: _DialPainter(f, colors),
            child: Padding(
              padding: EdgeInsets.all(_DialPainter.reach + S.x1),
              child: Center(
                child: AnimatedSwitcher(
                  duration: motion(c, Motion.base),
                  child: FittedBox(
                  key: ValueKey('$left$over'),
                  fit: BoxFit.scaleDown,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _Count(big, F.homeDial.copyWith(color: p.ink),
                        prefix: over ? '+' : ''),
                    const SizedBox(height: S.x1),
                    Text(caption,
                        maxLines: 1,
                        style: F.over.copyWith(
                            color: p.ink3, letterSpacing: 0)),
                    if (overLine != null)
                      Text(overLine,
                          maxLines: 1,
                          style: F.over.copyWith(
                              color: C.poor,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0)),
                  ]),
                ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final side = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in macros) _MacroRow(m),
        if (macros.isNotEmpty && widget.burned != null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: S.x1),
            child: Divider(color: DC.line, height: S.hair, thickness: S.hair),
          ),
        if (widget.burned != null)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: S.x6 + S.x1),
            child: Row(children: [
              Expanded(
                child: Text('Burned',
                    maxLines: 1, style: F.cap.copyWith(color: p.ink2)),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: _Count(widget.burned, F.nSmall.copyWith(color: p.ink),
                      suffix: ' kcal'),
                ),
              ),
            ]),
          ),
      ],
    );

    final hasSide = macros.isNotEmpty || widget.burned != null;
    final Widget top = bigText(c) || !hasSide
        ? Column(children: [
            dial,
            if (hasSide) ...[const SizedBox(height: S.x3), side],
          ])
        : Row(children: [
            dial,
            const SizedBox(width: S.x4),
            Expanded(child: side),
          ]);

    return _card(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('CALORIES', maxLines: 1, style: nutriKicker())),
          if (t != null)
            Pressable(
              onTap: widget.onToggle,
              semanticLabel: 'Calories: switch eaten and left',
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(widget.showLeft ? 'Left' : 'Eaten',
                    maxLines: 1, style: F.over.copyWith(color: p.ink3)),
                const SizedBox(width: S.x1),
                Icon(LucideIcons.repeat, size: I.sm, color: p.ink3),
              ]),
            ),
        ]),
        const SizedBox(height: S.x3),
        top,
        if (widget.more.isNotEmpty) ...[
          const SizedBox(height: S.x2),
          const Divider(color: DC.line, height: S.hair, thickness: S.hair),
          Pressable(
            onTap: () => setState(() => _more = !_more),
            semanticLabel: _more ? 'Hide more nutrients' : 'More nutrients',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: S.x8),
              child: Row(children: [
                Expanded(
                  child: Text('More nutrients',
                      maxLines: 1,
                      style: F.cap.copyWith(
                          color: p.ink2, fontWeight: FontWeight.w600)),
                ),
                AnimatedRotation(
                  turns: _more ? .5 : 0,
                  duration: motion(c, Motion.base),
                  child:
                      Icon(LucideIcons.chevronDown, size: I.sm, color: p.ink3),
                ),
              ]),
            ),
          ),
          AnimatedSize(
            duration: motion(c, Motion.base),
            curve: Ease.standard,
            alignment: Alignment.topCenter,
            child: _more
                ? Column(children: [
                    for (final m in widget.more) _MoreRow(m),
                  ])
                : const SizedBox(width: double.infinity),
          ),
        ],
      ]),
    );
  }
}

// ══════════════════ the log ══════════════════

/// "Breakfast" and its calories, flush right.
class MealHeader extends StatelessWidget {
  const MealHeader(this.meal, this.kcal, {super.key});
  final String meal;
  final NutrientTally kcal;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final v = kcal.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x1, S.x3, S.x1, S.x2),
      child: Row(children: [
        Expanded(
          child: Text(mealName(meal).toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HM.caps.copyWith(color: HM.label)),
        ),
        if (v != null)
          Text('${nutriInt(v)} kcal',
              maxLines: 1,
              style: F.num(F.cap).copyWith(color: p.ink2)),
      ]),
    );
  }
}

/// 40 pt on the left of a row: the photo in a rounded tile, or the meal's
/// glyph on a disc.
class _Thumb extends StatelessWidget {
  const _Thumb({this.path, this.bytes, required this.icon});
  final String? path;
  final Uint8List? bytes;
  final IconData icon;

  static const size = S.x10;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final disc = DecoratedBox(
      decoration:
          BoxDecoration(shape: BoxShape.circle, color: p.ink.withValues(alpha: .08)),
      child: Center(child: Icon(icon, size: I.md, color: p.ink2)),
    );
    Widget? image;
    final b = bytes;
    if (b != null) {
      image = Image.memory(b,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, error, stack) => disc);
    } else if (path != null) {
      image = Image.file(File(path!),
          fit: BoxFit.cover,
          cacheWidth: 160,
          gaplessPlayback: true,
          errorBuilder: (context, error, stack) => disc);
    }
    return SizedBox.square(
      dimension: size,
      child: image == null
          ? disc
          : ClipRRect(borderRadius: R.rMd, child: image),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, this.text);
  final Color color;
  final String text;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: S.x2 - S.half,
        height: S.x2 - S.half,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
      const SizedBox(width: S.x1),
      Text(text, maxLines: 1, style: F.nTiny.copyWith(color: p.ink2)),
    ]);
  }
}

String _grams(NutrientTally t) =>
    t.value == null ? '—' : '${nutriInt(t.value)}g';

/// One logged meal or food, as a compact row: a 40 pt picture, the name and
/// its time on the first line, calories and P / C / F dots on the second.
class EntryCard extends StatelessWidget {
  const EntryCard(this.item, {super.key, this.onTap, this.onLongPress});
  final LogItem item;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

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
    // A figure nobody reported is left out, not drawn as a dash; a food with
    // no figures at all says what to do.
    final k = item.kcal;
    final kcal = k.value == null
        ? null
        : Text('${nutriInt(k.value)} kcal',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: F.nSmall.copyWith(color: p.ink));
    final dots = [
      if (item.protein.value != null)
        _Dot(NC.protein, _grams(item.protein)),
      if (item.carbs.value != null) _Dot(NC.carbs, _grams(item.carbs)),
      if (item.fat.value != null) _Dot(NC.fat, _grams(item.fat)),
    ];
    final bare = kcal == null && dots.isEmpty;
    return _card(
      onTap: onTap,
      onLongPress: onLongPress,
      label: item.title,
      pad: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
      Row(children: [
        _Thumb(
            path: item.photoPath,
            icon: foodGlyph(item.title, meal: item.meal)),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                Expanded(
                  child: Text(item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.body.copyWith(
                          color: p.ink, fontWeight: FontWeight.w700)),
                ),
                if (time.isNotEmpty) ...[
                  const SizedBox(width: S.x2),
                  Text(time,
                      maxLines: 1,
                      style: F.num(F.over)
                          .copyWith(color: p.ink3, letterSpacing: 0)),
                ],
              ]),
              const SizedBox(height: S.x1),
              if (bare)
                Text('Tap to add numbers',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.cap.copyWith(color: p.ink3))
              else if (bigText(c))
                Wrap(spacing: S.x3, runSpacing: S.x1,
                    children: [?kcal, ...dots])
              else
                Row(children: [
                  Expanded(child: kcal ?? const SizedBox.shrink()),
                  for (var i = 0; i < dots.length; i++) ...[
                    if (i > 0) const SizedBox(width: S.x3),
                    dots[i],
                  ],
                ]),
            ],
          ),
        ),
      ]),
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
          _Thumb(
            bytes: job.photo,
            icon: job.state == FoodJobState.failed
                ? LucideIcons.circleAlert
                : LucideIcons.sparkles,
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
