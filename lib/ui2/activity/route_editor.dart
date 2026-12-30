// route_editor.dart — post-activity distance entry and interactive map route
// marking for GPS-trackable activities (run, walk, ride, hike, etc.).
//
// Reuses the app's existing Web-Mercator vector tile renderer (tiles.dart) and
// haversine distance math (route_math.dart) with zero new dependencies.
// Marked routes store real tapped (lat, lng) waypoints with evenly spaced
// timestamps across [startSec, endSec] and NULL alt/accuracy/speed (never
// fabricating GPS telemetry). Manual distance stores only `sessions.distance_m`
// with no fake route points.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../data/db.dart';
import '../../gps/route_math.dart' as rmath;
import '../../gps/route_models.dart';
import '../ui2.dart';
import 'catalogue.dart';
import 'tiles.dart';

const Set<String> _kJourneyActivities = {
  'Hiking',
  'Trail running',
  'Mountain biking',
  'Skiing',
  'Snowboarding',
  'Cross country skiing',
  'Ski touring',
  'Mountaineering',
  'Snowshoeing',
};

/// True for any activity that can meaningfully carry a GPS route or distance
/// (running, walking, cycling, hiking, rowing, skiing, etc.).
bool canActivityHaveRoute(Activity a) =>
    a.track == Track.distance || _kJourneyActivities.contains(a.name);

/// Total geodesic length of an ordered list of `(lat, lng)` waypoints (metres).
double polylineDistanceMeters(List<(double, double)> waypoints) {
  if (waypoints.length < 2) return 0;
  var total = 0.0;
  for (var i = 1; i < waypoints.length; i++) {
    final a = waypoints[i - 1];
    final b = waypoints[i];
    total += rmath.haversineMeters(a.$1, a.$2, b.$1, b.$2);
  }
  return total;
}

/// Converts marked `(lat, lng)` waypoints into `workout_route` DB points with
/// evenly-spaced timestamps inside `[startSec, endSec]` and null GPS telemetry.
List<RoutePoint> buildManualRoutePoints(
  List<(double, double)> waypoints, {
  required int startSec,
  required int endSec,
}) {
  if (waypoints.isEmpty) return const [];
  final sMs = startSec * 1000;
  final eMs = math.max(endSec, startSec + waypoints.length) * 1000;
  final spanMs = eMs - sMs;
  final denom = math.max(1, waypoints.length - 1);
  return [
    for (var i = 0; i < waypoints.length; i++)
      RoutePoint(
        seq: i,
        tsMs: sMs + (spanMs * i / denom).round(),
        lat: waypoints[i].$1,
        lng: waypoints[i].$2,
        alt: null,
        accuracy: null,
        speed: null,
      ),
  ];
}

/// Result of [openDistanceSheet]: `saved` distinguishes cancelling from clearing.
typedef DistanceEditResult = ({bool saved, double? meters});

/// Opens a sheet to enter or clear a manual distance (km or mi).
Future<DistanceEditResult?> openDistanceSheet(
  BuildContext context, {
  double? initialMeters,
  required bool imperial,
}) {
  final unit = imperial ? 'mi' : 'km';
  final factor = imperial ? rmath.kMetersPerMile : rmath.kMetersPerKm;
  final initText = initialMeters != null && initialMeters > 0
      ? (initialMeters / factor).toStringAsFixed(2)
      : '';
  final ctrl = TextEditingController(text: initText);

  return AppSheet.show<DistanceEditResult>(
    context,
    title: 'DISTANCE ($unit)',
    child: Builder(builder: (c) {
      final p = P.of(c);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Enter the distance you covered. Saved as a manual figure — no fake GPS route or splits are created.',
            style: F.cap.copyWith(color: p.ink2, height: 1.4),
          ),
          const SizedBox(height: S.x4),
          AppField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            label: 'Distance ($unit)',
            hint: '0.00 $unit',
            bare: true,
            textStyle: F.t1.copyWith(color: p.ink),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: S.x5),
          BigButton(
            'Save distance',
            color: C.dialStrain,
            onTap: () {
              final raw = ctrl.text.trim().replaceAll(',', '.');
              if (raw.isEmpty) {
                Navigator.of(c).pop((saved: true, meters: null));
                return;
              }
              final val = double.tryParse(raw);
              if (val == null || !val.isFinite || val <= 0 || val > 1000) {
                ScaffoldMessenger.of(c).showSnackBar(
                  SnackBar(
                    content: Text('Enter a valid distance in $unit (0–1000).'),
                  ),
                );
                return;
              }
              Navigator.of(c).pop((saved: true, meters: val * factor));
            },
          ),
          if (initialMeters != null && initialMeters > 0) ...[
            const SizedBox(height: S.x3),
            Center(
              child: TextAction(
                'Clear distance',
                () => Navigator.of(c).pop((saved: true, meters: null)),
              ),
            ),
          ],
        ],
      );
    }),
  ).whenComplete(ctrl.dispose);
}

/// Interactive full-screen route drawer. Resolves `true` if a route (or clear)
/// was persisted to SQLite.
Future<bool?> openRouteEditor(
  BuildContext context, {
  required String sessionId,
  required int startSec,
  required int endSec,
  required bool imperial,
  List<(double, double)> initialPoints = const [],
}) =>
    Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => RouteEditorScreen(
          sessionId: sessionId,
          startSec: startSec,
          endSec: endSec,
          imperial: imperial,
          initialPoints: initialPoints,
        ),
      ),
    );

class RouteEditorScreen extends StatefulWidget {
  final String sessionId;
  final int startSec;
  final int endSec;
  final bool imperial;
  final List<(double, double)> initialPoints;

  const RouteEditorScreen({
    super.key,
    required this.sessionId,
    required this.startSec,
    required this.endSec,
    required this.imperial,
    this.initialPoints = const [],
  });

  @override
  State<RouteEditorScreen> createState() => _RouteEditorScreenState();
}

class _RouteEditorScreenState extends State<RouteEditorScreen> {
  static const double _tileSize = 512;

  late final List<(double, double)> _points = [...widget.initialPoints];
  // Default center: Budapest/Central Europe when no existing route or GPS yet;
  // automatically replaced by existing route centroid or device location.
  late double _centerLat;
  late double _centerLng;
  double _zoom = 13.5;

  ui.Image? _mapImage;
  RouteFrame? _mapFrame;
  Size _canvasSize = Size.zero;
  bool _fetching = false;
  bool _saving = false;
  int _fetchGen = 0;
  Timer? _fetchDebounce;
  Offset? _lastDragPos;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    if (_points.isNotEmpty) {
      var sumLat = 0.0, sumLng = 0.0;
      for (final pt in _points) {
        sumLat += pt.$1;
        sumLng += pt.$2;
      }
      _centerLat = sumLat / _points.length;
      _centerLng = sumLng / _points.length;
      _zoom = _points.length >= 2 ? 14.0 : 14.5;
    } else {
      _centerLat = 47.4979;
      _centerLng = 19.0402;
      unawaited(_centerOnCurrentLocation(silent: true));
    }
  }

  @override
  void dispose() {
    _fetchDebounce?.cancel();
    _mapImage?.dispose();
    super.dispose();
  }

  RouteFrame _currentFrame(Size size, double dpr) {
    final w = (size.width * dpr).round().clamp(1, 4096);
    final h = (size.height * dpr).round().clamp(1, 4096);
    final world = math.pow(2, _zoom) * _tileSize * dpr;
    final cxy = tileXY(_centerLat, _centerLng, 0);
    return RouteFrame(
      left: cxy.x - w / 2 / world,
      top: cxy.y - h / 2 / world,
      world: world,
      width: w,
      height: h,
      scale: dpr,
    );
  }

  void _scheduleFetch(Size size, double dpr) {
    if (!mapTilesAllowed || size.isEmpty) return;
    _fetchDebounce?.cancel();
    _fetchDebounce = Timer(Motion.base, () {
      if (!mounted) return;
      unawaited(_fetchTiles(size, dpr));
    });
  }

  Future<void> _fetchTiles(Size size, double dpr) async {
    if (_fetching) return;
    final frame = _currentFrame(size, dpr);
    final gen = ++_fetchGen;
    _fetching = true;
    try {
      final img = await fetchMapTilesForFrame(
        frame,
        bg: C.startMap,
        ink: C.mapInk,
      );
      if (!mounted || gen != _fetchGen) {
        img?.dispose();
        return;
      }
      if (img != null) {
        final old = _mapImage;
        setState(() {
          _mapImage = img;
          _mapFrame = frame;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      }
    } finally {
      _fetching = false;
    }
  }

  Future<void> _centerOnCurrentLocation({bool silent = false}) async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && !silent) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Motion.tick * 6,
        ),
      );
      if (!mounted) return;
      setState(() {
        _centerLat = pos.latitude;
        _centerLng = pos.longitude;
        _zoom = 14.5;
      });
      if (_canvasSize != Size.zero) {
        _scheduleFetch(_canvasSize, MediaQuery.devicePixelRatioOf(context));
      }
    } catch (_) {
      // Best-effort location centering only.
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Offset? _downPos;
  bool _dragged = false;

  void _onPointerDown(PointerDownEvent e) {
    _downPos = e.localPosition;
    _lastDragPos = e.localPosition;
    _dragged = false;
  }

  void _onPointerMove(PointerMoveEvent e, double dpr) {
    final prev = _lastDragPos;
    _lastDragPos = e.localPosition;
    if (prev == null || _canvasSize.isEmpty) return;
    final start = _downPos;
    if (start != null && (e.localPosition - start).distance > 8) {
      _dragged = true;
    }
    if (!_dragged) return;
    final dx = (e.localPosition.dx - prev.dx) * dpr;
    final dy = (e.localPosition.dy - prev.dy) * dpr;
    final world = math.pow(2, _zoom) * _tileSize * dpr;
    final cxy = tileXY(_centerLat, _centerLng, 0);
    final nx = (cxy.x - dx / world).clamp(0.0, 1.0);
    final ny = (cxy.y - dy / world).clamp(0.0, 1.0);
    final lng = nx * 360.0 - 180.0;
    final n = math.pi - 2.0 * math.pi * ny;
    final lat = 180.0 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
    setState(() {
      _centerLat = lat.clamp(-85.05112878, 85.05112878);
      _centerLng = lng.clamp(-180.0, 180.0);
    });
    _scheduleFetch(_canvasSize, dpr);
  }

  void _onPointerUp(PointerUpEvent e, double dpr) {
    final wasTap = !_dragged && _canvasSize != Size.zero;
    _downPos = null;
    _lastDragPos = null;
    _dragged = false;
    if (!wasTap) return;
    final frame = _currentFrame(_canvasSize, dpr);
    final px = Offset(
      e.localPosition.dx * dpr,
      e.localPosition.dy * dpr,
    );
    final ll = frame.unproject(px);
    setState(() => _points.add(ll));
  }

  void _onZoom(double delta, double dpr) {
    setState(() => _zoom = (_zoom + delta).clamp(3.0, 17.0));
    if (_canvasSize != Size.zero) _scheduleFetch(_canvasSize, dpr);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final routePts = buildManualRoutePoints(
        _points,
        startSec: widget.startSec,
        endSec: widget.endSec,
      );
      final rows = [for (final pt in routePts) pt.toRow(widget.sessionId)];
      final dist = polylineDistanceMeters(_points);
      await LocalDb.replaceRoutePoints(
        widget.sessionId,
        rows,
        distanceMeters: rows.length >= 2 ? dist : null,
        updateDistance: true,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save route: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final dpr = MediaQuery.devicePixelRatioOf(c);
    final meters = polylineDistanceMeters(_points);
    final factor =
        widget.imperial ? rmath.kMetersPerMile : rmath.kMetersPerKm;
    final unit = widget.imperial ? 'mi' : 'km';
    final distText = (meters / factor).toStringAsFixed(2);

    return Scaffold(
      backgroundColor: C.startMap,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(S.x2, S.x2, S.x4, S.x2),
              child: Row(
                children: [
                  Pressable(
                    onTap: () => Navigator.of(c).pop(false),
                    semanticLabel: 'Cancel',
                    child: SizedBox(
                      width: S.tap,
                      height: S.tap,
                      child: Icon(LucideIcons.x, size: I.lg, color: p.ink),
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MARK ROUTE',
                          style: F.caps.copyWith(color: p.ink),
                        ),
                        Text(
                          '$distText $unit · ${_points.length} ${_points.length == 1 ? 'point' : 'points'}',
                          style: F.cap.copyWith(color: p.ink2),
                        ),
                      ],
                    ),
                  ),
                  Pressable(
                    onTap: _points.length >= 2 && !_saving
                        ? () => unawaited(_save())
                        : _points.isEmpty && widget.initialPoints.isNotEmpty && !_saving
                            ? () => unawaited(_save())
                            : null,
                    semanticLabel: 'Save route',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: S.x4,
                        vertical: S.x2,
                      ),
                      decoration: BoxDecoration(
                        color: (_points.length >= 2 ||
                                (_points.isEmpty &&
                                    widget.initialPoints.isNotEmpty))
                            ? C.dialStrain
                            : p.card,
                        borderRadius: R.rPill,
                      ),
                      child: Text(
                        _points.isEmpty && widget.initialPoints.isNotEmpty
                            ? 'CLEAR'
                            : 'SAVE',
                        style: F.caps.copyWith(
                          color: (_points.length >= 2 ||
                                  (_points.isEmpty &&
                                      widget.initialPoints.isNotEmpty))
                              ? DC.bgFoot
                              : p.ink3,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Hint bar
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
              color: p.card.withValues(alpha: 0.7),
              child: Text(
                'Tap on the map to add waypoints in order. Drag to pan.',
                style: F.cap.copyWith(color: p.ink2),
                textAlign: TextAlign.center,
              ),
            ),
            // Interactive map area
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) {
                  final size = box.biggest;
                  if (_canvasSize != size) {
                    _canvasSize = size;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _scheduleFetch(size, dpr);
                    });
                  }
                  final liveFrame = _currentFrame(size, dpr);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      PointerPad(
                        semanticLabel: 'Route map canvas',
                        onDown: _onPointerDown,
                        onMove: (e) => _onPointerMove(e, dpr),
                        onUp: (e) => _onPointerUp(e, dpr),
                        onCancel: (_) {
                          _downPos = null;
                          _lastDragPos = null;
                          _dragged = false;
                        },
                        child: CustomPaint(
                          size: size,
                          painter: _RouteEditorPainter(
                            image: _mapImage,
                            imageFrame: _mapFrame,
                            liveFrame: liveFrame,
                            dpr: dpr,
                            points: _points,
                          ),
                        ),
                      ),
                      // Map controls
                      Positioned(
                        right: S.x3,
                        bottom: S.x4,
                        child: Column(
                          children: [
                            _mapBtn(LucideIcons.plus, 'Zoom in',
                                () => _onZoom(1.0, dpr)),
                            const SizedBox(height: S.x2),
                            _mapBtn(LucideIcons.minus, 'Zoom out',
                                () => _onZoom(-1.0, dpr)),
                            const SizedBox(height: S.x2),
                            _mapBtn(
                              _locating
                                  ? LucideIcons.loader
                                  : LucideIcons.target,
                              'My location',
                              () => unawaited(_centerOnCurrentLocation()),
                            ),
                          ],
                        ),
                      ),
                      if (_mapImage != null)
                        Positioned(
                          left: S.x3,
                          bottom: S.x3,
                          child: Text(
                            kOsmAttribution,
                            style: F.over.copyWith(
                              color: C.white.withValues(alpha: .55),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            // Bottom toolbar
            Container(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x4),
              color: p.bg,
              child: Row(
                children: [
                  Expanded(
                    child: _toolBtn(
                      p,
                      LucideIcons.undo2,
                      'Undo',
                      _points.isNotEmpty
                          ? () => setState(() => _points.removeLast())
                          : null,
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: _toolBtn(
                      p,
                      LucideIcons.repeat,
                      'Close loop',
                      _points.length >= 2 && _points.last != _points.first
                          ? () => setState(() => _points.add(_points.first))
                          : null,
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: _toolBtn(
                      p,
                      LucideIcons.trash2,
                      'Clear',
                      _points.isNotEmpty
                          ? () => setState(() => _points.clear())
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mapBtn(IconData icon, String label, VoidCallback onTap) => Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          width: S.tap,
          height: S.tap,
          decoration: BoxDecoration(
            color: C.char.withValues(alpha: 0.92),
            borderRadius: R.rMd,
            border: Border.all(color: C.white.withValues(alpha: 0.1)),
          ),
          child: Icon(icon, size: I.md, color: C.white),
        ),
      );

  Widget _toolBtn(P p, IconData icon, String label, VoidCallback? onTap) {
    final enabled = onTap != null;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: R.rMd,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: I.sm, color: enabled ? p.ink : p.ink3),
            const SizedBox(width: S.x2),
            Text(
              label,
              style: F.cap.copyWith(
                color: enabled ? p.ink : p.ink3,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteEditorPainter extends CustomPainter {
  final ui.Image? image;
  final RouteFrame? imageFrame;
  final RouteFrame liveFrame;
  final double dpr;
  final List<(double, double)> points;

  const _RouteEditorPainter({
    required this.image,
    required this.imageFrame,
    required this.liveFrame,
    required this.dpr,
    required this.points,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = C.startMap);

    final img = image;
    final imf = imageFrame;
    if (img != null && imf != null) {
      // Draw the last fetched vector tile image transformed to the live frame
      // so panning & zooming feel instantaneous while fresh tiles load.
      final scale = liveFrame.world / imf.world;
      final tl = Offset(
        (imf.left - liveFrame.left) * liveFrame.world / dpr,
        (imf.top - liveFrame.top) * liveFrame.world / dpr,
      );
      final dstW = imf.width * scale / dpr;
      final dstH = imf.height * scale / dpr;
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(tl.dx, tl.dy, dstW, dstH),
        Paint()..filterQuality = FilterQuality.low,
      );
    } else {
      // Subtle offline grid so tapping waypoints still has clear visual scale.
      final gridPaint = Paint()
        ..color = C.white.withValues(alpha: 0.06)
        ..strokeWidth = 1;
      const step = 48.0;
      for (var x = 0.0; x < size.width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      }
      for (var y = 0.0; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      }
    }

    Offset toScreen((double, double) ll) {
      final px = liveFrame.project(ll.$1, ll.$2);
      return Offset(px.dx / dpr, px.dy / dpr);
    }

    if (points.length >= 2) {
      final path = Path();
      final first = toScreen(points.first);
      path.moveTo(first.dx, first.dy);
      for (final pt in points.skip(1)) {
        final o = toScreen(pt);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = C.dialStrain,
      );
    }

    for (var i = 0; i < points.length; i++) {
      final o = toScreen(points[i]);
      final isFirst = i == 0;
      final isLast = i == points.length - 1;
      final fill = isFirst
          ? C.optimal
          : isLast
              ? C.dialStrain
              : C.white;
      canvas.drawCircle(o, isFirst || isLast ? 8 : 5, Paint()..color = DC.bgFoot);
      canvas.drawCircle(o, isFirst || isLast ? 6 : 3.5, Paint()..color = fill);
    }
  }

  @override
  bool shouldRepaint(covariant _RouteEditorPainter old) =>
      old.image != image ||
      old.imageFrame != imageFrame ||
      old.liveFrame.left != liveFrame.left ||
      old.liveFrame.top != liveFrame.top ||
      old.liveFrame.world != liveFrame.world ||
      old.points.length != points.length ||
      true;
}
