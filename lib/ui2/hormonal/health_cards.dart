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
import 'labs.dart' show LabsSummaryScreen, labCounts, latestLabValues;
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
    final p = P.of(c);
    final total = s.labs.entries
        .where((e) => e.key != LabStatus.noData)
        .fold<int>(0, (a, e) => a + e.value);
    return HormonalCard(
      title: 'LABS',
      semantic: 'Labs summary',
      onTap: () => go(c, const LabsSummaryScreen()),
      child: total == 0
          ? const _Body(
              'Upload results from past blood tests to track your '
              'biomarkers over time.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$total biomarkers',
                  style: HI.tour.copyWith(color: p.ink),
                ),
                const SizedBox(height: S.x1),
                Text(
                  '${s.labs[LabStatus.outOfRange] ?? 0} out of range'
                  '${s.labsUpdated == null ? '' : ' · ${s.labsUpdated}'}',
                  style: HI.body.copyWith(color: p.ink2),
                ),
              ],
            ),
    );
  }
}

class _Body extends StatelessWidget {
  final String text;
  const _Body(this.text);

  @override
  Widget build(BuildContext c) =>
      Text(text, style: HI.body.copyWith(color: P.of(c).ink2));
}

/// A Health-tab card: tracked-capital title with a chevron, then [child].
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
      padding: const EdgeInsets.all(S.x4),
      decoration: const BoxDecoration(color: HI.row, borderRadius: R.rXl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: HI.sec.copyWith(color: P.of(c).ink),
                ),
              ),
              Icon(LucideIcons.chevronRight, size: I.md, color: P.of(c).ink2),
            ],
          ),
          const SizedBox(height: S.x3),
          child,
        ],
      ),
    ),
  );
}
