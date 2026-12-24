// The parts the monthly recap, a sick period's page and Your Patterns share:
// the card, its title, the stat tile with its change, the one-square-per-day
// grid of mornings, the count chips and the session palette.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/health_recap.dart' show Normal, shiftLabel;
import '../../l10n/app_localizations.dart';
import '../activity/catalogue.dart' show Track, activityByName;
import '../ui2.dart';
import 'dial_parts.dart';
import 'home/home_data.dart' show monthShortName, recoveryColor;

/// A recap card: the page's card ground and its pad.
class RecapCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets? padding;
  const RecapCard({super.key, required this.child, this.padding});

  @override
  Widget build(BuildContext c) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: S.x4),
        padding: padding ??
            const EdgeInsets.fromLTRB(kDialPad, S.x6, kDialPad, S.x6),
        decoration: dialCard(),
        child: child,
      );
}

/// A card's title in spaced capitals, with an optional line under it.
class RecapTitle extends StatelessWidget {
  final String text;
  final String? sub;
  final Widget? trailing;
  const RecapTitle(this.text, {super.key, this.sub, this.trailing});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.only(bottom: S.x4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(text.toUpperCase(),
                  style: F.dNav.copyWith(color: DC.ink, letterSpacing: 2)),
            ),
            ?trailing,
          ]),
          if (sub != null) ...[
            const SizedBox(height: S.x1 + S.half),
            Text(sub!, style: F.dBody.copyWith(color: DC.ink2)),
          ],
        ]),
      );
}

/// A figure and its smaller unit on one baseline.
Widget recapFigure(String value, String unit,
    {Color color = DC.ink, TextStyle big = F.n34}) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Text(value, style: big.copyWith(color: color)),
      if (unit.isNotEmpty) ...[
        const SizedBox(width: S.hair + S.half),
        Text(unit, style: F.nRow.copyWith(color: color)),
      ],
    ],
  );
}

/// The change under a figure: a triangle (green when better, orange when
/// worse, grey when neither way is better) or a dot for no change, the
/// change and what it is against.
class RecapDelta extends StatelessWidget {
  final double? now, before;

  /// +1 where up is better, −1 where down is, 0 where neither.
  final int better;
  final int decimals;
  final String unit;

  /// 'vs 32.5', 'vs your normal 65'; [same] when they match.
  final String against, same;
  const RecapDelta({
    super.key,
    required this.now,
    required this.before,
    required this.better,
    required this.against,
    required this.same,
    this.decimals = 0,
    this.unit = '',
  });

  @override
  Widget build(BuildContext c) {
    final a = now, b = before;
    if (a == null || b == null) {
      return Text('no comparison yet',
          style: F.dText.copyWith(color: DC.ink3));
    }
    final p = math.pow(10, decimals);
    final d = ((a - b) * p).round() / p;
    if (d == 0) {
      return Row(children: [
        Container(
            width: S.x1 + S.half,
            height: S.x1 + S.half,
            decoration:
                const BoxDecoration(color: DC.ink3, shape: BoxShape.circle)),
        const SizedBox(width: S.x2),
        Expanded(
            child: Text(same,
                maxLines: 2, style: F.dText.copyWith(color: DC.ink2))),
      ]);
    }
    final up = d > 0;
    final tone = better == 0 ? DC.ink3 : deltaTone(up == (better > 0));
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      DeltaTriangle(up: up, color: tone, size: S.x2),
      const SizedBox(width: S.x2),
      Expanded(
        child: Text(
            '${up ? '+' : '−'}${d.abs().toStringAsFixed(decimals)}'
            '${unit.isEmpty ? '' : ' $unit'}  $against',
            maxLines: 3,
            style: F.dText.copyWith(color: DC.ink2)),
      ),
    ]);
  }
}

/// One of the four figures under the headline.
class RecapTile extends StatelessWidget {
  final String label, value, unit;
  final Widget delta;
  final Color color;
  const RecapTile({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.delta,
    this.color = DC.ink,
  });

  @override
  Widget build(BuildContext c) => Container(
        padding: const EdgeInsets.fromLTRB(S.x4 + S.half, S.x5, S.x4, S.x5),
        decoration: dialCard(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(),
              maxLines: 2,
              style: F.dLabel.copyWith(color: DC.ink2, letterSpacing: 1.6)),
          const SizedBox(height: S.x3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: recapFigure(value, unit, color: color),
          ),
          const SizedBox(height: S.x2),
          delta,
        ]),
      );
}

/// Four tiles, two by two.
Widget recapTiles(List<Widget> tiles) => Padding(
      padding: const EdgeInsets.only(bottom: S.x4),
      child: Column(children: [
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: S.x3),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: tiles[i]),
              const SizedBox(width: S.x3),
              Expanded(
                  child: i + 1 < tiles.length
                      ? tiles[i + 1]
                      : const SizedBox()),
            ]),
          ),
        ],
      ]),
    );

/// '● 17 green' on a dark pill.
class CountChip extends StatelessWidget {
  final Color color;
  final String text;
  const CountChip(this.color, this.text, {super.key});

  @override
  Widget build(BuildContext c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
        decoration: const BoxDecoration(color: DC.weekCard, borderRadius: R.rPill),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: S.x2 + S.half,
              height: S.x2 + S.half,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: S.x2),
          Flexible(child: Text(text, style: F.dText.copyWith(color: DC.ink))),
        ]),
      );
}

/// One square per day, Monday first: the morning's recovery in its colour,
/// the figure and the date on it. A sick day is striped: grey when [sickGrey]
/// (its number left out of the counts), or over its colour. [lowest] is
/// outlined. A day with nothing stored is an empty square.
class MorningGrid extends StatelessWidget {
  final List<String> days;
  final Map<String, double> recovery;
  final Set<String> sick;
  final bool sickGrey;
  final String? lowest;
  const MorningGrid({
    super.key,
    required this.days,
    required this.recovery,
    this.sick = const {},
    this.sickGrey = true,
    this.lowest,
  });

  @override
  Widget build(BuildContext c) {
    if (days.isEmpty) return const SizedBox();
    final lead = DateTime.parse(days.first).weekday - 1;
    final cells = <String?>[for (var i = 0; i < lead; i++) null, ...days];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    return Column(children: [
      Row(children: [
        for (final n in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
          Expanded(
            child: Text(n,
                textAlign: TextAlign.center,
                style: F.dLabel.copyWith(color: DC.ink3)),
          ),
      ]),
      const SizedBox(height: S.x2),
      for (var r = 0; r < cells.length; r += 7)
        Padding(
          padding: const EdgeInsets.only(bottom: S.x1 + S.hair),
          child: Row(children: [
            for (var i = r; i < r + 7; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: S.half),
                  child: AspectRatio(
                    aspectRatio: 1.15,
                    child: cells[i] == null ? const SizedBox() : _cell(cells[i]!),
                  ),
                ),
              ),
          ]),
        ),
    ]);
  }

  Widget _cell(String d) {
    final v = recovery[d];
    final isSick = sick.contains(d);
    final grey = isSick && sickGrey;
    final fill = v == null || grey ? null : recoveryColor(v);
    final ink = fill == null
        ? DC.ink2
        : (fill == C.recRed ? DC.pure : DC.scrim);
    return Semantics(
      label: '${DateTime.parse(d).day}: '
          '${v == null ? 'no recovery' : 'recovery ${v.round()}%'}'
          '${isSick ? ', sick' : ''}',
      child: CustomPaint(
        painter: _CellPaint(
          fill: fill,
          hatch: isSick,
          empty: v == null && !isSick,
          outline: d == lowest,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(S.half),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (v != null)
                Text('${v.round()}', style: F.nSmall.copyWith(color: ink)),
              Text('${DateTime.parse(d).day}',
                  style: F.dTiny.copyWith(
                      color: v == null
                          ? DC.ink3
                          : ink.withValues(alpha: .75))),
            ]),
          ),
        ),
      ),
    );
  }
}

class _CellPaint extends CustomPainter {
  final Color? fill;
  final bool hatch, empty, outline;
  _CellPaint(
      {this.fill,
      required this.hatch,
      required this.empty,
      required this.outline});

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(box, const Radius.circular(R.md));
    if (fill != null) {
      canvas.drawRRect(rr, Paint()..color = fill!);
    } else if (!empty) {
      canvas.drawRRect(rr, Paint()..color = DC.weekCard);
    } else {
      canvas.drawRRect(rr, Paint()..color = DC.card);
    }
    if (hatch) {
      paintHatch(canvas, box,
          radius: R.md,
          step: S.x2,
          color: fill == null
              ? DC.edge
              : DC.scrim.withValues(alpha: .28));
    }
    if (outline) {
      canvas.drawRRect(
          rr.deflate(S.hair),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = S.half
            ..color = DC.pure);
    }
  }

  @override
  bool shouldRepaint(_CellPaint o) =>
      o.fill != fill || o.hatch != hatch || o.empty != empty || o.outline != outline;
}

/// A bar on its track, [frac] filled in [color]; a hatched track when
/// [hatched] (a week of sick days).
class RecapBar extends StatelessWidget {
  final double frac;
  final Color color;
  final bool hatched;
  final double height;
  const RecapBar(this.frac, this.color,
      {super.key, this.hatched = false, this.height = S.x4});

  @override
  Widget build(BuildContext c) => SizedBox(
        height: height,
        child: CustomPaint(
          size: Size.infinite,
          painter: _BarPaint(frac, color, hatched),
        ),
      );
}

class _BarPaint extends CustomPainter {
  final double frac;
  final Color color;
  final bool hatched;
  _BarPaint(this.frac, this.color, this.hatched);

  @override
  void paint(Canvas canvas, Size s) {
    final box = Offset.zero & s;
    final r = Radius.circular(s.height * .3);
    if (hatched) {
      paintHatch(canvas, box, radius: s.height * .3, step: S.x2);
      return;
    }
    canvas.drawRRect(RRect.fromRectAndRadius(box, r), Paint()..color = DC.track);
    final w = s.width * frac.clamp(0.0, 1.0);
    if (w <= 0) return;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, math.max(w, s.height * .4), s.height), r),
        Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BarPaint o) =>
      o.frac != frac || o.color != color || o.hatched != hatched;
}

// ── sessions ────────────────────────────────────────────────────────────────

/// The colours sessions are told apart by, busiest first: blue, teal,
/// orange, violet, rose; anything after is grey.
/// One hue for every session type: the strain blue, a step lighter per rank,
/// so the card reads as training and not as a rainbow.
final kSessionTones = [
  for (final a in const [1.0, .7, .5, .35]) C.dialStrain.withValues(alpha: a)
];

Color sessionTone(int i) =>
    i >= 0 && i < kSessionTones.length ? kSessionTones[i] : DC.ink3;

/// A session type that is rest rather than training: sauna, meditation,
/// breathwork and the other still activities.
bool isRecoveryType(String type) =>
    activityByName(type)?.track == Track.stillness;

/// Minutes as a clock, '7:05'.
String hoursClock(num minutes) {
  final m = minutes.round();
  return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
}

/// A stored session type as the screens name it.
String sessionName(String type, AppLocalizations? l) {
  if (type == 'rest') return 'Rest';
  if (type == 'none') return 'No recovery activity';
  if (type == 'nap') return 'Nap';
  if (type == 'other') return 'Other';
  final a = activityByName(type);
  if (a != null) return a.localizedName(l);
  final s = type.replaceAll('_', ' ');
  return s.isEmpty ? type : s[0].toUpperCase() + s.substring(1);
}

/// '2-8 Nov' for a run of days in one month, '28 Oct-3 Nov' across two.
String dayRange(String from, String to, AppLocalizations? l) {
  final a = DateTime.parse(from), b = DateTime.parse(to);
  if (from == to) return '${monthShortName(a.month, l)} ${a.day}';
  if (a.month == b.month) {
    return '${monthShortName(a.month, l)} ${a.day}-${b.day}';
  }
  return '${monthShortName(a.month, l)} ${a.day}-${monthShortName(b.month, l)} ${b.day}';
}

/// '5 Oct'.
String dayMonth(String day, AppLocalizations? l) {
  final d = DateTime.parse(day);
  return '${d.day} ${monthShortName(d.month, l)}';
}

// ── a signal over the weeks around an illness ───────────────────────────────

/// One signal across [days]: each day a dot, the 7-day average a line, the
/// typical range (the normal, ± one SD) a band and the sick days shaded.
class SignalChart extends StatefulWidget {
  final List<String> days;
  final Map<String, double> values;
  final Set<String> sick;
  final Normal? normal;
  final Color color;
  final int decimals;
  final AppLocalizations? l;
  const SignalChart({
    super.key,
    required this.days,
    required this.values,
    required this.sick,
    required this.normal,
    this.color = CMK.blue,
    this.decimals = 1,
    this.l,
  });

  @override
  State<SignalChart> createState() => _SignalChartState();
}

class _SignalChartState extends State<SignalChart> {
  int? _at;

  String _day(int i) {
    final v = widget.values[widget.days[i]];
    return '${dayMonth(widget.days[i], widget.l)}: '
        '${v == null ? '--' : v.toStringAsFixed(widget.decimals)}';
  }

  /// The day under the finger; at rest the span of the values drawn, so the
  /// line can be read without touching it.
  String _words() {
    if (_at case final i? when i < widget.days.length) return _day(i);
    final vs = [for (final d in widget.days) ?widget.values[d]];
    if (vs.isEmpty) return '--';
    return 'Between ${vs.reduce(math.min).toStringAsFixed(widget.decimals)} '
        'and ${vs.reduce(math.max).toStringAsFixed(widget.decimals)}';
  }

  @override
  Widget build(BuildContext c) {
    final days = widget.days, l = widget.l;
    final ticks = <int>[
      for (var i = 0; i < days.length; i += math.max(1, (days.length / 5).ceil()))
        i,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_words(), style: F.dTiny.copyWith(color: DC.ink2)),
      const SizedBox(height: S.x1),
      ScrubArea(
        count: days.length,
        slots: false,
        height: S.x16 * 2,
        label: 'Daily values',
        describe: _day,
        onScrub: (i) => setState(() => _at = i),
        builder: (c, at) => CustomPaint(
          size: Size.infinite,
          painter: _SignalPaint(days, widget.values, widget.sick,
              widget.normal, widget.color, widget.decimals, at),
        ),
      ),
      const SizedBox(height: S.x1),
      SizedBox(
        height: S.x4,
        child: LayoutBuilder(builder: (c, box) {
          final step = days.length < 2 ? 0.0 : box.maxWidth / (days.length - 1);
          return Stack(children: [
            for (final i in ticks)
              Positioned(
                left: (i * step - S.x5).clamp(0.0, box.maxWidth - S.x10),
                width: S.x10,
                child: Text(dayMonth(days[i], l),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: F.dTiny.copyWith(color: DC.ink3)),
              ),
          ]);
        }),
      ),
    ]);
  }
}

class _SignalPaint extends CustomPainter {
  final List<String> days;
  final Map<String, double> values;
  final Set<String> sick;
  final Normal? normal;
  final Color color;
  final int decimals;
  final int? at;
  _SignalPaint(this.days, this.values, this.sick, this.normal, this.color,
      this.decimals, this.at);

  @override
  void paint(Canvas canvas, Size s) {
    final vs = [for (final d in days) ?values[d]];
    if (vs.isEmpty || days.length < 2) return;
    var lo = vs.reduce(math.min), hi = vs.reduce(math.max);
    if (normal != null) {
      lo = math.min(lo, normal!.mean - normal!.sd);
      hi = math.max(hi, normal!.mean + normal!.sd);
    }
    if (hi - lo < 1e-6) {
      hi += 1;
      lo -= 1;
    }
    final pad = (hi - lo) * .12;
    lo -= pad;
    hi += pad;
    final step = s.width / (days.length - 1);
    double y(double v) => s.height - (v - lo) / (hi - lo) * s.height;

    // The sick days, shaded.
    final shade = Paint()..color = DC.column;
    for (var i = 0; i < days.length; i++) {
      if (!sick.contains(days[i])) continue;
      canvas.drawRect(
          Rect.fromLTWH(i * step - step / 2, 0, step, s.height), shade);
    }
    // The typical range.
    if (normal case final n?) {
      canvas.drawRect(
          Rect.fromLTRB(0, y(n.mean + n.sd), s.width, y(n.mean - n.sd)),
          Paint()..color = color.withValues(alpha: .12));
    }
    // The days.
    final dot = Paint()..color = DC.ink3.withValues(alpha: .7);
    for (var i = 0; i < days.length; i++) {
      final v = values[days[i]];
      if (v == null) continue;
      canvas.drawCircle(Offset(i * step, y(v)), S.half, dot);
    }
    // The finger's day.
    if (at case final i?) {
      canvas.drawLine(Offset(i * step, 0), Offset(i * step, s.height),
          Paint()
            ..color = DC.ink3
            ..strokeWidth = S.hair);
    }
    // The 7-day average.
    final path = Path();
    var started = false;
    Offset? last;
    for (var i = 0; i < days.length; i++) {
      final win = [
        for (var k = math.max(0, i - 6); k <= i; k++) ?values[days[k]],
      ];
      if (win.length < 3) continue;
      final m = win.reduce((a, b) => a + b) / win.length;
      final p = Offset(i * step, y(m));
      if (!started) {
        path.moveTo(p.dx, p.dy);
        started = true;
      } else {
        path.lineTo(p.dx, p.dy);
      }
      last = p;
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = S.half
          ..color = color);
    if (last != null) {
      canvas.drawCircle(last, S.x1, Paint()..color = DC.bgFoot);
      canvas.drawCircle(
          last,
          S.x1,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = S.half
            ..color = color);
    }
  }

  @override
  bool shouldRepaint(_SignalPaint o) =>
      o.days != days || o.values != values || o.sick != sick || o.at != at;
}

/// The weeks around an illness as one bar per morning in its recovery
/// colour, the sick days shaded behind.
class RecoveryBars extends StatelessWidget {
  final List<String> days;
  final Map<String, double> values;
  final Set<String> sick;
  const RecoveryBars(
      {super.key, required this.days, required this.values, required this.sick});

  @override
  Widget build(BuildContext c) => SizedBox(
        height: S.x16 * 2,
        child: CustomPaint(
          size: Size.infinite,
          painter: _RecBarsPaint(days, values, sick),
        ),
      );
}

class _RecBarsPaint extends CustomPainter {
  final List<String> days;
  final Map<String, double> values;
  final Set<String> sick;
  _RecBarsPaint(this.days, this.values, this.sick);

  @override
  void paint(Canvas canvas, Size s) {
    if (days.isEmpty) return;
    final step = s.width / days.length;
    final shade = Paint()..color = DC.column;
    for (var i = 0; i < days.length; i++) {
      if (sick.contains(days[i])) {
        canvas.drawRect(Rect.fromLTWH(i * step, 0, step, s.height), shade);
      }
    }
    for (final g in const [34.0, 67.0]) {
      final y = s.height * (1 - g / 100);
      canvas.drawLine(Offset(0, y), Offset(s.width, y),
          Paint()
            ..color = DC.grid
            ..strokeWidth = S.hair);
    }
    for (var i = 0; i < days.length; i++) {
      final v = values[days[i]];
      if (v == null) continue;
      final h = s.height * (v / 100).clamp(0.0, 1.0);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(i * step + step * .18, s.height - h, step * .64, h),
              const Radius.circular(S.hair)),
          Paint()..color = recoveryColor(v));
    }
  }

  @override
  bool shouldRepaint(_RecBarsPaint o) => o.days != days || o.values != values;
}

/// Day [d] of a run starting [from]: 1-based.
int dayOfRun(String from, String d) {
  var n = 1;
  for (var x = from; x.compareTo(d) < 0; x = shiftLabel(x, 1)) {
    n++;
  }
  return n;
}
