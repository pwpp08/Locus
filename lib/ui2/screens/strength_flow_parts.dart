// The pieces the strength workout flow is drawn from: the page bar, the
// outlined button, a library row, the dashed box, a coach mark and the black
// confirmation page. Sizes are measured off the reference screens (480 px =
// 393 pt, so 1 pt = 1.22 px).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../activity/catalogue.dart';
import '../activity/exercise_image.dart';
import '../ui2.dart';

/// The left control of a [SwBar].
enum SwLead { back, close, none }

/// The page bar: a back or close mark, the title in tracked capitals (two
/// lines when it is long) and one control at the right.
class SwBar extends StatelessWidget {
  final String title;
  final SwLead lead;
  final VoidCallback? onLead;
  final Widget? trailing;
  const SwBar(this.title,
      {super.key, this.lead = SwLead.back, this.onLead, this.trailing});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(c).top),
      child: SizedBox(
        height: S.x12,
        width: double.infinity,
        child: Stack(alignment: Alignment.center, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x16 + S.x2),
            child: Text(title.toUpperCase(),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: F.stTitle.copyWith(color: p.ink, height: 1.5)),
          ),
          if (lead != SwLead.none)
            Positioned(
              left: S.x4,
              child: Pressable(
                onTap: onLead ?? () => Navigator.of(c).maybePop(),
                semanticLabel: lead == SwLead.back ? 'Back' : 'Close',
                child: SizedBox.square(
                  dimension: S.x12,
                  child: Icon(
                      lead == SwLead.back
                          ? LucideIcons.chevronLeft
                          : LucideIcons.x,
                      size: I.xl,
                      color: p.ink),
                ),
              ),
            ),
          if (trailing != null)
            Positioned(right: S.x4, child: trailing!),
        ]),
      ),
    );
  }
}

/// A bare 48 pt control for the bar's right side (the add mark).
class SwBarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const SwBarButton(this.icon, this.label, {super.key, this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: SizedBox.square(
          dimension: S.x12,
          child: Icon(icon, size: I.xl, color: P.of(c).ink),
        ),
      );
}

/// The page's main action: a white-rimmed rounded button, 48 pt tall.
class SwButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  /// A filled white button (the dialog's confirm) instead of the rim.
  final bool filled;

  /// The rim's colour; the page ink when null.
  final Color? rim;
  const SwButton(this.label,
      {super.key, this.onTap, this.filled = false, this.rim});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final on = onTap != null;
    final ink = filled ? p.bg : p.ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: S.x12,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? p.ink : null,
          borderRadius: R.rButton,
          border: filled
              ? null
              : Border.all(
                  color: (rim ?? p.ink).withValues(alpha: on ? 1 : .22),
                  width: 1.5),
        ),
        child: Text(label.toUpperCase(),
            style: F.stCaps.copyWith(
                color: on ? ink : p.ink.withValues(alpha: .25))),
      ),
    );
  }
}

/// The bottom of a page: [child] at the page's side margin, with the room the
/// reference leaves under it.
class SwFoot extends StatelessWidget {
  final Widget child;
  final double side;
  const SwFoot({super.key, required this.child, this.side = S.x8 + S.x1});

  @override
  Widget build(BuildContext c) => Padding(
        padding: EdgeInsets.fromLTRB(
            side, S.x3, side, MediaQuery.paddingOf(c).bottom),
        child: child,
      );
}

/// A box with a dashed rim and a soft fill: the superset frame and the
/// "Add Custom Exercise" row.
class SwDashed extends StatelessWidget {
  final Widget child;
  final double radius;
  final Color? fill;
  const SwDashed(
      {super.key, required this.child, this.radius = R.md, this.fill});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return CustomPaint(
      foregroundPainter: _DashPainter(p.ink3.withValues(alpha: .75), radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.all(Radius.circular(radius))),
        child: child,
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  final Color color;
  final double radius;
  _DashPainter(this.color, this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset(.5, .5) & Size(size.width - 1, size.height - 1),
          Radius.circular(radius)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, math.min(d + 3, m.length)), paint);
        d += 5;
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) =>
      old.color != color || old.radius != radius;
}

/// The photo tile every exercise row and card wears: 72 × 57 pt.
class SwTile extends StatelessWidget {
  final ExerciseDef? def;
  final double width, height;
  const SwTile(this.def,
      {super.key, this.width = 60, this.height = 46});

  @override
  Widget build(BuildContext c) => ExerciseImage(
      def: def, width: width, height: height, radius: R.rSm);
}

/// One exercise in a list: its photo, its name and the info mark. Selected, it
/// turns white.
class SwRow extends StatelessWidget {
  final ExerciseDef? def;
  final String label;
  final bool selected;
  final VoidCallback? onTap, onInfo;
  const SwRow({
    super.key,
    required this.def,
    required this.label,
    this.selected = false,
    this.onTap,
    this.onInfo,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = selected ? p.bg : p.ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        // The picture sits inset, with room round it.
        padding: const EdgeInsets.all(S.x2),
        decoration: BoxDecoration(
          color: selected ? p.ink : p.ink.withValues(alpha: .08),
          borderRadius: R.rMd,
        ),
        child: Row(children: [
          SwTile(def),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(label,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: F.stRow.copyWith(color: ink)),
          ),
          if (onInfo != null)
            Pressable(
              onTap: onInfo,
              semanticLabel: 'About $label',
              child: SizedBox(
                width: S.x10 + S.x2,
                height: S.x10 + S.x2,
                child: Icon(LucideIcons.info,
                    size: I.md, color: selected ? p.bg : p.ink3),
              ),
            ),
        ]),
      ),
    );
  }
}

/// An exercise card's head when the lift has alternatives: a sideways swipe
/// picks which one it is today, and a row of dots under it says how many
/// there are and which is on. One choice: just [build] for it.
class SwAltSwipe extends StatefulWidget {
  /// Every choice, in order; [current] is among them.
  final List<String> options;
  final String current;
  final double height;
  final Widget Function(String key) build;
  final ValueChanged<String> onPick;

  /// False while the lift cannot change (a set of it is already logged).
  final bool enabled;
  const SwAltSwipe({
    super.key,
    required this.options,
    required this.current,
    required this.height,
    required this.build,
    required this.onPick,
    this.enabled = true,
  });

  @override
  State<SwAltSwipe> createState() => _SwAltSwipeState();
}

class _SwAltSwipeState extends State<SwAltSwipe> {
  late final _pages = PageController(
      initialPage: math.max(0, widget.options.indexOf(widget.current)));

  @override
  void didUpdateWidget(SwAltSwipe old) {
    super.didUpdateWidget(old);
    final i = widget.options.indexOf(widget.current);
    if (i >= 0 && _pages.hasClients && _pages.page?.round() != i) {
      _pages.jumpToPage(i);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final o = widget.options;
    if (o.length < 2) return widget.build(widget.current);
    final p = P.of(c);
    final on = math.max(0, o.indexOf(widget.current));
    return SizedBox(
      height: widget.height,
      child: Stack(children: [
        PageView(
          controller: _pages,
          physics: widget.enabled
              ? const PageScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          onPageChanged: (i) => widget.onPick(o[i]),
          children: [for (final k in o) widget.build(k)],
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: S.x1,
          child: IgnorePointer(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < o.length; i++)
                Container(
                  width: 5,
                  height: 5,
                  margin: const EdgeInsets.symmetric(horizontal: S.half),
                  decoration: BoxDecoration(
                      color: i == on ? p.ink : p.ink.withValues(alpha: .3),
                      shape: BoxShape.circle),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// The two short bars that say "drag me".
class SwHandle extends StatelessWidget {
  final Color? color;
  const SwHandle({super.key, this.color});

  @override
  Widget build(BuildContext c) {
    final k = color ?? P.of(c).ink3;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 2; i++) ...[
        if (i > 0) const SizedBox(height: 3),
        Container(
            width: S.x4 + 2,
            height: 2,
            decoration: BoxDecoration(color: k, borderRadius: R.rPill)),
      ],
    ]);
  }
}

/// A coach mark: the page dims to near black and one heading, a line and a
/// button sit where the thing they explain is.
class SwCoachMark extends StatelessWidget {
  final String title, body, button;
  final VoidCallback onDone;

  /// How far down the screen the heading sits, 0 to 1.
  final double at;
  const SwCoachMark({
    super.key,
    required this.title,
    required this.body,
    required this.onDone,
    this.button = 'Next',
    this.at = .6,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    // Material: the mark sits over a Stack with no Scaffold text style under
    // it, and bare Text there gets Flutter's yellow double underline.
    return Positioned.fill(
      child: Material(
        type: MaterialType.transparency,
        child: Pressable(
        onTap: onDone,
        semanticLabel: button,
        child: LayoutBuilder(builder: (_, box) {
          // The page stays visible above the text and fades to black under it;
          // a heading near the top has the whole page already dark.
          final y = box.maxHeight * at;
          final top = at < .5 ? .88 : .3;
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  DC.scrim.withValues(alpha: top),
                  DC.scrim.withValues(alpha: .95),
                  DC.scrim.withValues(alpha: .95),
                ],
                stops: [0, ((y - 70) / box.maxHeight).clamp(.05, .9), 1],
              ),
            ),
            child: Stack(children: [
              Positioned(
                left: S.x8 + S.x1 - 1,
                right: S.x10,
                top: y - S.x4,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: F.swMarkHead.copyWith(color: p.ink)),
                      const SizedBox(height: S.x3),
                      Text(body, style: F.stNote.copyWith(color: p.ink2)),
                      const SizedBox(height: S.x5),
                      Row(children: [
                        Container(
                        height: S.x10,
                        padding:
                            const EdgeInsets.symmetric(horizontal: S.x6 - S.x1),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: R.rButton,
                          border: Border.all(color: p.ink, width: 1.5),
                        ),
                        child: Text(button.toUpperCase(),
                            style: F.stCaps.copyWith(color: p.ink)),
                        ),
                      ]),
                    ]),
              ),
            ]),
          );
        }),
      ),
      ),
    );
  }
}

/// The black confirmation page: a ringed check and one word under it
/// (COMPLETE, SAVED). It closes itself after a moment.
class SwCheckPage extends StatefulWidget {
  final String label;

  /// Called when the moment is up.
  final VoidCallback onDone;
  const SwCheckPage({super.key, required this.label, required this.onDone});

  @override
  State<SwCheckPage> createState() => _SwCheckPageState();
}

class _SwCheckPageState extends State<SwCheckPage> {
  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Motion.roll).then((_) {
      if (mounted) widget.onDone();
    });
  }

  @override
  Widget build(BuildContext c) => SwCheckBody(widget.label);
}

/// The ringed check and its word, on black.
class SwCheckBody extends StatelessWidget {
  final String label;
  final bool busy;
  const SwCheckBody(this.label, {super.key, this.busy = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Material(
      color: DC.scrim,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox.square(
            dimension: 96,
            child: busy
                ? CircularProgressIndicator(
                    strokeWidth: 3, color: p.ink, value: null)
                : Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: C.optimal, width: 4),
                    ),
                    child:
                        const Icon(LucideIcons.check, size: I.xl, color: C.optimal),
                  ),
          ),
          const SizedBox(height: S.x6),
          Text(label.toUpperCase(),
              style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.6)),
        ]),
      ),
    );
  }
}

/// A number field in a dark box, as the set tables use: bold digits, a white
/// rim while it has focus.
class SwInput extends StatefulWidget {
  final String text, hint, semantic;
  final TextInputType keyboard;
  final ValueChanged<String> onChanged;
  final double height;
  final bool enabled;
  const SwInput({
    super.key,
    required this.text,
    required this.semantic,
    required this.onChanged,
    this.hint = '0',
    this.keyboard = TextInputType.number,
    this.height = S.x10 + S.x1,
    this.enabled = true,
  });

  @override
  State<SwInput> createState() => _SwInputState();
}

class _SwInputState extends State<SwInput> {
  final _focus = FocusNode();
  late final _ctrl = TextEditingController(text: widget.text);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(SwInput old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && old.text != widget.text && _ctrl.text != widget.text) {
      _ctrl.text = widget.text;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      height: widget.height,
      padding: const EdgeInsets.symmetric(horizontal: S.x3),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: p.bg.withValues(alpha: .7),
        borderRadius: R.rSm,
        border: Border.all(
            color: _focus.hasFocus ? p.ink : const Color(0x00000000)),
      ),
      child: Stack(alignment: Alignment.centerLeft, children: [
        // The empty value reads as a bright 0, like a typed one.
        ListenableBuilder(
          listenable: _ctrl,
          builder: (_, _) => _ctrl.text.isEmpty
              ? Text(widget.hint, style: F.swField.copyWith(color: p.ink))
              : const SizedBox.shrink(),
        ),
        AppField(
          bare: true,
          controller: _ctrl,
          focusNode: _focus,
          enabled: widget.enabled,
          semanticLabel: widget.semantic,
          keyboardType: widget.keyboard,
          textStyle: F.swField,
          onChanged: widget.onChanged,
        ),
      ]),
    );
  }
}
