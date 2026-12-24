// EXERCISE DETAILS: one lift's photo, and its Progress, History and
// Instructions under it. The numbers are the person's own logged sets
// (strength_set), grouped by session; nothing is invented for a lift they
// have not done.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../compute/strength_stats.dart';
import '../../data/day_label.dart';
import '../../data/strength_store.dart';
import '../activity/catalogue.dart';
import '../activity/exercise_image.dart';
import '../ui2.dart';
import 'home_screen.dart' show unitsOf;
import 'strength_flow_parts.dart';

/// Opens the details of the lift [key] (a library or custom key).
Future<void> openExerciseDetail(BuildContext c, String key) =>
    Navigator.of(c).push(MaterialPageRoute<void>(
        builder: (_) => ExerciseDetailScreen(exerciseKey: key)));

class ExerciseDetailScreen extends StatefulWidget {
  final String exerciseKey;

  /// Test seams: the logged rows (else read from the store) and the tab.
  final List<LoggedRow>? rows;
  final int tab;
  const ExerciseDetailScreen(
      {super.key, required this.exerciseKey, this.rows, this.tab = 0});

  @override
  State<ExerciseDetailScreen> createState() => _ExerciseDetailScreenState();
}

class _ExerciseDetailScreenState extends State<ExerciseDetailScreen> {
  late int _tab = widget.tab;
  List<LoggedRow> _rows = const [];
  int _span = 0; // 0 month, 1 six months
  int _back = 0;
  List<String> _steps = const [];

  ExerciseDef? get _def => exerciseByKey(widget.exerciseKey);

  @override
  void initState() {
    super.initState();
    if (widget.rows != null) {
      _rows = [
        for (final r in widget.rows!)
          if (r.key == widget.exerciseKey) r,
      ];
    } else {
      StrengthStore.loggedRows().then((all) {
        if (mounted) {
          setState(() => _rows = [
                for (final r in all)
                  if (r.key == widget.exerciseKey) r,
              ]);
        }
      }).catchError((Object _) {});
    }
    exerciseSteps(_def).then((s) {
      if (mounted) setState(() => _steps = s);
    });
  }

  /// Each session's best set for the lift, newest first: reps and load.
  List<({String session, int ts, int reps, double? kg})> get _sessions {
    final best = <String, ({int ts, int reps, double? kg})>{};
    for (final r in _rows) {
      final n = r.reps ?? 0;
      if (n < 1 || r.ts == null) continue;
      final b = best[r.session];
      final heavier = (r.kg ?? 0) > (b?.kg ?? 0);
      if (b == null || heavier || ((r.kg ?? 0) == (b.kg ?? 0) && n > b.reps)) {
        best[r.session] = (ts: r.ts!, reps: n, kg: r.kg);
      }
    }
    final out = [
      for (final e in best.entries)
        (session: e.key, ts: e.value.ts, reps: e.value.reps, kg: e.value.kg),
    ]..sort((a, b) => b.ts.compareTo(a.ts));
    return out;
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final def = _def;
    final w = MediaQuery.sizeOf(c).width;
    // The photo sits in its own rounded box under the bar, never behind it
    // or under the name.
    final boxW = w - S.x4 * 2;
    final boxH = (boxW * .62).roundToDouble();
    return Scaffold(
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.only(top: S.x3),
          child: SwBar('Exercise details',
              trailing: Icon(LucideIcons.info, size: I.lg, color: p.ink)),
        ),
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x5),
            child: ClipRRect(
              borderRadius: R.rLg,
              child: ColoredBox(
                color: p.card,
                child: ExerciseImage(
                    def: def,
                    width: boxW,
                    height: boxH,
                    radius: BorderRadius.zero,
                    animate: true),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(def?.label ?? widget.exerciseKey,
                  style: F.t2.copyWith(
                      color: p.ink, fontWeight: FontWeight.w500)),
              const SizedBox(height: S.x2 + 1),
              Row(children: [
                for (final (i, t) in const ['Progress', 'History', 'Instructions']
                    .indexed) ...[
                  if (i > 0) const SizedBox(width: S.x2),
                  Pressable(
                    onTap: () => setState(() => _tab = i),
                    semanticLabel: t,
                    child: Container(
                      height: S.x8 + 2,
                      padding: const EdgeInsets.symmetric(horizontal: S.x3),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _tab == i
                            ? p.ink
                            : p.ink.withValues(alpha: .1),
                        borderRadius: R.rPill,
                      ),
                      child: Text(t,
                          style: F.stBody.copyWith(
                              color: _tab == i ? p.bg : p.ink,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ]),
              const SizedBox(height: S.x5),
              if (_tab == 0) ..._progress(c),
              if (_tab == 1) ..._history(c),
              if (_tab == 2) ..._instructions(c),
              if (_tab != 2) ...[
                const SizedBox(height: S.x6),
                ..._instructions(c),
              ],
              const SizedBox(height: S.x8),
            ]),
          ),
        ]),
        ),
      ]),
    );
  }

  // ── PROGRESS ──────────────────────────────────────────────────────────────

  List<Widget> _progress(BuildContext c) {
    final p = P.of(c);
    final u = unitsOf(c);
    final span = _span == 0 ? VolumeSpan.month : VolumeSpan.sixMonths;
    final win = volumeWindow(_rows, span, today: todayLabel(), back: _back);
    final loaded = _rows.any((r) => (r.kg ?? 0) > 0);
    // Without a load there is no volume: the figure is the reps done.
    final repBars = <double?>[];
    if (!loaded) {
      for (final b in win.bars) {
        var n = 0;
        for (final r in _rows) {
          final d = r.ts == null
              ? null
              : dayLabelOf(DateTime.fromMillisecondsSinceEpoch(r.ts! * 1000));
          if (d != null && d.compareTo(b.from) >= 0 && d.compareTo(b.to) <= 0) {
            n += r.reps ?? 0;
          }
        }
        repBars.add(n == 0 ? null : n.toDouble());
      }
    }
    final bars = loaded ? [for (final b in win.bars) b.kg] : repBars;
    final have = bars.whereType<double>().toList();
    final avg = have.isEmpty ? null : have.reduce((a, b) => a + b) / have.length;
    final unit = loaded ? (u?.weightUnit ?? 'kg') : 'reps';
    final shown = avg == null
        ? '--'
        : (loaded && u != null ? u.weightField(avg) : avg.round().toString());
    final top = have.isEmpty ? 0.0 : have.reduce((a, b) => a > b ? a : b);
    final axis = volumeAxis(top <= 0 ? 0 : top);
    String d(String l) => DateFormat('MMM d').format(DateTime.parse(l));
    final range =
        '${d(win.from)} - ${d(win.to)}, ${DateTime.parse(win.to).year % 100}'
            .toUpperCase();
    return [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AVG VOLUME', style: F.stCaps.copyWith(color: p.ink3)),
            const SizedBox(height: S.x1),
            Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(shown,
                      style: F.n34.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
                  const SizedBox(width: S.x1),
                  Text(unit, style: F.stRow.copyWith(color: p.ink2)),
                ]),
          ]),
        ),
        RangeSegments(const ['M', '6M'], _span, (i) => setState(() {
              _span = i;
              _back = 0;
            }),
            width: 148, height: S.x8 + S.x2),
      ]),
      const SizedBox(height: S.x3),
      Align(
        alignment: Alignment.centerRight,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Pressable(
            onTap: () => setState(() => _back++),
            semanticLabel: 'Earlier',
            child: SizedBox.square(
                dimension: S.x8,
                child: Icon(LucideIcons.chevronLeft, size: I.md, color: p.ink)),
          ),
          Text(range, style: F.stCaps.copyWith(color: p.ink)),
          Pressable(
            onTap: _back == 0 ? null : () => setState(() => _back--),
            semanticLabel: 'Later',
            child: SizedBox.square(
                dimension: S.x8,
                child: Icon(LucideIcons.chevronRight,
                    size: I.md,
                    color: _back == 0 ? p.ink3.withValues(alpha: .4) : p.ink)),
          ),
        ]),
      ),
      const SizedBox(height: S.x4),
      SizedBox(
        height: 170,
        // No sets in the window: say so, not an axis over nothing.
        child: have.isEmpty
            ? Center(
                child: Text('Nothing logged in these dates.',
                    style: F.stBody.copyWith(color: p.ink3)))
            : CustomPaint(
          size: Size.infinite,
          painter: _BarsPainter(
            bars: bars,
            labels: [for (final b in win.bars) d(b.from)],
            hi: axis.hi,
            step: axis.step,
            bar: C.dialStrain,
            ink: p.ink3,
            grid: p.ink.withValues(alpha: .08),
          ),
        ),
      ),
      const SizedBox(height: S.x6),
      Text('Personal Records', style: F.swSection.copyWith(color: p.ink)),
      const SizedBox(height: S.x4),
      if (_rows.isNotEmpty) ...[
        RecordsHero(exerciseKey: widget.exerciseKey, rows: _rows),
        const SizedBox(height: S.x4),
      ],
      ..._records(c, 3),
    ];
  }

  List<Widget> _records(BuildContext c, int n) {
    final p = P.of(c);
    if (_sessions.isEmpty) {
      return [
        Text('Nothing logged for this lift yet.',
            style: F.stBody.copyWith(color: p.ink3)),
      ];
    }
    final ranked = [..._sessions]..sort((a, b) {
        final k = (b.kg ?? 0).compareTo(a.kg ?? 0);
        return k != 0 ? k : b.reps.compareTo(a.reps);
      });
    return [for (final s in ranked.take(n)) _SessionRow(s, rank: ranked.indexOf(s) + 1)];
  }

  // ── HISTORY ───────────────────────────────────────────────────────────────

  List<Widget> _history(BuildContext c) {
    final p = P.of(c);
    return [
      Text('History', style: F.swSection.copyWith(color: p.ink)),
      const SizedBox(height: S.x4),
      if (_sessions.isEmpty)
        Text('Nothing logged for this lift yet.',
            style: F.stBody.copyWith(color: p.ink3))
      else
        for (final s in _sessions) _SessionRow(s),
    ];
  }

  // ── INSTRUCTIONS ──────────────────────────────────────────────────────────

  List<Widget> _instructions(BuildContext c) {
    final p = P.of(c);
    final def = _def;
    return [
      Text('Instructions', style: F.swSection.copyWith(color: p.ink)),
      const SizedBox(height: S.x4),
      LayoutBuilder(
        builder: (_, box) => ExerciseImage(
            def: def,
            width: box.maxWidth,
            height: box.maxWidth * .56,
            radius: R.rMd,
            animate: true),
      ),
      const SizedBox(height: S.x4),
      if (_steps.isNotEmpty)
        Text(_steps.join(' '),
            style: F.stBody.copyWith(color: p.ink, height: 1.6)),
      if (def != null) ...[
        const SizedBox(height: S.x4),
        Text('Equipment', style: F.stRow.copyWith(color: p.ink)),
        const SizedBox(height: S.x2),
        Text(def.bodyweight || def.equipment.isEmpty
                ? 'Bodyweight'
                : def.equipment.join(', '),
            style: F.stBody.copyWith(color: p.ink3)),
        const SizedBox(height: S.x4),
        Text('Muscle Groups', style: F.stRow.copyWith(color: p.ink)),
        const SizedBox(height: S.x2),
        Text(
            <String>{
              if (def.category.isNotEmpty) def.category,
              ...def.primaryMuscles,
            }.join(', '),
            style: F.stBody.copyWith(color: p.ink3)),
      ],
    ];
  }
}

class _SessionRow extends StatefulWidget {
  final ({String session, int ts, int reps, double? kg}) s;
  final int? rank;
  const _SessionRow(this.s, {this.rank});

  @override
  State<_SessionRow> createState() => _SessionRowState();
}

class _SessionRowState extends State<_SessionRow> {
  bool _open = false;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final u = unitsOf(c);
    final s = widget.s;
    final date = DateFormat('MMMM d, y')
        .format(DateTime.fromMillisecondsSinceEpoch(s.ts * 1000));
    final load = (s.kg ?? 0) > 0
        ? '${u?.weightField(s.kg) ?? s.kg} ${u?.weightUnit ?? 'kg'}'
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x3),
      child: Pressable(
        onTap: () => setState(() => _open = !_open),
        semanticLabel: '${s.reps} reps, $date',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          decoration: BoxDecoration(
              color: p.ink.withValues(alpha: .07), borderRadius: R.rMd),
          child: Column(children: [
            SizedBox(
              height: S.x12 + S.x2,
              child: Row(children: [
                Text('${s.reps}',
                    style: F.n24.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
                const SizedBox(width: S.x1),
                Text('reps', style: F.stRow.copyWith(color: p.ink2)),
                if (load != null) ...[
                  const SizedBox(width: S.x3),
                  Text(load, style: F.stRow.copyWith(color: p.ink2)),
                ],
                if (widget.rank != null) ...[
                  const SizedBox(width: S.x2),
                  Icon(LucideIcons.medal, size: I.md, color: C.amber),
                ],
                const Spacer(),
                Text(date, style: F.stBody.copyWith(color: p.ink3)),
                const SizedBox(width: S.x3),
                Icon(_open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: I.md, color: p.ink),
              ]),
            ),
            if (_open)
              Padding(
                padding: const EdgeInsets.only(bottom: S.x4),
                child: Row(children: [
                  Expanded(
                    child: Text('Best set: ${s.reps} reps'
                        '${load == null ? ', bodyweight' : ' at $load'}',
                        style: F.stBody.copyWith(color: p.ink2)),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<double?> bars;
  final List<String> labels;
  final double hi, step;
  final Color bar, ink, grid;
  _BarsPainter({
    required this.bars,
    required this.labels,
    required this.hi,
    required this.step,
    required this.bar,
    required this.ink,
    required this.grid,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const left = 28.0, bottom = 22.0;
    final plot = Rect.fromLTRB(left, 4, size.width, size.height - bottom);
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final steps = (hi / step).round().clamp(1, 8);
    for (var i = 0; i <= steps; i++) {
      final y = plot.bottom - plot.height * (i * step / hi);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), line);
      final tp = TextPainter(
        text: TextSpan(
            text: '${(i * step).round()}',
            style: F.stAxis.copyWith(color: ink)),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }
    final n = bars.length;
    final slot = plot.width / n;
    for (var i = 0; i < n; i++) {
      final v = bars[i];
      final cx = plot.left + slot * (i + .5);
      if (v != null && hi > 0) {
        final h = plot.height * (v / hi).clamp(0.0, 1.0);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(cx - 2, plot.bottom - h, 4, h),
                const Radius.circular(2)),
            Paint()..color = bar);
      }
      final tp = TextPainter(
        text: TextSpan(text: labels[i], style: F.stAxis.copyWith(color: ink)),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, plot.bottom + 6));
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}


/// The lift's records at a glance: the best estimated one-rep max counted
/// up, its line over the sessions drawn in, and the heaviest set and most
/// reps beside it. Warm-ups never count (strength_stats `isWarmup`).
class RecordsHero extends StatelessWidget {
  final String exerciseKey;
  final List<LoggedRow> rows;
  const RecordsHero({super.key, required this.exerciseKey, required this.rows});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final u = unitsOf(c);
    final unit = u?.weightUnit ?? 'kg';
    String w(double kg) => u?.weightField(kg) ??
        (kg == kg.roundToDouble() ? '${kg.round()}' : kg.toStringAsFixed(1));
    final best = bestOneRm(rows)[exerciseKey];
    final line = recordProgress(exerciseKey, RecordKind.oneRm, rows);
    final heavy = recordProgress(exerciseKey, RecordKind.weight, rows);
    final reps = [
      for (final r in rows)
        if (r.key == exerciseKey && !isWarmup(r)) r.reps ?? 0,
    ];
    final heaviest = heavy.isEmpty
        ? null
        : heavy.map((e) => e.v).reduce((a, b) => a > b ? a : b);
    final most = reps.isEmpty ? null : reps.reduce((a, b) => a > b ? a : b);
    String when(int? ts) => ts == null
        ? ''
        : DateFormat('MMM d')
            .format(DateTime.fromMillisecondsSinceEpoch(ts * 1000));

    Widget stat(String label, String value, String suffix) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: F.stCaps.copyWith(color: p.ink3)),
            const SizedBox(height: S.x1),
            Text.rich(TextSpan(children: [
              TextSpan(text: value, style: F.t2.copyWith(color: p.ink)),
              TextSpan(
                  text: suffix, style: F.stBody.copyWith(color: p.ink3)),
            ])),
          ]),
        );

    return Container(
      padding: const EdgeInsets.all(S.x4),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (best != null) ...[
          Row(children: [
            Icon(LucideIcons.trophy, size: I.sm, color: C.amber),
            const SizedBox(width: S.x2),
            Expanded(
              child: Text('EST. ONE-REP MAX',
                  style: F.stCaps.copyWith(color: p.ink3)),
            ),
            Text(when(best.ts), style: F.stBody.copyWith(color: p.ink3)),
          ]),
          const SizedBox(height: S.x2),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: best.value),
            duration: motion(c, Motion.roll),
            curve: Curves.easeOutQuart,
            builder: (c, v, _) => Text.rich(TextSpan(children: [
              TextSpan(
                  text: w(v), style: F.homeDial.copyWith(color: p.ink)),
              TextSpan(
                  text: ' $unit', style: F.stBody.copyWith(color: p.ink3)),
            ])),
          ),
          if (line.length > 1) ...[
            const SizedBox(height: S.x3),
            SizedBox(
              height: S.x10 + S.x4,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: motion(c, Motion.roll),
                curve: Ease.standard,
                builder: (c, t, _) => CustomPaint(
                  size: Size.infinite,
                  painter: OneRmLine([for (final e in line) e.v], t,
                      color: C.amber, track: p.ink.withValues(alpha: .08)),
                ),
              ),
            ),
          ],
          const SizedBox(height: S.x4),
          Divider(color: p.ink.withValues(alpha: .08), height: S.hair),
          const SizedBox(height: S.x4),
        ],
        Row(children: [
          if (heaviest != null) stat('HEAVIEST', w(heaviest), ' $unit'),
          if (most != null) stat('MOST REPS', '$most', ' reps'),
          stat('SESSIONS', '${{for (final r in rows) if (r.key == exerciseKey) r.session}.length}', ''),
        ]),
      ]),
    );
  }
}

/// The one-rep-max line, drawn in from the left as [t] goes 0 → 1, with a
/// dot on the last point and a faint floor under it.
class OneRmLine extends CustomPainter {
  final List<double> values;
  final double t;
  final Color color, track;
  OneRmLine(this.values, this.t, {required this.color, required this.track});

  @override
  void paint(Canvas cv, Size s) {
    if (values.length < 2) return;
    final lo = values.reduce((a, b) => a < b ? a : b);
    final hi = values.reduce((a, b) => a > b ? a : b);
    final span = (hi - lo).abs() < 1e-9 ? 1.0 : hi - lo;
    const pad = 4.0;
    Offset at(int i) => Offset(
        pad + (s.width - pad * 2) * i / (values.length - 1),
        pad + (s.height - pad * 2) * (1 - (values[i] - lo) / span));
    cv.drawLine(Offset(0, s.height - S.hair), Offset(s.width, s.height - S.hair),
        Paint()..color = track);
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    final m = path.computeMetrics().first;
    cv.drawPath(
        m.extractPath(0, m.length * t),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round);
    if (t >= 1) {
      cv.drawCircle(at(values.length - 1), 4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(OneRmLine o) => o.t != t || o.values != values;
}
