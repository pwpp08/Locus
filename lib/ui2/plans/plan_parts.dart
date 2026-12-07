// The pieces the weekly-plan screens share: the page (ground, bar, pinned
// button), the buttons, the small progress ring, the day circles, the section
// heads and the card shells. Every size is on PL (theme.dart), measured off the
// reference.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../../data/plan_catalogue.dart';
import '../../l10n/app_localizations.dart';
import '../ui2.dart';

/// The Lucide icon behind a plan's stored icon key.
IconData planIcon(String key) => switch (key) {
  'dumbbell' => LucideIcons.dumbbell,
  'smile' => LucideIcons.smile,
  'moon' => LucideIcons.moon,
  _ => LucideIcons.notebookPen,
};

/// The icon of a metric on its card.
IconData planMetricIcon(String id) => switch (id) {
  'sleep_performance' => LucideIcons.moon,
  'sleep_consistency' => LucideIcons.moonStar,
  'hours_of_sleep' => LucideIcons.bed,
  'recovery' => LucideIcons.heartPulse,
  'hrv' => LucideIcons.activity,
  'resting_hr' => LucideIcons.heart,
  'strain' => LucideIcons.flame,
  _ => LucideIcons.footprints,
};

/// The tint a plan is drawn in: its two corner colours and its ink.
({Color hi, Color lo, Color ink, Color title}) planTint(String tint) =>
    switch (tint) {
      'orange' => (
        hi: PL.boostHi,
        lo: PL.boostLo,
        ink: PL.boostInk,
        title: PL.boostInk,
      ),
      'green' => (
        hi: PL.feelHi,
        lo: PL.feelLo,
        ink: PL.feelInk,
        title: PL.feelTitle,
      ),
      'blue' => (
        hi: PL.sleepHi,
        lo: PL.sleepLo,
        ink: PL.sleepInk,
        title: PL.sleepInk,
      ),
      _ => (hi: PL.customCard, lo: PL.customCard, ink: PL.ink, title: PL.ink),
    };

/// The page: the teal-to-black ground, the bar (a back mark or a close, and
/// the title), a list under it, and an optional pinned footer that the list
/// fades out behind.
class PlanPage extends StatelessWidget {
  const PlanPage({
    super.key,
    required this.title,
    required this.children,
    this.gutter = PL.gutter,
    this.footer,
    this.footerSpace = PL.footerSpace,
    this.close = false,
    this.subtitle,
    this.controller,
    this.topGap = 0,
  });

  final String title;

  /// Air between the bar and the first row.
  final double topGap;
  final String? subtitle;
  final List<Widget> children;
  final double gutter;

  /// Pinned to the foot: the page's buttons.
  final Widget? footer;

  /// How far the list runs past its last row so that row clears [footer].
  final double footerSpace;

  /// A close cross in place of the back chevron.
  final bool close;
  final ScrollController? controller;

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final bottom = MediaQuery.paddingOf(c).bottom;
    return Scaffold(
      backgroundColor: PL.foot,
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: PL.pageColors,
                  stops: PL.pageStops,
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                SizedBox(
                  height: subtitle == null ? PL.barH : PL.barH + S.x2 + S.half,
                  child: Stack(
                    children: [
                      Positioned(
                        left: S.x6 + S.hair,
                        top: S.x2 + S.half,
                        child: Pressable(
                          onTap: () => Navigator.of(c).maybePop(),
                          semanticLabel: close
                              ? 'Close'
                              : (l?.supplementNavBack ?? 'Back'),
                          child: SizedBox(
                            width: S.x12,
                            height: S.x10,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: close
                                  ? const Icon(
                                      LucideIcons.x,
                                      size: I.lg,
                                      color: PL.ink,
                                    )
                                  : const CustomPaint(
                                      size: Size(S.x3 + S.hair + S.hair, S.x6),
                                      painter: _BackMark(),
                                    ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: S.x16,
                        right: S.x16,
                        top: S.x6 + S.half,
                        child: Column(
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                title.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: F.dNav.copyWith(color: PL.ink),
                              ),
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: S.x1),
                              Text(
                                subtitle!.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PL.capsSmall.copyWith(color: PL.label),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: controller,
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      topGap,
                      gutter,
                      footerSpace + bottom,
                    ),
                    children: children,
                  ),
                ),
              ],
            ),
          ),
          if (footer != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), PL.foot],
                    stops: [0, .32],
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    gutter - S.half,
                    S.x6,
                    gutter - S.half,
                    math.max(bottom, S.x2) + S.x3,
                  ),
                  child: footer,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BackMark extends CustomPainter {
  const _BackMark();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(size.width - S.hair, S.hair)
        ..lineTo(S.hair, size.height / 2)
        ..lineTo(size.width - S.hair, size.height - S.hair),
      Paint()
        ..color = PL.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = S.half + S.hair / 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BackMark old) => false;
}

/// A full-width button: white with dark caps, or [outline]d.
class PlanButton extends StatelessWidget {
  const PlanButton(this.label, {super.key, this.onTap, this.outline = false});
  final String label;
  final VoidCallback? onTap;
  final bool outline;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: label,
    child: Container(
      height: PL.buttonH,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: outline ? PL.outlineFill : PL.ink,
        borderRadius: R.rButton,
        border: outline
            ? Border.all(color: PL.outlineEdge, width: S.half)
            : null,
      ),
      child: Text(
        label.toUpperCase(),
        style: PL.button.copyWith(color: outline ? PL.ink : PL.onLight),
      ),
    ),
  );
}

/// CHOOSE A PLAN ─────: a caps label and a hairline running out to the edge.
class PlanRule extends StatelessWidget {
  const PlanRule(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext c) => Row(
    children: [
      Text(label.toUpperCase(), style: PL.kicker.copyWith(color: PL.label)),
      const SizedBox(width: S.x2),
      const Expanded(
        child: SizedBox(
          height: S.hair,
          child: ColoredBox(color: PL.hairline),
        ),
      ),
      const SizedBox(width: S.x2),
    ],
  );
}

/// EDIT ✎: the text link at the right of a section head.
class PlanEdit extends StatelessWidget {
  const PlanEdit({super.key, required this.onTap, this.label = 'Edit'});
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: label,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('EDIT', style: PL.caps.copyWith(color: PL.ink)),
          const SizedBox(width: S.x2),
          const Icon(LucideIcons.pencil, size: I.sm, color: PL.ink),
        ],
      ),
    ),
  );
}

/// "Metrics (2)    EDIT ✎": a section's head.
class PlanSectionHead extends StatelessWidget {
  const PlanSectionHead(
    this.title, {
    super.key,
    this.count,
    this.onEdit,
    this.top = S.x8,
    this.bottom = S.x2 + S.half,
  });
  final String title;
  final int? count;
  final VoidCallback? onEdit;
  final double top, bottom;

  @override
  Widget build(BuildContext c) => Padding(
    padding: EdgeInsets.only(top: top, bottom: bottom),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: title),
                  if (count != null)
                    TextSpan(
                      text: ' ($count)',
                      style: const TextStyle(color: PL.lead),
                    ),
                ],
              ),
              style: PL.head.copyWith(color: PL.ink),
            ),
          ),
        ),
        if (onEdit != null) PlanEdit(onTap: onEdit!),
      ],
    ),
  );
}

/// The Poor / Sufficient / Optimal key.
class PlanLegend extends StatelessWidget {
  const PlanLegend({super.key});

  @override
  Widget build(BuildContext c) => Wrap(
    spacing: S.x4,
    runSpacing: S.x1,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: const [
      _Key('Poor', PL.poor),
      _Key('Sufficient', PL.sufficient),
      _Key('Optimal', PL.optimal),
    ],
  );
}

class _Key extends StatelessWidget {
  const _Key(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: PL.keyW,
        height: S.half,
        decoration: BoxDecoration(color: color, borderRadius: R.rPill),
      ),
      const SizedBox(width: S.x2),
      Text(label, style: PL.legend.copyWith(color: PL.lead)),
    ],
  );
}

/// A card of the details page: the cardTop-to-cardFoot gradient, a radius, a
/// padding.
class PlanCard extends StatelessWidget {
  const PlanCard({
    super.key,
    required this.child,
    this.pad = const EdgeInsets.all(S.x4),
    this.top = PL.cardTop,
    this.foot = PL.cardFoot,
    this.onTap,
    this.semanticLabel,
  });
  final Widget child;
  final EdgeInsets pad;
  final Color top, foot;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext c) {
    final box = Container(
      width: double.infinity,
      padding: pad,
      decoration: BoxDecoration(
        borderRadius: PL.rCard,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, foot],
        ),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Pressable(onTap: onTap, semanticLabel: semanticLabel, child: box);
  }
}

/// The ⓘ beside a behavior's name.
class PlanInfoMark extends StatelessWidget {
  const PlanInfoMark({super.key, this.onTap, this.size = I.sm});
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext c) {
    final icon = Icon(LucideIcons.info, size: size, color: PL.info);
    if (onTap == null) return icon;
    // Pressable never goes under 44 pt, and a row this small must not grow
    // to match: the box is the icon's height and the hit area spills past it.
    return SizedBox(
      width: size + S.x2,
      height: size + S.x1,
      child: OverflowBox(
        minHeight: 0,
        maxHeight: S.tap,
        child: Pressable(
          onTap: onTap,
          semanticLabel: 'About this behavior',
          child: icon,
        ),
      ),
    );
  }
}

/// The small ring with `done/target` in it. At more than one goal-day the ring
/// is that many segments with the met ones filled, as the reference's 0/7.
class PlanRing extends StatelessWidget {
  const PlanRing({
    super.key,
    required this.done,
    required this.target,
    this.size = PL.ringSize,
    this.stroke = PL.ringStroke,
  });
  final int done, target;
  final double size, stroke;

  @override
  Widget build(BuildContext c) => Semantics(
    label: '$done of $target',
    child: SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPaint(done, target, stroke),
        child: Center(
          child: ExcludeSemantics(
            child: Text(
              '$done/$target',
              maxLines: 1,
              style: PL.ringText.copyWith(color: PL.ringInk),
            ),
          ),
        ),
      ),
    ),
  );
}

class _RingPaint extends CustomPainter {
  const _RingPaint(this.done, this.target, this.stroke);
  final int done, target;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(0, 0, size.width, size.height).deflate(stroke / 2);
    Paint p(Color col) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final n = target < 1 ? 1 : target;
    if (n == 1) {
      canvas.drawArc(
        r,
        0,
        math.pi * 2,
        false,
        p(done >= 1 ? PL.ringDone : PL.ringTrack),
      );
      return;
    }
    final slot = math.pi * 2 / n;
    final gap = n > 4 ? slot * .34 : slot * .12;
    for (var i = 0; i < n; i++) {
      canvas.drawArc(
        r,
        -math.pi / 2 + i * slot + gap / 2,
        slot - gap,
        false,
        p(i < done ? PL.ringDone : PL.ringTrack),
      );
    }
  }

  @override
  bool shouldRepaint(_RingPaint old) =>
      old.done != done || old.target != target || old.stroke != stroke;
}

/// What a day's circle shows.
enum PlanCircle { hit, miss, none, answered, today, future, later }

/// The circle for [cell], as a metric (✓ ✕) or as a behavior/activity (a
/// dash for nothing logged, a plain ring for logged but not met).
PlanCircle planCircleOf(PlanCell cell, {required bool metric}) {
  switch (cell.state) {
    case PlanDayState.before:
    case PlanDayState.future:
      return metric ? PlanCircle.future : PlanCircle.later;
    case PlanDayState.today:
      if (cell.hit) return PlanCircle.hit;
      // A night's figure is final once it is in, so a miss shows at once.
      if (metric && cell.answered) return PlanCircle.miss;
      return PlanCircle.today;
    case PlanDayState.past:
      if (cell.hit) return PlanCircle.hit;
      if (metric) return cell.answered ? PlanCircle.miss : PlanCircle.none;
      return cell.answered ? PlanCircle.answered : PlanCircle.none;
  }
}

/// One day's circle.
class PlanDayCircle extends StatelessWidget {
  const PlanDayCircle(this.kind, {super.key, this.size = PL.cell});
  final PlanCircle kind;
  final double size;

  @override
  Widget build(BuildContext c) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _CirclePaint(kind)),
  );
}

class _CirclePaint extends CustomPainter {
  const _CirclePaint(this.kind);
  final PlanCircle kind;

  @override
  void paint(Canvas canvas, Size size) {
    final ctr = size.center(Offset.zero);
    final rad = size.width / 2 - 1;
    Paint stroke(Color col, double w) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    switch (kind) {
      case PlanCircle.hit:
        canvas.drawCircle(ctr, rad, Paint()..color = PL.cellHitFill);
        final k = size.width;
        canvas.drawPath(
          Path()
            ..moveTo(ctr.dx - k * .17, ctr.dy + k * .01)
            ..lineTo(ctr.dx - k * .04, ctr.dy + k * .13)
            ..lineTo(ctr.dx + k * .19, ctr.dy - k * .12),
          stroke(PL.ink, S.hair * 1.5)..strokeJoin = StrokeJoin.round,
        );
      case PlanCircle.miss:
        canvas.drawCircle(ctr, rad, Paint()..color = PL.cellMissFill);
        canvas.drawCircle(ctr, rad, stroke(PL.cellRing, S.hair * 1.3));
        final k = size.width * .13;
        final g = stroke(PL.cellMiss, S.hair * 1.4);
        canvas.drawLine(ctr + Offset(-k, -k), ctr + Offset(k, k), g);
        canvas.drawLine(ctr + Offset(k, -k), ctr + Offset(-k, k), g);
      case PlanCircle.none:
        canvas.drawCircle(ctr, rad, stroke(PL.cellMiss, S.hair * 1.5));
        final k = size.width * .17;
        canvas.drawLine(
          ctr + Offset(-k, 0),
          ctr + Offset(k, 0),
          stroke(PL.cellMiss, S.hair * 1.5),
        );
      case PlanCircle.answered:
        canvas.drawCircle(ctr, rad, stroke(PL.cellRing, S.hair * 1.5));
      case PlanCircle.today:
        canvas.drawCircle(ctr, rad, stroke(PL.cellToday, S.hair * 1.8));
      case PlanCircle.future:
        canvas.drawCircle(ctr, rad, stroke(PL.cellRing, S.hair * 1.3));
      case PlanCircle.later:
        const n = 14;
        final r = Rect.fromCircle(center: ctr, radius: rad);
        const slot = math.pi * 2 / n;
        for (var i = 0; i < n; i++) {
          canvas.drawArc(
            r,
            i * slot,
            slot * .5,
            false,
            stroke(PL.cellRing, S.hair * 1.3),
          );
        }
    }
  }

  @override
  bool shouldRepaint(_CirclePaint old) => old.kind != kind;
}

/// "Mon" … "Sun", from a Monday-first index.
const kPlanDayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// The caption "this is how the week reads", by tier of the average.
Color planTierColor(PlanTier? t) => switch (t) {
  PlanTier.poor => PL.avgPoor,
  PlanTier.optimal => PL.avgOptimal,
  _ => PL.avgSufficient,
};
