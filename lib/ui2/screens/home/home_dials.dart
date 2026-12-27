import 'package:flutter/material.dart';

import '../../../data/hormonal_store.dart' show HormonalPrefs;
import '../../../compute/onehz_pipeline.dart'
    show readinessInputShortfallNote, readinessUnstableBaselineNote;
import '../../../l10n/app_localizations.dart';
import '../../../models/metric.dart' show needMessageFromNote, whyFromNote;
import '../../../l10n/presentation_text.dart';
import '../../charts.dart' show DashedRing, Ring;
import '../../grammar.dart' show Pressable;
import '../../theme.dart' show C, F, I, P, S, animate;
import '../../lucide.dart' show LucideIcons;
import 'home_data.dart';
import 'home_rings.dart';

const kDialOrder = [
  HomeRingKind.sleep,
  HomeRingKind.recovery,
  HomeRingKind.strain,
];

/// The day's strain target as fractions of the dial: the recommended range
/// and its optimal, drawn exactly as on the strain screen's ring.
({(double, double) band, double optimal})? strainBand(HomeData d) {
  if (d.readiness.value == null ||
      d.recoveryState == 'night_in_progress' ||
      d.lastNight != null ||
      d.heldOverNight != null) {
    return null;
  }
  final t = d.strainTarget;
  final lo = (t?['low'] as num?)?.toDouble();
  final hi = (t?['high'] as num?)?.toDouble();
  if (lo == null || hi == null || hi <= lo || lo < 0) return null;
  final mid = ((t?['value'] as num?)?.toDouble() ?? (lo + hi) / 2)
      .clamp(lo, hi);
  return (band: (lo / 21, hi / 21), optimal: mid / 21);
}

(String, String, double?, Color) dialFace(RingState r, HomeData d, P p) {
  var value = '--';
  var suffix = '';
  double? frac;
  var arc = p.ink3;
  // Postpartum "Hide metrics": the sleep and recovery dials stay empty.
  if (r.kind != HomeRingKind.strain && HormonalPrefs.scoresHidden) {
    return (value, suffix, null, arc);
  }
  if (r.measured) {
    switch (r.kind) {
      case HomeRingKind.sleep:
        // The ring shows the sleep score only. A night whose score is not
        // worked out yet shows "--", never the time asleep in its place.
        final perf = d.sleepPerformance.value;
        if (perf != null) {
          value = '${perf.round()}';
          suffix = '%';
          frac = perf / 100;
        }
        arc = C.dialSleep;
      case HomeRingKind.recovery:
        final v = d.readiness.value!;
        value = '${v.round()}';
        suffix = '%';
        frac = v / 100;
        arc = r.provisional ? p.ink3 : recoveryColor(v);
      case HomeRingKind.strain:
        final v = d.strain.value!;
        value = v.toStringAsFixed(1);
        frac = strainArc(v);
        arc = C.dialStrain;
    }
  } else if (r.calibrating) {
    frac = r.frac;
  }
  return (value, suffix, frac, arc);
}

/// The strain dial's filled share: [v] of 21, but never so short it vanishes
/// (0.2 is 1 % of the circle, which drew nothing beside a "0.2").
double strainArc(num v) => v <= 0 ? 0 : (v / 21 < .035 ? .035 : v / 21);

String dialName(HomeRingKind k, AppLocalizations? l) => switch (k) {
      HomeRingKind.sleep => l?.homeRingSleep ?? 'Sleep',
      HomeRingKind.recovery => l?.homeRingRecovery ?? 'Recovery',
      HomeRingKind.strain => l?.homeRingStrain ?? 'Strain',
    };

final _never = ValueNotifier<int>(0);

class HomeDials extends StatelessWidget {
  final HomeData d;
  final void Function(HomeRingKind) onOpen;
  final Map<HomeRingKind, GlobalKey>? keys;
  final ScrollController? scroll;
  final String? note;

  /// With [onNote] the line is a way in: the note under the dials that says
  /// why a score is missing and opens the explanation.
  final VoidCallback? onNote;

  const HomeDials({
    super.key,
    required this.d,
    required this.onOpen,
    this.keys,
    this.scroll,
    this.note,
    this.onNote,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final rings = [for (final k in kDialOrder) ringOf(k, d, l)];
    return ValueListenableBuilder<bool>(
      valueListenable: HormonalPrefs.scoresHiddenListenable,
      builder: (_, _, _) => Column(children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < rings.length; i++) ...[
            Expanded(
              child: HomeScoreDial(
                rings[i],
                d: d,
                onTap: () => onOpen(rings[i].kind),
                ringKey: keys?[rings[i].kind],
                scroll: scroll,
              ),
            ),
          ],
        ],
      ),
      if (note != null) ...[
        const SizedBox(height: S.x2),
        if (onNote == null)
          Text(note!, style: F.cap.copyWith(color: p.ink3))
        else
          Pressable(
            onTap: onNote,
            semanticLabel: note!,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: S.x4, vertical: S.x1),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Text(note!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: F.cap.copyWith(color: p.ink3)),
                ),
                const SizedBox(width: S.x1),
                Icon(LucideIcons.chevronRight, size: I.sm, color: p.ink3),
              ]),
            ),
          ),
      ],
    ]),
    );
  }
}

/// The number in a dial: the value large, its unit at half size. One widget
/// for the resting dial and the folded one, so the unit keeps its ratio to
/// the number however far the dial has shrunk.
class DialNumber extends StatelessWidget {
  final String value, suffix;
  final Color color;
  const DialNumber(this.value, this.suffix, {super.key, required this.color});

  @override
  Widget build(BuildContext c) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(value,
              style: F.homeDial.copyWith(color: color)),
          if (suffix.isNotEmpty)
            Text(suffix,
                style:
                    F.n24.copyWith(color: color, fontWeight: FontWeight.w700)),
        ],
      );
}

class HomeScoreDial extends StatelessWidget {
  final RingState r;
  final HomeData d;
  final VoidCallback onTap;
  final GlobalKey? ringKey;
  final ScrollController? scroll;

  const HomeScoreDial(
    this.r, {
    super.key,
    required this.d,
    required this.onTap,
    this.ringKey,
    this.scroll,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final (value, suffix, frac, arc) = dialFace(r, d, p);
    final name = dialName(r.kind, l);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$name. ${r.measured ? '$value$suffix' : r.value}',
      child: Column(children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: S.x16 * 2 + S.x4),
          child: FractionallySizedBox(
            widthFactor: 0.835,
            child: AspectRatio(
              key: ringKey,
              aspectRatio: 1,
              child: ListenableBuilder(
                listenable: scroll ?? _never,
                builder: (c, ring) => Opacity(
                  opacity: scroll != null && scroll!.hasClients && scroll!.offset > .5 ? 0 : 1,
                  child: ring,
                ),
                child: LayoutBuilder(builder: (c, box) {
                  final stroke = box.maxWidth * .067;
                  final target = r.kind == HomeRingKind.strain ? strainBand(d) : null;
                  return Stack(alignment: Alignment.center, children: [
                    CustomPaint(
                      size: Size.infinite,
                      painter: r.calibrating
                          ? DashedRing(frac ?? 0, p.ink3, C.homeRingTrack,
                              stroke: stroke, segments: r.need ?? 24)
                          : Ring(frac ?? 0, arc, C.homeRingTrack,
                              stroke: stroke,
                              t: animate(c, 1),
                              solid: true,
                              softEnds: true,
                              band: target?.band,
                              bandColor: Color.alphaBlend(
                                  p.ink.withValues(alpha: .24), C.homeRingTrack),
                              tick: target?.optimal,
                              tickColor: p.ink,
                              tickWidth: .26),
                    ),
                    Padding(
                      padding: EdgeInsets.all(stroke + S.x1),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: DialNumber(value, suffix,
                            color: r.provisional ? p.ink3 : p.ink),
                      ),
                    ),
                  ]);
                }),
              ),
            ),
          ),
        ),
        const SizedBox(height: S.x2),
        // One line: "RECOVE / RY" at large text reads as two words.
        FittedBox(
          fit: BoxFit.scaleDown,
          child:
              Text(name.toUpperCase(), style: F.caps.copyWith(color: p.ink)),
        ),
        if (r.provisional || r.calibrating) ...[
          const SizedBox(height: S.half),
          Text(presentationText(l, r.sub),
              textAlign: TextAlign.center,
              style: F.over.copyWith(color: p.ink3)),
        ],
      ]),
    );
  }
}

/// The one short line under the dials when none of them has a number: why,
/// in the reason text the old "not scored" card gave, or a plain default.
/// Null while at least one dial is scored.
String? noScoreNote(HomeData d, AppLocalizations? l) {
  if (RingTrio.has(d)) return null;
  final need = needMessageFromNote(d.readiness.note);
  final shortfall = need == null
      ? readinessInputShortfallNote(d.absentDiag) ??
          readinessUnstableBaselineNote(d.absentDiag?['note']?.toString())
      : null;
  return need != null
      ? (l?.homeReadinessNeedBody(need) ??
          '$need to know what normal looks like for you.')
      : shortfall ??
          whyFromNote(d.readiness.note) ??
          'Recovery scores after your next sleep';
}
