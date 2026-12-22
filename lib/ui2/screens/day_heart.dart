// THE DAY'S HEART RATE, sideways: every minute from falling asleep last night
// to now, with the night and each activity marked over it — the night's
// length and each activity's strain on top, their stretches shaded and drawn
// in their own colour, the wake as a green line and the day's strain over the
// last reading. Under the trace, one column a minute for how much the wrist
// moved (movement_lane.dart). Opened from My Day's expand button; pinch to
// zoom, drag to move along a zoomed day.

import '../../state/duration_format.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/db.dart';
import '../../state/clock_format.dart';
import '../activity/catalogue.dart';
import '../ui2.dart';
import 'coach_here.dart' show CoachHere;
import 'home_screen.dart' show repoOf;
import 'movement_lane.dart';
import 'window_editor.dart' show HrPoint;

/// One stretch marked on the day: the night, or an activity.
typedef DayMark = ({int from, int to, IconData icon, String value, bool sleep});

class DayHeartScreen extends StatefulWidget {
  /// The local day, `yyyy-MM-dd`.
  final String day;

  /// The night that ended on [day] (`getDaySleepV2`) and the day's sessions
  /// (`getSessions`), as My Day already holds them.
  final Map<String, dynamic> night;
  final List<Map<String, dynamic>> sessions;
  final List<Map<String, dynamic>> naps;

  /// The day's strain, for the figure over the last reading.
  final double? strain;

  /// Per-minute heart rate, for a test; the band's store when null.
  final Future<List<HrPoint>> Function(int from, int to)? hr;

  /// Movement for the lane under the trace, for a test; [readMovement] when
  /// null.
  final Future<List<MovePoint>> Function(int from, int to)? movement;

  /// "Now", for a test.
  final DateTime? now;

  const DayHeartScreen({
    super.key,
    required this.day,
    this.night = const {},
    this.sessions = const [],
    this.naps = const [],
    this.strain,
    this.hr,
    this.movement,
    this.now,
  });

  @override
  State<DayHeartScreen> createState() => _DayHeartScreenState();
}

Future<List<HrPoint>> _readHr(int from, int to) async {
  try {
    final rows = await LocalDb.hrPerMinuteBetween(from, to);
    return [
      for (final r in rows)
        if (r['t'] is num && r['v'] is num)
          (t: (r['t'] as num).toInt(), v: (r['v'] as num).toDouble()),
    ];
  } catch (_) {
    return const [];
  }
}

class _DayHeartScreenState extends State<DayHeartScreen> {
  List<HrPoint> _hr = const [];
  List<MovePoint> _move = const [];
  late final int _t0, _t1;
  late final List<DayMark> _marks;
  int? _wake;

  /// The view, in epoch seconds; the whole day when not zoomed.
  late int _v0, _v1;
  int _pinchSpan = 0, _pinchFrom = 0;
  int? _scrubTime;
  double? _scrubHr;

  DateTime get _now => widget.now ?? DateTime.now();

  bool _turned = false;

  /// A phone is turned on its side for the chart; a tablet or an unfolded
  /// foldable has the width whichever way it is held.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final turn = !bigScreen(context);
    if (turn == _turned) return;
    _turned = turn;
    SystemChrome.setPreferredOrientations(turn
        ? const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight
          ]
        : const []);
  }

  @override
  void initState() {
    super.initState();
    final d = DateTime.tryParse(widget.day) ?? _now;
    final dayStart = DateTime(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 1000;
    final dayEnd =
        DateTime(d.year, d.month, d.day + 1).millisecondsSinceEpoch ~/ 1000;
    final nowSec = _now.millisecondsSinceEpoch ~/ 1000;
    final n = widget.night;
    final onset = (n['onset_ts'] as num?)?.toInt();
    final wake = (n['wake_ts'] as num?)?.toInt();
    final tst = n['duration_min'] as num?;
    _wake = wake;
    _marks = [
      if (onset != null && wake != null && tst != null)
        (
          from: onset,
          to: wake,
          icon: ActIcons.sleep,
          value: durationText(tst),
          sleep: true,
        ),
      for (final s in widget.sessions)
        if (s['start_ts'] is num)
          (
            from: (s['start_ts'] as num).toInt(),
            to: (s['end_ts'] as num?)?.toInt() ??
                (s['start_ts'] as num).toInt() +
                    ((s['duration_min'] as num?)?.toInt() ?? 0) * 60,
            icon: activityByName(s['type'] as String?)?.icon ??
                LucideIcons.activity,
            value: (s['strain'] as num?)?.toStringAsFixed(1) ?? '--',
            sleep: false,
          ),
      for (final nap in widget.naps)
        if ((nap['start'] ?? nap['start_ts']) is num &&
            (nap['end'] ?? nap['end_ts']) is num)
          (
            from: ((nap['start'] ?? nap['start_ts']) as num).toInt(),
            to: ((nap['end'] ?? nap['end_ts']) as num).toInt(),
            icon: LucideIcons.sun,
            value: () {
              final start = ((nap['start'] ?? nap['start_ts']) as num).toInt();
              final end = ((nap['end'] ?? nap['end_ts']) as num).toInt();
              final mins = (nap['duration_min'] as num?)?.toInt() ??
                  ((end - start) ~/ 60);
              return durationText(mins);
            }(),
            sleep: true,
          ),
    ];
    // From falling asleep (or midnight) to now (or the end of a past day).
    _t0 = math.min(onset ?? dayStart, dayStart);
    _t1 = math.max(_t0 + 3600, math.min(nowSec, dayEnd));
    _v0 = _t0;
    _v1 = _t1;
    (widget.hr ?? _readHr)(_t0, _t1).then((pts) {
      if (mounted) setState(() => _hr = pts);
    });
    // After the first frame: the repository is read off the tree, which
    // initState may not do.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final read = widget.movement ??
          (int a, int b) =>
              readMovement(a, b, repo: repoOf(context), day: widget.day);
      read(_t0, _t1).then((m) {
        if (mounted) setState(() => _move = m);
      });
    });
  }

  @override
  void dispose() {
    _pulse.stop();
    // Back to whatever the app allows: portrait for a phone held upright.
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  void _setView(int from, int span) {
    span = span.clamp(30 * 60, _t1 - _t0);
    from = from.clamp(_t0, _t1 - span);
    setState(() {
      _v0 = from;
      _v1 = from + span;
    });
  }

  void _pinch(PinchPhase phase, double scale, double focal, double pan) {
    setState(() => _scrubTime = null);
    switch (phase) {
      case PinchPhase.start:
        _pinchSpan = _v1 - _v0;
        _pinchFrom = _v0;
      case PinchPhase.update:
        final span = (_pinchSpan / math.max(scale, .01)).round();
        final at = _pinchFrom + (focal * _pinchSpan).round();
        _setView(at - ((focal + pan) * span).round(), span);
      case PinchPhase.end:
        break;
    }
  }

  /// One finger scrubs through minute-by-minute heart rate.
  void _onScrub(double f) {
    final span = _v1 - _v0;
    final t = _v0 + (f * span).round();
    HrPoint? closest;
    var minDiff = 1 << 30;
    for (final pt in _hr) {
      final diff = (pt.t - t).abs();
      if (diff < minDiff) {
        minDiff = diff;
        closest = pt;
      }
    }
    setState(() {
      _scrubTime = t;
      _scrubHr = (closest != null && minDiff <= 90) ? closest.v : null;
    });
    _pulse.beat(_scrubHr?.round());
  }

  final _pulse = HeartbeatHaptic();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final strain = widget.strain;
    return Scaffold(
      // Edge to edge: the top strip used to stop short of the screen's side
      // inset and looked cut off. Only the content keeps clear of a notch.
      body: CoachHere(
        topic: () => null,
        screen: 'Heart rate',
        child: SafeArea(
        left: false,
        right: false,
        child: LayoutBuilder(builder: (c, box) {
          final w = box.maxWidth, h = box.maxHeight;
          final pad = MediaQuery.paddingOf(c);
          // The y labels' gutter on the left; the chart runs to the right
          // edge now the magnifier is gone.
          final left = pad.left + S.x12, right = w - pad.right - S.x5;
          // A slim strip: an icon and a figure per mark, no more.
          final headH = math.min(S.x16 + S.x2, h * .2);
          final span = math.max(1, _v1 - _v0);
          double xOf(int t) => left + (t - _v0) / span * (right - left);
          final end = _hr.isEmpty ? _t1 : _hr.last.t;
          final endX = xOf(end);

          // The marks over the chart, grouped where they would overlap.
          final shown = [
            for (final m in _marks)
              if (m.to > _v0 && m.from < _v1)
                (m: m, x: (xOf(math.max(m.from, _v0)) + xOf(math.min(m.to, _v1))) / 2),
          ];
          final groups = clusterMarks(shown, (e) => e.x, gap: S.x12 + S.x1);

          return Stack(children: [
            // The strip along the top: darker than the chart under it.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: headH,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.alphaBlend(C.char.withValues(alpha: .6), p.bg),
                  border: Border(
                    top: BorderSide(color: C.char, width: S.half),
                    bottom: BorderSide(color: C.char, width: S.half),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: headH,
              bottom: 0,
              child: Scrubber(
                value: null,
                onChanged: _onScrub,
                onLift: () {
                  _pulse.stop();
                  setState(() => _scrubTime = null);
                },
                onPinch: _pinch,
                label: 'Heart rate through the day',
                describe: (f) {
                  final t = DateTime.fromMillisecondsSinceEpoch(
                      (_v0 + (f * span).round()) * 1000);
                  return formatClock(t.hour, t.minute);
                },
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _DayPaint(
                    hr: _hr,
                    move: _move,
                    marks: _marks,
                    v0: _v0,
                    v1: _v1,
                    left: left,
                    right: right,
                    wake: _wake,
                    end: end,
                    first: _t0,
                    gutter: pad.left,
                    ink: p.ink,
                    ink3: p.ink3,
                    grid: p.ink.withValues(alpha: .08),
                  ),
                ),
              ),
            ),
            if (_scrubTime != null)
              Builder(builder: (c) {
                final sx = xOf(_scrubTime!);
                if (sx < left || sx > right) return const SizedBox.shrink();
                final dt = DateTime.fromMillisecondsSinceEpoch(_scrubTime! * 1000);
                final timeStr = formatClock(dt.hour, dt.minute);
                final hrStr = _scrubHr != null ? '${_scrubHr!.round()} BPM' : '-- BPM';
                final mv = movementAt(_move, _scrubTime!);
                return Stack(children: [
                  Positioned(
                    left: sx - 0.75,
                    top: headH,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Container(
                        width: 1.5,
                        color: C.white.withValues(alpha: .75),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (sx - 55).clamp(left, right - 110),
                    top: headH + S.x2,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: S.x3, vertical: S.x1),
                        decoration: BoxDecoration(
                          color: C.char.withValues(alpha: .92),
                          borderRadius: R.rMd,
                          border: Border.all(color: C.white.withValues(alpha: .2)),
                          boxShadow: [
                            BoxShadow(
                              color: C.char.withValues(alpha: .5),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(timeStr,
                                style: F.caps.copyWith(
                                    color: p.ink3, fontWeight: FontWeight.w700)),
                            const SizedBox(width: S.x2),
                            Text(hrStr,
                                style: F.num(F.cap).copyWith(
                                    color: C.white, fontWeight: FontWeight.w700)),
                            if (mv != null) ...[
                              const SizedBox(width: S.x2),
                              Text('${(mv * 100).round()}% MOVING',
                                  style: F.num(F.cap).copyWith(
                                      color: p.ink3,
                                      fontWeight: FontWeight.w700)),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ]);
              }),
            // Each mark's icon and figure, or how many share the spot.
            for (final g in groups)
              Builder(builder: (c) {
                final x = g.map((e) => e.x).reduce((a, b) => a + b) / g.length;
                final one = g.length == 1 ? g.first.m : null;
                return Positioned(
                  left: x - S.x12,
                  width: S.x12 * 2,
                  top: S.x1,
                  height: headH - S.x2,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    one == null
                        ? MarkCount(g.length, color: p.ink, size: I.md)
                        : Icon(one.icon, size: I.md, color: p.ink),
                    const SizedBox(height: S.x1),
                    Text(one?.value ?? '',
                        style: F.num(F.head).copyWith(
                            color: p.ink, fontWeight: FontWeight.w700)),
                  ]),
                );
              }),
            // Under each mark, a bar the width of its stretch.
            for (final m in _marks)
              if (m.to > _v0 && m.from < _v1)
                Positioned(
                  left: xOf(math.max(m.from, _v0)),
                  width: math.max(S.x1, xOf(math.min(m.to, _v1)) - xOf(math.max(m.from, _v0))),
                  top: headH - S.x1,
                  height: S.x1,
                  child: ColoredBox(color: m.sleep ? C.dialSleep : C.dialStrain),
                ),
            // The day's strain, over the last reading — or beside the mark it
            // would land on, so a late activity's figure is never covered.
            if (endX > left && endX <= right + S.x2)
              Positioned(
                left: _strainX(endX, [
                      for (final g in groups)
                        g.map((e) => e.x).reduce((a, b) => a + b) / g.length,
                    ], left, w - pad.right) -
                    S.x12,
                width: S.x12 * 2,
                top: S.x1,
                height: headH - S.x2,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('STRAIN',
                      style: F.over.copyWith(
                          color: C.dialStrain, fontWeight: FontWeight.w800)),
                  const SizedBox(height: S.half),
                  Text(strain == null ? '--' : strain.toStringAsFixed(1),
                      style: F.num(F.head).copyWith(
                          color: C.dialStrain, fontWeight: FontWeight.w700)),
                ]),
              ),
            Positioned(
              left: pad.left + S.x1,
              top: S.x1,
              child: Pressable(
                onTap: () => Navigator.of(c).maybePop(),
                semanticLabel: 'Close',
                child: SizedBox(
                  width: S.tap,
                  height: S.tap,
                  child: Icon(LucideIcons.x, size: I.lg, color: p.ink),
                ),
              ),
            ),
          ]);
        }),
      ),
      ),
    );
  }
}

/// Where the strain figure's centre goes: at [x] unless a mark's figure is
/// within one label width, then just clear of it on whichever side fits.
double _strainX(double x, List<double> marks, double lo, double hi) {
  const half = S.x12, clear = S.x12 * 2;
  final hit = marks.where((m) => (m - x).abs() < clear).toList();
  if (hit.isEmpty) return x;
  final right = hit.reduce(math.max) + clear;
  if (right + half <= hi) return right;
  return math.max(lo + half, hit.reduce(math.min) - clear);
}

class _DayPaint extends CustomPainter {
  final List<HrPoint> hr;
  final List<MovePoint> move;
  final List<DayMark> marks;
  final int v0, v1, end, first;
  final int? wake;
  final double left, right;

  /// The side inset the labels keep clear of.
  final double gutter;
  final Color ink, ink3, grid;

  _DayPaint({
    required this.hr,
    required this.move,
    required this.marks,
    required this.v0,
    required this.v1,
    required this.left,
    required this.right,
    required this.wake,
    required this.end,
    required this.first,
    this.gutter = 0,
    required this.ink,
    required this.ink3,
    required this.grid,
  });

  static const _lo = 20.0, _hi = 220.0;

  @override
  void paint(Canvas canvas, Size size) {
    const foot = S.x10;
    // The movement lane takes the room the slimmer strip gave back.
    final laneH = move.isEmpty ? 0.0 : math.min(S.x12, size.height * .16);
    final floor = size.height - foot;
    final plot = Rect.fromLTRB(
        left, 0, right, floor - (laneH > 0 ? laneH + S.x2 : 0));
    final span = math.max(1, v1 - v0);
    double xOf(num t) => left + (t - v0) / span * (right - left);
    double yOf(double v) =>
        plot.bottom - (v - _lo) / (_hi - _lo) * plot.height;

    // The marked stretches, behind everything — down through the movement
    // lane too, so an activity's moving shows inside its own colour.
    for (final m in marks) {
      if (m.to <= v0 || m.from >= v1) continue;
      final a = xOf(math.max(m.from, v0)), b = xOf(math.min(m.to, v1));
      canvas.drawRect(
          Rect.fromLTRB(a, plot.top, b, floor),
          Paint()
            ..color = m.sleep
                ? ink.withValues(alpha: .06)
                : C.dialStrain.withValues(alpha: .1));
    }

    // Grid lines every 40 bpm, labelled in the margin.
    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var v = 40.0; v <= 200; v += 40) {
      final y = yOf(v);
      canvas.drawLine(Offset(left, y), Offset(right, y), gp);
      _text(canvas, '${v.round()}', Offset((gutter + left) / 2, y), ink3,
          centre: true);
    }

    // The trace: the night in the night's colour, an activity in blue, the
    // rest of the day in grey. Broken where the band was off.
    Color colorAt(int t) {
      for (final m in marks) {
        if (t >= m.from && t <= m.to) return m.sleep ? C.dialSleep : C.dialStrain;
      }
      return ink3.withValues(alpha: .75);
    }

    canvas.save();
    canvas.clipRect(Rect.fromLTRB(left, -S.x4, right, size.height));
    HrPoint? prev;
    for (final e in hr) {
      if (e.t < v0 - 120 || e.t > v1 + 120) {
        prev = null;
        continue;
      }
      if (prev != null && e.t - prev.t <= 300) {
        canvas.drawLine(
            Offset(xOf(prev.t), yOf(prev.v)),
            Offset(xOf(e.t), yOf(e.v)),
            Paint()
              ..color = colorAt(e.t)
              ..strokeWidth = 1.6
              ..strokeCap = StrokeCap.round);
      }
      prev = e;
    }
    canvas.restore();

    void dashed(double x, Color c) {
      if (x < left - 1 || x > right + 1) return;
      final p = Paint()
        ..color = c
        ..strokeWidth = 1.6;
      for (var y = plot.top; y < size.height - foot + S.x3; y += S.x2) {
        canvas.drawLine(Offset(x, y), Offset(x, y + S.x1), p);
      }
    }

    // How much the wrist moved, a column a minute, on the trace's own clock.
    if (laneH > 0) {
      final lane = Rect.fromLTRB(left, floor - laneH, right, floor);
      canvas.drawLine(Offset(left, floor), Offset(right, floor), gp);
      paintMovement(canvas, lane, move, xOf, ink.withValues(alpha: .4));
      _small(canvas, 'MOVE', Offset((gutter + left) / 2, lane.center.dy), ink3);
    }

    // The wake, and the last reading.
    if (wake != null) dashed(xOf(wake!), C.recGreen);
    dashed(xOf(end), C.dialStrain);

    // Clock times along the foot: where the view begins, every four hours,
    // and where it ends.
    final labels = <(double, String, bool)>[];
    String clock(int t) {
      final d = DateTime.fromMillisecondsSinceEpoch(t * 1000);
      return formatClock(d.hour, d.minute);
    }

    final viewEnd = math.min(v1, end);
    labels.add((xOf(v0), clock(v0), false));
    final step = span > 10 * 3600 ? 4 : (span > 4 * 3600 ? 2 : 1);
    final s0 = DateTime.fromMillisecondsSinceEpoch(v0 * 1000);
    var t = DateTime(s0.year, s0.month, s0.day, s0.hour + 1);
    while (t.hour % step != 0) {
      t = DateTime(t.year, t.month, t.day, t.hour + 1);
    }
    for (;
        t.millisecondsSinceEpoch ~/ 1000 < viewEnd;
        t = DateTime(t.year, t.month, t.day, t.hour + step)) {
      final ts = t.millisecondsSinceEpoch ~/ 1000;
      labels.add((xOf(ts), clock(ts), false));
    }
    labels.add((xOf(viewEnd), clock(viewEnd), true));
    double? last;
    for (var i = 0; i < labels.length; i++) {
      final (x, s, isEnd) = labels[i];
      // Never two labels on top of each other: the ends win.
      final nextX = i + 1 < labels.length ? labels[i + 1].$1 : null;
      if (!isEnd && i > 0 && nextX != null && labels[i + 1].$3 && nextX - x < S.x16) {
        continue;
      }
      if (last != null && x - last < S.x16) continue;
      _text(canvas, s, Offset(x, size.height - foot / 2), ink3, centre: true);
      last = x;
    }
  }

  void _small(Canvas canvas, String s, Offset at, Color color) {
    final tp = TextPainter(
      text: TextSpan(
          text: s,
          style: F.over.copyWith(color: color, fontWeight: FontWeight.w800)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  void _text(Canvas canvas, String s, Offset at, Color color, {bool centre = false}) {
    final tp = TextPainter(
      text: TextSpan(
          text: s,
          style: F.num(F.head).copyWith(color: color, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas,
        centre ? at - Offset(tp.width / 2, tp.height / 2) : at);
  }

  @override
  bool shouldRepaint(_DayPaint o) =>
      o.hr != hr ||
      o.move != move ||
      o.v0 != v0 ||
      o.v1 != v1 ||
      o.end != end ||
      o.ink != ink;
}
