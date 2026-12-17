// The first thing a new install shows: four short pages on what Locus reads
// (how you slept, how ready you are, how hard you pushed), each with an
// example dial in the Home dials' own colours, then "Your turn": set up, bring
// data you already have, or look around without a band.

import 'package:flutter/material.dart';

import '../screens/home/home_data.dart' show recoveryColor;
import '../ui2.dart';
import 'flow_parts.dart';

/// The story, then the three ways on.
class FlowStoryView extends StatefulWidget {
  final VoidCallback? onSetUp, onImport, onLookAround;

  /// The logo draws itself in; off in tests and shots.
  final bool animate;

  /// The page it opens on, for shots.
  final int initialPage;

  const FlowStoryView({
    super.key,
    this.onSetUp,
    this.onImport,
    this.onLookAround,
    this.animate = true,
    this.initialPage = 0,
  });

  @override
  State<FlowStoryView> createState() => _FlowStoryViewState();
}

/// One example dial: its name, its figure and how full the ring is.
typedef _Example = ({String name, String figure, double fraction, Color color});

class _FlowStoryViewState extends State<FlowStoryView> {
  static const _pages = 5;
  late final _pager = PageController(initialPage: widget.initialPage);
  late int _page = widget.initialPage;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _to(int page) => _pager.animateToPage(page,
      duration: motion(context, OV.page), curve: Ease.standard);

  @override
  Widget build(BuildContext c) {
    final last = _page == _pages - 1;
    return Scaffold(
      backgroundColor: OV.foot,
      body: DecoratedBox(
        decoration: OV.ground,
        child: SafeArea(
          child: Column(children: [
            FlowBar(
              onBack: _page == 0 ? null : () => _to(_page - 1),
              corner: last
                  ? null
                  : FlowCorner('Skip', onTap: () => _to(_pages - 1)),
            ),
            Expanded(
              child: PageView(
                controller: _pager,
                onPageChanged: (p) => setState(() => _page = p),
                children: [
                  _Intro(animate: widget.animate),
                  _Chapter(
                    title: 'You sleep.',
                    body: 'Every night Locus measures how long and how well '
                        'you slept, against the sleep your body asked for.',
                    example: (
                      name: 'SLEEP',
                      figure: '86%',
                      fraction: .86,
                      color: C.dialSleep,
                    ),
                    active: _page == 1,
                  ),
                  _Chapter(
                    title: 'You wake.',
                    body: 'Each morning your heart-rate variability, resting '
                        'heart rate and sleep become one score: how ready '
                        'you are for the day.',
                    example: (
                      name: 'RECOVERY',
                      figure: '72%',
                      fraction: .72,
                      color: recoveryColor(72),
                    ),
                    active: _page == 2,
                  ),
                  _Chapter(
                    title: 'You move.',
                    body: 'Every workout, walk and busy hour adds to the '
                        'day’s strain, from 0 to 21, so you see how hard '
                        'you pushed.',
                    example: (
                      name: 'STRAIN',
                      figure: '14.2',
                      fraction: 14.2 / 21,
                      color: C.dialStrain,
                    ),
                    active: _page == 3,
                  ),
                  _YourTurn(
                    onImport: widget.onImport,
                    onLookAround: widget.onLookAround,
                  ),
                ],
              ),
            ),
            _Dots(page: _page, count: _pages),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OV.margin, S.x5, OV.margin, S.x5),
              child: last
                  ? FlowPill('Set up Locus', onTap: widget.onSetUp)
                  : FlowPill('Continue', onTap: () => _to(_page + 1)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The first page: the mark, and what the app is in one line.
class _Intro extends StatelessWidget {
  final bool animate;
  const _Intro({required this.animate});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: OV.margin),
        child: Column(children: [
          const Spacer(flex: 4),
          ExcludeSemantics(
            child: Column(children: [
              LocusMark(size: S.x16 + S.x10, animate: animate),
              const SizedBox(height: S.x8),
              const Wordmark(color: C.white),
            ]),
          ),
          const Spacer(flex: 2),
          Text('Three numbers a day, from the band on your wrist.',
              textAlign: TextAlign.center, style: OV.title),
          const SizedBox(height: S.x3),
          Text('All of it worked out on this phone, and kept here.',
              textAlign: TextAlign.center, style: OV.body),
          const Spacer(flex: 2),
        ]),
      );
}

/// A page about one dial: the dial, drawn as an example, then what it means.
class _Chapter extends StatelessWidget {
  final String title, body;
  final _Example example;

  /// The ring fills when its page comes into view.
  final bool active;

  const _Chapter({
    required this.title,
    required this.body,
    required this.example,
    required this.active,
  });

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: OV.margin),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 2),
              Center(child: _ExampleDial(example, active: active)),
              const Spacer(flex: 2),
              Semantics(
                  header: true,
                  child: Text(title, style: OV.storyTitle)),
              const SizedBox(height: S.x3),
              Text(body, style: OV.body),
              const Spacer(),
            ]),
      );
}

/// A Home dial with a made-up figure, marked EXAMPLE so it never reads as
/// the user's own.
class _ExampleDial extends StatelessWidget {
  final _Example e;
  final bool active;
  const _ExampleDial(this.e, {required this.active});

  @override
  Widget build(BuildContext c) {
    const side = S.x16 * 3 + S.x8;
    return Semantics(
      label: 'Example ${e.name.toLowerCase()} dial',
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: active ? e.fraction : 0),
          duration: motion(c, Motion.slow * 3),
          curve: Ease.standard,
          builder: (c, f, _) => SizedBox.square(
            dimension: side,
            child: Stack(alignment: Alignment.center, children: [
              CustomPaint(
                size: const Size.square(side),
                painter: Ring(f, e.color, C.homeRingTrack,
                    stroke: side * .067, solid: true, softEnds: true),
              ),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text('EXAMPLE', style: OV.capsSub),
                const SizedBox(height: S.x2),
                Text(e.figure,
                    style: F.summaryStrain.copyWith(color: C.white)),
                const SizedBox(height: S.x1),
                Text(e.name, style: OV.caps.copyWith(color: OV.sub)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The last page: the two other ways in, under the title. Set up Locus is
/// the page's foot.
class _YourTurn extends StatelessWidget {
  final VoidCallback? onImport, onLookAround;
  const _YourTurn({this.onImport, this.onLookAround});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: OV.margin),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 3),
              Semantics(
                  header: true,
                  child: Text('Your turn.',
                      style: OV.storyTitle)),
              const SizedBox(height: S.x3),
              Text(
                  'Setting up takes a few minutes: a little about you, then '
                  'your band.',
                  style: OV.body),
              const Spacer(flex: 2),
              _WayIn(
                icon: LucideIcons.download,
                title: 'I already have data',
                sub: 'Bring it in from a health app or an export file',
                onTap: onImport,
              ),
              const SizedBox(height: S.x3),
              _WayIn(
                icon: LucideIcons.compass,
                title: 'Try it without a band',
                sub: 'Look around now and pair a band later',
                onTap: onLookAround,
              ),
              const Spacer(),
            ]),
      );
}

/// One of the other ways in: an icon, two lines and a chevron, on the setup
/// pages' card.
class _WayIn extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final VoidCallback? onTap;
  const _WayIn(
      {required this.icon, required this.title, required this.sub, this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: '$title. $sub',
        child: Container(
          padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x3, S.x3),
          decoration: BoxDecoration(
            color: OV.card,
            borderRadius: OV.rCard,
            border: Border.all(color: OV.cardEdge, width: S.hair),
          ),
          child: Row(children: [
            Icon(icon, size: I.lg, color: OV.sub),
            const SizedBox(width: S.x4),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: OV.cardTitle),
                    const SizedBox(height: S.half),
                    Text(sub, style: OV.small),
                  ]),
            ),
            const Icon(LucideIcons.chevronRight, size: I.sm, color: OV.sub),
          ]),
        ),
      );
}

/// Where in the story you are: one dot per page, the current one long.
class _Dots extends StatelessWidget {
  final int page, count;
  const _Dots({required this.page, required this.count});

  @override
  Widget build(BuildContext c) => Semantics(
        label: 'Page ${page + 1} of $count',
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: S.x1 + S.half),
            AnimatedContainer(
              duration: motion(c, Motion.slow),
              curve: Ease.standard,
              width: i == page ? S.x5 : S.x1 + S.half,
              height: S.x1 + S.half,
              decoration: BoxDecoration(
                  color: i == page ? C.white : OV.dashOff,
                  borderRadius: R.rPill),
            ),
          ],
        ]),
      );
}
