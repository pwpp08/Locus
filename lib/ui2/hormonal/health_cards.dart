// The Health tab's way in to Hormonal Insights and labs: the cycle card
// (cycle day, phase, next period), the pregnancy card (week, trimester), a
// set-up card while Hormonal Insights is off, and the labs card. Each
// redraws when a hormonal setting, a log, a pregnancy or a lab test changes.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/hormonal_store.dart';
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
    final cards = <Widget>[
      if (!s.settings.on)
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
  Widget build(BuildContext c) => Row(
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
              Row(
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
              const SizedBox(height: S.x4),
            ],
            if (updated != null)
              Text(
                'Last updated: $updated',
                style: F.dBody.copyWith(color: DC.ink2),
              ),
          ],
        ),
      ),
      const SizedBox(width: S.x6),
      LabTickRing(counts: counts, tested: tested, total: total),
    ],
  );
}

/// The labs card's ring: a circle of ticks, each status's share in its
/// colour (optimal from the top, clockwise), "tested/total" inside.
class LabTickRing extends StatelessWidget {
  final Map<LabStatus, int> counts;
  final int tested, total;
  final double size;
  const LabTickRing({
    super.key,
    required this.counts,
    required this.tested,
    required this.total,
    this.size = 136,
  });

  @override
  Widget build(BuildContext c) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _TickRingPainter(counts, tested),
      child: Padding(
        padding: const EdgeInsets.all(S.x6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$tested/$total',
                style: HI.labRing.copyWith(color: DC.pure),
              ),
              const SizedBox(height: S.x1),
              Text(
                'BIOMARKERS',
                style: HI.labRingCaps.copyWith(color: DC.ink2),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TickRingPainter extends CustomPainter {
  final Map<LabStatus, int> counts;
  final int tested;
  _TickRingPainter(this.counts, this.tested);

  @override
  void paint(Canvas canvas, Size s) {
    const n = 72;
    final o = s.center(Offset.zero);
    final r0 = s.width / 2 - 11, r1 = s.width / 2 - 2;
    // Clockwise from the top: optimal, then out of range, then sufficient
    // closing the circle, as the reference draws it.
    final order = [
      LabStatus.optimal,
      LabStatus.outOfRange,
      LabStatus.sufficient,
    ];
    final colors = <Color>[];
    if (tested > 0) {
      for (final st in order) {
        final k = ((counts[st] ?? 0) / tested * n).round();
        for (var i = 0; i < k && colors.length < n; i++) {
          colors.add(labColor(st));
        }
      }
    }
    while (colors.length < n) {
      colors.add(colors.isEmpty ? HI.art : colors.last);
    }
    for (var i = 0; i < n; i++) {
      final a = -math.pi / 2 + i * 2 * math.pi / n;
      canvas.drawLine(
        o + Offset(math.cos(a) * r0, math.sin(a) * r0),
        o + Offset(math.cos(a) * r1, math.sin(a) * r1),
        Paint()
          ..color = colors[i]
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_TickRingPainter o) => true;
}

/// No results yet: a heading, then a card that says what labs do here and
/// opens the upload.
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
        padding: const EdgeInsets.fromLTRB(
          HT.padX,
          HT.padTop,
          HT.padX,
          HT.padBottom,
        ),
        decoration: const BoxDecoration(
          color: HM.card,
          borderRadius: BorderRadius.all(Radius.circular(HT.radius)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Track Your Health Over Time',
                        style: HI.cardHead.copyWith(color: DC.pure),
                      ),
                      const SizedBox(height: S.x2),
                      Text(
                        'Add results from your blood tests to follow your '
                        'biomarkers next to your sleep, recovery and strain.',
                        style: F.dBody.copyWith(color: DC.ink2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: S.x4),
                const ExcludeSemantics(child: LabsArt(size: 120)),
              ],
            ),
            const SizedBox(height: S.x6),
            HiButton(
              'Upload lab results',
              filled: true,
              fill: HI.post,
              square: true,
              onTap: () => openLabUpload(c),
            ),
          ],
        ),
      ),
    ],
  );
}

/// A ring of ticks, mostly optimal with a few sufficient and out-of-range,
/// around a test tube: the labs empty state's picture.
class LabsArt extends StatelessWidget {
  final double size;
  const LabsArt({super.key, this.size = 120});

  @override
  Widget build(BuildContext c) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _LabsArtPainter(),
      child: Center(
        child: Transform.rotate(
          angle: .5,
          child: Icon(LucideIcons.testTube, size: size * .42, color: DC.ink2),
        ),
      ),
    ),
  );
}

class _LabsArtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    const n = 64;
    final o = s.center(Offset.zero);
    final r0 = s.width / 2 - 12, r1 = s.width / 2 - 2;
    for (var i = 0; i < n; i++) {
      final a = -math.pi / 2 + i * 2 * math.pi / n;
      final color = i >= n - 10 && i < n - 6
          ? labColor(LabStatus.outOfRange)
          : i >= n - 18 && i < n - 10
          ? labColor(LabStatus.sufficient)
          : labColor(LabStatus.optimal);
      canvas.drawLine(
        o + Offset(math.cos(a) * r0, math.sin(a) * r0),
        o + Offset(math.cos(a) * r1, math.sin(a) * r1),
        Paint()
          ..color = color
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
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
