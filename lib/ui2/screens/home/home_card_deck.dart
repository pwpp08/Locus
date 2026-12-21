// The deck of daily cards under Home's dials (home_daily_cards.dart decides
// which). The top card follows the finger sideways with a little tilt; a
// flick or a long enough drag throws it off, anything less springs it back.
// The card beneath rises into its place as the top one leaves, and the deck's
// height follows. The badge in the corner puts the top card away the same way.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../grammar.dart' show Pressable, SideDrag, solidPanelColor;
import '../../theme.dart';
import '../../ui2.dart' show LucideIcons;
import 'card_pictures.dart';
import '../home_screen.dart' show go;
import '../trend_view.dart' show TrendViewScreen;
import 'home_daily_cards.dart';
import 'home_healthspan.dart';
import 'home_weekly_story.dart' show markWeeklyStorySeen;
import 'stood_out_card.dart' show StoodOutRows, stoodOutTrendId;
import '../your_patterns.dart' show YourPatternsScreen;
import '../locus_age.dart' show LocusAgeScreen;

/// How far the card beneath shows under the top one, and how much narrower
/// it sits on each side (measured off the reference: ~11 and ~14 pt).
const _peek = S.x2 + S.half;
const _inset = S.x3;

/// The air over the deck and under it. Little under it: the section head
/// that follows brings its own margin, and the two together left a hole
/// (2026-12-03).
const _above = S.x6;
const _below = S.x1;

/// A throw: this fast (px/s) away from rest, or this share of the width.
const _flingSpeed = 700.0;
const _throwShare = .35;

/// The badge is full this share of the way to a throw, so it reads
/// "let go now" before the card is gone.
const _fillShare = .55;

/// The top card's tilt at a full width of travel, radians (~6°).
const _tilt = .1;

/// The spring a card returns to rest on: quick, with a hint of overshoot.
final _spring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 420,
  ratio: .78,
);

class DailyCardDeck extends StatefulWidget {
  final List<DailyCard> cards;

  /// The local day the cards are for: a card put away is remembered against
  /// it. Null remembers nothing (the gallery).
  final String? day;

  const DailyCardDeck({super.key, required this.cards, this.day});

  /// Forget which days have had their all-set mark. For tests.
  @visibleForTesting
  static void resetAllSet() => _DailyCardDeckState._marked.clear();

  @override
  State<DailyCardDeck> createState() => _DailyCardDeckState();
}

class _DailyCardDeckState extends State<DailyCardDeck>
    with SingleTickerProviderStateMixin {
  /// The top card's sideways offset, px. Unbounded: it runs past the edge.
  late final _x = AnimationController.unbounded(vsync: this);
  late Set<String> _gone = widget.day == null
      ? {}
      : dismissedCardsOn(widget.day!);
  DailyCardKind? _leaving;
  double _width = 1;

  /// "You're all set." stands for [Motion.tick] after the last card is put
  /// away, then fades and the space folds. It is not brought back on a later
  /// open of Home that day: those find the deck empty and show nothing.
  bool _allSet = false;
  Timer? _hold;

  /// The days whose mark has been shown (or cut short) in this session. It
  /// lives outside the state, which a rebuilt Home, a scroll away and back or
  /// a day switch can drop: once a day's mark has had its moment it never
  /// comes back, however the deck is mounted again.
  static final Set<String> _marked = {};

  /// The mark's window is over, or was cut short: hide it, for good.
  void _endAllSet() {
    _hold?.cancel();
    _hold = null;
    _allSet = false;
  }

  List<DailyCard> get _live => [
    for (final card in widget.cards)
      if (!_gone.contains(card.kind.name)) card,
  ];

  @override
  void didUpdateWidget(DailyCardDeck old) {
    super.didUpdateWidget(old);
    if (widget.day != old.day) {
      _gone = widget.day == null ? {} : dismissedCardsOn(widget.day!);
      // The mark belongs to the day whose last card was put away.
      if (_allSet) {
        final done = old.day;
        if (done != null) _marked.add(done);
        _endAllSet();
      }
    }
  }

  @override
  void dispose() {
    final day = widget.day;
    if (_allSet && day != null) _marked.add(day);
    _hold?.cancel();
    _x.dispose();
    super.dispose();
  }

  /// A finger lands: catch the card wherever its spring has it.
  void _grab() {
    if (_leaving == null) _x.stop();
  }

  void _drag(double dx) {
    if (_leaving == null) _x.value += dx;
  }

  void _release(double v) {
    if (_leaving != null) return;
    final x = _x.value;
    final flick = v.abs() >= _flingSpeed && (x == 0 || v.sign == x.sign);
    if (flick || x.abs() >= _width * _throwShare) {
      _throw(flick ? v.sign : x.sign, v);
    } else if (!Motion.enabled(context)) {
      _x.value = 0;
    } else {
      _x.animateWith(SpringSimulation(_spring, x, 0, v));
    }
  }

  /// Send the top card off to [dir] (±1), leaving at the finger's speed [v].
  void _throw(double dir, double v) {
    final top = _live.firstOrNull;
    if (top == null || _leaving != null) return;
    _leaving = top.kind;
    if (widget.day != null) {
      dismissCardOn(widget.day!, top.kind);
      // A weekly card put away stays away for its week, not just today.
      if (top.kind == DailyCardKind.healthspan) markLocusAgeWeekSeen(widget.day!);
      if (top.kind == DailyCardKind.weeklyStory) markWeeklyStorySeen(widget.day!);
    }
    HapticFeedback.selectionClick();
    final to = dir * _width * 1.3;
    // easeOutCubic sets off at three times its mean speed; matching that to
    // the finger keeps the throw from lurching or stalling as it lets go.
    final ms = 3 * (to - _x.value).abs() / math.max(v.abs(), 1) * 1000;
    final slow = Motion.slow.inMilliseconds;
    final share = (ms / slow).clamp(Motion.fast.inMilliseconds / slow, 1.0);
    _x
        .animateTo(
          to,
          duration: motion(context, Motion.slow * share),
          curve: Ease.standard,
        )
        .whenCompleteOrCancel(() {
          if (!mounted) return;
          setState(() {
            _gone = {..._gone, top.kind.name};
            _leaving = null;
            _x.value = 0;
            final day = widget.day;
            if (_live.isEmpty && (day == null || !_marked.contains(day))) {
              _allSet = true;
              _hold?.cancel();
              _hold = Timer(Motion.tick, () {
                if (day != null) _marked.add(day);
                if (mounted) {
                  setState(_endAllSet);
                } else {
                  _endAllSet();
                }
              });
            }
          });
        });
  }

  @override
  Widget build(BuildContext c) {
    final live = _live;
    return LayoutBuilder(
      builder: (c, box) {
        _width = math.max(1, box.maxWidth);
        return AnimatedBuilder(
          animation: _x,
          builder: (c, _) => _deck(c, live),
        );
      },
    );
  }

  /// [child]'s size eased, or as it is under reduced motion (an AnimatedSize
  /// of no duration asks for layout from inside layout).
  Widget _eased(BuildContext c, Widget child) => Motion.enabled(c)
      ? AnimatedSize(
          duration: Motion.slow,
          curve: Ease.standard,
          alignment: Alignment.topCenter,
          child: child,
        )
      : child;

  Widget _deck(BuildContext c, List<DailyCard> live) {
    final n = live.length;
    final x = _x.value;
    final t = (x.abs() / _width).clamp(0.0, 1.0);
    // How far the card beneath has risen into the top card's place.
    final rise = Ease.standard.transform(math.min(1, t / .6));
    final rest = 1 - 2 * _inset / _width;
    final peek = n > 2 ? _peek : (n == 2 ? _peek * (1 - rise) : 0.0);

    Widget layer(DailyCard card, int depth) {
      final top = depth == 0;
      final scale = switch (depth) {
        0 => 1.0,
        1 => lerpDouble(rest, 1, rise)!,
        _ => rest,
      };
      final dy = depth == 0 ? 0.0 : (depth == 1 ? _peek * (1 - rise) : _peek);
      final ground = switch (depth) {
        0 => 1 - ((t - .45) / .55).clamp(0.0, 1.0),
        1 => lerpDouble(.55, 1, rise)!,
        _ => .55 * rise,
      };
      final face = DailyCardFace(
        card,
        count: n,
        content: depth == 0 ? 1 : (depth == 1 ? rise : 0),
        // The card rising into the top place takes the top card's shade as it
        // arrives.
        shade: depth == 0 ? 0 : (depth == 1 ? 1 - rise : 1),
        // Full at the point a release throws the card. It reads the card's
        // offset, so it drains on the same spring that brings the card back.
        fill: top
            ? (x.abs() / (_width * _throwShare * _fillShare)).clamp(0.0, 1.0)
            : 0,
        onDone: top ? () => _throw(1, 0) : null,
        onOpen: !top
            ? null
            : card.kind == DailyCardKind.healthspan
                // Opened is seen: the card leaves as the screen comes up.
                ? () {
                    go(c, const LocusAgeScreen(page: true));
                    _throw(1, 0);
                  }
                : card.kind == DailyCardKind.weeklyStory
                    ? () {
                        go(c, const YourPatternsScreen());
                        _throw(1, 0);
                      }
                    : () => go(
                        c,
                        TrendViewScreen(
                            initial: switch (card.standouts) {
                          [final first, ...] =>
                            stoodOutTrendId(first.metric.key),
                          _ => card.kind.trendId,
                        })),
      );
      return Positioned.fill(
        key: ValueKey(card.kind),
        top: _above,
        bottom: _below,
        child: Transform(
          alignment: Alignment.bottomCenter,
          transform: Matrix4.translationValues(top ? x : 0, dy, 0)
            ..rotateZ(top ? x / _width * _tilt : 0)
            ..scaleByDouble(scale, scale, 1, 1),
          child: Opacity(
            opacity: ground,
            child: IgnorePointer(
              ignoring: !top || _leaving != null,
              child: ExcludeSemantics(
                excluding: !top,
                child: SideDrag(
                  onStart: _grab,
                  onDrag: _drag,
                  onRelease: _release,
                  child: face,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // The deck is as tall as its tallest card. The sizer lays every card out
    // unseen; its size eases, and the visible cards fill it, so a shorter card
    // coming up, or the last one going, glides instead of jumping.
    return Padding(
      padding: EdgeInsets.only(bottom: peek),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          _eased(
            c,
            n == 0
                ? AnimatedSwitcher(
                    duration: motion(c, Motion.slow),
                    child: _allSet
                        ? const Padding(
                            key: ValueKey('all-set'),
                            padding:
                                EdgeInsets.only(top: _above, bottom: _below),
                            child: _AllSetMark(),
                          )
                        : const SizedBox(
                            key: ValueKey('none'), width: double.infinity),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: _above, bottom: _below),
                    child: Stack(
                      children: [
                        for (final card in live)
                          Visibility(
                            visible: false,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: DailyCardFace(card, count: n),
                          ),
                      ],
                    ),
                  ),
          ),
          for (var i = math.min(n, 3) - 1; i >= 0; i--)
            if (i < 2 || t > 0) layer(live[i], i),
        ],
      ),
    );
  }
}

/// One daily card: the title and its sentence, a picture if it is one of the
/// few that earn one, and the badge that puts it away with the count left.
class DailyCardFace extends StatelessWidget {
  final DailyCard card;
  final int count;

  /// How much of the words, picture and badge show (the card beneath fades its
  /// in as it rises).
  final double content;

  /// The badge's tap. Null on a card that is not on top.
  final VoidCallback? onDone;

  /// How far the card has been swiped towards being put away, 0–1: the badge
  /// fills with pink from the bottom by that much.
  final double fill;

  /// A tap on the card's words: opens the chart the card is about. Null on a
  /// card that is not on top.
  final VoidCallback? onOpen;

  /// 0 for the top card, 1 for one beneath it: a card beneath is a shade
  /// darker than the one on top.
  final double shade;

  const DailyCardFace(
    this.card, {
    super.key,
    required this.count,
    this.content = 1,
    this.onDone,
    this.fill = 0,
    this.onOpen,
    this.shade = 0,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final art = _artOf(card);
    final rows = card.standouts;
    // Clamped like the tab labels: a badge that grew with the words would
    // sit on top of them.
    final badge = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Container(
        constraints: const BoxConstraints(
          minWidth: S.x6,
          minHeight: S.x12 - S.half,
        ),
        decoration: BoxDecoration(
          color: p.ink.withValues(alpha: .1),
          borderRadius: R.rSm,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (fill > .005)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: fill,
                    widthFactor: 1,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [DC.swipeA, DC.swipeB],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x1),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(LucideIcons.check, size: I.sm, color: p.ink),
                  const SizedBox(height: S.x1),
                  AnimatedSwitcher(
                    duration: motion(c, Motion.base),
                    switchInCurve: Ease.standard,
                    switchOutCurve: Ease.standard,
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(0, .6),
                          end: Offset.zero,
                        ).animate(a),
                        child: child,
                      ),
                    ),
                    child: Text(
                      '$count',
                      key: ValueKey(count),
                      style: F.num(
                        F.body,
                      ).copyWith(color: fill > .5 ? p.ink : p.ink2, height: 1),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      width: double.infinity,
      // SOLID: the card used to be a translucent veil, so the card beneath
      // it showed through as a second outline. A card beneath is a shade
      // darker, so its edge below the top card still reads as a card.
      decoration: BoxDecoration(
        borderRadius: R.rCard,
        color: solidPanelColor(c, veil: .075 - .03 * shade.clamp(0.0, 1.0)),
      ),
      child: Opacity(
        opacity: content.clamp(0.0, 1.0),
        child: Stack(
          children: [
            Pressable(
              onTap: onOpen,
              semanticLabel: 'Open ${card.title} in Trend View',
              child: Padding(
              padding: EdgeInsets.fromLTRB(
                S.x5,
                art?.pad ?? S.x5,
                // Rows run to the card's edge; only the words above them
                // keep clear of the badge.
                rows != null ? S.x5 : art?.right ?? S.x12 + S.x2,
                rows != null ? S.x2 : art?.pad ?? S.x5,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  Padding(
                  padding: EdgeInsets.only(
                      right: rows != null ? S.x12 + S.x2 - S.x5 : 0),
                  child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card.title,
                            style: F.dBody.copyWith(color: p.ink),
                          ),
                          SizedBox(height: art == null ? S.half : S.x1),
                          Text(
                            card.body,
                            style: (art == null ? PH.cardWords : PH.cardBody)
                                .copyWith(color: p.ink2),
                          ),

                        ],
                      ),
                    ),
                    if (art != null) ...[SizedBox(width: art.gap), art.picture],
                  ],
                ),
                ),
                  if (rows != null) ...[
                    const SizedBox(height: S.x1),
                    StoodOutRows(rows, open: onOpen != null),
                  ],
                  if (card.kind == DailyCardKind.healthspan) ...[
                    const SizedBox(height: S.x3),
                    Row(children: [
                      Flexible(
                        child: Text('SEE MORE UPDATES',
                            style: F.caps.copyWith(color: HS.link)),
                      ),
                      const SizedBox(width: S.x2),
                      const Icon(LucideIcons.arrowRight,
                          size: I.md, color: HS.link),
                    ]),
                  ],
                  ],
                ),
              ),
              ),
            ),
            Positioned(
              top: S.x2,
              right: S.x2,
              child: Pressable(
                onTap: onDone,
                semanticLabel:
                    'Put away: ${card.title}. $count '
                    '${count == 1 ? 'card' : 'cards'} today',
                child: badge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A picture beside a card's words: how far it stands from them and from the
/// card's right edge, and the air above and below it.
typedef _Art = ({Widget picture, double gap, double right, double pad});

/// Most cards are only words. A picture is kept for what is rare: a record, a
/// turn in the week's recovery, a goal reached, a good night.
_Art? _artOf(DailyCard card) {
  _Art coin(IconData icon) => (
    picture: _Coin(icon),
    gap: S.x4,
    right: S.x10 + S.x1 + S.hair,
    pad: S.x5,
  );
  _Art picture(CardPicture p) => (
    picture: CardPictureView(p),
    gap: S.x5,
    right: S.x12 + S.x2 + S.hair,
    pad: S.x5,
  );
  return switch (card.kind) {
    DailyCardKind.hrvBest => coin(LucideIcons.activity),
    DailyCardKind.rhrLowest => coin(LucideIcons.heartPulse),
    DailyCardKind.firstRed ||
    DailyCardKind.backToGreen when card.bars != null => (
      picture: _WeekBars(card.bars!, card.lit ?? C.recRed),
      gap: S.x6 + S.x1,
      right: S.x12 + S.x1,
      pad: S.x6 + S.hair,
    ),
    DailyCardKind.stepGoal ||
    DailyCardKind.stepGoalToday => picture(CardPicture.steps),
    DailyCardKind.targetMet ||
    DailyCardKind.targetReached => picture(CardPicture.summit),
    DailyCardKind.greenTarget => picture(CardPicture.signal),
    DailyCardKind.sleptPlenty => picture(CardPicture.pillow),
    DailyCardKind.debtPaid => picture(CardPicture.hourglass),
    DailyCardKind.restorative => picture(CardPicture.cell),
    DailyCardKind.consistencyHigh => picture(CardPicture.metronome),
    DailyCardKind.healthspan => (
      picture: const HealthspanGauge(),
      gap: S.x4,
      right: S.x12 + S.x2,
      pad: S.x5,
    ),
    _ => null,
  };
}

/// A week of recovery as slabs coming toward you: each a little wider and
/// lower than the last, today's in its colour. A day with no score has no slab.
class _WeekBars extends StatelessWidget {
  final List<double?> values;
  final Color lit;
  const _WeekBars(this.values, this.lit);

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: CustomPaint(
      size: _WeekBarsPaint.size,
      painter: _WeekBarsPaint(values, lit),
    ),
  );
}

class _WeekBarsPaint extends CustomPainter {
  final List<double?> values;
  final Color lit;
  _WeekBarsPaint(this.values, this.lit);

  static const size = Size(83, 92);

  // Seven slabs, measured off the reference, oldest first.
  static const _left = [0.0, 10.5, 21.0, 32.6, 44.7, 57.7, 71.8];
  static const _wide = [6.1, 6.3, 7.6, 7.7, 8.9, 10.3, 11.2];
  static const _foot = [76.5, 78.5, 80.5, 83.0, 85.8, 89.0, 91.0];

  /// A score of 100, and how far each foot leans down to the right.
  static const _full = 86.0;
  static const _lean = .12;

  @override
  void paint(Canvas canvas, Size _) {
    final today = values.length - 1;
    for (var i = 0; i < values.length && i < _left.length; i++) {
      final v = values[i];
      if (v == null) continue;
      final x = _left[i], w = _wide[i], foot = _foot[i];
      final top = foot - math.max(w, _full * (v / 100).clamp(0.0, 1.0));
      final drop = w * _lean;
      const r = S.half;
      final slab = Path()
        ..moveTo(x, top + r)
        ..quadraticBezierTo(x, top, x + r, top)
        ..lineTo(x + w - r, top)
        ..quadraticBezierTo(x + w, top, x + w, top + r)
        ..lineTo(x + w, foot + drop)
        ..lineTo(x, foot - drop)
        ..close();
      final box = slab.getBounds();
      canvas.drawPath(
        slab,
        Paint()
          ..shader = LinearGradient(
            colors: i == today
                ? [
                    Color.lerp(lit, DC.coinEdgeLo, .2)!,
                    Color.lerp(lit, DC.coinEdgeLo, .35)!,
                  ]
                : const [DC.barEdge, DC.barFace, DC.barSide],
          ).createShader(box),
      );
    }
  }

  @override
  bool shouldRepaint(_WeekBarsPaint o) => o.values != values || o.lit != lit;
}

/// A metal coin, seen a little from the side: a thick dark edge, a brushed
/// face with a gold rim, and the record's mark struck into it.
class _Coin extends StatelessWidget {
  final IconData icon;
  const _Coin(this.icon);
  static const _size = Size.square(S.x16 + S.x2 + S.x1);

  /// Where the face's middle sits in the picture, as a share of its side, and
  /// how far the face leans.
  static const _face = Offset(.402, .474);
  static const _lean = .16;

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: SizedBox.fromSize(
          size: _size,
          child: Stack(
            children: [
              Positioned.fill(child: cardArtImage('coin')),
              Positioned(
                left: _face.dx * _size.width - I.xl / 2,
                top: _face.dy * _size.height - I.xl / 2,
                child: Transform.rotate(
                  angle: _lean,
                  child: Icon(
                    icon,
                    size: I.xl,
                    color: DC.coinInk,
                    shadows: const [
                      Shadow(
                        color: DC.coinShine,
                        offset: Offset(S.hair * .8, S.hair * .8),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}


/// What stands where the cards were once the last is put away: a thin ring
/// with a tick, and one quiet line. It eases in, the deck holds it about a
/// second, and it fades out; under reduced motion it is simply there then gone.
class _AllSetMark extends StatelessWidget {
  const _AllSetMark();

  static const _ring = S.x10;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion(c, Motion.slow),
      curve: Ease.standard,
      builder: (c, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: lerpDouble(.92, 1, t)!, child: child),
      ),
      child: Semantics(
        label: 'You’re all set.',
        child: ExcludeSemantics(
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: _ring,
                    height: _ring,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: p.ink3, width: S.hair),
                    ),
                    child: Icon(LucideIcons.check, size: I.md, color: p.ink3),
                  ),
                  const SizedBox(height: S.x2),
                  Text('You’re all set.',
                      style: F.body.copyWith(color: p.ink3)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
