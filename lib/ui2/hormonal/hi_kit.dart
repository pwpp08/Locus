// The pieces the hormonal-insights, pregnancy and lab screens are drawn from,
// measured off the reference screens (480 px = 393 pt, 1 pt = 1.22 px): the
// washed page, the section label with its rule, the option rows (an icon and
// tracked capitals; filled lavender when chosen), the check rows, the
// outlined and white buttons, the centred confirm card, the segmented
// switch, the month of circled days and the soft gradient art that stands
// where the reference has a photograph.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../../data/hormonal_store.dart';
import '../../hormonal/cycle_model.dart' show CyclePhase;
import '../../state/app_state.dart';
import '../screens/strength_flow_parts.dart';
import '../ui2.dart';

export '../screens/strength_flow_parts.dart'
    show SwBar, SwBarButton, SwLead, SwCheckPage;

/// Bumped whenever the hormonal settings, a cycle log, a pregnancy or a lab
/// test changes, so the Health tab's cards redraw.
final hormonalRevision = ValueNotifier<int>(0);

void bumpHormonal() => hormonalRevision.value++;

/// Saves [s] and keeps the profile flags the cycle maths reads in step:
/// `track_cycle` while cycle tracking is on, and `repro_state` 'cycling' for
/// a natural cycle, 'hormonal' under hormonal contraception, 'none' while
/// pregnant or postpartum.
Future<void> applyHormonal(BuildContext c, HormonalSettings s) async {
  HormonalPrefs.save(s);
  bumpHormonal();
  try {
    final app = c.read<AppState>();
    final cycling = s.on && s.mode == 'menstruating';
    await app.updateProfile({
      'track_cycle': cycling,
      'repro_state': !s.on
          ? null
          : s.pregnant
              ? 'none'
              : contraceptionHormonal(s.contraception)
                  ? 'hormonal'
                  : 'cycling',
    });
    await app.setCycleTrackingEnabled(s.on);
  } catch (_) {}
}

/// A page on the slate ground with a colour washed in at the top: the bar,
/// [body] and, pinned under it, [foot].
class HiPage extends StatelessWidget {
  final String title;
  final SwLead lead;
  final VoidCallback? onLead;
  final Widget? trailing;
  final Widget body;
  final Widget? foot;

  /// The colour at the top of the page; slate when null.
  final Color? wash;

  /// The text under the title (STEP 1 OF 5).
  final String? step;

  /// The foot's side margin.
  final double footSide;

  /// Room under the foot, above the home bar: none when the foot ends in a
  /// link, whose tap target already leaves it.
  final double footGap;

  const HiPage({
    super.key,
    required this.title,
    required this.body,
    this.lead = SwLead.back,
    this.onLead,
    this.trailing,
    this.foot,
    this.wash,
    this.step,
    this.footSide = S.x4,
    this.footGap = S.x4,
  });

  @override
  Widget build(BuildContext c) {
    return Material(
      color: HI.floor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: wash == null ? HI.page : [wash!, HI.page[1], HI.page[2]],
            stops: wash == null ? HI.pageStops : const [0, .4, 1],
          ),
        ),
        child: Column(children: [
          Stack(children: [
            SwBar(title, lead: lead, onLead: onLead, trailing: trailing),
            if (step != null && step!.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: S.x1,
                child: Text(step!.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: HI.sec.copyWith(
                        color: HI.label, fontWeight: FontWeight.w600)),
              ),
          ]),
          Expanded(child: body),
          if (foot != null)
            Padding(
              padding: EdgeInsets.only(bottom: footGap),
              child: SwFoot(side: footSide, child: foot!),
            ),
          if (foot == null) SizedBox(height: MediaQuery.paddingOf(c).bottom),
        ]),
      ),
    );
  }
}

/// A section's label in small tracked capitals with a rule running on to the
/// page's edge.
class HiSection extends StatelessWidget {
  final String label;
  final Widget? trailing;
  const HiSection(this.label, {super.key, this.trailing});

  @override
  Widget build(BuildContext c) => Row(children: [
        Text(label.toUpperCase(), style: HI.sec.copyWith(color: HI.label)),
        const SizedBox(width: S.x3),
        const Expanded(child: Divider(height: S.hair, color: HI.rule)),
        if (trailing != null) ...[const SizedBox(width: S.x3), trailing!],
      ]);
}

/// One choice: an optional glyph and its label in tracked capitals (or a
/// title and a line under it). Chosen, it fills lavender.
class HiOption extends StatelessWidget {
  final String label;
  final String? sub;
  final Widget? lead;
  final bool selected;
  final VoidCallback? onTap;

  /// Sentence-case label (a symptom, a flow) instead of tracked capitals.
  final bool plain;

  /// The flow look: a coral rim over a dark brown fill when chosen.
  final bool coral;

  /// A chevron at the right (a settings row).
  final bool chevron;

  /// The chosen row in grey rather than lavender, as on the lab pages.
  final bool neutral;

  const HiOption(
    this.label, {
    super.key,
    this.sub,
    this.lead,
    this.selected = false,
    this.onTap,
    this.plain = false,
    this.coral = false,
    this.chevron = false,
    this.neutral = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final lav = selected && !coral && !neutral;
    final ink = lav ? HI.onLavender : p.ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: BoxConstraints(
            minHeight: sub != null ? 62 : (lead != null ? 56 : 47)),
        padding: EdgeInsets.fromLTRB(
            S.x4,
            S.x3 + S.half,
            plain || chevron ? S.x4 : S.x16 + S.x4,
            S.x3 + S.half),
        decoration: BoxDecoration(
          color: lav
              ? HI.lavender
              : selected && coral
                  ? HI.flowFill
                  : selected && neutral
                      ? HI.art
                      : HI.row,
          borderRadius: R.rLg,
          border: selected && coral
              ? Border.all(color: HI.menstrual, width: 1.5)
              : null,
        ),
        child: Row(children: [
          if (lead != null) ...[
            SizedBox(
              width: S.x6 + S.x1,
              child: IconTheme(
                data: IconThemeData(
                    color: lav ? HI.onLavender : HI.label, size: I.lg),
                child: lead!,
              ),
            ),
            const SizedBox(width: S.x3),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(plain ? label : label.toUpperCase(),
                    style: (plain ? HI.rowText : HI.opt).copyWith(color: ink)),
                if (sub != null) ...[
                  const SizedBox(height: S.half),
                  Text(sub!,
                      style: HI.rowSub
                          .copyWith(color: lav ? HI.onLavender : p.ink2)),
                ],
              ],
            ),
          ),
          if (chevron)
            Icon(LucideIcons.chevronRight, size: I.lg, color: ink),
        ]),
      ),
    );
  }
}

/// A rounded square box: white rim, or filled blue with a dark tick.
class HiCheckBox extends StatelessWidget {
  final bool on;
  /// A white box with a dark tick, as on the lab pages.
  final bool white;
  /// The box's side: 30, or smaller on the agreement page.
  final double size;
  const HiCheckBox(this.on,
      {super.key, this.white = false, this.size = 30});

  @override
  Widget build(BuildContext c) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: on ? (white ? P.of(c).ink : HI.tick) : null,
          borderRadius: R.rMd,
          border: on ? null : Border.all(color: P.of(c).ink, width: 1.6),
        ),
        child: on
            ? Icon(LucideIcons.check,
                size: I.md, color: white ? P.of(c).bg : HI.onLavender)
            : null,
      );
}

/// A row with a label and a check box at the right.
class HiCheckRow extends StatelessWidget {
  final String label;
  final Widget? under;
  final bool on;
  final ValueChanged<bool>? onChanged;
  const HiCheckRow(this.label,
      {super.key, required this.on, this.onChanged, this.under});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onChanged == null ? null : () => onChanged!(!on),
        semanticLabel: label,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding:
              const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
          decoration: const BoxDecoration(color: HI.row, borderRadius: R.rLg),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label,
                      style: HI.rowText.copyWith(color: P.of(c).ink)),
                  if (under != null) ...[
                    const SizedBox(height: S.x1),
                    under!,
                  ],
                ],
              ),
            ),
            HiCheckBox(on),
          ]),
        ),
      );
}

/// The page's main action. Outlined in [rim] (lavender) with its label in the
/// same colour, or filled white; dimmed when [onTap] is null.
class HiButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final Color rim;

  /// The fill when [filled]: white unless given (the lavender NEXT).
  final Color? fill;

  /// The rounded-rectangle shape of a SAVE button, not the pill.
  final bool square;

  /// 48 pt, or less for the button inside a card.
  final double height;
  const HiButton(this.label,
      {super.key,
      this.onTap,
      this.filled = false,
      this.rim = HI.lavender,
      this.fill,
      this.square = false,
      this.height = S.x12});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final on = onTap != null;
    // A dark fill (the card's UPLOAD EXTERNAL LABS) takes light text.
    final dark = fill != null && fill!.computeLuminance() < .2;
    final ink = filled ? (dark ? p.ink : HI.onLavender) : rim;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled
              ? (on ? fill ?? p.ink : (fill ?? p.ink).withValues(alpha: .2))
              : null,
          borderRadius: square ? R.rButton : R.rPill,
          border: filled
              ? null
              : Border.all(
                  color: on ? rim : rim.withValues(alpha: .22), width: 1.6),
        ),
        child: Text(label.toUpperCase(),
            style: HI.btn
                .copyWith(color: on ? ink : ink.withValues(alpha: .3))),
      ),
    );
  }
}

/// A line of tracked capitals with an arrow: SKIP THIS →, LEARN MORE →.
class HiLink extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final bool arrow;

  /// The smaller label inside a card (CONNECT NOW).
  final bool small;
  const HiLink(this.label,
      {super.key,
      this.onTap,
      this.color,
      this.arrow = true,
      this.small = false});

  @override
  Widget build(BuildContext c) {
    final k = color ?? P.of(c).ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label.toUpperCase(),
            style: (small ? HI.sec : HI.btn).copyWith(color: k)),
        if (arrow) ...[
          const SizedBox(width: S.x2),
          Icon(LucideIcons.arrowRight, size: I.md, color: k),
        ],
      ]),
    );
  }
}

/// A chip: white with dark text when chosen, dark otherwise.
class HiChip extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback? onTap;
  final Widget? lead;

  /// The chosen fill; white when null.
  final Color? fill;
  final bool caps;
  const HiChip(this.label,
      {super.key,
      this.on = false,
      this.onTap,
      this.lead,
      this.fill,
      this.caps = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = on ? HI.onLavender : p.ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: S.x10 - S.half,
        padding: const EdgeInsets.symmetric(horizontal: S.x3),
        decoration: BoxDecoration(
          color: on ? (fill ?? p.ink) : HI.row,
          borderRadius: R.rLg,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (lead != null) ...[
            IconTheme(
                data: IconThemeData(color: ink, size: I.md), child: lead!),
            const SizedBox(width: S.x2),
          ],
          Text(caps ? label.toUpperCase() : label,
              style: (caps ? HI.chipCaps : HI.chip).copyWith(color: ink)),
        ]),
      ),
    );
  }
}

/// Two (or more) segments in a dark well; the chosen one is a raised tile.
class HiSegments extends StatelessWidget {
  final List<String> labels;
  final int at;
  final ValueChanged<int> onChanged;
  const HiSegments(
      {super.key,
      required this.labels,
      required this.at,
      required this.onChanged});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    // Tiles keep the 48 pt tap floor inside the well's inset.
    return Container(
      height: S.x12 + S.x2,
      padding: const EdgeInsets.all(S.x1),
      decoration: const BoxDecoration(color: HI.field, borderRadius: R.rLg),
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Pressable(
              onTap: () => onChanged(i),
              semanticLabel: labels[i],
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == at ? HI.row : null,
                  borderRadius: R.rMd,
                ),
                padding: const EdgeInsets.symmetric(horizontal: S.x2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(labels[i].toUpperCase(),
                      style: HI.btn.copyWith(
                          color: i == at ? p.ink : p.ink2,
                          letterSpacing: 1.4)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// An on/off switch in the reference's green.
class HiSwitch extends StatelessWidget {
  final bool on;
  final ValueChanged<bool> onChanged;
  final String label;
  const HiSwitch(
      {super.key,
      required this.on,
      required this.onChanged,
      required this.label});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: () => onChanged(!on),
        semanticLabel: label,
        child: AnimatedContainer(
          duration: motion(c, Motion.fast),
          width: 60,
          height: S.x8 + S.x1,
          padding: const EdgeInsets.all(S.half + S.half),
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: on ? HI.switchOn : HI.dim,
            borderRadius: R.rPill,
          ),
          child: Container(
            width: S.x8 - S.x1,
            height: S.x8 - S.x1,
            decoration: BoxDecoration(
              color: on ? P.of(c).ink : HI.label,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
}

/// The reference's centred confirm card over a dark scrim: a title in
/// tracked capitals, a line, a white button and an outlined (or text) one.
/// Resolves true when the white button was pressed.
Future<bool> showHiConfirm(
  BuildContext c, {
  required String title,
  String body = '',
  required String confirm,
  String cancel = 'Cancel',
  bool cancelAsText = false,
  bool closeMark = false,
}) async {
  final r = await showGeneralDialog<bool>(
    context: c,
    barrierDismissible: true,
    barrierLabel: cancel,
    barrierColor: DC.scrim.withValues(alpha: .7),
    transitionDuration: motion(c, Motion.base),
    pageBuilder: (d, _, _) {
      final p = P.of(d);
      return CardColumn(
        child: Center(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x10 - S.x1),
          child: Material(
            color: HI.dialog,
            borderRadius: R.rXl,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(S.x5, S.x6, S.x5, S.x4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (closeMark)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Pressable(
                      onTap: () => Navigator.of(d).pop(false),
                      semanticLabel: 'Close',
                      child: Icon(LucideIcons.x, size: I.md, color: p.ink),
                    ),
                  ),
                Text(title.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: HI.opt.copyWith(color: p.ink, height: 1.45)),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: S.x3),
                  Text(body,
                      textAlign: TextAlign.center,
                      style: F.stNote.copyWith(color: p.ink2)),
                ],
                const SizedBox(height: S.x5),
                HiButton(confirm,
                    filled: true,
                    square: true,
                    onTap: () => Navigator.of(d).pop(true)),
                const SizedBox(height: S.x2),
                cancelAsText
                    ? Pressable(
                        onTap: () => Navigator.of(d).pop(false),
                        semanticLabel: cancel,
                        child: SizedBox(
                          height: S.x10,
                          child: Center(
                            child: Text(cancel.toUpperCase(),
                                style: HI.btn.copyWith(color: p.ink)),
                          ),
                        ),
                      )
                    : HiButton(cancel,
                        rim: p.ink2,
                        square: true,
                        onTap: () => Navigator.of(d).pop(false)),
              ]),
            ),
          ),
        )),
      );
    },
    transitionBuilder: (_, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Ease.standard),
      child: child,
    ),
  );
  return r ?? false;
}

/// A sheet of tall rows with a pencil or a dash (EDIT CYCLE / HIDE CYCLE,
/// the pregnancy edit menu). Resolves to the index taken.
Future<int?> showHiActions(BuildContext c,
        {String? title, required List<(IconData, String)> rows}) =>
    AppSheet.open<int>(
      c,
      bare: true,
      builder: (d) {
        final p = P.of(d);
        return Container(
          decoration: const BoxDecoration(
            color: HI.card,
            borderRadius: R.rSheetTop,
          ),
          padding: EdgeInsets.fromLTRB(
              S.x4, S.x3, S.x4, MediaQuery.paddingOf(d).bottom + S.x4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: S.x16,
              height: S.x1,
              decoration: BoxDecoration(
                  color: p.ink2.withValues(alpha: .5),
                  borderRadius: R.rPill),
            ),
            SizedBox(
              height: S.x12 + S.x2,
              child: Stack(alignment: Alignment.center, children: [
                if (title != null)
                  Text(title.toUpperCase(),
                      style: F.stTitle.copyWith(color: p.ink)),
                if (title == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Pressable(
                      onTap: () => Navigator.of(d).pop(),
                      semanticLabel: 'Close',
                      child: Icon(LucideIcons.x, size: I.md, color: p.ink),
                    ),
                  ),
              ]),
            ),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: S.x2 + S.half),
              Pressable(
                onTap: () => Navigator.of(d).pop(i),
                semanticLabel: rows[i].$2,
                child: Container(
                  height: 56,
                  padding: const EdgeInsets.symmetric(horizontal: S.x4),
                  decoration: const BoxDecoration(
                      color: HI.row, borderRadius: R.rLg),
                  child: Row(children: [
                    Icon(rows[i].$1, size: I.lg, color: HI.label),
                    const SizedBox(width: S.x5),
                    Text(rows[i].$2.toUpperCase(),
                        style: HI.opt.copyWith(color: p.ink)),
                  ]),
                ),
              ),
            ],
          ]),
        );
      },
    );

/// Pushes the black SAVED page and waits for it to close itself.
Future<void> showHiSaved(BuildContext c, [String label = 'Saved']) =>
    Navigator.of(c).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: motion(c, Motion.fast),
      reverseTransitionDuration: motion(c, Motion.fast),
      pageBuilder: (d, _, _) => SwCheckPage(
          label: label, onDone: () => Navigator.of(d).maybePop()),
      transitionsBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a, child: child),
    ));

/// Short month names, January first.
const kMonths = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December',
];
const kWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String shortMonth(int m) => kMonths[m - 1].substring(0, 3);

/// "4 Apr 2026".
String dayMonthYear(DateTime d) => '${d.day} ${shortMonth(d.month)} ${d.year}';

/// "Wed, Aug 05".
String weekdayMonthDay(DateTime d) =>
    '${kWeekdays[d.weekday - 1]}, ${shortMonth(d.month)} '
    '${d.day.toString().padLeft(2, '0')}';

/// A month of circled day numbers, Sunday first, under a ‹ MONTH › header.
/// A day in [marked] is filled coral; days after [last] are not tappable.
class HiMonth extends StatelessWidget {
  final DateTime month;
  final Set<DateTime> marked;
  final ValueChanged<DateTime>? onDay;
  final ValueChanged<int>? onShift;
  final DateTime? last;

  /// The header reads JULY 2026 rather than JULY.
  final bool withYear;

  /// Tighter rows and header, as on the edit-cycle page.
  final bool compact;
  const HiMonth({
    super.key,
    required this.month,
    this.marked = const {},
    this.onDay,
    this.onShift,
    this.last,
    this.withYear = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final first = DateTime(month.year, month.month, 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday % 7;
    final cells = <Widget>[
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= days; d++)
        Builder(builder: (_) {
          final day = DateTime(month.year, month.month, d);
          final on = marked.contains(day);
          final off = last != null && day.isAfter(last!);
          final today = last != null && day == last && !on;
          return Center(
            child: Pressable(
              onTap: off || onDay == null ? null : () => onDay!(day),
              semanticLabel: '${kMonths[month.month - 1]} $d',
              child: Container(
                width: today ? 40 : 30,
                height: today ? 40 : 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on
                      ? HI.menstrual
                      : today
                          ? HI.dim
                          : null,
                  border: on || off
                      ? null
                      : Border.all(color: p.ink, width: 1.5),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('$d',
                      style: HI.day.copyWith(
                          color: p.ink.withValues(alpha: off ? .55 : 1))),
                ),
              ),
            ),
          );
        }),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Transform.translate(offset: const Offset(-S.x3, 0), child: Row(children: [
        Pressable(
          onTap: onShift == null ? null : () => onShift!(-1),
          semanticLabel: 'Previous month',
          child: Icon(LucideIcons.chevronLeft, size: I.lg, color: p.ink),
        ),
        Text(
            withYear
                ? '${kMonths[month.month - 1]} ${month.year}'.toUpperCase()
                : kMonths[month.month - 1].toUpperCase(),
            style: F.stTitle.copyWith(color: p.ink)),
        Pressable(
          onTap: onShift == null ? null : () => onShift!(1),
          semanticLabel: 'Next month',
          child: Icon(LucideIcons.chevronRight, size: I.lg, color: p.ink),
        ),
      ])),
      SizedBox(height: compact ? S.x5 : S.x12),
      Row(children: [
        for (final w in ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'])
          Expanded(
            child: Center(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(w, style: HI.sec.copyWith(color: p.ink2)))),
          ),
      ]),
      const SizedBox(height: S.x1),
      GridView.count(
        padding: EdgeInsets.zero,
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: S.x1,
        childAspectRatio: compact ? 1.2 : .98,
        children: cells,
      ),
    ]);
  }
}

/// What a [HiArt] draws: the reference's grey illustrations.
enum HiArtKind { calendar, privacy, book, labs }

/// A grey illustration on the page itself, with one accent colour: a key on
/// a tag (privacy), a calendar with two period bars, a journal with a
/// ribbon, a clipboard of results.
class HiArt extends StatelessWidget {
  final HiArtKind kind;
  final double? height;
  const HiArt(this.kind, {super.key, this.height});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(painter: _ArtPainter(kind)),
        ),
      );
}

class _ArtPainter extends CustomPainter {
  final HiArtKind kind;
  _ArtPainter(this.kind);

  @override
  void paint(Canvas canvas, Size s) {
    final fill = Paint()..color = HI.art;
    final deep = Paint()..color = HI.artDeep;
    final lit = Paint()..color = HI.artLit;
    final cx = s.width / 2, cy = s.height / 2;
    final r = math.min(s.width, s.height) / 2;
    switch (kind) {
      case HiArtKind.privacy:
        // The round tag, the ring and the key, rimmed in lavender.
        final tag = Offset(cx + r * .28, cy + r * .1);
        canvas.drawCircle(tag + Offset(r * .03, r * .03), r * .5, deep);
        canvas.drawCircle(tag, r * .5, fill);
        final ring = Paint()
          ..color = HI.art
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .07;
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(cx, cy - r * .55),
                width: r * .45,
                height: r * .62),
            ring);
        canvas.drawArc(
            Rect.fromCenter(
                center: Offset(cx, cy - r * .55),
                width: r * .45,
                height: r * .62),
            math.pi * .9,
            math.pi * .7,
            false,
            ring..color = HI.lavender);
        canvas.save();
        canvas.translate(cx - r * .32, cy);
        canvas.rotate(.35);
        final head = Rect.fromCircle(center: Offset.zero, radius: r * .24);
        canvas.drawOval(head, Paint()..color = HI.lavender);
        canvas.drawOval(head.deflate(r * .02), fill);
        canvas.drawCircle(Offset(0, -r * .05), r * .07, deep);
        final blade = Path()
          ..moveTo(-r * .07, r * .2)
          ..lineTo(r * .07, r * .2)
          ..lineTo(r * .07, r * .85)
          ..lineTo(r * .16, r * .85)
          ..lineTo(r * .16, r * .95)
          ..lineTo(r * .07, r * .95)
          ..lineTo(r * .07, r * 1.02)
          ..lineTo(-r * .07, r * 1.08)
          ..close();
        canvas.drawPath(blade.shift(Offset(-r * .02, 0)),
            Paint()..color = HI.lavender);
        canvas.drawPath(blade, fill);
        canvas.restore();
      case HiArtKind.calendar:
        final body = RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(cx, cy + r * .1),
                width: r * 1.5,
                height: r * 1.35),
            Radius.circular(r * .06));
        canvas.drawRRect(body.shift(Offset(r * .04, r * .05)), deep);
        canvas.drawRRect(body, fill);
        final ring = Paint()
          ..color = HI.art
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .06;
        for (final x in [-.45, .45]) {
          canvas.drawArc(
              Rect.fromCenter(
                  center: Offset(cx + r * x, body.top),
                  width: r * .22,
                  height: r * .36),
              math.pi,
              math.pi,
              false,
              ring);
        }
        for (var row = 0; row < 5; row++) {
          for (var col = 0; col < 6; col++) {
            canvas.drawCircle(
                Offset(body.left + r * (.2 + col * .22),
                    body.top + r * (.3 + row * .22)),
                r * .045,
                deep);
          }
        }
        final bar = Paint()..color = HI.lavender;
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(body.left + r * .55, body.top + r * .66,
                    r * .95, r * .2),
                Radius.circular(r * .1)),
            bar);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(body.left - r * .2, body.top + r * .88,
                    r * 1.05, r * .2),
                Radius.circular(r * .1)),
            bar);
      case HiArtKind.book:
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(.35);
        final cover = RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset.zero, width: r * 1.05, height: r * 1.45),
            Radius.circular(r * .08));
        canvas.drawRRect(cover.shift(Offset(r * .06, r * .04)), lit);
        canvas.drawRRect(cover, fill);
        canvas.drawRect(
            Rect.fromLTWH(cover.left, cover.top, r * .2, cover.height),
            deep);
        canvas.drawCircle(Offset(r * .12, r * .3), r * .17,
            Paint()
              ..color = HI.artDeep
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * .025);
        final ribbon = Path()
          ..moveTo(-r * .3, cover.bottom - r * .05)
          ..lineTo(-r * .12, cover.bottom - r * .05)
          ..lineTo(-r * .14, cover.bottom + r * .3)
          ..lineTo(-r * .22, cover.bottom + r * .22)
          ..lineTo(-r * .32, cover.bottom + r * .3)
          ..close();
        canvas.drawPath(ribbon, Paint()..color = HI.lavender);
        canvas.restore();
      case HiArtKind.labs:
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(.12);
        final board = RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset.zero, width: r * 1.05, height: r * 1.45),
            Radius.circular(r * .08));
        canvas.drawRRect(board.shift(Offset(r * .04, r * .05)), deep);
        canvas.drawRRect(board, fill);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: Offset(0, board.top),
                    width: r * .4,
                    height: r * .14),
                Radius.circular(r * .04)),
            deep);
        final mint = Paint()..color = HI.mint;
        for (var i = 0; i < 3; i++) {
          final y = board.top + r * (.35 + i * .22);
          canvas.drawCircle(Offset(-r * .3, y), r * .035, mint);
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromLTWH(-r * .2, y - r * .03, r * .55, r * .06),
                  Radius.circular(r * .03)),
              i == 0 ? mint : deep);
        }
        canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.kind != kind;
}
/// A strip of thin day marks: dim for every day, bright and taller for the
/// days in [lit]. [tint] colours each day's mark instead (a phase or a
/// trimester); [marker] draws the "today" rule across it.
class HiTicks extends StatelessWidget {
  final int days;
  final Set<int> lit;
  final Color Function(int day)? tint;
  final int? marker;
  final double height;
  const HiTicks({
    super.key,
    required this.days,
    this.lit = const {},
    this.tint,
    this.marker,
    this.height = S.x4,
  });

  @override
  Widget build(BuildContext c) => SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
            painter: _TicksPainter(days, lit, tint, marker, P.of(c).ink)),
      );
}

class _TicksPainter extends CustomPainter {
  final int days;
  final Set<int> lit;
  final Color Function(int)? tint;
  final int? marker;
  final Color ink;
  _TicksPainter(this.days, this.lit, this.tint, this.marker, this.ink);

  @override
  void paint(Canvas canvas, Size s) {
    if (days <= 0) return;
    final step = s.width / days;
    final w = math.max(1.0, math.min(step * .45, 3.5));
    for (var i = 0; i < days; i++) {
      final x = step * (i + .5);
      final on = lit.contains(i);
      final after = marker != null && i > marker!;
      final color = tint != null
          ? tint!(i).withValues(alpha: after ? .3 : 1)
          : on
              ? ink
              : ink.withValues(alpha: after ? .16 : .26);
      final h = on || tint != null ? s.height : s.height * .7;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x - w / 2, (s.height - h) / 2, w, h),
              Radius.circular(w / 2)),
          Paint()..color = color);
    }
    if (marker != null) {
      final x = step * (marker! + .5);
      canvas.drawLine(Offset(x, -S.x1), Offset(x, s.height + S.x1),
          Paint()
            ..color = ink.withValues(alpha: .8)
            ..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(_TicksPainter o) =>
      o.days != days || o.lit != lit || o.marker != marker;
}

/// Symptom rows: each symptom's name, "N Logs" and a strip with its days
/// lit, under a header strip.
class HiSymptomRows extends StatelessWidget {
  final int days;
  final List<(String, Set<int>)> rows;
  final int? marker;
  final Widget? header;
  const HiSymptomRows(
      {super.key,
      required this.days,
      required this.rows,
      this.marker,
      this.header});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ?header,
      for (final (name, lit) in rows) ...[
        const SizedBox(height: S.x4),
        Row(children: [
          Expanded(
              child: Text(name, style: HI.rowText.copyWith(color: p.ink))),
          Text('${lit.length} ${lit.length == 1 ? 'Log' : 'Logs'}',
              style: F.stNote.copyWith(color: p.ink2)),
        ]),
        const SizedBox(height: S.x2),
        HiTicks(days: days, lit: lit, marker: marker),
      ],
    ]);
  }
}

/// A phase's colour; the lavender of the follicular phase when phases are
/// not estimated (hormonal contraception).
Color phaseColor(CyclePhase? p) => switch (p) {
      CyclePhase.menstrual => HI.menstrual,
      CyclePhase.ovulatory => HI.ovulatory,
      CyclePhase.luteal => HI.luteal,
      _ => HI.follicular,
    };

enum HiPillKind { good, warn, normal }

/// "✓ regular", "! irregular", "• normal": the small tinted status tag.
class HiPill extends StatelessWidget {
  final String label;
  final HiPillKind kind;
  const HiPill(this.label, {super.key, this.kind = HiPillKind.good});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final color = switch (kind) {
      HiPillKind.good => HI.optimal,
      HiPillKind.warn => HI.outOfRange,
      HiPillKind.normal => p.ink,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.x1 + S.half, vertical: S.half),
      decoration: BoxDecoration(
          color: color.withValues(alpha: kind == HiPillKind.normal ? .1 : .16),
          borderRadius: R.rSm),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        switch (kind) {
          HiPillKind.good => Icon(LucideIcons.check, size: I.sm, color: color),
          HiPillKind.warn => Text('!', style: HI.tiny.copyWith(color: color)),
          HiPillKind.normal => Container(
              width: S.x1 + S.half,
              height: S.x1 + S.half,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        },
        const SizedBox(width: S.x1),
        Text(label, style: HI.tiny.copyWith(color: color)),
      ]),
    );
  }
}

/// The card the cycle and pregnancy pages stack: a soft fill, rounded.
class HiCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final String? semanticLabel;
  const HiCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(S.x5),
      this.onTap,
      this.semanticLabel});

  @override
  Widget build(BuildContext c) {
    final box = Container(
      width: double.infinity,
      padding: padding,
      decoration: const BoxDecoration(color: HI.card, borderRadius: R.rXl),
      child: child,
    );
    return onTap == null
        ? box
        : Pressable(onTap: onTap, semanticLabel: semanticLabel, child: box);
  }
}

/// A card's title row: tracked capitals and, when it opens a page, a chevron.
class HiCardTitle extends StatelessWidget {
  final String label;
  final Widget? trailing;
  final bool chevron;
  const HiCardTitle(this.label,
      {super.key, this.trailing, this.chevron = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(children: [
      Expanded(
          child: Text(label.toUpperCase(),
              style: HI.opt.copyWith(color: p.ink))),
      ?trailing,
      if (chevron) Icon(LucideIcons.chevronRight, size: I.md, color: p.ink2),
    ]);
  }
}

/// A sheet of options with a close mark, the title and an outlined SAVE that
/// wakes once the choice changes (MODE, GOAL, CONTRACEPTION TYPE). Resolves
/// to the key saved.
Future<String?> showHiPick(BuildContext c,
        {required String title,
        required List<(String, String, IconData?)> options,
        required String current}) =>
    AppSheet.open<String>(
      c,
      bare: true,
      scroll: true,
      builder: (d) {
        var at = current;
        return StatefulBuilder(builder: (d, set) {
          final p = P.of(d);
          return Container(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(d).height * .85),
            decoration: const BoxDecoration(
                color: HI.card, borderRadius: R.rSheetTop),
            padding: EdgeInsets.fromLTRB(
                S.x4, S.x3, S.x4, MediaQuery.paddingOf(d).bottom + S.x4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: S.x16,
                height: S.x1,
                decoration: BoxDecoration(
                    color: p.ink2.withValues(alpha: .5),
                    borderRadius: R.rPill),
              ),
              SizedBox(
                height: S.x12 + S.x2,
                child: Stack(alignment: Alignment.center, children: [
                  Text(title.toUpperCase(),
                      style: F.stTitle.copyWith(color: p.ink)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Pressable(
                      onTap: () => Navigator.of(d).pop(),
                      semanticLabel: 'Close',
                      child: Icon(LucideIcons.x, size: I.md, color: p.ink),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: S.x3),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(children: [
                    for (final (k, label, icon) in options) ...[
                      HiOption(label,
                          lead: icon == null ? null : Icon(icon),
                          selected: at == k,
                          onTap: () => set(() => at = k)),
                      const SizedBox(height: S.x3),
                    ],
                  ]),
                ),
              ),
              const SizedBox(height: S.x6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x6),
                child: HiButton('Save',
                    onTap: at == current
                        ? null
                        : () => Navigator.of(d).pop(at)),
              ),
            ]),
          );
        });
      },
    );
