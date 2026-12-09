// The Heart Screener card on the Health tab: the latest result as its
// headline, how long ago it was taken, a grey heart, and a panel with the
// report's tile. "Take an ECG" in the corner starts a reading; the rest of the
// card opens the hub. Shown only when the paired band is an MG band.

import 'package:flutter/material.dart';

import '../../../ecg/ecg_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../ui2.dart';
import 'ecg_kit.dart';

class HeartScreenerCard extends StatelessWidget {
  /// The latest saved reading; null before the first one.
  final EcgReading? reading;
  final VoidCallback? onOpen, onTake;
  final DateTime? now;
  const HeartScreenerCard({
    super.key,
    this.reading,
    this.onOpen,
    this.onTake,
    this.now,
  });

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c)!;
    final r = reading;
    final at = now ?? DateTime.now();
    final tone = r == null ? EcgTone.none : ecgToneOf(r.category);
    final recent = r != null && at.difference(ecgWhen(r)).inHours < 24;
    final headline = r == null
        ? l.ecgNoEcgYet
        : ecgHeadlineOf(l, r.category);
    return Pressable(
      semanticLabel: '${l.ecgHeartScreener}. $headline',
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          HT.padX,
          HT.padTop,
          HT.padX,
          HT.padX,
        ),
        decoration: const BoxDecoration(
          color: HM.card,
          borderRadius: BorderRadius.all(Radius.circular(HT.radius)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: HT.vitalIcon,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.ecgHeartScreener.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HM.kicker.copyWith(color: DC.pure),
                    ),
                  ),
                  Pressable(
                    semanticLabel: l.ecgTakeAnEcg,
                    onTap: onTake,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l.ecgTakeAnEcg.toUpperCase(),
                          style: HM.caps.copyWith(color: HM.label),
                        ),
                        const SizedBox(width: S.x1),
                        const Icon(
                          LucideIcons.chevronRight,
                          size: I.md,
                          color: HM.dash,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // The heart has room of its own between the header and the strip,
            // as in the reference: never touching either.
            SizedBox(
              height: S.x16 + S.x10 + S.x1,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headline,
                          style: F.head.copyWith(color: DC.pure),
                        ),
                        if (r != null) ...[
                          const SizedBox(height: S.x2),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: S.x1 + S.hair,
                              vertical: S.hair + S.half,
                            ),
                            decoration: const BoxDecoration(
                              color: EG.pill,
                              borderRadius: R.rSm,
                            ),
                            child: Text(
                              recent ? l.ecgLast24h : ecgAgo(l, ecgWhen(r), at),
                              style: EG.pillText.copyWith(color: DC.pure),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: S.x5),
                    child: Image.asset(
                      'assets/images/ecg/heart.png',
                      width: 52,
                      height: 84,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: S.x3),
              decoration: const BoxDecoration(
                color: HT.strip,
                borderRadius: R.rMd,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  EcgTile(tone, size: S.x5 + S.half),
                  const SizedBox(width: S.x3),
                  Flexible(
                    child: Text(
                      l.ecgReportLabel.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HM.caps.copyWith(color: DC.pure),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
