// THE LIVE STRENGTH SESSION'S PIECES, drawn from the reference screens (480 px
// = 393 pt, so 1 pt = 1.22 px): the phase ring and its timer, the heart rate
// with its zone strip, the current / next exercise card, the warm-up and
// cool-down note, the numeric keypad, the "How was your workout?" popup and
// the saving screen. The session itself (its phases, sets and persistence)
// lives in live_strength.dart; nothing here reads a store.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../screens/strength_flow_parts.dart' show SwCheckBody, SwTile;
import 'live.dart' show ZoneKnobBar, zoneOf;
import '../ui2.dart';
import 'catalogue.dart';

/// Where the session is: the first minutes before a set, a set being lifted,
/// the rest between sets, and the cool-down after the last.
enum StrengthPhase { warmup, active, rest, cooldown }

// ══════════════════ THE RING ══════════════════

class _Look {
  final String label;
  final List<Color> sweep;
  final Color time, name;
  final double turn;
  const _Look(this.label, this.sweep, this.time, this.name,
      [this.turn = -math.pi / 2]);
}

_Look _lookOf(StrengthPhase ph, P p) => switch (ph) {
      StrengthPhase.warmup => const _Look('Warmup',
          [C.ringWarmA, C.ringWarmB, C.ringWarmC, C.ringWarmB, C.ringWarmA],
          C.ringWarmC, C.ringWarmC),
      // The time is the teal of the ring, a graphic; the word is not.
      StrengthPhase.active => _Look('Active',
          const [C.ringActiveDeep, C.ringActiveCyan, C.optimal, C.ringActiveCyan, C.ringActiveDeep],
          C.optimal, p.ink2, -3 * math.pi / 4),
      StrengthPhase.rest => _Look('Rest',
          const [C.ringRestDark, C.ringRestLight, C.ringRestDark, C.ringRestLight, C.ringRestDark],
          p.ink, p.ink),
      StrengthPhase.cooldown => _Look('Cooldown',
          const [C.ringCoolA, C.ringCoolB, C.ringCoolC, C.ringCoolB, C.ringCoolA],
          C.ringCoolB, C.ringCoolB),
    };

/// The big ring: a gradient rim with a soft glow, a dark disc, the phase's
/// name and its clock. Re-themed by phase; it does not animate.
class SwPhaseRing extends StatelessWidget {
  final StrengthPhase phase;

  /// "01:29".
  final String time;
  final double size;
  const SwPhaseRing(
      {super.key, required this.phase, required this.time, this.size = 244});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final look = _lookOf(phase, p);
    return Semantics(
      label: '${look.label}, $time',
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _RingPainter(look.sweep, p.bg, look.turn),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(look.label.toUpperCase(),
                    style: F.swRingName.copyWith(color: look.name)),
                const SizedBox(height: S.x3),
                Text(time, style: F.swRing.copyWith(color: look.time)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final List<Color> colors;
  final Color ground;

  /// Where the sweep starts, in radians from 3 o'clock.
  final double turn;
  _RingPainter(this.colors, this.ground, this.turn);

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 244;
    final mid = size.center(Offset.zero);
    final r = size.width / 2;
    final shader = SweepGradient(
      colors: colors,
      transform: GradientRotation(turn),
    ).createShader(Offset.zero & size);
    Paint ring(double w, double alpha, [double blur = 0]) => Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * k
      ..color = Color.fromRGBO(0, 0, 0, alpha)
      ..maskFilter = blur == 0 ? null : MaskFilter.blur(BlurStyle.normal, blur * k);
    // The glow, the inner halo, the rim.
    canvas.drawCircle(mid, r - 5 * k, ring(9, .5, 5));
    canvas.drawCircle(mid, r - 14 * k, ring(18, .22));
    canvas.drawCircle(mid, r - 4.5 * k, ring(5.5, 1));
    canvas.drawCircle(
        mid,
        r - 20 * k,
        Paint()
          ..color = C.char.withValues(alpha: .14)
          ..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.colors != colors || old.ground != ground || old.turn != turn;
}

// ══════════════════ HEART RATE + ZONES ══════════════════

/// HEART RATE, the live figure (or "--" with no reading) and the zone strip:
/// zones 0 to 5 as six segments, the current one lit and a white dot where the
/// beat sits in it, the zone names under.
class SwHeart extends StatelessWidget {
  final int? hr;

  /// The five lower edges, in bpm, of the user's own zones 1 to 5.
  final List<num>? lowerBpm;
  final num? maxHr;

  /// The zone the app already worked out, for when the edges are not known.
  final int? zone;
  const SwHeart({super.key, this.hr, this.lowerBpm, this.maxHr, this.zone});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final z = hr == null ? null : (zoneOf(hr, lowerBpm) ?? zone);
    final at = hr == null ? null : ZoneKnobBar.spot(hr, lowerBpm, maxHr);
    const bar = 5.0, dot = 11.0;
    Color tint(int i) => i == 0 ? p.ink : ZoneKnobBar.colorOf(p, i);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('HEART RATE', style: F.stCaption.copyWith(color: p.ink3)),
      const SizedBox(height: S.x1 + S.half),
      Text(hr == null ? '--' : '$hr',
          style: F.stFigure.copyWith(color: p.ink)),
      const SizedBox(height: S.x3 + S.half),
      LayoutBuilder(builder: (_, box) {
        final w = box.maxWidth;
        return SizedBox(
          height: dot,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              child: Center(
                child: SizedBox(
                  height: bar,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (var i = 0; i < 6; i++) ...[
                      if (i > 0) const SizedBox(width: 1),
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: i == z
                                ? tint(i)
                                : tint(i).withValues(alpha: z == null ? .3 : .22),
                            borderRadius: BorderRadius.horizontal(
                              left: Radius.circular(i == 0 ? bar / 2 : 0),
                              right: Radius.circular(i == 5 ? bar / 2 : 0),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
            if (z != null)
              Positioned(
                left: ((at ?? (z + .5) / 6) * w - dot / 2).clamp(0.0, w - dot),
                top: 0,
                child: Container(
                  width: dot,
                  height: dot,
                  decoration:
                      const BoxDecoration(color: C.white, shape: BoxShape.circle),
                ),
              ),
          ]),
        );
      }),
      const SizedBox(height: S.half),
      Row(children: [
        for (var i = 0; i < 6; i++)
          Expanded(
            child: Text('Zone $i',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: F.swZone.copyWith(
                    color: i == z ? p.ink : p.ink3.withValues(alpha: .45))),
          ),
      ]),
    ]);
  }
}

// ══════════════════ THE EXERCISE CARD ══════════════════

/// The exercise in hand (or, on a rest, the next one): its photo, its name and
/// the info mark, with SET, REPS and the load under.
class SwSetCard extends StatelessWidget {
  final ExerciseDef? def;
  final String name;

  /// "NEXT" while resting.
  final String? tag;

  /// "1/2", "10", "40": the figures, with the unit of the last.
  final String set, reps, load, unit;
  final VoidCallback? onInfo;
  const SwSetCard({
    super.key,
    required this.def,
    required this.name,
    this.tag,
    required this.set,
    required this.reps,
    required this.load,
    required this.unit,
    this.onInfo,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget fig(Widget v, String label, int flex, double lead) => Expanded(
          flex: flex,
          child: Padding(
            padding: EdgeInsets.only(left: lead),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
            v,
            const SizedBox(height: S.x1),
            Text(label.toUpperCase(),
                style: F.stTag.copyWith(color: p.ink3, letterSpacing: .8)),
          ]),
          ),
        );
    Widget num_(String v) => Text(v, style: F.swSetFig.copyWith(color: p.ink));
    final parts = set.split('/');
    return ClipRRect(
      borderRadius: R.rMd,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          color: p.ink.withValues(alpha: .1),
          child: Row(children: [
            Padding(
              padding: const EdgeInsets.all(S.x2),
              child: SwTile(def),
            ),
            const SizedBox(width: S.x3 + 1),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (tag != null)
                      Text(tag!.toUpperCase(),
                          style: F.stTag.copyWith(color: p.ink2, letterSpacing: 1)),
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: F.stRow.copyWith(color: p.ink)),
                  ]),
            ),
            if (onInfo != null)
              Pressable(
                onTap: onInfo,
                semanticLabel: 'About $name',
                child: SizedBox(
                  width: S.x12,
                  height: S.x12,
                  child: Icon(LucideIcons.info, size: I.lg, color: p.ink3),
                ),
              ),
          ]),
        ),
        Container(
          color: p.ink.withValues(alpha: .05),
          padding: const EdgeInsets.symmetric(vertical: S.x3 + S.half),
          child: IntrinsicHeight(
            child: Row(children: [
              fig(
                  Text.rich(TextSpan(children: [
                    TextSpan(
                        text: parts.first,
                        style: F.swSetFig.copyWith(color: p.ink)),
                    if (parts.length > 1)
                      TextSpan(
                          text: '/${parts.last}',
                          style: F.swSetFig.copyWith(color: p.ink3)),
                  ])),
                  'Set',
                  17,
                  S.x6),
              VerticalDivider(width: 1, thickness: 1, color: p.line),
              fig(num_(reps), 'Reps', 14, S.x3 - 2),
              VerticalDivider(width: 1, thickness: 1, color: p.line),
              fig(num_(load), unit, 13, S.x3 - 2),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// WARMUP PERIOD / COOLDOWN PERIOD: our mark in a ring, a title and the line.
class SwPeriodNote extends StatelessWidget {
  final String title, body;
  const SwPeriodNote({super.key, required this.title, required this.body});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x2, 0, S.x4, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              shape: BoxShape.circle, border: Border.all(color: p.ink2)),
          child: LocusMark(size: 13, tint: LocusTint.ink),
        ),
        const SizedBox(width: S.x3),
        Text(title.toUpperCase(), style: F.stCaps.copyWith(color: p.ink)),
      ]),
      const SizedBox(height: S.x3),
      Padding(
        padding: const EdgeInsets.only(left: S.x1),
        child: Text(body, style: F.stBody.copyWith(color: p.ink3)),
      ),
    ]),
    );
  }
}

// ══════════════════ THE HEADER'S MARKS ══════════════════

/// The header's two marks, as the reference draws them: three small rings,
/// and a plus in a bolder line than the icon set's.
class SwMark extends StatelessWidget {
  final int kind;
  const SwMark.rings({super.key}) : kind = 0;
  const SwMark.plus({super.key}) : kind = 1;

  /// A filled triangle: a set's play mark.
  const SwMark.play({super.key}) : kind = 2;

  @override
  Widget build(BuildContext c) => CustomPaint(
        size: switch (kind) {
          0 => const Size(26, 8),
          1 => const Size(21, 21),
          _ => const Size(11, 13),
        },
        painter: _MarkPainter(kind, kind == 2 ? P.of(c).ink3 : P.of(c).ink),
      );
}

class _MarkPainter extends CustomPainter {
  final int kind;
  final Color color;
  _MarkPainter(this.kind, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = kind == 0 ? 1.3 : 2.4
      ..strokeCap = StrokeCap.butt
      ..isAntiAlias = true;
    if (kind == 2) {
      canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(size.width, size.height / 2)
            ..lineTo(0, size.height)
            ..close(),
          paint..style = PaintingStyle.fill);
    } else if (kind == 0) {
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(Offset(3.6 + i * 9.4, size.height / 2), 2.9, paint);
      }
    } else {
      final m = size.center(Offset.zero);
      canvas.drawLine(Offset(0, m.dy), Offset(size.width, m.dy), paint);
      canvas.drawLine(Offset(m.dx, 0), Offset(m.dx, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.kind != kind || old.color != color;
}

// ══════════════════ THE HEADER'S TABS ══════════════════

/// LIVE SESSION and EXERCISES: small spaced capitals, the open one underlined.
class SwTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onTap;
  const SwTabs(
      {super.key,
      required this.labels,
      required this.index,
      required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < labels.length; i++) ...[
        if (i > 0) const SizedBox(width: S.x6 + S.x1),
        Pressable(
          onTap: () => onTap(i),
          semanticLabel: labels[i],
          child: Container(
            height: S.x10 - S.x1,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(
                      color: i == index ? p.ink : Colors.transparent,
                      width: 2)),
            ),
            child: Text(labels[i].toUpperCase(),
                style: F.stTab.copyWith(color: i == index ? p.ink : p.ink2)),
          ),
        ),
      ],
    ]),
    );
  }
}

// ══════════════════ THE KEYPAD ══════════════════

/// A numeric keypad for the rep and load boxes: 1 to 9, a point, 0 and a
/// back key, with the previous / next field and Done above it. Keys are
/// reported as '0'..'9', '.' and '<' (delete).
class SwKeypad extends StatelessWidget {
  final ValueChanged<String> onKey;
  final VoidCallback onDone, onPrev, onNext;
  final bool decimal;
  const SwKeypad({
    super.key,
    required this.onKey,
    required this.onDone,
    required this.onPrev,
    required this.onNext,
    this.decimal = true,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget pill(Widget child, VoidCallback f, String label) => Pressable(
          onTap: f,
          semanticLabel: label,
          child: Container(
            height: S.x10,
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: p.card2, borderRadius: R.rPill),
            child: child,
          ),
        );
    Widget key(String k, {Widget? child}) => Expanded(
          child: Pressable(
            onTap: () => onKey(k),
            semanticLabel: k == '<' ? 'Delete' : k,
            child: Container(
              height: S.x12,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: p.ink.withValues(alpha: .13), borderRadius: R.rSm),
              child: child ?? Text(k, style: F.swKey.copyWith(color: p.ink)),
            ),
          ),
        );
    Widget row(List<Widget> keys) => Padding(
          padding: const EdgeInsets.only(top: S.x1 + 1),
          child: Row(children: [
            for (var i = 0; i < keys.length; i++) ...[
              if (i > 0) const SizedBox(width: S.x1 + 1),
              keys[i],
            ],
          ]),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x2),
        child: Row(children: [
          Container(
            height: S.x10,
            decoration: BoxDecoration(color: p.card2, borderRadius: R.rPill),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Pressable(
                onTap: onPrev,
                semanticLabel: 'Previous field',
                child: SizedBox(
                    width: S.x12,
                    height: S.x10,
                    child: Icon(LucideIcons.chevronUp, size: I.md, color: p.ink)),
              ),
              Pressable(
                onTap: onNext,
                semanticLabel: 'Next field',
                child: SizedBox(
                    width: S.x12,
                    height: S.x10,
                    child:
                        Icon(LucideIcons.chevronDown, size: I.md, color: p.ink)),
              ),
            ]),
          ),
          const Spacer(),
          pill(Text('Done', style: F.stCaps.copyWith(color: p.ink)), onDone,
              'Done'),
        ]),
      ),
      Container(
        padding: EdgeInsets.fromLTRB(
            S.x1 + 1, S.x5, S.x1 + 1, MediaQuery.paddingOf(c).bottom + S.x10),
        decoration: BoxDecoration(
          color: p.ink.withValues(alpha: .07),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(R.xxl)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          row([key('1'), key('2'), key('3')]),
          row([key('4'), key('5'), key('6')]),
          row([key('7'), key('8'), key('9')]),
          row([
            if (decimal) key('.') else const Expanded(child: SizedBox()),
            key('0'),
            key('<',
                child: Icon(LucideIcons.delete, size: I.md, color: p.ink)),
          ]),
        ]),
      ),
    ]);
  }
}

// ══════════════════ HOW WAS YOUR WORKOUT? ══════════════════

/// The Borg exertion words, folded onto the popup's 1 to 20 slider: 6 and
/// under is none, 7 extremely light, 9 very light, 11 light, 13 somewhat hard,
/// 15 hard, 17 very hard, 19 extremely hard, 20 maximal.
String strengthRpeWord(int v) {
  if (v <= 6) return 'No exertion';
  return switch (v) {
    7 => 'Extremely light',
    8 => 'Somewhat easy',
    9 || 10 => 'Very light',
    11 || 12 => 'Light',
    13 || 14 => 'Somewhat hard',
    15 || 16 => 'Hard',
    17 || 18 => 'Very hard',
    19 => 'Extremely hard',
    _ => 'Maximal exertion',
  };
}

/// What the popup returns: the exertion (null when left unrated) and whether
/// the sets typed this session go back into the routine.
typedef StrengthEnd = ({int? rpe, bool saveRoutine});

/// Asks "How was your workout?" in the one popup style. Null: cancelled.
Future<StrengthEnd?> askStrengthEnd(BuildContext c,
        {required bool canSaveRoutine}) =>
    showCardDialog<StrengthEnd>(c,
        builder: (_) => SwRpeDialog(canSaveRoutine: canSaveRoutine));

class SwRpeDialog extends StatefulWidget {
  final bool canSaveRoutine;
  const SwRpeDialog({super.key, required this.canSaveRoutine});

  @override
  State<SwRpeDialog> createState() => _SwRpeDialogState();
}

class _SwRpeDialogState extends State<SwRpeDialog> {
  int _rpe = 0;
  bool _save = true;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return CardDialog(
      title: 'How was your workout?',
      body: 'Estimate your rate of perceived exertion (RPE) for this workout '
          'on a scale of 1-20. This will not affect your Strain score.',
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: S.x2),
        Row(children: [
          Text('RPE:  ${_rpe == 0 ? '--' : _rpe}',
              style: PC.body.copyWith(color: p.ink)),
          const Spacer(),
          if (_rpe > 0)
            Text(strengthRpeWord(_rpe),
                style: PC.body.copyWith(color: SH.soft)),
        ]),
        const SizedBox(height: S.x4),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 3,
            activeTrackColor: C.optimal,
            inactiveTrackColor: p.ink.withValues(alpha: .22),
            thumbColor: p.ink,
            overlayShape: SliderComponentShape.noOverlay,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 16),
            tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 0),
            trackShape: const RoundedRectSliderTrackShape(),
          ),
          child: Slider(
            value: _rpe.toDouble(),
            min: 0,
            max: 20,
            divisions: 20,
            semanticFormatterCallback: (v) =>
                v == 0 ? 'Not rated' : 'RPE ${v.round()}',
            onChanged: (v) => setState(() => _rpe = v.round()),
          ),
        ),
        if (widget.canSaveRoutine)
          Padding(
            padding: const EdgeInsets.only(top: S.x6),
            child: Pressable(
              onTap: () => setState(() => _save = !_save),
              semanticLabel: 'Save changes to routine',
              child: Row(children: [
                Container(
                  width: S.x6 + S.x1,
                  height: S.x6 + S.x1,
                  decoration: BoxDecoration(
                      color: _save ? p.ink : p.ink.withValues(alpha: .15),
                      borderRadius: R.rSm),
                  child: _save
                      ? Icon(LucideIcons.check, size: I.md, color: p.bg)
                      : null,
                ),
                const SizedBox(width: S.x5),
                Expanded(
                  child: Text('SAVE CHANGES TO ROUTINE',
                      style: PC.tag.copyWith(color: p.ink)),
                ),
              ]),
            ),
          ),
      ]),
      actions: [
        CardButton('End workout',
            onTap: () => Navigator.of(c).pop<StrengthEnd>((
                  rpe: _rpe == 0 ? null : _rpe,
                  saveRoutine: widget.canSaveRoutine && _save,
                ))),
        CardButton('Cancel',
            outline: true, onTap: () => Navigator.of(c).pop<StrengthEnd>()),
      ],
    );
  }
}

// ══════════════════ SAVING ══════════════════

/// The black page while the session is written: a ring turning round our mark
/// and SAVING... under it; once [saved] it is the ringed check and SAVED.
class SwSavingPage extends StatelessWidget {
  final ValueListenable<bool> saved;
  const SwSavingPage({super.key, required this.saved});

  @override
  Widget build(BuildContext c) => PopScope(
        canPop: false,
        child: Material(
          color: DC.scrim,
          child: ValueListenableBuilder<bool>(
            valueListenable: saved,
            builder: (_, done, _) =>
                done ? const SwCheckBody('Saved') : const _SavingBody(),
          ),
        ),
      );
}

class _SavingBody extends StatelessWidget {
  const _SavingBody();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox.square(
          dimension: 100,
          child: Stack(alignment: Alignment.center, children: [
            Positioned.fill(
              child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: p.ink.withValues(alpha: .3),
                  value: 1),
            ),
            Positioned.fill(
              child: CircularProgressIndicator(
                  strokeWidth: 2.5, color: p.ink, value: null),
            ),
            const LocusMark(size: 52, tint: LocusTint.ink),
          ]),
        ),
        const SizedBox(height: S.x6),
        Text('SAVING...',
            style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.6)),
      ]),
    );
  }
}
