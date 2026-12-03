// TIME IN BED: when a night began and ended, set by hand. Laid out on the
// reference's "Edit time in bed" sheet: a close cross and the title, a TIME
// section with Bed Time and Wake Time, each a date and a clock you tap to
// change. Where the reference asks where the band was worn, this shows the
// heart rate through the night instead, with the two moments as dotted
// handles a finger drags, and the wrist's movement under it: the drop into
// sleep and the climb out of it are what tell you where the night was.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../state/clock_format.dart';
import '../ui2.dart';
import 'movement_lane.dart';
import 'window_editor.dart'
    show HrPoint, HrReader, WindowKind, readWindowHr, windowProblem;

/// Opens the sheet; the chosen (bed, wake), or null when it was closed.
/// [onDelete] adds DELETE SLEEP under SAVE, for a night already recorded.
Future<(DateTime, DateTime)?> openTimeInBed(
  BuildContext c, {
  required DateTime bed,
  required DateTime wake,
  String title = 'Add sleep',
  HrReader? hr,
  Future<List<MovePoint>> Function(int from, int to)? movement,
  VoidCallback? onDelete,
}) =>
    AppSheet.open<(DateTime, DateTime)>(
      c,
      scroll: true,
      builder: (_) => TimeInBedSheet(
        bed: bed,
        wake: wake,
        title: title,
        hr: hr,
        movement: movement,
        onDelete: onDelete,
      ),
    );

class TimeInBedSheet extends StatefulWidget {
  final DateTime bed, wake;
  final String title;

  /// Where the heart rate and movement come from; the band's own store when
  /// null.
  final HrReader? hr;
  final Future<List<MovePoint>> Function(int from, int to)? movement;
  final VoidCallback? onDelete;

  /// "Now", for a test.
  final DateTime? now;

  const TimeInBedSheet({
    super.key,
    required this.bed,
    required this.wake,
    this.title = 'Add sleep',
    this.hr,
    this.movement,
    this.onDelete,
    this.now,
  });

  @override
  State<TimeInBedSheet> createState() => _TimeInBedSheetState();
}

class _TimeInBedSheetState extends State<TimeInBedSheet> {
  late DateTime _bed = widget.bed, _wake = widget.wake;

  /// The chart's clock, epoch seconds: the night with some air either side.
  late int _from, _to;
  List<HrPoint> _hr = const [];
  List<MovePoint> _move = const [];
  int? _loadedFrom, _loadedTo;

  /// The handle a finger holds: true the bed line, false the wake line.
  bool? _holding;

  DateTime get _now => widget.now ?? DateTime.now();
  static int _sec(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
  static DateTime _at(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);

  /// Air either side of the night on the chart.
  static const _air = 75 * 60;

  @override
  void initState() {
    super.initState();
    _frame();
  }

  /// The chart's clock round the night, and its heart rate read if needed.
  void _frame() {
    _from = _sec(_bed) - _air;
    _to = math.min(_sec(_wake) + _air, _sec(_now));
    if (_to - _from < 2 * _air) _from = _to - 2 * _air;
    _read();
  }

  Future<void> _read() async {
    if (_loadedFrom != null && _from >= _loadedFrom! && _to <= _loadedTo!) {
      return;
    }
    // A few hours more than shown, so small moves need no new read.
    final a = _from - 3 * 3600, b = math.min(_to + 3 * 3600, _sec(_now));
    final hr = await (widget.hr ?? readWindowHr)(a, b);
    final mv = widget.movement != null
        ? await widget.movement!(a, b)
        : widget.hr == null
            ? await readMovement(a, b)
            : const <MovePoint>[];
    if (!mounted) return;
    setState(() {
      _hr = hr;
      _move = mv;
      _loadedFrom = a;
      _loadedTo = b;
    });
  }

  /// A finger at [f] of the chart's width: the nearer handle follows it, to
  /// the minute, never past the other or now.
  void _drag(double f, {bool start = false}) {
    final t = _from + (f.clamp(0.0, 1.0) * (_to - _from)).round();
    final snapped = (t / 60).round() * 60;
    final b = _sec(_bed), w = _sec(_wake);
    if (start || _holding == null) {
      _holding = (t - b).abs() <= (t - w).abs();
    }
    setState(() {
      if (_holding!) {
        _bed = _at(math.min(snapped, w - 5 * 60));
      } else {
        _wake = _at(math.min(math.max(snapped, b + 5 * 60), _sec(_now)));
      }
    });
  }

  void _lift() {
    _holding = null;
    // The chart re-centres on the night once the finger is off it.
    setState(_frame);
  }

  Future<void> _pickDay(bool bed) async {
    final v = bed ? _bed : _wake;
    final day = await pickDate(context,
        initial: v.isAfter(_now) ? _now : v,
        first: DateTime(2000),
        last: _now);
    if (day == null || !mounted) return;
    _set(bed, DateTime(day.year, day.month, day.day, v.hour, v.minute));
  }

  Future<void> _pickClock(bool bed) async {
    final v = bed ? _bed : _wake;
    final time = await pickTime(context,
        initial: TimeOfDay.fromDateTime(v),
        title: bed ? 'Bed time' : 'Wake time');
    if (time == null || !mounted) return;
    _set(bed, DateTime(v.year, v.month, v.day, time.hour, time.minute));
  }

  void _set(bool bed, DateTime t) => setState(() {
        if (bed) {
          _bed = t;
        } else {
          _wake = t;
        }
        _frame();
      });

  static const _mo = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String _day(DateTime d) {
    final n = _now;
    final today = DateTime(n.year, n.month, n.day);
    final that = DateTime(d.year, d.month, d.day);
    final ago = today.difference(that).inHours ~/ 24;
    if (ago == 0) return 'Today';
    if (ago == 1) return 'Yesterday';
    return '${_mo[d.month - 1]} ${d.day}';
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final problem = windowProblem(WindowKind.sleep, _bed, _wake, _now);
    return FractionallySizedBox(
      heightFactor: .92,
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(S.gutter, S.x2, S.gutter, S.x4),
          child: Column(children: [
            // The handle, then the cross and the title on one line.
            Container(
              width: S.x10 + S.x2,
              height: S.half + S.hair,
              decoration: BoxDecoration(
                  color: p.ink3.withValues(alpha: .6), borderRadius: R.rSm),
            ),
            const SizedBox(height: S.x4),
            SizedBox(
              height: S.tap,
              child: Stack(alignment: Alignment.center, children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Pressable(
                    onTap: () => Navigator.of(c).pop(),
                    semanticLabel: 'Close',
                    child: SizedBox.square(
                      dimension: S.tap,
                      child: Icon(LucideIcons.x, size: I.lg, color: p.ink),
                    ),
                  ),
                ),
                Text(widget.title.toUpperCase(),
                    style: F.caps.copyWith(color: p.ink, letterSpacing: 1.6)),
              ]),
            ),
            const SizedBox(height: S.x5),
            Expanded(
              child: ListView(padding: EdgeInsets.zero, children: [
                _section(p, 'TIME'),
                const SizedBox(height: S.x4),
                _timeRow(c, p, 'Bed Time', _bed, true),
                const SizedBox(height: S.x3),
                _timeRow(c, p, 'Wake Time', _wake, false),
                const SizedBox(height: S.x6),
                _section(p, 'HEART RATE'),
                const SizedBox(height: S.x4),
                _chart(c, p),
                const SizedBox(height: S.x2),
                Text('Drag a dotted line to move bed or wake time.',
                    style: F.cap.copyWith(color: p.ink3)),
                if (problem != null) ...[
                  const SizedBox(height: S.x3),
                  Text(problem, style: F.cap.copyWith(color: C.strainDown)),
                ],
              ]),
            ),
            const SizedBox(height: S.x3),
            BigButton(
              'Save',
              color: C.white,
              onTap: problem != null
                  ? null
                  : () => Navigator.of(c).pop((_bed, _wake)),
            ),
            if (widget.onDelete != null) ...[
              const SizedBox(height: S.x3),
              BigButton('Delete sleep', outline: true, onTap: () {
                Navigator.of(c).pop();
                widget.onDelete!();
              }),
            ],
          ]),
        ),
      ),
    );
  }

  /// A section's word in grey caps, a hairline running on to the edge.
  Widget _section(P p, String word) => Row(children: [
        Text(word, style: F.caps.copyWith(color: p.ink3, letterSpacing: 1.4)),
        const SizedBox(width: S.x3),
        Expanded(child: Container(height: S.hair, color: p.ink3.withValues(alpha: .4))),
      ]);

  Widget _timeRow(BuildContext c, P p, String label, DateTime t, bool bed) =>
      Row(children: [
        Expanded(child: Text(label, style: F.body.copyWith(color: p.ink))),
        _chip(p, _day(t), '$label day', () => _pickDay(bed)),
        const SizedBox(width: S.x2),
        _chip(p, formatClock(t.hour, t.minute), '$label clock',
            () => _pickClock(bed)),
      ]);

  Widget _chip(P p, String text, String label, VoidCallback onTap) => Pressable(
        onTap: onTap,
        semanticLabel: '$label, $text',
        child: Container(
          height: S.x10 + S.x1,
          constraints: const BoxConstraints(minWidth: S.x16 + S.x4),
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Color.alphaBlend(p.ink.withValues(alpha: .07), p.card),
            borderRadius: R.rMd,
          ),
          child: Text(text, style: F.num(F.body).copyWith(color: p.ink)),
        ),
      );

  Widget _chart(BuildContext c, P p) => LayoutBuilder(builder: (c, box) {
        final w = box.maxWidth;
        double f(Offset local) =>
            (local.dx - _NightChart.left) / (w - _NightChart.left);
        return Semantics(
          label: 'Heart rate through the night, bed time '
              '${formatClock(_bed.hour, _bed.minute)}, wake time '
              '${formatClock(_wake.hour, _wake.minute)}',
          child: SideDragAt(
            onStart: (at) => _drag(f(at), start: true),
            onMove: (at) => _drag(f(at)),
            onEnd: _lift,
            child: Container(
              decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
              padding: const EdgeInsets.fromLTRB(0, S.x4, S.x3, S.x2),
              child: CustomPaint(
                size: Size(w, _NightChart.height),
                painter: _NightChart(
                  hr: _hr,
                  movement: _move,
                  from: _from,
                  to: _to,
                  bed: _sec(_bed),
                  wake: _sec(_wake),
                  ink: p.ink,
                  ink3: p.ink3,
                  held: _holding,
                ),
              ),
            ),
          ),
        );
      });
}

/// The night's heart rate on a 30–170 scale, bright between the handles and
/// dim outside them; the handles dotted, a dot at their foot and their times
/// under it; the movement lane under the line.
class _NightChart extends CustomPainter {
  final List<HrPoint> hr;
  final List<MovePoint> movement;
  final int from, to, bed, wake;
  final Color ink, ink3;
  final bool? held;
  const _NightChart({
    required this.hr,
    required this.movement,
    required this.from,
    required this.to,
    required this.bed,
    required this.wake,
    required this.ink,
    required this.ink3,
    required this.held,
  });

  static const height = S.x16 * 4 + S.x4;

  /// The axis numbers' column.
  static const left = S.x10 + S.x2;

  static const _lo = 30.0, _hi = 170.0;

  @override
  void paint(Canvas canvas, Size size) {
    const laneH = S.x6, laneLabel = S.x5, foot = S.x6;
    final plot = Rect.fromLTRB(
        left, S.x1, size.width, size.height - foot - laneH - laneLabel);
    final lane =
        Rect.fromLTRB(left, plot.bottom + laneLabel, size.width, size.height - foot);
    final span = math.max(1, to - from);
    double xOf(num t) => plot.left + (t - from) / span * plot.width;
    double yOf(double v) =>
        plot.bottom - ((v - _lo) / (_hi - _lo)).clamp(0.0, 1.0) * plot.height;

    void text(String s, Offset at, TextStyle style,
        {double ax = 0, double ay = .5}) {
      final tp = TextPainter(
          text: TextSpan(text: s, style: style),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas, at - Offset(tp.width * ax, tp.height * ay));
      tp.dispose();
    }

    // The scale: 30 to 170 by twenty, numbers only.
    final axis = F.num(F.cap).copyWith(color: ink3, fontWeight: FontWeight.w700);
    for (var v = _lo; v <= _hi; v += 20) {
      text(v.toStringAsFixed(0), Offset(S.x3, yOf(v)), axis);
    }

    // The line: the night's own colour between the handles, faint outside.
    final bright = Paint()
      ..color = C.blockSleep
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final dim = Paint()
      ..color = C.blockSleep.withValues(alpha: .32)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    HrPoint? last;
    for (final pt in hr) {
      if (pt.t < from || pt.t > to) {
        last = null;
        continue;
      }
      final l = last;
      // A gap of more than five minutes is a gap, not a line across it.
      if (l != null && pt.t - l.t <= 300) {
        final inside = pt.t > bed && l.t < wake;
        canvas.drawLine(Offset(xOf(l.t), yOf(l.v)), Offset(xOf(pt.t), yOf(pt.v)),
            inside ? bright : dim);
      }
      last = pt;
    }
    if (hr.isEmpty) {
      text('No heart rate for these hours', plot.center,
          F.cap.copyWith(color: ink3), ax: .5);
    }

    // Movement: its word over the lane, then a column a minute.
    text('MOVEMENT', Offset(plot.center.dx, plot.bottom + laneLabel / 2),
        F.caps.copyWith(color: ink3), ax: .5);
    paintMovement(canvas, lane, movement, xOf, ink3.withValues(alpha: .7));

    // The handles: dotted, a dot at the foot, the time under it. The one
    // under the finger is drawn a little heavier.
    for (final (t, isBed) in [(bed, true), (wake, false)]) {
      if (t < from || t > to) continue;
      final x = xOf(t);
      final hot = held == isBed;
      final dots = Paint()
        ..color = ink
        ..strokeWidth = hot ? 2 : 1.4
        ..strokeCap = StrokeCap.round;
      for (var y = 0.0; y < lane.bottom; y += 5) {
        canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 2, lane.bottom)), dots);
      }
      canvas.drawCircle(Offset(x, lane.bottom), hot ? 5 : 4, Paint()..color = ink);
      final at = DateTime.fromMillisecondsSinceEpoch(t * 1000);
      text(formatClock(at.hour, at.minute),
          Offset(x, lane.bottom + foot / 2 + S.x1),
          F.num(F.body).copyWith(color: ink, fontWeight: FontWeight.w700),
          ax: x < left + S.x8 ? 0 : (x > size.width - S.x8 ? 1 : .5));
    }
  }

  @override
  bool shouldRepaint(_NightChart o) =>
      o.hr != hr ||
      o.movement != movement ||
      o.from != from ||
      o.to != to ||
      o.bed != bed ||
      o.wake != wake ||
      o.held != held ||
      o.ink != ink;
}
