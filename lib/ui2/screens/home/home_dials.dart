import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../compute/onehz_pipeline.dart'
    show readinessInputShortfallNote, readinessUnstableBaselineNote;
import '../../../l10n/app_localizations.dart';
import '../../../models/metric.dart' show needMessageFromNote, whyFromNote;
import '../../../data/day_label.dart';
import '../../../data/db.dart' show LocalDb;
import '../../../state/app_state.dart';
import '../../../state/prefs.dart';
import '../../../l10n/presentation_text.dart';
import '../../charts.dart' show DashedRing, Ring;
import '../../grammar.dart' show Pressable;
import '../../theme.dart' show C, F, I, P, S, animate;
import '../../lucide.dart' show LucideIcons;
import '../status_overlay.dart' show runWithStatus;
import 'home_data.dart';
import 'home_get_started.dart' show PromptCard, SleepMoonPainter;
import 'home_rings.dart';

const kDialOrder = [
  HomeRingKind.sleep,
  HomeRingKind.recovery,
  HomeRingKind.strain,
];

/// The day's strain target as fractions of the dial: the recommended range
/// and its optimal, drawn exactly as on the strain screen's ring.
({(double, double) band, double optimal})? strainBand(HomeData d) {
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
        frac = v / 21;
        arc = C.dialStrain;
    }
  } else if (r.calibrating) {
    frac = r.frac;
  }
  return (value, suffix, frac, arc);
}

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
    return Column(children: [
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
      if (showSleepCard(
        recoveryState: d.recoveryState,
        endedToday: Prefs.getString(Prefs.awakeMarkedDay, '') == todayLabel(),
      )) ...[
        const SizedBox(height: S.x6),
        const _SleepCard(),
      ],
    ]);
  }
}

/// Whether Home's sleep card shows. While the night is still being read as
/// in progress it does (SLEEP DETECTED). Once the band's data has run past a
/// detected wake the state is 'provisional': the person is already up, so
/// END SLEEP would be asking about a sleep that is over, and the card goes.
/// The app also ends that night itself at the detected wake (see
/// AppState._refreshSleepNotice), so nothing is left to ask.
bool showSleepCard({required String? recoveryState, required bool endedToday}) =>
    switch (recoveryState) {
      'night_in_progress' => true,
      'provisional' => false,
      _ => false,
    };

/// While today's night is still open, Home says so on a card under the
/// dials: SLEEP DETECTED, with END SLEEP to end it now (recovery is then
/// scored as soon as the band's data catches up, instead of waiting out the
/// settle margin). Once ended, SLEEP PENDING until the scores land.
class _SleepCard extends StatefulWidget {
  const _SleepCard();

  @override
  State<_SleepCard> createState() => _SleepCardState();
}

class _SleepCardState extends State<_SleepCard> {
  // Held across Home's reloads: the card is rebuilt whenever the day
  // refreshes, and a fresh state offered END SLEEP again before recovery was
  // ready, so it had to be pressed twice. Read on every build, not once: a
  // sleep ended on Start activity's own screen (Home still under it) or added
  // by hand marks the day too, and this card must not then ask again.
  bool _endedHere = false;
  bool get _ended =>
      _endedHere || Prefs.getString(Prefs.awakeMarkedDay, '') == todayLabel();

  @override
  void initState() {
    super.initState();
    _checkSaved();
  }

  /// A night whose end is already on the record (a sleep ended by hand on
  /// Start activity, or added) is ended, whatever the day mark says: the
  /// mark alone still let END SLEEP come back (2026-12-04).
  Future<void> _checkSaved() async {
    if (_ended) return;
    try {
      final day = todayLabel();
      final o = await LocalDb.getSleepOverride(day);
      final end = (o?['offset_ts'] as num?)?.toInt();
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (end == null || end > now || !mounted) return;
      Prefs.setString(Prefs.awakeMarkedDay, day);
      setState(() => _endedHere = true);
    } catch (_) {}
  }

  Future<void> _end() async {
    final app = context.read<AppState>();
    final ok = await runWithStatus(
      context,
      working: 'Processing…',
      done: 'Success',
      doneLine: "Your sleep is being scored. We'll let you know when it's "
          'ready.',
      task: () async {
        if (!await app.markAwake()) throw StateError('no night to end');
      },
    );
    if (!mounted) return;
    if (ok) {
      setState(() => _endedHere = true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('There is no night to end yet.')));
    }
  }

  /// The x was pressed: the detected stretch is stored as discarded and the
  /// card goes at once, without waiting for Home's next read.
  bool _discarded = false;

  Future<void> _discard() async {
    final app = context.read<AppState>();
    final ok = await app.discardDetectedSleep();
    if (!mounted) return;
    if (ok) {
      setState(() => _discarded = true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('There is no detected sleep to discard.')));
    }
  }

  @override
  Widget build(BuildContext c) => _discarded
      ? const SizedBox.shrink()
      : _ended
      ? const PromptCard(
          title: 'Sleep Pending',
          body: 'Your sleep is being worked out: its score, your recovery '
              "and today's strain target. We'll let you know once it's ready.",
        )
      : PromptCard(
          title: 'Sleep Detected',
          body: 'Ready for your sleep stats? End your sleep now, or it ends '
              'on its own once you are up and about.',
          cta: 'END SLEEP',
          link: C.dialSleep,
          picture: const CustomPaint(painter: SleepMoonPainter()),
          side: S.x16 + S.x8,
          onOpen: _end,
          onClose: _discard,
          closeLabel: 'Not sleep: discard',
        );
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
        Text(name.toUpperCase(),
            textAlign: TextAlign.center,
            style: F.caps.copyWith(color: p.ink)),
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
