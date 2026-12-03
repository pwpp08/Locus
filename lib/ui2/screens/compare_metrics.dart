// Compare metrics: two metrics on ONE chart, drawn the way Trend View draws
// one (2026-12-03 redesign: the user found the old boxed card "not even close
// to our apps and charts design").
//
// In Trend View it stands where one metric's chart stands, with that page's
// own anatomy: the figures on the left as Trend View states two figures
// (`_MultiReadout`'s shape: the number in its series colour, its name under
// it), the W / M switch beside them, the window pager on its own row, then the
// chart edge to edge. On Home it is the same, inside the card every expanded
// dashboard metric uses, always this week.
//
// The chart is Trend View's chart with a second series: the first metric on
// the left axis in strain blue with the soft fill under its line and its
// values in chips over the points, the second on the right axis in grey with
// its values under its points (the Strain & Recovery card's pairing). Each
// metric keeps its own shape: a line, columns, zones stacked in their
// colours, nights as ranges on a clock. Two column metrics stand side by side
// in each day's slot; a line runs over any columns. A touch reads the day for
// both. Tapping either name picks another metric for it.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../state/prefs.dart';
import '../ui2.dart';
import 'home_screen.dart' show monthShortName, weekdayShortName;
import 'trend_view.dart';

/// The pair shown until the user picks another.
const kComparePairDefault = ('hrv', 'resting_hr');

/// The saved pair, falling back to [kComparePairDefault] for anything gone.
(String, String) comparePairOf() {
  final parts = Prefs.getString(Prefs.comparePair, '').split(',');
  bool ok(String id) =>
      trendMetricOf(id)?.absent == null && trendMetricOf(id) != null;
  if (parts.length == 2 &&
      ok(parts[0]) &&
      ok(parts[1]) &&
      parts[0] != parts[1]) {
    return (parts[0], parts[1]);
  }
  return kComparePairDefault;
}

/// What a metric's charts are drawn from: its daily figure, and the layers or
/// the nights its shape needs.
typedef CompareData = ({
  Map<String, double> daily,
  List<Map<String, double>>? layers,
  Map<String, ({double bed, double wake})>? spans,
});

/// The first series' colour. The second is ink2, the grey: the pairing the
/// Strain & Recovery card draws its two lines in, so the two read apart at a
/// glance whatever the metrics are.
const kCompareColour = C.dialStrain;

/// The windows Compare metrics reads: a week, or thirty days.
const _windows = [7, 30];

class CompareMetricsCard extends StatefulWidget {
  final TrendLoader loader;
  final String today;
  final String? firstDay;

  /// The door into Trend View (Home); null where the card already is there.
  final VoidCallback? onOpen;

  /// Trend View: no card and no title (the page's metric pill is the title),
  /// the W / M switch and the window pager. Home's card is always this week.
  final bool bare;

  /// The pair to start on, for a test; the saved one when null.
  final (String, String)? pair;

  const CompareMetricsCard({
    super.key,
    required this.loader,
    required this.today,
    this.firstDay,
    this.onOpen,
    this.bare = false,
    this.pair,
  });

  @override
  State<CompareMetricsCard> createState() => _CompareMetricsCardState();
}

class _CompareMetricsCardState extends State<CompareMetricsCard> {
  late (String, String) _pair = widget.pair ?? comparePairOf();
  final _data = <String, CompareData>{};

  /// Windows behind this one.
  int _back = 0;

  /// Days in the window: 7 or 30. Home is always the week.
  int _days = 7;

  /// The day under a finger.
  int? _at;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CompareMetricsCard old) {
    super.didUpdateWidget(old);
    // Home reads everything afresh on a pull or a sync: so does the card.
    if (old.loader != widget.loader) {
      _data.clear();
      _load();
    }
  }

  Future<void> _load() async {
    for (final id in [_pair.$1, _pair.$2]) {
      if (_data.containsKey(id)) continue;
      final m = trendMetricOf(id)!;
      final daily = await widget.loader.daily(m);
      final layers = m.kind == TrendKind.stacked || m.kind == TrendKind.dual
          ? await widget.loader.layers(m)
          : null;
      final spans = m.kind == TrendKind.floating
          ? await widget.loader.sleepSpans()
          : null;
      if (!mounted) return;
      setState(() => _data[id] = (daily: daily, layers: layers, spans: spans));
    }
  }

  void _set(int slot, String id) {
    final other = slot == 0 ? _pair.$2 : _pair.$1;
    // Picking the other slot's metric swaps the two.
    final next = id == other
        ? (_pair.$2, _pair.$1)
        : (slot == 0 ? (id, _pair.$2) : (_pair.$1, id));
    setState(() {
      _pair = next;
      _at = null;
    });
    Prefs.setString(Prefs.comparePair, '${next.$1},${next.$2}');
    _load();
  }

  Future<void> _choose(BuildContext c, int slot) async {
    final current = slot == 0 ? _pair.$1 : _pair.$2;
    final id = await AppSheet.show<String>(
      c,
      title: 'COMPARE',
      child: _MetricList(current: current),
    );
    if (id != null && id != current) _set(slot, id);
  }

  String get _end => shiftDay(widget.today, -_days * _back);

  /// The window's figure as Trend View states it: a weekly metric's total,
  /// anything else's average with the day still in progress left out.
  double? _figure(TrendMetric m, CompareData d, String end) {
    final bars = compareBars(m, d.daily, end, _days,
        firstDay: widget.firstDay, skip: m.weekly ? null : widget.today);
    final vs = [for (final b in bars) ?b.v];
    if (vs.isEmpty) return null;
    return m.weekly ? vs.fold<double>(0, (a, b) => a + b) : trendAverage(bars);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final end = _end;
    final first = DateTime.parse(shiftDay(end, -(_days - 1)));
    final last = DateTime.parse(end);
    String short(DateTime d) => '${monthShortName(d.month, l)} ${d.day}';
    final earliest = widget.firstDay;
    final canEarlier =
        earliest == null || shiftDay(end, -_days).compareTo(earliest) >= 0;
    final a = trendMetricOf(_pair.$1)!, b = trendMetricOf(_pair.$2)!;
    final da = _data[a.id], db = _data[b.id];
    final (ca, cb) = (kCompareColour, p.ink2);
    final at = _at;
    final day = at == null ? null : DateTime.parse(shiftDay(end, at - _days + 1));

    // A figure for one series: the touched day's, or the window's.
    ({String value, String unit}) figure(TrendMetric m, CompareData? d) {
      if (d == null) return (value: ' ', unit: '');
      double? v;
      if (at != null) {
        final bars = compareBars(m, d.daily, end, _days, firstDay: earliest);
        v = at < bars.length ? bars[at].v : null;
      } else {
        v = _figure(m, d, end);
      }
      return (value: trendFormat(m, v), unit: v == null ? '' : m.unit ?? '');
    }

    final caption = day != null
        ? '${weekdayShortName(day.weekday, l)}, ${short(day)}'
        : null;
    String nameOf(TrendMetric m) => at != null
        ? compareChipName(m)
        : '${m.weekly ? (_days == 7 ? 'Weekly total' : 'Total') : 'Avg.'} '
            '${compareChipName(m)}';

    final readout = _Figures(
      caption: caption,
      captionLine: widget.bare,
      rows: [
        (
          figure: figure(a, da),
          name: nameOf(a),
          color: ca,
          onPick: () => _choose(c, 0),
          semantic: '${a.title}. Change',
        ),
        (
          figure: figure(b, db),
          name: nameOf(b),
          color: cb,
          onPick: () => _choose(c, 1),
          semantic: '${b.title}. Change',
        ),
      ],
    );

    final chart = da == null || db == null
        ? const SizedBox(height: _CompareChart.height)
        : _CompareChart(
            a: compareSeriesOf(a, da,
                end: end, firstDay: widget.firstDay, days: _days),
            b: compareSeriesOf(b, db,
                end: end, firstDay: widget.firstDay, days: _days),
            ca: ca,
            cb: cb,
            end: end,
            onScrub: (i) => setState(() => _at = i),
          );

    if (widget.bare) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: readout),
              const SizedBox(width: S.x3),
              RangeSegments(
                const ['W', 'M'],
                _windows.indexOf(_days),
                (i) => setState(() {
                  _days = _windows[i];
                  _back = 0;
                  _at = null;
                }),
                width: S.x16 * 1.6,
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          Align(
            alignment: Alignment.centerRight,
            child: WindowPager(
              '${short(first)} - ${short(last)}, '
              '${(last.year % 100).toString().padLeft(2, '0')}',
              onEarlier: canEarlier
                  ? () => setState(() {
                        _back++;
                        _at = null;
                      })
                  : null,
              onLater: _back == 0
                  ? null
                  : () => setState(() {
                        _back--;
                        _at = null;
                      }),
            ),
          ),
          const SizedBox(height: S.x4),
          chart,
        ],
      );
    }

    // Home: the card every expanded dashboard metric uses.
    return Container(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rXl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Pressable(
            onTap: widget.onOpen,
            semanticLabel: widget.onOpen == null
                ? 'Compare metrics'
                : 'Open Compare metrics in Trend View',
            child: SizedBox(
              height: S.tap,
              child: Row(
                children: [
                  Icon(LucideIcons.gitCompareArrows, size: I.md, color: p.ink3),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Text(
                      'COMPARE METRICS',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.caps.copyWith(color: p.ink),
                    ),
                  ),
                  if (widget.onOpen != null)
                    BoldChevron(
                        left: false, color: p.ink3, height: S.x3 + S.half),
                ],
              ),
            ),
          ),
          const SizedBox(height: S.x1),
          readout,
          Text(
            (caption ?? '${short(first)} - ${short(last)}').toUpperCase(),
            textAlign: TextAlign.right,
            style: F.over.copyWith(
                color: p.ink2, fontWeight: FontWeight.w800, letterSpacing: 1),
          ),
          const SizedBox(height: S.x3),
          chart,
        ],
      ),
    );
  }
}

/// The two figures, as Trend View states two: a date over them while a day is
/// touched, then each figure in its series colour with its name under it.
/// The name is the way to change the metric (a caret beside it).
class _Figures extends StatelessWidget {
  final String? caption;
  final List<
      ({
        ({String value, String unit}) figure,
        String name,
        Color color,
        VoidCallback onPick,
        String semantic,
      })> rows;

  /// Keep a line for [caption] at rest too, so a touch does not move the
  /// figures. Off on Home, where the touched date takes the range's place.
  final bool captionLine;

  const _Figures(
      {required this.caption, required this.rows, this.captionLine = true});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (captionLine) ...[
          Text((caption ?? '').toUpperCase(),
              style: F.over.copyWith(color: p.ink2)),
          const SizedBox(height: S.x1),
        ],
        for (final r in rows)
          Pressable(
            onTap: r.onPick,
            semanticLabel: r.semantic,
            child: Padding(
              padding: const EdgeInsets.only(bottom: S.x2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          r.figure.value,
                          style: F.n34.copyWith(
                              color: r.color, fontWeight: FontWeight.w700),
                        ),
                        if (r.figure.unit.isNotEmpty) ...[
                          const SizedBox(width: S.x1),
                          Text(
                            r.figure.unit,
                            style: F.head.copyWith(
                                color: r.color, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          r.name.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: F.over.copyWith(color: p.ink2),
                        ),
                      ),
                      const SizedBox(width: S.half),
                      Icon(LucideIcons.chevronDown, size: I.sm, color: p.ink3),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// How a metric is drawn on the shared chart: its own Trend View shape.
enum CompareShape { line, columns, stacked, ranges }

/// [days] days of [m] ending [end], a value per day. A weekly metric too: its
/// days, not its weeks, so two metrics always share one x axis. [skip] leaves
/// a day out (today, for an average).
List<TrendBar> compareBars(
  TrendMetric m,
  Map<String, double> daily,
  String end,
  int days, {
  String? firstDay,
  String? skip,
}) =>
    [
      for (var i = days - 1; i >= 0; i--)
        () {
          final d = shiftDay(end, -i);
          final double? v = d == skip
              ? null
              : daily[d] ??
                  (m.zeroFill &&
                          firstDay != null &&
                          d.compareTo(firstDay) >= 0 &&
                          d.compareTo(end) <= 0
                      ? 0
                      : null);
          return (from: d, to: d, v: v);
        }(),
    ];

/// One metric's window, ready for the shared chart: a value per day (a stack
/// of layers, or a night's bed-to-wake range, where that is the metric's
/// shape), and the axis it is read on.
class CompareSeries {
  final TrendMetric m;
  final CompareShape shape;
  final List<double?> values;
  final List<List<double>?> stacks;
  final List<({double from, double to})?> ranges;

  /// The layers' colours, for a stacked metric.
  final List<Color> layerColours;
  final ({double lo, double hi, List<double> ticks}) axis;

  const CompareSeries({
    required this.m,
    required this.shape,
    required this.values,
    required this.axis,
    this.stacks = const [],
    this.ranges = const [],
    this.layerColours = const [],
  });

  bool get bars => shape != CompareShape.line;

  /// Nights run down the clock: bedtime above wake.
  bool get down => shape == CompareShape.ranges;

  bool get empty => shape == CompareShape.ranges
      ? ranges.every((r) => r == null)
      : values.every((v) => v == null);

  String tick(double t) => shape == CompareShape.ranges
      ? trendClockText(t)
      : shape == CompareShape.stacked && m.stackPercent
          ? '${t.round()}%'
          : trendTickText(m, t);

  /// The value written on day [i]: the figure, or a night's bedtime.
  String label(int i) {
    if (shape == CompareShape.ranges) {
      final r = ranges[i];
      return r == null ? '' : trendClockText(r.from);
    }
    final v = values[i];
    if (v == null) return '';
    return shape == CompareShape.stacked && m.stackPercent
        ? '${v.round()}%'
        : trendFormat(m, v);
  }

  /// Where [v] sits in [plot] on this series' axis.
  double y(double v, Rect plot) {
    final span = axis.hi - axis.lo;
    final f = span <= 0 ? 0.0 : ((v - axis.lo) / span).clamp(0.0, 1.0);
    return down ? plot.top + f * plot.height : plot.bottom - f * plot.height;
  }
}

/// [m]'s [days] days ending [end], in the shape Trend View draws it in.
CompareSeries compareSeriesOf(
  TrendMetric m,
  CompareData d, {
  required String end,
  String? firstDay,
  int days = 7,
}) {
  final bars = compareBars(m, d.daily, end, days, firstDay: firstDay);
  final values = [for (final b in bars) b.v];
  final spans = d.spans;
  if (m.kind == TrendKind.floating && spans != null) {
    final ranges = <({double from, double to})?>[
      for (final b in bars)
        spans[b.to] == null
            ? null
            : (from: spans[b.to]!.bed, to: spans[b.to]!.wake),
    ];
    return CompareSeries(
      m: m,
      shape: CompareShape.ranges,
      values: values,
      ranges: ranges,
      axis: trendClockAxis(ranges),
    );
  }
  final layers = d.layers;
  if (m.kind == TrendKind.stacked && layers != null && layers.isNotEmpty) {
    final layerBars = [
      for (final lm in layers) compareBars(m, lm, end, days, firstDay: firstDay),
    ];
    final stacks = <List<double>?>[];
    final totals = <double?>[];
    for (var i = 0; i < bars.length; i++) {
      final parts = [for (final lb in layerBars) lb[i].v];
      var ps = [for (final v in parts) v != null && v.isFinite ? v : 0.0];
      final sum = ps.fold<double>(0, (a, b) => a + b);
      if (parts.every((v) => v == null) || sum <= 0) {
        stacks.add(null);
        totals.add(null);
      } else {
        // Shares of a day stand at exactly 100 %, as in Trend View.
        if (m.stackPercent) ps = [for (final v in ps) v / sum * 100];
        stacks.add(ps);
        totals.add(ps.fold<double>(0, (a, b) => a + b));
      }
    }
    return CompareSeries(
      m: m,
      shape: CompareShape.stacked,
      values: totals,
      stacks: stacks,
      layerColours: trendLayerColours(m),
      axis: m.stackPercent
          ? (lo: 0.0, hi: 100.0, ticks: const [0.0, 25.0, 50.0, 75.0, 100.0])
          : trendAxis(m, [for (final t in totals) ?t], line: false),
    );
  }
  return CompareSeries(
    m: m,
    shape: m.line ? CompareShape.line : CompareShape.columns,
    values: values,
    axis: trendAxis(m, [for (final v in values) ?v], line: m.line),
  );
}

/// The two series on one plot: [a] on the left axis, [b] on the right.
class _CompareChart extends StatelessWidget {
  static const height = S.x16 * 3 + S.x12;
  static const _inset = EdgeInsets.fromLTRB(S.x10, S.x6, S.x10, S.x8);

  final CompareSeries a, b;
  final Color ca, cb;
  final String end;
  final ValueChanged<int?> onScrub;

  const _CompareChart({
    required this.a,
    required this.b,
    required this.ca,
    required this.cb,
    required this.end,
    required this.onScrub,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final n = a.values.length;
    final days = [
      for (var i = n - 1; i >= 0; i--) DateTime.parse(shiftDay(end, -i)),
    ];
    final week = n <= 7;
    String say(CompareSeries s, int i) {
      if (s.shape == CompareShape.ranges) {
        final r = s.ranges[i];
        return r == null
            ? 'no night'
            : '${trendClockText(r.from)} to ${trendClockText(r.to)}';
      }
      final v = s.values[i];
      return v == null ? 'not recorded' : trendFormat(s.m, v);
    }

    if (a.empty && b.empty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'Nothing recorded for either in these days.',
            style: F.num(F.cap).copyWith(color: p.ink3),
          ),
        ),
      );
    }
    return ScrubArea(
      count: n,
      inset: _inset,
      height: height,
      onScrub: onScrub,
      label: 'Compare ${a.m.title} and ${b.m.title}',
      describe: (i) =>
          '${weekdayShortName(days[i].weekday, l)} ${days[i].day}: '
          '${a.m.title} ${say(a, i)}, ${b.m.title} ${say(b, i)}',
      builder: (c, at) => CustomPaint(
        size: Size.infinite,
        painter: _ComparePainter(
          p: p,
          a: a,
          b: b,
          ca: p.fill(ca),
          cb: p.fill(cb),
          // A week reads each day; a month every seventh, back from the last.
          xLabels: [
            for (final (i, d) in days.indexed)
              week
                  ? '${weekdayShortName(d.weekday, l)}\n${d.day}'
                  : (n - 1 - i) % 7 == 0
                      ? '${monthShortName(d.month, l)}\n${d.day}'
                      : '',
          ],
          week: week,
          at: at,
          inset: _inset,
        ),
      ),
    );
  }
}

class _ComparePainter extends CustomPainter {
  final P p;
  final CompareSeries a, b;
  final Color ca, cb;
  final List<String> xLabels;
  final bool week;
  final int? at;
  final EdgeInsets inset;

  _ComparePainter({
    required this.p,
    required this.a,
    required this.b,
    required this.ca,
    required this.cb,
    required this.xLabels,
    required this.week,
    required this.at,
    required this.inset,
  });

  TextPainter _text(String s, TextStyle st, {double? width}) => TextPainter(
        text: TextSpan(text: s, style: st),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width ?? double.infinity);

  Color _colour(CompareSeries s) => identical(s, a) ? ca : cb;

  /// A value in a chip, Trend View's: a dark pill, the figure in the series
  /// colour (white on the touched day), over or under [pt].
  void _chip(Canvas cv, String s, Color colour, Offset pt, double slot,
      Rect plot,
      {required bool above, required bool on}) {
    if (s.isEmpty) return;
    final tp = _text(
      s,
      F.num(F.cap)
          .copyWith(color: on ? p.ink : colour, fontWeight: FontWeight.w700),
      width: slot * 2,
    );
    // Under a point near the floor there is no room before the day names:
    // the value goes over it instead.
    final under = !above && pt.dy + S.x5 + tp.height + S.half <= plot.bottom;
    final dy = under ? S.x5 + tp.height / 2 : -(S.x5 + tp.height / 2);
    final pill = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: pt + Offset(0, dy),
          width: tp.width + S.x2,
          height: tp.height + S.x1),
      const Radius.circular(R.sm),
    );
    cv.drawRRect(pill, Paint()..color = p.bg.withValues(alpha: .45));
    tp.paint(cv, Offset(pt.dx - tp.width / 2, pill.center.dy - tp.height / 2));
  }

  @override
  void paint(Canvas cv, Size size) {
    final plot = plotRect(size, inset);
    final n = a.values.length;
    if (n == 0) return;
    final slot = plot.width / n;
    double cx(int i) => plot.left + (i + .5) * slot;

    // The grid on the left metric's ticks (the right one's when the left has
    // nothing in the window); each axis labelled in its own metric's colour.
    final grid = a.empty ? b : a;
    final gp = Paint()
      ..color = p.line
      ..strokeWidth = 1;
    for (final t in grid.axis.ticks) {
      final y = grid.y(t, plot);
      cv.drawLine(Offset(plot.left, y), Offset(plot.right, y), gp);
    }
    TextStyle tick(Color c) =>
        F.num(F.over).copyWith(color: c, fontWeight: FontWeight.w600);
    for (final (s, left) in [(a, true), (b, false)]) {
      if (s.empty) continue;
      final st = tick(left ? p.on(ca) : p.ink3);
      for (final t in s.axis.ticks) {
        final tp = _text(s.tick(t), st);
        final y = s.y(t, plot) - tp.height / 2;
        tp.paint(
            cv,
            Offset(left ? plot.left - S.x2 - tp.width : plot.right + S.x2, y));
      }
    }

    // Columns: side by side when both are columns, centred when one is. The
    // grey ones dimmed, as Strain & Recovery dims its grey line.
    final cols = [if (a.bars && !a.empty) a, if (b.bars && !b.empty) b];
    final w = slot * (cols.length == 2 ? .3 : .5);
    final gap = cols.length == 2 ? math.min(S.half, slot * .04) : 0.0;
    final r = Radius.circular(math.min(w / 2, R.sm));
    for (final (k, s) in cols.indexed) {
      final colour = identical(s, a) ? ca : cb.withValues(alpha: .6);
      final dx = cols.length == 2 ? (k == 0 ? -(w / 2 + gap) : w / 2 + gap) : 0.0;
      Rect rect(double x, double y0, double y1) => Rect.fromLTRB(
          x - w / 2, math.min(y0, y1), x + w / 2, math.max(y0, y1));
      for (var i = 0; i < n; i++) {
        final x = cx(i) + dx;
        final dim = at != null && at != i;
        switch (s.shape) {
          case CompareShape.ranges:
            final g = s.ranges[i];
            if (g == null) continue;
            cv.drawRRect(
              RRect.fromRectAndRadius(
                  rect(x, s.y(g.from, plot), s.y(g.to, plot)), r),
              Paint()..color = colour.withValues(alpha: dim ? .35 : colour.a),
            );
          case CompareShape.stacked:
            final st = s.stacks[i];
            if (st == null) continue;
            final base = s.y(math.max(s.axis.lo, 0), plot);
            final total = st.fold<double>(0, (x, y) => x + y);
            cv.save();
            cv.clipRRect(RRect.fromRectAndCorners(
                rect(x, s.y(total, plot), base),
                topLeft: r,
                topRight: r));
            var acc = 0.0;
            for (final (j, part) in st.indexed) {
              final y0 = s.y(acc, plot), y1 = s.y(acc + part, plot);
              acc += part;
              final lc = j < s.layerColours.length ? s.layerColours[j] : colour;
              cv.drawRect(rect(x, y1, y0),
                  Paint()..color = lc.withValues(alpha: dim ? .35 : 1));
            }
            cv.restore();
          case CompareShape.columns:
          case CompareShape.line:
            final v = s.values[i];
            if (v == null) continue;
            final base = s.y(math.max(s.axis.lo, 0), plot);
            cv.drawRRect(
              RRect.fromRectAndCorners(rect(x, s.y(v, plot), base),
                  topLeft: r, topRight: r),
              Paint()..color = colour.withValues(alpha: dim ? .35 : colour.a),
            );
        }
      }
    }

    // Lines over any columns, as Trend View draws one: the first with its soft
    // fill, a break where a day is missing, a ring on every day of a week.
    for (final s in [a, b]) {
      if (s.shape != CompareShape.line || s.empty) continue;
      final colour = _colour(s);
      final runs = <List<int>>[];
      var run = <int>[];
      for (var i = 0; i < n; i++) {
        if (s.values[i] == null) {
          if (run.isNotEmpty) runs.add(run);
          run = <int>[];
          continue;
        }
        run.add(i);
      }
      if (run.isNotEmpty) runs.add(run);
      for (final ru in runs) {
        if (ru.length < 2) continue;
        final path = Path()..moveTo(cx(ru.first), s.y(s.values[ru.first]!, plot));
        for (final i in ru.skip(1)) {
          path.lineTo(cx(i), s.y(s.values[i]!, plot));
        }
        if (identical(s, a)) {
          final area = Path.from(path)
            ..lineTo(cx(ru.last), plot.bottom)
            ..lineTo(cx(ru.first), plot.bottom)
            ..close();
          cv.drawPath(
            area,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colour.withValues(alpha: .22),
                  colour.withValues(alpha: 0)
                ],
              ).createShader(plot),
          );
        }
        cv.drawPath(
          path,
          Paint()
            ..color = colour.withValues(alpha: week ? .55 : .9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = week ? 2.5 : 2
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
      if (!week) continue;
      for (var i = 0; i < n; i++) {
        final v = s.values[i];
        if (v == null) continue;
        final pt = Offset(cx(i), s.y(v, plot));
        cv.drawCircle(pt, S.x1 + S.half, Paint()..color = p.bg);
        cv.drawCircle(
          pt,
          S.x1 + S.half - 1,
          Paint()
            ..color = colour
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      }
    }

    // The values. A week: every day of a line; columns only on the touched
    // day, where there is room. A month: only the touched day. Of two lines,
    // the point higher on the day takes its value above and the lower one
    // below, as Strain & Recovery writes its two, so they never meet.
    double? lineY(CompareSeries s, int i) =>
        s.shape == CompareShape.line && s.values[i] != null
            ? s.y(s.values[i]!, plot)
            : null;
    for (final s in [a, b]) {
      if (s.empty) continue;
      final colour = _colour(s);
      final other = identical(s, a) ? b : a;
      for (var i = 0; i < n; i++) {
        final mine = lineY(s, i), theirs = lineY(other, i);
        final over = mine == null ||
            theirs == null ||
            mine < theirs ||
            (mine == theirs && identical(s, a));
        final every = week && s.shape == CompareShape.line;
        if (!every && i != at) continue;
        final double? top = switch (s.shape) {
          CompareShape.ranges => s.ranges[i] == null
              ? null
              : s.y(s.ranges[i]!.from, plot),
          _ => s.values[i] == null ? null : s.y(s.values[i]!, plot),
        };
        if (top == null) continue;
        final dx = s.bars && cols.length == 2
            ? (identical(s, cols.first) ? -(w / 2 + gap) : w / 2 + gap)
            : 0.0;
        // A column's value always over its top.
        final above = s.bars || over;
        _chip(cv, s.label(i), colour, Offset(cx(i) + dx, top),
            slot * (week ? 1 : 3), plot,
            above: above, on: i == at);
      }
    }

    // The x labels, pulled inside the edges.
    for (var i = 0; i < n && i < xLabels.length; i++) {
      if (xLabels[i].isEmpty) continue;
      final focus = i == at;
      final tp = _text(
        xLabels[i],
        F.num(F.over).copyWith(
          color: focus ? p.ink : p.ink3,
          fontWeight: focus ? FontWeight.w800 : FontWeight.w600,
          height: 1.15,
        ),
        width: math.max(slot, S.x12 * 1.5),
      );
      final x = (cx(i) - tp.width / 2)
          .clamp(0.0, math.max(0.0, size.width - tp.width))
          .toDouble();
      tp.paint(cv, Offset(x, plot.bottom + S.x1));
    }
  }

  @override
  bool shouldRepaint(_ComparePainter o) =>
      o.a != a || o.b != b || o.at != at || o.ca != ca || o.cb != cb;
}

/// A metric's name short enough for half a row.
String compareChipName(TrendMetric m) => switch (m.id) {
      'hrv' => 'HRV',
      'resting_hr' => 'Resting HR',
      'avg_hr' => 'Average HR',
      'resp_rate' => 'Resp. rate',
      'sleep_perf' => 'Sleep perf.',
      'hvn_hours' => 'Hours vs. need',
      'hvn_pct' => 'Hours vs. need %',
      'restorative_pct' => 'Restorative %',
      'restorative_hours' => 'Restorative h',
      'zones_13' => 'Zones 1-3',
      'zones_45' => 'Zones 4-5',
      'zones_all' => 'HR zones',
      'strength_time' => 'Strength time',
      'volume_load' => 'Volume load',
      'vo2max' => 'VO₂ max',
      _ => m.title,
    };

/// Every metric that can be drawn, by group; pops the chosen id.
class _MetricList extends StatelessWidget {
  final String current;
  const _MetricList({required this.current});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final shown = [
      for (final m in kTrendCatalogue)
        if (m.absent == null) m,
    ];
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .6),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: S.x4),
        children: [
          for (final g in TrendGroup.values)
            if (shown.any((m) => m.group == g)) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x1),
                child: Text(
                  trendGroupName(g).toUpperCase(),
                  style: F.over.copyWith(
                    color: p.ink3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final m in shown)
                if (m.group == g)
                  Pressable(
                    onTap: () => Navigator.of(c).pop(m.id),
                    semanticLabel: m.title,
                    child: Container(
                      height: S.tap + S.x2,
                      margin: const EdgeInsets.symmetric(horizontal: S.x2),
                      padding: const EdgeInsets.symmetric(horizontal: S.x3),
                      decoration: BoxDecoration(
                        color: m.id == current ? p.card2 : null,
                        borderRadius: R.rLg,
                      ),
                      child: Row(
                        children: [
                          Icon(m.icon, size: I.md, color: trendColorOf(m)),
                          const SizedBox(width: S.x3),
                          Expanded(
                            child: Text(
                              m.title,
                              style: F.body.copyWith(color: p.ink),
                            ),
                          ),
                          if (m.id == current)
                            Icon(LucideIcons.check, size: I.md, color: p.ink),
                        ],
                      ),
                    ),
                  ),
            ],
        ],
      ),
    );
  }
}
