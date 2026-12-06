// The coach panel: how the coach opens everywhere in the app.
//
// It grows out of the floating coach button (a rounded square swelling into
// a panel across the foot of the screen), half the screen tall while it is
// empty and nearly all of it once there is a conversation. The keyboard
// lifts it: the panel's foot stays on the screen's foot and its top rises
// with the keyboard until it meets the status bar, so the message box always
// sits on the keys.
//
// It closes by hand. With the keyboard up, pulling the handle only lowers
// the keyboard and the panel slides down with it. Otherwise pulling it down
// shrinks the whole panel toward the button, the handle staying under the finger; let go past a short pull
// (or with a flick) and it folds the rest of the way into the button and is
// gone. A short pull springs back. Back, and a tap outside it, fold it the
// same way.
//
// The page behind is not dimmed: the panel is a tool over the screen, not a
// dialog in front of it.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../state/ai_button_prefs.dart';
import '../ui2.dart';
import 'coach_parts.dart' show CoachGround;

/// The panel's height while it holds no conversation, of the screen.
const double kCoachPanelShort = .5;

/// The panel's height once it holds a conversation, of the screen.
const double kCoachPanelTall = .92;

/// Open [builder] in the coach panel over whatever is on screen.
Future<T?> openCoachPanel<T>(BuildContext c, {required WidgetBuilder builder}) =>
    Navigator.of(c).push<T>(_CoachPanelRoute<T>(builder: builder));

class _CoachPanelRoute<T> extends PopupRoute<T> {
  _CoachPanelRoute({required this.builder});
  final WidgetBuilder builder;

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
      _CoachPanel(child: Builder(builder: builder));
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
  const _CoachPanel({required this.child});

  @override
  State<_CoachPanel> createState() => _CoachPanelState();
}

class _CoachPanelState extends State<_CoachPanel> with TickerProviderStateMixin {
  /// Growing out of the button.
  late final AnimationController _open = AnimationController(vsync: this);

  /// Short (0) to tall (1).
  late final AnimationController _tall = AnimationController(vsync: this);

  /// Folding into the button, from wherever the pull left it.
  late final AnimationController _fold = AnimationController(vsync: this);

  /// A short pull returning.
  late final AnimationController _back = AnimationController(vsync: this);

  double _pull = 0, _backFrom = 0;

  /// The shrink the fold starts from.
  double _foldFrom = 1;
  bool _started = false, _closing = false, _wantTall = false;

  @override
  void initState() {
    super.initState();
    for (final a in [_open, _tall, _fold, _back]) {
      a.addListener(_tick);
    }
    _back.addListener(() => _pull = _backFrom * (1 - _back.value));
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _open.duration = motion(context, Motion.slow);
    _tall.duration = motion(context, Motion.slow);
    _fold.duration = motion(context, Motion.slow);
    _back.duration = motion(context, Motion.base);
    _open.forward();
  }

  @override
  void dispose() {
    _open.dispose();
    _tall.dispose();
    _fold.dispose();
    _back.dispose();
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

  /// A pull that began with the keyboard up only lowers the keyboard: the
  /// panel slides down with it and stays open.
  bool _lowering = false;

  void _dragStart() {
    if (_closing) return;
    _back.stop();
    _lowering = MediaQuery.viewInsetsOf(context).bottom > 0;
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _drag(double travel) {
    if (_closing || _lowering) return;
    setState(() => _pull = math.max(0, travel));
  }

  void _release(double speed) {
    if (_closing) return;
    if (_lowering) {
      _lowering = false;
      return;
    }
    final reach = _reach;
    if (reach > 0 && (_pull > reach * .18 || speed > 700)) {
      _shut();
      return;
    }
    _backFrom = _pull;
    _back.forward(from: 0);
  }

  /// Fold into the button, then go.
  Future<void> _shut() async {
    if (_closing) return;
    _closing = true;
    FocusManager.instance.primaryFocus?.unfocus();
    _back.stop();
    _foldFrom = _scale;
    await _fold.forward(from: 0);
    if (mounted) Navigator.of(context).pop();
  }

  // ── geometry ──

  Size _screen = Size.zero;
  Rect _full = Rect.zero, _orb = Rect.zero;

  /// How far the handle can travel before the panel is all button.
  double get _reach => _orb.center.dy - _full.top;

  /// The panel's size against its full self while pulled.
  double get _scale {
    final reach = _reach;
    if (reach <= 0) return 1;
    return (1 - _pull / reach).clamp(.2, 1.0);
  }

  /// The floating coach button on screen, or where it stands by default when
  /// it is hidden or under another page.
  Rect _orbRect(MediaQueryData mq) {
    final box = kCoachOrbKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      final r = box.localToGlobal(Offset.zero) & box.size;
      if (r.overlaps(Offset.zero & mq.size)) return r;
    }
    final side = AiButtonPrefs.side;
    return Rect.fromLTWH(
      mq.size.width - S.x4 - side,
      mq.size.height - mq.padding.bottom - S.x16 - S.x6 - side,
      side,
      side,
    );
  }

  static Rect _scaled(Rect r, Offset pivot, double s) => Rect.fromLTRB(
        pivot.dx + (r.left - pivot.dx) * s,
        pivot.dy + (r.top - pivot.dy) * s,
        pivot.dx + (r.right - pivot.dx) * s,
        pivot.dy + (r.bottom - pivot.dy) * s,
      );

  static double _span(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext c) {
    final mq = MediaQuery.of(c);
    _screen = mq.size;
    final h0 = _screen.height;
    final short = lerpDouble(h0 * kCoachPanelShort, h0 * kCoachPanelTall,
        Ease.standard.transform(_tall.value))!;
    final cap = h0 - mq.padding.top - S.x2;
    final h = math.min(cap, short + mq.viewInsets.bottom);
    _full = Rect.fromLTWH(0, h0 - h, _screen.width, h);
    _orb = _orbRect(mq);
    final orbRadius = _orb.shortestSide * .31;
    final pivot = _orb.center;

    late Rect ground;
    late double top, foot, contentScale, shown;
    if (_closing) {
      final t = Ease.standard.transform(_fold.value);
      final from = _scaled(_full, pivot, _foldFrom);
      ground = Rect.lerp(from, _orb, t)!;
      top = lerpDouble(R.xxl * _foldFrom, orbRadius, t)!;
      foot = top;
      contentScale = _foldFrom;
      shown = 1 - _span(_fold.value, 0, .5);
    } else if (_open.value < 1) {
      final t = Ease.standard.transform(_open.value);
      ground = Rect.lerp(_orb, _full, t)!;
      top = lerpDouble(orbRadius, R.xxl, t)!;
      foot = lerpDouble(orbRadius, 0, t)!;
      contentScale = 1;
      shown = _span(_open.value, .55, 1);
    } else {
      final s = _scale;
      ground = _scaled(_full, pivot, s);
      top = R.xxl * s;
      foot = R.xxl * s * _span(_pull, 0, S.x10);
      contentScale = s;
      shown = 1;
    }
    final shape = BorderRadius.vertical(
      top: Radius.circular(top),
      bottom: Radius.circular(foot),
    );
    final rrect = shape.toRRect(ground);
    final pivotAt = Alignment(
      (pivot.dx - _full.left) / _full.width * 2 - 1,
      (pivot.dy - _full.top) / _full.height * 2 - 1,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _shut();
      },
      child: CoachPanelScope._(
        this,
        child: Stack(children: [
          Positioned.fromRect(
            rect: ground,
            child: ClipRRect(
              borderRadius: shape,
              child: const CoachGround(child: SizedBox.expand()),
            ),
          ),
          if (shown > 0)
            Positioned.fill(
              child: ClipRRect(
                clipper: _RRectClip(rrect),
                child: Stack(children: [
                  Positioned.fromRect(
                    rect: _full,
                    child: Transform.scale(
                      scale: contentScale,
                      alignment: pivotAt,
                      child: Opacity(
                        opacity: shown,
                        child: IgnorePointer(
                          ignoring: _closing || _open.value < 1,
                          child: Material(
                            type: MaterialType.transparency,
                            child: widget.child,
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
