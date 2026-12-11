// MENSTRUAL CYCLE INSIGHTS: the cycle day and phase, the month in phase
// bands with the + menu (ADD PERIOD / ADD OVULATION / ADD SYMPTOMS), the day's
// Cycle Journal, Trends & Patterns, Your Typical Cycle, Your Cycles, Your
// Symptoms, the phase guidance card and the privacy note; and PHASE
// GUIDANCE itself.
//
// Phases past the period are ESTIMATES from the logged dates (ovulation is
// the logged day, or 14 days before the expected next period); they are
// drawn as such and never offered as a fertile window or as contraception.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/hormonal_store.dart';
import '../../hormonal/cycle_data.dart';
import '../../hormonal/cycle_model.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../screens/coach.dart' show openCoachSheet;
import '../screens/home_screen.dart' show go;
import '../screens/plus_menu.dart' show showAnchoredMenu;
import '../ui2.dart';
import 'cycle_log.dart';
import 'hi_kit.dart';
import 'hormonal_settings.dart';

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

Color washOf(CyclePhase? p) => switch (p) {
      CyclePhase.menstrual => HI.menstrualTop,
      CyclePhase.ovulatory => HI.ovulatoryTop,
      _ => HI.cycleTop,
    };

class CycleInsightsScreen extends StatefulWidget {
  const CycleInsightsScreen({super.key});

  @override
  State<CycleInsightsScreen> createState() => _CycleInsightsScreenState();
}

class _CycleInsightsScreenState extends State<CycleInsightsScreen> {
  CycleData? _d;
  late DateTime _month = DateTime(_today().year, _today().month);
  late DateTime _day = _today();
  var _metric = CycleMetric.skinTemp;
  var _three = false;
  final _plusKey = GlobalKey();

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
    final d = await CycleData.load();
    if (mounted) setState(() => _d = d);
  }

  Future<void> _plus() async {
    final box = _plusKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final i = await showAnchoredMenu<int>(context, rect, const [
      (0, LucideIcons.plus, 'Add period'),
      (1, LucideIcons.plus, 'Add ovulation'),
      (2, LucideIcons.plus, 'Add symptoms'),
    ]);
    if (!mounted || i == null) return;
    switch (i) {
      case 0:
        await CycleStore.addPeriodDay(dayKey(_day));
        bumpHormonal();
        if (mounted) await showHiSaved(context);
      case 1:
        await CycleStore.setOvulation(dayKey(_day), true);
        bumpHormonal();
        if (mounted) await showHiSaved(context);
      default:
        await Navigator.of(context).push(themedRoute(
            (_) => CycleSymptomsScreen(day: _day),
            name: 'CycleSymptomsScreen'));
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final d = _d;
    final today = _today();
    final m = d?.model;
    final day = m?.cycleDay(today);
    final phase = m?.phaseOn(today);
    final next = m?.nextPeriod();
    String? sub;
    if (m != null && next != null) {
      final a = daysBetween(today, next.$1), b = daysBetween(today, next.$2);
      sub = a <= 0 && b >= 0
          ? 'Possible Period Start'
          : b < 0
              ? 'Period expected — log it when it starts'
              : 'Next period in: ${math.max(a, 0)}-$b days';
    }
    return HiPage(
      title: 'Menstrual Cycle Insights',
      wash: washOf(phase),
      trailing: SwBarButton(LucideIcons.settings, 'Settings',
          onTap: () => go(c, const HormonalSettingsScreen())),
      body: d == null
          ? const SizedBox()
          : ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x12),
              children: [
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(day == null ? 'No cycle yet' : 'Cycle Day $day',
                      style: HI.h1.copyWith(color: p.ink)),
                  if (phase != null) ...[
                    Container(
                        width: S.hair,
                        height: S.x6,
                        margin: const EdgeInsets.symmetric(horizontal: S.x2),
                        color: HI.rule),
                    Text('${phase.label} Phase',
                        style: HI.h1.copyWith(color: phaseColor(phase))),
                  ],
                ]),
                const SizedBox(height: S.x1),
                Text(
                    sub ??
                        (day == null
                            ? 'Log your period to see your cycle.'
                            : ''),
                    style: F.stNote.copyWith(color: p.ink2)),
                const SizedBox(height: S.x6),
                Row(children: [
                  Expanded(
                    child: _MonthNav(
                      month: _month,
                      onShift: (s) => setState(
                          () => _month = DateTime(_month.year, _month.month + s)),
                    ),
                  ),
                  Pressable(
                    key: _plusKey,
                    onTap: _plus,
                    semanticLabel: 'Add',
                    child: Container(
                      width: S.x10 + S.x1,
                      height: S.x10 + S.x1,
                      decoration: BoxDecoration(
                          color: p.ink, borderRadius: R.rLg),
                      child: Icon(LucideIcons.plus,
                          size: I.lg, color: HI.onLavender),
                    ),
                  ),
                ]),
                const SizedBox(height: S.x3),
                _CycleMonth(
                  data: d,
                  month: _month,
                  selected: _day,
                  onDay: (x) => setState(() => _day = x),
                ),
                const SizedBox(height: S.x4),
                const _Legend(),
                const SizedBox(height: S.x8),
                Row(children: [
                  Expanded(
                    child: Text(
                        _day == today
                            ? 'Cycle Journal'
                            : '${_day.day} ${shortMonth(_day.month)} ${_day.year}',
                        style: HI.big.copyWith(color: p.ink)),
                  ),
                  Text(
                      '${kWeekdays[_day.weekday - 1]}, ${shortMonth(_day.month)} '
                      '${_day.day}',
                      style: F.stNote.copyWith(color: p.ink2)),
                ]),
                const SizedBox(height: S.x4),
                _Journal(data: d, day: _day),
                const SizedBox(height: S.x8),
                Container(height: S.hair, color: HI.rule),
                const SizedBox(height: S.x8),
                Text('Trends & Patterns',
                    style: HI.big.copyWith(color: p.ink)),
                const SizedBox(height: S.x4),
                SizedBox(
                  height: S.x10,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final mm in CycleMetric.values) ...[
                        HiChip(mm.label,
                            caps: true,
                            on: _metric == mm,
                            lead: Icon(switch (mm) {
                              CycleMetric.skinTemp => LucideIcons.thermometer,
                              CycleMetric.rhr => LucideIcons.heart,
                              CycleMetric.hrv => LucideIcons.activity,
                              CycleMetric.recovery => LucideIcons.gauge,
                            }),
                            onTap: () => setState(() => _metric = mm)),
                        const SizedBox(width: S.x2),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: S.x4),
                _Trends(data: d, metric: _metric, three: _three),
                const SizedBox(height: S.x4),
                HiSegments(
                    labels: const ['Current', 'Last 3 Months'],
                    at: _three ? 1 : 0,
                    onChanged: (i) => setState(() => _three = i == 1)),
                const SizedBox(height: S.x4),
                Text(phaseTrendNote(phase),
                    style: HI.body.copyWith(color: p.ink2)),
                const SizedBox(height: S.x6),
                _Typical(model: d.model),
                const SizedBox(height: S.x4),
                _CyclesCard(model: d.model),
                const SizedBox(height: S.x4),
                _SymptomsCard(data: d),
                if (phase != null) ...[
                  const SizedBox(height: S.x4),
                  HiCard(
                    onTap: () => go(c, PhaseGuidanceScreen(phase: phase)),
                    semanticLabel: '${phase.label} phase guidance',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        HiCardTitle('${phase.label} Phase Guidance',
                            chevron: true),
                        const SizedBox(height: S.x5),
                        SizedBox(
                            height: 180, child: PhaseBoxes(selected: phase)),
                        const SizedBox(height: S.x5),
                        Text(kPhaseGuide[phase]!.lead,
                            style: HI.body.copyWith(color: p.ink2)),
                        const SizedBox(height: S.x5),
                        PhaseTolerances(phase: phase),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: S.x8),
                HiCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('You Control Your Data',
                          style: HI.rowText.copyWith(color: p.ink)),
                      const SizedBox(height: S.x3),
                      Text(
                          'Your cycle data stays on this phone. You can '
                          'access or erase your personal data at any time.',
                          style: F.stNote.copyWith(color: p.ink2)),
                      const SizedBox(height: S.x6),
                      Text('Our Commitment to Privacy',
                          style: HI.rowText.copyWith(color: p.ink)),
                      const SizedBox(height: S.x3),
                      Text(
                          'Nothing you log here is uploaded. Phases and '
                          'predictions are worked out on this phone from the '
                          'dates you log and your own measurements. They are '
                          'estimates, not a fertility or contraception tool.',
                          style: F.stNote.copyWith(color: p.ink2)),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _MonthNav extends StatelessWidget {
  final DateTime month;
  final ValueChanged<int> onShift;
  const _MonthNav({required this.month, required this.onShift});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final now = _today();
    final last = month.year == now.year && month.month == now.month;
    return Row(children: [
      Pressable(
        onTap: () => onShift(-1),
        semanticLabel: 'Previous month',
        child: Icon(LucideIcons.chevronLeft, size: I.lg, color: p.ink),
      ),
      const SizedBox(width: S.x3),
      Text(kMonths[month.month - 1].toUpperCase(),
          style: HI.btn.copyWith(color: p.ink)),
      const SizedBox(width: S.x3),
      Pressable(
        onTap: last ? null : () => onShift(1),
        semanticLabel: 'Next month',
        child: Icon(LucideIcons.chevronRight,
            size: I.lg, color: p.ink.withValues(alpha: last ? .3 : 1)),
      ),
    ]);
  }
}

/// The month in weeks: each day on its phase's band, the logged period days
/// as coral discs, the possible start as dashed rings, today and the chosen
/// day ringed, and a dot under each day with symptoms.
class _CycleMonth extends StatelessWidget {
  final CycleData data;
  final DateTime month, selected;
  final ValueChanged<DateTime> onDay;
  const _CycleMonth(
      {required this.data,
      required this.month,
      required this.selected,
      required this.onDay});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final m = data.model;
    final today = _today();
    final first = DateTime(month.year, month.month);
    final lead = first.weekday % 7; // Sunday first
    final days = DateTime(month.year, month.month + 1, 0).day;
    final next = m.nextPeriod();
    final cur = m.currentCycle;
    // Phases run to the end of the expected cycle, no further.
    final horizon = cur == null
        ? today
        : plusDays(cur.start, math.max(m.cycleLength, daysBetween(cur.start, today) + 1) - 1);
    CyclePhase? phaseOf(DateTime x) {
      if (m.cycles.isEmpty || x.isBefore(m.cycles.first.start)) return null;
      if (x.isAfter(horizon)) return null;
      return m.phaseOn(x) ?? CyclePhase.follicular;
    }

    final rows = <Widget>[];
    for (var w = 0; w * 7 < lead + days; w++) {
      final cells = <Widget>[];
      for (var k = 0; k < 7; k++) {
        final n = w * 7 + k - lead + 1;
        if (n < 1 || n > days) {
          cells.add(const Expanded(child: SizedBox()));
          continue;
        }
        final x = DateTime(month.year, month.month, n);
        final ph = phaseOf(x);
        final prev = k == 0 || n == 1 ? null : phaseOf(plusDays(x, -1));
        final nxt = k == 6 || n == days ? null : phaseOf(plusDays(x, 1));
        final logged = m.periodDays.contains(dayKey(x));
        final possible = next != null &&
            !x.isBefore(next.$1) &&
            !x.isAfter(next.$2) &&
            !logged;
        final log = data.logs[dayKey(x)];
        final symptoms = log != null && log.symptoms.isNotEmpty;
        final ring = x == selected || x == today;
        final band = ph == null ? null : phaseColor(ph);
        final startRound = ph != null && prev != ph;
        final endRound = ph != null && nxt != ph;
        cells.add(Expanded(
          child: Pressable(
            onTap: x.isAfter(today) ? null : () => onDay(x),
            semanticLabel: '${kMonths[month.month - 1]} $n',
            child: SizedBox(
              height: 62,
              child: Column(children: [
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: Stack(alignment: Alignment.center, children: [
                    if (band != null)
                      Positioned(
                        left: startRound ? S.x1 : 0,
                        right: endRound ? S.x1 : 0,
                        top: 6,
                        bottom: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: band.withValues(
                                alpha: x.isAfter(today) ? .45 : 1),
                            borderRadius: BorderRadius.horizontal(
                              left: Radius.circular(startRound ? 17 : 0),
                              right: Radius.circular(endRound ? 17 : 0),
                            ),
                          ),
                        ),
                      ),
                    if (logged)
                      Container(
                        width: 30,
                        height: 30,
                        decoration: const BoxDecoration(
                            color: HI.menstrual, shape: BoxShape.circle),
                      ),
                    if (possible)
                      const SizedBox.square(
                        dimension: 30,
                        child: CustomPaint(painter: _DashRing(HI.menstrual)),
                      ),
                    if (ring)
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: p.ink.withValues(
                                  alpha: x == selected ? 1 : .55),
                              width: 1.5),
                        ),
                      ),
                    Text('$n',
                        style: HI.day.copyWith(
                            color: band != null || logged
                                ? HI.onLavender
                                : p.ink.withValues(
                                    alpha: x.isAfter(today) ? .5 : 1))),
                  ]),
                ),
                if (symptoms)
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(top: S.half),
                    decoration:
                        BoxDecoration(color: p.ink, shape: BoxShape.circle),
                  ),
              ]),
            ),
          ),
        ));
      }
      rows.add(Row(children: cells));
    }
    const days7 = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    return Column(children: [
      Row(children: [
        for (final w in days7)
          Expanded(
            child: Center(
              child: Text(w.toUpperCase(),
                  style: HI.sec.copyWith(color: p.ink2)),
            ),
          ),
      ]),
      const SizedBox(height: S.x2),
      ...rows,
    ]);
  }
}

class _DashRing extends CustomPainter {
  final Color color;
  const _DashRing(this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final r = s.width / 2 - 1;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    const n = 14;
    for (var i = 0; i < n; i++) {
      final a = i * 2 * math.pi / n;
      canvas.drawArc(Rect.fromCircle(center: s.center(Offset.zero), radius: r),
          a, math.pi / n * .9, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashRing o) => o.color != color;
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget item(Widget mark, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            const SizedBox(width: S.x2),
            Text(label, style: F.stNote.copyWith(color: p.ink2)),
          ],
        );
    Widget pill(Color color) => Container(
        width: S.x5,
        height: S.x2 + S.half,
        decoration: BoxDecoration(color: color, borderRadius: R.rPill));
    return Wrap(spacing: S.x4, runSpacing: S.x3, children: [
      for (final ph in CyclePhase.values) item(pill(phaseColor(ph)), ph.label),
      item(
          Container(
              width: S.x2,
              height: S.x2,
              decoration: BoxDecoration(color: p.ink, shape: BoxShape.circle)),
          'Symptoms'),
      item(
          const SizedBox.square(
              dimension: S.x3,
              child: CustomPaint(painter: _DashRing(HI.menstrual))),
          'Possible Period Start'),
    ]);
  }
}

/// The chosen day's Symptoms / Period / Ovulation rows.
class _Journal extends StatelessWidget {
  final CycleData data;
  final DateTime day;
  const _Journal({required this.data, required this.day});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final key = dayKey(day);
    final log = data.logs[key];
    final period = data.model.periodDays.contains(key);
    final ovulation = data.model.ovulationDays.contains(key);
    final symptoms = [
      if (log?.flow != null)
        kFlows.firstWhere((f) => f.$1 == log!.flow, orElse: () => ('', '')).$2,
      if (log?.mucus != null)
        kMucus
            .firstWhere((f) => f.$1 == log!.mucus, orElse: () => ('', '', ''))
            .$2,
      ...?log?.symptoms,
    ].where((s) => s.isNotEmpty).toList();
    Widget row(String label, String? value, bool on, VoidCallback onTap) =>
        Pressable(
          onTap: onTap,
          semanticLabel: label,
          child: SizedBox(
            height: S.x16,
            child: Row(children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: HI.rowText.copyWith(color: p.ink)),
                    if (value != null)
                      Text(value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HI.rowSub.copyWith(color: p.ink2)),
                  ],
                ),
              ),
              Icon(on ? LucideIcons.check : LucideIcons.plus,
                  size: I.lg, color: on ? HI.menstrual : p.ink),
            ]),
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.x4),
      decoration: const BoxDecoration(color: HI.card, borderRadius: R.rXl),
      child: Column(children: [
        row('Symptoms', symptoms.isEmpty ? null : symptoms.join(', '),
            false, () {
          Navigator.of(c).push(themedRoute(
              (_) => CycleSymptomsScreen(day: day),
              name: 'CycleSymptomsScreen'));
        }),
        Container(height: S.hair, color: HI.rule),
        row('Period', period ? 'Logged' : null, period, () async {
          final now = await CycleStore.days();
          final next = {...now.period};
          period ? next.remove(key) : next.add(key);
          await CycleStore.setPeriodDays(next);
          bumpHormonal();
        }),
        Container(height: S.hair, color: HI.rule),
        row('Ovulation', ovulation ? 'Logged' : null, ovulation, () async {
          await CycleStore.setOvulation(key, !ovulation);
          bumpHormonal();
        }),
      ]),
    );
  }
}

/// What the biometrics usually do in [p] (general physiology, not a reading
/// of this person's data).
String phaseTrendNote(CyclePhase? p) => switch (p) {
      CyclePhase.menstrual => 'During the menstrual phase, skin temperature '
          'and resting heart rate usually fall back toward baseline as '
          'progesterone drops, and heart rate variability begins to recover.',
      CyclePhase.ovulatory => 'Around ovulation, skin temperature usually '
          'begins to rise and heart rate variability starts to ease down from '
          'its follicular high.',
      CyclePhase.luteal => 'During the luteal phase, skin temperature and '
          'resting heart rate are typically above baseline, while heart rate '
          'variability is below it.',
      CyclePhase.follicular => 'During the follicular phase, heart rate '
          'variability is typically above baseline, while skin temperature '
          'and resting heart rate are below baseline.',
      null => 'Under hormonal contraception there is no ovulation to mark '
          'phases, so the chart shows your measurements across each cycle '
          'without phase estimates.',
    };

/// Bars of the metric against the person's own baseline: by cycle day for
/// the current cycle, by date for the last three months. Expected Trend is
/// the average of their own previous cycles by cycle day.
class _Trends extends StatelessWidget {
  final CycleData data;
  final CycleMetric metric;
  final bool three;
  const _Trends(
      {required this.data, required this.metric, required this.three});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final m = data.model;
    final raw = data.metrics[metric] ?? const {};
    final today = _today();
    // The baseline: the median over everything loaded (skin temperature is
    // already a deviation).
    final vals = raw.values.toList()..sort();
    final base = metric == CycleMetric.skinTemp || vals.isEmpty
        ? 0.0
        : vals[vals.length ~/ 2];
    double? dev(DateTime x) {
      final v = raw[dayKey(x)];
      return v == null ? null : v - base;
    }

    // Smoothed: three-day mean.
    double? smooth(DateTime x) {
      final xs = [for (var k = -1; k <= 1; k++) dev(plusDays(x, k))]
          .whereType<double>()
          .toList();
      return dev(x) == null || xs.isEmpty
          ? null
          : xs.reduce((a, b) => a + b) / xs.length;
    }

    final cur = m.currentCycle;
    final List<(double, Color)?> bars;
    final List<double?> expected;
    final List<String> ticks;
    final int todayIx;
    int? nextIx;
    if (!three) {
      final len = math.max(
          m.cycleLength, cur == null ? 0 : daysBetween(cur.start, today) + 1);
      final start = cur?.start ?? plusDays(today, -(len - 1));
      bars = [
        for (var i = 0; i < len; i++)
          () {
            final x = plusDays(start, i);
            if (x.isAfter(today)) return null;
            final v = smooth(x);
            return v == null ? null : (v, phaseColor(m.phaseOn(x)));
          }(),
      ];
      // Expected: their previous cycles by cycle day.
      final sums = List<double>.filled(len, 0), counts = List<int>.filled(len, 0);
      for (final cy in m.cycles.where((x) => !x.current)) {
        for (var i = 0; i < math.min(len, cy.length!); i++) {
          final v = smooth(plusDays(cy.start, i));
          if (v != null) {
            sums[i] += v;
            counts[i]++;
          }
        }
      }
      expected = [
        for (var i = 0; i < len; i++) counts[i] == 0 ? null : sums[i] / counts[i]
      ];
      ticks = [
        for (var i = 0; i < len; i++)
          (i == 0 || (i + 1) % 7 == 0) ? '${i + 1}' : ''
      ];
      todayIx = daysBetween(start, today);
      nextIx = m.cycleLength - 1 < len ? m.cycleLength : null;
    } else {
      const len = 92;
      final start = plusDays(today, -(len - 1));
      bars = [
        for (var i = 0; i < len; i++)
          () {
            final x = plusDays(start, i);
            final v = smooth(x);
            return v == null ? null : (v, phaseColor(m.phaseOn(x)));
          }(),
      ];
      expected = List.filled(len, null);
      ticks = [
        for (var i = 0; i < len; i++)
          plusDays(start, i).day == 1
              ? shortMonth(plusDays(start, i).month)
              : ''
      ];
      todayIx = len - 1;
      final np = m.nextPeriod();
      nextIx = np == null ? null : len - 1 + daysBetween(today, np.$1);
      if (nextIx != null && nextIx >= len) nextIx = null;
    }
    final any = bars.any((b) => b != null);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(LucideIcons.chartColumn, size: I.sm, color: p.ink2),
        const SizedBox(width: S.x2),
        Text('Smoothed Data', style: F.stNote.copyWith(color: p.ink2)),
        const SizedBox(width: S.x4),
        Container(
            width: S.x4,
            height: S.x2,
            decoration: BoxDecoration(
                color: p.ink2.withValues(alpha: .5), borderRadius: R.rPill)),
        const SizedBox(width: S.x2),
        Expanded(
            child: Text('Expected Trend',
                style: F.stNote.copyWith(color: p.ink2))),
        Pressable(
          onTap: () => AppSheet.show(c,
              title: 'Trends & Patterns',
              child: Text(
                  'Each bar is the day’s value against your own baseline '
                  '(${metric == CycleMetric.skinTemp ? 'skin temperature is '
                      'already a deviation' : 'your median over the last '
                      'four months'}), averaged with the days either side '
                  'and coloured by the estimated phase. Expected Trend is '
                  'the average of your previous cycles on the same cycle '
                  'day, so it appears once you have logged at least one '
                  'full cycle with measurements.',
                  style: HI.body.copyWith(color: P.of(c).ink2))),
          semanticLabel: 'About trends',
          child: Icon(LucideIcons.info, size: I.md, color: p.ink2),
        ),
      ]),
      const SizedBox(height: S.x4),
      SizedBox(
        height: 300,
        child: any
            ? CustomPaint(
                painter: _TrendPainter(
                  bars: bars,
                  expected: expected,
                  ticks: ticks,
                  todayIx: todayIx,
                  nextIx: nextIx,
                  ink: p.ink,
                  ink2: p.ink2,
                  axisLabel: three ? null : 'CYCLE DAYS',
                  decimals: metric == CycleMetric.skinTemp ? 2 : 0,
                ),
              )
            : Center(
                child: Text(
                    'No ${metric.label} measurements in this window yet.',
                    style: F.stNote.copyWith(color: p.ink2))),
      ),
    ]);
  }
}

class _TrendPainter extends CustomPainter {
  final List<(double, Color)?> bars;
  final List<double?> expected;
  final List<String> ticks;
  final int todayIx;
  final int? nextIx;
  final Color ink, ink2;
  final String? axisLabel;
  final int decimals;
  _TrendPainter({
    required this.bars,
    required this.expected,
    required this.ticks,
    required this.todayIx,
    required this.nextIx,
    required this.ink,
    required this.ink2,
    required this.axisLabel,
    required this.decimals,
  });

  @override
  void paint(Canvas canvas, Size s) {
    final ys = [
      for (final b in bars)
        if (b != null) b.$1.abs(),
      for (final e in expected)
        if (e != null) e.abs(),
    ];
    var top = ys.isEmpty ? 1.0 : ys.reduce(math.max);
    if (top == 0) top = 1;
    top *= 1.15;
    const left = 40.0, bottomPad = 40.0;
    final plot = Rect.fromLTRB(left, 8, s.width, s.height - bottomPad);
    final n = bars.length;
    final step = plot.width / n;
    double y(double v) => plot.center.dy - v / top * plot.height / 2;
    final axis = F.stAxis.copyWith(color: ink2);
    TextPainter tp(String t, TextStyle st) => TextPainter(
        text: TextSpan(text: t, style: st), textDirection: TextDirection.ltr)
      ..layout();
    for (final f in const [1.0, .5, 0.0, -.5, -1.0]) {
      final v = top / 1.15 * f;
      final yy = y(v);
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy),
          Paint()..color = HI.rule);
      final label = (v > 0 ? '+' : '') +
          (decimals == 0 ? v.round().toString() : v.toStringAsFixed(decimals));
      final t = tp(label, axis);
      t.paint(canvas, Offset(0, yy - t.height / 2));
    }
    // Expected trend: a soft filled area.
    final path = Path();
    var open = false;
    for (var i = 0; i < n; i++) {
      final e = expected[i];
      final x = plot.left + step * (i + .5);
      if (e == null) continue;
      if (!open) {
        path.moveTo(x, y(0));
        open = true;
      }
      path.lineTo(x, y(e));
    }
    if (open) {
      for (var i = n - 1; i >= 0; i--) {
        if (expected[i] != null) {
          path.lineTo(plot.left + step * (i + .5), y(0));
          break;
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = ink2.withValues(alpha: .22));
    }
    final w = math.max(1.0, math.min(step * .7, 9));
    for (var i = 0; i < n; i++) {
      final b = bars[i];
      if (b == null) continue;
      final x = plot.left + step * (i + .5);
      final r = Rect.fromLTRB(x - w / 2, math.min(y(0), y(b.$1)), x + w / 2,
          math.max(y(0), y(b.$1)));
      canvas.drawRect(r, Paint()..color = b.$2);
    }
    void dashed(int i, Color color) {
      final x = plot.left + step * (i + .5);
      for (var yy = plot.top; yy < plot.bottom; yy += 7) {
        canvas.drawLine(Offset(x, yy), Offset(x, yy + 4),
            Paint()
              ..color = color
              ..strokeWidth = 1.2);
      }
    }

    if (todayIx >= 0 && todayIx < n) dashed(todayIx, ink);
    if (nextIx != null && nextIx! < n) dashed(nextIx!, HI.menstrual);
    for (var i = 0; i < n; i++) {
      if (ticks[i].isEmpty) continue;
      final t = tp(ticks[i],
          axis.copyWith(color: i == todayIx ? ink : ink2));
      t.paint(canvas,
          Offset(plot.left + step * (i + .5) - t.width / 2, plot.bottom + 8));
    }
    if (axisLabel != null) {
      final t = tp(axisLabel!, HI.sec.copyWith(color: ink2));
      t.paint(canvas, Offset(plot.left + S.x5, plot.bottom + 24));
    }
  }

  @override
  bool shouldRepaint(_TrendPainter o) => true;
}

class _Typical extends StatelessWidget {
  final CycleModel model;
  const _Typical({required this.model});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final enough = model.cycles.isNotEmpty;
    Widget col(String label, int? v, bool ok) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label.toUpperCase(),
                  style: HI.sec.copyWith(color: p.ink2, height: 1.6)),
              const SizedBox(height: S.x3),
              Text.rich(TextSpan(children: [
                TextSpan(
                    text: v == null ? '–' : '$v',
                    style: HI.value.copyWith(color: p.ink)),
                TextSpan(
                    text: ' Days', style: F.stNote.copyWith(color: p.ink)),
              ])),
              const SizedBox(height: S.x3),
              if (v != null)
                HiPill(ok ? 'regular' : 'irregular',
                    kind: ok ? HiPillKind.good : HiPillKind.warn),
            ],
          ),
        );
    return HiCard(
      onTap: () => go(c, const CycleInfoScreen()),
      semanticLabel: 'Your typical cycle',
      child: Column(children: [
        HiCardTitle('Your Typical Cycle',
            trailing: Icon(LucideIcons.info, size: I.md, color: p.ink2)),
        const SizedBox(height: S.x5),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          col('Period\nLength', enough ? model.periodLength : null,
              model.periodRegular),
          col('Cycle\nLength', enough ? model.cycleLength : null,
              model.lengthRegular),
          col('Cycle\nVariation', model.variation, model.variationRegular),
        ]),
      ]),
    );
  }
}

class _CyclesCard extends StatelessWidget {
  final CycleModel model;
  const _CyclesCard({required this.model});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final list = model.cycles.reversed.take(3).toList();
    final today = _today();
    return HiCard(
      onTap: () => go(c, const YourCyclesScreen()),
      semanticLabel: 'Your cycles',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const HiCardTitle('Your Cycles', chevron: true),
          if (list.isEmpty) ...[
            const SizedBox(height: S.x4),
            Text('Log a period to start your first cycle.',
                style: F.stNote.copyWith(color: p.ink2)),
          ],
          for (final cy in list) ...[
            const SizedBox(height: S.x5),
            Text(
                cy.current
                    ? 'Current Cycle: ${daysBetween(cy.start, today) + 1} Days'
                    : '${cy.length} days',
                style: HI.rowText.copyWith(color: p.ink)),
            const SizedBox(height: S.x1),
            Text(
                cy.current
                    ? 'Started ${cy.start.day} ${shortMonth(cy.start.month)}'
                    : '${cy.start.day} ${shortMonth(cy.start.month)} - '
                        '${cy.end!.day} ${shortMonth(cy.end!.month)}',
                style: HI.rowSub.copyWith(color: p.ink2)),
            const SizedBox(height: S.x2),
            LayoutBuilder(
              builder: (_, box) => cyclePhaseStrip(model, cy,
                  width: ((cy.length ?? daysBetween(cy.start, today) + 1) *
                          8.0)
                      .clamp(0, box.maxWidth)),
            ),
          ],
        ],
      ),
    );
  }
}

class _SymptomsCard extends StatelessWidget {
  final CycleData data;
  const _SymptomsCard({required this.data});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final span = symptomSpan(data.model, true);
    final today = _today();
    final cur = data.model.currentCycle;
    return HiCard(
      onTap: () => go(c, const SymptomPatternsScreen(lastThree: true)),
      semanticLabel: 'Your symptoms',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HiCardTitle('Your Symptoms', chevron: true),
          const SizedBox(height: S.x4),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final cy in span.cycles)
              Expanded(
                child: Center(
                  child: Text(
                      cy.current
                          ? 'Current\nCycle\nDay ${daysBetween(cy.start, today) + 1}'
                          : '${cy.start.day} ${shortMonth(cy.start.month)}\n'
                              '${cy.length} days',
                      textAlign: TextAlign.center,
                      style: F.stNote.copyWith(color: p.ink2)),
                ),
              ),
          ]),
          const SizedBox(height: S.x3),
          ...symptomStrips(c, data, true, limit: 4),
          const SizedBox(height: S.x5),
          Pressable(
            onTap: () => Navigator.of(c).push(themedRoute(
                (_) => CycleSymptomsScreen(day: today),
                name: 'CycleSymptomsScreen')),
            semanticLabel: 'Log symptoms',
            child: Container(
              height: S.x12,
              decoration:
                  const BoxDecoration(color: HI.row, borderRadius: R.rLg),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(LucideIcons.plus, size: I.md, color: p.ink),
                const SizedBox(width: S.x2),
                Text('LOG SYMPTOMS', style: HI.btn.copyWith(color: p.ink)),
              ]),
            ),
          ),
          if (cur == null) const SizedBox(),
        ],
      ),
    );
  }
}

// ──────────────────────────── PHASE GUIDANCE ───────────────────────────────

class PhaseGuide {
  final String lead;
  final (HiPillKind, String) sleep, strain, stress;
  final Map<String, String> tabs;
  const PhaseGuide(this.lead, this.sleep, this.strain, this.stress, this.tabs);
}

/// General guidance by phase: what is typical, not a reading of this
/// person's data.
const kPhaseGuide = <CyclePhase, PhaseGuide>{
  CyclePhase.menstrual: PhaseGuide(
    'As your period begins, energy can dip. Gentle movement, warmth and '
        'extra rest can ease cramps and fatigue.',
    (HiPillKind.warn, 'low'),
    (HiPillKind.good, 'high'),
    (HiPillKind.good, 'high'),
    {
      'Overview': 'Estrogen and progesterone dip to their lowest levels, '
          'prompting the uterine lining to shed. As your body resets, '
          'follicle-stimulating hormone (FSH) gently rises, preparing you for '
          'the next stage of your cycle.',
      'Mood': 'Low hormone levels can bring lower energy and a wish to turn '
          'inward. Mood often lifts over the last days of your period.',
      'Sleep': 'Cramps and discomfort can fragment sleep. A warm shower, a '
          'cooler room and a consistent bedtime can help.',
      'Training': 'Many people feel able to train as usual. Let how you feel '
          'lead: lighter sessions on heavy days are fine.',
      'Food': 'Iron-rich foods and enough fluids help replace what is lost. '
          'Warm, regular meals can ease cramps for some people.',
    },
  ),
  CyclePhase.follicular: PhaseGuide(
    'As estrogen rises during this phase, you might notice a boost in energy, '
        'improved mood, and greater focus. This can be a great time to take on '
        'challenging tasks, start new projects, or enjoy social connection.',
    (HiPillKind.good, 'high'),
    (HiPillKind.good, 'high'),
    (HiPillKind.good, 'high'),
    {
      'Overview': 'Rising estrogen works alongside follicle-stimulating '
          'hormone (FSH) to help follicles in your ovaries mature. As estrogen '
          'steadily increases, it thickens your uterine lining, preparing your '
          'body for the next stage of your cycle.',
      'Mood': 'Rising estrogen often brings more energy, optimism and '
          'sociability.',
      'Sleep': 'Sleep is often at its most efficient in this phase, with '
          'lower body temperature at night.',
      'Training': 'Many people tolerate harder sessions well now; it can be a '
          'good time for intensity and strength work.',
      'Food': 'Appetite is often lower. Keep protein and carbohydrate up to '
          'fuel harder training.',
    },
  ),
  CyclePhase.ovulatory: PhaseGuide(
    'Energy and confidence often peak around ovulation, and you may notice a '
        'slight rise in body temperature.',
    (HiPillKind.normal, 'normal'),
    (HiPillKind.good, 'high'),
    (HiPillKind.good, 'high'),
    {
      'Overview': 'During the ovulatory phase, a surge in luteinizing hormone '
          '(LH) signals the release of a mature egg. Estrogen peaks before '
          'declining, and progesterone begins to rise. You may notice a slight '
          'rise in body temperature or mild abdominal sensations.',
      'Mood': 'Confidence and sociability often peak around now.',
      'Sleep': 'Sleep is usually steady; the temperature rise after ovulation '
          'can make nights feel warmer.',
      'Training': 'Strength and power often feel good. Warm up well: some '
          'research links this window to looser ligaments.',
      'Food': 'Keep meals balanced and fluids up as temperature begins to '
          'rise.',
    },
  ),
  CyclePhase.luteal: PhaseGuide(
    'As progesterone rises, you may feel warmer, hungrier and need more '
        'sleep. Toward the end, premenstrual symptoms can appear.',
    (HiPillKind.warn, 'low'),
    (HiPillKind.normal, 'normal'),
    (HiPillKind.warn, 'low'),
    {
      'Overview': 'After ovulation, progesterone rises and estrogen makes a '
          'smaller second peak. Your body temperature and resting heart rate '
          'usually rise, and HRV often falls, until both hormones drop before '
          'your next period.',
      'Mood': 'Falling hormones late in this phase can bring irritability, '
          'low mood or anxiety for some people.',
      'Sleep': 'Higher temperature can make sleep lighter. A cooler room and '
          'a regular wind-down help.',
      'Training': 'Hard efforts can feel tougher. Longer warm-ups, steady '
          'endurance work and extra recovery suit many people.',
      'Food': 'Energy needs rise slightly. Regular meals with fibre and '
          'protein can steady cravings.',
    },
  ),
};

/// The M / F / O / L boxes with the four hormone curves through them.
class PhaseBoxes extends StatelessWidget {
  final CyclePhase selected;
  final ValueChanged<CyclePhase>? onPick;
  const PhaseBoxes({super.key, required this.selected, this.onPick});

  // Days of a 28-day cycle: M 1–5, F 6–13, O 14–16, L 17–28.
  static const _spans = [(0, 5), (5, 13), (13, 16), (16, 28)];

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return LayoutBuilder(builder: (_, box) {
      const gap = S.x1 + S.half;
      final w = box.maxWidth - gap * 3;
      final children = <Widget>[];
      var x = 0.0;
      for (final ph in CyclePhase.values) {
        final (a, b) = _spans[ph.index];
        final bw = w * (b - a) / 28;
        final on = ph == selected;
        children.add(Positioned(
          left: x,
          width: bw,
          top: 0,
          bottom: 0,
          child: Pressable(
            onTap: onPick == null ? null : () => onPick!(ph),
            semanticLabel: '${ph.label} phase',
            child: Container(
              decoration: BoxDecoration(
                color: on
                    ? phaseColor(ph).withValues(alpha: .22)
                    : p.ink.withValues(alpha: .08),
                borderRadius: R.rMd,
                border: on ? Border.all(color: p.ink, width: 1.5) : null,
              ),
              padding: const EdgeInsets.only(top: S.x3),
              alignment: Alignment.topCenter,
              child: Text(ph.letter,
                  style: HI.sec.copyWith(
                      color: on ? phaseColor(ph) : p.ink2)),
            ),
          ),
        ));
        x += bw + gap;
      }
      return Stack(children: [
        ...children,
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
                painter: _HormonePainter(
                    color: p.ink2,
                    accent: phaseColor(selected),
                    span: _spans[selected.index],
                    gap: gap)),
          ),
        ),
      ]);
    });
  }
}

class _HormonePainter extends CustomPainter {
  final Color color, accent;
  final (int, int) span;
  final double gap;
  _HormonePainter(
      {required this.color,
      required this.accent,
      required this.span,
      required this.gap});

  static double _g(double x, double mu, double sd) =>
      math.exp(-math.pow(x - mu, 2) / (2 * sd * sd));

  // Schematic levels over a 28-day cycle, 0..1.
  static double estrogen(double d) =>
      .15 + .75 * _g(d, 12.5, 2.6) + .3 * _g(d, 21, 3.5);
  static double progesterone(double d) => .05 + .7 * _g(d, 21.5, 3.6);
  static double lh(double d) => .08 + .85 * _g(d, 14, .9);
  static double fsh(double d) =>
      .15 + .18 * _g(d, 3, 3) + .28 * _g(d, 14, 1);

  @override
  void paint(Canvas canvas, Size s) {
    final top = s.height * .28, bottom = s.height * .92;
    double y(double v) => bottom - v * (bottom - top);
    double x(double d) => d / 28 * s.width;
    void curve(double Function(double) f, List<double> dash, double w) {
      for (var i = 0; i < 280; i++) {
        final d0 = i / 10, d1 = (i + 1) / 10;
        final inSpan = d0 >= span.$1 && d1 <= span.$2;
        if (dash.isNotEmpty) {
          final pos = i % (dash[0] + dash[1]).round();
          if (pos >= dash[0]) continue;
        }
        canvas.drawLine(
            Offset(x(d0), y(f(d0))),
            Offset(x(d1), y(f(d1))),
            Paint()
              ..color = inSpan ? accent : color.withValues(alpha: .7)
              ..strokeWidth = w
              ..strokeCap = StrokeCap.round);
      }
    }

    curve(estrogen, const [1, 4], 1.6);
    curve(progesterone, const [6, 4], 1.2);
    curve(lh, const [3, 3], 1.2);
    curve(fsh, const [], 1.2);
  }

  @override
  bool shouldRepaint(_HormonePainter o) => o.span != span;
}

/// SLEEP EFFICIENCY / STRAIN TOLERANCE / STRESS TOLERANCE with their tags.
class PhaseTolerances extends StatelessWidget {
  final CyclePhase phase;
  const PhaseTolerances({super.key, required this.phase});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final g = kPhaseGuide[phase]!;
    final cols = [
      (LucideIcons.bed, 'Sleep\nEfficiency', g.sleep),
      (LucideIcons.dumbbell, 'Strain\nTolerance', g.strain),
      (LucideIcons.gauge, 'Stress\nTolerance', g.stress),
    ];
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < cols.length; i++) ...[
          if (i > 0)
            Container(
                width: S.hair,
                margin: const EdgeInsets.symmetric(horizontal: S.x4),
                color: HI.rule),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(cols[i].$1, size: I.md, color: p.ink2),
                const SizedBox(height: S.x3),
                Text(cols[i].$2.toUpperCase(),
                    style: HI.sec.copyWith(color: p.ink, height: 1.6)),
                const SizedBox(height: S.x3),
                HiPill(cols[i].$3.$2, kind: cols[i].$3.$1),
              ],
            ),
          ),
        ],
      ]),
    );
  }
}

class PhaseGuidanceScreen extends StatefulWidget {
  final CyclePhase phase;
  const PhaseGuidanceScreen({super.key, required this.phase});

  @override
  State<PhaseGuidanceScreen> createState() => _PhaseGuidanceScreenState();
}

class _PhaseGuidanceScreenState extends State<PhaseGuidanceScreen> {
  late var _phase = widget.phase;
  var _tab = 'Overview';

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final g = kPhaseGuide[_phase]!;
    Widget legend(String mark, String label) => Padding(
          padding: const EdgeInsets.only(bottom: S.x2),
          child: Row(children: [
            SizedBox(
                width: S.x6,
                child: Text(mark, style: HI.sec.copyWith(color: p.ink2))),
            const SizedBox(width: S.x2),
            Text(label.toUpperCase(), style: HI.sec.copyWith(color: p.ink2)),
          ]),
        );
    return HiPage(
      title: 'Phase Guidance',
      wash: washOf(_phase),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, S.x10),
        children: [
          SizedBox(
            height: 200,
            child: PhaseBoxes(
                selected: _phase,
                onPick: (x) => setState(() => _phase = x)),
          ),
          const SizedBox(height: S.x12),
          Text('${_phase.label} Phase',
              style: HI.h1.copyWith(color: phaseColor(_phase))),
          const SizedBox(height: S.x4),
          Row(children: [
            Expanded(child: legend('· · ·', 'Estrogen')),
            Expanded(child: legend('- - -', 'Progesterone')),
          ]),
          legend('– –', 'Luteinizing hormone'),
          legend('——', 'Follicle stimulating hormone'),
          const SizedBox(height: S.x6),
          PhaseTolerances(phase: _phase),
          const SizedBox(height: S.x6),
          SizedBox(
            height: S.x10,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final t in g.tabs.keys) ...[
                  HiChip(t,
                      caps: true,
                      on: _tab == t,
                      onTap: () => setState(() => _tab = t)),
                  const SizedBox(width: S.x2),
                ],
              ],
            ),
          ),
          const SizedBox(height: S.x4),
          Text(g.tabs[_tab]!, style: HI.body.copyWith(color: p.ink)),
          const SizedBox(height: S.x5),
          HiLink('Talk more about your cycle health',
              color: HI.follicular,
              onTap: () => openCoachSheet(c,
                  initialMessage: 'I am in the ${_phase.label.toLowerCase()} '
                      'phase of my cycle. What should I know about my '
                      '${_tab == 'Overview' ? 'body' : _tab.toLowerCase()} '
                      'right now?')),
          const SizedBox(height: S.x6),
          Text(
              'This is general guidance about a typical cycle. Phases past '
              'your period are estimated from the dates you log.',
              style: F.stNote.copyWith(color: p.ink2)),
        ],
      ),
    );
  }
}
