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

import '../../data/doc_files.dart';
import '../../ai/food_ai.dart' show FoodEstimate;
import '../../ai/food_jobs.dart';
import '../../data/nutrition_store.dart';
import '../ui2.dart';
import 'food_parts.dart' show FoodAnalyzingPill, foodGlyph, foodLetter;

// ══════════════════ the ground ══════════════════

/// A card's ground: the app's dark card gradient ([NU.card]). Every card in
/// the nutrition pages stands on this.
const BoxDecoration kNutriCard = NU.card;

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
  const _Count(this.value, this.style);
  final double? value;
  final TextStyle style;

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
          Text(nutriInt(x), maxLines: 1, style: style),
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

/// The week as seven day rings, each filled by what was eaten of the target;
/// the open day stands on a lighter column. Swipe it to move a week; tap a day
/// to open it. Today carries a dot; days to come have no ring and do not open.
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
    final f = d.fraction;
    final ink = d.future ? NU.ink3 : (selected ? p.ink : NU.ink2);
    return Pressable(
      onTap: onTap,
      semanticLabel: '${d.letter} ${d.number}${d.today ? ', today' : ''}'
          '${f == null ? '' : ', ${(f * 100).round()}% of target'}',
      child: AnimatedContainer(
        duration: motion(c, Motion.base),
        margin: const EdgeInsets.symmetric(horizontal: S.half),
        padding: const EdgeInsets.symmetric(vertical: S.x2),
        decoration: BoxDecoration(
            borderRadius: NU.pillR,
            color: selected ? NU.pillFill : const Color(0x00000000)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(d.letter,
                maxLines: 1,
                style: (selected ? NU.dayNameOn : NU.dayName)
                    .copyWith(color: ink)),
          ),
          const SizedBox(height: S.x2),
          // The day as a ring, filled by what was eaten of the target. Past
          // the target it is full and amber.
          SizedBox.square(
            dimension: NU.dayRing,
            child: CustomPaint(
              painter: d.future
                  ? null
                  : Ring((f ?? 0).clamp(0, 1).toDouble(),
                      f != null && f > 1.05 ? C.amber : p.ink, NC.track,
                      stroke: NU.dayStroke, solid: true, softEnds: true),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(S.x1 + S.half),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('${d.number}',
                        maxLines: 1,
                        style: NU.dayNum.copyWith(
                            color: d.future ? NU.ink3 : p.ink)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: S.x1 + S.half),
          // Today's dot.
          Container(
            width: S.x1,
            height: S.x1,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: d.today ? p.ink : const Color(0x00000000),
            ),
          ),
        ]),
      ),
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

/// The page's hero. One card with the calories: what is left, large, beside a
/// ring split by where the eaten calories came from, and eaten, target and
/// burned along its foot. Under it a card per macro, each with its own ring.
/// Tapping any of them opens the targets.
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

  /// Open the targets page.
  final VoidCallback? onEdit;

  /// Protein, carbs, fat (three), and fibre, sugar, sodium under "More".
  final List<MacroCell> macros, more;

  @override
  State<CalorieCard> createState() => _CalorieCardState();
}

class _CalorieCardState extends State<CalorieCard> {
  bool _more = false;

  /// kcal per gram, by the macro's position: protein, carbs, fat.
  static const _kcalPerGram = [4.0, 4.0, 9.0];

  /// The ring's arcs: the share of the target eaten, split by macro calories.
  /// With no macro reported it is one plain arc.
  List<(double, Color)> _arcs(P p) {
    final t = widget.target, e = widget.eaten;
    if (t == null || t <= 0 || e == null || e <= 0) return const [];
    final whole = (e / t).clamp(0.0, 1.0);
    final ms = widget.macros.take(3).toList();
    final kcal = [
      for (var i = 0; i < ms.length; i++) (ms[i].eaten ?? 0) * _kcalPerGram[i],
    ];
    final sum = kcal.fold<double>(0, (a, b) => a + b);
    if (sum <= 0) return [(whole, p.ink)];
    return [
      for (var i = 0; i < ms.length; i++)
        if (kcal[i] > 0) (whole * kcal[i] / sum, ms[i].color),
    ];
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = widget.target;
    final e = widget.eaten;
    final big = bigText(c);
    final has = t != null && t > 0;
    final known = has && e != null;
    final over = known && e > t;
    final label = !has
        ? 'Calories eaten'
        : e == null
            ? 'No calories logged'
            : over
                ? 'Calories over'
                : 'Calories left';
    final value = !has ? e : (e == null ? null : (t - e).abs());

    final figure = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.toUpperCase(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: nutriKicker().copyWith(color: p.ink2)),
        const SizedBox(height: S.x1),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: _Count(value, NU.big.copyWith(color: p.ink)),
        ),
        const SizedBox(height: S.x1),
        Text(
            !has
                ? 'No target set'
                : known
                    ? '${(e / t * 100).round()}% of ${nutriInt(t)} kcal'
                    : 'Target ${nutriInt(t)} kcal',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: NU.macroSub.copyWith(color: p.ink3)),
      ],
    );

    final ring = SizedBox.square(
      dimension: NU.ring,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: motion(c, Motion.roll),
        curve: _settle,
        builder: (c, v, child) => CustomPaint(
            painter: _SplitRing(_arcs(p), NC.track, v.clamp(0, 1).toDouble()),
            child: child),
        child: Center(
          child: Icon(LucideIcons.flame, size: I.lg, color: p.ink),
        ),
      ),
    );

    Widget stat(String name, double? v) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NU.macroSub.copyWith(color: p.ink3)),
            const SizedBox(height: S.half),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: _Count(v, NU.stat.copyWith(color: p.ink)),
            ),
          ],
        );
    final stats = [
      stat('Eaten', e),
      if (has) stat('Target', t),
      if (widget.burned != null) stat('Burned', widget.burned),
    ];

    final hero = _card(
      onTap: widget.onEdit,
      label: 'Nutrition targets',
      pad: const EdgeInsets.all(NU.pad),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (big) ...[
          figure,
          const SizedBox(height: S.x3),
          Align(alignment: Alignment.centerLeft, child: ring),
        ] else
          Row(children: [
            Expanded(child: figure),
            const SizedBox(width: S.x4),
            ring,
          ]),
        if (stats.length > 1) ...[
          const SizedBox(height: S.x4),
          const Divider(color: NU.line, height: S.hair, thickness: S.hair),
          const SizedBox(height: S.x3),
          if (big)
            for (final w in stats)
              Padding(
                  padding: const EdgeInsets.only(bottom: S.x2), child: w)
          else
            Row(children: [for (final w in stats) Expanded(child: w)]),
        ],
      ]),
    );

    Widget cards(List<MacroCell> cells) => big
        ? _card(
            Column(children: [for (final m in cells) _MacroRow(m)]),
            pad: const EdgeInsets.symmetric(horizontal: NU.pad),
          )
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cells.length; i++) ...[
                  if (i > 0) const SizedBox(width: S.x2),
                  Expanded(child: _MacroCard(cells[i], onTap: widget.onEdit)),
                ],
              ],
            ),
          );

    final macros = widget.macros.take(3).toList();
    final more = widget.more.take(3).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      hero,
      if (macros.isNotEmpty) ...[
        const SizedBox(height: S.x2),
        cards(macros),
      ],
      AnimatedSize(
        duration: motion(c, Motion.base),
        curve: Ease.standard,
        alignment: Alignment.topCenter,
        child: _more && more.isNotEmpty
            ? Padding(
                padding: const EdgeInsets.only(top: S.x2), child: cards(more))
            : const SizedBox(width: double.infinity),
      ),
      if (more.isNotEmpty)
        Pressable(
          onTap: () => setState(() => _more = !_more),
          semanticLabel: _more ? 'Hide more nutrients' : 'More nutrients',
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: S.tap),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                child: Text(_more ? 'Fewer nutrients' : 'Fibre, sugar, sodium',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NU.macroSub.copyWith(color: p.ink2)),
              ),
              const SizedBox(width: S.x1),
              AnimatedRotation(
                turns: _more ? .5 : 0,
                duration: motion(c, Motion.base),
                child:
                    Icon(LucideIcons.chevronDown, size: I.sm, color: p.ink3),
              ),
            ]),
          ),
        ),
    ]);
  }
}

/// The calorie ring: the track, then one arc per macro, end to end with a
/// small gap, square ends with soft corners. [t] draws it in.
class _SplitRing extends CustomPainter {
  _SplitRing(this.arcs, this.track, this.t);
  final List<(double, Color)> arcs;
  final Color track;
  final double t;

  @override
  void paint(Canvas cv, Size s) {
    const stroke = NU.ringStroke;
    final c = s.center(Offset.zero);
    final r = s.shortestSide / 2 - stroke / 2;
    cv.drawCircle(
        c,
        r,
        Paint()
          ..color = track
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke);
    const gap = .035;
    var at = -math.pi / 2;
    for (final (f, color) in arcs) {
      final sweep = f * math.pi * 2 * t;
      final draw = arcs.length > 1 ? sweep - gap : sweep;
      if (draw > 0) _arc(cv, c, r, stroke, at, draw, color);
      at += sweep;
    }
  }

  /// A thick arc whose ends are square with rounded corners.
  static void _arc(Canvas cv, Offset c, double r, double w, double from,
      double sweep, Color color) {
    if (sweep >= math.pi * 2 - .001) {
      cv.drawCircle(
          c,
          r,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = w);
      return;
    }
    // A round-joined outline drawn [k] inside the arc rounds its corners by k.
    final k = math.min(w * .22, sweep * r / 4);
    final ro = r + w / 2 - k, ri = r - w / 2 + k;
    final a = from + k / r, d = math.max(.001, sweep - 2 * k / r);
    final path = Path()
      ..addArc(Rect.fromCircle(center: c, radius: ro), a, d)
      ..arcTo(Rect.fromCircle(center: c, radius: ri), a + d, -d, false)
      ..close();
    cv.drawPath(path, Paint()..color = color);
    cv.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = k * 2);
  }

  @override
  bool shouldRepaint(_SplitRing o) =>
      o.t != t || o.track != track || o.arcs.toString() != arcs.toString();
}

/// "84g left", "12g over", "No target".
String _macroFoot(MacroCell cell) {
  final t = cell.target, e = cell.eaten;
  if (t == null || t <= 0) return 'No target';
  if (e == null) return 'Not reported';
  return e > t
      ? '${nutriInt(e - t)}${cell.unit} over'
      : '${nutriInt(t - e)}${cell.unit} left';
}

/// One macro: its grams over the target, the name, and a ring round its glyph.
class _MacroCard extends StatelessWidget {
  const _MacroCard(this.cell, {this.onTap});
  final MacroCell cell;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = cell.target, e = cell.eaten;
    return _card(
      onTap: onTap,
      label: '${cell.label}, ${_macroFoot(cell)}',
      pad: const EdgeInsets.all(S.x3),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(cell.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NU.macroSub.copyWith(color: p.ink2)),
        const SizedBox(height: S.half),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: nutriInt(e),
                  style: NU.macroNum.copyWith(color: p.ink)),
              TextSpan(
                  text: t == null
                      ? (e == null ? '' : ' ${cell.unit}')
                      : ' /${nutriInt(t)}${cell.unit}',
                  style: NU.macroOf.copyWith(color: p.ink3)),
            ]),
            maxLines: 1,
          ),
        ),
        const SizedBox(height: S.x3),
        Center(
          child: SizedBox.square(
            dimension: NU.macroRing,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: cell.fraction),
              duration: motion(c, Motion.hero),
              curve: Ease.standard,
              builder: (c, v, child) => CustomPaint(
                  painter: Ring(v, cell.color, NC.track,
                      stroke: NU.macroStroke, solid: true, softEnds: true),
                  child: child),
              child: Center(
                  child: Icon(cell.icon, size: I.md, color: cell.color)),
            ),
          ),
        ),
        const SizedBox(height: S.x3),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(_macroFoot(cell),
                maxLines: 1, style: NU.macroSub.copyWith(color: p.ink3)),
          ),
        ),
      ]),
    );
  }
}

/// One macro as a row (large text): its glyph in a soft round, the name and what
/// is left under it, the grams over the target at the end, and a thin bar.
class _MacroRow extends StatelessWidget {
  const _MacroRow(this.cell);
  final MacroCell cell;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = cell.target, e = cell.eaten;
    final foot = _macroFoot(cell);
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
            ? Image.file(File(resolveDocFile(path, folder: 'food_photos')),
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

/// One meal of the day: its name and calories with a + that logs into it, then
/// what was eaten. A meal with nothing in it is one line, and offers
/// yesterday's again when there was one.
class MealCard extends StatelessWidget {
  const MealCard(
    this.meal,
    this.items, {
    super.key,
    this.onAdd,
    this.before = const [],
    this.onAgain,
    this.onTap,
    this.onLongPress,
    this.onRemove,
    this.fresh,
  });
  final String meal;
  final List<LogItem> items;

  /// Log something into this meal.
  final VoidCallback? onAdd;

  /// The same meal the day before, offered while this one is empty.
  final List<LogItem> before;
  final VoidCallback? onAgain;
  final ValueChanged<LogItem>? onTap, onLongPress, onRemove;

  /// Rows just logged: they slide in with a light on them.
  final bool Function(LogItem)? fresh;

  static double? _kcal(List<LogItem> items) => NutrientTally.of(
      [for (final i in items) ...i.entries], (e) => e.kcal).value;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final kcal = _kcal(items);
    final name = mealName(meal);
    final again = items.isEmpty && before.isNotEmpty && onAgain != null;
    final againKcal = _kcal(before);
    const line = Divider(color: NU.line, height: S.hair, thickness: S.hair);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: NU.pad),
      decoration: NU.card,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Pressable(
          onTap: onAdd,
          semanticLabel: 'Add to ${name.toLowerCase()}',
          pressScale: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Row(children: [
              Icon(mealIcon(meal), size: I.md, color: p.ink2),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NU.rowName.copyWith(color: p.ink)),
                    // One food's calories are on its own row already.
                    if (items.length > 1 && kcal != null)
                      Text('${nutriInt(kcal)} kcal',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NU.macroSub.copyWith(color: p.ink3)),
                  ],
                ),
              ),
              if (onAdd != null) ...[
                const SizedBox(width: S.x3),
                Container(
                  width: S.x8 - S.half,
                  height: S.x8 - S.half,
                  decoration: const BoxDecoration(
                      color: NU.heroPillFill, shape: BoxShape.circle),
                  child: Icon(LucideIcons.plus, size: I.sm, color: p.ink),
                ),
              ],
            ]),
          ),
        ),
        if (again) ...[
          line,
          Pressable(
            onTap: onAgain,
            semanticLabel: 'Log the ${name.toLowerCase()} from the day before again',
            pressScale: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x3),
              child: Row(children: [
                Icon(LucideIcons.repeat, size: I.md, color: p.ink3),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Same as the day before',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NU.legend.copyWith(color: p.ink)),
                      const SizedBox(height: S.half),
                      Text(
                          [
                            if (againKcal != null) '${nutriInt(againKcal)} kcal',
                            before.map((i) => i.title).join(', '),
                          ].join(' · '),
                          maxLines: bigText(c) ? 3 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: NU.rowSub.copyWith(color: p.ink3)),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        ],
        for (var i = 0; i < items.length; i++) ...[
          line,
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
    final k = item.kcal.value;
    final noFigures = k == null &&
        item.protein.value == null &&
        item.carbs.value == null &&
        item.fat.value == null;
    final name = Text(item.title,
        maxLines: bigText(c) ? 3 : 2,
        overflow: TextOverflow.ellipsis,
        style: NU.rowName.copyWith(color: p.ink));
    // One line under the name: the time, then the macros that were reported,
    // each letter in its colour. A food with no figures says what to do.
    final macros = [
      for (final (l, tone, t) in [
        ('P', NC.protein, item.protein),
        ('C', NC.carbs, item.carbs),
        ('F', NC.fat, item.fat),
      ])
        if (t.value != null) (l, tone, t.value),
    ];
    final sub = Text.rich(
        TextSpan(children: [
          if (time.isNotEmpty)
            TextSpan(
                text: noFigures || macros.isNotEmpty ? '$time  ·  ' : time),
          if (noFigures) const TextSpan(text: 'Tap to add numbers'),
          for (var i = 0; i < macros.length; i++) ...[
            foodLetter(c, macros[i].$1, macros[i].$2),
            TextSpan(
                text: ' ${nutriInt(macros[i].$3)}'
                    '${i < macros.length - 1 ? '  ' : ''}'),
          ],
        ]),
        maxLines: bigText(c) ? 3 : 1,
        overflow: TextOverflow.ellipsis,
        style: NU.rowSub.copyWith(color: p.ink3));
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

/// A neutral card with a line and a chevron: "Set your targets".
class NutritionLinkCard extends StatelessWidget {
  const NutritionLinkCard({
    super.key,
    required this.icon,
    required this.title,
    this.sub = '',
    this.onTap,
  });
  final IconData icon;
  final String title, sub;
  final VoidCallback? onTap;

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
        const SizedBox(width: S.x2),
        Icon(LucideIcons.chevronRight, size: I.md, color: p.ink3),
      ]),
    );
  }
}

/// The week's calories as seven columns under the target's line: the door to
/// Trends.
class NutritionWeekCard extends StatelessWidget {
  const NutritionWeekCard(
      {super.key,
      required this.days,
      required this.kcal,
      this.target,
      this.onTap});
  final List<WeekStripDay> days;

  /// Calories by day label; a day with none logged is absent.
  final Map<String, double> kcal;
  final double? target;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = target;
    final logged = [for (final d in days) ?kcal[d.day]];
    final top = [...logged, if (t != null && t > 0) t]
        .fold<double>(0, (a, b) => b > a ? b : a);
    return _card(
      onTap: onTap,
      label: 'Nutrition trends',
      pad: const EdgeInsets.all(NU.pad),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('TRENDS', style: nutriKicker())),
          Icon(LucideIcons.chevronRight, size: I.md, color: p.ink3),
        ]),
        Text(
            logged.isEmpty
                ? 'Nothing logged this week'
                : '${logged.length} ${logged.length == 1 ? 'day' : 'days'} '
                    'logged this week',
            style: NU.macroSub.copyWith(color: p.ink3)),
        const SizedBox(height: S.x4),
        SizedBox(
          height: NU.week,
          child: CustomPaint(
            size: Size.infinite,
            painter: _WeekBars([for (final d in days) kcal[d.day]], t, top,
                p.ink, NC.track),
          ),
        ),
        const SizedBox(height: S.x2),
        Row(children: [
          for (final d in days)
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(d.letter,
                    style: NU.dayName.copyWith(color: d.today ? p.ink : p.ink3)),
              ),
            ),
        ]),
      ]),
    );
  }
}

class _WeekBars extends CustomPainter {
  _WeekBars(this.v, this.target, this.top, this.ink, this.track);
  final List<double?> v;
  final double? target;
  final double top;
  final Color ink, track;

  @override
  void paint(Canvas cv, Size s) {
    final slot = s.width / v.length;
    const w = S.x5;
    RRect bar(int i, double h) => RRect.fromRectAndRadius(
        Rect.fromLTWH(i * slot + (slot - w) / 2, s.height - h, w, h),
        const Radius.circular(R.sm / 3));
    final t = target;
    for (var i = 0; i < v.length; i++) {
      final x = v[i];
      if (x == null || top <= 0) {
        cv.drawRRect(bar(i, S.x1), Paint()..color = track);
        continue;
      }
      final over = t != null && t > 0 && x > t * 1.05;
      cv.drawRRect(bar(i, math.max(S.x1, x / top * s.height)),
          Paint()..color = over ? C.amber : ink.withValues(alpha: .85));
    }
    if (t == null || t <= 0 || top <= 0) return;
    final y = s.height - t / top * s.height;
    final dash = Paint()
      ..color = ink.withValues(alpha: .45)
      ..strokeWidth = 1;
    for (var x = 0.0; x < s.width; x += S.x2) {
      cv.drawLine(Offset(x, y), Offset(x + S.x1, y), dash);
    }
  }

  @override
  bool shouldRepaint(_WeekBars o) => true;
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
