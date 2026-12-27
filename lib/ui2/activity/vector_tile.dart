// One OpenMapTiles vector tile: read off its protobuf bytes, then painted.
//
// Only what a quiet map under a route needs is kept: water, green, buildings,
// roads by class, rails, and the names of streets and places. Everything else
// in the tile is stepped over unread. [decodeVectorTile] is plain data in and
// out, so it runs off the UI isolate.
//
// Format: github.com/mapbox/vector-tile-spec (2.1). Schema: openmaptiles.org.

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme.dart';

/// What gets drawn, in the order it is drawn.
enum MapInk {
  green,
  water,
  stream,
  building,
  rail,
  path,
  service,
  minor,
  tertiary,
  secondary,
  primary,
  motorway;

  bool get fill => this == green || this == water || this == building;
  bool get road => index >= service.index;
}

/// One shape: x, y, x, y… in tile units (0…1 across the tile).
typedef MapShape = Float32List;

class MapName {
  final String text;

  /// The street it runs along, or a single point for a place.
  final MapShape at;

  /// Null for a street; else 0 for a city, up as the place gets smaller.
  final int? place;

  /// A street's class, for which name wins the room.
  final MapInk? road;
  const MapName(this.text, this.at, {this.place, this.road});
}

class VectorTile {
  final Map<MapInk, List<MapShape>> shapes;
  final List<MapName> names;
  VectorTile(this.shapes, this.names);

  /// Water with nothing in it is sent as no bytes at all.
  static VectorTile get empty => VectorTile(const {}, const []);

  final _paths = <MapInk, Path>{};

  /// Everything of one kind as one path, built once and kept.
  Path? path(MapInk k) {
    final all = shapes[k];
    if (all == null) return null;
    return _paths[k] ??= () {
      final p = Path();
      for (final s in all) {
        p.moveTo(s[0], s[1]);
        for (var i = 2; i < s.length; i += 2) {
          p.lineTo(s[i], s[i + 1]);
        }
        if (k.fill) p.close();
      }
      return p;
    }();
  }
}

/// A protobuf message's bytes, read forward.
class _Pb {
  final Uint8List b;
  int at, end;
  _Pb(this.b, this.at, this.end);

  bool get more => at < end;

  int varint() {
    var v = 0, shift = 0;
    while (true) {
      if (at >= end || shift >= 64) {
        throw const FormatException('tile cut short');
      }
      final x = b[at++];
      v |= (x & 0x7f) << shift;
      if (x < 0x80) return v;
      shift += 7;
    }
  }

  _Pb sub() {
    final n = varint();
    if (n < 0 || at + n > end) throw const FormatException('tile cut short');
    final r = _Pb(b, at, at + n);
    at += n;
    return r;
  }

  String text() {
    final r = sub();
    return utf8.decode(Uint8List.sublistView(b, r.at, r.end),
        allowMalformed: true);
  }

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        if (at + 8 > end) throw const FormatException('tile cut short');
        at += 8;
      case 2:
        sub();
      case 5:
        if (at + 4 > end) throw const FormatException('tile cut short');
        at += 4;
      default:
        throw const FormatException('not a tile');
    }
  }
}

const _layers = {
  'landcover', 'landuse', 'park', 'water', 'waterway', 'building',
  'transportation', 'transportation_name', 'place',
};

/// Throws [FormatException] or [RangeError] on bytes that are not a tile.
VectorTile decodeVectorTile(Uint8List bytes) {
  final shapes = <MapInk, List<MapShape>>{};
  final names = <MapName>[];
  final pb = _Pb(bytes, 0, bytes.length);
  while (pb.more) {
    final tag = pb.varint();
    if (tag >> 3 == 3 && tag & 7 == 2) {
      _layer(pb.sub(), shapes, names);
    } else {
      pb.skip(tag & 7);
    }
  }
  return VectorTile(shapes, names);
}

void _layer(_Pb pb, Map<MapInk, List<MapShape>> shapes, List<MapName> names) {
  var layer = '';
  var extent = 4096;
  final keys = <String>[];
  final values = <Object?>[];
  final features = <_Pb>[];
  while (pb.more) {
    final tag = pb.varint();
    switch (tag >> 3) {
      case 1:
        layer = pb.text();
        if (!_layers.contains(layer)) return;
      case 2:
        features.add(pb.sub());
      case 3:
        keys.add(pb.text());
      case 4:
        values.add(_value(pb.sub()));
      case 5:
        extent = pb.varint();
      default:
        pb.skip(tag & 7);
    }
  }
  if (extent <= 0) throw const FormatException('bad extent');
  for (final f in features) {
    final props = <String, Object?>{};
    _Pb? geom;
    while (f.more) {
      final tag = f.varint();
      switch (tag >> 3) {
        case 2:
          final t = f.sub();
          while (t.more) {
            final k = t.varint();
            final v = t.varint();
            if (k >= keys.length || v >= values.length) {
              throw const FormatException('bad tag');
            }
            props[keys[k]] = values[v];
          }
        case 4:
          geom = f.sub();
        default:
          f.skip(tag & 7);
      }
    }
    if (geom == null) continue;
    if (layer == 'transportation_name' || layer == 'place') {
      final text = props['name:latin'] ?? props['name'];
      if (text is! String || text.isEmpty) continue;
      if (layer == 'place') {
        final rank = switch (props['class']) {
          'city' => 0,
          'town' => 1,
          'village' || 'suburb' => 2,
          'quarter' || 'neighbourhood' || 'hamlet' => 3,
          _ => null,
        };
        if (rank == null) continue;
        for (final s in _geometry(geom, extent)) {
          names.add(MapName(text, s, place: rank));
        }
      } else {
        final road = _road(props['class']);
        if (road == null || !road.road) continue;
        for (final s in _geometry(geom, extent)) {
          if (s.length >= 4) names.add(MapName(text, s, road: road));
        }
      }
      continue;
    }
    final k = _kind(layer, props);
    if (k == null) continue;
    final into = shapes[k] ??= [];
    for (final s in _geometry(geom, extent)) {
      if (s.length >= 4) into.add(s);
    }
  }
}

Object? _value(_Pb v) {
  Object? out;
  while (v.more) {
    final tag = v.varint();
    switch (tag >> 3) {
      case 1:
        out = v.text();
      case 4 || 5 || 7:
        out = v.varint();
      default:
        v.skip(tag & 7);
    }
  }
  return out;
}

MapInk? _kind(String layer, Map<String, Object?> p) {
  final cls = p['class'];
  switch (layer) {
    case 'park':
      return MapInk.green;
    case 'landcover':
      return cls == 'wood' || cls == 'grass' ? MapInk.green : null;
    case 'landuse':
      return cls == 'cemetery' || cls == 'pitch' || cls == 'park'
          ? MapInk.green
          : null;
    case 'water':
      return p['brunnel'] == 'tunnel' ? null : MapInk.water;
    case 'waterway':
      return p['brunnel'] == 'tunnel' ? null : MapInk.stream;
    case 'building':
      return MapInk.building;
    default:
      final k = _road(cls);
      // The metro and a rail tunnel are not something you pass on foot.
      return k == MapInk.rail && p['brunnel'] == 'tunnel' ? null : k;
  }
}

MapInk? _road(Object? cls) => switch (cls) {
      'motorway' || 'trunk' => MapInk.motorway,
      'primary' => MapInk.primary,
      'secondary' => MapInk.secondary,
      'tertiary' => MapInk.tertiary,
      'minor' => MapInk.minor,
      'service' || 'track' => MapInk.service,
      'path' => MapInk.path,
      'rail' || 'transit' => MapInk.rail,
      _ => null,
    };

/// The command stream: 1 move, 2 line, 7 close, each with a repeat count.
List<MapShape> _geometry(_Pb g, int extent) {
  final out = <MapShape>[];
  var run = <double>[];
  var x = 0, y = 0;
  int zigzag() {
    final n = g.varint();
    return (n >> 1) ^ -(n & 1);
  }

  void flush() {
    if (run.isNotEmpty) out.add(Float32List.fromList(run));
    run = <double>[];
  }

  while (g.more) {
    final cmd = g.varint();
    if (cmd & 7 == 7) continue;
    for (var n = cmd >> 3; n > 0; n--) {
      if (cmd & 7 == 1) flush();
      x += zigzag();
      y += zigzag();
      run
        ..add(x / extent)
        ..add(y / extent);
    }
  }
  flush();
  return out;
}

// ── painting ────────────────────────────────────────────────────────────────

/// A tile and where its square lands on the canvas.
typedef PlacedTile = ({VectorTile tile, Offset at, double side});

/// Line widths in points at zoom 13 and 18; between and beyond, they grow by
/// the same factor each zoom, as the ground does.
const _widths = {
  MapInk.stream: (1.0, 5.0),
  MapInk.rail: (.7, 2.0),
  MapInk.path: (.5, 2.4),
  MapInk.service: (.5, 7.0),
  MapInk.minor: (1.1, 14.0),
  MapInk.tertiary: (1.9, 17.0),
  MapInk.secondary: (2.4, 19.0),
  MapInk.primary: (3.0, 22.0),
  MapInk.motorway: (3.6, 25.0),
};

/// Draws [tiles] in [size] at [zoom] (512-point tiles), [scale] pixels to the
/// point. Land is [bg], the biggest roads are [ink], all else sits between.
void paintVectorMap(
  Canvas cv,
  Size size,
  List<PlacedTile> tiles, {
  required double zoom,
  required double scale,
  required Color bg,
  required Color ink,
}) {
  Color mix(double t) => Color.lerp(bg, ink, t)!;
  cv.drawRect(Offset.zero & size, Paint()..color = bg);

  // One tile's square, in tile units. Fills are cut to it with a hard edge on
  // whole pixels, or a see-through seam shows between neighbours.
  void each(MapInk k, Paint pen, {double? width}) {
    for (final t in tiles) {
      final path = t.tile.path(k);
      if (path == null) continue;
      cv.save();
      if (width == null) {
        final a = t.at, b = a + Offset(t.side, t.side);
        cv.clipRect(
            Rect.fromLTRB(a.dx.roundToDouble(), a.dy.roundToDouble(),
                b.dx.roundToDouble(), b.dy.roundToDouble()),
            doAntiAlias: false);
      }
      cv.translate(t.at.dx, t.at.dy);
      cv.scale(t.side);
      if (width != null) pen.strokeWidth = width / t.side;
      cv.drawPath(path, pen);
      cv.restore();
    }
  }

  double wide(MapInk k) {
    final (a, b) = _widths[k]!;
    return a * math.pow(b / a, (zoom - 13) / 5) * scale;
  }

  Paint line(Color c, [StrokeCap cap = StrokeCap.round]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = cap
    ..strokeJoin = StrokeJoin.round
    ..color = c;

  // Pulled toward the land, so they sit as deep on the share card's near-black
  // as on the slate everywhere else.
  final water = Color.lerp(bg, C.mapWater, .75)!;
  each(MapInk.green, Paint()..color = Color.lerp(bg, C.mapGreen, .75)!);
  each(MapInk.water, Paint()..color = water);
  each(MapInk.stream, line(water), width: wide(MapInk.stream));
  if (zoom >= 14) {
    each(MapInk.building,
        Paint()..color = mix(.2 * (zoom - 13.5).clamp(0.0, 1.0)));
  }
  each(MapInk.rail, line(mix(.45), StrokeCap.butt), width: wide(MapInk.rail));
  if (zoom >= 13.5) {
    each(MapInk.path, line(mix(.45)), width: wide(MapInk.path));
  }

  const tones = {
    MapInk.service: .36,
    MapInk.minor: .5,
    MapInk.tertiary: .66,
    MapInk.secondary: .76,
    MapInk.primary: .88,
    MapInk.motorway: 1.0,
  };
  final roads = [
    for (final k in MapInk.values)
      if (k.road && !(k == MapInk.service && zoom < 14)) k,
  ];
  // Every road's dark rim first, so a crossing is open and not a step.
  if (zoom >= 13) {
    for (final k in roads) {
      each(k, line(bg), width: wide(k) + 2 * scale);
    }
  }
  for (final k in roads) {
    each(k, line(mix(tones[k]!)), width: wide(k));
  }

  _names(cv, size, tiles, zoom: zoom, scale: scale, bg: bg, ink: ink);
}

/// Places, then streets by class, each only where it has the room, is whole,
/// and is not a name already standing close by.
void _names(Canvas cv, Size size, List<PlacedTile> tiles,
    {required double zoom,
    required double scale,
    required Color bg,
    required Color ink}) {
  final frame = (Offset.zero & size).deflate(4 * scale);
  // The foot is the credit's: every map prints it there.
  final taken = [
    Rect.fromLTRB(0, size.height - 28 * scale, size.width, size.height),
  ];
  final placed = <String, List<Offset>>{};

  final all = [
    for (final t in tiles)
      for (final n in t.tile.names)
        if (n.place == null
            ? zoom >= (n.road!.index >= MapInk.secondary.index ? 13 : 14.5)
            : n.place! <= (zoom < 11 ? 1 : (zoom < 13 ? 2 : 3)))
          (t, n),
  ];
  int order(MapName n) => n.place ?? 20 - n.road!.index;
  all.sort((a, b) => order(a.$2).compareTo(order(b.$2)));

  for (final (t, n) in all) {
    final near = placed[n.text] ??= [];
    bool close(Offset o) =>
        near.any((q) => (q - o).distance < 220 * scale);
    final isPlace = n.place != null;
    final base = !isPlace ? F.over : (n.place! < 2 ? F.body : F.cap);
    final style = base.copyWith(
      letterSpacing: .2 * scale,
      fontWeight: isPlace ? FontWeight.w700 : FontWeight.w600,
    );
    TextPainter? text, halo;

    /// Draws it centred on [o], turned by [turn]; false when it has no room.
    bool put(Offset o, double turn) {
      final w = text!.width, h = text!.height;
      final cs = math.cos(turn).abs(), sn = math.sin(turn).abs();
      final box = Rect.fromCenter(
          center: o, width: w * cs + h * sn, height: w * sn + h * cs);
      if (!frame.contains(box.topLeft) || !frame.contains(box.bottomRight)) {
        return false;
      }
      final room = box.inflate(3 * scale);
      if (taken.any(room.overlaps)) return false;
      taken.add(room);
      near.add(o);
      halo ??= TextPainter(
          textDirection: TextDirection.ltr,
        textScaler: TextScaler.linear(scale),
          text: TextSpan(
              text: n.text,
              style: style.copyWith(
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeJoin = StrokeJoin.round
                    ..strokeWidth = 2.5 * scale
                    ..color = bg)))
        ..layout();
      cv.save();
      cv.translate(o.dx, o.dy);
      cv.rotate(turn);
      final at = Offset(-w / 2, -h / 2);
      halo!.paint(cv, at);
      text!.paint(cv, at);
      cv.restore();
      return true;
    }

    void measure() => text ??= TextPainter(
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.linear(scale),
        text: TextSpan(
            text: n.text,
            style: style.copyWith(
                color: Color.lerp(ink, C.white, isPlace ? .62 : .42))))
      ..layout();

    Offset pt(int i) =>
        t.at + Offset(n.at[i * 2] * t.side, n.at[i * 2 + 1] * t.side);
    if (isPlace) {
      final o = pt(0);
      if (frame.contains(o) && !close(o)) {
        measure();
        put(o, 0);
      }
    } else {
      final pts = [for (var i = 0; i < n.at.length ~/ 2; i++) pt(i)];
      if (!pts.any(frame.contains) && pts.length > 2) {
        text?.dispose();
        continue;
      }
      measure();
      _along(pts, text!.width, 24 * scale, (a, b) {
        final mid = (a + b) / 2;
        if (close(mid)) return;
        var turn = (b - a).direction;
        // Never upside down.
        if (turn > math.pi / 2) turn -= math.pi;
        if (turn < -math.pi / 2) turn += math.pi;
        put(mid, turn);
      });
    }
    text?.dispose();
    halo?.dispose();
  }
}

/// Offers each stretch of [pts], [want] long and near enough straight, that a
/// name could lie on: a new one starts every [step].
void _along(List<Offset> pts, double want, double step,
    void Function(Offset a, Offset b) offer) {
  final far = <double>[0];
  for (var i = 1; i < pts.length; i++) {
    far.add(far.last + (pts[i] - pts[i - 1]).distance);
  }
  if (far.last < want) return;
  Offset at(double d) {
    var i = 1;
    while (i < far.length - 1 && far[i] < d) {
      i++;
    }
    final len = far[i] - far[i - 1];
    return len == 0
        ? pts[i]
        : Offset.lerp(pts[i - 1], pts[i], (d - far[i - 1]) / len)!;
  }

  // The middle first, then outwards: a name reads best halfway along.
  final slack = far.last - want;
  for (var k = 0.0; k <= slack / 2; k += step) {
    for (final from in {slack / 2 - k, slack / 2 + k}) {
      final a = at(from), b = at(from + want);
      if ((b - a).distance >= want * .985) offer(a, b);
    }
  }
}
