// live_map.dart — the map behind a session: the start screen (where you
// are), the live MAP tab (the route so far and where you are now). A dark map
// (tiles.dart, drawn from vector tiles) under one bold blue line and a white-ringed blue dot, as the
// person's start screen reference (2026-12-21) and the finished route's card.
//
// The line is painted by us, over whatever ground there is, so it is on
// screen from the second fix with or without a connection. A native map view
// stood here before and drew the line only once its style had downloaded:
// started offline, it was a black rectangle for the whole walk.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'tiles.dart';

class LiveMap extends StatefulWidget {
  /// The route so far, oldest first.
  final List<(double, double)> route;

  /// Where the person is now; the route's last point when null.
  final (double, double)? here;

  /// The line's colour.
  final Color ink;

  /// Room left round the route, as a share of the frame.
  final double pad;

  /// Drawn over the map and under its credit: what keeps text on it readable.
  final Widget? shade;

  /// The credit's distance from the foot.
  final double creditBottom;

  const LiveMap(
      {super.key,
      this.route = const [],
      this.here,
      this.ink = C.dialStrain,
      this.pad = .18,
      this.shade,
      this.creditBottom = S.x2});

  /// Widget tests have no network and must not leave a fetch timer behind.
  static bool fetch = !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  State<LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends State<LiveMap> {
  RouteMosaic? _m;
  Size? _for;
  bool _busy = false;
  DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);

  (double, double)? get _here =>
      widget.here ?? (widget.route.isEmpty ? null : widget.route.last);

  @override
  void dispose() {
    _m?.dispose();
    super.dispose();
  }

  /// Refetch when there is no map, the box changed, or where the person is
  /// has walked off the middle of it: at most every 10 s, which is also how
  /// soon one that failed (no connection) is tried again. The tiles are held,
  /// so most of these ask the server for nothing.
  /// ponytail: one still picture redrawn whole, not a pannable map.
  void _maybeFetch(Size size, double dpr) {
    if (_busy || !LiveMap.fetch || !mapTilesAllowed) return;
    final h = _here;
    if (h == null || size.isEmpty) return;
    final m = _m;
    var need = m == null || _for != size;
    if (!need && m.project != null) {
      final o = m.project!(h.$1, h.$2);
      final inset = Rect.fromLTWH(0, 0, m.width, m.height)
          .deflate(math.min(m.width, m.height) * .12);
      need = !inset.contains(o);
    }
    if (!need) return;
    if (DateTime.now().difference(_at).inSeconds < 10) return;
    _busy = true;
    _at = DateTime.now();
    final pts = widget.route.isEmpty ? [h] : widget.route;
    var lo = pts.first, hi = pts.first;
    for (final p in pts) {
      lo = (math.min(lo.$1, p.$1), math.min(lo.$2, p.$2));
      hi = (math.max(hi.$1, p.$1), math.max(hi.$2, p.$2));
    }
    // A street's worth of ground at the least, so one fix is a map, not a
    // tile at zoom 17.
    const span = .003;
    final cy = (lo.$1 + hi.$1) / 2, cx = (lo.$2 + hi.$2) / 2;
    final dy = math.max(span, hi.$1 - lo.$1) / 2;
    final dx = math.max(span, hi.$2 - lo.$2) / 2;
    unawaited(buildRouteMosaic([(cy - dy, cx - dx), (cy + dy, cx + dx)],
            width: (size.width * dpr).round(),
            height: (size.height * dpr).round(),
            scale: dpr,
            bg: C.startMap,
            ink: C.mapInk,
            pad: widget.pad)
        .then((got) {
      _busy = false;
      if (!mounted) {
        got?.dispose();
        return;
      }
      if (got == null) return;
      setState(() {
        final old = _m;
        _m = got;
        _for = size;
        // Still in the frame on screen: let that go first.
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      });
    }));
  }

  @override
  Widget build(BuildContext c) {
    return LayoutBuilder(builder: (_, box) {
      final size = box.biggest;
      final dpr = MediaQuery.devicePixelRatioOf(c);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeFetch(size, dpr);
      });
      final m = _m != null && _for == size ? _m : null;
      return Stack(fit: StackFit.expand, children: [
        CustomPaint(
          painter: _MapPainter(
            mosaic: m,
            route: widget.route,
            here: _here,
            ink: widget.ink,
            ground: C.startMap,
          ),
        ),
        ?widget.shade,
        if (m != null)
          Positioned(
            right: S.x3,
            bottom: widget.creditBottom,
            child: Text(kOsmAttribution,
                style: F.over.copyWith(color: C.white.withValues(alpha: .45))),
          ),
      ]);
    });
  }
}

class _MapPainter extends CustomPainter {
  final RouteMosaic? mosaic;
  final List<(double, double)> route;
  final (double, double)? here;
  final Color ink, ground;
  final int length;

  _MapPainter(
      {this.mosaic,
      required this.route,
      this.here,
      required this.ink,
      required this.ground})
      : length = route.length;

  @override
  void paint(Canvas cv, Size s) {
    final m = mosaic;
    late final Offset Function((double, double)) at;
    if (m != null && m.project != null) {
      cv.drawImageRect(
          m.image,
          Rect.fromLTWH(0, 0, m.image.width.toDouble(), m.image.height.toDouble()),
          Offset.zero & s,
          Paint()..filterQuality = FilterQuality.medium);
      final kx = s.width / m.width, ky = s.height / m.height;
      at = (g) => m.project!(g.$1, g.$2).scale(kx, ky);
    } else {
      cv.drawRect(Offset.zero & s, Paint()..color = ground);
      // No tiles: the route framed on its own, north up, one scale both ways.
      final pts = [...route, ?here];
      if (pts.isEmpty) return;
      var lo = pts.first, hi = pts.first;
      for (final p in pts) {
        lo = (math.min(lo.$1, p.$1), math.min(lo.$2, p.$2));
        hi = (math.max(hi.$1, p.$1), math.max(hi.$2, p.$2));
      }
      final k = math.cos(((lo.$1 + hi.$1) / 2) * math.pi / 180);
      final spanY = hi.$1 - lo.$1, spanX = (hi.$2 - lo.$2) * k;
      final span = math.max(math.max(spanX, spanY), 1e-4);
      final box = math.min(s.width, s.height) * .7;
      final cy = (lo.$1 + hi.$1) / 2, cx = (lo.$2 + hi.$2) / 2;
      at = (g) => Offset(s.width / 2 + (g.$2 - cx) * k / span * box,
          s.height / 2 - (g.$1 - cy) / span * box);
    }
    if (route.length > 1) {
      final path = Path()..moveTo(at(route.first).dx, at(route.first).dy);
      for (final g in route.skip(1)) {
        final o = at(g);
        path.lineTo(o.dx, o.dy);
      }
      // One bold line, rounded at every turn, as the reference draws it.
      cv.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = ink);
    }
    final h = here;
    if (h != null) {
      final o = at(h);
      cv.drawCircle(o, 18, Paint()..color = ink.withValues(alpha: .22));
      cv.drawCircle(o, 10, Paint()..color = C.white);
      cv.drawCircle(o, 7, Paint()..color = ink);
    }
  }

  @override
  bool shouldRepaint(covariant _MapPainter o) =>
      o.mosaic != mosaic ||
      // The tracker grows one list in place, so its length says it moved.
      o.length != length ||
      o.route != route || o.here != here || o.ink != ink;
}
