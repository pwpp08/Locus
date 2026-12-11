// Pregnancy Insights: the setup (welcome, due date, the trimester tour), the
// weekly page with the RHR / HRV expected trend, the postpartum onboarding
// after "Have you delivered?", previous pregnancies and their edit menu.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/db.dart' show LocalDb;
import '../../data/hormonal_store.dart';
import '../../data/series_codec.dart';
import '../../hormonal/cycle_model.dart';
import '../../hormonal/pregnancy_model.dart';
import '../onboarding/setup_parts.dart' show SetupWheel, SetupWheels;
import '../screens/coach.dart' show openCoachSheet;
import '../../theme/theme_switcher.dart' show themedRoute;
import '../screens/home_screen.dart' show go;
import '../ui2.dart';
import 'cycle_log.dart' show CycleSymptomsScreen;
import 'hi_kit.dart';
import 'hormonal_settings.dart' show HormonalSettingsScreen;

String _dateLong(DateTime d) => '${d.day} ${kMonths[d.month - 1]} ${d.year}';
String _dateUs(DateTime d) => '${shortMonth(d.month)}. ${d.day}, ${d.year}';

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// A day / month / year wheel, as the due-date and birth-date pages use.
class HiDateWheel extends StatelessWidget {
  final DateTime value;
  final DateTime first, last;
  final ValueChanged<DateTime> onChanged;
  const HiDateWheel(
      {super.key,
      required this.value,
      required this.first,
      required this.last,
      required this.onChanged});

  @override
  Widget build(BuildContext c) {
    final years = [for (var y = first.year; y <= last.year; y++) y];
    var d = value.day, m = value.month, y = value.year;
    void emit() {
      final dim = DateTime(y, m + 1, 0).day;
      var v = DateTime(y, m, math.min(d, dim));
      if (v.isBefore(first)) v = first;
      if (v.isAfter(last)) v = last;
      onChanged(v);
    }

    return LayoutBuilder(builder: (_, box) {
      final w = box.maxWidth;
      return SetupWheels(
        height: 180,
        bands: [(w * .06, w * .86)],
        bandHeight: S.x8 + S.x1,
        wheels: [
          SizedBox(width: w * .08),
          SetupWheel(
            count: 31,
            initial: d - 1,
            width: w * .18,
            rowHeight: S.x8 - S.half,
            squeeze: 1.45,
            loop: true,
            label: (i) => '${i + 1}',
            onChanged: (i) {
              d = i + 1;
              emit();
            },
          ),
          SizedBox(width: w * .04),
          SetupWheel(
            count: 12,
            initial: m - 1,
            width: w * .38,
            rowHeight: S.x8 - S.half,
            squeeze: 1.45,
            loop: true,
            align: TextAlign.left,
            label: (i) => kMonths[i],
            onChanged: (i) {
              m = i + 1;
              emit();
            },
          ),
          SetupWheel(
            count: years.length,
            initial: years.indexOf(y).clamp(0, years.length - 1),
            width: w * .22,
            rowHeight: S.x8 - S.half,
            squeeze: 1.45,
            label: (i) => '${years[i]}',
            onChanged: (i) {
              y = years[i];
              emit();
            },
          ),
        ],
      );
    });
  }
}

// ─────────────────────────────── setup ─────────────────────────────────────

class PregnancySetupScreen extends StatefulWidget {
  final int start;
  const PregnancySetupScreen({super.key, this.start = 1});

  @override
  State<PregnancySetupScreen> createState() => _PregnancySetupScreenState();
}

class _PregnancySetupScreenState extends State<PregnancySetupScreen> {
  late int _at = widget.start;
  late DateTime _due = plusDays(_today(), 140);

  void _back() => _at <= 1
      ? Navigator.of(context).pop(false)
      : setState(() => _at = _at == 4 ? 1 : _at - 1);
  void _next() => setState(() => _at++);

  Future<void> _finish() async {
    final current = await HormonalStore.current();
    if (current != null && !current.delivered) {
      await HormonalStore.savePregnancy(current.copyWith(dueOn: dayKey(_due)));
    } else {
      if (current != null) {
        await HormonalStore.savePregnancy(current.copyWith(archived: true));
      }
      await HormonalStore.savePregnancy(
          HormonalStore.newPregnancy(dayKey(_due)));
    }
    if (!mounted) return;
    await applyHormonal(context,
        HormonalPrefs.settings.copyWith(on: true, setUp: true, mode: 'pregnant'));
    if (!mounted) return;
    await showHiSaved(context);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final latest = plusDays(_today(), 280);
    const trimesters = [
      (
        'Weeks 1 - 13',
        'First Trimester',
        'Every pregnancy is unique. It’s typical to see increases in Resting '
            'Heart Rate (RHR) and in some cases, decreases in Heart Rate '
            'Variability (HRV).',
        HI.trim1Bar,
      ),
      (
        'Weeks 14 - 27',
        'Second Trimester',
        'Your RHR usually keeps climbing as your blood volume grows, and HRV '
            'often keeps easing down. Energy tends to return.',
        HI.trim2Bar,
      ),
      (
        'Weeks 28 - 40',
        'Third Trimester',
        'RHR typically peaks and HRV reaches its low around week 33, then '
            'both begin to turn back before birth.',
        HI.trim3Bar,
      ),
      (
        'Weeks 0 - 12 after birth',
        'Fourth Trimester',
        'After delivery your HRV and RHR gradually return toward your '
            'pre-pregnancy baseline.',
        HI.postBar,
      ),
    ];
    switch (_at) {
      case 1:
        return HiPage(
          title: '',
          lead: SwLead.close,
          onLead: _back,
          footSide: S.x8 + S.x1,
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: S.x16 + S.x4),
                  child: Text('When is your expected due date?',
                      style: HI.tour.copyWith(color: p.ink, height: 1.3)),
                ),
                const SizedBox(height: S.x2),
                Text(
                    'Your due date should be before ${_dateLong(latest)}. If '
                    "you don't yet know your due date, please wait to set up "
                    'Pregnancy Insights.',
                    style: HI.body.copyWith(color: p.ink2)),
                const Spacer(),
                HiDateWheel(
                    value: _due,
                    first: plusDays(_today(), -14),
                    last: latest,
                    onChanged: (d) => _due = d),
                const Spacer(flex: 2),
              ],
            ),
          ),
          foot: HiButton('Next', rim: HI.mint, onTap: () async {
            setState(() {});
            await showHiSaved(c);
            if (mounted) setState(() => _at = 4);
          }),
        );
      default:
        final t = trimesters[_at - 4];
        return HiPage(
          title: '',
          onLead: _back,
          footGap: 0,
          footSide: S.x6,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                      S.x3, S.x12, S.x3, S.x12),
                  child: _TrimesterArt(_at - 4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.$1.toUpperCase(),
                        style: HI.sec.copyWith(color: p.ink2)),
                    const SizedBox(height: S.x2),
                    Text(t.$2, style: HI.tour.copyWith(color: t.$4)),
                    const SizedBox(height: S.x3),
                    Text(t.$3, style: HI.body.copyWith(color: p.ink2)),
                    const SizedBox(height: S.x6),
                  ],
                ),
              ),
            ],
          ),
          foot: _RoundGo('Next',
              onTap: _at == 7 ? _finish : _next, progress: (_at - 3) / 4),
        );
    }
  }
}

/// The label and the round button at the bottom right of the tour.
class _RoundGo extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final double progress;
  const _RoundGo(this.label, {required this.onTap, required this.progress});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Text(label.toUpperCase(), style: HI.btn.copyWith(color: p.ink)),
        const SizedBox(width: S.x5),
        SizedBox.square(
          dimension: 72,
          child: CustomPaint(
            painter: _ArcPainter(progress),
            child: Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                    shape: BoxShape.circle, color: HI.floor),
                child: Icon(LucideIcons.arrowRight,
                    size: I.xl, color: p.ink),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _ArcPainter extends CustomPainter {
  final double t;
  _ArcPainter(this.t);

  @override
  void paint(Canvas canvas, Size s) {
    final r = Rect.fromLTWH(2, 2, s.width - 4, s.height - 4);
    canvas.drawOval(
        r,
        Paint()
          ..color = HI.row
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
    canvas.drawArc(
        r,
        -math.pi / 2,
        math.pi * 2 * t,
        false,
        Paint()
          ..shader = const SweepGradient(colors: [HI.pink, HI.purple])
              .createShader(r)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_ArcPainter o) => o.t != t;
}

/// The tour's picture: an RHR and an HRV ribbon running from before the
/// pregnancy, through the trimesters, to after it; the trimester being
/// described is lit, a dashed line and a disc mark it, and a solid line with
/// a baby marks the due date.
class _TrimesterArt extends StatelessWidget {
  final int at;
  const _TrimesterArt(this.at);

  // Where the segments end, over the art's width: before, the three
  // trimesters, after.
  static const _edges = [0.0, .18, .39, .6, .8, 1.0];

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ExcludeSemantics(
      child: LayoutBuilder(builder: (_, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final mark = w * (_edges[at + 1] + _edges[at + 2]) / 2;
        final due = w * _edges[4];
        Widget label(IconData icon, String text, double y) => Positioned(
              left: due + S.x2,
              right: 0,
              top: y,
              child: Column(children: [
                Icon(icon, size: I.lg, color: p.ink2),
                const SizedBox(height: S.x1),
                Text(text, style: HI.sec.copyWith(color: p.ink2)),
              ]),
            );
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
              child: CustomPaint(painter: _TrimesterArtPainter(at, _edges))),
          label(LucideIcons.heartPulse, 'RHR', h * .17),
          label(LucideIcons.activity, 'HRV', h * .7),
          Positioned(
            left: mark - S.x4,
            top: h * .5 - S.x4,
            child: Container(
              width: S.x8,
              height: S.x8,
              decoration: const BoxDecoration(
                  color: HI.lavender, shape: BoxShape.circle),
              child: const Icon(LucideIcons.baby,
                  size: I.md, color: HI.onLavender),
            ),
          ),
          Positioned(
            left: due - S.x3,
            top: h * .5 - S.x3,
            child: Icon(LucideIcons.baby, size: I.lg, color: p.ink2),
          ),
        ]);
      }),
    );
  }
}

class _TrimesterArtPainter extends CustomPainter {
  final int at;
  final List<double> edges;
  _TrimesterArtPainter(this.at, this.edges);

  @override
  void paint(Canvas canvas, Size s) {
    final grid = Paint()
      ..color = HI.rule.withValues(alpha: .35)
      ..strokeWidth = 1;
    for (var i = 0; i < 9; i++) {
      final y = s.height * (.06 + i * .11);
      canvas.drawLine(Offset(0, y), Offset(s.width, y), grid);
    }
    const fills = [HI.post, HI.trim1, HI.trim2, HI.trim3, HI.post];
    // Weeks across the art: 12 before, 40 of pregnancy, 12 after.
    double weekAt(double x) => x / s.width * 64 - 12;
    for (final (row, metric) in [
      (.3, PregMetric.rhr),
      (.72, PregMetric.hrv),
    ]) {
      final cy = s.height * row, half = s.height * .09;
      double mid(double x) {
        final wk = weekAt(x);
        final shift = wk < 0
            ? 0.0
            : metric == PregMetric.rhr
                ? expectedShift(metric, wk) / 12
                : expectedShift(metric, wk) / .25;
        return cy - shift * s.height * .13;
      }

      for (var i = 0; i < 5; i++) {
        final x0 = s.width * edges[i], x1 = s.width * edges[i + 1];
        final path = Path()..moveTo(x0, mid(x0) - half);
        for (var k = 1; k <= 12; k++) {
          final x = x0 + (x1 - x0) * k / 12;
          path.lineTo(x, mid(x) - half * (1 + .25 * x / s.width));
        }
        for (var k = 12; k >= 0; k--) {
          final x = x0 + (x1 - x0) * k / 12;
          path.lineTo(x, mid(x) + half * (1 + .25 * x / s.width));
        }
        path.close();
        final lit = i == at + 1;
        canvas.drawPath(
            path,
            Paint()
              ..color = fills[i].withValues(alpha: lit ? 1 : (i == 0 ? .7 : .55)));
      }
      // The day-to-day line, up to the trimester being described.
      final end = s.width * (edges[at + 1] + edges[at + 2]) / 2;
      final line = Path();
      for (var x = 0.0; x <= end; x += 2) {
        final y = mid(x) +
            math.sin(x / 9) * half * .35 +
            math.sin(x / 3.7) * half * .12;
        x == 0 ? line.moveTo(x, y) : line.lineTo(x, y);
      }
      canvas.drawPath(
          line,
          Paint()
            ..color = HI.label
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4);
    }
    // The trimester's dashed line and the due date's solid one.
    final mark = s.width * (edges[at + 1] + edges[at + 2]) / 2;
    final dash = Paint()
      ..color = HI.lavender.withValues(alpha: .8)
      ..strokeWidth = 1;
    for (var y = 0.0; y < s.height; y += 6) {
      if ((y - s.height * .5).abs() < 22) continue;
      canvas.drawLine(Offset(mark, y), Offset(mark, y + 3), dash);
    }
    final due = s.width * edges[4];
    final solid = Paint()
      ..color = HI.label
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(due, 0), Offset(due, s.height * .5 - 20), solid);
    canvas.drawLine(
        Offset(due, s.height * .5 + 20), Offset(due, s.height), solid);
  }

  @override
  bool shouldRepaint(_TrimesterArtPainter o) => o.at != at;
}
// ──────────────────────────── the weekly page ──────────────────────────────

/// RHR and HRV by day, for the chart.
Future<Map<PregMetric, Map<String, double>>> _loadMetrics() async {
  final out = {for (final m in PregMetric.values) m: <String, double>{}};
  try {
    for (final r in await LocalDb.recentDayResults(560)) {
      final sc = SeriesCodec.decodePayloadJson(r['payload_json'])?['scalars'];
      if (sc is! Map) continue;
      final rhr = sc['rhr'], hrv = sc['rmssd'];
      if (rhr is num) out[PregMetric.rhr]!['${r['date']}'] = rhr.toDouble();
      if (hrv is num) out[PregMetric.hrv]!['${r['date']}'] = hrv.toDouble();
    }
  } catch (_) {}
  return out;
}

class PregnancyInsightsScreen extends StatefulWidget {
  /// A previous pregnancy to show as its summary; null for the current one.
  final Pregnancy? summary;
  const PregnancyInsightsScreen({super.key, this.summary});

  @override
  State<PregnancyInsightsScreen> createState() =>
      _PregnancyInsightsScreenState();
}

class _PregnancyInsightsScreenState extends State<PregnancyInsightsScreen> {
  Pregnancy? _p;
  Map<PregMetric, Map<String, double>> _metrics = const {};
  List<DayLog> _logs = const [];
  var _metric = PregMetric.rhr;
  var _all = true;
  var _offset = 0;
  var _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = widget.summary == null
        ? await HormonalStore.current()
        : (await HormonalStore.pregnancies())
            .where((x) => x.id == widget.summary!.id)
            .firstOrNull;
    final m = await _loadMetrics();
    final logs = await CycleStore.logs();
    if (!mounted) return;
    setState(() {
      _p = p;
      _metrics = m;
      _logs = logs;
      _loaded = true;
    });
  }

  Future<void> _delivered() async {
    final yes = await showHiConfirm(context,
        title: 'Have you delivered?',
        body: 'If you have not delivered, please hit cancel to be returned to '
            'pregnancy insights',
        confirm: 'Yes, I have delivered');
    if (!yes || !mounted || _p == null) return;
    await Navigator.of(context).push(themedRoute(
        (_) => PostpartumOnboardingScreen(pregnancy: _p!),
        name: 'PostpartumOnboardingScreen'));
    _load();
  }

  Future<void> _menu() async {
    final p = _p;
    if (p == null) return;
    final i = await showHiActions(context, title: 'Edit', rows: const [
      (LucideIcons.pencil, 'Edit pregnancy name'),
      (LucideIcons.pencil, 'Edit delivery date'),
      (LucideIcons.pencil, 'Edit delivery method'),
      (LucideIcons.pencil, "Edit baby's birthweight"),
      (LucideIcons.minus, 'Delete pregnancy record'),
    ]);
    if (!mounted || i == null) return;
    if (i == 4) {
      final yes = await showHiConfirm(context,
          title: 'Delete pregnancy record',
          body: 'If you delete this record you will not be able to recover '
              'any data from this pregnancy. Are you sure you want to delete?',
          confirm: 'Yes, delete');
      if (!yes || !mounted) return;
      await HormonalStore.deletePregnancy(p.id);
      bumpHormonal();
      if (!mounted) return;
      Navigator.of(context).pop();
      return;
    }
    await Navigator.of(context).push(themedRoute(
        (_) => PregnancyEditScreen(pregnancy: p, field: i),
        name: 'PregnancyEditScreen'));
    _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final preg = _p;
    if (!_loaded) {
      return const HiPage(title: 'Pregnancy Insights', body: SizedBox());
    }
    if (preg == null) {
      return HiPage(
        title: 'Pregnancy Insights',
        body: Center(
          child: Text('No pregnancy is being followed.',
              style: HI.body.copyWith(color: p.ink2)),
        ),
      );
    }
    final summary = widget.summary != null;
    final due = dayOf(preg.dueOn);
    final delivered = preg.delivered ? dayOf(preg.deliveredOn) : null;
    final day = plusDays(_today(), _offset * 7);
    final post = delivered != null && !day.isBefore(delivered);
    final week = pregnancyWeek(due, day);
    final ppWeek = delivered == null
        ? 0
        : math.max(0, daysBetween(delivered, day) ~/ 7);
    final values = _metrics[_metric] ?? const {};
    final base = baselineOf(values, due);
    final anchor = delivered ?? due;
    final wash = post || summary ? HI.postTop : HI.pregTop;
    final accent = post || summary ? HI.postBlue : HI.mintSoft;

    // The journal: symptoms from conception to today.
    final start = conceptionOf(due);
    final end = delivered == null ? due : plusDays(delivered, 84);
    final span = daysBetween(start, end) + 1;
    final todayIx = daysBetween(start, _today()).clamp(0, span - 1);
    final counts = <String, Set<int>>{};
    for (final l in _logs) {
      final i = daysBetween(start, dayOf(l.date));
      if (i < 0 || i >= span) continue;
      for (final s in l.symptoms) {
        (counts[s] ??= {}).add(i);
      }
    }
    final rows = [for (final e in counts.entries) (e.key, e.value)]
      ..sort((a, b) => b.$2.length.compareTo(a.$2.length));

    return HiPage(
      title: 'Pregnancy Insights',
      wash: wash,
      trailing: summary
          ? SwBarButton(LucideIcons.ellipsis, 'Edit', onTap: _menu)
          : SwBarButton(LucideIcons.settings, 'Settings',
              onTap: () => go(c, const HormonalSettingsScreen())),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x8),
        children: [
          if (summary) ...[
            Text('Pregnancy Summary', style: HI.big.copyWith(color: p.ink)),
            const SizedBox(height: S.x2),
            Text(
                'Delivery Date: ${_dateLong(delivered ?? due)}'
                '${preg.name.isEmpty ? '' : ' · ${preg.name}'}',
                style: HI.rowText.copyWith(color: p.ink)),
          ] else ...[
            Row(children: [
              Pressable(
                onTap: () => setState(() => _offset--),
                semanticLabel: 'Previous week',
                child: Icon(LucideIcons.chevronLeft, size: I.lg, color: p.ink),
              ),
              Text(
                  _offset == 0
                      ? 'TODAY'
                      : '${kWeekdays[day.weekday - 1]}, ${shortMonth(day.month)} '
                              '${day.day}'
                          .toUpperCase(),
                  style: HI.btn.copyWith(color: p.ink)),
              Pressable(
                onTap: _offset >= 0 ? null : () => setState(() => _offset++),
                semanticLabel: 'Next week',
                child: Icon(LucideIcons.chevronRight,
                    size: I.lg,
                    color: p.ink.withValues(alpha: _offset >= 0 ? .3 : 1)),
              ),
            ]),
            const SizedBox(height: S.x3),
            Row(children: [
              Text(post ? 'Postpartum' : 'Week $week',
                  style: HI.big.copyWith(color: p.ink)),
              Container(
                  width: S.hair,
                  height: S.x8,
                  margin: const EdgeInsets.symmetric(horizontal: S.x3),
                  color: HI.rule),
              Icon(post ? LucideIcons.baby : LucideIcons.personStanding,
                  size: I.lg, color: accent),
              const SizedBox(width: S.x2),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                    post
                        ? '4th Trimester'
                        : '${weeksRemaining(due, day)} weeks remaining',
                    style: F.stNote.copyWith(color: accent)),
                Text(
                    post
                        ? 'WEEK $ppWeek'
                        : '${trimesterOrdinal(trimesterOf(week))} TRIMESTER'
                            .toUpperCase(),
                    style: HI.sec.copyWith(color: accent)),
              ]),
            ]),
            if (!post && week >= 37) ...[
              const SizedBox(height: S.x4),
              HiOption('Have you delivered?',
                  plain: true, chevron: true, onTap: _delivered),
            ],
          ],
          const SizedBox(height: S.x8),
          Row(children: [
            for (final m in PregMetric.values) ...[
              HiChip(m == PregMetric.rhr ? 'RHR' : 'HRV',
                  on: _metric == m,
                  fill: accent,
                  lead: Icon(m == PregMetric.rhr
                      ? LucideIcons.heartPulse
                      : LucideIcons.activity),
                  onTap: () => setState(() => _metric = m)),
              const SizedBox(width: S.x2),
            ],
          ]),
          const SizedBox(height: S.x4),
          Row(children: [
            Container(
                width: S.x4,
                height: S.x2,
                decoration: BoxDecoration(
                    color: accent.withValues(alpha: .35),
                    borderRadius: R.rSm)),
            const SizedBox(width: S.x2),
            Expanded(
              child: Text('EXPECTED TREND',
                  style: HI.sec.copyWith(color: p.ink2)),
            ),
            Pressable(
              onTap: () => AppSheet.show(c,
                  title: 'Expected trend',
                  child: Text(
                      'The band is the average change published wearable '
                      'studies of pregnancy report (Sarhaddi et al., JMIR '
                      'mHealth and uHealth 2022; Grym et al., BMC Pregnancy '
                      'and Childbirth 2019): resting heart rate rising to a '
                      'peak and HRV falling to a low around week 33, then '
                      'both returning over the months after birth. It is '
                      'centred on your own median over the 90 days before '
                      'your pregnancy, with your own day-to-day spread. With '
                      'too little data from then, no band is drawn. It is '
                      'not a medical reference.',
                      style: HI.body.copyWith(color: P.of(c).ink2))),
              semanticLabel: 'About the expected trend',
              child: Icon(LucideIcons.info, size: I.md, color: p.ink2),
            ),
          ]),
          const SizedBox(height: S.x3),
          SizedBox(
            height: 295,
            child: CustomPaint(
              painter: _PregChart(
                metric: _metric,
                all: _all,
                base: base,
                points: weeklyMeans(values, due),
                anchorWeek: daysBetween(conceptionOf(due), anchor) / 7,
                anchorLabel: delivered != null
                    ? 'Day of delivery: ${_dateUs(delivered)}'
                    : '${_dateUs(due)} (Due Date)',
                nowWeek: daysBetween(conceptionOf(due), day) / 7,
                ink: p.ink,
                ink2: p.ink2,
                line: accent,
                post: post,
              ),
            ),
          ),
          if (!summary) ...[
            const SizedBox(height: S.x4),
            HiSegments(
                labels: const ['Current Trimester', 'All Trimesters'],
                at: _all ? 1 : 0,
                onChanged: (i) => setState(() => _all = i == 1)),
            const SizedBox(height: S.x4),
            _InsightCard(
              text: weeklyNote(week, postpartum: post, ppWeek: ppWeek),
              onExplore: () => openCoachSheet(c,
                  initialMessage: post
                      ? 'I am in week $ppWeek postpartum. What should I know '
                          'about my recovery, sleep and training?'
                      : 'I am in week $week of my pregnancy. What should I '
                          'know about my heart rate, HRV, sleep and '
                          'training this week?'),
            ),
          ],
          const SizedBox(height: S.x8),
          Row(children: [
            Expanded(
              child: Text(post || summary ? 'Postpartum Journal' : 'Pregnancy Journal',
                  style: HI.big.copyWith(color: p.ink)),
            ),
            Text('Today', style: F.stNote.copyWith(color: p.ink2)),
          ]),
          const SizedBox(height: S.x4),
          Container(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x5, S.x4, S.x4),
            decoration:
                const BoxDecoration(color: HI.card, borderRadius: R.rXl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                      child: Text('SYMPTOMS',
                          style: HI.opt.copyWith(color: p.ink))),
                  Icon(LucideIcons.chevronRight, size: I.md, color: p.ink2),
                ]),
                const SizedBox(height: S.x4),
                HiSymptomRows(
                  days: span,
                  marker: todayIx,
                  rows: rows.take(6).toList(),
                  header: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                            delivered != null
                                ? 'Postpartum\nDelivery: ${delivered.day} '
                                    '${shortMonth(delivered.month)}'
                                : '${trimesterOrdinal(trimesterOf(pregnancyWeek(due, _today())))} '
                                    'Trimester\n${_today().day} '
                                    '${shortMonth(_today().month)}',
                            textAlign: TextAlign.right,
                            style: F.stNote.copyWith(color: p.ink)),
                      ),
                      const SizedBox(height: S.x3),
                      HiTicks(
                          days: span,
                          marker: todayIx,
                          tint: (_) => accent),
                      if (rows.isEmpty) ...[
                        const SizedBox(height: S.x4),
                        Text('No symptoms logged yet.',
                            style: F.stNote.copyWith(color: p.ink2)),
                      ],
                    ],
                  ),
                ),
                if (!summary) ...[
                  const SizedBox(height: S.x6),
                  Pressable(
                    onTap: () async {
                      await Navigator.of(c).push(themedRoute(
                          (_) => const CycleSymptomsScreen(pregnancy: true),
                          name: 'CycleSymptomsScreen'));
                      _load();
                    },
                    semanticLabel: 'Log symptoms',
                    child: Container(
                      height: S.x12,
                      decoration: const BoxDecoration(
                          color: HI.row, borderRadius: R.rLg),
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(LucideIcons.plus, size: I.md, color: p.ink),
                            const SizedBox(width: S.x2),
                            Text('LOG SYMPTOMS',
                                style: HI.btn.copyWith(color: p.ink)),
                          ]),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: S.x8),
          Container(
            padding: const EdgeInsets.all(S.x5),
            decoration:
                const BoxDecoration(color: HI.cardSoft, borderRadius: R.rXl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Medical Disclaimer',
                    style: HI.rowText.copyWith(color: p.ink)),
                const SizedBox(height: S.x3),
                Text(
                    'Pregnancy Insights is not a medical device and cannot '
                    'diagnose or manage medical conditions. It does not '
                    'provide medical advice. Always consult your doctor for '
                    'health concerns and never delay or modify medical care '
                    'based on its information.',
                    style: F.stNote.copyWith(color: p.ink2)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The weekly note in a card with a violet-to-blue rim, and EXPLORE INSIGHTS.
class _InsightCard extends StatelessWidget {
  final String text;
  final VoidCallback onExplore;
  const _InsightCard({required this.text, required this.onExplore});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.all(S.hair + S.half / 2),
      decoration: const BoxDecoration(
        borderRadius: R.rXl,
        gradient: LinearGradient(
            colors: [DC.stripRimA, DC.stripRimB, DC.stripRimC]),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x5, S.x4, S.x5),
        decoration:
            const BoxDecoration(color: HI.floor, borderRadius: R.rXl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: HI.rowText.copyWith(color: p.ink, height: 1.4)),
            const SizedBox(height: S.x4),
            HiLink('Explore insights',
                color: DC.linkViolet, onTap: onExplore),
          ],
        ),
      ),
    );
  }
}

class _PregChart extends CustomPainter {
  final PregMetric metric;
  final bool all;
  final ({double mid, double spread})? base;
  final List<(double, double)> points;
  final double anchorWeek, nowWeek;
  final String anchorLabel;
  final Color ink, ink2, line;
  final bool post;

  _PregChart({
    required this.metric,
    required this.all,
    required this.base,
    required this.points,
    required this.anchorWeek,
    required this.anchorLabel,
    required this.nowWeek,
    required this.ink,
    required this.ink2,
    required this.line,
    required this.post,
  });

  static const _fills = [HI.trim1, HI.trim2, HI.trim3, HI.post];
  static const _bars = [HI.trim1Bar, HI.trim2Bar, HI.trim3Bar, HI.postBar];
  static const _edges = [0.0, 13.0, 27.0, 40.0, 52.0];

  TextPainter _tp(String s, TextStyle st, [double max = 200]) =>
      TextPainter(
          text: TextSpan(text: s, style: st),
          textDirection: TextDirection.ltr,
          maxLines: 2)
        ..layout(maxWidth: max);

  @override
  void paint(Canvas canvas, Size s) {
    final axis = HI.axis.copyWith(color: ink2);
    // The weeks shown.
    var w0 = 0.0, w1 = 52.0;
    if (!all) {
      final t = post ? 3 : trimesterOf(nowWeek.floor() + 1) - 1;
      w0 = _edges[t];
      w1 = _edges[t + 1] + 1;
    }
    // The values shown.
    final ys = <double>[
      for (final pt in points)
        if (pt.$1 >= w0 && pt.$1 <= w1) pt.$2,
    ];
    if (base != null) {
      for (var w = w0; w <= w1; w += 1) {
        final b = expectedBand(metric, w, base!);
        ys..add(b.$1)..add(b.$2);
      }
    }
    var lo = ys.isEmpty ? (metric == PregMetric.rhr ? 40.0 : 20.0) : ys.reduce(math.min);
    var hi = ys.isEmpty ? (metric == PregMetric.rhr ? 80.0 : 120.0) : ys.reduce(math.max);
    final pad = math.max(4.0, (hi - lo) * .15);
    lo = (lo - pad).floorToDouble();
    hi = (hi + pad).ceilToDouble();
    const left = 30.0, top = 30.0, bottom = 44.0;
    final plot = Rect.fromLTRB(left, top, s.width, s.height - bottom);
    double x(double w) => plot.left + (w - w0) / (w1 - w0) * plot.width;
    double y(double v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;

    // Grid and its labels.
    for (var i = 0; i <= 4; i++) {
      final v = lo + (hi - lo) * i / 4;
      final yy = y(v);
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy),
          Paint()..color = HI.rule);
      final tp = _tp(v.round().toString(), axis);
      tp.paint(canvas, Offset(0, yy - tp.height / 2));
    }

    // The expected band, tinted by trimester.
    if (base != null) {
      for (var t = 0; t < 4; t++) {
        final a = math.max(_edges[t], w0), b = math.min(_edges[t + 1], w1);
        if (b <= a) continue;
        final path = Path();
        const n = 12;
        for (var k = 0; k <= n; k++) {
          final w = a + (b - a) * k / n;
          final yy = y(expectedBand(metric, w, base!).$2);
          k == 0 ? path.moveTo(x(w), yy) : path.lineTo(x(w), yy);
        }
        for (var k = n; k >= 0; k--) {
          final w = a + (b - a) * k / n;
          path.lineTo(x(w), y(expectedBand(metric, w, base!).$1));
        }
        path.close();
        canvas.drawPath(path, Paint()..color = _fills[t].withValues(alpha: .9));
      }
    }

    // The person's weekly line, up to now.
    final pts = [
      for (final pt in points)
        if (pt.$1 >= w0 && pt.$1 <= math.min(w1, nowWeek + .5))
          Offset(x(pt.$1), y(pt.$2)),
    ];
    if (pts.length >= 2) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = line
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round);
    } else if (pts.length == 1) {
      canvas.drawCircle(pts.first, 3, Paint()..color = line);
    }

    // The due date (or delivery) rule with its label.
    if (anchorWeek >= w0 && anchorWeek <= w1) {
      final ax = x(anchorWeek);
      for (var yy = plot.top; yy < plot.bottom; yy += 6) {
        canvas.drawLine(Offset(ax, yy), Offset(ax, yy + 3),
            Paint()
              ..color = ink
              ..strokeWidth = 1);
      }
      final tp = _tp(anchorLabel, HI.axisLg.copyWith(color: ink));
      tp.paint(canvas,
          Offset((ax - tp.width + 20).clamp(0.0, s.width - tp.width), 4));
    }

    // The axis: trimester bars and names, or week numbers.
    final barY = plot.bottom + 6;
    if (all) {
      const names = ['1st\nTrimester', '2nd\nTrimester', '3rd\nTrimester',
          'Post-\npartum'];
      for (var t = 0; t < 4; t++) {
        final a = x(_edges[t]) + 1, b = x(_edges[t + 1]) - 1;
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTRB(a, barY, b, barY + 3), const Radius.circular(2)),
            Paint()..color = _bars[t]);
        final cur = post ? t == 3 : trimesterOf(nowWeek.floor() + 1) - 1 == t;
        final tp = _tp(names[t],
            axis.copyWith(color: cur ? ink : ink2, height: 1.3));
        tp.paint(canvas, Offset(a, barY + 8));
      }
    } else {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTRB(plot.left, barY, plot.right, barY + 3),
              const Radius.circular(2)),
          Paint()..color = line);
      for (var w = w0.ceil(); w <= w1; w++) {
        final tp = _tp('$w',
            axis.copyWith(color: w == nowWeek.floor() + 1 ? ink : ink2));
        tp.paint(canvas, Offset(x(w.toDouble()) - tp.width / 2, barY + 10));
      }
    }
  }

  @override
  bool shouldRepaint(_PregChart o) => true;
}

// ───────────────────────────── postpartum ──────────────────────────────────

class PostpartumOnboardingScreen extends StatefulWidget {
  final Pregnancy pregnancy;
  final int start;
  const PostpartumOnboardingScreen(
      {super.key, required this.pregnancy, this.start = 0});

  @override
  State<PostpartumOnboardingScreen> createState() =>
      _PostpartumOnboardingScreenState();
}

class _PostpartumOnboardingScreenState
    extends State<PostpartumOnboardingScreen> {
  late int _at = widget.start;
  late DateTime _born = _today();
  String? _children;
  String _lbs = '', _oz = '';
  String? _method;
  bool _hide = false;

  void _back() => _at == 0
      ? Navigator.of(context).pop()
      : setState(() => _at--);
  void _next() => setState(() => _at++);

  Future<void> _finish() async {
    final lbs = int.tryParse(_lbs), oz = int.tryParse(_oz) ?? 0;
    final grams = lbs == null ? null : ((lbs * 16 + oz) * 28.3495).round();
    await HormonalStore.savePregnancy(widget.pregnancy.copyWith(
      deliveredOn: dayKey(_born),
      children: _children ?? '',
      weightG: grams,
      method: _method ?? '',
      hideMetrics: _hide,
    ));
    if (!mounted) return;
    await applyHormonal(
        context, HormonalPrefs.settings.copyWith(mode: 'postpartum'));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    const title = 'Postpartum Onboarding';
    String step(int n) => 'Step $n of 5';
    Widget ask(String q, Widget body, {bool top = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!top) const Spacer(),
              const SizedBox(height: S.x4),
              Text(q, style: HI.q.copyWith(color: p.ink)),
              const SizedBox(height: S.x6),
              body,
              if (top) const Spacer(),
              const SizedBox(height: S.x4),
            ],
          ),
        );
    Widget foot(bool ready) => Column(mainAxisSize: MainAxisSize.min, children: [
          HiButton('Next', onTap: ready ? _next : null),
          const SizedBox(height: S.x3),
          Pressable(
            onTap: _next,
            semanticLabel: 'Skip',
            child: SizedBox(
              height: S.x10,
              child: Center(
                  child: Text('SKIP', style: HI.btn.copyWith(color: p.ink))),
            ),
          ),
        ]);
    switch (_at) {
      case 0:
        return HiPage(
          title: '',
          onLead: _back,
          footSide: S.x6,
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(child: HiArt(HiArtKind.book)),
                Text('Welcome to a new chapter',
                    style: HI.q.copyWith(color: p.ink)),
                const SizedBox(height: S.x4),
                Text(
                    'Locus is here to support you as you enter the postpartum '
                    "phase of your parenting journey. Tap 'next' to add "
                    'details about your birth experience and then continue '
                    'on to the postpartum experience.',
                    style: HI.body.copyWith(color: p.ink2)),
                const SizedBox(height: S.x8),
              ],
            ),
          ),
          foot: HiButton('Next', onTap: _next),
        );
      case 1:
        return HiPage(
          title: title,
          step: step(1),
          onLead: _back,
          body: ask(
            'When did you give birth?',
            HiDateWheel(
                value: _born,
                first: plusDays(_today(), -365),
                last: _today(),
                onChanged: (d) => _born = d),
          ),
          foot: foot(true),
        );
      case 2:
        return HiPage(
          title: title,
          step: step(2),
          onLead: _back,
          body: ask(
            'How many children did you give birth to?',
            Column(children: [
              for (final (k, label) in const [
                ('single', 'Single child'),
                ('twins', 'Twins'),
                ('triplets', 'Triplets or higher order multiples'),
              ]) ...[
                HiOption(label,
                    lead: const Icon(LucideIcons.baby),
                    selected: _children == k,
                    onTap: () => setState(() => _children = k)),
                const SizedBox(height: S.x3),
              ],
            ]),
          ),
          foot: foot(_children != null),
        );
      case 3:
        Widget box(String hint, String unit, ValueChanged<String> on) =>
            Expanded(
              child: Container(
                height: S.x12 - S.x1,
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                decoration: BoxDecoration(
                  color: HI.field,
                  borderRadius: R.rSm,
                  border: Border.all(color: HI.rule),
                ),
                child: Row(children: [
                  Expanded(
                    child: AppField(
                      bare: true,
                      hint: '--',
                      initialValue: hint,
                      keyboardType: TextInputType.number,
                      semanticLabel: unit,
                      textStyle: HI.rowText,
                      onChanged: (v) => setState(() => on(v)),
                    ),
                  ),
                  Text(unit, style: HI.rowText.copyWith(color: p.ink2)),
                ]),
              ),
            );
        return HiPage(
          title: title,
          step: step(3),
          onLead: _back,
          body: ask(
            'How much did your baby weigh at birth?',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("BABY'S WEIGHT", style: HI.sec.copyWith(color: p.ink)),
                const SizedBox(height: S.x3),
                Row(children: [
                  box(_lbs, 'lbs', (v) => _lbs = v),
                  const SizedBox(width: S.x4),
                  box(_oz, 'oz', (v) => _oz = v),
                ]),
              ],
            ),
            top: true,
          ),
          foot: foot(int.tryParse(_lbs) != null),
        );
      case 4:
        return HiPage(
          title: title,
          step: step(4),
          onLead: _back,
          body: ask(
            'What was the delivery method?',
            Column(children: [
              for (final (k, label) in kDeliveryMethods) ...[
                HiOption(label,
                    selected: _method == k,
                    onTap: () => setState(() => _method = k)),
                const SizedBox(height: S.x3),
              ],
            ]),
          ),
          foot: foot(_method != null),
        );
      default:
        return HiPage(
          title: title,
          step: step(5),
          onLead: _back,
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(),
                Text('Continue to Postpartum',
                    style: HI.q.copyWith(color: p.ink)),
                const SizedBox(height: S.x3),
                Text(
                    'Keep this feature on and watch as your body slowly '
                    'adjusts during the "fourth trimester." You\'ll notice '
                    'your HRV and RHR gradually returning to your '
                    'pre-pregnancy baseline.',
                    style: HI.body.copyWith(color: p.ink2)),
                const SizedBox(height: S.x6),
                Container(
                  padding: const EdgeInsets.all(S.x5),
                  decoration: const BoxDecoration(
                      color: HI.cardSoft, borderRadius: R.rXl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(LucideIcons.eyeOff, size: I.lg, color: p.ink2),
                        const SizedBox(width: S.x3),
                        Expanded(
                          child: Text('Option to hide metrics',
                              style: HI.rowText.copyWith(color: p.ink)),
                        ),
                        HiSwitch(
                            on: _hide,
                            label: 'Hide metrics',
                            onChanged: (v) => setState(() => _hide = v)),
                      ]),
                      const SizedBox(height: S.x3),
                      Text(
                          'During this time, consider temporarily hiding your '
                          'sleep and recovery scores to ease pressure and '
                          'prioritize healing. Toggle "Hide metrics" to remove '
                          'these scores from Home, and reverse at any time in '
                          'Hormonal Insights settings.',
                          style: F.stNote.copyWith(color: p.ink2)),
                    ],
                  ),
                ),
                const SizedBox(height: S.x6),
              ],
            ),
          ),
          foot: HiButton('Continue to postpartum', onTap: _finish),
        );
    }
  }
}

// ───────────────────────── previous pregnancies ────────────────────────────

class PreviousPregnanciesScreen extends StatefulWidget {
  const PreviousPregnanciesScreen({super.key});

  @override
  State<PreviousPregnanciesScreen> createState() =>
      _PreviousPregnanciesScreenState();
}

class _PreviousPregnanciesScreenState extends State<PreviousPregnanciesScreen> {
  List<Pregnancy> _list = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await HormonalStore.pregnancies();
    if (mounted) {
      setState(() => _list = [
            for (final x in all)
              if (x.archived || x.delivered) x
          ]);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return HiPage(
      title: 'Previous Pregnancies',
      body: ListView(
        padding: const EdgeInsets.all(S.x4),
        children: [
          if (_list.isEmpty)
            Text('No previous pregnancies.',
                style: HI.body.copyWith(color: p.ink2)),
          for (final x in _list) ...[
            HiOption(
              x.name.isNotEmpty
                  ? x.name
                  : 'Delivery date ${_dateLong(dayOf(x.delivered ? x.deliveredOn : x.dueOn))}',
              lead: const Icon(LucideIcons.personStanding),
              onTap: () async {
                await Navigator.of(c).push(themedRoute(
                    (_) => PregnancyInsightsScreen(summary: x),
                    name: 'PregnancyInsightsScreen'));
                _load();
              },
            ),
            const SizedBox(height: S.x3),
          ],
        ],
      ),
    );
  }
}

/// One edit from the pregnancy menu: 0 name, 1 delivery date, 2 method,
/// 3 birth weight.
class PregnancyEditScreen extends StatefulWidget {
  final Pregnancy pregnancy;
  final int field;
  const PregnancyEditScreen(
      {super.key, required this.pregnancy, required this.field});

  @override
  State<PregnancyEditScreen> createState() => _PregnancyEditScreenState();
}

class _PregnancyEditScreenState extends State<PregnancyEditScreen> {
  late String _name = widget.pregnancy.name;
  late DateTime _date = dayOf(widget.pregnancy.delivered
      ? widget.pregnancy.deliveredOn
      : widget.pregnancy.dueOn);
  late String? _method =
      widget.pregnancy.method.isEmpty ? null : widget.pregnancy.method;
  late String _lbs = widget.pregnancy.weightG == null
      ? ''
      : '${(widget.pregnancy.weightG! / 28.3495) ~/ 16}';
  late String _oz = widget.pregnancy.weightG == null
      ? ''
      : '${((widget.pregnancy.weightG! / 28.3495) % 16).round()}';
  var _dirty = false;

  Future<void> _save() async {
    final x = widget.pregnancy;
    final lbs = int.tryParse(_lbs), oz = int.tryParse(_oz) ?? 0;
    final next = switch (widget.field) {
      0 => x.copyWith(name: _name.trim()),
      1 => x.delivered
          ? x.copyWith(deliveredOn: dayKey(_date))
          : x.copyWith(dueOn: dayKey(_date)),
      2 => x.copyWith(method: _method ?? ''),
      _ => x.copyWith(
          weightG: lbs == null ? null : ((lbs * 16 + oz) * 28.3495).round()),
    };
    await HormonalStore.savePregnancy(next);
    bumpHormonal();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final title = const [
      'Edit pregnancy name',
      'Edit delivery date',
      'Edit delivery method',
      "Edit baby's birthweight",
    ][widget.field];
    final Widget body = switch (widget.field) {
      0 => Padding(
          padding: const EdgeInsets.all(S.x4),
          child: Column(children: [
            Container(
              height: S.x12 - S.x1,
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              decoration: BoxDecoration(
                color: HI.field,
                borderRadius: R.rSm,
                border: Border.all(color: _dirty ? p.ink2 : HI.rule),
              ),
              child: AppField(
                bare: true,
                initialValue: _name,
                semanticLabel: 'Pregnancy name',
                textCapitalization: TextCapitalization.words,
                textStyle: HI.rowText,
                onChanged: (v) => setState(() {
                  _name = v;
                  _dirty = true;
                }),
              ),
            ),
          ]),
        ),
      1 => Padding(
          padding: const EdgeInsets.all(S.x4),
          child: Column(children: [
            const Spacer(),
            HiDateWheel(
                value: _date,
                first: plusDays(_today(), -730),
                last: plusDays(_today(), 280),
                onChanged: (d) => setState(() {
                      _date = d;
                      _dirty = true;
                    })),
            const Spacer(),
          ]),
        ),
      2 => ListView(
          padding: const EdgeInsets.all(S.x4),
          children: [
            for (final (k, label) in kDeliveryMethods) ...[
              HiOption(label,
                  selected: _method == k,
                  onTap: () => setState(() {
                        _method = k;
                        _dirty = true;
                      })),
              const SizedBox(height: S.x3),
            ],
          ],
        ),
      _ => Padding(
          padding: const EdgeInsets.all(S.x4),
          child: Row(children: [
            for (final (v, unit) in [(_lbs, 'lbs'), (_oz, 'oz')]) ...[
              Expanded(
                child: Container(
                  height: S.x12 - S.x1,
                  padding: const EdgeInsets.symmetric(horizontal: S.x4),
                  decoration: BoxDecoration(
                      color: HI.field,
                      borderRadius: R.rSm,
                      border: Border.all(color: HI.rule)),
                  child: Row(children: [
                    Expanded(
                      child: AppField(
                        bare: true,
                        hint: '--',
                        initialValue: v,
                        semanticLabel: unit,
                        keyboardType: TextInputType.number,
                        textStyle: HI.rowText,
                        onChanged: (s) => setState(() {
                          unit == 'lbs' ? _lbs = s : _oz = s;
                          _dirty = true;
                        }),
                      ),
                    ),
                    Text(unit, style: HI.rowText.copyWith(color: p.ink2)),
                  ]),
                ),
              ),
              if (unit == 'lbs') const SizedBox(width: S.x4),
            ],
          ]),
        ),
    };
    return HiPage(
      title: title,
      body: body,
      foot: HiButton('Save', onTap: _dirty ? _save : null),
    );
  }
}
