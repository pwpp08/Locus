// The Health tab's way in to Hormonal Insights and labs: the cycle card
// (cycle day, phase, next period), the pregnancy card (week, trimester), a
// set-up card while Hormonal Insights is off, and the labs card. Each
// redraws when a hormonal setting, a log, a pregnancy or a lab test changes.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show mapEquals;

import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../../data/hormonal_store.dart';
import '../../state/app_state.dart';
import '../../hormonal/cycle_model.dart';
import '../../hormonal/pregnancy_model.dart';
import '../screens/home_screen.dart' show go;
import '../ui2.dart';
import 'cycle_insights.dart' show CycleInsightsScreen;
import 'hi_kit.dart';
import 'hormonal_setup.dart' show openHormonalSetup;
import 'labs.dart'
    show
        LabStatusPill,
        LabsSummaryScreen,
        labColor,
        labCounts,
        latestLabValues,
        openLabUpload;
import '../../data/lab_catalogue.dart' show kLabMarkers;
import 'pregnancy.dart' show PregnancyInsightsScreen;
import '../../data/lab_status.dart' show LabStatus;

/// What the cards draw, read once per revision.
class _State {
  final HormonalSettings settings;
  final CycleModel? cycle;
  final Pregnancy? pregnancy;
  final Map<LabStatus, int> labs;
  final String? labsUpdated;
  const _State(
    this.settings,
    this.cycle,
    this.pregnancy,
    this.labs,
    this.labsUpdated,
  );
}

Future<_State> _read() async {
  final s = HormonalPrefs.settings;
  CycleModel? cycle;
  if (s.on && s.mode == 'menstruating') {
    final d = await CycleStore.days();
    cycle = CycleModel.from(
      period: d.period,
      ovulation: d.ovulation,
      hidden: s.hidden.toSet(),
      settingLength: s.cycleLength,
      phases: !contraceptionHormonal(s.contraception),
    );
  }
  final preg = s.on && s.mode != 'menstruating'
      ? await HormonalStore.current()
      : null;
  final (values, updated) = await latestLabValues();
  return _State(s, cycle, preg, labCounts(values, null), updated);
}

/// The hormonal and lab cards, each followed by the tab's card gap.
class HormonalHealthCards extends StatefulWidget {
  const HormonalHealthCards({super.key});

  @override
  State<HormonalHealthCards> createState() => _HormonalHealthCardsState();
}

class _HormonalHealthCardsState extends State<HormonalHealthCards> {
  _State? _s;

  @override
  void initState() {
    super.initState();
    _load();
    hormonalRevision.addListener(_load);
  }

  @override
  void dispose() {
    hormonalRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await _read();
      if (mounted) setState(() => _s = s);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext c) {
    final s = _s;
    if (s == null) return const SizedBox.shrink();
    // A man's profile gets no cycle or pregnancy card at all, only labs.
    final man = _isMan(c);
    final cards = <Widget>[
      if (man)
        ...const <Widget>[]
      else if (!s.settings.on)
        HormonalCard(
          title: 'HORMONAL INSIGHTS',
          semantic: 'Set up Hormonal Insights',
          onTap: () async {
            await openHormonalSetup(c);
            bumpHormonal();
          },
          child: const _Body(
            'See how your cycle or pregnancy shows up in your sleep, '
            'recovery and heart rate. Set up in a minute; everything stays '
            'on this phone.',
          ),
        )
      else if (s.settings.mode == 'menstruating')
        _cycleCard(c, s.cycle)
      else
        _pregnancyCard(c, s.settings.mode, s.pregnancy),
      _labsCard(c, s),
    ];
    return Column(
      children: [
        for (final w in cards) ...[w, const SizedBox(height: S.x4)],
      ],
    );
  }

  /// Whether the profile says man ('m' or 'male'); false with no profile or
  /// no AppState above (the renders).
  static bool _isMan(BuildContext c) {
    try {
      final sex = '${c.watch<AppState>().user?['sex'] ?? ''}'.toLowerCase();
      return sex == 'm' || sex == 'male';
    } catch (_) {
      return false;
    }
  }

  Widget _cycleCard(BuildContext c, CycleModel? m) {
    final p = P.of(c);
    final today = dayOf(dayKey(DateTime.now()));
    final cur = m?.currentCycle;
    final day = cur == null ? null : daysBetween(cur.start, today) + 1;
    final ph = m?.phaseOn(today);
    final next = m?.nextPeriod();
    String? nextText;
    if (next != null) {
      final a = daysBetween(today, next.$1), b = daysBetween(today, next.$2);
      nextText = b < 0
          ? 'Period expected, log it when it starts'
          : 'Next period in ${math.max(a, 0)}-$b days';
    }
    return HormonalCard(
      title: 'MENSTRUAL CYCLE INSIGHTS',
      semantic: 'Menstrual cycle insights',
      onTap: () => go(c, const CycleInsightsScreen()),
      child: day == null
          ? const _Body(
              'Log your last period to see your cycle day and '
              'estimated phase.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Day $day', style: HI.tour.copyWith(color: p.ink)),
                if (ph != null) ...[
                  const SizedBox(height: S.x1),
                  Text(
                    '${ph.label.toUpperCase()} PHASE',
                    style: HI.sec.copyWith(color: phaseColor(ph)),
                  ),
                ],
                if (nextText != null) ...[
                  const SizedBox(height: S.x2),
                  Text(nextText, style: HI.body.copyWith(color: p.ink2)),
                ],
                const SizedBox(height: S.x3),
                HiTicks(
                  days: math.max(m!.cycleLength, day),
                  marker: day - 1,
                  tint: (i) => phaseColor(
                    m.phaseOn(plusDays(cur!.start, i)) ?? CyclePhase.luteal,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _pregnancyCard(BuildContext c, String mode, Pregnancy? g) {
    final p = P.of(c);
    final today = dayOf(dayKey(DateTime.now()));
    if (g == null) {
      return HormonalCard(
        title: 'PREGNANCY INSIGHTS',
        semantic: 'Pregnancy insights',
        onTap: () => go(c, const PregnancyInsightsScreen()),
        child: const _Body('Add your due date to follow your pregnancy.'),
      );
    }
    final delivered = g.deliveredOn.isNotEmpty;
    final due = dayOf(g.dueOn);
    final String head, sub;
    if (delivered) {
      final w = daysBetween(dayOf(g.deliveredOn), today) ~/ 7 + 1;
      head = 'Postpartum week $w';
      sub = 'Recovering after delivery';
    } else {
      final w = pregnancyWeek(due, today);
      head = 'Week $w';
      sub =
          '${trimesterOrdinal(trimesterOf(w)).toUpperCase()} TRIMESTER · '
          '${weeksRemaining(due, today)} weeks remaining';
    }
    return HormonalCard(
      title: delivered ? 'POSTPARTUM INSIGHTS' : 'PREGNANCY INSIGHTS',
      semantic: delivered ? 'Postpartum insights' : 'Pregnancy insights',
      onTap: () => go(c, const PregnancyInsightsScreen()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(head, style: HI.tour.copyWith(color: p.ink)),
          const SizedBox(height: S.x1),
          Text(sub, style: HI.sec.copyWith(color: p.ink2)),
        ],
      ),
    );
  }

  Widget _labsCard(BuildContext c, _State s) {
    final tested = s.labs.entries
        .where((e) => e.key != LabStatus.noData)
        .fold<int>(0, (a, e) => a + e.value);
    if (tested == 0) return const LabsEmptyCard();
    return HormonalCard(
      title: 'LABS',
      semantic: 'Labs summary',
      onTap: () => go(c, const LabsSummaryScreen()),
      child: LabsCardBody(
        counts: s.labs,
        tested: tested,
        total: kLabMarkers.length,
        updated: s.labsUpdated == null ? null : _usDate(s.labsUpdated!),
      ),
    );
  }
}

/// "Sep 15, 2025".
String _usDate(String key) {
  final d = dayOf(key);
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${m[d.month - 1]} ${d.day}, ${d.year}';
}

/// The labs card's inside: the three statuses with their counts and the
/// last test's date on the left, the ring with "tested/total" on the right.
/// Measured off the reference card (Whoop/refs/labs).
class LabsCardBody extends StatelessWidget {
  final Map<LabStatus, int> counts;
  final int tested, total;
  final String? updated;
  const LabsCardBody({
    super.key,
    required this.counts,
    required this.tested,
    required this.total,
    this.updated,
  });

  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.only(top: S.x1),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final st in const [
                LabStatus.optimal,
                LabStatus.sufficient,
                LabStatus.outOfRange,
              ]) ...[
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      Expanded(child: LabStatusPill(st, large: true)),
                      const SizedBox(width: S.x2),
                      Text(
                        '${counts[st] ?? 0}',
                        textScaler: TextScaler.noScaling,
                        style: HI.labCount.copyWith(color: DC.pure),
                      ),
                    ],
                  ),
                ),
              ],
              if (updated != null) ...[
                const SizedBox(height: S.x1),
                Text(
                  'Last updated: $updated',
                  style: HI.cardBody.copyWith(color: DC.ink2),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: S.x8),
        LabTickRing(counts: counts, tested: tested, total: total),
      ],
    ),
  );
}

/// The labs card's ring: a circle of square-ended ticks, each status's share
/// in its colour (optimal from the top, clockwise, then sufficient, then out
/// of range closing on the top), each tick fading inward, "tested/total"
/// inside.
class LabTickRing extends StatelessWidget {
  final Map<LabStatus, int> counts;
  final int tested, total;
  final double size;
  const LabTickRing({
    super.key,
    required this.counts,
    required this.tested,
    required this.total,
    this.size = 142,
  });

  @override
  Widget build(BuildContext c) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _TickRingPainter(counts, tested),
      child: Padding(
        padding: const EdgeInsets.all(S.x6 + S.x1),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$tested/$total',
                textScaler: TextScaler.noScaling,
                style: HI.labRing.copyWith(color: DC.pure, height: 1.05),
              ),
              Text(
                'BIOMARKERS',
                textScaler: TextScaler.noScaling,
                style: HI.labRingCaps.copyWith(color: DC.ink2),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The ticks' colours, [n] of them clockwise from the top.
List<Color> _tickColors(Map<LabStatus, int> counts, int tested, int n) {
  final colors = <Color>[];
  if (tested > 0) {
    for (final st in const [
      LabStatus.optimal,
      LabStatus.sufficient,
      LabStatus.outOfRange,
    ]) {
      final k = ((counts[st] ?? 0) / tested * n).round();
      for (var i = 0; i < k && colors.length < n; i++) {
        colors.add(labColor(st));
      }
    }
  }
  while (colors.length < n) {
    colors.add(colors.isEmpty ? HI.art : colors.last);
  }
  return colors;
}

/// One square-ended tick from radius [r0] to [r1] at angle [a], bright at
/// the rim and fading toward the centre.
void _tick(Canvas canvas, Offset o, double a, double r0, double r1,
    double w, Color color) {
  final p0 = o + Offset(math.cos(a) * r0, math.sin(a) * r0);
  final p1 = o + Offset(math.cos(a) * r1, math.sin(a) * r1);
  canvas.drawLine(
    p0,
    p1,
    Paint()
      ..strokeWidth = w
      ..strokeCap = StrokeCap.butt
      ..shader = ui.Gradient.linear(p0, p1, [
        color.withValues(alpha: .28),
        color.withValues(alpha: .85),
        color,
      ], const [0, .45, 1]),
  );
}

class _TickRingPainter extends CustomPainter {
  final Map<LabStatus, int> counts;
  final int tested;
  _TickRingPainter(this.counts, this.tested);

  @override
  void paint(Canvas canvas, Size s) {
    const n = 90;
    final o = s.center(Offset.zero);
    final r1 = s.width / 2, r0 = r1 - s.width * .105;
    // The dark well the ticks fade into.
    canvas.drawCircle(
      o,
      r0,
      Paint()
        ..shader = ui.Gradient.radial(o, r0, [
          Colors.transparent,
          HI.labWell,
        ], const [.7, 1]),
    );
    final colors = _tickColors(counts, tested, n);
    final w = 2 * math.pi * r1 / n * .52;
    for (var i = 0; i < n; i++) {
      final a = -math.pi / 2 + (i + .5) * 2 * math.pi / n;
      _tick(canvas, o, a, r0, r1, w, colors[i]);
    }
  }

  @override
  bool shouldRepaint(_TickRingPainter o) =>
      o.tested != tested || !mapEquals(o.counts, counts);
}

/// No results yet: a heading, then a card that says what labs do here and
/// opens the upload. Measured off the reference (Whoop/refs/labs): a one-line
/// title, three lines of body beside the ring picture, and a low square
/// button across the card.
class LabsEmptyCard extends StatelessWidget {
  const LabsEmptyCard({super.key});

  @override
  Widget build(BuildContext c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: S.x1, bottom: S.x4),
        child: Text('Labs', style: HI.big.copyWith(color: DC.pure)),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x4),
        decoration: const BoxDecoration(
          color: HM.card,
          borderRadius: BorderRadius.all(Radius.circular(HT.radius)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: S.x3, right: HI.labsArtRoom),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Track Your Health Over Time',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: HI.cardHead.copyWith(color: DC.pure),
                      ),
                      const SizedBox(height: S.x2),
                      Text(
                        'Add your blood test results and follow them next '
                        'to your sleep and recovery.',
                        style: HI.cardBody.copyWith(color: DC.ink2),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  top: 0,
                  right: 0,
                  child: ExcludeSemantics(child: LabsArt(size: 100)),
                ),
              ],
            ),
            const SizedBox(height: S.x5),
            Pressable(
              semanticLabel: 'Upload lab results',
              onTap: () => openLabUpload(c),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: HI.post,
                  borderRadius: BorderRadius.all(Radius.circular(7)),
                ),
                child: Text(
                  'UPLOAD LAB RESULTS',
                  maxLines: 1,
                  style: HI.cardBtn.copyWith(color: DC.pure),
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// The labs empty state's picture: a ring of ticks seen at a slant, mostly
/// optimal with a few sufficient and out of range at the top left, around a
/// tilted test tube with flecks floating beside it.
class LabsArt extends StatelessWidget {
  final double size;
  const LabsArt({super.key, this.size = 88});

  @override
  Widget build(BuildContext c) => SizedBox(
    width: size * .86,
    height: size,
    child: CustomPaint(painter: _LabsArtPainter()),
  );
}

class _LabsArtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final o = s.center(Offset.zero);
    final rx = s.width / 2, ry = s.height / 2;
    const n = 64;
    for (var i = 0; i < n; i++) {
      final t = -math.pi / 2 + (i + .5) * 2 * math.pi / n;
      // Out of range just left of the top, sufficient below it.
      final k = (i + n) % n;
      final color = k >= n - 5
          ? labColor(LabStatus.outOfRange)
          : k >= n - 15
          ? labColor(LabStatus.sufficient)
          : labColor(LabStatus.optimal);
      final dir = Offset(math.cos(t), math.sin(t));
      final p1 = o + Offset(dir.dx * rx, dir.dy * ry);
      final p0 = o + Offset(dir.dx * (rx - 7), dir.dy * (ry - 8));
      canvas.drawLine(
        p0,
        p1,
        Paint()
          ..color = color
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.butt,
      );
    }
    // The tube: top to the upper right, its dark cap, the glass and a
    // highlight down one side.
    canvas.save();
    canvas.translate(o.dx + s.width * .02, o.dy + s.height * .02);
    canvas.rotate(.48);
    final len = s.height * .56, w = s.width * .15;
    final glass = RRect.fromRectAndCorners(
      Rect.fromLTWH(-w / 2, -len / 2 + w * .5, w, len - w * .5),
      bottomLeft: Radius.circular(w / 2),
      bottomRight: Radius.circular(w / 2),
    );
    canvas.drawRRect(
      glass,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(-w / 2, 0),
          Offset(w / 2, 0),
          HI.tubeGlass,
          const [0, .45, 1],
        ),
    );
    canvas.drawLine(
      Offset(-w * .18, -len / 2 + w * 1.1),
      Offset(-w * .18, len / 2 - w * .7),
      Paint()
        ..color = HI.tubeShine
        ..strokeWidth = w * .14
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(-w * .62, -len / 2 - w * .1, w * 1.24, w * .75),
        Radius.circular(w * .3),
      ),
      Paint()..color = HI.tubeCap,
    );
    canvas.restore();
    // The flecks, left of the tube.
    final flecks = <(double, double, double, Color)>[
      (.30, .30, 1.6, labColor(LabStatus.sufficient)),
      (.24, .48, 1.3, HI.fleckPale),
      (.38, .40, 1.1, labColor(LabStatus.optimal)),
      (.70, .36, 1.2, HI.fleckPale),
      (.62, .62, 1.6, labColor(LabStatus.optimal)),
      (.34, .62, 1.0, labColor(LabStatus.sufficient)),
      (.74, .54, 1.0, HI.fleckWhite),
      (.46, .24, 1.0, HI.fleckWhite),
    ];
    for (final (x, y, r, c) in flecks) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(s.width * x, s.height * y),
          width: r * 2.4,
          height: r * 1.6,
        ),
        Paint()..color = c,
      );
    }
  }

  @override
  bool shouldRepaint(_LabsArtPainter o) => false;
}

class _Body extends StatelessWidget {
  final String text;
  const _Body(this.text);

  @override
  Widget build(BuildContext c) =>
      Text(text, style: F.dBody.copyWith(color: DC.ink2));
}

/// A Health-tab card, drawn like the tab's own: kicker title with a chevron,
/// then [child].
class HormonalCard extends StatelessWidget {
  final String title, semantic;
  final VoidCallback? onTap;
  final Widget child;
  const HormonalCard({
    super.key,
    required this.title,
    required this.semantic,
    required this.child,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) => Pressable(
    semanticLabel: semantic,
    onTap: onTap,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        HT.padX,
        HT.padTop,
        HT.padX - S.x1 - S.hair,
        HT.padBottom,
      ),
      decoration: const BoxDecoration(
        color: HM.card,
        borderRadius: BorderRadius.all(Radius.circular(HT.radius)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: HT.vitalIcon,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HM.kicker.copyWith(color: DC.pure),
                  ),
                ),
                const Icon(
                  LucideIcons.chevronRight,
                  size: I.md,
                  color: HM.dash,
                ),
              ],
            ),
          ),
          const SizedBox(height: S.x4),
          Padding(
            padding: const EdgeInsets.only(right: S.x1 + S.hair),
            child: child,
          ),
        ],
      ),
    ),
  );
}
