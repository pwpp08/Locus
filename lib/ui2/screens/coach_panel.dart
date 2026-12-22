// The coach panel: how the coach opens everywhere in the app.
//
// It is a container transform out of the floating coach button: one spring
// (`_m`, 0 = the button, 1 = the open panel) carries the panel's bounds, its
// corner radii and its colour between the button's and the panel's, the
// button's glyph fading out as it grows and the chat fading in late. The chat
// is laid out once at its open size and only clipped and faded, so nothing in
// it is measured again while the panel moves. Close is the same spring the
// other way, ending exactly on the button; back and a tap outside close it so.
//
// The handle is dragged by hand: the panel follows the finger one to one
// (translated, never resized), and on release a spring carries it, with the
// finger's speed, either back to rest or on into the button. With the keyboard
// up the pull first lowers the keyboard; the panel follows the finger from
// where the keyboard has already taken it and never closes on that pull. The
// keyboard's height is eased too, so the panel's foot does not jump when it
// goes. Half the screen tall while empty, nearly all of it with a conversation.
//
// The page behind is not dimmed: the panel is a tool over the screen, not a
// dialog in front of it.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../state/ai_button_prefs.dart';
import '../ui2.dart';
import 'coach_parts.dart' show CoachGround;

/// The surface that morphs between the button and the panel (for tests).
@visibleForTesting
const ValueKey<String> kCoachPanelSurface = ValueKey('coachPanelSurface');

/// The panel's height while it holds no conversation, of the screen.
const double kCoachPanelShort = .5;

/// The panel's height once it holds a conversation, of the screen.
const double kCoachPanelTall = .92;

/// Open [builder] in the coach panel over whatever is on screen.
Future<T?> openCoachPanel<T>(BuildContext c, {required WidgetBuilder builder}) {
  // The button on the page in front, read while that page is still current:
  // once the panel's route is up, every page under it reads as not current.
  final from = CoachOrbAnchor.front();
  return Navigator.of(c)
      .push<T>(_CoachPanelRoute<T>(builder: builder, from: from));
}

class _CoachPanelRoute<T> extends PopupRoute<T> {
  _CoachPanelRoute({required this.builder, this.from});
  final WidgetBuilder builder;
  final CoachOrbTarget? from;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Close the coach';

  // The panel moves itself, in and out; the route only puts it up.
  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(BuildContext c, Animation<double> a, Animation<double> b) =>
      _CoachPanel(from: from, child: Builder(builder: builder));
}

/// What the screen inside the panel can ask of it: the handle that pulls it
/// shut, and its height.
class CoachPanelScope extends InheritedWidget {
  final _CoachPanelState _panel;
  const CoachPanelScope._(this._panel, {required super.child});

  static CoachPanelScope? maybeOf(BuildContext c) =>
      c.getInheritedWidgetOfExactType<CoachPanelScope>();

  /// [child] as the handle: pulled down it shrinks the panel into the coach
  /// button; a tap closes it.
  Widget handle(Widget child) => PullDrag(
        onStart: _panel._dragStart,
        onDrag: _panel._drag,
        onRelease: _panel._release,
        onTap: _panel._shut,
        semanticLabel: 'Close the coach',
        child: child,
      );

  /// Tall once there is a conversation to read.
  void tall(bool on) => _panel._setTall(on);

  @override
  bool updateShouldNotify(CoachPanelScope old) => false;
}

class _CoachPanel extends StatefulWidget {
  final Widget child;

  /// The button the panel grows out of and shrinks back into; null when the
  /// page in front has none (a quick action, a card's link).
  final CoachOrbTarget? from;
  const _CoachPanel({required this.child, this.from});

  @override
  State<_CoachPanel> createState() => _CoachPanelState();
}

class _CoachPanelState extends State<_CoachPanel> with TickerProviderStateMixin {
  /// The morph: 0 is the button, 1 the open panel.
  late final AnimationController _m = AnimationController(vsync: this);

  /// Short (0) to tall (1).
  late final AnimationController _tall = AnimationController(vsync: this);

  /// The pull's spring back to rest; its value is the pull in px.
  late final AnimationController _dyC = AnimationController.unbounded(vsync: this);

  /// The keyboard's eased height in px, when it jumps rather than glides.
  late final AnimationController _kbC = AnimationController.unbounded(vsync: this);

  // Critically damped: no overshoot, so a rect never passes the button or the
  // screen's edge.
  static final _spring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 260, ratio: 1);
  static const _tol = Tolerance(distance: .003, velocity: .02);
  static const _pxTol = Tolerance(distance: .4, velocity: 8);

  /// How far the panel is pulled down, px.
  double _dy = 0;
  bool _started = false, _closing = false, _wantTall = false;

  /// A pull that began with the keyboard up: it lowers the keyboard and
  /// never closes the panel.
  bool _lowering = false;
  double _kbAtStart = 0;

  /// The keyboard height the panel is built on, and the real one it chases.
  double _kbShown = 0, _kbTarget = 0;

  /// Where the panel stood when the close began.
  Rect _closeFrom = Rect.zero;

  @override
  void initState() {
    super.initState();
    for (final a in [_m, _tall]) {
      a.addListener(_tick);
    }
    _dyC.addListener(() {
      _dy = math.max(0, _dyC.value);
      _tick();
    });
    _kbC.addListener(() {
      _kbShown = math.max(0, _kbC.value);
      _tick();
    });
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _tall.duration = motion(context, Motion.slow);
    _kbTarget = _kbShown = MediaQuery.viewInsetsOf(context).bottom;
    if (Motion.enabled(context)) {
      _m.animateWith(SpringSimulation(_spring, 0, 1, 0, tolerance: _tol, snapToEnd: true));
    } else {
      _m.value = 1;
    }
  }

  @override
  void dispose() {
    _m.dispose();
    _tall.dispose();
    _dyC.dispose();
    _kbC.dispose();
    super.dispose();
  }

  void _setTall(bool on) {
    if (on == _wantTall) return;
    _wantTall = on;
    // Asked from the screen's build: animate once the frame is done.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      on ? _tall.forward() : _tall.reverse();
    });
  }

  /// The keyboard's height as the panel sees it. The system glides it a frame
  /// at a time; where it jumps (some phones, a pull that dismisses it) a
  /// spring carries the panel's foot there instead.
  void _followKeyboard(double real) {
    if (real == _kbTarget) return;
    _kbTarget = real;
    final jump = (real - _kbShown).abs();
    if (!Motion.enabled(context) || (!_kbC.isAnimating && jump <= S.x12)) {
      _kbC.stop();
      _kbShown = real;
      return;
    }
    final v = _kbC.isAnimating ? _kbC.velocity : 0.0;
    _kbC.animateWith(SpringSimulation(_spring, _kbShown, real, v, tolerance: _pxTol, snapToEnd: true));
  }

  void _dragStart() {
    if (_closing) return;
    _dyC.stop();
    _kbAtStart = _kbShown;
    _lowering = _kbShown > 0 || MediaQuery.viewInsetsOf(context).bottom > 0;
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _drag(double travel) {
    if (_closing) return;
    // The keyboard has already taken some of the way down; the finger's
    // travel counts from there, so the handle stays under it.
    final lowered = _kbAtStart - _kbShown;
    setState(() => _dy = math.max(0, travel - lowered));
  }

  void _release(double speed) {
    if (_closing) return;
    final reach = _reach;
    if (!_lowering && reach > 0 && (_dy > reach * .18 || speed > 700)) {
      _shut(speed: speed);
      return;
    }
    _lowering = false;
    _springBack(speed);
  }

  void _springBack(double speed) {
    if (_dy <= 0) return;
    if (!Motion.enabled(context)) {
      setState(() => _dy = 0);
      return;
    }
    _dyC.value = _dy;
    _dyC.animateWith(
        SpringSimulation(_spring, _dy, 0, speed.clamp(-2000.0, 2000.0), tolerance: _pxTol, snapToEnd: true));
  }

  /// Morph into the button, then go.
  Future<void> _shut({double speed = 0}) async {
    if (_closing) return;
    _closing = true;
    FocusManager.instance.primaryFocus?.unfocus();
    _dyC.stop();
    _closeFrom = _full.shift(Offset(0, _dy));
    if (Motion.enabled(context)) {
      final reach = _reach <= 0 ? 1.0 : _reach;
      final v = -(math.max(0, speed) / reach).clamp(0.0, 6.0);
      await _m.animateWith(SpringSimulation(_spring, _m.value, 0, v, tolerance: _tol, snapToEnd: true));
    } else {
      _m.value = 0;
    }
    if (mounted) Navigator.of(context).pop();
  }

  // ── geometry ──

  Size _screen = Size.zero;
  Rect _full = Rect.zero, _orb = Rect.zero;

  /// How far the handle can travel before the panel is all button.
  double get _reach => _orb.center.dy - _full.top;

  /// The floating coach button the panel came out of, or, when the page in
  /// front had none, where a page's own button stands by default: the bottom
  /// corner of a pushed page, with no tab bar under it. Never the tab bar's
  /// button while a page covers it.
  Rect _orbRect(MediaQueryData mq) {
    final from = widget.from;
    if (from != null) {
      final r = from.rect;
      if (r.overlaps(Offset.zero & mq.size)) return r;
    }
    final side = AiButtonPrefs.side;
    return Rect.fromLTWH(
      mq.size.width - S.gutter - side,
      mq.size.height - mq.padding.bottom - S.x4 - side,
      side,
      side,
    );
  }

  static double _span(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext c) {
    final mq = MediaQuery.of(c);
    _screen = mq.size;
    _followKeyboard(mq.viewInsets.bottom);
    final kb = _kbShown;
    final h0 = _screen.height;
    final short = lerpDouble(h0 * kCoachPanelShort, h0 * kCoachPanelTall,
        Ease.standard.transform(_tall.value))!;
    final cap = h0 - mq.padding.top - S.x2;
    final h = math.min(cap, short + kb);
    // A phone's width at most, on one side of a hinge.
    final side = columnMargins(mq);
    _full = Rect.fromLTRB(
        side.left, h0 - h, _screen.width - side.right, h0);
    _orb = _orbRect(mq);
    final orbRadius = _orb.shortestSide * .31;

    final m = _m.value;
    final open = _closing ? _closeFrom : _full.shift(Offset(0, _dy));
    // Width leads height a little, so the corners travel on an arc.
    final across = Curves.easeOutCubic.transform(m);
    final rect = Rect.fromLTRB(
      lerpDouble(_orb.left, open.left, across)!,
      lerpDouble(_orb.top, open.top, m)!,
      lerpDouble(_orb.right, open.right, across)!,
      lerpDouble(_orb.bottom, open.bottom, m)!,
    );
    final foot = R.xxl * _span(_closing ? 1 : _dy, 0, S.x10);
    final shape = BorderRadius.vertical(
      top: Radius.circular(lerpDouble(orbRadius, R.xxl, m)!),
      bottom: Radius.circular(lerpDouble(orbRadius, foot, m)!),
    );
    final rrect = shape.toRRect(rect);

    // The surface goes from the button's colour to the panel's; the rim and
    // the glyph are the button's and leave as it grows.
    final rimOp = 1 - _span(m, 0, .45);
    final ground = _span(m, .1, .7);
    final base = Color.lerp(C.aiFrame, C.coachFloor, _span(m, 0, .7))!;
    final glyph = 1 - _span(m, 0, .3);
    final shown = _span(m, .6, 1);
    final rim = S.hair * rimOp;
    final inner = BorderRadius.vertical(
      top: Radius.circular(math.max(0, shape.topLeft.x - rim)),
      bottom: Radius.circular(math.max(0, shape.bottomLeft.x - rim)),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _shut();
      },
      child: CoachPanelScope._(
        this,
        child: Stack(children: [
          Positioned.fill(
            child: ClipRRect(
              clipper: _RRectClip(rrect),
              child: Stack(children: [
                Positioned.fromRect(
                  rect: rect,
                  child: Opacity(
                    opacity: rimOp,
                    child: DecoratedBox(
                      key: kCoachPanelSurface,
                      decoration: BoxDecoration(
                        borderRadius: shape,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            C.aiRingA.withValues(alpha: .4),
                            C.aiFrame,
                            C.aiRingB.withValues(alpha: .14),
                          ],
                          stops: const [0, .45, 1],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: rect.deflate(rim),
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: base, borderRadius: inner),
                  ),
                ),
                if (ground > 0)
                  Positioned.fromRect(
                    rect: rect,
                    child: Opacity(
                      opacity: ground,
                      child: const CoachGround(child: SizedBox.expand()),
                    ),
                  ),
                if (glyph > 0)
                  Positioned.fromRect(
                    rect: Rect.fromCenter(
                        center: rect.center,
                        width: _orb.width,
                        height: _orb.height),
                    child: Center(
                      child: Opacity(
                        opacity: glyph,
                        child: AiOrb(size: _orb.shortestSide * .45),
                      ),
                    ),
                  ),
                if (shown > 0)
                  // Laid out at its open size and only moved, clipped and
                  // faded: the chat is never measured again for the morph.
                  Positioned.fromRect(
                    rect: _full,
                    child: Transform.translate(
                      offset: Offset(0, _closing ? _closeFrom.top - _full.top : _dy),
                      child: RepaintBoundary(
                        child: Opacity(
                          opacity: shown,
                          child: IgnorePointer(
                            ignoring: _closing || m < 1,
                            child: MediaQuery(
                              data: mq.copyWith(
                                  size: Size(_full.width, h0),
                                  viewInsets: mq.viewInsets.copyWith(bottom: kb)),
                              child: Material(
                                type: MaterialType.transparency,
                                child: widget.child,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _RRectClip extends CustomClipper<RRect> {
  final RRect rrect;
  const _RRectClip(this.rrect);

  @override
  RRect getClip(Size size) => rrect;

  @override
  bool shouldReclip(_RRectClip old) => old.rrect != rrect;
}
