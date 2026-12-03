// CARDIO / MUSCULAR: how a strength-type session's strain splits between what
// the heart did and the muscular load WHOOP's method adds for lifting (copied
// off the user's reference video, 2026-12-03). The split is worked out from
// the strain the session already carries, so it needs nothing stored: the
// muscular load is [whoopMuscularLoad] of the minutes worked, the cardio load
// is the rest of [whoopLoadForStrain] of the session's strain.

import 'package:flutter/material.dart';

import '../../compute/whoop_scores.dart'
    show kWhoopMuscularTypes, whoopLoadForStrain, whoopMuscularLoad;
import '../theme.dart' show C, F, P, R, S;

/// The muscular share (0..1) of a session's load, or null when the session is
/// not a strength type, has no strain, or worked no minutes at all.
///
/// [activeMinutes] is the time spent in heart-rate zones 1 to 5, the minutes
/// the heart says were worked.
double? muscularShare({
  required String type,
  required double? strain,
  required double activeMinutes,
}) {
  if (!kWhoopMuscularTypes.contains(type)) return null;
  if (strain == null || strain <= 0 || activeMinutes <= 0) return null;
  final total = whoopLoadForStrain(strain);
  if (total <= 0) return null;
  final muscular = whoopMuscularLoad(activeMinutes).clamp(0.0, total);
  return muscular / total;
}

/// The bar: CARDIO on the left and MUSCULAR on the right over a split bar, a
/// white tick where the two meet, and the percentages under each end.
class LoadSplitBar extends StatelessWidget {
  /// The muscular share, 0..1.
  final double muscular;
  const LoadSplitBar({super.key, required this.muscular});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final m = muscular.clamp(0.0, 1.0);
    final mPct = (m * 100).round();
    final cPct = 100 - mPct;
    // The cardio end is the strain blue dimmed into the ground.
    final cardioTone = Color.alphaBlend(p.bg.withValues(alpha: .45), C.dialStrain);
    final label = F.over.copyWith(color: p.ink, letterSpacing: 1.2);
    final pct = F.num(F.body).copyWith(color: p.ink, fontWeight: FontWeight.w700);
    return Semantics(
      label: 'Cardio $cPct percent, muscular $mPct percent',
      child: ExcludeSemantics(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _ends(Text('CARDIO', style: label), Text('MUSCULAR', style: label)),
          const SizedBox(height: S.x2),
          SizedBox(
            height: S.x4,
            child: LayoutBuilder(builder: (_, box) {
              final x = box.maxWidth * (1 - m);
              return Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(
                      flex: (cPct * 10).clamp(1, 999),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cardioTone,
                          borderRadius: const BorderRadius.horizontal(left: Radius.circular(R.sm)),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: (mPct * 10).clamp(1, 999),
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: C.dialStrain,
                          borderRadius: BorderRadius.horizontal(right: Radius.circular(R.sm)),
                        ),
                      ),
                    ),
                  ]),
                ),
                Positioned(
                  left: x - S.half,
                  top: -S.x1,
                  bottom: -S.x1,
                  child: Container(width: S.half, color: C.white),
                ),
              ]);
            }),
          ),
          const SizedBox(height: S.x2),
          _ends(Text('$cPct%', style: pct), Text('$mPct%', style: pct)),
        ]),
      ),
    );
  }

  /// One word or figure at each end, each scaling down rather than running
  /// into the other at large text sizes.
  static Widget _ends(Widget left, Widget right) => Row(children: [
        Expanded(
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: left),
        ),
        Expanded(
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: right),
        ),
      ]);
}
