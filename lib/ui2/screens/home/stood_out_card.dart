// "What stood out": the few numbers furthest from the user's own usual
// (compute/stood_out.dart), shown as one of the daily cards under Home's
// dials (home_card_deck.dart). Each row keeps the Trend View dashboard's
// icon, capital label and figure, then how far it is from usual and a line
// on what that tends to mean. A tap on a row opens that metric's trend.

import 'package:flutter/material.dart';

import '../../../compute/stood_out.dart';
import '../../ui2.dart';
import '../home_screen.dart' show go;
import '../trend_view.dart' show TrendViewScreen;

/// The Trend View icon for a stood-out metric, so the card speaks the same
/// picture language as the dashboard rows it opens.
IconData stoodOutIcon(String key) => switch (key) {
      'recovery' => ActIcons.mRecovery,
      'hrv' => ActIcons.mHrv,
      'resting_hr' => ActIcons.mRestingHr,
      'resp_rate' => ActIcons.mRespRate,
      'tst_min' => ActIcons.mHoursSlept,
      'deep_min' || 'rem_min' => ActIcons.mRestorativeHours,
      'strain' => ActIcons.mStrain,
      _ => ActIcons.mSteps,
    };

/// The Trend View id a stood-out metric opens.
String stoodOutTrendId(String key) => switch (key) {
      'tst_min' => 'hvn_hours',
      'deep_min' || 'rem_min' => 'restorative_hours',
      final other => other,
    };

/// The card's rows. [open] is false on a card that is not on top of the deck.
class StoodOutRows extends StatelessWidget {
  final List<StoodOut> items;
  final bool open;
  const StoodOutRows(this.items, {super.key, this.open = true});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, o) in items.indexed) ...[
          if (i > 0)
            Divider(height: S.hair, color: p.ink.withValues(alpha: .06)),
          _Row(
              o,
              open
                  ? () => go(c,
                      TrendViewScreen(initial: stoodOutTrendId(o.metric.key)))
                  : null),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  final StoodOut o;
  final VoidCallback? onTap;
  const _Row(this.o, this.onTap);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final tone = deltaTone(o.better);
    final meaning = stoodOutMeaning(o);
    return Pressable(
      onTap: onTap,
      semanticLabel: '${o.metric.label}, ${stoodOutFigure(o.metric, o.value)}, '
          '${stoodOutLine(o)}. $meaning',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // The dashboard row's grammar: metric icon, capital label, figure.
          Row(children: [
            Icon(stoodOutIcon(o.metric.key),
                size: PH.metricIcon, color: PH.metricInk),
            const SizedBox(width: S.x2),
            Expanded(
              child: Text(o.metric.label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PH.metricLabel.copyWith(color: p.ink)),
            ),
            const SizedBox(width: S.x2),
            Text(stoodOutFigure(o.metric, o.value),
                style: F.body.copyWith(
                    color: p.ink, fontWeight: FontWeight.w700)),
            if (onTap != null) ...[
              const SizedBox(width: S.x1),
              Icon(LucideIcons.chevronRight, size: I.sm, color: p.ink3),
            ],
          ]),
          const SizedBox(height: S.x1),
          Padding(
            padding: const EdgeInsets.only(left: PH.metricIcon + S.x2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  DeltaTriangle(up: o.above, color: tone, size: S.x3),
                  const SizedBox(width: S.x1),
                  Expanded(
                    child: Text(stoodOutLine(o),
                        style: F.cap.copyWith(color: p.ink2)),
                  ),
                ]),
                if (meaning.isNotEmpty) ...[
                  const SizedBox(height: S.x1),
                  Text(meaning, style: F.cap.copyWith(color: p.ink3)),
                ],
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
