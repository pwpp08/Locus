// The new setup's parts, laid out on the recorded reference: a top bar (back,
// the three step dashes, a corner word), the page, and its foot: a blue disc
// beside NEXT, or a white pill for a page's one action.

import 'package:flutter/material.dart';

import '../ui2.dart';

/// One setup page.
class FlowPage extends StatelessWidget {
  final VoidCallback? onBack;

  /// 1–3 lights that many of the three dashes; null draws none.
  final int? step;

  /// The top bar's right end: [FlowHelp], or a word such as "Later".
  final Widget? corner;

  /// The account pages sit low on the page, over the keyboard's room; the
  /// device pages start under the bar.
  final bool low;
  final Widget? picture;
  final String title;
  final String? body;
  final List<Widget> content;
  final Widget? foot;
  final double margin;

  const FlowPage({
    super.key,
    required this.title,
    this.onBack,
    this.step,
    this.corner,
    this.low = false,
    this.picture,
    this.body,
    this.content = const [],
    this.foot,
    this.margin = OV.margin,
  });

  @override
  Widget build(BuildContext c) {
    final typing = MediaQuery.viewInsetsOf(c).bottom > 0;
    final head = <Widget>[
      if (picture != null && !typing) ...[
        Align(alignment: Alignment.centerLeft, child: picture!),
        const SizedBox(height: S.x6),
      ],
      Semantics(header: true, child: Text(title, style: OV.title)),
      if (body != null) ...[
        const SizedBox(height: S.x2),
        Text(body!, style: OV.body),
      ],
    ];
    return Scaffold(
      backgroundColor: OV.foot,
      resizeToAvoidBottomInset: true,
      body: DecoratedBox(
        decoration: OV.ground,
        child: SafeArea(
          child: Column(children: [
            FlowBar(onBack: onBack, step: step, corner: corner),
            Expanded(
              child: LayoutBuilder(
                builder: (c, box) => SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: margin),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment:
                          low ? MainAxisAlignment.end : MainAxisAlignment.start,
                      children: [
                        SizedBox(height: low ? S.x4 : S.x8 + S.x1),
                        ...head,
                        ...content,
                        const SizedBox(height: S.x6),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (foot != null)
              Padding(
                padding: EdgeInsets.fromLTRB(margin, S.x2, margin, S.x5),
                child: foot,
              ),
          ]),
        ),
      ),
    );
  }
}

/// Back, the step dashes in the middle, a corner word or button.
class FlowBar extends StatelessWidget {
  final VoidCallback? onBack;
  final int? step;
  final Widget? corner;
  const FlowBar({super.key, this.onBack, this.step, this.corner});

  @override
  Widget build(BuildContext c) => SizedBox(
        height: S.x12 + S.x2,
        width: double.infinity,
        child: Stack(alignment: Alignment.center, children: [
          if (step != null) FlowDashes(step!),
          if (onBack != null)
            Positioned(
              left: S.x2,
              child: Pressable(
                onTap: onBack,
                semanticLabel: 'Back',
                child: const SizedBox.square(
                  dimension: S.tap,
                  child: Icon(LucideIcons.chevronLeft,
                      size: I.lg + S.half, color: C.white),
                ),
              ),
            ),
          if (corner != null)
            Positioned(right: OV.margin - S.x1, child: corner!),
        ]),
      );
}

/// Three short dashes, lit up to [step].
class FlowDashes extends StatelessWidget {
  final int step;
  const FlowDashes(this.step, {super.key});

  @override
  Widget build(BuildContext c) => Semantics(
        label: 'Step $step of 3',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 1; i <= 3; i++) ...[
            if (i > 1) const SizedBox(width: S.x1 + S.half),
            AnimatedContainer(
              duration: motion(c, Motion.slow),
              width: S.x12,
              height: S.half + S.hair,
              decoration: BoxDecoration(
                  color: i <= step ? C.white : OV.dashOff,
                  borderRadius: R.rPill),
            ),
          ],
        ]),
      );
}

/// The corner's word: "Later", "Skip".
class FlowCorner extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const FlowCorner(this.label, {super.key, this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: SizedBox(
          height: S.tap,
          child: Center(child: Text(label, style: OV.corner)),
        ),
      );
}

/// The ringed "?" in the corner of the account pages.
class FlowHelp extends StatelessWidget {
  final VoidCallback? onTap;
  const FlowHelp({super.key, this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: 'Help',
        child: SizedBox.square(
          dimension: S.tap,
          child: Center(
            child: Container(
              width: S.x8 - S.x1,
              height: S.x8 - S.x1,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: C.white, width: S.hair + .5),
              ),
              child: Text('?', style: OV.row.copyWith(height: 1)),
            ),
          ),
        ),
      );
}

/// The account pages' foot: SKIP at the left, the step's word and the blue
/// disc at the right. The disc spins in place while [busy].
class FlowArrowFoot extends StatelessWidget {
  final String label;
  final VoidCallback? onNext;
  final VoidCallback? onSkip;

  /// The word goes white once the page can go on.
  final bool ready;
  final bool busy;

  const FlowArrowFoot({
    super.key,
    this.label = 'Next',
    this.onNext,
    this.onSkip,
    this.ready = false,
    this.busy = false,
  });

  @override
  Widget build(BuildContext c) => Row(children: [
        if (onSkip != null)
          Pressable(
            onTap: onSkip,
            semanticLabel: 'Skip',
            child: SizedBox(
              height: S.tap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x2),
                child: Center(
                  child: Text('SKIP',
                      style: OV.caps.copyWith(color: OV.faint)),
                ),
              ),
            ),
          ),
        const Spacer(),
        AnimatedDefaultTextStyle(
          duration: motion(c, Motion.fast),
          style: OV.caps.copyWith(color: ready ? C.white : OV.quiet),
          child: Text(label.toUpperCase()),
        ),
        const SizedBox(width: S.x4),
        Pressable(
          onTap: busy ? null : onNext,
          semanticLabel: label,
          child: Container(
            width: OV.disc,
            height: OV.disc,
            alignment: Alignment.center,
            decoration:
                const BoxDecoration(shape: BoxShape.circle, color: OV.blue),
            child: AnimatedSwitcher(
              duration: motion(c, OV.fade),
              child: busy
                  ? const SizedBox.square(
                      key: ValueKey('busy'),
                      dimension: I.lg,
                      child: CircularProgressIndicator(
                          strokeWidth: S.half, color: C.white))
                  : const Icon(LucideIcons.arrowRight,
                      key: ValueKey('go'), size: I.lg + S.x1, color: C.white),
            ),
          ),
        ),
      ]);
}

/// A page's one action: a white pill with dark tracked capitals; grey while
/// it cannot be pressed; [outline] for a second way on.
class FlowPill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool outline;
  final bool busy;

  const FlowPill(this.label,
      {super.key, this.onTap, this.outline = false, this.busy = false});

  @override
  Widget build(BuildContext c) {
    final off = onTap == null && !outline;
    final ground = outline ? null : (off ? OV.pillOff : C.white);
    final ink = outline ? C.white : (off ? OV.pillOffInk : OV.pill.color!);
    return Pressable(
      onTap: busy ? null : onTap,
      semanticLabel: label,
      child: AnimatedContainer(
        duration: motion(c, OV.fade),
        height: OV.pillH,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ground,
          borderRadius: R.rButton,
          border: outline ? Border.all(color: OV.faint, width: S.hair) : null,
        ),
        child: busy
            ? SizedBox.square(
                dimension: I.md,
                child: CircularProgressIndicator(strokeWidth: S.half, color: ink))
            : Text(label.toUpperCase(), style: OV.pill.copyWith(color: ink)),
      ),
    );
  }
}

/// The quiet word under a pill ("OTHER").
class FlowLink extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool caps;
  const FlowLink(this.label, {super.key, this.onTap, this.caps = true});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: SizedBox(
          height: S.tap,
          child: Center(
            child: Text(caps ? label.toUpperCase() : label,
                style: caps
                    ? OV.caps.copyWith(color: OV.sub, fontWeight: FontWeight.w600)
                    : OV.small.copyWith(color: OV.faint)),
          ),
        ),
      );
}

/// A field's name in tracked capitals over it.
class FlowLabel extends StatelessWidget {
  final String text;
  const FlowLabel(this.text, {super.key});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.only(top: S.x5, bottom: S.x2 + S.half),
        child: Text(text.toUpperCase(), style: OV.label),
      );
}

/// A typed field: the dark well, a light rim while typing, an eye for a
/// password or an × to clear.
class FlowField extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool password;
  final bool clear;
  final TextInputType? keyboard;
  final Iterable<String>? autofill;
  final ValueChanged<String>? onSubmit;
  final FocusNode? focus;

  const FlowField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.password = false,
    this.clear = false,
    this.keyboard,
    this.autofill,
    this.onSubmit,
    this.focus,
  });

  @override
  State<FlowField> createState() => _FlowFieldState();
}

class _FlowFieldState extends State<FlowField> {
  late final FocusNode _focus = widget.focus ?? FocusNode();
  bool _hidden = true;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_redraw);
    widget.controller.addListener(_redraw);
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_redraw);
    widget.controller.removeListener(_redraw);
    if (widget.focus == null) _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final on = _focus.hasFocus;
    Widget? tail;
    if (widget.password) {
      tail = Pressable(
        onTap: () => setState(() => _hidden = !_hidden),
        semanticLabel: _hidden ? 'Show password' : 'Hide password',
        child: SizedBox.square(
          dimension: S.tap,
          child: Icon(_hidden ? LucideIcons.eye : LucideIcons.glasses,
              size: I.md, color: C.white),
        ),
      );
    } else if (widget.clear && widget.controller.text.isNotEmpty) {
      tail = Pressable(
        onTap: widget.controller.clear,
        semanticLabel: 'Clear',
        child: const SizedBox.square(
          dimension: S.tap,
          child: Icon(LucideIcons.x, size: I.md, color: OV.sub),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FlowLabel(widget.label),
      AnimatedContainer(
        duration: motion(c, Motion.fast),
        height: OV.fieldH,
        padding: const EdgeInsets.only(left: S.x4, right: S.x1),
        decoration: BoxDecoration(
          color: OV.field,
          borderRadius: OV.r,
          border: Border.all(
              color: on ? OV.fieldFocus : OV.fieldEdge,
              width: on ? S.half : S.hair),
        ),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              obscureText: widget.password && _hidden,
              obscuringCharacter: '•',
              keyboardType: widget.keyboard,
              autofillHints: widget.autofill,
              autocorrect: false,
              enableSuggestions: !widget.password,
              onSubmitted: widget.onSubmit,
              style: OV.input,
              cursorColor: C.white,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: widget.hint?.toUpperCase(),
                hintStyle: OV.hint,
              ),
            ),
          ),
          ?tail,
        ]),
      ),
    ]);
  }
}

/// One password rule: a ring, or a filled tick once it holds.
class FlowRule extends StatelessWidget {
  final String text;
  final bool met;
  const FlowRule(this.text, {super.key, required this.met});

  @override
  Widget build(BuildContext c) => Semantics(
        label: '$text${met ? ', done' : ''}',
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x1 + S.half),
            child: Row(children: [
              AnimatedSwitcher(
                duration: motion(c, OV.fade),
                transitionBuilder: (w, a) =>
                    ScaleTransition(scale: a, child: w),
                child: met
                    ? Container(
                        key: const ValueKey(1),
                        width: I.sm + S.half,
                        height: I.sm + S.half,
                        decoration: const BoxDecoration(
                            shape: BoxShape.circle, color: C.optimal),
                        child: const Icon(LucideIcons.check,
                            size: I.sm - S.half, color: OV.foot),
                      )
                    : Container(
                        key: const ValueKey(0),
                        width: I.sm + S.half,
                        height: I.sm + S.half,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: OV.faint, width: S.hair + .5),
                        ),
                      ),
              ),
              const SizedBox(width: S.x3),
              AnimatedDefaultTextStyle(
                duration: motion(c, OV.fade),
                style: OV.small.copyWith(
                    color: met ? C.white : OV.faint,
                    fontWeight: met ? FontWeight.w500 : FontWeight.w400),
                child: Text(text),
              ),
            ]),
          ),
        ),
      );
}

/// The box a note sits in: a hairline rim, no fill.
class FlowNote extends StatelessWidget {
  final Widget child;
  const FlowNote({super.key, required this.child});

  @override
  Widget build(BuildContext c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
        decoration: BoxDecoration(
          borderRadius: OV.rCard,
          border: Border.all(color: OV.line, width: S.hair),
        ),
        child: child,
      );
}

/// A bar that runs while something works: green dashes sliding along a
/// dark track (the bars may keep the mint).
class FlowRunBar extends StatefulWidget {
  /// 0–1 when the amount is known; null slides.
  final double? value;
  const FlowRunBar({super.key, this.value});

  @override
  State<FlowRunBar> createState() => _FlowRunBarState();
}

class _FlowRunBarState extends State<FlowRunBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _a =
      AnimationController(vsync: this, duration: OV.lap);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Laps by restarting on each finish, and only while motion is on, so
    // the reduced-motion gate can still stop it.
    if (Motion.enabled(context) && widget.value == null) {
      _a
        ..removeStatusListener(_lap)
        ..addStatusListener(_lap)
        ..forward(from: 0);
    } else {
      _a.removeStatusListener(_lap);
      _a.stop();
      _a.value = .3;
    }
  }

  void _lap(AnimationStatus s) {
    if (s == AnimationStatus.completed && mounted) _a.forward(from: 0);
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => SizedBox(
        height: S.x1,
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, _) => CustomPaint(
            painter: _RunPainter(widget.value, _a.value),
            size: Size.infinite,
          ),
        ),
      );
}

class _RunPainter extends CustomPainter {
  final double? value;
  final double t;
  _RunPainter(this.value, this.t);

  @override
  void paint(Canvas canvas, Size s) {
    final h = s.height;
    final r = Radius.circular(h / 2);
    final track = Paint()..color = OV.line;
    final lit = Paint()..color = C.optimal;
    canvas.drawRRect(RRect.fromLTRBR(0, 0, s.width, h, r), track);
    void seg(double a, double b) {
      final l = (a.clamp(0.0, 1.0)) * s.width, rr = (b.clamp(0.0, 1.0)) * s.width;
      if (rr - l > h) canvas.drawRRect(RRect.fromLTRBR(l, 0, rr, h, r), lit);
    }

    if (value != null) {
      seg(0, value!);
      return;
    }
    // Two dashes chasing each other along the track, a gap between.
    final x = t * 1.6 - .3;
    seg(x, x + .22);
    seg(x - .62, x - .32);
  }

  @override
  bool shouldRepaint(_RunPainter o) => o.t != t || o.value != value;
}
