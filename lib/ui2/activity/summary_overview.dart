// summary_overview.dart — the pieces the finished-session overview is built
// from: the strain ring with the session's three headline figures, the grid
// of the rest, and a titled card. One look for every activity, in the Home
// dials' language (DESIGN.md): numbers are the heroes, titles are small caps,
// cards are the flat veil.

import 'package:flutter/material.dart';

import '../charts.dart';
import '../grammar.dart';
import '../theme.dart';

/// One figure: a caps name, a number, and its unit (empty for none).
typedef SummaryFigure = ({String label, String value, String unit});

/// Strain's own scale: a ring is full at 21.
const double kStrainScale = 21;

/// The top of the overview: the session's strain in a ring, then up to three
/// headline figures side by side under it, split by hairlines.
///
/// [strain] null draws the empty track and `--`: the ring holds a number, so
/// a missing one shows as missing rather than as no ring.
class SummaryHero extends StatelessWidget {
  final double? strain;
  final List<SummaryFigure> figures;

  /// The activity's colour: the ring's.
  final Color color;

  const SummaryHero({
    super.key,
    required this.strain,
    required this.figures,
    required this.color,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final s = strain;
    const side = S.x8 * 6;
    return Column(children: [
      Semantics(
        label: s == null
            ? 'Activity strain not measured'
            : 'Activity strain ${s.toStringAsFixed(1)} of 21',
        child: ExcludeSemantics(
          child: SizedBox.square(
            dimension: side,
            child: Stack(alignment: Alignment.center, children: [
              CustomPaint(
                size: const Size.square(side),
                painter: Ring(
                    s == null ? 0 : (s / kStrainScale).clamp(0.0, 1.0),
                    color,
                    C.homeRingTrack,
                    stroke: side * .075,
                    solid: true,
                    softEnds: true,
                    t: animate(c, 1)),
              ),
              // Inside the ring, and scaled down rather than spilling out
              // of it at a large text size.
              Padding(
                padding: const EdgeInsets.all(S.x8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(s == null ? '--' : s.toStringAsFixed(1),
                    style: F.summaryStrain.copyWith(color: p.ink)),
                const SizedBox(height: S.half),
                Text('STRAIN', style: F.caps.copyWith(color: p.ink3)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
      if (figures.isNotEmpty) ...[
        const SizedBox(height: S.x6),
        IntrinsicHeight(
          child: Row(children: [
            for (var i = 0; i < figures.length; i++) ...[
              if (i > 0)
                VerticalDivider(
                    color: p.line, width: S.x4, thickness: S.hair),
              Expanded(child: _HeroFigure(figures[i])),
            ],
          ]),
        ),
      ],
    ]);
  }
}

class _HeroFigure extends StatelessWidget {
  final SummaryFigure f;
  const _HeroFigure(this.f);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(f.value, maxLines: 1, style: F.n24.copyWith(color: p.ink)),
            if (f.unit.isNotEmpty) ...[
              const SizedBox(width: S.half),
              Text(f.unit, style: F.cap.copyWith(color: p.ink3)),
            ],
          ],
        ),
      ),
      const SizedBox(height: S.x1),
      Text(f.label.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: F.over.copyWith(color: p.ink3, letterSpacing: 1.2)),
    ]);
  }
}

/// The rest of a session's figures, two to a row, each on its own tile. A
/// lone last figure takes the whole row rather than leaving a hole.
class SummaryStatGrid extends StatelessWidget {
  final List<SummaryFigure> figures;
  const SummaryStatGrid(this.figures, {super.key});

  @override
  Widget build(BuildContext c) {
    final rows = <Widget>[];
    for (var i = 0; i < figures.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: S.x2));
      final pair = figures.skip(i).take(2).toList();
      rows.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var k = 0; k < pair.length; k++) ...[
            if (k > 0) const SizedBox(width: S.x2),
            Expanded(child: _StatTile(pair[k])),
          ],
        ]),
      ));
    }
    return Column(children: rows);
  }
}

class _StatTile extends StatelessWidget {
  final SummaryFigure f;
  const _StatTile(this.f);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      pad: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(f.label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: F.over.copyWith(color: p.ink3, letterSpacing: 1.2)),
        const SizedBox(height: S.x1),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(f.value, maxLines: 1, style: F.n24.copyWith(color: p.ink)),
              if (f.unit.isNotEmpty) ...[
                const SizedBox(width: S.half),
                Text(f.unit, style: F.cap.copyWith(color: p.ink3)),
              ],
            ],
          ),
        ),
      ]),
    );
  }
}

/// A card with its name in small caps at the top and an optional figure on
/// the right of that line.
class SummaryCard extends StatelessWidget {
  final String title;
  final String? trailing;
  final Widget child;
  const SummaryCard(
      {super.key, required this.title, this.trailing, required this.child});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(title.toUpperCase(),
                style: F.caps.copyWith(color: p.ink2)),
          ),
          if (trailing != null)
            Text(trailing!, style: F.cap.copyWith(color: p.ink3)),
        ]),
        const SizedBox(height: S.x4),
        child,
      ]),
    );
  }
}

/// A caption under a card: centred, quiet (DESIGN.md §4).
class SummaryCaption extends StatelessWidget {
  final String text;
  const SummaryCaption(this.text, {super.key});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Text(text,
            textAlign: TextAlign.center,
            style: F.cap.copyWith(color: P.of(c).ink3, height: 1.45)),
      );
}
