// THE WELCOME TO THE STRENGTH TRAINER: three full-bleed pages the first time
// it is opened. A picture, a dark wash coming up from the foot of the page, a
// title and a line or two, and one round button at the corner: a gradient disc
// (Get started), the same disc as a progress ring (Next), a mint disc with a
// tick (Done). The cross leaves at once; Done and the cross both count as seen.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../state/prefs.dart';
import '../ui2.dart';
import 'strength_art.dart';

const _seenKey = 'strength_intro_seen';

/// Whether the person has been through the welcome.
bool strengthIntroSeen() => Prefs.getBool(_seenKey, false);

/// Marks the welcome seen, so it is not shown again.
void markStrengthIntroSeen() => Prefs.setBool(_seenKey, true);

class StrengthIntroScreen extends StatefulWidget {
  const StrengthIntroScreen({super.key});

  @override
  State<StrengthIntroScreen> createState() => _StrengthIntroScreenState();
}

typedef _Page = ({String art, String title, String body, String go});

const _pages = <_Page>[
  (
    art: 'intro_1',
    title: 'Welcome to Strength Trainer',
    body: 'Strength Trainer logs your sets, reps and loads, adds them up as '
        'volume load, and keeps your personal records for every lift.',
    go: 'GET STARTED',
  ),
  (
    art: 'intro_2',
    title: 'Visualize your\ntraining journey',
    body: 'Track weighted and non-weighted exercises, hit new personal bests, '
        'and celebrate every milestone for a complete picture of your '
        'training.',
    go: 'NEXT',
  ),
  (
    art: 'intro_3',
    title: 'Let’s Start Lifting!',
    body: 'Log your sets while you train and your volume load builds itself.',
    go: 'DONE',
  ),
];

class _StrengthIntroScreenState extends State<StrengthIntroScreen> {
  final _ctl = PageController();
  int _i = 0;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _leave() {
    markStrengthIntroSeen();
    Navigator.of(context).maybePop();
  }

  void _next() {
    if (_i == _pages.length - 1) return _leave();
    _ctl.nextPage(
        duration: Motion.slow, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      backgroundColor: C.char,
      body: Stack(children: [
        PageView.builder(
          controller: _ctl,
          itemCount: _pages.length,
          onPageChanged: (i) => setState(() => _i = i),
          itemBuilder: (_, i) => Stack(fit: StackFit.expand, children: [
            StrengthArt(_pages[i].art,
                icon: const [
                  LucideIcons.dumbbell,
                  LucideIcons.chartNoAxesColumn,
                  LucideIcons.trophy,
                ][i],
                glyph: .5),
            // The wash: the picture is dimmed all over, and goes to black
            // where the words sit.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .42, .72, 1],
                  colors: [
                    C.char.withValues(alpha: .38),
                    C.char.withValues(alpha: .5),
                    C.char.withValues(alpha: .88),
                    C.char,
                  ],
                ),
              ),
            ),
          ]),
        ),
        // The corner mark: a cross on the first page, a back chevron after.
        SafeArea(
          child: Align(
            alignment: Alignment.topLeft,
            child: Transform.translate(
              offset: Offset(0, _i == 0 ? 0 : -(S.x3 + S.hair)),
              child: Pressable(
              onTap: _i == 0
                  ? _leave
                  : () => _ctl.previousPage(
                      duration: Motion.slow, curve: Curves.easeOutCubic),
              semanticLabel: _i == 0 ? 'Close' : 'Back',
              child: SizedBox(
                width: _i == 0 ? S.x16 + S.x3 : S.x12 + S.x1 + S.half,
                height: S.x12,
                child: Icon(
                    _i == 0 ? LucideIcons.x : LucideIcons.chevronLeft,
                    size: I.xl,
                    color: p.ink),
              ),
            )),
          ),
        ),
        // The words, and the button.
        Positioned(
          left: S.x8 + S.half,
          right: S.x5,
          bottom: S.x5 + S.half,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(
                    right: S.x4, bottom: _i == 2 ? S.x16 + S.x5 : S.x1),
                child: _Words(page: _pages[_i]),
              ),
            ),
            const SizedBox(height: S.x6),
            Row(children: [
              const Spacer(),
              Text(_pages[_i].go,
                  style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.3)),
              const SizedBox(width: S.x4 + S.half),
              Pressable(
                onTap: _next,
                semanticLabel: _i == _pages.length - 1
                    ? 'Done'
                    : _i == 0
                        ? 'Get started'
                        : 'Next',
                child: _RoundGo(index: _i, count: _pages.length),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _Words extends StatelessWidget {
  final _Page page;
  const _Words({required this.page});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(page.title,
              style: F.stIntroHead.copyWith(color: p.ink, height: 31 / 24.5)),
        ),
        const SizedBox(height: S.x1 + S.half),
        Text(page.body,
            style: F.stBody.copyWith(color: p.ink2, height: 20.5 / 15)),
      ],
    );
  }
}

const _disc = S.x16 + S.x2;
const _ring = S.x16 + S.x4;

/// The round button: a gradient disc, the same as a ring around a dark disc,
/// then a mint disc with a tick when it is the last one.
class _RoundGo extends StatelessWidget {
  final int index, count;
  const _RoundGo({required this.index, required this.count});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final last = index == count - 1;
    final ring = index > 0 && !last;
    return SizedBox(
      width: _ring,
      height: _ring,
      child: Stack(alignment: Alignment.center, children: [
        if (ring)
          CustomPaint(
              size: const Size.square(_ring),
              painter: _RingPainter((index + 1) / count))
        else
          Container(
            width: _disc,
            height: _disc,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: last ? C.optimal : null,
              gradient: last
                  ? null
                  : const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [C.rose, C.coachGoA]),
            ),
          ),
        Icon(last ? LucideIcons.check : LucideIcons.arrowRight,
            size: I.hero, color: last ? C.char : p.ink),
      ]),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  _RingPainter(this.progress);

  @override
  void paint(Canvas cv, Size s) {
    const w = 3.5;
    final r = (s.shortestSide - w) / 2;
    final rect = Rect.fromCircle(center: s.center(Offset.zero), radius: r);
    cv.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..shader = const SweepGradient(
            startAngle: -math.pi / 2,
            endAngle: 3 * math.pi / 2,
            colors: [C.rose, C.coachGoA, C.rose],
          ).createShader(rect));
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}
