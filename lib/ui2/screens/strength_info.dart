// "WHAT IS STRENGTH TRAINER AND HOW DOES IT IMPACT STRAIN?": the page behind
// the hub's (i). A cross and a two-line caps title, the question, a drawing of
// the day's strain ring with the strength session's share beneath it, and two
// short paragraphs. The drawing is an illustration with its figures greyed
// out, not anyone's numbers.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui2.dart';

class StrengthInfoScreen extends StatelessWidget {
  const StrengthInfoScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return FlatScaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: S.x16),
          children: [
            SizedBox(
              height: S.x12 + S.x3,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Pressable(
                  onTap: () => Navigator.of(c).maybePop(),
                  semanticLabel: 'Close',
                  child: const SizedBox(
                    width: S.x16 + S.x3,
                    height: S.x12,
                    child: Icon(LucideIcons.x, size: I.xl, color: C.white),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: S.x3),
                    child: Semantics(
                    header: true,
                    child: Text('MEASURING VOLUME LOAD WITH\nSTRENGTH TRAINER',
                        textAlign: TextAlign.center,
                        style: F.stTitle.copyWith(color: p.ink, height: 1.5)),
                  )),
                ),
                const SizedBox(width: S.x16 + S.x3),
              ]),
            ),
            const SizedBox(height: S.x4 + S.x2),
            Padding(
              padding: const EdgeInsets.fromLTRB(S.gutter, 0, S.x8 + S.half, 0),
              child: Text(
                  'What is Strength Trainer and how does it impact Strain?',
                  style: F.stIntroHead
                      .copyWith(color: p.ink, height: 33 / 24.5)),
            ),
            const SizedBox(height: S.x10 + S.x1),
            Center(child: _Drawing(p: p)),
            const SizedBox(height: S.x10 + S.x1),
            Padding(
              padding: const EdgeInsets.fromLTRB(S.gutter, 0, S.x6, 0),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'Strength Trainer logs your exercises, sets, '
                        'repetitions and the load you lifted. From them it '
                        'works out your volume load, every set’s reps '
                        'times its load, added up, and keeps your best for '
                        'each lift.',
                        style: F.stBody.copyWith(
                            color: p.ink2, height: 20.5 / 15)),
                    const SizedBox(height: S.x4),
                    Text(
                        'Your strain for the day still comes from your heart '
                        'rate across the whole session, strength work '
                        'included. Volume load sits beside it and shows the '
                        'work your muscles did, which heart rate alone '
                        'cannot.',
                        style: F.stBody.copyWith(
                            color: p.ink2, height: 20.5 / 15)),
                  ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// The ring over the chip, one picture 224 pt wide.
class _Drawing extends StatelessWidget {
  final P p;
  const _Drawing({required this.p});

  @override
  Widget build(BuildContext c) {
    const w = S.x16 * 3 + S.x16 / 2 * 1.0; // 224
    return ExcludeSemantics(
      child: SizedBox(
        width: w,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: w,
            height: w,
            child: Stack(alignment: Alignment.center, children: [
              CustomPaint(size: const Size.square(w), painter: _Ring(p)),
              Column(mainAxisSize: MainAxisSize.min, children: [
                _Bar(width: S.x16 + S.x6 + S.x1, p: p),
                const SizedBox(height: S.x2),
                Text('17.6',
                    style: F.stBig.copyWith(color: p.ink)),
                const SizedBox(height: S.x3),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  _Bar(width: S.x3, p: p),
                  const SizedBox(width: S.x1),
                  _Bar(width: S.x6 + S.x1, p: p),
                ]),
              ]),
            ]),
          ),
          const SizedBox(height: S.x4),
          Icon(LucideIcons.arrowUp, size: I.xl, color: p.ink3),
          const SizedBox(height: S.x6 - S.x1),
          Container(
            height: S.x12 + S.x2 + S.half,
            padding: const EdgeInsets.symmetric(horizontal: S.x3),
            decoration: BoxDecoration(
              borderRadius: R.rMd,
              border: Border.all(
                  color: C.dialStrain.withValues(alpha: .55), width: S.hair),
            ),
            child: Row(children: [
              const Icon(LucideIcons.dumbbell, size: I.lg, color: C.dialStrain),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Bar(width: S.x16 + S.x6, p: p),
                      const SizedBox(height: S.x1),
                      _Bar(width: S.x8 + S.x2, p: p),
                    ]),
              ),
              Text('11.4',
                  style: F.n24.copyWith(
                      color: C.dialStrain, fontWeight: FontWeight.w600)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final double width;
  final P p;
  const _Bar({required this.width, required this.p});

  @override
  Widget build(BuildContext c) => Container(
        width: width,
        height: S.x3,
        decoration: BoxDecoration(
            color: p.ink.withValues(alpha: .22), borderRadius: R.rSm),
      );
}

class _Ring extends CustomPainter {
  final P p;
  _Ring(this.p);

  @override
  void paint(Canvas cv, Size s) {
    final ctr = s.center(Offset.zero);
    final r = s.width / 2 - S.x1;
    final rect = Rect.fromCircle(center: ctr, radius: r);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = p.ink.withValues(alpha: .22);
    // The whole ring but its upper left, which is hatched: the part of the
    // scale not reached yet.
    cv.drawArc(rect, -math.pi / 2, math.pi * 1.5, false, track);
    final hatch = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = p.ink.withValues(alpha: .2);
    for (var a = math.pi; a < math.pi * 1.5; a += .028) {
      cv.drawLine(ctr + Offset(math.cos(a), math.sin(a)) * (r - 5),
          ctr + Offset(math.cos(a), math.sin(a)) * (r + 1), hatch);
    }
    // The strength session's share: the thick blue arc at the foot.
    cv.drawArc(
        Rect.fromCircle(center: ctr, radius: r - 6),
        math.pi * .39,
        math.pi * .44,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..color = C.dialStrain);
  }

  @override
  bool shouldRepaint(_Ring old) => false;
}
