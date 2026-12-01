// YOUR PATTERNS — the shape of the person's own weeks, from the Health tab:
// this week against their usual, their weekday rhythm, their body clock and
// when they train (compute/personal_patterns.dart). Every figure is a mean of
// their own days; a section without enough days says what it is waiting for.

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../compute/personal_patterns.dart';
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../state/duration_format.dart';
import '../ui2.dart';
import 'dial_parts.dart';
import 'home_screen.dart' show repoOf;
import 'home/home_data.dart' show envValue;
import 'trend_view.dart' show shiftDay;

/// Everything the screen shows, loaded once.
class PatternsData {
  final List<WeekVsUsual> week;
  final Map<PatternMetric, WeekdayRhythm> rhythm;
  final TrainingTimes? training;

  /// The analytics rollup's body clock: its chronotype label, mid-sleep on
  /// free and work days (hours after midnight) and social jetlag (hours).
  final String? chronotype;
  final double? midFreeH, midWorkH, jetlagH;

  const PatternsData({
    this.week = const [],
    this.rhythm = const {},
    this.training,
    this.chronotype,
    this.midFreeH,
    this.midWorkH,
    this.jetlagH,
  });

  static Future<PatternsData> load(LocalRepository repo, String today) async {
    final series = {
      PatternMetric.recovery: await dialSeries(repo, 'recovery'),
      PatternMetric.sleep: await dialSeries(repo, 'tst_min'),
      PatternMetric.strain: await dialSeries(repo, 'strain'),
    };
    final from = DateTime.parse(shiftDay(today, -kPatternWeeks * 7));
    final to = DateTime.parse(shiftDay(today, 1));
    final starts = [
      for (final s in await repo.getSessions(
          from: from.millisecondsSinceEpoch ~/ 1000,
          to: to.millisecondsSinceEpoch ~/ 1000,
          includeDetected: false))
        if (s['start_ts'] is num) (s['start_ts'] as num).toInt(),
    ];
    Map<String, dynamic>? chrono, sjl;
    try {
      final cd = await repo.getInsights();
      chrono = envValue(cd['chronotype']);
      sjl = envValue(cd['social_jetlag']);
    } catch (_) {}
    final label = chrono?['type_label']?.toString();
    return PatternsData(
      week: [
        for (final m in PatternMetric.values) ?weekVsUsual(m, series[m]!, today),
      ],
      rhythm: {
        for (final m in PatternMetric.values)
          m: ?weekdayRhythm(m, series[m]!, today),
      },
      training: trainingTimes(starts, series[PatternMetric.recovery]!),
      chronotype: label == null || label.isEmpty ? null : label,
      midFreeH: (sjl?['mid_sleep_free_h'] as num?)?.toDouble(),
      midWorkH: (sjl?['mid_sleep_work_h'] as num?)?.toDouble(),
      jetlagH: (sjl?['abs_hours'] as num?)?.toDouble(),
    );
  }
}

/// A metric's value as the screen writes it.
String patternValue(PatternMetric m, double v) => switch (m) {
      PatternMetric.recovery => '${v.round()}%',
      PatternMetric.sleep => durationText(v.round()),
      PatternMetric.strain => v.toStringAsFixed(1),
    };

/// "04:30" for 4.5 hours after midnight.
String _clockH(double h) {
  final m = ((h % 24) * 60).round();
  return '${(m ~/ 60).toString().padLeft(2, '0')}:'
      '${(m % 60).toString().padLeft(2, '0')}';
}

class YourPatternsScreen extends StatefulWidget {
  final PatternsData? data;
  const YourPatternsScreen({super.key, this.data});

  @override
  State<YourPatternsScreen> createState() => _YourPatternsScreenState();
}

class _YourPatternsScreenState extends State<YourPatternsScreen> {
  PatternsData? _d;
  PatternMetric _metric = PatternMetric.recovery;

  @override
  void initState() {
    super.initState();
    _d = widget.data;
    if (_d == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
    }
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    PatternsData d;
    try {
      d = repo == null
          ? const PatternsData()
          : await PatternsData.load(repo, todayLabel());
    } catch (_) {
      d = const PatternsData();
    }
    if (mounted) setState(() => _d = d);
  }

  @override
  Widget build(BuildContext c) {
    final d = _d;
    return DialScaffold(
      title: 'Your Patterns',
      children: [
        const SizedBox(height: S.x10),
        Text('How your weeks run',
            style: F.dTitle.copyWith(color: DC.ink)),
        const SizedBox(height: S.x1 + S.hair),
        Text(
          'Read from your own last $kPatternWeeks weeks. Each section waits '
          'until it has enough of your days to say something.',
          style: F.dBody.copyWith(color: DC.ink3),
        ),
        const SizedBox(height: S.x6),
        if (d == null)
          const Padding(
            padding: EdgeInsets.all(S.x8),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          _section('THIS WEEK'),
          _card(d.week.isEmpty
              ? _waiting('Needs four days this week and two weeks before it.')
              : Column(children: [
                  for (final w in d.week) _weekRow(w),
                ])),
          const SizedBox(height: S.x6),
          _section('YOUR WEEKDAYS'),
          _card(Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RangeSegments(
                [for (final m in PatternMetric.values) m.label],
                _metric.index,
                (i) => setState(() => _metric = PatternMetric.values[i]),
                width: null,
              ),
              const SizedBox(height: S.x4),
              if (d.rhythm[_metric] case final r?) ...[
                SizedBox(
                  height: S.x16 + S.x8,
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _WeekdayPaint(r),
                  ),
                ),
                const SizedBox(height: S.x2),
                Row(children: [
                  for (final n in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                    Expanded(
                      child: Text(n,
                          textAlign: TextAlign.center,
                          style: F.dLegend.copyWith(color: DC.ink3)),
                    ),
                ]),
                const SizedBox(height: S.x3),
                Text(_rhythmWords(r), style: F.dBody.copyWith(color: DC.ink2)),
              ] else
                _waiting('Needs $kWeekdayMinDays of each of five weekdays.'),
            ],
          )),
          const SizedBox(height: S.x6),
          _section('YOUR BODY CLOCK'),
          _card(d.chronotype == null && d.jetlagH == null
              ? _waiting('Needs a few work nights and a few free nights.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (d.chronotype case final t?)
                      Text(t, style: F.dHead.copyWith(color: DC.ink)),
                    if (d.midFreeH != null && d.midWorkH != null) ...[
                      const SizedBox(height: S.x2),
                      Text(
                        'The middle of your sleep falls at '
                        '${_clockH(d.midFreeH!)} on free days and '
                        '${_clockH(d.midWorkH!)} on work days.',
                        style: F.dBody.copyWith(color: DC.ink2),
                      ),
                    ],
                    if (d.jetlagH case final j?) ...[
                      const SizedBox(height: S.x2),
                      Text(
                        j < .5
                            ? 'Your weekends barely move your clock.'
                            : 'Your weekends shift your clock by '
                                '${durationText((j * 60).round())}: like flying '
                                'a time zone and back each week.',
                        style: F.dBody.copyWith(color: DC.ink2),
                      ),
                    ],
                  ],
                )),
          const SizedBox(height: S.x6),
          _section('WHEN YOU TRAIN'),
          _card(d.training == null
              ? _waiting('Needs $kSlotMinSessions logged sessions.')
              : _training(d.training!)),
          const SizedBox(height: S.x8),
        ],
      ],
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(bottom: S.x3),
        child: Text(t, style: F.dNav.copyWith(color: DC.ink)),
      );

  Widget _card(Widget child) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(S.x4),
        decoration: const BoxDecoration(color: DC.weekCard, borderRadius: R.rLg),
        child: child,
      );

  Widget _waiting(String why) =>
      Text(why, style: F.dBody.copyWith(color: DC.ink3));

  Widget _weekRow(WeekVsUsual w) => Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x2),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(w.metric.label, style: F.dBody.copyWith(color: DC.ink)),
                Text('usual ${patternValue(w.metric, w.usual)}',
                    style: F.dText.copyWith(color: DC.ink3)),
              ],
            ),
          ),
          Text(patternValue(w.metric, w.week),
              style: F.nRow.copyWith(color: DC.ink)),
          const SizedBox(width: S.x3),
          SizedBox(
            width: S.x16,
            child: Align(
              alignment: Alignment.centerRight,
              child: PatternDeltaChip(w),
            ),
          ),
        ]),
      );

  String _rhythmWords(WeekdayRhythm r) {
    final name = r.metric == PatternMetric.sleep
        ? 'You sleep'
        : 'Your ${r.metric.label}';
    if (r.best == null) {
      return '$name about the same every day of the week: '
          '${patternValue(r.metric, r.mean)} on average.';
    }
    final hi = r.byWeekday[r.best! - 1]!, lo = r.byWeekday[r.worst! - 1]!;
    return switch (r.metric) {
      PatternMetric.sleep => '$name longest on ${weekdayName(r.best!)}s '
          '(${patternValue(r.metric, hi)}) and shortest on '
          '${weekdayName(r.worst!)}s (${patternValue(r.metric, lo)}).',
      PatternMetric.strain => 'Your hardest day is usually '
          '${weekdayName(r.best!)} (${patternValue(r.metric, hi)}), your '
          'easiest ${weekdayName(r.worst!)} (${patternValue(r.metric, lo)}).',
      PatternMetric.recovery => '$name is highest on ${weekdayName(r.best!)}s '
          '(${patternValue(r.metric, hi)}) and lowest on '
          '${weekdayName(r.worst!)}s (${patternValue(r.metric, lo)}).',
    };
  }

  Widget _training(TrainingTimes t) {
    final total = t.counts.values.fold(0, (a, b) => a + b);
    final m = t.morningNext, e = t.eveningNext;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'You train most in the ${t.usual.label.toLowerCase()}: '
          '${(t.usualShare * 100).round()}% of $total sessions.',
          style: F.dBody.copyWith(color: DC.ink2),
        ),
        const SizedBox(height: S.x3),
        for (final s in TrainSlot.values)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x1),
            child: Row(children: [
              SizedBox(
                width: S.x16 + S.x4,
                child: Text(s.label, style: F.dText.copyWith(color: DC.ink2)),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) => Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      height: S.x2,
                      width: box.maxWidth * (t.counts[s] ?? 0) / total,
                      decoration: BoxDecoration(
                        color: s == t.usual ? C.dialStrain : DC.track,
                        borderRadius: R.rPill,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: S.x8,
                child: Text('${t.counts[s] ?? 0}',
                    textAlign: TextAlign.right,
                    style: F.nSmall.copyWith(color: DC.ink2)),
              ),
            ]),
          ),
        if (m != null && e != null) ...[
          const SizedBox(height: S.x3),
          Text(
            (m - e).abs() < 3
                ? 'Your Recovery the next morning is about the same after '
                    'morning and evening sessions.'
                : 'Your Recovery the next morning averages '
                    '${(m - e).abs().round()} points higher after '
                    '${m > e ? 'morning' : 'evening'} sessions '
                    '(${m.round()}% against ${e.round()}%).',
            style: F.dBody.copyWith(color: DC.ink2),
          ),
        ],
      ],
    );
  }
}

/// Seven columns, Monday first, from a common floor; the best day lit, a
/// line at the overall mean.
class _WeekdayPaint extends CustomPainter {
  final WeekdayRhythm r;
  _WeekdayPaint(this.r);

  @override
  void paint(Canvas canvas, Size s) {
    final vals = r.byWeekday.whereType<double>();
    final hi = vals.reduce((a, b) => a > b ? a : b);
    final lo = vals.reduce((a, b) => a < b ? a : b);
    // A floor below the lowest day so the differences show, never below 0.
    final floor = (lo - (hi - lo) * 1.2).clamp(0.0, double.infinity);
    final span = (hi - floor) <= 0 ? 1.0 : hi - floor;
    final col = s.width / 7;
    final w = col * .46;
    for (var i = 0; i < 7; i++) {
      final v = r.byWeekday[i];
      if (v == null) continue;
      final h = s.height * ((v - floor) / span).clamp(.04, 1.0);
      final lit = r.best == i + 1;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(col * i + (col - w) / 2, s.height - h, w, h),
          const Radius.circular(S.x1),
        ),
        Paint()..color = lit ? C.dialStrain : DC.ink3.withValues(alpha: .45),
      );
    }
    final y = s.height - s.height * ((r.mean - floor) / span).clamp(0.0, 1.0);
    canvas.drawLine(Offset(0, y), Offset(s.width, y),
        Paint()
          ..color = DC.ink3
          ..strokeWidth = S.hair);
  }

  @override
  bool shouldRepaint(_WeekdayPaint o) => o.r != r;
}

/// This week against the usual, as Trend View's chip: a solid triangle and
/// the difference. Worse is amber; better keeps a mint triangle on white
/// figures (never green words); strain, neither good nor bad, stays grey,
/// and so does a change too small to name.
class PatternDeltaChip extends StatelessWidget {
  final WeekVsUsual w;
  const PatternDeltaChip(this.w, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final diff = w.week - w.usual;
    final flat = diff.abs() < w.metric.minGap / 2;
    final up = diff > 0;
    final bool? better =
        flat || w.metric == PatternMetric.strain ? null : up;
    final text = switch (w.metric) {
      PatternMetric.recovery => '${diff.abs().round()}%',
      PatternMetric.sleep => durationText(diff.abs().round()),
      PatternMetric.strain => diff.abs().toStringAsFixed(1),
    };
    final tone = better == null ? p.ink2 : (better ? C.optimal : TV.worseInk);
    return Semantics(
      label: flat
          ? 'about your usual'
          : '$text ${up ? 'above' : 'below'} your usual',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: S.x1 + S.half, vertical: S.half),
        decoration: BoxDecoration(
          color: better == false ? TV.worse : p.card2,
          borderRadius: R.rSm,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!flat) ...[
            CustomPaint(
              size: const Size(S.x2 + S.half, S.x2),
              painter: _Tri(tone, up),
            ),
            const SizedBox(width: S.x1),
          ],
          Text(flat ? 'usual' : text,
              maxLines: 1,
              style: F.num(F.over).copyWith(
                  color: better == false ? TV.worseInk : p.ink,
                  fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

class _Tri extends CustomPainter {
  final Color color;
  final bool up;
  _Tri(this.color, this.up);

  @override
  void paint(Canvas canvas, Size s) {
    final path = up
        ? (Path()
          ..moveTo(s.width / 2, 0)
          ..lineTo(s.width, s.height)
          ..lineTo(0, s.height))
        : (Path()
          ..moveTo(0, 0)
          ..lineTo(s.width, 0)
          ..lineTo(s.width / 2, s.height));
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Tri o) => o.color != color || o.up != up;
}
