// The devices' own icons: a band for a band, a ring for a ring, a smartwatch
// for a watch, a chest strap for a heart-rate sensor (the user's own picture). The icon set has only
// an analogue watch, so these are drawn here: the band is Home's strap
// ([StrapIcon]) closed, the others come from open icon sets on the same 24 pt
// grid (IconOven, Hugeicons and UIX, all MIT).
//
// [DeviceGlyph] is a const value a row or card takes in place of an
// [IconData]; [iconOf] draws either.

import 'package:flutter/material.dart';

import 'marks.dart' show StrapIcon;
import 'theme.dart';

/// What a device looks like.
enum DeviceKind { band, ring, watch, strap }

/// A device's look by registry id; null for one that is not worn (a scale, a
/// thermometer), which keeps its own icon.
DeviceKind? deviceKindOf(String? adapterId) => switch (adapterId) {
      'gen4' || 'gen5' || 'helio' || 'miband234' || 'fitbit_air' =>
        DeviceKind.band,
      'oura' || 'ultrahuman' || 'colmi' => DeviceKind.ring,
      'garmin' || 'coros' || 'pebble' => DeviceKind.watch,
      'polar_pmd' || 'ble_hrs' => DeviceKind.strap,
      _ => null,
    };

/// A device icon, as a value: pass it wherever an icon is taken.
@immutable
class DeviceGlyph {
  final DeviceKind kind;
  const DeviceGlyph(this.kind);

  static const band = DeviceGlyph(DeviceKind.band);
  static const ring = DeviceGlyph(DeviceKind.ring);
  static const watch = DeviceGlyph(DeviceKind.watch);
  static const strap = DeviceGlyph(DeviceKind.strap);

  @override
  bool operator ==(Object other) => other is DeviceGlyph && other.kind == kind;
  @override
  int get hashCode => kind.hashCode;
}

/// [icon] — an [IconData] or a [DeviceGlyph] — drawn at [size] in [color].
Widget iconOf(Object icon, {double size = I.lg, Color? color}) =>
    switch (icon) {
      DeviceGlyph(:final kind) => DeviceIcon(kind, size: size, color: color),
      IconData() => Icon(icon, size: size, color: color),
      _ => throw ArgumentError.value(icon, 'icon', 'not an icon'),
    };

/// One device's icon.
class DeviceIcon extends StatelessWidget {
  final DeviceKind kind;
  final double size;
  final Color? color;
  const DeviceIcon(this.kind, {super.key, this.size = I.lg, this.color});

  @override
  Widget build(BuildContext c) {
    final ink = color ?? IconTheme.of(c).color ?? P.of(c).ink;
    // The band is the strap from Home's header, its loop drawn whole. Its box
    // keeps room on the right for the header's badge, so it is nudged back to
    // sit in the middle.
    if (kind == DeviceKind.band) {
      final h = size * .9;
      return ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: Transform.translate(
              offset: Offset(h * 29 / 495, 0),
              // The icon set's 1.5 on a 24 grid, at this size.
              child: StrapIcon(
                  color: ink, height: h, closed: true, stroke: size * 1.5 / 24),
            ),
          ),
        ),
      );
    }
    // The chest strap is the user's own drawing (assets/images/chest_strap.png),
    // tinted like any other glyph.
    if (kind == DeviceKind.strap) {
      return ExcludeSemantics(
        child: Image.asset('assets/images/chest_strap.png',
            width: size, height: size, color: ink, colorBlendMode: BlendMode.srcIn),
      );
    }
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _DevicePainter(kind, ink)),
      ),
    );
  }
}

// The source paths, as published (24 × 24).
const _ringArc = 'M9 4.5a4.25 4.25 0 0 1 6 0';
const _watchStraps = 'M8 7.5s.897-1.572 1.062-3.48c.077-.888.115-1.332.364-'
    '1.588c.25-.256.551-.29 1.153-.357C10.977 2.031 11.451 2 12 2s1.023.03 '
    '1.42.075c.603.068.904.101 1.154.357s.287.7.364 1.588C15.103 5.928 16 7.5 '
    '16 7.5m0 9s-.897 1.572-1.062 3.48c-.077.888-.115 1.332-.364 1.588c-.25'
    '.256-.551.29-1.153.357c-.398.044-.872.075-1.421.075s-1.023-.03-1.42-.075'
    'c-.603-.068-.904-.101-1.154-.357s-.287-.7-.364-1.588C8.897 18.072 8 16.5 '
    '8 16.5';

final _cache = <String, Path>{};
Path _p(String d) => _cache[d] ??= svgPath(d);

class _DevicePainter extends CustomPainter {
  final DeviceKind kind;
  final Color color;
  const _DevicePainter(this.kind, this.color);

  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / 24);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    switch (kind) {
      case DeviceKind.band:
      case DeviceKind.strap:
        break; // drawn by [StrapIcon] and the strap picture
      case DeviceKind.ring:
        canvas.drawCircle(const Offset(12, 14), 7.25, line);
        canvas.drawCircle(const Offset(12, 14), 4.5, line);
        canvas.drawPath(_p(_ringArc), line);
      case DeviceKind.watch:
        canvas.drawCircle(const Offset(12, 12), 6, line);
        canvas.drawPath(_p(_watchStraps), line);
    }
  }

  @override
  bool shouldRepaint(_DevicePainter o) => o.kind != kind || o.color != color;
}

/// An SVG path's `d` as a [Path]: M L H V C S Q T A Z, absolute and relative.
@visibleForTesting
Path svgPath(String d) {
  final path = Path();
  final tokens = RegExp(r'[MmLlHhVvCcSsQqTtAaZz]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?')
      .allMatches(d)
      .map((m) => m[0]!)
      .toList();
  var i = 0;
  var cmd = '';
  var cur = Offset.zero, start = Offset.zero;
  Offset? lastCtrl; // the last C/S or Q/T control point, for the reflections
  var lastKind = '';
  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double n() => double.parse(tokens[i++]);
  // A flag in an arc may run into the next number ("0 01" is 0, 0, 1).
  bool flag() {
    final t = tokens[i];
    if (t.length > 1 && (t[0] == '0' || t[0] == '1') && !t.contains('.')) {
      tokens[i] = t.substring(1);
      return t[0] == '1';
    }
    i++;
    return t == '1';
  }

  while (i < tokens.length) {
    if (isCmd(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    Offset pt(double x, double y) => rel ? cur + Offset(x, y) : Offset(x, y);
    switch (cmd.toUpperCase()) {
      case 'M':
        cur = pt(n(), n());
        start = cur;
        path.moveTo(cur.dx, cur.dy);
        cmd = rel ? 'l' : 'L'; // further pairs are lines
        lastKind = '';
      case 'L':
        cur = pt(n(), n());
        path.lineTo(cur.dx, cur.dy);
        lastKind = '';
      case 'H':
        final x = n();
        cur = Offset(rel ? cur.dx + x : x, cur.dy);
        path.lineTo(cur.dx, cur.dy);
        lastKind = '';
      case 'V':
        final y = n();
        cur = Offset(cur.dx, rel ? cur.dy + y : y);
        path.lineTo(cur.dx, cur.dy);
        lastKind = '';
      case 'C':
        final c1 = pt(n(), n()), c2 = pt(n(), n()), e = pt(n(), n());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, e.dx, e.dy);
        lastCtrl = c2;
        cur = e;
        lastKind = 'C';
      case 'S':
        final c1 = lastKind == 'C' ? cur * 2 - lastCtrl! : cur;
        final c2 = pt(n(), n()), e = pt(n(), n());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, e.dx, e.dy);
        lastCtrl = c2;
        cur = e;
        lastKind = 'C';
      case 'Q':
        final q = pt(n(), n()), e = pt(n(), n());
        path.quadraticBezierTo(q.dx, q.dy, e.dx, e.dy);
        lastCtrl = q;
        cur = e;
        lastKind = 'Q';
      case 'T':
        final q = lastKind == 'Q' ? cur * 2 - lastCtrl! : cur;
        final e = pt(n(), n());
        path.quadraticBezierTo(q.dx, q.dy, e.dx, e.dy);
        lastCtrl = q;
        cur = e;
        lastKind = 'Q';
      case 'A':
        final rx = n(), ry = n(), rot = n();
        final large = flag(), sweep = flag();
        final e = pt(n(), n());
        path.arcToPoint(e,
            radius: Radius.elliptical(rx, ry),
            rotation: rot,
            largeArc: large,
            clockwise: sweep);
        cur = e;
        lastKind = '';
      case 'Z':
        path.close();
        cur = start;
        lastKind = '';
      default:
        i++;
    }
  }
  return path;
}
