// YOUR PATTERNS — the shape of the person's own weeks, from the Health tab:
// this week against their usual, their weekday rhythm, their body clock and
// when they train (compute/personal_patterns.dart). Every figure is a mean of
// their own days; a section without enough days says what it is waiting for.

import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/personal_patterns.dart';
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../state/duration_format.dart';
import '../ui2.dart';
import 'dial_parts.dart';
import 'home_screen.dart' show repoOf;
import 'home/home_data.dart' show envValue;
import 'trend_view.dart' show shiftDay, trendRecoveryColor;

/// Everything the screen shows, loaded once.
class PatternsData {
  final List<WeekVsUsual> week;
  final Map<PatternMetric, WeekdayRhythm> rhythm;
  final TrainingTimes? training;

  /// The analytics rollup's body clock: its chronotype label, mid-sleep on
  /// free and work days (hours after midnight) and social jetlag (hours).
  final String? chronotype;
  final double? midFreeH, midWorkH, jetlagH;

  /// The fun ones: recovery after hard against easy days, after long against
  /// short nights, weekday against weekend sleep, the strain mix, and twelve
  /// weeks of recovery.
  final GroupMeans? afterHard, afterLongSleep, weekendSleep;
  final List<int>? strainBands;
  final List<double?>? recoveryWeeks;

  const PatternsData({
    this.week = const [],
    this.rhythm = const {},
    this.training,
    this.chronotype,
    this.midFreeH,
    this.midWorkH,
    this.jetlagH,
    this.afterHard,
    this.afterLongSleep,
    this.weekendSleep,
    this.strainBands,
    this.recoveryWeeks,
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
      afterHard: recoveryAfterStrain(series[PatternMetric.strain]!,
          series[PatternMetric.recovery]!, today),
      afterLongSleep: recoveryBySleep(series[PatternMetric.sleep]!,
          series[PatternMetric.recovery]!, today),
      weekendSleep: sleepWeekdayVsWeekend(series[PatternMetric.sleep]!, today),
      strainBands: strainMix(series[PatternMetric.strain]!, today),
      recoveryWeeks: weeklyMeans(series[PatternMetric.recovery]!, today),
    );
  }
}

/// The Home dials' finish for a bar [t] thick: square ends with the corners
/// rounded to 28% of the thickness (Ring's softEnds).
BorderRadius _endR(double t) => BorderRadius.circular(t * .28);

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
              : IntrinsicHeight(
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < d.week.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: S.x3),
                              child: VerticalDivider(
                                  width: 1, thickness: 1, color: DC.line),
                            ),
                          Expanded(child: _weekTile(d.week[i])),
                        ],
                      ]),
                )),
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
          _section('LAST $kPatternWeeks WEEKS'),
          _card(d.recoveryWeeks == null
              ? _waiting('Needs four weeks of Recovery.')
              : _twelveWeeks(d.recoveryWeeks!)),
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
          const SizedBox(height: S.x6),
          _section('SLEEP AND RECOVERY'),
          _card(d.afterLongSleep == null
              ? _waiting('Needs $kGroupMinDays days after long nights and '
                  '$kGroupMinDays after short ones.')
              : _compare(
                  d.afterLongSleep!,
                  'After 7 h or more',
                  'After under 7 h',
                  recovery: true,
                  words: (g) => _gapWords(
                      g, 'Your Recovery', 'after a long night than a short one'))),
          const SizedBox(height: S.x6),
          _section('AFTER HARD DAYS'),
          _card(d.afterHard == null
              ? _waiting('Needs $kGroupMinDays hard days (strain 14 or more) '
                  'and $kGroupMinDays easy ones (under 10).')
              : _compare(
                  d.afterHard!,
                  'After hard days',
                  'After easy days',
                  recovery: true,
                  words: (g) => _gapWords(
                      g, 'Your next-morning Recovery', 'after a hard day than an easy one'))),
          const SizedBox(height: S.x6),
          _section('WEEKDAYS AND WEEKENDS'),
          _card(d.weekendSleep == null
              ? _waiting('Needs $kGroupMinDays weekdays and $kGroupMinDays '
                  'weekend days of sleep.')
              : _compare(d.weekendSleep!, 'Mon to Fri', 'Sat and Sun',
                  recovery: false, words: _weekendWords)),
          const SizedBox(height: S.x6),
          _section('YOUR STRAIN MIX'),
          _card(d.strainBands == null
              ? _waiting('Needs two weeks of strain.')
              : _strainMix(d.strainBands!)),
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
        padding: const EdgeInsets.all(kDialPad),
        decoration: dialCard(),
        child: child,
      );

  Widget _waiting(String why) =>
      Text(why, style: F.dBody.copyWith(color: DC.ink3));

  /// A metric's colour, as its own screens draw it: Recovery in its band's
  /// colour, Sleep and Strain in their dial blues.
  Color _toneOf(WeekVsUsual w) => switch (w.metric) {
        PatternMetric.recovery => trendRecoveryColor(w.week),
        PatternMetric.sleep => C.dialSleep,
        PatternMetric.strain => C.dialStrain,
      };

  /// One metric of the week, side by side with the others: its name, the
  /// week's figure, a meter with the week filled in its colour and a white
  /// tick where the usual sits, then the change.
  Widget _weekTile(WeekVsUsual w) {
    final tone = _toneOf(w);
    final top = math.max(w.week, w.usual) * 1.25;
    final fill = top <= 0 ? 0.0 : (w.week / top).clamp(0.0, 1.0);
    final usualAt = top <= 0 ? 0.0 : (w.usual / top).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(w.metric.label.toUpperCase(),
            maxLines: 1, style: F.caps.copyWith(color: DC.ink3)),
        const SizedBox(height: S.x2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(patternValue(w.metric, w.week),
              style: F.nRow.copyWith(color: DC.ink)),
        ),
        const SizedBox(height: S.x3),
        SizedBox(
          height: S.x2,
          child: LayoutBuilder(builder: (c, box) {
            final wd = box.maxWidth;
            return Stack(clipBehavior: Clip.none, children: [
              Container(
                decoration:
                    BoxDecoration(color: DC.track, borderRadius: _endR(S.x2)),
              ),
              Positioned(
                left: (wd * usualAt - 1).clamp(0.0, wd - 2),
                top: -S.x1,
                bottom: -S.x1,
                child: Container(
                    width: 2,
                    decoration: BoxDecoration(
                        color: DC.ink3, borderRadius: _endR(2))),
              ),
              Container(
                width: wd * fill,
                decoration:
                    BoxDecoration(color: tone, borderRadius: _endR(S.x2)),
              ),
            ]);
          }),
        ),
        const SizedBox(height: S.x3),
        PatternDeltaChip(w),
        const SizedBox(height: S.x1),
        Text('usual ${patternValue(w.metric, w.usual)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: F.dText.copyWith(color: DC.ink3)),
      ],
    );
  }

  // ── the fun ones ──────────────────────────────────────────────────────

  /// Two groups as two bars from zero, the larger filling the row.
  Widget _compare(GroupMeans g, String a, String b,
      {required bool recovery,
      required String Function(GroupMeans g) words}) {
    final top = g.a > g.b ? g.a : g.b;
    String value(double v) => recovery
        ? '${v.round()}%'
        : durationText(v.round());
    Widget bar(String label, double v, int n) {
      final tone = recovery ? trendRecoveryColor(v) : C.dialSleep;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic, children: [
            Expanded(
                child: Text.rich(TextSpan(children: [
              TextSpan(text: label),
              TextSpan(
                  text: '  $n days',
                  style: F.dLegend.copyWith(color: DC.ink3)),
            ]), style: F.dText.copyWith(color: DC.ink2))),
            Text(value(v), style: F.nRow.copyWith(color: DC.ink)),
          ]),
          const SizedBox(height: S.x2),
          LayoutBuilder(
            builder: (_, box) => Stack(children: [
              Container(
                  height: S.x3,
                  decoration: BoxDecoration(
                      color: DC.track, borderRadius: _endR(S.x3))),
              Container(
                height: S.x3,
                width: box.maxWidth * (top <= 0 ? 0 : v / top),
                decoration:
                    BoxDecoration(color: tone, borderRadius: _endR(S.x3)),
              ),
            ]),
          ),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      bar(a, g.a, g.na),
      bar(b, g.b, g.nb),
      const SizedBox(height: S.x2),
      Text(words(g), style: F.dBody.copyWith(color: DC.ink2)),
    ]);
  }

  String _gapWords(GroupMeans g, String who, String than) {
    final d = (g.a - g.b).abs().round();
    if (d < 3) return '$who is about the same either way.';
    return '$who runs $d points ${g.a > g.b ? 'higher' : 'lower'} $than.';
  }

  String _weekendWords(GroupMeans g) {
    final d = (g.b - g.a).round();
    if (d.abs() < 15) return 'You sleep about the same on weekends as on weekdays.';
    return 'You sleep ${durationText(d.abs())} ${d > 0 ? 'more' : 'less'} on '
        'weekends than on weekdays.';
  }

  /// Twelve weekly means as columns, the best lit, the mean dashed behind.
  Widget _twelveWeeks(List<double?> weeks) {
    final vals = weeks.whereType<double>();
    final best = vals.reduce((a, b) => a > b ? a : b);
    final bestAt = weeks.indexOf(best);
    final ago = weeks.length - 1 - bestAt;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: S.x16 + S.x8,
        child: CustomPaint(size: Size.infinite, painter: _WeeksPaint(weeks)),
      ),
      const SizedBox(height: S.x2),
      Row(children: [
        Text('$kPatternWeeks weeks ago',
            style: F.dLegend.copyWith(color: DC.ink3)),
        const Spacer(),
        Text('This week', style: F.dLegend.copyWith(color: DC.ink3)),
      ]),
      const SizedBox(height: S.x3),
      Text(
        ago == 0
            ? 'This is your best week: Recovery ${best.round()}% on average.'
            : 'Your best week averaged ${best.round()}% Recovery, '
                '${ago == 1 ? 'last week' : '$ago weeks ago'}.',
        style: F.dBody.copyWith(color: DC.ink2),
      ),
    ]);
  }

  /// Days by strain band as one segmented bar and its key.
  Widget _strainMix(List<int> bands) {
    final total = bands.fold(0, (a, b) => a + b);
    const names = ['Light, under 10', 'Moderate, 10 to 14',
        'Strenuous, 14 to 18', 'All out, 18 and over'];
    final tones = [
      C.dialStrain.withValues(alpha: .3),
      C.dialStrain.withValues(alpha: .55),
      C.dialStrain.withValues(alpha: .8),
      C.dialStrain,
    ];
    final hard = bands[2] + bands[3];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: _endR(S.x4),
        child: SizedBox(
          height: S.x4,
          child: Row(children: [
            for (var i = 0; i < 4; i++)
              if (bands[i] > 0)
                Expanded(
                  flex: bands[i],
                  child: Container(
                    margin: EdgeInsets.only(right: i < 3 ? S.half : 0),
                    color: tones[i],
                  ),
                ),
          ]),
        ),
      ),
      const SizedBox(height: S.x3),
      for (var i = 0; i < 4; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: S.half + S.hair),
          child: Row(children: [
            Container(
                width: S.x3,
                height: S.x3,
                decoration: BoxDecoration(color: tones[i], borderRadius: _endR(S.x3))),
            const SizedBox(width: S.x2),
            Expanded(child: Text(names[i], style: F.dText.copyWith(color: DC.ink2))),
            Text('${bands[i]}', style: F.nSmall.copyWith(color: DC.ink2)),
          ]),
        ),
      const SizedBox(height: S.x2),
      Text(
        hard == 0
            ? 'None of your last $total days were strenuous.'
            : '$hard of your last $total days were strenuous or harder.',
        style: F.dBody.copyWith(color: DC.ink2),
      ),
    ]);
  }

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
                    child: Stack(children: [
                      Container(
                        height: S.x2,
                        width: box.maxWidth,
                        decoration: BoxDecoration(
                            color: DC.track, borderRadius: _endR(S.x2)),
                      ),
                      Container(
                        height: S.x2,
                        width: box.maxWidth * (t.counts[s] ?? 0) / total,
                        decoration: BoxDecoration(
                          color: s == t.usual ? C.dialStrain : DC.ink3,
                          borderRadius: _endR(S.x2),
                        ),
                      ),
                    ]),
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
/// dashed line at the overall mean behind them (the user, 2026-12-03).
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
    final y = s.height - s.height * ((r.mean - floor) / span).clamp(0.0, 1.0);
    _dashed(canvas, y, s.width);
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
          Radius.circular(w * .28),
        ),
        Paint()..color = lit ? C.dialStrain : _column,
      );
    }
  }

  @override
  bool shouldRepaint(_WeekdayPaint o) => o.r != r;
}

/// The unlit column: the old 45 % grey flattened onto the card, so it is
/// opaque and the dashed mean really sits behind it instead of showing through.
final Color _column = Color.alphaBlend(DC.ink3.withValues(alpha: .45), DC.card);

/// A dashed horizontal rule across [width] at [y], in the mean's grey.
void _dashed(Canvas canvas, double y, double width) {
  final p = Paint()
    ..color = DC.ink3.withValues(alpha: .5)
    ..strokeWidth = S.hair
    ..strokeCap = StrokeCap.round;
  for (var x = 0.0; x < width; x += S.x2 + S.x1) {
    canvas.drawLine(Offset(x, y), Offset(math.min(x + S.x2, width), y), p);
  }
}

/// Twelve weekly columns from a common floor, the best lit, a dashed mean
/// behind them.
class _WeeksPaint extends CustomPainter {
  final List<double?> weeks;
  _WeeksPaint(this.weeks);

  @override
  void paint(Canvas canvas, Size s) {
    final vals = weeks.whereType<double>().toList();
    final hi = vals.reduce((a, b) => a > b ? a : b);
    final lo = vals.reduce((a, b) => a < b ? a : b);
    final mean = vals.reduce((a, b) => a + b) / vals.length;
    final floor = (lo - (hi - lo) * 1.2).clamp(0.0, double.infinity);
    final span = (hi - floor) <= 0 ? 1.0 : hi - floor;
    _dashed(canvas,
        s.height - s.height * ((mean - floor) / span).clamp(0.0, 1.0), s.width);
    final col = s.width / weeks.length;
    final w = col * .56;
    for (var i = 0; i < weeks.length; i++) {
      final v = weeks[i];
      if (v == null) continue;
      final h = s.height * ((v - floor) / span).clamp(.04, 1.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(col * i + (col - w) / 2, s.height - h, w, h),
          Radius.circular(w * .28),
        ),
        Paint()..color = v == hi ? C.dialStrain : _column,
      );
    }
  }

  @override
  bool shouldRepaint(_WeeksPaint o) => o.weeks != weeks;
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
