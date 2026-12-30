// THE UX GRAMMAR
//
// Every card has a job. Cards are not decoration, and a screen that reaches
// for a card without being able to name which of the seven it is has not
// finished thinking.
//
//   A · Signal      one number, glanceable, lives in grids
//   B · Progress    something moving toward a goal
//   C · Trend       something changing over time
//   D · Insight     something the system noticed
//   E · Action      something the user should do
//   F · Status      something absent or uncertain
//   G · Deep dive   a gateway into serious data
//
// Plus the non-card primitives (rows, inline metrics, sections) and the
// widgets that encode the behavioural rules — Recommendation, GoalTrajectory,
// Consistency.
//
// Two rules the components enforce so screens cannot break them:
//
//   • ABSENCE IS A STATUS, NOT A DASH. There is no "empty" variant of Signal
//     or Trend. A metric with no value renders `StatusCard(what, why, fix:)`.
//     The audit found 102 bare `—` with no reason attached; the fix is that
//     the component that would draw one does not exist.
//   • EVERY TAP TARGET IS ≥ 44 pt. Not by convention — `Pressable` is the only
//     gesture primitive in lib/ui2 and `Scrubber` the only drag (the tokens
//     test enforces both, `Listener` included), and `Pressable` applies the
//     minimum itself. There is no longer an `expand: false` to opt out with,
//     and the golden sweep measures every Pressable in every case rather than
//     the five tabs of the shell.

import '../l10n/display_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/presentation_text.dart';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart'
    show
        EagerGestureRecognizer,
        LongPressGestureRecognizer,
        ScaleGestureRecognizer,
        kDoubleTapSlop,
        kDoubleTapTimeout,
        kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'lucide.dart';

import '../data/journal_fields.dart' show formatMinuteOfDay;
import '../models/metric.dart';
import 'charts.dart';
import 'glyphs.dart';
import 'marks.dart';
import 'scroll_hint.dart';
import 'sheet_parts.dart';
import 'device_icons.dart';
import 'theme.dart';
import 'trend.dart';

/// ── PRESSABLE ── the only gesture primitive in lib/ui2 ────────────────────
///
/// Guarantees a 44 pt minimum hit area regardless of how small the visual is,
/// and gates its own press feedback through [motion]. Everything tappable in
/// this library — cards, links, tabs, buttons — is built on it.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  /// Held press. Never the only way to something: the thing it opens is a
  /// shortcut, and a tap still does its own job.
  final VoidCallback? onLongPress;

  /// Screen-reader label. Required for anything whose child is not plain text
  /// (an icon-only control), optional otherwise.
  final String? semanticLabel;

  /// How small it gets under a finger. A big control (the camera shutter)
  /// asks for more than the default .98.
  final double pressScale;

  // There is no `expand: false`. It used to exist, documented as "the hit area
  // is still expanded via the parent's slop" — no such mechanism was ever in
  // this codebase, so what it actually did was drop the 44 pt minimum at seven
  // call sites: an 18 × 18 destructive delete, two 20-22 pt closes and a
  // screen's primary action among them. An opt-out nobody can audit is not a
  // guarantee, so the opt-out is gone and the seven visuals are unchanged —
  // only their hit boxes grew.

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.pressScale = .98,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext c) {
    Widget out = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: S.tap, minHeight: S.tap),
      // widthFactor/heightFactor pin the Align to its child's size. Without
      // them Align fills every pixel it is offered, which turned each card
      // into a greedy box that ate the whole scroll view — caught by the
      // first golden, and invisible in any layout with a bounded parent.
      child: Align(
        alignment: Alignment.center,
        widthFactor: 1,
        heightFactor: 1,
        child: widget.child,
      ),
    );
    if (widget.onTap == null && widget.onLongPress == null) {
      return widget.semanticLabel == null
          ? out
          : Semantics(label: widget.semanticLabel, child: out);
    }
    // A long press alone (a card's size menu) is no button.
    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      onLongPress: widget.onLongPress,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        child: AnimatedScale(
          scale: _down ? widget.pressScale : 1,
          duration: motion(c, Motion.fast),
          child: out,
        ),
      ),
    );
  }
}

/// Where a two-finger pinch is in its life.
enum PinchPhase { start, update, end }

/// A two-finger pinch on a [Scrubber]. [scale] is how far the fingers have
/// spread since the pinch began (1 = no change, 2 = twice as far apart),
/// [focal] is where the fingers' midpoint began, and [pan] how far that midpoint
/// has since moved — both as fractions of the strip's width.
typedef PinchCallback = void Function(
    PinchPhase phase, double scale, double focal, double pan);

/// ── SCRUBBER ── the only continuous drag in lib/ui2 ───────────────────────
///
/// It lives here for the same reason [Pressable] does: a drag is a gesture, and
/// a gesture nobody can audit is a control somebody cannot reach. The hypnogram
/// scrub used to be a bare `Listener` on a screen — a precise drag along a
/// 110 pt strip, over a silent painter, with no discrete alternative at all, so
/// per-stage timing was unreachable without a pointer.
///
/// What this adds over the `Listener` it replaces: the slider role, so VoiceOver
/// and Switch Control expose increase/decrease and can walk it a step at a time;
/// [describe], so the position is spoken rather than only drawn; and a tap
/// anywhere on the strip that jumps straight there, which is the whole gesture
/// for anyone who cannot hold a drag steady.
class Scrubber extends StatelessWidget {
  /// 0…1 along the strip. Null means nothing has been placed yet.
  final double? value;
  final ValueChanged<double> onChanged;

  /// What the control IS — 'Hypnogram'.
  final String label;

  /// What the current position READS as — '03:12, light sleep'. This is the
  /// entire readout for a screen-reader user, so it says the value, not the
  /// fraction.
  final String Function(double) describe;

  /// One increase/decrease step. The default walks the strip in twenty moves,
  /// which is about a twenty-minute resolution on a night.
  final double step;

  final Widget child;

  /// PRESS AND HOLD instead of touch-and-drag, for a chart that sits inside a
  /// tappable card: a tap still opens the card, a hold reads a value, and
  /// [onEnd] fires when the finger lifts so the readout can go away.
  final bool hold;
  final VoidCallback? onEnd;

  /// Not a hold: fires when the finger lifts, or when a swipe gives it to the
  /// page (see [yieldToScroll]).
  final VoidCallback? onLift;

  /// Not a hold: a swipe that runs mostly up or down belongs to the page. The
  /// position stops following it and [onLift] fires, so a chart inside a
  /// scrolling list does not scrub while the list moves.
  final bool yieldToScroll;

  /// Not a hold: two fingers on the strip stop the scrub and report a pinch
  /// instead, so a chart can zoom. A double tap reports the same pinch, a
  /// doubling around the tap.
  final PinchCallback? onPinch;

  const Scrubber({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    required this.describe,
    required this.child,
    this.step = .05,
    this.hold = false,
    this.onEnd,
    this.onLift,
    this.yieldToScroll = false,
    this.onPinch,
  });

  @override
  Widget build(BuildContext c) {
    final v = value;
    // From nothing, increase enters at the start and decrease at the end —
    // either direction places the cursor rather than doing nothing.
    final up = ((v ?? -step) + step).clamp(0.0, 1.0);
    final down = ((v ?? 1 + step) - step).clamp(0.0, 1.0);
    return Semantics(
      label: label,
      slider: true,
      value: v == null
          ? (AppLocalizations.of(c)?.scrubberNothingSelected ??
                'Nothing selected')
          : describe(v),
      // Flutter requires both neighbours alongside a value, and it is right to:
      // they are what a screen reader reads as you step, so a slider that only
      // states where it IS gives no feedback for the action it just performed.
      increasedValue: describe(up),
      decreasedValue: describe(down),
      onIncrease: () => onChanged(up),
      onDecrease: () => onChanged(down),
      child: LayoutBuilder(
        builder: (_, box) {
          final w = box.maxWidth;
          void set(Offset o) =>
              onChanged(w <= 0 ? 0 : (o.dx / w).clamp(0.0, 1.0));
          if (hold) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPressStart: (e) => set(e.localPosition),
              onLongPressMoveUpdate: (e) => set(e.localPosition),
              onLongPressEnd: (_) => onEnd?.call(),
              onLongPressCancel: () => onEnd?.call(),
              child: child,
            );
          }
          return _StripPointer(
            onSet: set,
            onLift: onLift,
            yieldToScroll: yieldToScroll,
            onPinch: onPinch,
            width: w,
            child: child,
          );
        },
      ),
    );
  }
}

/// The pointer side of a [Scrubber] that is not a hold: a finger on the strip
/// places the position and keeps moving it, and lifting it reports [onLift]. A
/// second finger turns it into a pinch.
class _StripPointer extends StatefulWidget {
  final ValueChanged<Offset> onSet;
  final VoidCallback? onLift;
  final bool yieldToScroll;
  final PinchCallback? onPinch;
  final double width;
  final Widget child;

  const _StripPointer({
    required this.onSet,
    required this.onLift,
    required this.yieldToScroll,
    required this.onPinch,
    required this.width,
    required this.child,
  });

  @override
  State<_StripPointer> createState() => _StripPointerState();
}

class _StripPointerState extends State<_StripPointer>
    with SingleTickerProviderStateMixin {
  /// How far one double tap zooms in.
  static const _doubleTapZoom = 2.0;

  /// Made by the first double tap: most strips never see one.
  AnimationController? _zoom;

  Duration? _lastTapAt;
  Offset? _lastTap;

  @override
  void dispose() {
    _zoom?.dispose();
    super.dispose();
  }

  /// The pinch a two-finger spread would have made, around [at].
  void _doubleTap(Offset at) {
    if (_zoom?.isAnimating ?? false) return;
    final focal = widget.width <= 0 ? .5 : (at.dx / widget.width).clamp(0.0, 1.0);
    void update(double t) => widget.onPinch?.call(PinchPhase.update,
        1 + (_doubleTapZoom - 1) * Ease.standard.transform(t), focal, 0);
    widget.onPinch?.call(PinchPhase.start, 1, focal, 0);
    final d = motion(context, Motion.slow);
    if (d == Duration.zero) {
      update(1);
      widget.onPinch?.call(PinchPhase.end, 1, 0, 0);
      return;
    }
    final zoom = _zoom ??= AnimationController(vsync: this);
    void tick() => update(zoom.value);
    zoom
      ..duration = d
      ..addListener(tick)
      ..forward(from: 0).whenCompleteOrCancel(() {
        zoom.removeListener(tick);
        if (mounted) widget.onPinch?.call(PinchPhase.end, 1, 0, 0);
      });
  }

  /// [up] ended a finger that stayed put: a second one close behind the last,
  /// and in about the same place, is a double tap.
  void _tapped(PointerUpEvent up) {
    final at = _lastTapAt, was = _lastTap;
    if (at != null &&
        was != null &&
        up.timeStamp - at <= kDoubleTapTimeout &&
        (up.localPosition - was).distance <= kDoubleTapSlop) {
      _lastTapAt = _lastTap = null;
      _doubleTap(up.localPosition);
      return;
    }
    _lastTapAt = up.timeStamp;
    _lastTap = up.localPosition;
  }

  int? _pointer;
  Offset? _down;
  bool _yielded = false;

  final _fingers = <int, Offset>{};
  bool _pinching = false;
  double _span0 = 1;
  Offset _mid0 = Offset.zero;

  double get _span {
    final a = _fingers.values.first, b = _fingers.values.last;
    return math.max((a - b).distance, S.x4);
  }

  Offset get _mid {
    final a = _fingers.values.first, b = _fingers.values.last;
    return Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
  }

  void _finish(int pointer) {
    _fingers.remove(pointer);
    if (_pinching) {
      if (_fingers.length < 2) {
        _pinching = false;
        widget.onPinch?.call(PinchPhase.end, 1, 0, 0);
      }
      _pointer = null;
      return;
    }
    if (pointer != _pointer) return;
    _pointer = null;
    if (!_yielded) widget.onLift?.call();
  }

  @override
  Widget build(BuildContext c) => _claimHold(_build());

  /// A finger resting on a strip is scrubbing it, not holding a card: this
  /// no-op long press sits deeper in the arena than any enclosing one (My
  /// Dashboard's edit mode) and takes the hold first, so the card is not picked
  /// up under a scrub. The rest of the card still starts it.
  Widget _claimHold(Widget child) => RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: {
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            LongPressGestureRecognizer.new,
            (r) => r.onLongPressStart = (_) {},
          ),
        },
        child: child,
      );

  Widget _build() {
    final strip = _strip();
    if (widget.onPinch == null) return strip;
    // A chart that can be pinched has a second contender in the gesture arena.
    // Alone, a page's scroll recognizer wins the arena the moment a finger
    // lands, and a scrolling page ignores every finger that lands after it —
    // the second finger of the pinch would never arrive. With this one in the
    // arena the scroll has to earn the gesture, and a pinch keeps it.
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        ScaleGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
                ScaleGestureRecognizer.new, (_) {}),
      },
      child: strip,
    );
  }

  Widget _strip() => Listener(
        // Opaque, like Pressable. A `Listener` defers to its child by
        // default, so the strip was only touchable where the painter
        // happened to claim a hit — which is a coincidence, not a target.
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          _fingers[e.pointer] = e.localPosition;
          if (widget.onPinch != null && _fingers.length == 2) {
            // Two fingers: the scrub is over, the pinch begins.
            if (_pointer != null && !_yielded) widget.onLift?.call();
            _yielded = true;
            _pinching = true;
            _span0 = _span;
            _mid0 = _mid;
            widget.onPinch!(PinchPhase.start, 1,
                widget.width <= 0 ? .5 : (_mid0.dx / widget.width).clamp(0.0, 1.0), 0);
            return;
          }
          if (_fingers.length > 1) return;
          _pointer = e.pointer;
          _down = e.localPosition;
          _yielded = false;
          widget.onSet(e.localPosition);
        },
        onPointerMove: (e) {
          if (_fingers.containsKey(e.pointer)) _fingers[e.pointer] = e.localPosition;
          if (_pinching && _fingers.length >= 2) {
            final w = widget.width <= 0 ? 1.0 : widget.width;
            widget.onPinch!(PinchPhase.update, _span / _span0,
                (_mid0.dx / w).clamp(0.0, 1.0), (_mid.dx - _mid0.dx) / w);
            return;
          }
          final down = _down;
          if (e.pointer != _pointer || _yielded || down == null) return;
          final dx = (e.localPosition.dx - down.dx).abs();
          final dy = (e.localPosition.dy - down.dy).abs();
          if (widget.yieldToScroll && dy > dx && dy > S.x2) {
            _yielded = true;
            widget.onLift?.call();
            return;
          }
          widget.onSet(e.localPosition);
        },
        onPointerUp: (e) {
          final down = _down;
          if (widget.onPinch != null &&
              e.pointer == _pointer &&
              !_pinching &&
              !_yielded &&
              down != null &&
              (e.localPosition - down).distance <= kTouchSlop) {
            _tapped(e);
          }
          _finish(e.pointer);
        },
        onPointerCancel: (e) => _finish(e.pointer),
        child: widget.child,
      );
}

/// ── DIAL SCRUBBER ── a drag round a ring ─────────────────────────────────
///
/// The [Scrubber] for a dial: the finger's angle round the child's centre,
/// clockwise from twelve o'clock, is the value (0 at the top, 1 a full turn
/// on). It never wraps: a finger carried past twelve stays at the end it left
/// by, so a target cannot jump from the top of its scale to the bottom.
/// A touch that begins inside [dead] of the radius (the middle of the dial,
/// where its own buttons sit) is not a drag. Same slider role and step walk as
/// the strip, for the same reason.
class DialScrubber extends StatefulWidget {
  final double? value;
  final ValueChanged<double> onChanged;
  final String label;
  final String Function(double) describe;
  final double step;
  final double dead;
  final Widget child;

  const DialScrubber({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    required this.describe,
    required this.child,
    this.step = .05,
    this.dead = .55,
  });

  @override
  State<DialScrubber> createState() => _DialScrubberState();
}

class _DialScrubberState extends State<DialScrubber> {
  int? _pointer;
  double? _last;

  /// The dial's own size: its child's, not what the parent offered.
  Size get _size => (context.findRenderObject() as RenderBox).size;

  double _angle(Offset o, Size s) {
    final d = o - Offset(s.width / 2, s.height / 2);
    final a = math.atan2(d.dx, -d.dy) / (2 * math.pi);
    return a < 0 ? a + 1 : a;
  }

  void _set(Offset o, Size s, {required bool down}) {
    final d = o - Offset(s.width / 2, s.height / 2);
    final r = math.min(s.width, s.height) / 2;
    if (down) {
      if (d.distance < r * widget.dead) return;
      _pointer = _pointer ?? -1;
    }
    var v = _angle(o, s);
    final last = _last;
    // Carried across twelve: hold at the end it came from.
    if (!down && last != null && (v - last).abs() > .5) v = last > .5 ? 1 : 0;
    _last = v;
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext c) {
    final v = widget.value;
    final up = ((v ?? -widget.step) + widget.step).clamp(0.0, 1.0);
    final down = ((v ?? 1 + widget.step) - widget.step).clamp(0.0, 1.0);
    return Semantics(
      label: widget.label,
      slider: true,
      value: v == null
          ? (AppLocalizations.of(c)?.scrubberNothingSelected ?? 'Nothing selected')
          : widget.describe(v),
      increasedValue: widget.describe(up),
      decreasedValue: widget.describe(down),
      onIncrease: () => widget.onChanged(up),
      onDecrease: () => widget.onChanged(down),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          if (_pointer != null) return;
          _last = widget.value;
          _set(e.localPosition, _size, down: true);
          if (_pointer == -1) _pointer = e.pointer;
        },
        onPointerMove: (e) {
          if (e.pointer == _pointer) _set(e.localPosition, _size, down: false);
        },
        onPointerUp: (e) {
          if (e.pointer == _pointer) _pointer = null;
        },
        onPointerCancel: (e) {
          if (e.pointer == _pointer) _pointer = null;
        },
        child: widget.child,
      ),
    );
  }
}

/// A swipe up or down on [child], and a tap: the handle of a sheet that opens
/// and closes by hand. [onSwipe] gets true for up. Past [reach] of travel in
/// one direction it fires once and the gesture is spent.
class SwipeHandle extends StatefulWidget {
  final void Function(bool up) onSwipe;
  final VoidCallback onTap;
  final String semanticLabel;
  final double reach;
  final Widget child;

  const SwipeHandle({
    super.key,
    required this.onSwipe,
    required this.onTap,
    required this.semanticLabel,
    required this.child,
    this.reach = S.x6,
  });

  @override
  State<SwipeHandle> createState() => _SwipeHandleState();
}

class _SwipeHandleState extends State<SwipeHandle> {
  int? _pointer;
  Offset? _from;
  bool _spent = false;

  @override
  Widget build(BuildContext c) => Semantics(
        button: true,
        label: widget.semanticLabel,
        onTap: widget.onTap,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_pointer != null) return;
            _pointer = e.pointer;
            _from = e.localPosition;
            _spent = false;
          },
          onPointerMove: (e) {
            final from = _from;
            if (e.pointer != _pointer || _spent || from == null) return;
            final dy = e.localPosition.dy - from.dy;
            if (dy.abs() >= widget.reach) {
              _spent = true;
              widget.onSwipe(dy < 0);
            }
          },
          onPointerUp: (e) {
            if (e.pointer != _pointer) return;
            _pointer = null;
            final from = _from;
            if (!_spent &&
                from != null &&
                (e.localPosition - from).distance < S.x2) {
              widget.onTap();
            }
          },
          onPointerCancel: (e) {
            if (e.pointer == _pointer) _pointer = null;
          },
          child: widget.child,
        ),
      );
}

/// A downward pull on a panel's handle that hands back how far the finger has
/// travelled and its speed as it lets go: the coach panel, dragged shut into
/// the button it came from. [onTap] is the same close, for a screen reader or
/// a tap on the handle.
class PullDrag extends StatefulWidget {
  final VoidCallback onStart;

  /// Travel since the drag began, in logical px (down is positive).
  final ValueChanged<double> onDrag;

  /// The finger's speed along y as it lifted, px/s (0 for a cancel).
  final ValueChanged<double> onRelease;
  final VoidCallback onTap;
  final String semanticLabel;
  final Widget child;

  const PullDrag({
    super.key,
    required this.onStart,
    required this.onDrag,
    required this.onRelease,
    required this.onTap,
    required this.semanticLabel,
    required this.child,
  });

  @override
  State<PullDrag> createState() => _PullDragState();
}

class _PullDragState extends State<PullDrag> {
  // Kept here, not in build: the panel rebuilds its handle while the finger
  // is down (the keyboard going), and the travel must survive that.
  double _travel = 0;

  @override
  Widget build(BuildContext c) => Semantics(
        button: true,
        label: widget.semanticLabel,
        onTap: widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) {
            _travel = 0;
            widget.onStart();
          },
          onVerticalDragUpdate: (d) {
            _travel += d.delta.dy;
            widget.onDrag(_travel);
          },
          onVerticalDragEnd: (d) =>
              widget.onRelease(d.velocity.pixelsPerSecond.dy),
          onVerticalDragCancel: () => widget.onRelease(0),
          child: widget.child,
        ),
      );
}

/// A sideways drag that hands back the finger's velocity when it lets go: a
/// card thrown off a stack (`DailyCardDeck`). A drag that starts vertical stays
/// with the page's scroll. It has no semantics of its own: whatever it moves
/// must also be reachable by a tap ([Pressable]), as the deck's badge is.
class SideDrag extends StatelessWidget {
  final VoidCallback onStart;

  /// How far the finger moved since the last update, in logical px.
  final ValueChanged<double> onDrag;

  /// The finger's speed along x as it lifted, px/s (0 for a cancel).
  final ValueChanged<double> onRelease;
  final Widget child;

  const SideDrag({
    super.key,
    required this.onStart,
    required this.onDrag,
    required this.onRelease,
    required this.child,
  });

  @override
  Widget build(BuildContext c) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The drag's scroll actions would swallow the card's own buttons
        // into one node; the tap that does the same job carries semantics.
        excludeFromSemantics: true,
        onHorizontalDragStart: (_) => onStart(),
        onHorizontalDragUpdate: (d) => onDrag(d.delta.dx),
        onHorizontalDragEnd: (d) => onRelease(d.primaryVelocity ?? 0),
        onHorizontalDragCancel: () => onRelease(0),
        child: child,
      );
}

/// A sideways drag that reports where the finger IS, not how far it moved:
/// the handles on a chart, which follow the finger (the time-in-bed sheet's
/// bed and wake handles). No semantics of its own: whatever it moves must also
/// be settable by a tap, as that sheet's time chips are.
class SideDragAt extends StatelessWidget {
  /// The finger's position in the child, as the drag starts and as it moves.
  final ValueChanged<Offset> onStart, onMove;

  /// The finger lifted, or the drag was taken away.
  final VoidCallback onEnd;
  final Widget child;

  const SideDragAt({
    super.key,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
    required this.child,
  });

  @override
  Widget build(BuildContext c) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragStart: (d) => onStart(d.localPosition),
        onHorizontalDragUpdate: (d) => onMove(d.localPosition),
        onHorizontalDragEnd: (_) => onEnd(),
        onHorizontalDragCancel: onEnd,
        child: child,
      );
}

/// Press and hold, then move without lifting: a card picked up to be carried
/// (My Dashboard's edit mode). Reports the hold and every move with the
/// finger's place on screen. No semantics of its own: what it does must also
/// be reachable by a tap, as the dashboard's remove badge and its size bubble
/// are.
class HoldDrag extends StatelessWidget {
  final ValueChanged<Offset> onHold, onMove;

  /// The finger lifted, or the hold was taken away.
  final VoidCallback onEnd;
  final Widget child;

  const HoldDrag({
    super.key,
    required this.onHold,
    required this.onMove,
    required this.onEnd,
    required this.child,
  });

  @override
  Widget build(BuildContext c) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onLongPressStart: (d) => onHold(d.globalPosition),
        onLongPressMoveUpdate: (d) => onMove(d.globalPosition),
        onLongPressEnd: (_) => onEnd(),
        onLongPressCancel: onEnd,
        child: child,
      );
}

/// A tap on anything that does not take taps itself puts a popover away (My
/// Dashboard's Enlarge / Shrink bubble). Its children keep their own taps.
/// Null [onTap] leaves every tap to the children.
class TapAway extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;

  const TapAway({super.key, required this.onTap, required this.child});

  @override
  Widget build(BuildContext c) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onTap: onTap,
        child: child,
      );
}

/// How much a dark card is graded from its top-left corner to its bottom-right.
enum PanelTone {
  /// A flat 5 % white veil over the page backdrop (`PageBackdrop`): every
  /// ordinary card. Nothing is graded; the card darkens with the ground.
  subtle,

  /// The same veil at 10 %: a row that has to stand out from the page, as
  /// the My dashboard rows and tiles do on Home.
  lift,

  /// A real fall-off to near the page colour: the figures panels under a dial.
  rich,
}

/// A card's ground, with no outline. The ordinary card is a flat white veil
/// (5 %, or 10 % for [PanelTone.lift]) over whatever it stands on, which is
/// the screen-space page backdrop: measured off the reference, a card is
/// always the backdrop plus 12 (5 %) or 23 (10 %) levels at that height, with
/// no grading across it. [PanelTone.rich] stays a graded panel.
BoxDecoration panelDecoration(BuildContext c,
    {PanelTone tone = PanelTone.subtle,
    BorderRadius radius = R.rCard,
    Color? color}) {
  final p = P.of(c);
  if (tone == PanelTone.rich) {
    return BoxDecoration(
      borderRadius: radius,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.alphaBlend(p.ink.withValues(alpha: .05), p.bg),
          Color.alphaBlend(C.char.withValues(alpha: .4), p.bg),
        ],
      ),
    );
  }
  return BoxDecoration(
    borderRadius: radius,
    color: color ??
        p.ink.withValues(alpha: tone == PanelTone.lift ? .10 : .05),
  );
}

/// The page backdrop's colour a fraction [t] (0 top, 1 bottom) of the way down
/// the screen.
Color _backdropAt(double t) {
  const g = PageBackdrop.gradient;
  final stops = g.stops!;
  for (var i = 1; i < stops.length; i++) {
    if (t <= stops[i]) {
      final k = (t - stops[i - 1]) / (stops[i] - stops[i - 1]);
      return Color.lerp(g.colors[i - 1], g.colors[i], k.clamp(0.0, 1.0))!;
    }
  }
  return g.colors.last;
}

/// An OPAQUE card colour: what the ordinary 5 % veil looks like over the
/// backdrop [at] of the way down the screen, but with nothing showing through.
/// For a card that sits over other cards (the Home deck), where the veil let
/// the card beneath be seen through the one on top. [veil] is the share of
/// white laid over the backdrop; a card beneath takes less, so the edge that
/// peeks out below the top card still reads as a separate card.
Color solidPanelColor(BuildContext c, {double veil = .05, double at = .4}) {
  final p = P.of(c);
  return Color.alphaBlend(p.ink.withValues(alpha: veil), _backdropAt(at));
}

/// Sets the tone of every [Surface] below it that was not given one: the My
/// dashboard grid wraps its cards in [PanelTone.lift].
class PanelScope extends InheritedWidget {
  final PanelTone tone;
  const PanelScope({super.key, required this.tone, required super.child});

  static PanelTone of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<PanelScope>()?.tone ??
      PanelTone.subtle;

  @override
  bool updateShouldNotify(PanelScope old) => tone != old.tone;
}

/// The base card surface. Dark: the card, graded a little, no outline and no
/// shadow. Light: the card plus one soft shadow. A [color] given to it
/// is used flat.
class Surface extends StatelessWidget {
  final Widget child;
  final EdgeInsets pad;
  final VoidCallback? onTap;
  final Color? color;
  final int elevation;
  final String? semanticLabel;

  /// The card's ground. Ignored with a [color]. Null takes the nearest
  /// [PanelScope], else [PanelTone.subtle].
  final PanelTone? tone;

  const Surface({
    super.key,
    required this.child,
    this.pad = const EdgeInsets.all(S.x5),
    this.onTap,
    this.color,
    this.elevation = 1,
    this.semanticLabel,
    this.tone,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: Container(
        width: double.infinity,
        padding: pad,
        decoration: color != null || elevation == 0
            ? BoxDecoration(
                color: color ?? p.card,
                borderRadius: R.rCard,
                boxShadow: p.el(elevation),
              )
            : panelDecoration(c, tone: tone ?? PanelScope.of(c)),
        child: child,
      ),
    );
  }
}

/// Full-width section. Whitespace separates concepts, not borders.
class Section extends StatelessWidget {
  final bool wrapTitle;
  final String title;
  final String? action;
  final Widget child;
  final VoidCallback? onAction;

  const Section(
    this.title,
    this.child, {
    super.key,
    this.action,
    this.onAction,
    this.wrapTitle = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(S.x1, S.x8, S.x1, S.x3),
          child: Row(
            // spaceBetween owns the gap, so the action sits on the right edge
            // however short the title is. Previously the title was Expanded
            // and the action Flexible — both default to flex: 1, so they split
            // the row 50/50 and the action started at the midpoint instead of
            // being anchored. Making the action a plain child fixes the anchor
            // but overflows on a long title, so the TITLE is the half that
            // gives: Flexible, two lines, ellipsised.
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  title,
                  style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                  maxLines: wrapTitle ? null : 2,
                  overflow: wrapTitle
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                ),
              ),
              if (action != null)
                Flexible(child: TextAction(action!, onAction)),
            ],
          ),
        ),
        child,
      ],
    );
  }
}

// ══════════════════ A · SIGNAL ══════════════════
/// One number. Glanceable. Lives in grids.
class SignalCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label, value, unit, sub;

  final VoidCallback? onTap;

  /// A small dial in the header row's slack — steps is the only caller today,
  /// showing progress toward its goal without a second card.
  final Widget? trailing;

  const SignalCard(
    this.icon,
    this.color,
    this.label,
    this.value, {
    super.key,
    this.unit = '',
    this.sub = '',
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final semantic = '$label, $value ${uiText(c, unit)}'.trim();
    return Surface(
      onTap: onTap,
      semanticLabel: semantic,
      pad: const EdgeInsets.all(S.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: I.md, color: p.ink3),
              const SizedBox(width: S.x2),
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: F.caps.copyWith(color: p.ink),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: S.x3),
          Numeral(value, unit: unit, style: F.n24),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: S.x1),
            Text(
              sub,
              style: F.cap.copyWith(color: p.ink3),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

// ══════════════════ B · PROGRESS ══════════════════
/// Something moving toward a goal. Current → target.
class ProgressCard extends StatelessWidget {
  final String label, value, target;
  final double frac;
  final Color color;
  final IconData? icon;

  const ProgressCard(
    this.label,
    this.value,
    this.target,
    this.frac,
    this.color, {
    super.key,
    this.icon,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final amount = Wrap(
      spacing: S.x2,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        Text(value,
            style: F.num(F.body).copyWith(color: p.ink, fontWeight: FontWeight.w700)),
        Text(target,
            style: F.num(F.cap).copyWith(color: p.ink3, fontWeight: FontWeight.w600)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Label and amount share a line until the text scale makes that a choice
        // between truncating a measurement and growing the card. `1h 38m / of
        // 2h 00m` overflowed by 262 px at 3× — and by 105 px with the golden's
        // own two-character fixture, which is how it shipped.
        if (bigText(c))
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icon != null) ...[
                    iconOf(icon!, size: I.md, color: p.ink3),
                    const SizedBox(width: S.x2),
                  ],
                  Expanded(
                    child: Text(label.toUpperCase(),
                        style: F.caps.copyWith(color: p.ink)),
                  ),
                ],
              ),
              const SizedBox(height: S.x1),
              amount,
            ],
          )
        else
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: I.md, color: p.ink3),
                const SizedBox(width: S.x2),
              ],
              Expanded(
                child: Text(label.toUpperCase(),
                    style: F.caps.copyWith(color: p.ink)),
              ),
              amount,
            ],
          ),
        const SizedBox(height: S.x2),
        _Bar(frac: frac, color: color),
      ],
    );
  }
}

/// The one progress bar. Everything with a fraction uses it.
class _Bar extends StatelessWidget {
  final double frac;
  final Color color;
  const _Bar({required this.frac, required this.color});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ClipRRect(
      borderRadius: R.rPill,
      child: LinearProgressIndicator(
        value: frac.clamp(0, 1),
        minHeight: S.x2,
        backgroundColor: p.ink.withValues(alpha: .12),
        valueColor: AlwaysStoppedAnimation(color),
      ),
    );
  }
}

// ══════════════════ C · TREND ══════════════════
/// Something changing. Value → context → direction.
///
/// Given a [band] and the [latest] reading it is the shared trend header: the
/// value, a word ("Normal for you" / "Above usual" / "Below usual"), an arrow,
/// the difference from usual, and a sparkline drawn over the band on an axis
/// scaled to it, so a calm month looks calm. Without one it is the plain card:
/// [delta] and [window] as the caller wrote them.
///
/// With [dayOf], pressing and holding the sparkline reads the day under the
/// finger in place of [window]; a tap still opens [onTap].
class TrendCard extends StatefulWidget {
  final String label, value, unit, delta, window;
  final bool up;

  /// Whether the move is good news — or NULL when there is nothing to compare
  /// against. Null draws no arrow and passes no judgement: the card states
  /// [delta] as the caller wrote it ("no baseline") and stops there. Unused
  /// when a [band] is given; the band decides.
  final bool? good;

  /// DENSE — see [MetricRow.series].
  final List<double?> series;
  final Color color;
  final VoidCallback? onTap;

  /// Your usual range. Non-null switches the card to the verdict header.
  final UsualRange? band;

  /// The reading judged against [band] — the number [value] prints.
  final double? latest;

  /// Null for a metric with no better direction.
  final bool? higherBetter;

  /// How a raw number in this metric prints, without its unit.
  final String Function(double)? format;

  /// The day a series slot stands for, for the press-and-hold readout.
  final String Function(int slot)? dayOf;

  const TrendCard(
    this.label,
    this.value,
    this.unit,
    this.delta,
    this.window,
    this.series,
    this.color, {
    super.key,
    this.up = false,
    this.good = true,
    this.onTap,
    this.band,
    this.latest,
    this.higherBetter = true,
    this.format,
    this.dayOf,
  });

  @override
  State<TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<TrendCard> {
  int? _held;

  String _fmt(double v) => widget.format?.call(v) ?? axisFixedOrInt(v);

  @override
  Widget build(BuildContext c) {
    final w = widget;
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final displayUnit = uiText(c, w.unit);
    final u = displayUnit.isEmpty ? '' : ' $displayUnit';
    final band = w.latest == null ? null : w.band;
    final side = band?.side(w.latest!);
    final verdictDetail = band == null
        ? ''
        : vsUsualText(
            l,
            '${signed(w.latest! - band.usual, _fmt((w.latest! - band.usual).abs()))}$u',
            '${_fmt(band.usual)}$u',
          );
    final j = band == null ? w.good : null;
    // The arrow says which WAY, the colour says whether that is good news, and
    // those are independent: "HRV down" and "resting heart rate down" draw the
    // same arrow in different hues. Hue alone is not a channel, so the reading
    // goes in the label too.
    //
    // With no baseline there is no way and no news — an arrow and a hue would
    // both be inventions, so neither is drawn and the label says nothing about
    // better or worse.
    final dir = p.on(deltaTone(j));
    final judgement = band != null
        ? '${usualWord(l, side!)}, $verdictDetail'
        : (j == null
            ? ''
            : uiText(c, j ? 'an improvement' : 'worse than usual'));
    final change = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (j != null) ...[
          DeltaTriangle(up: w.up, color: dir, size: S.x3),
          const SizedBox(width: S.x1),
        ],
        Text(
          w.delta,
          style: F.cap.copyWith(
              color: j == null ? p.ink3 : (j ? p.ink : dir), fontWeight: FontWeight.w600),
        ),
      ],
    );
    final held = _held;
    final heldValue =
        held == null || held >= w.series.length ? null : w.series[held];
    final small = held == null || w.dayOf == null
        ? w.window
        : '${w.dayOf!(held)} · ${heldValue == null ? (l?.metricDetailNoRecordLabel ?? 'No record') : '${_fmt(heldValue)}$u'}';

    final vals = [
      for (final v in w.series)
        if (v != null && v.isFinite) v,
    ];
    final axis = band?.axis(vals, format: _fmt);
    // Every line metric is drawn in the strain blue, sleep in the sleep blue
    // (DESIGN.md §13).
    final ink = w.color == C.dialSleep || w.color == C.dialSleep
        ? C.dialSleep
        : C.dialStrain;
    Widget plot = Stack(fit: StackFit.expand, children: [
      if (band != null && axis != null)
        BandLayer(band, axis, p.wash(w.color)),
      CustomPaint(
        size: Size.infinite,
        // No `dotInk` when there is no band: `dots` is off then, and the
        // knockout colour is only ever read inside the head-dot branch.
        painter: LineChart(w.series, ink,
            fill: false,
            dots: band != null,
            dotInk: p.card,
            axis: axis,
            selectedX: held == null || w.series.length < 2
                ? null
                : held / (w.series.length - 1)),
      ),
    ]);
    if (w.dayOf != null && w.series.length > 1) {
      // Excluded from semantics: the card's own label carries the summary and
      // the card is a button into the metric screen, whose chart is the
      // screen-reader slider.
      plot = ExcludeSemantics(
        child: Scrubber(
          hold: true,
          value: held == null ? null : held / (w.series.length - 1),
          step: 1 / (w.series.length - 1),
          label: w.label,
          describe: (v) => '',
          onChanged: (v) => setState(
              () => _held = (v * (w.series.length - 1)).round()),
          onEnd: () => setState(() => _held = null),
          child: plot,
        ),
      );
    }

    return Surface(
      onTap: w.onTap,
      semanticLabel:
          '${w.label}, ${w.value} $displayUnit${band == null && w.delta.isNotEmpty ? ', ${w.delta}' : ''} ${w.window}${judgement.isEmpty ? '' : ', $judgement'}'
              .trim(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(w.label.toUpperCase(), style: F.caps.copyWith(color: p.ink)),
          const SizedBox(height: S.x2),
          // A realistic value — `7h 42m`, not the two characters the golden used
          // to pass on — pushed the delta and its arrow clean off the card: 202 px
          // at 2×, 458 at 3×. Above the restack point the change moves to its own
          // run rather than off the edge.
          if (bigText(c))
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: S.x2,
              runSpacing: S.x1,
              children: [
                Text(w.value, style: F.n34.copyWith(color: p.ink)),
                Text(displayUnit,
                    style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
                if (band == null) change,
              ],
            )
          else
            // The reading and its unit take whatever the change leaves. A
            // `Spacer` beside two `Flexible`s is a third flex peer: it split the
            // free width three ways, so `7h 42m` read `7h …` with the row mostly
            // empty. The change is capped instead, at 40 % of the row.
            LayoutBuilder(
              builder: (c, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            w.value,
                            style: F.n34.copyWith(color: p.ink),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: S.x1),
                        Text(displayUnit,
                            style: F.head.copyWith(
                                color: p.ink, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  if (band == null)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          if (j != null) ...[
                            DeltaTriangle(up: w.up, color: dir, size: S.x3),
                            const SizedBox(width: S.x1),
                          ],
                          Flexible(
                            child: Text(
                              w.delta,
                              style: F.cap.copyWith(
                                color: j == null ? p.ink3 : (j ? p.ink : dir),
                                fontWeight: FontWeight.w700,
                              ),
                              textAlign: TextAlign.end,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (band != null) ...[
            const SizedBox(height: S.x1),
            ReadingVerdict(
              side: side!,
              detail: verdictDetail,
              higherBetter: w.higherBetter,
            ),
          ],
          const SizedBox(height: S.x1),
          Text(small, style: F.cap.copyWith(color: p.ink3)),
          const SizedBox(height: S.x4),
          SizedBox(height: 64, child: plot),
        ],
      ),
    );
  }
}

// ══════════════════ COLOUR ON EXPLANATIONS ══════════════════

/// A card washed in [accent] from its top-left corner: what an explanation or
/// something noticed sits on.
BoxDecoration washCard(Color accent, Color base) => BoxDecoration(
  borderRadius: R.rXl,
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color.alphaBlend(accent.withValues(alpha: .26), base),
      Color.alphaBlend(accent.withValues(alpha: .05), base),
    ],
  ),
);

/// A washed card's glyph, in a filled disc of its colour.
Widget accentDisc(BuildContext c, Color accent, IconData icon) {
  final p = P.of(c);
  final fill = p.fill(accent);
  return Container(
    width: S.x8,
    height: S.x8,
    decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
    child: Icon(icon, size: I.md, color: p.inkOn(fill)),
  );
}

/// The colour and glyph of what a ⓘ explanation is about, from its title.
({Color color, IconData icon}) infoAccent(String title) {
  final t = title.toLowerCase();
  bool has(List<String> words) => words.any(t.contains);
  if (has(['sleep', 'nap', 'bed', 'wake', 'alarm'])) {
    return (color: C.trendRem, icon: LucideIcons.moon);
  }
  if (has(['stress'])) return (color: C.stressHigh, icon: LucideIcons.activity);
  if (has(['strain', 'strength', 'status', 'load'])) {
    return (color: C.dialStrain, icon: LucideIcons.flame);
  }
  if (has(['recovery', 'readiness', 'hrv', 'variability'])) {
    return (color: C.recGreen, icon: LucideIcons.batteryCharging);
  }
  if (has(['heart'])) return (color: C.recRed, icon: LucideIcons.heartPulse);
  if (has(['energy'])) return (color: C.recYellow, icon: LucideIcons.zap);
  if (has(['age'])) return (color: AC.coach, icon: LucideIcons.hourglass);
  return (color: C.dialStrain, icon: LucideIcons.info);
}

/// An explanation's sentences, one point each; its own line breaks hold too.
List<String> infoPoints(String body) => [
  for (final line in body.split('\n'))
    for (final s in line.split(RegExp(r'(?<=[.!?])\s+(?=[A-Z0-9])')))
      if (s.trim().isNotEmpty) s.trim(),
];

/// What a ⓘ opens on: the first sentence on its subject's colour, the rest as
/// short points marked in it. [note] is a last, quieter line.
class InfoSheetBody extends StatelessWidget {
  final String title, body, note;

  /// Null takes both from [title] ([infoAccent]).
  final ({Color color, IconData icon})? accent;

  const InfoSheetBody(
    this.title,
    this.body, {
    super.key,
    this.note = '',
    this.accent,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final a = accent ?? infoAccent(title);
    final points = infoPoints(body);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (points.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(S.x4),
            decoration: washCard(a.color, p.card),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                accentDisc(c, a.color, a.icon),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Text(
                    points.first,
                    style: F.body.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        for (final point in points.skip(1))
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x3, 0, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: S.x2),
                  child: Container(
                    width: S.x2,
                    height: S.x2,
                    decoration: BoxDecoration(
                      color: a.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Text(
                    point,
                    style: F.body.copyWith(color: p.ink2, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
        if (note.isNotEmpty) ...[
          const SizedBox(height: S.x4),
          Text(note, style: F.cap.copyWith(color: p.ink3, height: 1.4)),
        ],
      ],
    );
  }
}

/// Opens a ⓘ explanation in a sheet.
void showInfoSheet(
  BuildContext c,
  String title,
  String body, {
  String note = '',
  ({Color color, IconData icon})? accent,
}) => AppSheet.show<void>(
  c,
  title: title,
  child: InfoSheetBody(title, body, note: note, accent: accent),
);

// ══════════════════ D · INSIGHT ══════════════════
/// Something the system noticed. Recommendation → reason → action.
class InsightCard extends StatelessWidget {
  final String headline, reason, action;

  /// Null is the coach's own mark ([CoachMark]): the system noticed it.
  final IconData? icon;
  final Color color;
  final VoidCallback? onTap;

  const InsightCard(
    this.headline,
    this.reason, {
    super.key,
    this.action = '',
    this.icon,
    this.color = C.dialStrain,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      onTap: onTap,
      semanticLabel: '$headline. $reason',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: S.half),
                child: icon == null
                    ? CoachMark(size: I.md, color: p.on(color))
                    : Icon(icon, size: I.md, color: p.on(color)),
              ),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: F.body.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: S.x1),
                    Text(
                      reason,
                      style: F.cap.copyWith(color: p.ink2, height: 1.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (action.isNotEmpty) ...[
            const SizedBox(height: S.x2),
            Padding(
              padding: const EdgeInsets.only(left: S.x8),
              child: _Cta(action, p.ink),
            ),
          ],
        ],
      ),
    );
  }
}

/// The "do the thing →" affordance. Always a label plus an arrow, never an
/// arrow alone.
class _Cta extends StatelessWidget {
  final String label;
  final Color color;

  const _Cta(this.label, this.color);

  @override
  Widget build(BuildContext c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(
          label.toUpperCase(),
          style: F.caps.copyWith(color: color),
        ),
      ),
      const SizedBox(width: S.x2),
      Icon(LucideIcons.chevronRight, size: I.sm, color: color),
    ],
  );
}

// ══════════════════ E · ACTION ══════════════════
/// Something the user should do.
class ActionCard extends StatelessWidget {
  final String title, meta, cta;

  /// Null is the coach's mark ([CoachMark]): the coach will do the thing.
  final IconData? icon;
  final Color color;
  final VoidCallback? onTap;

  const ActionCard(
    this.title,
    this.meta,
    this.cta,
    this.icon,
    this.color, {
    super.key,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final wide = bigText(c);
    // The CTA is never Flexible: it is a button label, and a clipped one reads
    // as a different word. Below the restack point it wins the row against the
    // title, which is the right loser; above it, it takes its own line.
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
      decoration: BoxDecoration(
          color: p.ink.withValues(alpha: .09), borderRadius: R.rLg),
      child: Text(cta.toUpperCase(), style: F.caps.copyWith(color: p.ink)),
    );
    final head = Row(
      children: [
        icon == null
            ? CoachMark(size: I.lg, color: p.on(color))
            : Icon(icon, size: I.lg, color: p.on(color)),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: F.body.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(meta, style: F.cap.copyWith(color: p.ink3)),
            ],
          ),
        ),
        if (!wide) ...[const SizedBox(width: S.x3), badge],
      ],
    );
    return Surface(
      onTap: onTap,
      semanticLabel: '$title. $meta. $cta',
      child: !wide
          ? head
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                head,
                const SizedBox(height: S.x3),
                Align(alignment: Alignment.centerLeft, child: badge),
              ],
            ),
    );
  }
}

// ══════════════════ F · STATUS ══════════════════

/// How much of the window a gap has to swallow before it is allowed to be the
/// reason. An hour: a radio hiccup or a shower is not why a night went
/// unscored, and offering one as the cause is the false diagnosis with an
/// unactionable fix that costs more trust than the bare absence did.
///
/// The WINDOW does the rest of the work — it decides WHERE a gap has to fall,
/// which is the part that separates "on the charger all night" from "took it
/// off at lunch". A proportional gate on top of it reads well and is wrong:
/// the night window is deliberately wide enough to hold any bedtime, so a
/// third of it is nearly five hours, and the ordinary three-hour charge that
/// really did cost the night would be thrown away for being too short.
const int _kGapMinSec = 60 * 60;

/// THE MEASURED REASON A METRIC IS MISSING, when the wear record holds one.
///
/// [wear] is one or two `getDayWear` maps — two when the window crosses
/// midnight, because a night's gap starts on the evening BEFORE the day it is
/// filed under. Touching off-stretches are joined across that seam first, or a
/// band off from 11:20 PM to 2:14 AM would be two sub-threshold gaps meeting at
/// midnight instead of the one three-hour hole it was.
///
/// Each map's `segments` are `{on, start, end, len_min}`
/// over the OBSERVABLE day, so the leading and trailing holes are on the list
/// too — a night whose records begin at 9 am really does carry its 00:00–09:00
/// gap. Reads as a wear MEASUREMENT only when the key is there: an ABSENT
/// `segments` is "we never looked", and `[]` from an older bundle is not
/// "the band was never off your wrist" either, so both return null.
///
/// [fromSec]/[toSec] are the window the missing metric was read from. The gap
/// has to be the one that plausibly explains THAT window — a hole at 3 pm says
/// nothing about a night — and when none does, this returns null and the caller
/// says nothing extra rather than reaching for the nearest gap it can find.
String? wearGapWhy(
  List<Map<String, dynamic>?> wear, {
  required int fromSec,
  required int toSec,
}) {
  if (toSec <= fromSec) return null;
  final off = <List<int>>[];
  for (final w in wear) {
    final segs = w?['segments'];
    if (segs is! List) continue;
    for (final s in segs) {
      if (s is! Map || s['on'] != false) continue;
      final a = (s['start'] as num?)?.toInt(), b = (s['end'] as num?)?.toInt();
      if (a != null && b != null && b > a) off.add([a, b]);
    }
  }
  if (off.isEmpty) return null;
  off.sort((x, y) => x[0].compareTo(y[0]));
  final joined = <List<int>>[off.first];
  for (final o in off.skip(1)) {
    if (o[0] <= joined.last[1]) {
      joined.last[1] = math.max(joined.last[1], o[1]);
    } else {
      joined.add(o);
    }
  }
  int? bestStart, bestEnd;
  var best = 0;
  for (final o in joined) {
    final overlap = math.min<int>(o[1], toSec) - math.max<int>(o[0], fromSec);
    if (overlap < _kGapMinSec || overlap <= best) continue;
    best = overlap;
    bestStart = o[0];
    bestEnd = o[1];
  }
  if (bestStart == null || bestEnd == null) return null;
  // The stretch's OWN bounds, not the part of it inside the window: the gap is
  // a thing that happened, and clipping it to the question would report a
  // shorter absence than the one that was measured.
  return 'Your band was off your wrist ${_clock(bestStart)} – '
      '${_clock(bestEnd)}.';
}

String _clock(int epochSec) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
  return formatMinuteOfDay(d.hour * 60 + d.minute);
}

/// Something unavailable or uncertain. WHAT is missing → WHY → WHAT FIXES IT.
///
/// This is the only correct rendering of an absent metric anywhere in the app.
/// Never an error, never a bare dash, never a zero.
class StatusCard extends StatelessWidget {
  final String what, why, fix;
  /// An [IconData] or a [DeviceGlyph].
  final Object icon;
  final VoidCallback? onFix;

  /// Replaces the [icon] glyph — a small spinner in place of a static icon is
  /// the whole difference between "this is missing" and "this is happening",
  /// and the rest of the card (title, body, fix) is identical either way.
  final Widget? leading;

  const StatusCard(
    this.what,
    this.why, {
    super.key,
    this.fix = '',
    this.icon = LucideIcons.circleHelp,
    this.onFix,
    this.leading,
  });

  /// Build straight from an abstention — turns the metric's own note into the
  /// honest three-part copy instead of a dash. Returns null when [m] actually
  /// has a value.
  ///
  /// THE PIPELINE'S REASON OUTRANKS THE SCREEN'S. [why] is a sentence written
  /// into a widget by someone who never saw the day, so it is the FALLBACK, not
  /// the answer: whenever the metric came back carrying a reason of its own,
  /// that reason is what renders. And when there is neither — no note, no
  /// [why] — the card says it does not know. It used to say "No measurement
  /// covering this period", which is a cause, and it was printed on days with
  /// 89 % wear and a scored night.
  /// [gap] is a MEASURED reason from the wear record — see [wearGapWhy]. It
  /// ranks between the two existing sources, which is the only place it can
  /// honestly sit: the pipeline saw the day and keeps the first sentence, so a
  /// gap is ADDED to it, while a [why] written into a widget by someone who
  /// never saw the day is replaced by the thing that was measured. Null gap
  /// leaves every existing card byte-identical.
  static StatusCard? forMetric(
    String what,
    Metric? m, {
    String unit = 'nights',
    String why = '',
    String? gap,
    VoidCallback? onFix,
  }) {
    if (m != null && !m.isEmpty) return null;
    final need = needMessageFromNote(m?.note, unit: unit);
    // A need_baseline note is rendered as the FIX ("Need 3 more nights"), so
    // its why stays the generic one — every other note is the why itself.
    final told = need == null ? whyFromNote(m?.note) : null;
    return StatusCard(
      what,
      told != null
          ? (gap == null ? told : '$told $gap')
          : gap ??
              (why.isNotEmpty
                  ? why
                  : need != null
                      ? 'Not enough history yet to know what normal looks like for you.'
                      : 'Nothing recorded says why this is missing.'),
      fix: need ?? '',
      onFix: onFix,
    );
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    // An action button is a promise, so the fix is a BUTTON only when it can
    // be pressed. Advice with nothing behind it stays text, without an arrow.
    final button = fix.isNotEmpty && onFix != null;
    final said =
        '${uiText(c, what)}. ${presentationText(l, why)}. ${presentationText(l, fix)}'
            .trim();
    return Semantics(
      container: true,
      // With a button the button speaks for the fix; the card says the rest.
      label: button ? '${uiText(c, what)}. ${presentationText(l, why)}' : said,
      // The info strip: the device cards' slate gradient, an "i", the title in
      // white and the reason in grey (the blue strip went, 2026-12-04). What
      // is missing leads in bold, why follows; the fix is the strip's second
      // action under it, an outlined button.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
                horizontal: S.x4, vertical: S.x4),
            decoration: BoxDecoration(
              borderRadius: ST.r,
              border: Border.all(color: DV.edge, width: .8),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [IB.groundTop, IB.ground],
              ),
            ),
            child: ExcludeSemantics(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: S.x6,
                  child: leading ??
                      Text('i',
                          textAlign: TextAlign.center,
                          style: F.body.copyWith(
                              color: P.of(c).ink2, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(uiText(c, what),
                            style: F.cap.copyWith(
                                color: P.of(c).ink,
                                fontWeight: FontWeight.w700,
                                height: 1.4)),
                        if (why.isNotEmpty)
                          Text(presentationText(l, why),
                              style: F.cap.copyWith(color: P.of(c).ink3, height: 1.4)),
                        // Advice with nothing to press: caps under the reason.
                        if (fix.isNotEmpty && !button) ...[
                          const SizedBox(height: S.x2),
                          Text(presentationText(l, fix).toUpperCase(),
                              style: F.caps.copyWith(
                                  color: P.of(c).ink2, fontWeight: FontWeight.w700)),
                        ],
                      ]),
                ),
              ]),
            ),
          ),
          if (button) ...[
            const SizedBox(height: S.x4),
            BigButton(presentationText(l, fix), outline: true, onTap: onFix),
          ],
        ],
      ),
    );
  }
}

/// A small circular icon chip: [icon] on a quiet round ground, the leading
/// mark of cards and rows. [neutral] draws it in muted ink instead of the
/// accent — the absent and status cases, where colour would claim a value.
class IconChip extends StatelessWidget {
  /// An [IconData] or a [DeviceGlyph]; null for the coach's mark.
  final Object? icon;
  final Color color;
  final Color? ground;
  final bool neutral;

  const IconChip(Object this.icon, this.color,
      {super.key, this.ground, this.neutral = false});

  /// The coach's mark ([CoachMark]) in the chip.
  const IconChip.coach(this.color,
      {super.key, this.ground, this.neutral = false})
      : icon = null;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      width: S.x8,
      height: S.x8,
      alignment: Alignment.center,
      decoration:
          BoxDecoration(shape: BoxShape.circle, color: ground ?? p.card2),
      child: icon == null
          ? CoachMark(size: I.sm, color: neutral ? p.ink2 : p.on(color))
          : iconOf(icon!, size: I.sm, color: neutral ? p.ink2 : p.on(color)),
    );
  }
}

// ══════════════════ G · DEEP DIVE ══════════════════
/// A gateway into serious data.
class DeepDiveCard extends StatelessWidget {
  final String label, value, unit, cta;
  final Widget? preview;
  final Color color;
  final VoidCallback? onTap;

  const DeepDiveCard(
    this.label,
    this.value,
    this.unit,
    this.cta,
    this.color, {
    super.key,
    this.preview,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      onTap: onTap,
      semanticLabel: '$label, $value ${uiText(c, unit)}. $cta',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Same restack as TrendCard, for the same reason: `7h 42m` beside a
          // full-width label overflowed by 184 px at 3×.
          if (bigText(c))
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label.toUpperCase(), style: F.caps.copyWith(color: p.ink)),
                const SizedBox(height: S.x1),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: S.x1,
                  children: [
                    Text(value, style: F.n24.copyWith(color: p.ink)),
                    Text(uiText(c, unit), style: F.cap.copyWith(color: p.ink3)),
                  ],
                ),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Same 50/50 split as above: Expanded and Flexible are both
                // flex: 1, so the reading started at the midpoint. Both
                // shrinkable with spaceBetween owning the gap anchors it.
                Flexible(
                  child: Text(
                    label.toUpperCase(),
                    style: F.caps.copyWith(color: p.ink),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: S.x2),
                Flexible(
                  child: Text(
                    value,
                    style: F.n24.copyWith(color: p.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: S.x1),
                Text(uiText(c, unit), style: F.cap.copyWith(color: p.ink3)),
              ],
            ),
          if (preview != null) ...[const SizedBox(height: S.x3), preview!],
          const SizedBox(height: S.x3),
          _Cta(cta, p.ink),
        ],
      ),
    );
  }
}

// ══════════════════ ROWS — for lists, not cards ══════════════════

/// Which way is good news for THIS metric.
///
/// Resting heart rate falling is good, HRV rising is good, and skin
/// temperature moving is neither — it is a deviation signal, and calling a
/// rise "worse" would be a claim this project does not make. Metrics with no
/// settled direction get [neither] and an arrow with no hue: the direction is
/// still stated, the judgement is not invented.
enum Rising { good, bad, neither }

/// Which way a series is going, or null when there is no basis for saying.
enum Trend { rising, falling, steady }

/// The direction of the newest few days against the ones before them.
///
/// THE RULE, so it is one rule and not a feeling: the mean of the newest 3
/// recorded values against the mean of up to 14 before them, and the move
/// only counts as a direction if it clears HALF A STANDARD DEVIATION of that
/// baseline (Cohen's small effect, 1988). Inside that, a day-to-day wobble
/// and a trend look identical, and an arrow would be pointing at a coin flip
/// — so it reads [Trend.steady].
///
/// Null is a different answer from steady: fewer than 3 + 4 recorded values
/// is not a weak comparison, it is no comparison, and the row draws nothing
/// rather than a flat arrow that would read as a measured "no change".
///
/// A baseline with zero spread (a quantized series that really did sit still)
/// does NOT abstain — any move off it is a real move. Abstaining on a zero
/// spread is the readiness bug this codebase has already paid for once.
Trend? trendOf(List<double?> series) {
  final v = [
    for (final x in series)
      if (x != null && x.isFinite) x,
  ];
  const recentN = 3, baseMax = 14, baseMin = 4;
  if (v.length < recentN + baseMin) return null;
  double mean(Iterable<double> l) =>
      l.fold<double>(0, (a, b) => a + b) / l.length;
  final recent = v.sublist(v.length - recentN);
  final base = v.sublist(
      math.max(0, v.length - recentN - baseMax), v.length - recentN);
  final mb = mean(base);
  final delta = mean(recent) - mb;
  final sd = math.sqrt(
      base.map((x) => (x - mb) * (x - mb)).fold<double>(0, (a, b) => a + b) /
          (base.length - 1));
  if (delta.abs() <= 0.5 * sd) return Trend.steady;
  return delta > 0 ? Trend.rising : Trend.falling;
}

/// Whether this move is good news — hue only, never direction.
///
/// Steady is not good or bad news, and a metric with no settled direction has
/// no news at all: both draw in ink.
Color _trendHue(P p, Trend trend, Rising rising) {
  if (trend == Trend.steady) return p.ink3;
  if (rising == Rising.neither) return deltaTone(null);
  return deltaTone((trend == Trend.rising) == (rising == Rising.good));
}

/// What the arrow says, in words, for the screen reader — including the case
/// where there is no arrow, so an empty slot is not a silent hole.
String _trendWord(Trend? t) => switch (t) {
      Trend.rising => 'trending up',
      Trend.falling => 'trending down',
      Trend.steady => 'steady',
      null => 'no trend yet, not enough days recorded',
    };

/// A metric in a list: name → value → trend.
class MetricRow extends StatelessWidget {
  /// An [IconData] or a [DeviceGlyph].
  final Object icon;
  final Color color;
  final String name, sub, value, unit;

  /// DENSE — one slot per calendar day, `null` for a day with no record. A
  /// compacted list draws a gap as continuity.
  ///
  /// Read for a DIRECTION, not drawn: the trailing slot used to hold a 52 pt
  /// sparkline, which at that size showed a shape nobody could read a number
  /// off. See [trendOf] for what counts as a direction.
  final List<double?> series;

  /// Which way is good news here. Defaults to [Rising.neither] — a caller that
  /// has not said gets a direction and no judgement, never a guess.
  final Rising rising;

  final String? status;
  final VoidCallback? onTap;

  const MetricRow(
    this.icon,
    this.color,
    this.name,
    this.value, {
    super.key,
    this.sub = '',
    this.unit = '',
    this.series = const [],
    this.rising = Rising.neither,
    this.status,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final displayUnit = uiText(c, unit);
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name.toUpperCase(),
          style: F.caps.copyWith(color: p.ink),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (sub.isNotEmpty) Text(sub, style: F.cap.copyWith(color: p.ink3)),
      ],
    );
    final amount = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        // NOT Flexible. Sharing the row's flex with the name gave the value
        // a quarter of the width and no more, so 'Respiratory rate' shipped
        // reading `1… br/min` — a truncated measurement, which this row is
        // supposed to never do. It is the name that gives way now.
        Text(
          value,
          style: F.n24.copyWith(color: p.ink),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (unit.isNotEmpty) ...[
          const SizedBox(width: S.x1),
          Text(displayUnit, style: F.cap.copyWith(color: p.ink3)),
        ],
      ],
    );
    // `status` is a word — 'ON TRACK' needs 92 pt at 1.0× and was being
    // silently clipped inside a 52 pt box before any scaling at all — so it
    // gets measured space rather than the arrow's fixed slot.
    final trend = trendOf(series);
    // NO ARROW AND NO EXPLANATION IN THE ROW: a metric with too little history
    // has nothing to say here, and a horizontal arrow would say "no change",
    // which is a measurement it has not made. The reason goes to the screen
    // reader and the row stays quiet — see [_trendWord].
    final trailing = status != null
        ? Text(
            status!.toUpperCase(),
            style: F.caps.copyWith(color: p.ink, fontWeight: FontWeight.w800),
            textAlign: TextAlign.end,
          )
        : trend == null
        ? const SizedBox.shrink()
        // THE SHAPE CARRIES THE DIRECTION and the hue only carries the
        // judgement, because roughly one man in twelve cannot read the hue at
        // all. Green/orange is the pair TrendCard already spends on this
        // judgement — red in this system is the heart's category colour, not a
        // verdict.
        : trend == Trend.steady
            ? Icon(LucideIcons.minus,
                size: I.sm, color: _trendHue(p, trend, rising))
            : DeltaTriangle(
                up: trend == Trend.rising,
                size: S.x2 + S.half,
                color: _trendHue(p, trend, rising));
    return Pressable(
      onTap: onTap,
      // WHAT THE ROW SHOWS IS WHAT IT SAYS. `status` REPLACES the arrow in the
      // trailing slot, so announcing the trend under it described a glyph that
      // is not on screen — a row reading 'ON TRACK' told a screen reader
      // 'trending up'.
      semanticLabel:
          '$name, $value $displayUnit ${status ?? uiText(c, _trendWord(trend))}'
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim(),
      child: Container(
        // The 64 pt list row: tall enough to read as a row in a
        // grouped list, and never shorter at any text size.
        constraints: const BoxConstraints(minHeight: S.x16),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(vertical: S.x2),
        child: bigText(c)
            // A dense row cannot stay one line at accessibility sizes without
            // truncating the measurement, and a truncated measurement is worse
            // than a taller row.
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  iconOf(icon, size: I.md, color: p.ink3),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        const SizedBox(height: S.x1),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: S.x3,
                          runSpacing: S.x1,
                          // A measurement shrinks rather than overflows or
                          // truncates at accessibility sizes.
                          children: [
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: amount),
                            trailing,
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              )
            // THE ROW RULE, and it holds for every label→value row in the app:
            // the name is the only flexible part, so the measurement keeps its
            // natural width and every row in a list ends on one right edge.
            // Two flex children split the width by ratio instead, which left
            // each value block starting and ending at its own x — a column of
            // readings that did not read as a column.
            : Row(
                children: [
                  iconOf(icon, size: I.md, color: p.ink3),
                  const SizedBox(width: S.x3),
                  Expanded(child: title),
                  const SizedBox(width: S.x2),
                  amount,
                  const SizedBox(width: S.x3),
                  trailing,
                ],
              ),
      ),
    );
  }
}

/// Related numbers that belong on one line, not in four cards.
class InlineMetrics extends StatelessWidget {
  final List<(String, String, Color)> items;
  const InlineMetrics(this.items, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(
      children: [
        for (final (i, e) in items.indexed)
          Expanded(
            // A gutter between columns. Without it a value scaled to fill its
            // slot ran straight into the next one — "13.4 br/min-26.40" read
            // as a single negative number on the sleep scrub card.
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                  end: i < items.length - 1 ? S.x3 : 0),
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.$1.toUpperCase(),
                    style: F.over.copyWith(
                        color: p.ink3,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4)),
                const SizedBox(height: S.x1),
                // scaleDown, NOT ellipsis. These are measurements sharing
                // one row, so the slot is a third of a card and a two-digit
                // fixture fits where a real one does not: at 2x text the
                // journey summary printed '+642…' and '−618…' where the
                // numbers are +642 m and −618 m. A shrunk measurement is
                // still the measurement; a truncated one is a different
                // number.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    e.$2,
                    style: F.n24.copyWith(color: p.ink),
                    maxLines: 1,
                  ),
                ),
              ],
            ),
            ),
          ),
      ],
    );
  }
}

// ══════════════════ BEHAVIOURAL RULES ══════════════════

/// Recommendation → reason → action. Never a recommendation on its own; an
/// instruction the user cannot audit is an instruction they stop trusting.
class Recommendation extends StatelessWidget {
  final String rec, reason, action;
  final Color color;
  final VoidCallback? onTap;

  const Recommendation(
    this.rec,
    this.reason,
    this.action, {
    super.key,
    this.color = C.optimal,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$rec. $reason. $action',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rec,
              style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          const SizedBox(height: S.x2),
          Text(reason, style: F.body.copyWith(color: p.ink2, height: 1.5)),
          const SizedBox(height: S.x3),
          // The card is the button; this is its label, so it takes no tap
          // of its own.
          TextAction(action, null, icon: LucideIcons.arrowRight),
        ],
      ),
    );
  }
}

/// Current → target → the rate that connects them.
class GoalTrajectory extends StatelessWidget {
  final String label, current, target, rate;
  final double frac;
  final Color color;

  /// Which way the rate points. Purely presentational — the caller knows
  /// whether its own metric going down is good news.
  final bool rateDown;

  const GoalTrajectory(
    this.label,
    this.current,
    this.target,
    this.rate,
    this.frac,
    this.color, {
    super.key,
    this.rateDown = true,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = p.on(color);
    return Surface(
      semanticLabel:
          AppLocalizations.of(
            c,
          )?.supplementGoalSemantic(label, current, target, rate) ??
          '$label, $current toward $target. $rate',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: F.caps.copyWith(color: p.ink)),
          const SizedBox(height: S.x3),
          // Wrap, not Row: at large text scales the goal label drops to its own
          // line rather than pushing the number off the card. A truncated
          // measurement is worse than a taller card.
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: S.x3,
            runSpacing: S.x1,
            children: [
              Text(current, style: F.n34.copyWith(color: p.ink)),
              Text(
                AppLocalizations.of(c)?.supplementGoalValue(target) ??
                    'Goal $target',
                style: F.cap.copyWith(color: p.ink3),
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          _Bar(frac: frac, color: color),
          const SizedBox(height: S.x2),
          Row(
            children: [
              Icon(
                rateDown ? LucideIcons.trendingDown : LucideIcons.trendingUp,
                size: I.sm,
                color: ink,
              ),
              const SizedBox(width: S.x1),
              Flexible(
                child: Text(rate, style: F.cap.copyWith(color: ink)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Consistency, never a streak. "18 of 24 days" cannot reset to zero, so a
/// missed day costs a day rather than costing everything.
class Consistency extends StatelessWidget {
  final int have, of;
  final String label;
  final Color color;

  /// What the segments COUNT. Days for a habit, doses for a medication — the
  /// adherence card fed this a dose count while the widget printed "of N days"
  /// and drew one segment per day, so 10 of 14 doses read as 10 of 14 days.
  final String unit;

  const Consistency(this.have, this.of, this.label, this.color,
      {super.key, this.unit = 'days'});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final n = of <= 0 ? 0 : of;
    return Semantics(
      label:
          '${presentationText(AppLocalizations.of(c), '$have of $n $unit')}. $label',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: S.x1,
            children: [
              Text('$have', style: F.n24.copyWith(color: p.ink)),
              Text(
                consistencyOf(AppLocalizations.of(c), n, unit),
                style: F.cap.copyWith(color: p.ink3),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          // One circle per counted unit, filled blue or left empty — the
          // "this week" dot row. Never a streak: a gap is one empty dot.
          LayoutBuilder(builder: (_, box) {
            final gap = n > 14 ? S.x1 / 2 : S.x2;
            final d = n == 0
                ? 0.0
                : math.min(S.x6, (box.maxWidth - gap * (n - 1)) / n);
            return Row(
              children: [
                for (var i = 0; i < n; i++)
                  Container(
                    margin: EdgeInsets.only(right: i == n - 1 ? 0 : gap),
                    width: d,
                    height: d,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < have
                          ? C.dialStrain
                          : p.ink.withValues(alpha: .09),
                    ),
                  ),
              ],
            );
          }),
          const SizedBox(height: S.x2),
          Text(label, style: F.cap.copyWith(color: p.ink3)),
        ],
      ),
    );
  }
}

// ══════════════════ FORM INPUT ══════════════════

/// What a typed number actually was. THREE answers, not two.
///
/// Every form in the app folded "nothing typed" and "cannot read that" into
/// the same null and then saved: a weight typed as "78 kg" cleared the stored
/// weight, an energy typed as "1,200" turned a costed meal into an uncosted
/// occasion, and a lab value with its unit on it dropped the whole result —
/// each of them under a screen that closed as if it had saved.
///
/// Nothing here guesses. "1,5" is 1.5 to half of Europe and 15 to the other
/// half, so it is [bad] and the user is asked, never averaged into a number
/// they did not type.
class Typed {
  const Typed._(this.value, this.bad);

  /// The parsed number, or null when the field was left blank.
  final double? value;

  /// Something was typed and it is not a number. Never save one of these.
  final bool bad;

  bool get blank => value == null && !bad;

  static Typed of(String text) {
    final s = text.trim();
    if (s.isEmpty) return const Typed._(null, false);
    final v = double.tryParse(s);
    // tryParse accepts "Infinity"/"-Infinity"/"NaN" and overflows huge
    // literals ("1e400") to infinity — none of those are a real number.
    return v == null || !v.isFinite
        ? const Typed._(null, true)
        : Typed._(v, false);
  }
}

/// Say what could not be read, naming the fields. One line, no ceremony —
/// the point is that the form stops instead of saving a hole.
void sayUnreadable(BuildContext c, List<String> fields) {
  if (fields.isEmpty) return;
  ScaffoldMessenger.of(c).showSnackBar(
    SnackBar(
      content: Text(
        fields.length == 1
            ? AppLocalizations.of(
                    c,
                  )?.supplementUnreadableField(fields.first) ??
                  '${fields.first} is not a number. Nothing was saved.'
            : AppLocalizations.of(
                    c,
                  )?.supplementUnreadableFields(fields.join(', ')) ??
                  '${fields.join(', ')} are not numbers. Nothing was saved.',
      ),
    ),
  );
}

/// The one destructive confirm. Names what goes and what stays, and there is
/// no undo behind any caller of it.
///
/// On-system rather than an `AlertDialog`: this package bans `fontSize:` and
/// `Colors.white` in its own tests and a Material dialog smuggles both in.
Future<bool> confirmRemove(
  BuildContext c, {
  required String title,
  required String body,
  String remove = 'Remove',
  String keep = 'Cancel',
}) async {
  final ok = await showAppDialog<bool>(
    c,
    builder: (s) => AppDialog(
      title: title,
      body: body,
      destructive: uiText(s, remove),
      secondary: uiText(s, keep),
      onChoice: (d) => Navigator.of(s).pop(d == DialogChoice.destructive),
    ),
  );
  return ok == true;
}

// ══════════════════ CHROME ══════════════════

/// Contextual sub-navigation inside a domain. Never a bottom tab — the bottom
/// bar has five destinations and will not grow a sixth.
class SubTabs extends StatefulWidget {
  final List<String> items;
  final int index;
  final ValueChanged<int> onTap;
  /// No longer drawn: the active pill is monochrome, so
  /// volt stays the action colour. Kept so the 13 call sites still compile.
  final Color color;

  /// Indices that are shown but not tappable — a device that physically cannot
  /// supply this metric (final-plan §6.3). Drawn, because an option that
  /// silently is not there is the thing users hunt for; untappable, because
  /// there is nothing behind it.
  final Set<int> disabled;

  const SubTabs(
    this.items,
    this.index,
    this.onTap, {
    super.key,
    this.color = C.optimal,
    this.disabled = const {},
  });

  @override
  State<SubTabs> createState() => _SubTabsState();
}

class _SubTabsState extends State<SubTabs> {
  final _keys = <int, GlobalKey>{};
  final _scroll = ScrollController();

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final selected = _keys[widget.index]?.currentContext?.findRenderObject();
      if (selected != null) {
        final viewport = RenderAbstractViewport.maybeOf(selected);
        if (viewport == null) return;
        final position = _scroll.position;
        final offset = viewport
            .getOffsetToReveal(selected, 0.4, axis: Axis.horizontal)
            .offset
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        _scroll.jumpTo(offset);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reveal();
  }

  @override
  void didUpdateWidget(SubTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index || oldWidget.items != widget.items) {
      _reveal();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final items = widget.items;
    final index = widget.index;
    final disabled = widget.disabled;
    return Container(
      height: MediaQuery.textScalerOf(c).scale(S.tap) + S.x2,
      padding: const EdgeInsets.all(S.x1),
      decoration: BoxDecoration(
        color: Color.alphaBlend(C.char.withValues(alpha: .5), p.bg),
        borderRadius: R.rXl,
      ),
      // The fifth tab is off the edge on every phone we ship to — at 360 pt
      // it is entirely off-screen in both tab sets, and above 1.0x text every
      // set overflows even a 430 pt screen. ScrollHint draws nothing at all
      // while the row fits, and scales with how much is left to scroll.
      child: ScrollHint(
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: S.x10),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                Builder(
                  builder: (_) {
                    final off = disabled.contains(i);
                    final on = i == index && !off;
                    return Pressable(
                      key: _keys.putIfAbsent(i, () => GlobalKey()),
                      onTap: off ? null : () => widget.onTap(i),
                      // `Pressable` drops `Semantics(button: true)` when `onTap` is
                      // null, so without this a screen reader announced a disabled
                      // pill exactly like a working one.
                      semanticLabel: off
                          ? (AppLocalizations.of(
                                  c,
                                )?.supplementUnavailable(items[i]) ??
                                '${items[i]}, unavailable')
                          : null,
                      child: AnimatedContainer(
                        duration: motion(c, Motion.base),
                        constraints: const BoxConstraints(minWidth: S.tap),
                        padding: const EdgeInsets.symmetric(horizontal: S.x4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          // THREE STATES, THREE LOOKS. A disabled pill used to compute
                          // `on == false` and render exactly like a selectable-but-
                          // unselected one — transparent, same ink — so the user
                          // tapped it and nothing happened. An inert `card2` slot
                          // reads as filled-but-dead against both the accent wash of
                          // the active pill and the empty ground of a live one, and
                          // `ink3` is solved for 4.5:1 ON `card2` (see theme.dart), so
                          // this cue costs no contrast the way dimming would.
                  // The chosen one is lifted out of the track as a card; a
                  // disabled one is struck through by its muted ink alone.
                  color: on ? p.card : const Color(0x00000000),
                  borderRadius: R.rLg,
                ),
                child: Text(
                  items[i].toUpperCase(),
                  maxLines: 1,
                  style: F.caps.copyWith(
                    color: on
                        ? p.ink
                        : (off ? p.ink3.withValues(alpha: .45) : p.ink3),
                  ),
                ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ScreenTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const ScreenTitle(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x1, S.x2, S.x1, S.x3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: F.t1.copyWith(color: p.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}


/// Words never take the mint green ([C.optimal]): a mark (an icon, a bar, a
/// triangle) may, the words beside it read in plain ink. [ink] is what the
/// words would otherwise have been.
Color textInk(P p, Color accent, Color ink) =>
    accent == C.optimal ? p.ink : ink;
/// A small labelled chip. Status, tag, category.
/// "Confirmed": the band said it has the alarm. A deep green tile, the seal
/// check in mint and the word in white (mint is never on words).
class ConfirmedBadge extends StatelessWidget {
  final String text;
  const ConfirmedBadge({super.key, this.text = 'Confirmed'});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Semantics(
      label: text,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: S.x2 + S.x1, vertical: S.x1),
        decoration: BoxDecoration(
          color: Color.alphaBlend(C.optimal.withValues(alpha: .2), p.bg),
          borderRadius: R.rMd,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(LucideIcons.badgeCheck, size: I.sm, color: C.optimal),
          const SizedBox(width: S.x1 + S.half),
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(
                    color: p.ink, fontWeight: FontWeight.w700)),
          ),
        ]),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  final bool wrap;
  const Pill(this.text, this.color, {super.key, this.icon, this.wrap = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = p.on(color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x1),
      decoration: BoxDecoration(color: p.wash(color), borderRadius: R.rSm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: I.sm, color: ink),
            const SizedBox(width: S.x1),
          ],
          Flexible(
            child: Text(
              text,
              style: F.cap.copyWith(
                  color: textInk(p, color, ink), fontWeight: FontWeight.w700),
              maxLines: wrap ? null : 1,
              overflow: wrap ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// The commitment button: a 56 pt pill with a tracked capital label. Primary
/// is the ink pill (white on the dark page, char on cream) with page-coloured
/// type; a [color] other than the old green makes it a hue fill instead (the
/// strain-blue START pill). [soft] is the secondary form, a faint ink ground.
/// [tone] gives [ButtonTone.inverse] and [ButtonTone.danger] (red type on the
/// faint ground). [round] makes it the icon-only 56 pt circle; [label] is
/// then what a screen reader says.
class BigButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? color;
  final bool soft;
  final ButtonTone tone;
  final bool round;

  /// The size for a button that sits inside a card beside other actions: 40
  /// tall, as wide as its label, the caps type of a text action. The full
  /// pill stays the one primary action of a page.
  final bool compact;

  /// A [compact] button that fills the width it is given (a share of a row of
  /// buttons) instead of hugging its label.
  final bool fill;

  /// Shows a small spinner in place of [icon] (work in progress).
  final bool busy;

  /// The coach's mark ([CoachMark]) in place of [icon]: the coach does it.
  final bool coach;

  /// One of our own [Glyph]s in place of [icon].
  final GlyphKind? mark;

  /// The reference's second action ("Retry", "Need help?", "Got it"): no
  /// fill, a white rim, white caps.
  final bool outline;

  /// A 48 tall full-width button with the small caps label, for a pair of
  /// actions side by side (a popup's Close and Share). Same rounded rectangle.
  final bool slim;
  final VoidCallback? onTap;

  const BigButton(
    this.label, {
    super.key,
    this.icon,
    this.mark,
    this.coach = false,
    this.color,
    this.soft = false,
    this.busy = false,
    this.onTap,
    this.tone = ButtonTone.standard,
    this.round = false,
    this.compact = false,
    this.fill = false,
    this.outline = false,
    this.slim = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final hue = color;
    // The old green default meant "the primary"; it is the ink pill now.
    final primary = hue == null || hue == C.optimal || hue == C.volt || hue == C.white;
    final faint = p.ink.withValues(alpha: .09);
    final (Color ground, Color ink) = switch (tone) {
      _ when outline => (const Color(0x00000000), p.ink),
      ButtonTone.inverse => (p.inverse, p.onInverse),
      ButtonTone.danger => (C.danger, C.white),
      _ when soft => (faint, p.ink),
      _ when primary => (p.ink, p.bg),
      _ => (p.fill(hue), p.inkOn(p.fill(hue))),
    };
    final glyph = busy
        ? SizedBox.square(
            dimension: I.sm,
            child: CircularProgressIndicator(strokeWidth: 2, color: ink))
        : coach
            ? CoachMark(size: I.md, color: ink)
            : mark != null
                ? Glyph(mark!, size: I.md, color: ink)
                : icon == null
                    ? null
                    : Icon(icon, size: I.md, color: ink);
    if (round) {
      return Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          width: S.x12 + S.x2,
          height: S.x12 + S.x2,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: ground),
          child: glyph,
        ),
      );
    }
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        // A minimum, never a fixed height — at accessibility text sizes the
        // label is taller than 56 and a fixed box would clip it.
        constraints:
            BoxConstraints(
                minHeight: compact ? S.x10 : (slim ? S.x12 : S.x12 + S.x2)),
        width: compact && !fill ? null : double.infinity,
        padding: compact
            ? EdgeInsets.symmetric(
                horizontal: fill ? S.x2 : S.x4, vertical: S.x2)
            : EdgeInsets.symmetric(
                horizontal: slim ? S.x3 : S.x5, vertical: slim ? S.x2 : S.x3),
        alignment: compact && !fill ? null : Alignment.center,
        decoration: BoxDecoration(
            color: ground,
            borderRadius: compact ? R.rMd : R.rButton,
            border: outline ? Border.all(color: p.ink, width: S.half) : null),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (glyph != null) ...[glyph, const SizedBox(width: S.x2)],
            Flexible(
              child: _fitLabel(
                compact,
                Text(
                  label.toUpperCase(),
                  style: (compact || slim ? F.caps : F.body).copyWith(
                      color: ink,
                      fontWeight: FontWeight.w800,
                      letterSpacing: compact ? .8 : (slim ? 1.2 : 1.4)),
                  textAlign: TextAlign.center,
                  maxLines: compact ? 1 : 2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A message that something went wrong: a small red mark and the words in
/// plain ink. The words are never red (see [C.danger]).
class ErrorLine extends StatelessWidget {
  final String text;
  const ErrorLine(this.text, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: S.half),
          child: Icon(LucideIcons.circleAlert, size: I.sm, color: C.danger),
        ),
        const SizedBox(width: S.x2),
        Expanded(
          child: Text(text, style: F.cap.copyWith(color: p.ink, height: 1.4)),
        ),
      ],
    );
  }
}

/// A compact button sits beside others in a space that is not its own, and a
/// label that does not fit used to break MID-WORD ("CONFIR / M"). One line,
/// scaled down to fit, never broken.
Widget _fitLabel(bool compact, Text label) =>
    compact ? FittedBox(fit: BoxFit.scaleDown, child: label) : label;

// ══════════════════ CHART FRAME ══════════════════
/// Everything a chart needs in order to be read: what it is, what it is
/// measured in, what the heights mean, what the colours mean, and what the
/// horizontal axis covers.
///
/// A painter draws a shape. The shape is only information once something says
/// `bpm` next to it and puts a `56` beside a gridline, and until this existed
/// lib/ui2 drew forty charts and printed neither. The rules it enforces:
///
///   • THE UNIT IS ALWAYS IN THE HEADER. Not in a caption under the card, not
///     implied by the metric name. [unit] is required, and there is no variant
///     without it.
///   • THE LABELS AND THE CURVE SHARE ONE [AxisSpec]. Pass the same instance to
///     [yAxis] and to the painter (`LineChart(d, colour, axis: spec)`). The
///     frame prints [AxisSpec.format] at each gridline and the painter maps
///     values through [AxisSpec.t], so they cannot disagree. A painter left to
///     auto-scale is a chart whose gridlines are decoration.
///   • ABSENCE IS NOT AN EMPTY AXIS. Pass [empty] — normally `const NoData()` —
///     when there is no series. The frame keeps the title and the unit and
///     drops the axis entirely, because an axis with nothing on it reads as a
///     measurement of zero.
///   • MORE THAN ONE COLOUR MEANS A [legend]. `Hypnogram.legend` and
///     `IntervalLadder.legend` are derived from the painters' own palettes — pass those rather than
///     retyping them, so a recolour can never orphan its key.
///
/// [xLabels] are laid out first-flush-left, last-flush-right and the rest
/// centred, on cells that line up with the data: with three labels they mark
/// the start, middle and end of what is actually drawn. They must describe the
/// range on screen — a fixed `['30 days ago', '15', 'Today']` under a
/// seven-day window is worse than no labels at all.
class ChartFrame extends StatelessWidget {
  final String title;

  /// `bpm`, `ms`, `min`, `°`. Always rendered.
  final String unit;

  /// The painter, normally a `CustomPaint(size: Size.infinite, painter: …)`.
  final Widget child;

  /// Plot height in logical pixels. Text scale does not stretch it; the tick
  /// labels thin themselves instead (see the note in `build`).
  final double height;

  final AxisSpec? yAxis;
  final List<String> xLabels;
  final List<(String, Color)> legend;
  final String? footnote;

  /// The series behind [child], for the SPOKEN version of the chart. A painter
  /// is a picture and a picture has no screen-reader form, so before this a
  /// fully-specified frame read out its title, its unit and then the three bare
  /// axis tick numbers — and not one value from the data.
  ///
  /// Pass the same list the painter draws. The frame says the latest value,
  /// the range and which way it moved; it never reads thirty numbers aloud.
  /// Empty means the chart genuinely has no series to summarise (a hypnogram,
  /// a route), and the legend and x range carry it instead.
  final List<double?> series;

  /// Non-null means THERE IS NO DATA: rendered in place of the plot, axis and
  /// x-labels. `const NoData()` is the house form.
  final Widget? empty;

  /// Vertical marks at 0…1 across the plot. NOT data — a mark says the days
  /// either side of it are not strictly comparable, and the only thing that can
  /// say WHY is [footnote], which is also the mark's only screen-reader form.
  /// Pass one without the other and the picture gains a line nobody can read.
  ///
  /// Drawn dotted, in the axis's own muted ink, so it can never be mistaken for
  /// a measured line. It does not take taps.
  final List<double> xMarks;

  /// Your usual range, drawn behind [child] on [yAxis] and spoken as part of
  /// the summary. Ignored without a [yAxis]: a band needs the scale it sits on.
  /// Build the axis with [UsualRange.axis] so the band is always on screen.
  final UsualRange? band;

  /// The band's ink. Defaults to a wash of the muted ink.
  final Color? bandColor;

  /// What the finger is on, while a scrub is down: shown in the header in
  /// place of the [unit], in full ink. Null at rest.
  final String? reading;

  const ChartFrame({
    super.key,
    required this.title,
    required this.unit,
    required this.child,
    this.height = 120,
    this.yAxis,
    this.xLabels = const [],
    this.legend = const [],
    this.footnote,
    this.empty,
    this.series = const [],
    this.xMarks = const [],
    this.band,
    this.bandColor,
    this.reading,
  });

  /// Width and height of [s] as it will actually be laid out — including the
  /// user's text scale. Estimating this from a character count is how axis
  /// gutters end up clipping `7h 30m` at 2× on exactly the devices whose
  /// owners chose 2× because they need it.
  static Size _measure(String s, TextStyle st, TextScaler sc, TextDirection d) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: st),
      textDirection: d,
      textScaler: sc,
      maxLines: 1,
    )..layout();
    return tp.size;
  }

  /// The chart in a sentence: what it ends on, what it spanned, and which way
  /// it went. Null when there is nothing to say.
  ///
  /// A summary, deliberately — not a reading of the series. Thirty numbers read
  /// aloud is the same non-information as a picture, and a screen reader cannot
  /// skim. The shape and the extremes are what a sighted glance takes from it,
  /// so they are what this says.
  String? _spoken(BuildContext c) {
    final l = AppLocalizations.of(c);
    // No plot, nothing to summarise. The [empty] child says why in the
    // caller's own words and is left in the tree to say it — a 'No data' here
    // would be a second, blunter announcement of the same absence.
    if (empty != null) return null;
    final v = [
      for (final x in series)
        if (x != null && x.isFinite) x,
    ];
    if (v.isEmpty) return null;
    final fmt = yAxis?.format ?? axisFixedOrInt;
    var lo = v.first, hi = v.first;
    for (final x in v) {
      if (x < lo) lo = x;
      if (x > hi) hi = x;
    }
    final last = v.last;
    // No unit here: the sentence has already said "measured in $unit", and a
    // formatter like [axisHm] writes its own — which is how this read out
    // "Latest 7h 42m min".
    final parts = [
      l?.supplementChartLatest(presentationText(l, fmt(last))) ??
          'Latest ${fmt(last)}',
    ];
    if (v.length > 1) {
      if (hi > lo) {
        parts.add(
          l?.supplementChartRange(
                presentationText(l, fmt(lo)),
                presentationText(l, fmt(hi)),
              ) ??
              'ranging ${fmt(lo)} to ${fmt(hi)}',
        );
      }
      final delta = last - v.first;
      // A move smaller than a twentieth of the range is not a direction.
      final noise = (hi - lo) / 20;
      parts.add(
        delta.abs() <= noise
            ? l?.supplementChartSteady(v.length) ??
                  'roughly level across ${v.length} readings'
            : l?.supplementChartChange(
                    uiText(c, delta > 0 ? 'up' : 'down'),
                    presentationText(l, fmt(delta.abs())),
                    v.length,
                  ) ??
                  '${delta > 0 ? 'up' : 'down'} ${fmt(delta.abs())} '
                  'across ${v.length} readings',
      );
    }
    return parts.join(', ');
  }

  Widget _header(BuildContext c, P p, bool stacked) {
    final name = Text(
      title.toUpperCase(),
      style: F.caps.copyWith(color: p.ink),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final measure = reading != null
        ? Text(
            reading!,
            style: F.num(F.cap).copyWith(color: p.ink, fontWeight: FontWeight.w700),
          )
        : Text(
            uiText(c, unit),
            style: F.num(F.cap).copyWith(color: p.ink3, fontWeight: FontWeight.w600),
          );
    if (!stacked) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: name),
          const SizedBox(width: S.x2),
          measure,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [name, measure],
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final scaler = MediaQuery.textScalerOf(c);
    final dir = Directionality.of(c);
    // ink3 is the muted token that is *solved* to 4.5:1 on every surface — the
    // axis is the smallest type on the card, so it gets the floor, not a
    // lighter grey chosen by eye.
    final tick = F.num(F.over).copyWith(color: p.ink3, fontWeight: FontWeight.w600);

    final a = empty == null ? yAxis : null;
    var labels = const <String>[];
    var gutter = 0.0, lineH = 0.0;
    if (a != null) {
      lineH = _measure('0', tick, scaler, dir).height;
      // At 2× text a 120 pt plot fits three labels; a 60 pt one fits two. Thin
      // the LABELS rather than the axis — min and max are unchanged, so the
      // curve keeps the exact scale the caller pinned and the remaining
      // gridlines still sit on real values.
      final fits = (height / (lineH * 1.35)).floor();
      final n = a.ticks.clamp(2, fits < 2 ? 2 : fits);
      labels = [
        for (final v in AxisSpec(
          min: a.min,
          max: a.max,
          ticks: n,
          format: a.format,
        ).tickValues)
          a.format(v),
      ];
      for (final s in labels) {
        final w = _measure(s, tick, scaler, dir).width;
        if (w > gutter) gutter = w;
      }
    }
    final inset = a == null ? 0.0 : gutter + S.x2;

    return Semantics(
      container: true,
      // Keeps `child` as its own node. Without it a container merges every
      // descendant into itself, so an interactive child's label is swallowed
      // by the frame's sentence and the control is unreachable — the same
      // outcome `excludeSemantics` had, by a different route.
      explicitChildNodes: true,
      // NOT `excludeSemantics: true`. That suppressed the bare axis ticks and
      // the doubled header — which was the point — but it deletes EVERY
      // descendant semantics node, and `child` is a descendant. On the sleep
      // screen the child is the `Scrubber`, so the one interactive control in
      // the chart vanished from the accessibility tree entirely. The
      // decoration is excluded piece by piece below instead, and `child` is
      // left reachable.
      label: [
        title,
        AppLocalizations.of(c)?.supplementMeasuredIn(uiText(c, unit)) ??
            'measured in $unit',
        ?_spoken(c),
        if (band != null && a != null)
          usualRangeText(
            AppLocalizations.of(c),
            presentationText(AppLocalizations.of(c), a.format(band!.lo)),
            presentationText(AppLocalizations.of(c), a.format(band!.hi)),
            '',
          ),
        if (xLabels.length > 1)
          AppLocalizations.of(
                c,
              )?.supplementChartFromTo(xLabels.first, xLabels.last) ??
              'from ${xLabels.first} to ${xLabels.last}',
        if (legend.isNotEmpty)
          AppLocalizations.of(c)?.supplementChartLegend(
                [for (final (l, _) in legend) l].join(', '),
              ) ??
              'Key: ${[for (final (l, _) in legend) l].join(', ')}',
        ?footnote,
      ].join('. '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── header: what it is, and what it is measured in ──
          // Title and unit share a line until the text scale makes that a
          // choice between truncating the title and dropping the unit — at
          // which point the unit moves under it. Neither is ever dropped.
          ExcludeSemantics(child: _header(c, p, scaler.scale(1) > 1.3)),
          const SizedBox(height: S.x3),

          // ── plot, or the honest absence of one ──
          if (empty != null)
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Center(child: empty),
            )
          else
            SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (a != null) ...[
                    // Tick numbers, spoken already as part of the frame's sentence.
                    ExcludeSemantics(
                      child: SizedBox(
                        width: gutter,
                        child: Stack(
                          children: [
                            for (var i = 0; i < labels.length; i++)
                              Positioned(
                                left: 0,
                                right: 0,
                                // Centred on its gridline, then clamped inside the
                                // plot so the top and bottom labels are not half cut.
                                top:
                                    (i / (labels.length - 1) * height -
                                            lineH / 2)
                                        .clamp(
                                          0.0,
                                          (height - lineH).clamp(0.0, height),
                                        ),
                                child: Text(
                                  labels[i],
                                  style: tick,
                                  textAlign: TextAlign.right,
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: S.x2),
                  ],
                  Expanded(
                    child: Stack(
                      children: [
                        if (a != null)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _Gridlines(labels.length, p.line),
                            ),
                          ),
                        if (band != null && a != null)
                          Positioned.fill(
                            child: BandLayer(
                              band!,
                              a,
                              bandColor ?? p.ink.withValues(alpha: .07),
                            ),
                          ),
                        Positioned.fill(child: child),
                        // Above the curve, because a fill would swallow it —
                        // and it never absorbs a pointer, so the scrub
                        // underneath still works.
                        if (xMarks.isNotEmpty)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _XMarks(xMarks, p.ink3),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

          // ── x axis ──
          if (empty == null && xLabels.isNotEmpty)
            ExcludeSemantics(
              child: Padding(
                padding: EdgeInsets.only(top: S.x1, left: inset),
                child: Row(
                  children: [
                    for (var i = 0; i < xLabels.length; i++)
                      Expanded(
                        child: Text(
                          xLabels[i],
                          style: tick,
                          textAlign: i == 0
                              ? TextAlign.start
                              : i == xLabels.length - 1
                              ? TextAlign.end
                              : TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ),

          // ── legend ──
          // The band gets a visible key of its own; it is spoken once
          // already, in the frame's label above.
          if (legend.isNotEmpty || (band != null && a != null))
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: S.x3),
                child: Wrap(
                  spacing: S.x3,
                  runSpacing: S.x1,
                  children: [
                    for (final (label, colour) in legend)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // The swatch is the mark's real colour so the two match.
                          Container(
                            width: S.x2 + S.half,
                            height: S.x2 + S.half,
                            decoration: BoxDecoration(
                                color: colour, borderRadius: R.rSm),
                          ),
                          const SizedBox(width: S.x2),
                          // Flexible, because `Wrap` hands each item the frame's full
                          // width and no more: a key like "Breathing (br/min)" is wider
                          // than a 390 pt card at 2× text and overflowed the item
                          // rather than wrapping inside it.
                          Flexible(
                              child: Text(label.toUpperCase(),
                                  style: F.over.copyWith(
                                      color: p.ink2, fontWeight: FontWeight.w700))),
                        ],
                      ),
                    if (band != null && a != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: S.x2 + S.half,
                            height: S.x2 + S.half,
                            decoration: BoxDecoration(
                              color: bandColor ?? p.ink.withValues(alpha: .12),
                              borderRadius: R.rSm,
                            ),
                          ),
                          const SizedBox(width: S.x2),
                          Flexible(
                            child: Text(
                              usualRangeText(
                                AppLocalizations.of(c),
                                presentationText(
                                    AppLocalizations.of(c), a.format(band!.lo)),
                                presentationText(
                                    AppLocalizations.of(c), a.format(band!.hi)),
                                '',
                              ),
                              style: tick,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),

          if (footnote != null)
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: S.x2),
                child: Text(footnote!, style: F.cap.copyWith(color: p.ink3)),
              ),
            ),
        ],
      ),
    );
  }
}

/// The horizontal rules behind a plot, at the same fractions [ChartFrame]
/// prints its labels — one count, passed to both, so they cannot drift.
class _Gridlines extends CustomPainter {
  final int n;
  final Color color;
  const _Gridlines(this.n, this.color);

  @override
  void paint(Canvas cv, Size s) {
    if (n < 2 || s.height <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var i = 0; i < n; i++) {
      // Inset half a stroke so the first and last rules are drawn, not clipped.
      final y = (i / (n - 1) * s.height).clamp(.5, s.height - .5);
      // Solid hairlines, as on every scrubbable chart.
      cv.drawLine(Offset(0, y), Offset(s.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _Gridlines o) => o.n != n || o.color != color;
}

/// A break in the x direction — where the days on one side were not produced
/// the same way as the days on the other. Dotted and hairline-thin: provenance
/// is worth seeing and is not worth alarming anybody about.
class _XMarks extends CustomPainter {
  final List<double> at;
  final Color color;
  const _XMarks(this.at, this.color);

  @override
  void paint(Canvas cv, Size s) {
    if (s.width <= 0 || s.height <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (final f in at) {
      final x = (f.clamp(0.0, 1.0) * s.width).clamp(.5, s.width - .5);
      for (var y = 0.0; y < s.height; y += 6) {
        final end = y + 3 > s.height ? s.height : y + 3;
        cv.drawLine(Offset(x, y), Offset(x, end), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _XMarks o) => o.color != color || o.at != at;
}

/// The body of an empty [ChartFrame]. Says what is missing in words.
///
/// This is not a replacement for [StatusCard] — a metric that has no value
/// still renders one, with its why and its fix. This is the smaller case: the
/// number exists, the SERIES behind the picture does not.
class NoData extends StatelessWidget {
  final String message;
  const NoData({super.key, this.message = 'No data yet'});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.chartLine, size: I.sm, color: p.ink3),
        const SizedBox(width: S.x2),
        Flexible(
          child: Text(
            message,
            style: F.cap.copyWith(color: p.ink3),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

/// The pushed-screen header. Back → title → one optional action.
class NavBar extends StatelessWidget {
  final String title;
  final String sub;
  final Widget? trailing;
  final VoidCallback? onBack;

  /// Width of the trailing slot. Only [ActivitySummary] widens it, to fit a
  /// share icon beside an edit-type one — every other caller keeps the
  /// one-icon default.
  final double trailingWidth;

  const NavBar(
    this.title, {
    super.key,
    this.sub = '',
    this.trailing,
    this.onBack,
    this.trailingWidth = S.x12,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: S.x16),
      child: Row(
        children: [
          // A bare chevron, no disc behind it, the tap target still 48 pt.
          Pressable(
            onTap: onBack ?? () => Navigator.maybePop(c),
            semanticLabel: AppLocalizations.of(c)?.supplementNavBack ?? 'Back',
            child: SizedBox(
              width: S.x12,
              height: S.x12,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Icon(LucideIcons.chevronLeft, size: I.xl, color: p.ink),
              ),
            ),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: F.caps.copyWith(color: p.ink),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    style: F.over.copyWith(color: p.ink3),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          SizedBox(
            width: trailingWidth,
            child: Align(alignment: Alignment.centerRight, child: trailing),
          ),
        ],
      ),
    );
  }
}

// ══════════════════ SIGNATURE COMPONENTS ══════════════════
//
// DESIGN.md §10. Each replaces a raw Material widget or an ad-hoc
// pattern that screens were drawing for themselves, or is one of the signature
// pieces (Glass, ScallopBadge, AuroraTile, StepPath). Every one is in the
// gallery, so the 3.1× and 44 pt sweeps cover it.

/// Which variant of a control. Not every control takes every tone:
/// [BigButton] takes [inverse] and [danger], [RoundIconButton] [glass] and
/// [inverse], [TextAction] [danger].
enum ButtonTone {
  standard,

  /// Black on cream / cream on char — the monochrome primary.
  inverse,

  /// Coral. Destructive or attention, never brand.
  danger,

  /// Frosted, for a control floating over imagery.
  glass,
}

/// A number and its unit, sitting on one baseline: `84 mg/dl`, `115 bpm`.
/// Every hero and card numeral goes through this so the unit is always the
/// same size, colour and distance from its number.
class Numeral extends StatelessWidget {
  final String value, unit;
  final TextStyle style;
  final Color? color;

  /// The unit's ink. Defaults to [P.ink3]; a numeral on a surface that is not
  /// the page (the cream ScallopBadge) passes its own.
  final Color? unitColor;

  const Numeral(this.value,
      {super.key,
      this.unit = '',
      this.style = F.n34,
      this.color,
      this.unitColor});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final big = (style.fontSize ?? 0) >= 34;
    final unitText = Text(
      uiText(c, unit),
      style: (big ? F.body : F.cap).copyWith(color: unitColor ?? p.ink3),
    );
    // At accessibility sizes a unit can be wider than half a card on its own
    // ("уд/мин" at 3.1x), so number and unit become a wrap: the unit drops
    // under the number instead of off the edge.
    if (bigText(c)) {
      return Wrap(
        spacing: S.x1,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          // A number that outgrows its box shrinks: cut short it would read
          // as a different number.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: style.copyWith(color: color ?? p.ink)),
          ),
          if (unit.isNotEmpty) unitText,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            value,
            style: style.copyWith(color: color ?? p.ink),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (unit.isNotEmpty) ...[const SizedBox(width: S.x1), unitText],
      ],
    );
  }
}

/// The text button. A label (and an optional trailing icon, usually an
/// arrow), in ink — or coral for [ButtonTone.danger]. Replaces Material's
/// `TextButton`.
class TextAction extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final ButtonTone tone;

  const TextAction(this.label, this.onTap,
      {super.key, this.icon, this.tone = ButtonTone.standard});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = p.ink;
    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.x1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label.toUpperCase(),
                style: F.caps.copyWith(color: ink),
              ),
            ),
            if (icon != null) ...[
              const SizedBox(width: S.x2),
              Icon(icon, size: I.md, color: ink),
            ],
          ],
        ),
      ),
    );
  }
}

/// An icon button: back, close, settings. A bare 24 pt glyph in a 48 pt
/// target (the reference's × and ‹ have no disc); [ButtonTone.inverse] and
/// [ButtonTone.glass] keep a disc for a control over imagery or on cream.
/// [semanticLabel] is required — the button has no text of its own.
class RoundIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String semanticLabel;
  final ButtonTone tone;

  const RoundIconButton(this.icon, this.onTap, this.semanticLabel,
      {super.key, this.tone = ButtonTone.standard});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final inverse = tone == ButtonTone.inverse;
    final ink = inverse ? p.onInverse : p.ink;
    final glyph = Icon(icon, size: I.lg, color: ink);
    const d = S.x12;
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: tone == ButtonTone.glass
          ? Glass(
              radius: R.rPill,
              child: SizedBox.square(dimension: d, child: Center(child: glyph)),
            )
          : Container(
              width: d,
              height: d,
              alignment: Alignment.center,
              decoration: inverse
                  ? BoxDecoration(shape: BoxShape.circle, color: p.inverse)
                  : null,
              child: glyph,
            ),
    );
  }
}

/// Frosted glass: a 24 px backdrop blur under the [P.glass] tint, with a
/// white hairline. BUDGETED: at most two on screen — the tab bar and
/// one overlay — and never inside a list item. Renders solid, with no
/// filter, under high contrast or [Perf.lowGlass].
class Glass extends StatelessWidget {
  final Widget child;
  final BorderRadius radius;

  const Glass({super.key, required this.child, this.radius = R.rXl});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final solid = Perf.lowGlass || MediaQuery.highContrastOf(c);
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: solid ? Color.alphaBlend(p.glass, p.bg) : p.glass,
        borderRadius: radius,
        // A white hairline catches light on char; on cream it would vanish,
        // so the page's own hairline draws the edge there.
        border: Border.all(
            color: C.white.withValues(alpha: .08)),
      ),
      child: child,
    );
    if (solid) return box;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: Fx.glassBlur, sigmaY: Fx.glassBlur),
        child: box,
      ),
    );
  }
}

/// The range segment: D / W / M / 6M over a dark track, the chosen one lifted
/// onto a [P.card] tile. The one switch for "which window am I looking at",
/// on Trend View, the strength trainer and every screen that pages a window.
class RangeSegments extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onTap;

  /// Null stretches to the space it is given; Trend View pins it so the
  /// readout beside it keeps a stable width.
  final double? width;

  /// The track's height and the labels' style; Trend View draws the switch a
  /// little lower and lighter than the strength trainer does.
  final double height;
  final TextStyle? labelStyle;

  const RangeSegments(this.labels, this.index, this.onTap,
      {super.key,
      this.width = S.x16 * 2.8,
      this.height = S.tap,
      this.labelStyle});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(C.char.withValues(alpha: .5), p.bg),
          borderRadius: R.rXl,
        ),
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: Pressable(
                  onTap: () => onTap(i),
                  semanticLabel: 'Show ${labels[i]}',
                  child: Padding(
                    padding: const EdgeInsets.all(S.x1),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: i == index
                          ? BoxDecoration(color: p.card, borderRadius: R.rLg)
                          : null,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          labels[i],
                          style: (labelStyle ?? F.caps)
                              .copyWith(color: i == index ? p.ink : p.ink3),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "‹ OCT 24 - OCT 30, 26 ›": which window the chart below is showing, and the
/// two steps either side of it. A null callback is the end of the road and
/// draws its chevron dead. Drawn 32 tall, touched over [S.tap].
class WindowPager extends StatelessWidget {
  final String label;
  final VoidCallback? onEarlier, onLater;

  /// The chevrons out at the ends of the space it is given, the label
  /// centred between them (the report's pill).
  final bool spread;

  /// The label's tracking; Trend View sets the date a little wider.
  final double tracking;

  const WindowPager(this.label,
      {super.key,
      this.onEarlier,
      this.onLater,
      this.spread = false,
      this.tracking = 1});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget step(bool left, VoidCallback? onTap) => Pressable(
          onTap: onTap,
          semanticLabel: left ? 'Earlier' : 'Later',
          child: SizedBox(
            width: S.x8 + S.x1,
            height: S.tap,
            child: Center(
              child: BoldChevron(
                left: left,
                color: onTap == null ? p.ink.withValues(alpha: .22) : p.ink,
                height: S.x4,
              ),
            ),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        step(true, onEarlier),
        Flexible(
          fit: spread ? FlexFit.tight : FlexFit.loose,
          child: Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: spread ? TextAlign.center : null,
            style: F.over.copyWith(
                color: p.ink,
                fontWeight: FontWeight.w800,
                letterSpacing: tracking),
          ),
        ),
        step(false, onLater),
      ],
    );
  }
}

/// The on/off control. Volt-green track with a dark thumb when on, the plain track
/// with a muted thumb when off. Built on Material's `Switch` so it keeps the
/// switch's semantics role and keyboard handling.
class AppSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  const AppSwitch(this.value, this.onChanged, {super.key, this.semanticLabel});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final on = p.fill(C.volt);
    return Semantics(
      label: semanticLabel,
      child: Switch(
        value: value,
        onChanged: onChanged,
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? on : p.track),
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? p.inkOn(on) : p.ink3),
        trackOutlineColor: const WidgetStatePropertyAll(Color(0x00000000)),
      ),
    );
  }
}

/// A text input. By default: the label above in caption ink, a filled recessed
/// field with no underline, and a 2 px ink ring when focused (never volt — volt
/// is not legible as an outline on cream). Replaces Material's `TextField` and
/// `TextFormField`, whose every option a screen used is here.
///
/// [bare] drops the box entirely, for a field that sits inside a container the
/// screen already drew — a search pill, the coach's composer. A bare field has
/// no label above it, so [semanticLabel] (or [label]) is what a screen reader
/// says.
class AppField extends StatelessWidget {
  final String label;
  final TextEditingController? controller;
  final String? initialValue, hint, errorText, helperText, semanticLabel;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged, onSubmitted;
  final int? minLines, maxLines, maxLength;
  final bool autofocus, obscure, enabled, autocorrect, enableSuggestions, bare;

  /// Type for the text itself. Defaults to [F.body]; a form row that reads as
  /// a value (a weight, a heart rate) passes [F.head].
  final TextStyle? textStyle;

  /// Where the text sits; a figure in a small box is centred.
  final TextAlign textAlign;

  /// Capitals the keyboard offers: words for a name.
  final TextCapitalization textCapitalization;

  /// Lets a screen move the caret here (the coach's "Other…" choice).
  final FocusNode? focusNode;

  const AppField({
    super.key,
    this.focusNode,
    this.label = '',
    this.controller,
    this.initialValue,
    this.hint,
    this.errorText,
    this.helperText,
    this.semanticLabel,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.autofocus = false,
    this.obscure = false,
    this.enabled = true,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.bare = false,
    this.textStyle,
    this.textAlign = TextAlign.start,
    this.textCapitalization = TextCapitalization.none,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    OutlineInputBorder ring(Color color, double w) => OutlineInputBorder(
          borderRadius: R.rMd,
          borderSide:
              w == 0 ? BorderSide.none : BorderSide(color: color, width: w),
        );
    final style = (textStyle ?? F.body).copyWith(color: p.ink);
    final named = semanticLabel ?? (label.isEmpty ? null : label);
    final input = TextFormField(
        focusNode: focusNode,
        controller: controller,
        initialValue: controller == null ? initialValue : null,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        textCapitalization: textCapitalization,
        onChanged: onChanged,
        onFieldSubmitted: onSubmitted,
        minLines: minLines,
        maxLines: obscure ? 1 : maxLines,
        maxLength: maxLength,
        autofocus: autofocus,
        obscureText: obscure,
        enabled: enabled,
        autocorrect: autocorrect,
        enableSuggestions: enableSuggestions,
        cursorColor: p.ink,
        style: style,
        textAlign: textAlign,
        decoration: bare
            ? InputDecoration.collapsed(
                hintText: hint,
                hintStyle: style.copyWith(color: p.ink3),
              )
            : InputDecoration(
                hintText: hint,
                hintStyle: style.copyWith(color: p.ink3),
                errorText: errorText,
                errorStyle: F.cap.copyWith(color: p.ink),
                helperText: helperText,
                helperStyle: F.cap.copyWith(color: p.ink3),
                counterText: maxLength == null ? null : '',
                filled: true,
                fillColor: p.card2,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: S.x4, vertical: S.x3),
                border: ring(p.ink, 0),
                enabledBorder: ring(p.ink, 0),
                disabledBorder: ring(p.ink, 0),
                focusedBorder: ring(p.ink, 2),
                errorBorder: ring(C.danger, 2),
                focusedErrorBorder: ring(C.danger, 2),
              ),
    );
    final field = named == null
        ? input
        : Semantics(label: named, textField: true, child: input);
    if (bare || label.isEmpty) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The field announces [label] itself; this is its picture.
        ExcludeSemantics(
            child: Text(label, style: F.cap.copyWith(color: p.ink2))),
        const SizedBox(height: S.x2),
        field,
      ],
    );
  }
}

/// The chooser every dropdown opens: a sheet with the [options] as tiles, the
/// [selected] one white, then Cancel and Confirm. Returns the index confirmed,
/// or null when it is cancelled or dismissed. [anchor] only supplies the
/// context; the sheet always rises from the bottom.
Future<int?> showChoiceMenu(
    BuildContext anchor, List<String> options, int selected,
    {String? title}) {
  return AppSheet.open<int>(
    anchor,
    bare: true,
    scroll: true,
    builder: (_) => _ChoiceSheet(options, selected, title),
  );
}

class _ChoiceSheet extends StatefulWidget {
  final List<String> options;
  final int selected;
  final String? title;
  const _ChoiceSheet(this.options, this.selected, this.title);

  @override
  State<_ChoiceSheet> createState() => _ChoiceSheetState();
}

class _ChoiceSheetState extends State<_ChoiceSheet> {
  late int _pick = widget.selected;

  @override
  Widget build(BuildContext c) => SheetFrame(children: [
        SheetHeading(widget.title ?? 'Choose one'),
        const SizedBox(height: SH.toOptions),
        for (var i = 0; i < widget.options.length; i++) ...[
          if (i > 0) const SizedBox(height: SH.optionGap),
          SheetTile(widget.options[i],
              selected: i == _pick, onTap: () => setState(() => _pick = i)),
        ],
        const SizedBox(height: SH.toButtons),
        SheetActions(
          cancel: 'Cancel',
          go: 'Confirm',
          onCancel: () => Navigator.of(c).pop(),
          onGo: _pick < 0 ? null : () => Navigator.of(c).pop(_pick),
        ),
      ]);
}

/// A labelled field that opens [showChoiceMenu]: the chosen option and a
/// chevron in a 44 tall field, the [label] over it as on [OsTextField].
class AppDropdown extends StatelessWidget {
  final String label;
  final List<String> options;

  /// The chosen option; -1 shows [hint] instead.
  final int index;
  final String hint;
  final ValueChanged<int>? onChanged;

  const AppDropdown(
      {super.key,
      required this.label,
      required this.options,
      required this.index,
      this.hint = 'Choose',
      this.onChanged});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final chosen = index >= 0 && index < options.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (label.isNotEmpty) ...[
        Text(label, style: F.cap.copyWith(color: p.ink2)),
        const SizedBox(height: S.x2),
      ],
      Builder(
        builder: (field) => Pressable(
          semanticLabel: chosen ? '$label, ${options[index]}' : label,
          onTap: onChanged == null
              ? null
              : () async {
                  final i = await showChoiceMenu(field, options, index, title: label.isEmpty ? null : label);
                  if (i != null && i != index) onChanged!(i);
                },
          child: Container(
            constraints: const BoxConstraints(minHeight: S.tap),
            padding: const EdgeInsets.symmetric(horizontal: S.x3),
            decoration: BoxDecoration(color: p.card2, borderRadius: R.rLg),
            child: Row(children: [
              Expanded(
                child: Text(chosen ? options[index] : hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.body.copyWith(
                        color: chosen ? p.ink : p.ink3,
                        fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: S.x2),
              Icon(LucideIcons.chevronDown, size: I.sm, color: p.ink2),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// The bottom sheet: card surface, [R.xxl] top corners, a grab handle, a
/// title, the content, then [actions] stacked full width. Open it with
/// [AppSheet.show], which gates the slide on reduced motion. Replaces direct
/// `showModalBottomSheet`.
class AppSheet extends StatelessWidget {
  final String? title;
  final Widget child;
  final List<Widget> actions;

  const AppSheet(
      {super.key, this.title, required this.child, this.actions = const []});

  /// Opens a sheet that builds its own content. Everything a sheet shares —
  /// the card ground, the [R.xxl] top corners, the reduced-motion gate — is
  /// decided here, so a screen passes only what is its own: [builder], and
  /// whether it [scroll]s (a keyboard, long text) or is [bare] (it is built
  /// from [SheetFrame] or [SheetGround] itself).
  static Future<T?> open<T>(BuildContext context,
          {required WidgetBuilder builder,
          bool scroll = false,
          bool bare = false,
          Color? scrim}) =>
      showModalBottomSheet<T>(
        context: context,
        isScrollControlled: scroll,
        barrierColor: scrim,
        sheetAnimationStyle: sheetMotion(context),
        backgroundColor: const Color(0x00000000),
        builder: bare ? builder : (c) => SheetGround(child: builder(c)),
      );

  /// A sheet or dialog title in sentence case: a caller that still passes
  /// capitals ("QUICK ACTIONS") reads "Quick actions".
  static String sentence(String t) {
    if (t.length < 4 || t != t.toUpperCase() || t == t.toLowerCase()) return t;
    final l = t.toLowerCase();
    return l[0].toUpperCase() + l.substring(1);
  }

  static Future<T?> show<T>(BuildContext context,
          {String? title,
          required Widget child,
          List<Widget> actions = const []}) =>
      showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: const Color(0x00000000),
        sheetAnimationStyle: sheetMotion(context),
        builder: (_) => AppSheet(title: title, actions: actions, child: child),
      );

  @override
  Widget build(BuildContext c) => SheetFrame(children: [
        if (title != null) SheetHeading(title!),
        SizedBox(height: title == null ? S.x3 : S.x4),
        child,
        if (actions.isNotEmpty) const SizedBox(height: SH.toButtons - S.x3),
        for (final a in actions) ...[const SizedBox(height: S.x3), a],
      ]);
}

/// Which button closed an [AppDialog].
enum DialogChoice { primary, secondary, destructive }

/// Opens [builder] as a popup in the one sheet style (the ground, handle and
/// corners come from the [SheetFrame] the builder returns, usually an
/// [AppDialog]) and hands back what it pops. Replaces `showDialog`.
Future<T?> showAppDialog<T>(BuildContext context,
        {required WidgetBuilder builder, bool dismissible = true}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      isDismissible: dismissible,
      enableDrag: dismissible,
      useSafeArea: true,
      backgroundColor: const Color(0x00000000),
      sheetAnimationStyle: sheetMotion(context),
      builder: builder,
    );

/// The popup: a title, a grey body line, [content] (any widget) and the
/// buttons, on the shared sheet ground. Name the buttons — [primary],
/// [destructive] and [secondary] — or hand [actions] over for a popup whose
/// buttons are its own. Cancel ([secondary], outlined) sits beside the one
/// action ([primary], or [destructive] with a red label) as equal halves; a
/// popup with just one button gets it full width; more than two stack.
/// [AppDialog.show] covers the common confirm and returns which button was
/// pressed, or null when dismissed. Replaces `AlertDialog`.
class AppDialog extends StatelessWidget {
  final String title, body;
  final Widget? content;
  final String? primary, secondary, destructive;
  final List<Widget> actions;

  /// Where a press of a named button goes. Defaults to closing the popup
  /// with the choice.
  final ValueChanged<DialogChoice>? onChoice;

  const AppDialog({
    super.key,
    required this.title,
    this.body = '',
    this.content,
    this.primary,
    this.secondary,
    this.destructive,
    this.actions = const [],
    this.onChoice,
  });

  static Future<DialogChoice?> show(BuildContext context,
          {required String title,
          String body = '',
          String? primary,
          String? secondary,
          String? destructive}) =>
      showAppDialog<DialogChoice>(
        context,
        builder: (_) => AppDialog(
          title: title,
          body: body,
          primary: primary,
          secondary: secondary,
          destructive: destructive,
        ),
      );

  @override
  Widget build(BuildContext c) {
    void pick(DialogChoice d) =>
        onChoice != null ? onChoice!(d) : Navigator.of(c).pop(d);
    final go = [
      if (primary != null) (primary!, DialogChoice.primary, false),
      if (destructive != null) (destructive!, DialogChoice.destructive, true),
    ];
    final paired = go.length == 1 && actions.isEmpty;
    final stacked = [
      if (!paired) ...[
        for (final g in go)
          SheetButton(g.$1, destructive: g.$3, onTap: () => pick(g.$2)),
        if (secondary != null)
          SheetButton(secondary!,
              outline: true, onTap: () => pick(DialogChoice.secondary)),
      ],
      ...actions,
    ];
    return SheetFrame(children: [
      SheetHeading(title, body: body),
      if (content != null) ...[
        const SizedBox(height: S.x4),
        content!,
      ],
      if (paired || stacked.isNotEmpty) const SizedBox(height: SH.toButtons),
      if (paired)
        SheetActions(
          cancel: secondary,
          go: go.first.$1,
          destructive: go.first.$3,
          onCancel: () => pick(DialogChoice.secondary),
          onGo: () => pick(go.first.$2),
        ),
      for (var i = 0; i < stacked.length; i++) ...[
        if (i > 0) const SizedBox(height: S.x3),
        stacked[i],
      ],
    ]);
  }
}

/// A card whose ground is a soft, grainy field of [hue]. ONE use only: the
/// Total sleep hero on the Sleep screen (DESIGN.md §6). Painted once and
/// cached; never animated. Do not put it anywhere else.
///
/// CONTRAST IS SOLVED FOR [P.ink] ONLY: the field's brightest point is
/// [P.aurora], the most of the hue the page ink still clears 4.5:1 on, so
/// every word in [child] is `p.ink`. The muted inks are NOT legible here —
/// `ink2`/`ink3` measure 1.6–2.6:1 on a dark peak — so hierarchy is size and
/// weight. [intensity] (0–1) only ever turns the field DOWN from there.
/// Like every hero it has no absent variant: a missing value is a
/// [StatusCard], not an empty tile.
class AuroraTile extends StatelessWidget {
  final Color hue;
  final Widget child;
  final double intensity;
  final VoidCallback? onTap;
  final String? semanticLabel;

  const AuroraTile({
    super.key,
    required this.hue,
    required this.child,
    this.intensity = 1,
    this.onTap,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final peak = Color.lerp(p.card, p.aurora(hue), intensity.clamp(0.0, 1.0))!;
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: ClipRRect(
        borderRadius: R.rXxl,
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: AuroraPainter(p.card, peak)),
              ),
            ),
            Positioned.fill(
              child: Opacity(
                opacity: Fx.grainOpacity,
                child: Image.asset(Fx.grainAsset,
                    repeat: ImageRepeat.repeat,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(S.x5),
              child: SizedBox(width: double.infinity, child: child),
            ),
          ],
        ),
      ),
    );
  }
}

/// An invisible area that wins every touch landing on it the moment it
/// lands, so a scrolling ancestor never gets the drag. For a thing the finger
/// plays with (the Locus Age blob), read through a [TouchWatcher] around it.
/// It holds no action, so it adds no semantics and no hit size rule.
class TouchClaim extends StatelessWidget {
  const TouchClaim({super.key});

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          EagerGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
            EagerGestureRecognizer.new,
            (_) {},
          ),
        },
      );
}

/// Reports where a finger is without taking part in the gesture, so what is
/// under it (a list that scrolls) keeps working.
class TouchWatcher extends StatelessWidget {
  final Widget child;
  final void Function(PointerDownEvent) onDown;
  final void Function(PointerMoveEvent) onMove;
  final void Function(PointerUpEvent) onUp;
  final void Function(PointerCancelEvent) onCancel;

  const TouchWatcher({
    super.key,
    required this.child,
    required this.onDown,
    required this.onMove,
    required this.onUp,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext c) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: onDown,
        onPointerMove: onMove,
        onPointerUp: onUp,
        onPointerCancel: onCancel,
        child: child,
      );
}

/// ── SWIPE TO DELETE ── a row that slides left to show a rounded Delete behind it. Tapping
/// Delete removes the row; a tap on the row, or a swipe back, closes it.
class SwipeToDelete extends StatefulWidget {
  final Widget child;
  final VoidCallback onDelete;
  final String label;
  const SwipeToDelete(
      {super.key,
      required this.child,
      required this.onDelete,
      required this.label});

  @override
  State<SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<SwipeToDelete> {
  static const _reveal = 96.0;
  double _dx = 0;
  bool _dragging = false;

  void _settle() => setState(() {
        _dragging = false;
        _dx = _dx < -_reveal / 2 ? -_reveal : 0;
      });

  @override
  Widget build(BuildContext c) {
    final open = _dx <= -_reveal + 1;
    return Stack(children: [
      GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragUpdate: (d) => setState(
            () => _dx = (_dx + d.delta.dx).clamp(-_reveal * 1.2, 0.0)),
        onHorizontalDragEnd: (_) => _settle(),
        onHorizontalDragCancel: _settle,
        onTap: _dx < 0 ? () => setState(() => _dx = 0) : null,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: _dx),
          duration: _dragging ? Duration.zero : motion(c, Motion.fast),
          builder: (_, v, child) =>
              Transform.translate(offset: Offset(v, 0), child: child),
          child: IgnorePointer(ignoring: _dx < 0, child: widget.child),
        ),
      ),
      // Over the row, so a tap on it is the button's and not the row's.
      // Narrower and a little shorter than the row, so the slid row and the
      // button stand apart; the word keeps its size.
      Positioned(
        right: S.x2,
        top: S.x1,
        // The row's own bottom margin stays clear of the button.
        bottom: S.x2 + S.hair + S.x1,
        width: _reveal - S.x2 - S.x4,
        child: IgnorePointer(
          ignoring: !open,
          child: Opacity(
            opacity: (-_dx / _reveal).clamp(0.0, 1.0),
            child: Pressable(
              semanticLabel: widget.label,
              onTap: widget.onDelete,
              child: Container(
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    color: C.danger, borderRadius: R.rSm),
                child: Text('Delete',
                    style: F.stRow.copyWith(color: P.of(c).ink)),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Low-level pointer surface for interactive canvases (map route drawing) and
/// press-and-hold confirmation buttons that cannot be expressed with [Pressable]
/// or [Scrubber]. Keeps raw [Listener] confined to `grammar.dart`.
class PointerPad extends StatelessWidget {
  final Widget child;
  final String? semanticLabel;
  final bool button;
  final ValueChanged<PointerDownEvent>? onDown;
  final ValueChanged<PointerMoveEvent>? onMove;
  final ValueChanged<PointerUpEvent>? onUp;
  final ValueChanged<PointerCancelEvent>? onCancel;

  const PointerPad({
    super.key,
    required this.child,
    this.semanticLabel,
    this.button = false,
    this.onDown,
    this.onMove,
    this.onUp,
    this.onCancel,
  });

  @override
  Widget build(BuildContext c) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: onDown,
        onPointerMove: onMove,
        onPointerUp: onUp,
        onPointerCancel: onCancel,
        child: semanticLabel == null
            ? child
            : Semantics(
                button: button,
                label: semanticLabel,
                child: child,
              ),
      );
}
