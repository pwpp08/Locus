// A real map under a route, as a still picture.
//
// THIS IS THE ONLY THING IN THE APP THAT TALKS TO A SERVER ABOUT YOUR DATA.
// The z/x/y of a tile is a Web-Mercator encoding of the route's bounding box,
// so asking for one tells openfreemap.org roughly where the session
// happened. Everything else here stays on the phone, so this cannot be
// implicit: [buildRouteMosaic] refuses while [mapTilesAllowed] is off. A card
// with no basemap is still a card: the route draws on the card's own ground.
//
// The tiles are VECTOR tiles (vector_tile.dart): shapes and names, drawn here
// in the app's own colours at the screen's own resolution. So the map is as
// sharp as the text over it, and [RouteMosaic.detail] draws any part of it
// again, closer, instead of stretching pixels.
//
// The share card is EXPORTED: `RenderRepaintBoundary.toImage` runs once and
// whatever is on screen at that instant is what leaves the phone. So this is
// fetch, then paint: every tile is awaited before anything is drawn.
//
// OpenFreeMap's terms, honoured here: a User-Agent that names the app, at most
// [_maxParallel] requests at once, a disk cache, and [kOsmAttribution], which
// the caller MUST render on the card. Tiles without the credit are a licence
// breach, not a design choice.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../state/prefs.dart';
import '../theme.dart';
import 'vector_tile.dart';

/// Required on any card that draws [buildRouteMosaic]'s output: the two credits
/// the data's licences ask for. OpenFreeMap, who serve it, are in Notices.
const kOsmAttribution = '© OpenMapTiles © OpenStreetMap';

/// Whether the user has said the basemap may be fetched. Persisted, like every
/// other outbound path in this app.
const kMapTilesConsent = 'share.map_tiles';

// On by default since the person chose a real map behind workouts
// (2026-11-23); the share sheet still turns it off.
bool get mapTilesAllowed => Prefs.getBool(kMapTilesConsent, true);

void setMapTilesAllowed(bool on) => Prefs.setBool(kMapTilesConsent, on);

/// A vector tile's side in points at its own zoom.
const _tileSize = 512;

/// Requests in flight at once: the most OpenFreeMap allows an app.
const _maxParallel = 4;

/// Per picture, as a runaway guard only. It does not frame the map: the frame
/// is a fixed number of points, so its width in tiles is the same at every
/// zoom and stepping the zoom down would not fetch fewer.
const _maxTiles = 48;

/// The closest and widest a route is framed. Tiles stop at [_deepest] and are
/// drawn larger past it, which costs a vector map nothing.
const _minZoom = 1.0, _maxZoom = 16.5;
const _deepest = 14;

const _userAgent =
    'OpenStrap/1.0 (+https://github.com/abdulsahil/openstrap; local-first '
    'health app; one map per activity)';

/// A drawn basemap, and the route already projected onto it.
class RouteMosaic {
  /// The map. Size is exactly [width] × [height].
  final ui.Image image;

  /// The route in [image]'s pixel space, ready for a `Path`.
  final List<Offset> path;

  final double width, height;

  /// Puts any other point (a fix that arrived after the fetch) on [image].
  final Offset Function(double lat, double lng)? project;

  /// Draws [part] of [image] again at the full size, with the streets and
  /// names that belong at that zoom. Null when its tiles cannot be had.
  final Future<ui.Image?> Function(Rect part)? detail;

  const RouteMosaic(this.image, this.path, this.width, this.height,
      {this.project, this.detail});

  void dispose() => image.dispose();
}

/// Web Mercator, in tile units at [z] — the slippy-map convention, origin at
/// the top-left of the world, `2^z` tiles across.
///
/// Public because it is the one piece of arithmetic here that can be silently,
/// plausibly wrong: an error in it puts a correct-looking route in the wrong
/// country, and the only way to catch that is to pin it against known
/// coordinates. See `test/poster_map_test.dart`.
///
/// Latitude is clamped to the projection's own limit. Mercator has no poles,
/// `tan(90°)` is infinite, and the NaN that follows propagates into a Path and
/// takes the whole card down with it.
({double x, double y}) tileXY(double lat, double lng, int z) {
  final n = math.pow(2, z).toDouble();
  final clamped = lat.clamp(-85.05112878, 85.05112878);
  final rad = clamped * math.pi / 180;
  // Clamped into the grid at the end too: at exactly the latitude limit the
  // arithmetic lands 2.5e-8 the wrong side of zero, which is right to eight
  // decimal places and still a negative tile row.
  return (
    x: (lng.clamp(-180.0, 180.0) + 180) / 360 * n,
    y: ((1 - math.log(math.tan(rad) + 1 / math.cos(rad)) / math.pi) / 2 * n)
        .clamp(0.0, n),
  );
}

Directory? _cacheDir;

Future<File?> _cacheFile(String name) async {
  try {
    _cacheDir ??= Directory('${(await getTemporaryDirectory()).path}/map_tiles')
      ..createSync(recursive: true);
    return File('${_cacheDir!.path}/$name');
  } catch (_) {
    // No cache directory is survivable: every card refetches, which is slower
    // and still correct. It is not a reason to draw no map.
    return null;
  }
}

const _get = {'User-Agent': _userAgent};
String? _template;

/// Where this week's tiles are. The map is rebuilt weekly under a new
/// address, which the server's index names; read once a day.
Future<String?> _address(http.Client client) async {
  if (_template != null) return _template;
  String? read(String s) {
    final t = (jsonDecode(s) as Map)['tiles'];
    return t is List && t.isNotEmpty ? t.first as String : null;
  }

  final f = await _cacheFile('planet.json');
  try {
    if (f != null &&
        f.existsSync() &&
        DateTime.now().difference(f.lastModifiedSync()).inHours < 24) {
      return _template = read(f.readAsStringSync());
    }
  } catch (_) {/* unreadable: ask again */}
  try {
    final res = await client
        .get(Uri.parse('https://tiles.openfreemap.org/planet'), headers: _get)
        .timeout(Motion.tick * 8);
    if (res.statusCode != 200) return null;
    _template = read(res.body);
    try {
      f?.writeAsStringSync(res.body);
    } catch (_) {/* cache is best-effort */}
    return _template;
  } catch (_) {
    return null;
  }
}

/// The last tiles read, so a map redrawn as someone walks or zooms does not
/// go back to the disk for them.
final _held = <(int, int, int), VectorTile>{};

Future<VectorTile?> _tile(int z, int x, int y, http.Client client) async {
  final key = (z, x, y);
  if (_held.remove(key) case final t?) return _held[key] = t;
  VectorTile keep(VectorTile t) {
    _held[key] = t;
    if (_held.length > 24) _held.remove(_held.keys.first);
    return t;
  }

  final f = await _cacheFile('${z}_${x}_$y.pbf');
  try {
    if (f != null && f.existsSync() && f.lengthSync() > 0) {
      return keep(await compute(decodeVectorTile, f.readAsBytesSync()));
    }
  } catch (_) {
    // A truncated cache entry (killed mid-write) is not fatal: refetch it.
  }
  try {
    final from = await _address(client);
    if (from == null) return null;
    final res = await client
        .get(
            Uri.parse(from
                .replaceFirst('{z}', '$z')
                .replaceFirst('{x}', '$x')
                .replaceFirst('{y}', '$y')),
            headers: _get)
        .timeout(Motion.tick * 12);
    if (res.statusCode != 200 && res.statusCode != 204) {
      // The address may have been retired: ask for the new one next time.
      _template = null;
      (await _cacheFile('planet.json'))?.deleteSync();
      return null;
    }
    // Open sea comes back empty.
    if (res.bodyBytes.isEmpty) return keep(VectorTile.empty);
    final t = await compute(decodeVectorTile, res.bodyBytes);
    try {
      f?.writeAsBytesSync(res.bodyBytes);
    } catch (_) {/* cache is best-effort */}
    return keep(t);
  } catch (_) {
    return null;
  }
}

/// Which part of the world a picture shows: pure, so it can be tested. The
/// zoom is the one number here that fails PLAUSIBLY: a wrong one still draws a
/// tidy map, just of the wrong amount of world.
class RouteFrame {
  /// The picture's top left in the world, 0…1 each way, and how many pixels
  /// the whole world would be across.
  final double left, top, world;
  final int width, height;

  /// Pixels to the point.
  final double scale;

  const RouteFrame(
      {required this.left,
      required this.top,
      required this.world,
      required this.width,
      required this.height,
      required this.scale});

  /// As map styles count it: the world is one 512-point tile at zoom 0. Not
  /// whole: a route fills its frame instead of the next step down.
  double get zoom => math.log(world / scale / _tileSize) / math.ln2;

  /// The zoom of the tiles to fetch.
  int get z => zoom.floor().clamp(0, _deepest);

  /// The tile range, x0/y0 inclusive and x1/y1 exclusive.
  int get x0 => (left * (1 << z)).floor();
  int get x1 => ((left + width / world) * (1 << z)).ceil();
  int get y0 => (top * (1 << z)).floor();
  int get y1 => ((top + height / world) * (1 << z)).ceil();
  int get tiles => (x1 - x0) * (y1 - y0);

  Offset project(double lat, double lng) {
    final p = tileXY(lat, lng, 0);
    return Offset((p.x - left) * world, (p.y - top) * world);
  }

  /// Inverse Web Mercator: converts a pixel offset in this frame to (lat, lng).
  (double, double) unproject(Offset px) {
    final x = (left + px.dx / world).clamp(0.0, 1.0);
    final y = (top + px.dy / world).clamp(0.0, 1.0);
    final lng = x * 360.0 - 180.0;
    final n = math.pi - 2.0 * math.pi * y;
    final lat = 180.0 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
    return (lat.clamp(-85.05112878, 85.05112878), lng.clamp(-180.0, 180.0));
  }

  /// [r] of this picture, filling a picture of the same size.
  RouteFrame part(Rect r) => RouteFrame(
      left: left + r.left / world,
      top: top + r.top / world,
      world: world * width / r.width,
      width: width,
      height: height,
      scale: scale);
}

/// The closest view that holds the route inside the padded frame. [pad] is the
/// share of the frame left clear on each side.
///
/// Null when the frame is unusable, or would ask for more than [_maxTiles].
RouteFrame? routeFrame({
  required double loLat,
  required double hiLat,
  required double loLng,
  required double hiLng,
  required int width,
  required int height,
  double scale = 1,
  double pad = .02,
}) {
  if (width <= 0 || height <= 0) return null;
  final a = tileXY(hiLat, loLng, 0), b = tileXY(loLat, hiLng, 0);
  double fit(double px, double span) =>
      span <= 0 ? double.infinity : px * (1 - pad * 2) / span;
  double at(double zoom) => math.pow(2, zoom) * _tileSize * scale;
  final world = math
      .min(fit(width.toDouble(), b.x - a.x), fit(height.toDouble(), b.y - a.y))
      .clamp(at(_minZoom), at(_maxZoom));
  final frame = RouteFrame(
    left: (a.x + b.x) / 2 - width / 2 / world,
    top: (a.y + b.y) / 2 - height / 2 / world,
    world: world,
    width: width,
    height: height,
    scale: scale,
  );
  return frame.tiles > _maxTiles ? null : frame;
}

/// ALL of the frame's tiles or none: a map with a tile missing is drawn,
/// exported and sent with nothing on it saying that it is broken.
Future<ui.Image?> _draw(RouteFrame f, Color bg, Color ink) async {
  final z = f.z, n = 1 << z;
  // Longitude wraps; latitude does not. A row off the top or bottom of the
  // world is not a tile to ask for.
  final want = <(int, int)>[
    for (var x = f.x0; x < f.x1; x++)
      for (var y = f.y0; y < f.y1; y++)
        if (y >= 0 && y < n) (x, y),
  ];
  if (want.isEmpty || want.length > _maxTiles) return null;

  final client = http.Client();
  final got = <PlacedTile>[];
  final side = f.world / n;
  try {
    // Stop at the first failure: there is nothing to gain from the rest.
    for (var i = 0; i < want.length; i += _maxParallel) {
      await Future.wait([
        for (final (x, y) in want.skip(i).take(_maxParallel))
          _tile(z, x % n, y, client).then((t) {
            if (t == null) return;
            got.add((
              tile: t,
              at: Offset((x / n - f.left) * f.world, (y / n - f.top) * f.world),
              side: side,
            ));
          }),
      ]);
      if (got.length < math.min(want.length, i + _maxParallel)) return null;
    }
  } finally {
    client.close();
  }

  final size = Size(f.width.toDouble(), f.height.toDouble());
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Offset.zero & size)..clipRect(Offset.zero & size);
  paintVectorMap(canvas, size, got,
      zoom: f.zoom, scale: f.scale, bg: bg, ink: ink);
  final picture = rec.endRecording();
  final image = await picture.toImage(f.width, f.height);
  picture.dispose();
  return image;
}

/// Fetch a basemap that frames [geo], and project the route onto it.
///
/// [width] and [height] are pixels, [scale] of them to the point, so streets
/// and names come out the same size on every screen.
///
/// Returns null when [mapTilesAllowed] is off, when there is no route, no
/// network, or ANY tile failed, and the caller must then fall back to drawing
/// the route on its own.
Future<RouteMosaic?> buildRouteMosaic(
  List<(double lat, double lng)> geo, {
  required int width,
  required int height,
  required double scale,
  required Color bg,
  required Color ink,
  double pad = .02,
}) async {
  // The consent boundary, at the door rather than at each caller.
  if (!mapTilesAllowed) return null;
  if (geo.length < 2 || width <= 0 || height <= 0) return null;

  var loLat = geo.first.$1, hiLat = loLat;
  var loLng = geo.first.$2, hiLng = loLng;
  for (final (lat, lng) in geo) {
    if (lat.isNaN || lng.isNaN) return null;
    loLat = math.min(loLat, lat);
    hiLat = math.max(hiLat, lat);
    loLng = math.min(loLng, lng);
    hiLng = math.max(hiLng, lng);
  }

  final frame = routeFrame(
    loLat: loLat,
    hiLat: hiLat,
    loLng: loLng,
    hiLng: hiLng,
    width: width,
    height: height,
    scale: scale,
    pad: pad,
  );
  if (frame == null) return null;
  final image = await _draw(frame, bg, ink);
  if (image == null) return null;
  return RouteMosaic(
    image,
    [for (final (lat, lng) in geo) frame.project(lat, lng)],
    width.toDouble(),
    height.toDouble(),
    project: frame.project,
    detail: (part) async =>
        mapTilesAllowed ? _draw(frame.part(part), bg, ink) : null,
  );
}

/// Renders the vector basemap for an arbitrary [RouteFrame]. Respects
/// [mapTilesAllowed] and returns null when tiles cannot be fetched.
Future<ui.Image?> fetchMapTilesForFrame(
  RouteFrame frame, {
  Color bg = C.startMap,
  Color ink = C.mapInk,
}) async {
  if (!mapTilesAllowed) return null;
  if (frame.width <= 0 || frame.height <= 0 || frame.tiles > _maxTiles) {
    return null;
  }
  return _draw(frame, bg, ink);
}
