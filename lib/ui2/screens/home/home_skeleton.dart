// What stands under the dials on a cold start while the rest of Home is read:
// card-shaped blocks where the deck, My Day and the journal will be, with one
// slow band of light crossing them. The dials load first and the cards a few
// seconds later (the 2026-12-11 report); an empty page under the dials read
// as broken, these read as on the way.
//
// The light runs on a controller restarted by its own status listener, never
// `.repeat(` (ui2_tokens_test forbids it), and not at all with reduced motion:
// then the blocks stand still.

import 'package:flutter/material.dart';

import '../../ui2.dart';

class HomeSkeleton extends StatefulWidget {
  const HomeSkeleton({super.key});

  @override
  State<HomeSkeleton> createState() => _HomeSkeletonState();
}

class _HomeSkeletonState extends State<HomeSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t =
      AnimationController(vsync: this, duration: Motion.skeleton)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed && mounted && _moving) {
            _t.forward(from: 0);
          }
        });
  bool _moving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = Motion.enabled(context);
    if (on == _moving) return;
    _moving = on;
    if (on) {
      _t.forward(from: 0);
    } else {
      _t.stop();
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final block = p.ink.withValues(alpha: .07);
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: block, borderRadius: R.rSm),
        );
    Widget card(double h, {Widget? child}) => Container(
          height: h,
          width: double.infinity,
          padding: const EdgeInsets.all(S.x4),
          decoration: BoxDecoration(
              color: p.ink.withValues(alpha: .045), borderRadius: R.rCard),
          child: child,
        );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: S.x3),
        // The daily card deck.
        card(132),
        const SizedBox(height: S.x6),
        // "My Day" and its (+).
        Row(children: [
          bar(96, 22),
          const Spacer(),
          Container(
            width: S.x10,
            height: S.x10,
            decoration: BoxDecoration(color: block, borderRadius: R.rMd),
          ),
        ]),
        const SizedBox(height: S.x4),
        // The outlook strip.
        card(56),
        const SizedBox(height: S.x3),
        // Activities: a row and the two buttons.
        card(
          176,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            bar(84, 12),
            const SizedBox(height: S.x4),
            Container(
              height: 56,
              decoration: BoxDecoration(color: block, borderRadius: R.rXl),
            ),
            const Spacer(),
            Row(children: [
              Expanded(
                  child: Container(
                      height: S.x10,
                      decoration:
                          BoxDecoration(color: block, borderRadius: R.rMd))),
              const SizedBox(width: S.x2),
              Expanded(
                  child: Container(
                      height: S.x10,
                      decoration:
                          BoxDecoration(color: block, borderRadius: R.rMd))),
            ]),
          ]),
        ),
        const SizedBox(height: S.x4),
        // The journal week.
        card(
          120,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            bar(96, 12),
            const Spacer(),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (var i = 0; i < 7; i++)
                Container(
                  width: S.x8,
                  height: S.x8,
                  decoration:
                      BoxDecoration(color: block, shape: BoxShape.circle),
                ),
            ]),
          ]),
        ),
      ],
    );
    return Semantics(
      label: 'Loading your day',
      container: true,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _t,
          child: content,
          builder: (c, child) {
            if (!_moving) return child!;
            // A soft band of light, a third of the width, crossing left to
            // right; it starts and ends off the edges so it never pops in.
            final x = -1.6 + 3.2 * Curves.easeInOut.transform(_t.value);
            return ShaderMask(
              blendMode: BlendMode.srcATop,
              shaderCallback: (r) => LinearGradient(
                begin: Alignment(x - .6, -.2),
                end: Alignment(x + .6, .2),
                colors: [
                  p.ink.withValues(alpha: 0),
                  p.ink.withValues(alpha: .07),
                  p.ink.withValues(alpha: 0),
                ],
              ).createShader(r),
              child: child,
            );
          },
        ),
      ),
    );
  }
}
