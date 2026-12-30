// A WORKOUT, opened from My Day: its strain against the same sport's last
// thirty days, its heart rate over the session (and a little either side),
// the five zones it spent time in — each one a door that lights its own
// stretches on the chart — the route when one was recorded, and four key
// figures against that sport's own month. Every comparison is with the SAME
// activity: a run against runs, a ride against rides.
//
// Nothing here is invented to fill a slot. A figure the session did not
// record is a dash, a comparison with no other session of the sport is left
// off, and the map section is not drawn at all without a route.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../compute/whoop_scores.dart' show kWhoopMuscularTypes;
import '../../data/db.dart';
import '../../data/local_repository.dart';
import '../../gps/route_models.dart';
import '../../state/app_state.dart';
import '../../state/clock_format.dart';
import '../activity/catalogue.dart';
import '../activity/exercise_image.dart';
import '../activity/load_split.dart' show muscularShare;
import '../activity/route_editor.dart'
    show canActivityHaveRoute, openDistanceSheet, openRouteEditor;
import '../activity/share.dart' show ShareSheet;
import '../activity/summary.dart' show LoggedSet, StrengthLog;
import '../activity/tiles.dart';
import '../ui2.dart';
import 'home_screen.dart' show repoOf, unitsOf;
import 'add_activity.dart' show openEditActivity;
import 'heart_rate_settings.dart' show HeartRateSettingsScreen;
import 'log_workout.dart' show bumpInsights;
import 'window_editor.dart' show HrPoint;
import 'workout_screen.dart' show sessionResultOf;

/// The five zone hues, Z1…Z5.
const _zoneColors = [
  C.refZone1,
  C.refZone2,
  C.refZone3,
  C.refZone4,
  C.refZone5,
];

/// The same sport's last thirty days, this session left out.
class SportAverage {
  final double? strain, calories, avgHr, maxHr, durationSec;

  /// Per zone, the middle half of the sport's sessions' share of their time
  /// there (0…1), or null with too few sessions to say.
  final List<(double, double)?> typical;

  const SportAverage({
    this.strain,
    this.calories,
    this.avgHr,
    this.maxHr,
    this.durationSec,
    this.typical = const [null, null, null, null, null],
  });
}

/// Whether a session that started at [ts] belongs to the thirty days before
/// the one that started at [start] (both epoch seconds).
@visibleForTesting
bool isInPriorMonth(int? ts, int start) =>
    ts != null && ts < start && ts >= start - 30 * 86400;

class WorkoutDetail {
  final String id, type;
  final Activity activity;
  final int start, end;
  final double? strain;
  final int? calories, avgHr, maxHr;

  /// The heart rate over [from]…[to], a little wider than the session.
  final List<HrPoint> hr;

  /// How this session's strain grew, minute by minute: the headline strain
  /// re-scored over each growing stretch of the session, exactly what the live
  /// gauge showed. Empty when it cannot be rebuilt (the band's seconds are
  /// pruned, an anchor is missing) or when it would end anywhere but at
  /// [strain] — two figures for one quantity is the worse answer.
  final List<HrPoint> strainCurve;
  final int from, to;

  /// The five zones' lower edges in bpm, or null when no set was banked.
  final List<int>? zoneLo;

  /// Seconds in each zone, and when (epoch-second runs) the session was there.
  final List<int> zoneSec;
  final List<List<(int, int)>> zoneRuns;

  final SportAverage avg;
  final WorkoutRoute? route;

  /// Explicitly entered (or route-derived) distance in metres stored on
  /// `sessions.distance_m`. Used when no GPS route exists so manual distance
  /// stays honest (no fake GPS path or splits).
  final double? manualDistanceMeters;

  /// Seconds under zone 1's floor, or null when the band's seconds are gone
  /// and only the five zones' minutes were banked.
  final int? zone0Sec;

  /// The sets logged in a strength session, in order, and which of them beat
  /// the exercise's best from before the session (same length as the sets).
  final StrengthLog strength;
  final List<bool> strengthPr;

  const WorkoutDetail({
    required this.id,
    required this.type,
    required this.activity,
    required this.start,
    required this.end,
    this.strain,
    this.calories,
    this.avgHr,
    this.maxHr,
    this.hr = const [],
    this.strainCurve = const [],
    required this.from,
    required this.to,
    this.zoneLo,
    this.zoneSec = const [0, 0, 0, 0, 0],
    this.zoneRuns = const [[], [], [], [], []],
    this.avg = const SportAverage(),
    this.route,
    this.manualDistanceMeters,
    this.zone0Sec,
    this.strength = StrengthLog.empty,
    this.strengthPr = const [],
  });

  int get durationSec => end - start;

  /// The strain built up by [t]: the last whole minute's, 0 before the
  /// first one ends, null outside the session or with no curve.
  double? strainAt(int t) {
    if (strainCurve.isEmpty || t < start || t > end) return null;
    double v = 0;
    for (final e in strainCurve) {
      if (e.t > t) break;
      v = e.v;
    }
    return v;
  }

  /// Which zone [bpm] is in, 0…4, or -1 under zone 1.
  int zoneOf(double bpm) {
    final lo = zoneLo;
    if (lo == null) return -1;
    for (var i = 4; i >= 0; i--) {
      if (bpm >= lo[i]) return i;
    }
    return -1;
  }

  static Future<WorkoutDetail> load(
    LocalRepository repo,
    Map<String, dynamic> s,
  ) async {
    final id = (s['id'] as String?) ?? '';
    final type = (s['type'] as String?) ?? 'other';
    final a =
        activityByName(type) ??
        Activity(type, LucideIcons.activity, C.dialStrain, Track.duration, 5.0);
    final start = (s['start_ts'] as num?)?.toInt() ?? 0;
    final end =
        (s['end_ts'] as num?)?.toInt() ??
        start + ((s['duration_min'] as num?)?.toInt() ?? 0) * 60;
    var w = <String, dynamic>{};
    try {
      if (id.isNotEmpty) w = await repo.getWorkout(id);
    } catch (_) {}
    num? n(String k) => (w[k] ?? s[k]) as num?;

    // The view: the session and a twelfth of it (a minute at least) either
    // side, so the climb into it and the fall out of it both show.
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final pad = math.max(60, (end - start) ~/ 12);
    final from = start - pad, to = math.min(end + pad, nowSec);

    // Zone edges: the set the session was binned with.
    List<int>? lo;
    final bands = w['zone_bands'];
    if (bands is List && bands.length == 5) {
      final l = [
        for (final b in bands)
          if (b is Map && b['lo'] is num) (b['lo'] as num).round(),
      ];
      if (l.length == 5) lo = l;
    }
    int zoneOf(num bpm) {
      if (lo == null) return -1;
      for (var i = 4; i >= 0; i--) {
        if (bpm >= lo[i]) return i;
      }
      return -1;
    }

    // The heart rate: the band's seconds while they are kept, in buckets fine
    // enough to show the shape; the banked minute curve after that.
    var sec = <(int, int)>[];
    try {
      final rows = await LocalDb.hrSamplesInRange(from, to);
      sec = [
        for (final r in rows)
          if (r['rec_ts'] is num && r['hr'] is num)
            ((r['rec_ts'] as num).toInt(), (r['hr'] as num).toInt()),
      ];
    } catch (_) {}
    final hr = <HrPoint>[];
    final zoneSec = [0, 0, 0, 0, 0];
    int? zone0Sec;
    final runs = <List<(int, int)>>[[], [], [], [], []];
    void addRun(int z, int a, int b) {
      if (z < 0) return;
      final r = runs[z];
      if (r.isNotEmpty && a - r.last.$2 <= 5) {
        r[r.length - 1] = (r.last.$1, b);
      } else {
        r.add((a, b));
      }
    }

    if (sec.isNotEmpty) {
      final bucket = math.max(5, (to - from) ~/ 160);
      var b0 = sec.first.$1 ~/ bucket, sum = 0, cnt = 0;
      for (final (t, v) in sec) {
        final b = t ~/ bucket;
        if (b != b0 && cnt > 0) {
          hr.add((t: b0 * bucket + bucket ~/ 2, v: sum / cnt));
          sum = 0;
          cnt = 0;
        }
        b0 = b;
        sum += v;
        cnt++;
      }
      if (cnt > 0) hr.add((t: b0 * bucket + bucket ~/ 2, v: sum / cnt));
      // Seconds in each zone, inside the session only; a gap of more than
      // five seconds counts as five, not as time spent.
      for (var i = 0; i < sec.length; i++) {
        final (t, v) = sec[i];
        if (t < start || t > end) continue;
        final next = i + 1 < sec.length ? sec[i + 1].$1 : t + 1;
        final dt = (next - t).clamp(0, 5);
        final z = zoneOf(v);
        if (z >= 0) {
          zoneSec[z] += dt;
        } else if (lo != null) {
          zone0Sec = (zone0Sec ?? 0) + dt;
        }
        addRun(z, t, t + dt);
      }
    } else {
      final curve = w['hr'];
      if (curve is List) {
        for (final e in curve) {
          if (e is Map && e['t'] is num && e['v'] is num) {
            final t = (e['t'] as num).toInt();
            if (t >= from && t <= to) {
              hr.add((t: t, v: (e['v'] as num).toDouble()));
            }
            if (t >= start && t < end) addRun(zoneOf(e['v'] as num), t, t + 60);
          }
        }
      }
      final zm = w['zone_min'] ?? s['zone_min'];
      if (zm is List && zm.length == 5) {
        for (var i = 0; i < 5; i++) {
          zoneSec[i] = (((zm[i] as num?) ?? 0) * 60).round();
        }
      }
    }

    // The same sport over the thirty days BEFORE this session, so an old
    // workout is compared with what was typical then. The query counts back
    // from today, so ask far enough and cut the window here.
    var avg = const SportAverage();
    try {
      final rows = (await repo.getWorkouts(
          range: nowSec - start < 59 * 86400 ? 'quarter' : 'all'))['workouts'];
      final same = [
        for (final r in (rows is List ? rows : const []))
          if (r is Map &&
              r['id'] != id &&
              isInPriorMonth((r['start_ts'] as num?)?.toInt(), start) &&
              (r['type'] as String?)?.toLowerCase() == type.toLowerCase())
            r.cast<String, dynamic>(),
      ];
      double? mean(Iterable<num?> xs) {
        final v = [
          for (final x in xs)
            if (x != null) x.toDouble(),
        ];
        return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
      }

      final typical = <(double, double)?>[];
      for (var z = 0; z < 5; z++) {
        final fr = <double>[
          for (final r in same)
            if (r['zone_min'] is List &&
                (r['zone_min'] as List).length == 5 &&
                ((r['duration_min'] as num?) ?? 0) > 0)
              (((r['zone_min'] as List)[z] as num?) ?? 0) /
                  (r['duration_min'] as num),
        ]..sort();
        if (fr.length < 3) {
          typical.add(null);
          continue;
        }
        double q(double p) => fr[((fr.length - 1) * p).round()];
        var a = q(.25), b = q(.75);
        // A range too narrow to see is drawn as a sliver around the middle.
        if (b - a < .04) {
          final m = q(.5);
          a = math.max(0, m - .02);
          b = math.min(1, m + .02);
        }
        typical.add((a.clamp(0.0, 1.0), b.clamp(0.0, 1.0)));
      }
      avg = SportAverage(
        strain: mean(same.map((r) => r['strain'] as num?)),
        calories: mean(same.map((r) => r['calories'] as num?)),
        avgHr: mean(same.map((r) => r['avg_hr'] as num?)),
        maxHr: mean(same.map((r) => r['max_hr'] as num?)),
        durationSec: mean(
          same.map((r) {
            final m = r['duration_min'] as num?;
            return m == null ? null : m * 60;
          }),
        ),
        typical: typical,
      );
    } catch (_) {}

    WorkoutRoute? route;
    try {
      if (id.isNotEmpty) {
        final r = await repo.getWorkoutRoute(id);
        if (r != null && r.hasPath) route = r;
      }
    } catch (_) {}

    double? manualDistanceMeters = (s['distance_m'] as num?)?.toDouble();
    try {
      if (id.isNotEmpty) {
        final row = await LocalDb.session(id);
        manualDistanceMeters = (row?['distance_m'] as num?)?.toDouble();
      }
    } catch (_) {}

    // The sets of a strength session, and the ones that beat what the same
    // exercise had done before it started.
    var strength = StrengthLog.empty;
    var strengthPr = <bool>[];
    try {
      if (id.isNotEmpty) {
        final rows = await LocalDb.strengthSets(id);
        if (rows.isNotEmpty) {
          strength = StrengthLog([
            for (final r in rows)
              LoggedSet(
                (r['exercise_key'] as String?) ?? '',
                (r['reps'] as num?)?.toInt() ?? 0,
                loadKg: (r['load_kg'] as num?)?.toDouble(),
                at: DateTime.fromMillisecondsSinceEpoch(
                  ((r['at_ts'] as num?)?.toInt() ?? 0) * 1000,
                ),
              ),
          ]);
          final best = <String, double>{};
          for (final k in strength.exercises) {
            var b = 0.0;
            for (final r in await LocalDb.recentSetsFor(k, limit: 400)) {
              if (r['session_id'] == id) continue;
              if (((r['at_ts'] as num?)?.toInt() ?? 0) >= start) continue;
              final v = _setScore(
                (r['load_kg'] as num?)?.toDouble(),
                (r['reps'] as num?)?.toInt() ?? 0,
              );
              if (v > b) b = v;
            }
            best[k] = b;
          }
          for (final s in strength.sets) {
            final v = _setScore(s.loadKg, s.reps);
            final b = best[s.exerciseKey] ?? 0;
            strengthPr.add(b > 0 && v > b);
            if (v > b) best[s.exerciseKey] = v;
          }
        }
      }
    } catch (_) {
      strength = StrengthLog.empty;
      strengthPr = [];
    }

    final strain = n('strain')?.toDouble();
    var curve = <HrPoint>[];
    try {
      curve = [
        for (final e in await repo.sessionStrainCurve({...s, ...w}))
          (t: e.t, v: e.v),
      ];
    } catch (_) {}
    // The curve has to end where the headline does. A live score the
    // re-score did not reproduce (an incomplete window) would leave the line
    // stopping at one figure under a headline saying another.
    if (strain == null ||
        curve.isEmpty ||
        (curve.last.v - strain).abs() > .15) {
      curve = const [];
    }

    return WorkoutDetail(
      id: id,
      type: type,
      activity: a,
      start: start,
      end: end,
      strain: strain,
      calories: n('calories')?.round(),
      avgHr: n('avg_hr')?.round(),
      maxHr: n('max_hr')?.round(),
      hr: hr,
      strainCurve: curve,
      from: from,
      to: math.max(to, end),
      zoneLo: lo,
      zoneSec: zoneSec,
      zoneRuns: runs,
      avg: avg,
      route: route,
      manualDistanceMeters: manualDistanceMeters,
      zone0Sec: zone0Sec,
      strength: strength,
      strengthPr: strengthPr,
    );
  }

  /// What a set counts for a record: its load, or its reps with no load.
  static double _setScore(double? kg, int reps) =>
      kg != null && kg > 0 ? kg : reps.toDouble();
}

/// Opens a session from My Day. Resolves true when it was deleted or edited.
class WorkoutDetailScreen extends StatefulWidget {
  final Map<String, dynamic> session;

  /// Handed in by a test; read from the repository when null.
  final WorkoutDetail? data;

  const WorkoutDetailScreen({super.key, required this.session, this.data});

  @override
  State<WorkoutDetailScreen> createState() => _WorkoutDetailScreenState();
}

class _WorkoutDetailScreenState extends State<WorkoutDetailScreen> {
  WorkoutDetail? _d;

  /// The zone lit on the chart, 0…4, or null.
  int? _zone;

  /// Which tab a lifting session shows (0 exercises, 1 zones), and the
  /// exercise card in view.
  int _tab = 0, _page = 0;
  final _pager = PageController(viewportFraction: .94);

  /// The chart's view in epoch seconds (the whole of it when null), the time
  /// under the finger, and where a pinch began.
  int? _v0, _v1, _scrubT;
  int _pinchSpan = 1, _pinchFrom = 0;

  (int, int) _view(WorkoutDetail d) => (_v0 ?? d.from, _v1 ?? d.to);

  void _setView(WorkoutDetail d, int from, int span) {
    final full = math.max(1, d.to - d.from);
    span = span.clamp(math.min(120, full), full);
    from = from.clamp(d.from, d.to - span);
    setState(() {
      _v0 = from;
      _v1 = from + span;
    });
  }

  /// Two fingers zoom the chart about where they began, and moving them
  /// together moves the view along: down to a couple of minutes, minute by
  /// minute.
  void _pinch(
    WorkoutDetail d,
    PinchPhase phase,
    double scale,
    double focal,
    double pan,
  ) {
    if (phase == PinchPhase.start) {
      final (a, b) = _view(d);
      _pinchSpan = b - a;
      _pinchFrom = a;
      setState(() => _scrubT = null);
    } else if (phase == PinchPhase.update) {
      final span = (_pinchSpan / math.max(scale, .01)).round();
      final at = _pinchFrom + (focal * _pinchSpan).round();
      _setView(d, at - ((focal + pan) * span).round(), span);
    }
  }

  /// A finger on the chart: the reading at the nearest sample to it.
  void _scrub(WorkoutDetail d, double f) {
    if (d.hr.isEmpty) return;
    final (a, b) = _view(d);
    final t = a + (f * (b - a)).round();
    var best = d.hr.first;
    for (final e in d.hr) {
      if ((e.t - t).abs() < (best.t - t).abs()) best = e;
    }
    setState(() => _scrubT = best.t);
    _pulse.beat(best.v.round());
  }

  final _pulse = HeartbeatHaptic();

  @override
  void dispose() {
    _pulse.stop();
    _pager.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _d = widget.data;
    if (_d == null) _load();
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) return;
    try {
      final d = await WorkoutDetail.load(repo, widget.session);
      if (mounted) setState(() => _d = d);
    } catch (_) {}
  }

  Future<void> _menu(BuildContext c, Offset at) async {
    final pick = await showSheetActions<String>(
      c,
      title: 'Workout',
      actions: [
        ('share', 'Share'),
        ('edit', 'Edit'),
        ('delete', 'Delete'),
      ],
    );
    if (!mounted || pick == null) return;
    final d = _d;
    switch (pick) {
      case 'share':
        final app = _app();
        if (app == null) return;
        final nav = Navigator.of(context);
        final r = await sessionResultOf(app, widget.session);
        await nav.push(MaterialPageRoute<void>(builder: (_) => ShareSheet(r)));
      case 'edit':
        if (d == null) return;
        await openEditActivity(context, (
          id: d.id,
          activity: d.activity,
          start: DateTime.fromMillisecondsSinceEpoch(d.start * 1000),
          end: DateTime.fromMillisecondsSinceEpoch(d.end * 1000),
        ));
        if (mounted) {
          bumpInsights(context);
          _load();
        }
      case 'delete':
        if (d == null) return;
        final name = d.activity.displayName(context).toLowerCase();
        final ok = await confirmRemove(
          context,
          title: 'Delete this $name?',
          body: 'It disappears from Locus, with its strain and its route.',
          remove: 'Delete',
        );
        if (!ok || !mounted) return;
        final app = _app();
        final nav = Navigator.of(context);
        await app?.deleteWorkout(d.id);
        if (!mounted) return;
        bumpInsights(context);
        nav.pop(true);
    }
  }

  AppState? _app() {
    try {
      return context.read<AppState>();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final d = _d;
    final s = widget.session;
    final a =
        d?.activity ??
        activityByName(s['type'] as String?) ??
        Activity('Activity', LucideIcons.activity, C.dialStrain, Track.duration, 5);
    final start = d?.start ?? (s['start_ts'] as num?)?.toInt() ?? 0;
    final end = d?.end ?? (s['end_ts'] as num?)?.toInt() ?? start;
    // A lifting session with its sets logged gets the two tabs; anything
    // else shows its zones straight under the chart.
    final lift = d != null && d.strength.sets.isNotEmpty;
    final tab = lift ? _tab : 1;
    return Scaffold(
      body: PageGround(
        // The page ground: lighter slate at the top, settling into the dark
        // by the chart and staying there.
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.bgTop, Color.lerp(p.bgTop, p.bg, .875)!, p.bg],
            stops: const [0.0, .42, .85],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _header(c, p, a, start, end),
              Expanded(
                child: d == null
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(
                        padding: EdgeInsets.only(bottom: S.navClear(c)),
                        children: [
                          if (_autoDetected) ...[
                            const _AutoTag(),
                            const SizedBox(height: S.x4),
                          ],
                          _strain(c, p, d),
                          if (lift) ...[
                            const SizedBox(height: S.x6 + S.x1),
                            _tabs(p),
                          ],
                          const SizedBox(height: S.x6),
                          _chart(c, p, d),
                          if (tab == 0)
                            _exercises(c, p, d, a)
                          else
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: S.x4 + S.half,
                              ),
                              child: Column(
                                children: [
                                  const SizedBox(height: S.x5),
                                  _legend(p, d),
                                  const SizedBox(height: S.x5 + S.half),
                                  for (var z = 4; z >= (d.zone0Sec == null ? 0 : -1); z--) ...[
                                    _zoneCard(c, p, d, z),
                                    const SizedBox(height: S.x2 + S.half),
                                  ],
                                  const SizedBox(height: S.x2),
                                  _zoneNote(p),
                                ],
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: S.x4 + S.half,
                            ),
                            child: Column(
                              children: [
                                if (d.route != null) ...[
                                  const SizedBox(height: S.x6),
                                  _RouteCard(
                                    d: d,
                                    onShare: () => _share(),
                                    onEdit: () => _editRoute(d),
                                  ),
                                ] else if (canActivityHaveRoute(d.activity)) ...[
                                  const SizedBox(height: S.x6),
                                  _DistanceRouteCard(
                                    d: d,
                                    onEditDistance: () => _editDistance(d),
                                    onMarkRoute: () => _editRoute(d),
                                  ),
                                ],
                                const SizedBox(height: S.x8),
                                _keyStatsHead(p),
                                const SizedBox(height: S.x4),
                              ],
                            ),
                          ),
                          _keyStats(c, p, d),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editDistance(WorkoutDetail d) async {
    if (d.id.isEmpty) return;
    final imperial = unitsOf(context)?.isImperial ?? false;
    final res = await openDistanceSheet(
      context,
      initialMeters: d.manualDistanceMeters,
      imperial: imperial,
    );
    if (res == null || !res.saved) return;
    await LocalDb.setSessionDistance(d.id, res.meters);
    if (!mounted) return;
    bumpInsights(context);
    unawaited(_load());
  }

  Future<void> _editRoute(WorkoutDetail d) async {
    if (d.id.isEmpty) return;
    final imperial = unitsOf(context)?.isImperial ?? false;
    final initial = d.route != null
        ? [for (final pt in d.route!.points) (pt.lat, pt.lng)]
        : const <(double, double)>[];
    final saved = await openRouteEditor(
      context,
      sessionId: d.id,
      startSec: d.start,
      endSec: d.end,
      imperial: imperial,
      initialPoints: initial,
    );
    if (saved != true || !mounted) return;
    bumpInsights(context);
    unawaited(_load());
  }

  Future<void> _share() async {
    final app = _app();
    if (app == null) return;
    final nav = Navigator.of(context);
    final r = await sessionResultOf(app, widget.session);
    await nav.push(MaterialPageRoute<void>(builder: (_) => ShareSheet(r)));
  }

  // ── the header ──────────────────────────────────────────────────────────
  static const _mo = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  Widget _header(BuildContext c, P p, Activity a, int start, int end) {
    final s = DateTime.fromMillisecondsSinceEpoch(start * 1000);
    final e = DateTime.fromMillisecondsSinceEpoch(end * 1000);
    // Hours and minutes, and the year only when it is not this one: to the
    // second it ran the whole width of the bar, into the menu's dots. The
    // length under the chart keeps the seconds.
    String clock(DateTime d) => formatClock(d.hour, d.minute);
    final year = s.year == DateTime.now().year ? '' : ', ${s.year}';
    final when = '${_mo[s.month - 1]} ${s.day}$year, ${clock(s)} – ${clock(e)}';
    final menuKey = GlobalKey();
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x2, S.x4, S.x2, S.x4),
      child: Row(
        children: [
          Pressable(
            onTap: () => Navigator.of(c).maybePop(),
            semanticLabel: 'Back',
            child: SizedBox(
              width: S.tap,
              height: S.tap,
              child: Center(
                child: BoldChevron(left: true, height: S.x4 + S.x1, color: p.ink),
              ),
            ),
          ),
          const SizedBox(width: S.x1),
          Icon(a.icon, size: S.x8 - S.half, color: p.ink),
          const SizedBox(width: S.x4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.displayName(c).toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.body.copyWith(
                    color: p.ink,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.6,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: S.half),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    when,
                    maxLines: 1,
                    style: F.cap.copyWith(
                      color: p.ink3,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: S.x4),
          Pressable(
            key: menuKey,
            onTap: () {
              final box =
                  menuKey.currentContext?.findRenderObject() as RenderBox?;
              final at = box == null
                  ? Offset(MediaQuery.sizeOf(c).width, S.x16)
                  : box.localToGlobal(Offset(0, box.size.height));
              _menu(c, at);
            },
            semanticLabel: 'More',
            child: SizedBox(
              width: S.tap,
              height: S.tap,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: S.x1 + S.hair),
                    Container(
                      width: S.x1 + S.half,
                      height: S.x1 + S.half,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: p.ink, width: S.hair + .3),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── the strain, against the sport's month ──────────────────────────────
  // While a finger is on the chart the strain is the reading under it
  // instead: the beats a minute and the time, in the strain's place.
  Widget _strain(BuildContext c, P p, WorkoutDetail d) {
    final v = d.strain;
    final avg = d.avg.strain;
    final t = _scrubT;
    HrPoint? at;
    if (t != null) {
      for (final e in d.hr) {
        if (e.t == t) at = e;
      }
    }
    final label = F.over.copyWith(
      color: p.ink3,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.1,
    );
    final big = F.num(F.t1).copyWith(
      color: C.dialStrain,
      fontWeight: FontWeight.w700,
      height: 1.05,
    );
    final left = at != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('${at.v.round()}', style: big),
                  const SizedBox(width: S.x2),
                  Text(
                    'bpm',
                    style: F.body.copyWith(
                      color: C.dialStrain,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _clockAt(at.t),
                    style: F.num(F.cap).copyWith(color: p.ink3),
                  ),
                  if (d.strainAt(at.t) case final sv?) ...[
                    const SizedBox(width: S.x3),
                    Text('STRAIN ', style: label),
                    Text(
                      sv.toStringAsFixed(1),
                      style: F.num(F.cap).copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(v == null ? '--' : v.toStringAsFixed(1), style: big),
                  if (v != null && avg != null) ...[
                    const SizedBox(width: S.x3),
                    _VsPill(
                      up: (v - avg).abs() < .05 ? null : v > avg,
                      text: avg.toStringAsFixed(1),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: S.half),
              Text('ACTIVITY STRAIN', style: label),
            ],
          );
    // CARDIO / MUSCULAR, for the sports that carry a muscular load.
    double? share;
    if (v != null && kWhoopMuscularTypes.contains(d.activity.typeKey)) {
      share = muscularShare(
        type: d.activity.typeKey,
        strain: v,
        activeMinutes: d.zoneSec.fold<int>(0, (a, b) => a + b) / 60,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x4 + S.half),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          left,
          if (share != null) ...[
            const SizedBox(width: S.x5),
            Container(width: S.hair, height: S.x16 - S.x6, color: p.line),
            const SizedBox(width: S.x5),
            Expanded(child: _SplitBar(muscular: share)),
          ],
        ],
      ),
    );
  }

  /// A session the band found and the athlete confirmed (its id is the
  /// suggestion's): the reference tags it under the header.
  bool get _autoDetected =>
      ((widget.session['id'] as String?) ?? '').startsWith('suggestion:');

  // ── EXERCISES | HR ZONES ────────────────────────────────────────────────
  Widget _tabs(P p) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: S.x5 + S.half),
    child: Container(
      height: S.x12 - S.x1 + S.hair,
      padding: const EdgeInsets.all(S.x1 + S.hair / 2),
      decoration: BoxDecoration(
        color: Color.lerp(p.bg, p.bgTop, .1),
        borderRadius: R.rXxl,
        border: Border.all(color: p.line.withValues(alpha: .35), width: S.hair),
      ),
      child: Row(
        children: [
          for (final (i, name) in ['EXERCISES', 'HR ZONES'].indexed)
            Expanded(
              child: Pressable(
                onTap: () => setState(() => _tab = i),
                semanticLabel: name,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _tab == i ? p.card : null,
                    borderRadius: R.rLg,
                  ),
                  child: Text(
                    name,
                    style: F.caps.copyWith(
                      color: _tab == i ? p.ink : p.ink3,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.6,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  static String _clockAt(int t) {
    final x = DateTime.fromMillisecondsSinceEpoch(t * 1000);
    return formatClock(x.hour, x.minute);
  }

  // ── the heart rate: touch to read, pinch to zoom ───────────────────────
  Widget _chart(BuildContext c, P p, WorkoutDetail d) {
    final (v0, v1) = _view(d);
    final zoomed = v1 - v0 < d.to - d.from;
    return Stack(
      children: [
        Scrubber(
          value: null,
          onChanged: (f) => _scrub(d, f),
          onLift: () {
            _pulse.stop();
            setState(() => _scrubT = null);
          },
          yieldToScroll: true,
          onPinch: (ph, sc, fo, pa) => _pinch(d, ph, sc, fo, pa),
          label: 'Heart rate through the activity',
          describe: (f) => _clockAt(v0 + (f * (v1 - v0)).round()),
          child: _WorkoutChart(
            d: d,
            zone: _zone,
            v0: v0,
            v1: v1,
            scrubT: _scrubT,
          ),
        ),
        if (zoomed)
          Positioned(
            right: S.x3,
            top: S.x2,
            child: Pressable(
              onTap: () => setState(() {
                _v0 = _v1 = null;
              }),
              semanticLabel: 'Show the whole activity',
              child: Container(
                height: S.x8,
                padding: const EdgeInsets.symmetric(horizontal: S.x3),
                decoration: BoxDecoration(
                  color: p.ink.withValues(alpha: .12),
                  borderRadius: R.rMd,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.zoomOut, size: I.sm, color: p.ink),
                    const SizedBox(width: S.x1),
                    Text(
                      'RESET',
                      style: F.over.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ── the exercises: one card each, a summary first ──────────────────────
  Widget _exercises(BuildContext c, P p, WorkoutDetail d, Activity a) {
    final log = d.strength;
    final keys = log.exercises;
    final imperial = unitsOf(c)?.isImperial ?? false;
    String vol(double? kg) => kg == null
        ? '--'
        : '${(imperial ? kg * 2.20462262185 : kg).round()}';
    final unit = imperial ? 'lb' : 'kg';
    final pages = <Widget>[];
    void all() => Navigator.of(c).push(
      MaterialPageRoute<void>(builder: (_) => _AllSets(d: d, imperial: imperial)),
    );
    pages.add(
      _LiftCard(
        tile: Icon(a.icon, size: S.x8 + S.x1, color: p.ink),
        title: '${keys.length} ${keys.length == 1 ? 'Exercise' : 'Exercises'}',
        sub: Text(
          '${log.setCount} ${log.setCount == 1 ? 'Set' : 'Sets'}',
          style: F.cap.copyWith(color: C.dialStrain),
        ),
        volume: vol(log.volumeKg),
        unit: unit,
        reps: '${log.repCount}',
      ),
    );
    for (final k in keys) {
      final sets = log.forExercise(k);
      var medals = 0;
      for (var i = 0; i < log.sets.length; i++) {
        if (log.sets[i].exerciseKey == k &&
            i < d.strengthPr.length &&
            d.strengthPr[i]) {
          medals++;
        }
      }
      double? kg;
      for (final s in sets) {
        if (s.volume != null) kg = (kg ?? 0) + s.volume!;
      }
      final def = exerciseByKey(k);
      pages.add(
        _LiftCard(
          tile: ExerciseImage(
            def: def,
            width: _LiftCard.tileW,
            height: _LiftCard.tileH,
          ),
          title: def?.label ?? k,
          sub: Row(
            children: [
              Text(
                '${sets.length} ${sets.length == 1 ? 'Set' : 'Sets'}',
                style: F.cap.copyWith(color: C.dialStrain),
              ),
              for (var i = 0; i < medals && i < 4; i++) ...[
                SizedBox(width: i == 0 ? S.x2 : S.x1),
                Icon(LucideIcons.medal, size: S.x4 + S.half, color: C.refZone4),
              ],
            ],
          ),
          volume: vol(kg),
          unit: unit,
          reps: '${sets.fold<int>(0, (a, s) => a + s.reps)}',
          chevron: true,
          onTap: all,
        ),
      );
    }
    return Column(
      children: [
        const SizedBox(height: S.x8 + S.half),
        SizedBox(
          height: _LiftCard.height,
          child: PageView(
            controller: _pager,
            onPageChanged: (i) => setState(() => _page = i),
            children: [
              for (final w in pages)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: S.x2 - S.half / 2),
                  child: w,
                ),
            ],
          ),
        ),
        const SizedBox(height: S.x5),
        SizedBox(
          height: S.x6,
          child: Stack(
            children: [
              Align(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < pages.length; i++) ...[
                      if (i > 0) const SizedBox(width: S.x2 + S.half),
                      Container(
                        width: S.x2,
                        height: S.x2,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i == _page ? p.ink : p.line,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: S.x5),
                  child: Pressable(
                    onTap: all,
                    semanticLabel: 'View all sets',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'VIEW ALL',
                          style: F.caps.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4,
                          ),
                        ),
                        const SizedBox(width: S.x2),
                        Icon(LucideIcons.arrowRight, size: S.x5, color: p.ink3),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── the legend over the zones ───────────────────────────────────────────
  Widget _legend(P p, WorkoutDetail d) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      SizedBox(
        width: S.x4 + S.hair,
        height: S.x4 + S.hair,
        child: CustomPaint(
          painter: _TypicalBox(p.ink2, p.ink.withValues(alpha: .1)),
        ),
      ),
      const SizedBox(width: S.x3 + S.half),
      Text(
        'TYPICAL RANGE',
        style: F.caps.copyWith(
          color: p.ink2,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.6,
        ),
      ),
      const Spacer(),
      Text(
        'DURATION ',
        style: F.caps.copyWith(
          color: p.ink2,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.6,
        ),
      ),
      Text(
        _hms(d.durationSec),
        style: F.num(F.head).copyWith(color: p.ink, fontWeight: FontWeight.w700),
      ),
    ],
  );

  Widget _zoneNote(P p) => Padding(
    padding: const EdgeInsets.only(top: S.x2),
    child: Pressable(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const HeartRateSettingsScreen()),
      ),
      semanticLabel: 'View HR settings',
      child: Center(
        child: Text(
          'View HR Settings',
          style: F.cap.copyWith(
            color: p.ink2,
            decoration: TextDecoration.underline,
            decorationColor: p.ink2,
            letterSpacing: 0,
          ),
        ),
      ),
    ),
  );

  // ── one zone ────────────────────────────────────────────────────────────
  Widget _zoneCard(BuildContext c, P p, WorkoutDetail d, int z) {
    final secs = z < 0 ? (d.zone0Sec ?? 0) : d.zoneSec[z];
    final active = secs > 0;
    final lo = d.zoneLo;
    final range = lo == null
        ? ''
        : z < 0
        ? '<${lo[0]} BPM'
        : z == 4
        ? '${lo[4]}+ BPM'
        : '${lo[z]}-${lo[z + 1] - 1} BPM';
    final share = d.durationSec <= 0 ? 0.0 : secs / d.durationSec * 100;
    // Under one percent is said as "<1%", not rounded to nothing.
    final pct = secs > 0 && share < 1 ? '<1%' : '${share.round()}%';
    final picking = _zone != null;
    final on = _zone == z;
    final dim = active ? 1.0 : .28;
    final ink = p.ink.withValues(alpha: dim);
    final hue = z < 0 ? p.ink3 : _zoneColors[z];
    final pctColor = !active
        ? ink
        : picking && !on
        ? p.ink2
        : hue;
    final (hm, ss) = _hmParts(secs);
    final card = Container(
      padding: const EdgeInsets.fromLTRB(S.x3 + S.half, S.x2 + S.half, S.x3 + S.half, S.x5),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: R.rMd,
        border: Border.all(
          color: on ? p.ink.withValues(alpha: .7) : p.card,
          width: S.half / 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: S.x4,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  'ZONE ${z + 1}',
                  style: F.caps.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(width: S.x3),
                // The range takes all the room the figures leave it and is set
                // smaller before it is ever cut: a Spacer beside it took half
                // of that room, and "141-161 BPM" read "141-161 BP…".
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          range,
                          maxLines: 1,
                          style: F.caps.copyWith(
                            color: active ? p.ink2 : ink,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                          ),
                        ),
                        const SizedBox(width: S.x3),
                        Text(
                          pct,
                          style: F.caps.copyWith(
                            color: pctColor,
                            fontWeight: FontWeight.w700,
                            letterSpacing: .4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: S.x3),
                Text(
                  hm,
                  style: F.num(F.head).copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    height: 1,
                  ),
                ),
                Text(
                  ':$ss',
                  style: F.num(F.cap).copyWith(
                    color: active ? p.ink3 : ink,
                    fontWeight: FontWeight.w600,
                    height: 1,
                  ),
                ),
              ],
            ),
          ),
          if (active) ...[
          const SizedBox(height: S.x2),
          SizedBox(
            height: S.x4 + S.half,
            child: CustomPaint(
                    painter: _ZoneBar(
                      frac: d.durationSec <= 0 ? 0 : secs / d.durationSec,
                      color: hue,
                      typical: picking || z < 0 ? null : d.avg.typical[z],
                      runs: picking && z >= 0
                          ? [
                              for (final (a, b) in d.zoneRuns[z])
                                (
                                  (a - d.start) / math.max(1, d.durationSec),
                                  (b - d.start) / math.max(1, d.durationSec),
                                ),
                            ]
                          : null,
                      runColor: on ? hue : p.ink.withValues(alpha: .78),
                      hatch: p.ink.withValues(alpha: .1),
                      box: p.ink,
                    ),
                  ),
          ),
          ],
        ],
      ),
    );
    if (!active || z < 0) return card;
    return Pressable(
      onTap: () => setState(() => _zone = on ? null : z),
      semanticLabel: 'Zone ${z + 1}, $pct. Show it on the chart',
      child: card,
    );
  }

  // ── key statistics ──────────────────────────────────────────────────────
  Widget _keyStatsHead(P p) => Row(
    children: [
      Text(
        'KEY STATISTICS',
        style: F.body.copyWith(
          color: p.ink,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.6,
        ),
      ),
      const Spacer(),
      Text(
        'VS. 30 DAY AVERAGE',
        style: F.caps.copyWith(
          color: p.ink3,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.4,
        ),
      ),
    ],
  );

  Widget _keyStats(BuildContext c, P p, WorkoutDetail d) {
    final dur = d.durationSec;
    final (dm, ds) = _hmParts(dur);
    final cards = [
      _Stat(
        LucideIcons.flame,
        'CALORIES',
        d.calories == null ? '--' : '${d.calories}',
        'cals',
        null,
        d.calories == null || d.avg.calories == null
            ? null
            : (
                d.calories! >= d.avg.calories!,
                '${d.avg.calories!.round()}cals',
              ),
      ),
      _Stat(
        LucideIcons.heart,
        'AVG HR',
        d.avgHr == null ? '--' : '${d.avgHr}',
        'bpm',
        null,
        d.avgHr == null || d.avg.avgHr == null
            ? null
            : (d.avgHr! >= d.avg.avgHr!, '${d.avg.avgHr!.round()}bpm'),
      ),
      _Stat(
        LucideIcons.heartPulse,
        'MAX HR',
        d.maxHr == null ? '--' : '${d.maxHr}',
        'bpm',
        null,
        d.maxHr == null || d.avg.maxHr == null
            ? null
            : (d.maxHr! >= d.avg.maxHr!, '${d.avg.maxHr!.round()}bpm'),
      ),
      _Stat(
        LucideIcons.timer,
        'DURATION',
        dm,
        '',
        ':$ds',
        d.avg.durationSec == null
            ? null
            : (dur >= d.avg.durationSec!, _hms(d.avg.durationSec!.round())),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _statCard(p, cards[0])),
              const SizedBox(width: S.x3),
              Expanded(child: _statCard(p, cards[1])),
            ],
          ),
          const SizedBox(height: S.x3),
          Row(
            children: [
              Expanded(child: _statCard(p, cards[2])),
              const SizedBox(width: S.x3),
              Expanded(child: _statCard(p, cards[3])),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statCard(P p, _Stat s) => Container(
    padding: const EdgeInsets.fromLTRB(S.x4, S.x3 + S.half, S.x3, S.x3 + S.half),
    decoration: BoxDecoration(color: p.card, borderRadius: R.rXl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(s.icon, size: I.md * 0.9, color: p.ink),
            const SizedBox(width: S.x2),
            Expanded(
              child: Text(
                s.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.over.copyWith(
                  color: p.ink3,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: S.x3),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              s.value,
              style: F.n24.copyWith(
                color: p.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (s.small != null)
              Text(
                s.small!,
                style: F.num(
                  F.head,
                ).copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (s.unit.isNotEmpty) ...[
              const SizedBox(width: S.x1),
              Text(
                s.unit,
                style: F.cap.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: S.x2),
        if (s.vs != null) _VsPill(up: s.vs!.$1, text: s.vs!.$2),
      ],
    ),
  );
}

/// "Auto-detected": an outlined tag with a lightbulb, under the header.
class _AutoTag extends StatelessWidget {
  const _AutoTag();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x4 + S.half),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          label: 'Auto-detected',
          excludeSemantics: true,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: S.x3,
              vertical: S.x1 + S.half,
            ),
            decoration: BoxDecoration(
              borderRadius: R.rMd,
              border: Border.all(
                color: p.ink3.withValues(alpha: .7),
                width: S.hair * 1.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.lightbulb, size: I.md, color: p.ink2),
                const SizedBox(width: S.x2),
                Text(
                  'Auto-detected',
                  style: F.body.copyWith(
                    color: p.ink2,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stat {
  final IconData icon;
  final String label, value, unit;
  final String? small;

  /// Above the average, and the average as written.
  final (bool, String)? vs;
  const _Stat(
    this.icon,
    this.label,
    this.value,
    this.unit,
    this.small,
    this.vs,
  );
}

/// "▼ 6.9": the sport's average, and which side of it this session landed
/// (a dot when it landed on it).
class _VsPill extends StatelessWidget {
  final bool? up;
  final String text;
  const _VsPill({required this.up, required this.text});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: S.x2,
        vertical: S.x1 - S.hair / 2,
      ),
      decoration: BoxDecoration(color: p.card2, borderRadius: R.rSm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (up == null)
            Container(
              width: S.x2,
              height: S.x2,
              decoration: BoxDecoration(color: p.ink, shape: BoxShape.circle),
            )
          else
            DeltaTriangle(up: up!, color: deltaTone(null), size: S.x3 - S.hair),
          const SizedBox(width: S.x2),
          Text(
            text,
            style: F.num(
              F.cap,
            ).copyWith(color: p.ink2, fontWeight: FontWeight.w600, height: 1.2),
          ),
        ],
      ),
    );
  }
}

/// CARDIO | MUSCULAR: the share of a strength session's load that came from
/// the heart and from the muscles, as a bar in a dark rim with a white tick
/// where the two meet, and the percentages under each end.
class _SplitBar extends StatelessWidget {
  final double muscular;
  const _SplitBar({required this.muscular});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final m = muscular.clamp(0.0, 1.0);
    final mPct = (m * 100).round();
    final cPct = 100 - mPct;
    final cardio = Color.alphaBlend(C.char.withValues(alpha: .4), C.dialStrain);
    final label = F.over.copyWith(
      color: p.ink,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.5,
    );
    final pct = F.num(F.cap).copyWith(
      color: p.ink,
      fontWeight: FontWeight.w700,
      letterSpacing: .6,
    );
    Widget ends(Widget l, Widget r) =>
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [l, r]);
    return Semantics(
      label: 'Cardio $cPct percent, muscular $mPct percent',
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ends(Text('CARDIO', style: label), Text('MUSCULAR', style: label)),
            const SizedBox(height: S.x2),
            Container(
              height: S.x5 + S.hair,
              padding: const EdgeInsets.all(S.half / 2),
              decoration: BoxDecoration(
                color: C.char,
                borderRadius: R.rSm,
                border: Border.all(color: C.char, width: S.half / 2),
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(R.sm - 2)),
                child: LayoutBuilder(
                  builder: (_, box) => Stack(
                    children: [
                      Positioned.fill(child: ColoredBox(color: cardio)),
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        width: box.maxWidth * m,
                        child: const ColoredBox(color: C.dialStrain),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: S.x2),
            ends(Text('$cPct%', style: pct), Text('$mPct%', style: pct)),
          ],
        ),
      ),
    );
  }
}

/// One card of the exercises carousel: the lighter row on top with the tile,
/// the name and the sets, the two big figures under it.
class _LiftCard extends StatelessWidget {
  static const tileW = S.x16 + S.x3 + S.half; // 78
  static const tileH = S.x16 - S.hair;
  static const height = 152.0;

  final Widget tile;
  final String title, volume, unit, reps;
  final Widget sub;
  final bool chevron;
  final VoidCallback? onTap;
  const _LiftCard({
    required this.tile,
    required this.title,
    required this.sub,
    required this.volume,
    required this.unit,
    required this.reps,
    this.chevron = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final cap = F.caps.copyWith(
      color: p.ink3,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.4,
    );
    final num = F.num(F.t1).copyWith(color: p.ink, fontWeight: FontWeight.w700);
    Widget figure(String v, String? u, String label) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(v, style: num),
            if (u != null) ...[
              const SizedBox(width: S.x1),
              Text(
                u,
                style: F.body.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
        Text(label, style: cap),
      ],
    );
    final card = ClipRRect(
      borderRadius: R.rMd,
      child: Column(
        children: [
          Container(
            height: S.x16 + S.x2,
            color: p.card2,
            padding: const EdgeInsets.all(S.x1 + S.hair / 2),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: R.rMd,
                  child: Container(
                    width: tileW,
                    height: tileH,
                    color: p.line,
                    alignment: Alignment.center,
                    child: tile,
                  ),
                ),
                const SizedBox(width: S.x4 - S.hair),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: F.cap.copyWith(color: p.ink, letterSpacing: 0),
                      ),
                      const SizedBox(height: S.x1),
                      sub,
                    ],
                  ),
                ),
                if (chevron)
                  Padding(
                    padding: const EdgeInsets.only(right: S.x4),
                    child: BoldChevron(left: false, height: S.x4, color: p.ink),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              color: Color.alphaBlend(p.card.withValues(alpha: .4), p.bg),
              padding: const EdgeInsets.only(left: S.x6 - S.hair),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  figure(volume, unit, 'VOLUME LOAD'),
                  const SizedBox(width: S.x8 + S.x1),
                  figure(reps, null, 'TOTAL REPS'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return card;
    return Pressable(onTap: onTap, semanticLabel: title, child: card);
  }
}

/// Every set of a lifting session, exercise by exercise.
class _AllSets extends StatelessWidget {
  final WorkoutDetail d;
  final bool imperial;
  const _AllSets({required this.d, required this.imperial});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final k = imperial ? 2.20462262185 : 1.0;
    String load(double? kg) => kg == null
        ? 'Bodyweight'
        : '${_trim(kg * k)} ${imperial ? 'lb' : 'kg'}';
    return Scaffold(
      body: PageGround(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.bgTop, Color.lerp(p.bgTop, p.bg, .875)!, p.bg],
            stops: const [0.0, .42, .85],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(S.x2, S.x4, S.x4, S.x4),
                child: Row(
                  children: [
                    Pressable(
                      onTap: () => Navigator.of(c).maybePop(),
                      semanticLabel: 'Back',
                      child: SizedBox(
                        width: S.tap,
                        height: S.tap,
                        child: Center(
                          child: BoldChevron(
                            left: true,
                            height: S.x4 + S.x1,
                            color: p.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: S.x3),
                    Text(
                      'EXERCISES',
                      style: F.body.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.2,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    S.x4 + S.half,
                    0,
                    S.x4 + S.half,
                    S.navClear(c),
                  ),
                  children: [
                    for (final key in d.strength.exercises) ...[
                      Container(
                        padding: const EdgeInsets.all(S.x4),
                        decoration: BoxDecoration(
                          color: p.card,
                          borderRadius: R.rMd,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              exerciseByKey(key)?.label ?? key,
                              style: F.body.copyWith(color: p.ink),
                            ),
                            const SizedBox(height: S.x2),
                            for (final (i, s) in d.strength
                                .forExercise(key)
                                .indexed)
                              Padding(
                                padding: const EdgeInsets.only(top: S.x2),
                                child: Row(
                                  children: [
                                    Text(
                                      'SET ${i + 1}',
                                      style: F.caps.copyWith(
                                        color: p.ink3,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.4,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      '${load(s.loadKg)} x ${s.reps}',
                                      style: F.num(F.body).copyWith(
                                        color: p.ink,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: S.x2 + S.half),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
}

String _hms(int sec) {
  final h = sec ~/ 3600, m = (sec % 3600) ~/ 60, s = sec % 60;
  return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

/// "0:02" and "13": hours and minutes, and the seconds apart.
(String, String) _hmParts(int sec) {
  final h = sec ~/ 3600, m = (sec % 3600) ~/ 60, s = sec % 60;
  return ('$h:${m.toString().padLeft(2, '0')}', s.toString().padLeft(2, '0'));
}

// ── the heart rate chart ───────────────────────────────────────────────────

class _WorkoutChart extends StatelessWidget {
  final WorkoutDetail d;
  final int? zone;

  /// The seconds in view, and the sample under a finger.
  final int v0, v1;
  final int? scrubT;
  const _WorkoutChart({
    required this.d,
    required this.zone,
    required this.v0,
    required this.v1,
    required this.scrubT,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return SizedBox(
      height: S.x16 * 3 + S.x12 + S.x1,
      child: CustomPaint(
        size: Size.infinite,
        painter: _ChartPaint(
          d: d,
          zone: zone,
          v0: v0,
          v1: v1,
          scrubT: scrubT,
          ink: p.ink,
          ink3: p.ink3,
          grid: C.char.withValues(alpha: .55),
          ground: Color.lerp(p.bgTop, p.bg, .875)!,
        ),
      ),
    );
  }
}

/// Where the drawn line is inside zone [z], as epoch-second spans: each
/// segment between two points is cut where it crosses the zone's edges,
/// linearly, as the line itself is drawn. Null without zone edges.
@visibleForTesting
List<(double, double)>? zoneSpans(List<HrPoint> pts, List<int>? zoneLo, int z) {
  if (zoneLo == null || z >= zoneLo.length) return null;
  final lo = zoneLo[z].toDouble();
  final hi = z + 1 < zoneLo.length ? zoneLo[z + 1].toDouble() : double.infinity;
  final out = <(double, double)>[];
  void add(double a, double b) {
    if (b <= a) return;
    // Touching spans are one stretch of the line.
    if (out.isNotEmpty && a - out.last.$2 < 1) {
      out[out.length - 1] = (out.last.$1, b);
    } else {
      out.add((a, b));
    }
  }

  for (var i = 0; i + 1 < pts.length; i++) {
    final p = pts[i], q = pts[i + 1];
    final dv = q.v - p.v, dt = (q.t - p.t).toDouble();
    double s0, s1;
    if (dv == 0) {
      if (p.v < lo || p.v >= hi) continue;
      s0 = 0;
      s1 = 1;
    } else {
      final a = (lo - p.v) / dv, b = (hi - p.v) / dv;
      s0 = math.max(0, math.min(a, b));
      s1 = math.min(1, math.max(a, b));
    }
    if (s1 <= s0) continue;
    add(p.t + s0 * dt, p.t + s1 * dt);
  }
  return out;
}

/// What the chart lights for zone [z]: where the drawn line is in the zone,
/// plus every per-second run ([runs]) the line does not reach. The line is
/// drawn from averaged buckets (about 24 s on an hour), so a short peak into
/// zone 4 never crosses the zone's edge on it, though the zone card counts
/// it. Such a run is still lit, as a column under the line.
@visibleForTesting
List<(double, double)> litSpans(List<HrPoint> pts, List<int>? zoneLo,
    List<(int, int)> runs, int z, int v0, int v1) {
  final drawn = zoneSpans(pts, zoneLo, z) ?? const [];
  return [
    ...drawn,
    for (final (ra, rb) in runs)
      if (rb >= v0 &&
          ra <= v1 &&
          !drawn.any((s) => s.$1 < rb && s.$2 > ra))
        (ra.toDouble(), rb.toDouble()),
  ];
}

class _ChartPaint extends CustomPainter {
  final WorkoutDetail d;
  final int? zone;
  final int v0, v1;
  final int? scrubT;
  final Color ink, ink3, grid, ground;
  _ChartPaint({
    required this.d,
    required this.zone,
    required this.v0,
    required this.v1,
    required this.scrubT,
    required this.ink,
    required this.ink3,
    required this.grid,
    required this.ground,
  });

  static const _foot = S.x6 + S.x1;

  /// The trace's fill: the strain blue pulled toward the ground.
  static final fillBase = Color.alphaBlend(
    C.char.withValues(alpha: .55),
    C.dialStrain,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(0, S.x1, size.width, size.height - _foot);
    canvas.drawRect(
      plot,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, plot.top),
          Offset(0, plot.bottom),
          [Color.alphaBlend(ink.withValues(alpha: .03), ground), ground],
        ),
    );
    final span = math.max(1, v1 - v0);
    double xOf(num t) => (t - v0) / span * size.width;
    // What is in view, with a sample either side so the trace runs off the edge.
    final all = d.hr;
    var a = 0, b = all.length;
    while (a + 1 < b && all[a + 1].t < v0) {
      a++;
    }
    while (b - 2 > a && all[b - 2].t > v1) {
      b--;
    }
    final pts = all.sublist(a, b);
    // The scale stays the session's own, so a zoom changes the width only.
    var lo = 75.0, hi = 150.0;
    if (all.isNotEmpty) {
      final vs = all.map((e) => e.v);
      lo = vs.reduce(math.min) - 8;
      hi = vs.reduce(math.max) + 6;
      if (hi - lo < 50) hi = lo + 50;
    }
    // A line every 25 bpm, wherever the scale happens to begin.
    final marks = [
      for (var v = (lo / 25).ceil() * 25.0; v < hi; v += 25)
        if (v > lo + 4) v,
    ];
    double yOf(double v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;

    // The grid: a line every 25 bpm, and the width in quarters.
    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final x = plot.width * i / 4;
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), gp);
    }
    for (final v in marks) {
      canvas.drawLine(Offset(0, yOf(v)), Offset(size.width, yOf(v)), gp);
    }

    // Outside the session the ground goes darker toward the foot.
    final xs = xOf(d.start).clamp(0.0, size.width);
    final xe = xOf(d.end).clamp(xs, size.width);
    final scrim = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, plot.top),
        Offset(0, plot.bottom),
        [C.char.withValues(alpha: .1), C.char.withValues(alpha: .55)],
      );
    canvas.drawRect(Rect.fromLTRB(0, plot.top, xs, plot.bottom), scrim);
    canvas.drawRect(Rect.fromLTRB(xe, plot.top, size.width, plot.bottom), scrim);

    canvas.save();
    canvas.clipRect(plot.inflate(2));
    if (pts.length >= 2) {
      paintWindowed(canvas, plot.inflate(2), xOf(d.start), xOf(d.end), outside: .55, () {
      // Curves through the midpoints of the samples, not straight runs
      // between them: a heart-rate trace is jittery second to second, and the
      // straight version read as a saw-edge along the top of the fill.
      final line = Path()..moveTo(xOf(pts.first.t), yOf(pts.first.v));
      for (var i = 1; i < pts.length - 1; i++) {
        final cx = xOf(pts[i].t), cy = yOf(pts[i].v);
        final nx = (cx + xOf(pts[i + 1].t)) / 2;
        final ny = (cy + yOf(pts[i + 1].v)) / 2;
        line.quadraticBezierTo(cx, cy, nx, ny);
      }
      line.lineTo(xOf(pts.last.t), yOf(pts.last.v));
      // The fill is strongest right under the highest point and fades out
      // gradually to the floor, so its upper edge melts into the ground.
      final crest = pts.map((e) => yOf(e.v)).reduce(math.min);
      final z = zone;
      if (z == null) {
        // The whole trace, filled to the floor.
        final fill = Path.from(line)
          ..lineTo(xOf(pts.last.t), plot.bottom)
          ..lineTo(xOf(pts.first.t), plot.bottom)
          ..close();
        canvas.drawPath(
          fill,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(0, crest),
              Offset(0, plot.bottom),
              [
                fillBase.withValues(alpha: .55),
                fillBase.withValues(alpha: .24),
                fillBase.withValues(alpha: .04),
              ],
              const [0, .45, 1],
            ),
        );
        canvas.drawPath(
          line,
          Paint()
            ..color = C.dialStrain
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.75
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      } else {
        // One zone lit: the trace grey, and each stretch in the zone filled
        // in its colour, each run apart from the next by a thin dark line.
        final col = _zoneColors[z];
        canvas.drawPath(
          line,
          Paint()
            ..color = ink3
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        final shade = Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, plot.top),
            Offset(0, plot.bottom),
            [col.withValues(alpha: .85), col.withValues(alpha: .08)],
          );
        final edge = Paint()
          ..color = col
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round;
        // The area under the line itself, coloured only where the line is in
        // the zone. The runs used to be filled from their own start and end
        // with flat caps, so the colour stepped off the line wherever the
        // drawn points and the zone's per-second runs disagreed.
        final under = Path.from(line)
          ..lineTo(xOf(pts.last.t), plot.bottom)
          ..lineTo(xOf(pts.first.t), plot.bottom)
          ..close();
        final spans = litSpans(pts, d.zoneLo, d.zoneRuns[z], z, v0, v1);
        for (final (ta, tb) in spans) {
          final x0 = xOf(ta), x1 = math.max(xOf(tb), x0 + 1.5);
          canvas.save();
          canvas.clipRect(Rect.fromLTRB(x0, plot.top - S.x1, x1, plot.bottom));
          canvas.drawPath(under, shade);
          canvas.drawPath(line, edge);
          canvas.restore();
        }
      }
      });
    }
    canvas.restore();

    // Labels on the left, over the grid.
    for (final v in marks) {
      final tp = _layout(
        '${v.round()}',
        F.num(F.caps).copyWith(
          color: ink3.withValues(alpha: .75),
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      );
      tp.paint(canvas, Offset(S.x2, yOf(v) - tp.height / 2));
    }

    // Where the session starts and ends: dashed lines, dots at the foot, and
    // the clock times under them, for whichever of them is in view.
    final foot = plot.bottom - S.x1;
    for (final (t, left) in [(d.start, true), (d.end, false)]) {
      if (t < v0 || t > v1) continue;
      final x = xOf(t);
      final dash = Paint()
        ..color = ink.withValues(alpha: .9)
        ..strokeWidth = 1;
      for (var y = plot.top + S.x1; y < foot; y += S.x1 + S.half) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + S.x1 - S.hair, foot)),
          dash,
        );
      }
      canvas.drawCircle(Offset(x, foot), S.half + .5, Paint()..color = ink);
      final at = DateTime.fromMillisecondsSinceEpoch(t * 1000);
      final tp = _layout(
        formatClock(at.hour, at.minute),
        F.num(F.caps).copyWith(
          color: ink,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      );
      final tx = left ? x + 1 : x - tp.width;
      tp.paint(
        canvas,
        Offset(tx.clamp(0, size.width - tp.width), foot + S.half),
      );
    }

    // The finger: a dotted line down the chart, and a dot on the reading.
    final st = scrubT;
    if (st != null && st >= v0 && st <= v1) {
      HrPoint? hit;
      for (final e in all) {
        if (e.t == st) hit = e;
      }
      final x = xOf(st);
      final dot = Paint()
        ..color = ink
        ..strokeWidth = 1.5;
      for (var y = S.x1; y < plot.bottom + S.x2; y += S.x2) {
        canvas.drawLine(Offset(x, y), Offset(x, y + S.x1), dot);
      }
      if (hit != null) {
        // 12 across with a white rim: a marker on the line, not a lid over
        // the beats either side of it.
        canvas.drawCircle(
          Offset(x, yOf(hit.v)),
          S.x1 + S.half,
          Paint()..color = ink,
        );
        canvas.drawCircle(
          Offset(x, yOf(hit.v)),
          S.x1 + S.hair,
          Paint()..color = C.dialStrain,
        );
      }
    }
  }

  TextPainter _layout(String s, TextStyle st) => TextPainter(
    text: TextSpan(text: s, style: st),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  bool shouldRepaint(_ChartPaint o) =>
      o.d != d ||
      o.zone != zone ||
      o.ink != ink ||
      o.v0 != v0 ||
      o.v1 != v1 ||
      o.scrubT != scrubT;
}

/// One zone's bar: its share filled over a hatched track and the sport's
/// typical range as a dashed box — or, with a zone lit, when the session was
/// in this zone, laid along the session's own length.
class _ZoneBar extends CustomPainter {
  final double frac;
  final Color color, runColor, hatch, box;
  final (double, double)? typical;
  final List<(double, double)>? runs;
  _ZoneBar({
    required this.frac,
    required this.color,
    required this.typical,
    required this.runs,
    required this.runColor,
    required this.hatch,
    required this.box,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height * .3);
    final track = RRect.fromRectAndRadius(Offset.zero & size, r);
    canvas.save();
    canvas.clipRRect(track);
    final hp = Paint()
      ..color = hatch
      ..strokeWidth = 2;
    for (var x = -size.height; x < size.width + size.height; x += 4.5) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), hp);
    }
    canvas.restore();

    final rs = runs;
    if (rs != null) {
      for (final (a, b) in rs) {
        final x0 = a.clamp(0.0, 1.0) * size.width;
        final x1 = math.max(b.clamp(0.0, 1.0) * size.width, x0 + 2);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(x0, 0, x1, size.height),
            const Radius.circular(S.half),
          ),
          Paint()..color = runColor,
        );
      }
      return;
    }
    if (frac > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            0,
            0,
            math.max(size.height * .6, frac * size.width),
            size.height,
          ),
          r,
        ),
        Paint()..color = color,
      );
    }
    final t = typical;
    if (t != null) {
      final x0 = t.$1 * size.width, x1 = math.max(t.$2 * size.width, x0 + 4);
      final rect = Rect.fromLTRB(x0, -S.x1, x1, size.height + S.x1);
      canvas.drawRect(rect, Paint()..color = box.withValues(alpha: .07));
      final dp = Paint()
        ..color = box.withValues(alpha: .85)
        ..strokeWidth = 1.2;
      for (final x in [x0, x1]) {
        for (var y = rect.top; y < rect.bottom; y += 5) {
          canvas.drawLine(
            Offset(x, y),
            Offset(x, math.min(y + 2.5, rect.bottom)),
            dp,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ZoneBar o) =>
      o.frac != frac ||
      o.runs != runs ||
      o.typical != typical ||
      o.runColor != runColor;
}

/// The legend's key: a dashed-sided box.
class _TypicalBox extends CustomPainter {
  final Color line, fill;
  _TypicalBox(this.line, this.fill);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = fill);
    final p = Paint()
      ..color = line
      ..strokeWidth = 1.2;
    for (final x in [0.6, size.width - .6]) {
      for (var y = 0.0; y < size.height; y += 4) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 2, size.height)),
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_TypicalBox o) => o.line != line;
}

// ── manual distance & add-route prompt ─────────────────────────────────────

class _DistanceRouteCard extends StatelessWidget {
  final WorkoutDetail d;
  final VoidCallback onEditDistance;
  final VoidCallback onMarkRoute;

  const _DistanceRouteCard({
    required this.d,
    required this.onEditDistance,
    required this.onMarkRoute,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final imperial = unitsOf(c)?.isImperial ?? false;
    final meters = d.manualDistanceMeters;
    final hasDist = meters != null && meters.isFinite && meters > 0;
    final factor = imperial ? 1609.344 : 1000.0;
    final unit = imperial ? 'mi' : 'km';
    final dist = hasDist ? meters / factor : null;
    final hours = d.durationSec / 3600;
    final speed = (dist != null && hours > 0) ? dist / hours : null;

    return Container(
      padding: const EdgeInsets.all(S.x5),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rXl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'DISTANCE & ROUTE',
                style: F.body.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.6,
                ),
              ),
              const Spacer(),
              if (hasDist)
                Pill('MANUAL', p.ink2, icon: LucideIcons.pencil),
            ],
          ),
          const SizedBox(height: S.x4),
          if (hasDist)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            dist!.toStringAsFixed(2),
                            style: F.num(F.n34).copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: S.x1),
                          Text(unit, style: F.head.copyWith(color: p.ink)),
                        ],
                      ),
                      Text('DISTANCE', style: F.over.copyWith(color: p.ink3)),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            speed == null ? '—' : speed.toStringAsFixed(1),
                            style: F.num(F.n34).copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: S.x1),
                          Text(
                            imperial ? 'mph' : 'kph',
                            style: F.head.copyWith(color: p.ink),
                          ),
                        ],
                      ),
                      Text('AVG SPEED', style: F.over.copyWith(color: p.ink3)),
                    ],
                  ),
                ),
              ],
            )
          else
            Text(
              'No GPS route or distance recorded for this session.',
              style: F.body.copyWith(color: p.ink2),
            ),
          const SizedBox(height: S.x5),
          Row(
            children: [
              Expanded(
                child: BigButton(
                  hasDist ? 'Edit distance' : 'Add distance',
                  icon: LucideIcons.ruler,
                  color: C.dialStrain,
                  soft: true,
                  onTap: onEditDistance,
                ),
              ),
              const SizedBox(width: S.x3),
              Expanded(
                child: BigButton(
                  'Mark route',
                  icon: LucideIcons.mapPin,
                  color: C.dialStrain,
                  onTap: onMarkRoute,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── the route ──────────────────────────────────────────────────────────────

class _RouteCard extends StatefulWidget {
  final WorkoutDetail d;
  final VoidCallback onShare;
  final VoidCallback onEdit;
  const _RouteCard({
    required this.d,
    required this.onShare,
    required this.onEdit,
  });

  @override
  State<_RouteCard> createState() => _RouteCardState();
}

class _RouteCardState extends State<_RouteCard> {
  final _view = TransformationController();
  RouteMosaic? _mosaic;
  bool _asked = false;
  double? _builtFor;

  @override
  void initState() {
    super.initState();
    _view.addListener(_moved);
  }

  @override
  void dispose() {
    _rest?.cancel();
    _view.dispose();
    _dropCloser();
    _mosaic?.dispose();
    super.dispose();
  }

  Future<void> _build(
    double w,
    double h,
    double dpr,
    Color bg,
    Color ink,
  ) async {
    if (_builtFor == w) return;
    _builtFor = w;
    final geo = [for (final pt in widget.d.route!.points) (pt.lat, pt.lng)];
    final m = await buildRouteMosaic(
      geo,
      width: (w * dpr).round(),
      height: (h * dpr).round(),
      scale: dpr,
      bg: bg,
      ink: ink,
      pad: .12,
    );
    if (!mounted) {
      m?.dispose();
      return;
    }
    setState(() {
      _mosaic?.dispose();
      _mosaic = m;
      _dropCloser();
    });
  }

  /// The part of the map in view, drawn again at this zoom once the fingers
  /// rest, and where it lies on the card.
  ui.Image? _closer;
  Rect _closerAt = Rect.zero;
  Timer? _rest;

  void _dropCloser() {
    _closer?.dispose();
    _closer = null;
  }

  void _moved() {
    _rest?.cancel();
    _rest = Timer(Motion.fast, _sharpen);
  }

  Future<void> _sharpen() async {
    final m = _mosaic, w = _builtFor;
    if (!mounted || m?.detail == null || w == null) return;
    final was = _view.value;
    final zoom = was.getMaxScaleOnAxis();
    if (zoom < 1.05) return setState(_dropCloser);
    final at = _view.toScene(Offset.zero) & Size(w / zoom, _mapH / zoom);
    final k = m!.width / w;
    final img = await m.detail!(
      Rect.fromLTWH(at.left * k, at.top * k, at.width * k, at.height * k),
    );
    if (img == null) return;
    // Moved on, or a new map, while it was being drawn.
    if (!mounted || _mosaic != m || _view.value != was) return img.dispose();
    setState(() {
      _dropCloser();
      _closer = img;
      _closerAt = at;
    });
  }

  void _zoom(double by) {
    final m = _view.value.clone();
    final s = (m.getMaxScaleOnAxis() * by).clamp(1.0, 5.0);
    final box = context.size;
    final cx = (box?.width ?? 0) / 2, cy = (_mapH) / 2;
    final scene = _view.toScene(Offset(cx, cy));
    final next = Matrix4.identity()
      ..translateByDouble(cx, cy, 0, 1)
      ..scaleByDouble(s, s, 1, 1)
      ..translateByDouble(-scene.dx, -scene.dy, 0, 1);
    setState(() => _view.value = next);
  }

  static const _mapH = S.x16 * 5;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final r = widget.d.route!;
    final imperial = unitsOf(c)?.isImperial ?? false;
    final km = r.distanceMeters / 1000;
    final dist = imperial ? km / 1.609344 : km;
    final hours = widget.d.durationSec / 3600;
    final speed = hours <= 0 ? null : dist / hours;
    final gain = _elevationGain(r.points);
    final ground = Color.alphaBlend(p.ink.withValues(alpha: .06), C.char);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: p.card, borderRadius: R.rXl),
      child: Column(
        children: [
          SizedBox(
            height: _mapH,
            child: LayoutBuilder(
              builder: (c, box) {
                final w = box.maxWidth;
                if (mapTilesAllowed) {
                  _build(
                    w,
                    _mapH,
                    MediaQuery.devicePixelRatioOf(c),
                    C.startMap,
                    C.mapInk,
                  );
                }
                return Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRect(
                        child: InteractiveViewer(
                          transformationController: _view,
                          minScale: 1,
                          maxScale: 5,
                          child: CustomPaint(
                            size: Size(w, _mapH),
                            painter: _RoutePaint(
                              points: r.points,
                              mosaic: _mosaic,
                              closer: _closer,
                              closerAt: _closerAt,
                              ground: ground,
                              line: C.dialStrain,
                              view: _view,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: S.x5,
                      top: S.x5,
                      child: Text(
                        'ROUTE',
                        style: F.body.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.6,
                        ),
                      ),
                    ),
                    Positioned(
                      right: S.x3,
                      top: S.x3,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Pressable(
                            onTap: widget.onEdit,
                            semanticLabel: 'Edit route',
                            child: Container(
                              width: S.x8 + S.x1,
                              height: S.x8 + S.x1,
                              decoration: BoxDecoration(
                                color: C.char,
                                borderRadius: R.rMd,
                              ),
                              child: const Icon(
                                LucideIcons.pencil,
                                size: I.sm,
                                color: C.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: S.x2),
                          Pressable(
                            onTap: widget.onShare,
                            semanticLabel: 'Share',
                            child: Container(
                              width: S.x8 + S.x1,
                              height: S.x8 + S.x1,
                              decoration: BoxDecoration(
                                color: C.char,
                                borderRadius: R.rMd,
                              ),
                              child: const Icon(
                                LucideIcons.share2,
                                size: I.sm,
                                color: C.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Two small squares, each inside a full-size hit box.
                    Positioned(
                      right: S.x3,
                      bottom: S.x3,
                      child: Column(
                        children: [
                          for (final (icon, by, name) in [
                            (LucideIcons.plus, 1.6, 'Zoom in'),
                            (LucideIcons.minus, 1 / 1.6, 'Zoom out'),
                          ])
                            Pressable(
                              onTap: () => _zoom(by),
                              semanticLabel: name,
                              child: Container(
                                width: S.x8 + S.x1,
                                height: S.x8 + S.x1,
                                decoration: const BoxDecoration(
                                  color: C.char,
                                  borderRadius: R.rMd,
                                ),
                                child: Icon(icon, size: I.sm, color: C.white),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_mosaic != null)
                      Positioned(
                        left: S.x4,
                        right: S.x16,
                        bottom: S.x3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            kOsmAttribution,
                            style: F.over.copyWith(color: p.ink2),
                          ),
                        ),
                      )
                    else if (!mapTilesAllowed && !_asked)
                      Positioned(
                        left: S.x3,
                        bottom: S.x2,
                        child: TextAction('Show the map', () {
                          // Drawing the basemap asks openfreemap.org for the
                          // tiles around the route: a tap here is the user saying
                          // it may, the same switch the share sheet sets.
                          setMapTilesAllowed(true);
                          setState(() {
                            _asked = true;
                            _builtFor = null;
                          });
                        }),
                      ),
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x6, S.x8, S.x4, S.x8),
            child: Row(
              children: [
                _routeStat(
                  p,
                  dist.toStringAsFixed(2),
                  imperial ? 'mi' : 'km',
                  'DISTANCE',
                ),
                _routeStat(
                  p,
                  speed == null ? '--' : speed.toStringAsFixed(1),
                  imperial ? 'mph' : 'kph',
                  'SPEED',
                ),
                _routeStat(
                  p,
                  gain == null
                      ? '--'
                      : '${(imperial ? gain * 3.28084 : gain).round()}',
                  imperial ? 'ft' : 'm',
                  'ELEV. GAIN',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _routeStat(P p, String v, String unit, String label) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              v,
              style: F.num(
                F.n34,
              ).copyWith(color: p.ink, fontWeight: FontWeight.w700),
            ),
            Text(
              unit,
              style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        const SizedBox(height: S.x1),
        Text(
          label,
          style: F.caps.copyWith(
            color: p.ink3,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
          ),
        ),
      ],
    ),
  );
}

/// Metres climbed: each rise counted once it clears three metres above the
/// lowest point since the last one, so GPS altitude jitter is not a climb.
/// Null when the route carries no altitude.
double? _elevationGain(List<RoutePoint> pts) {
  final alts = [
    for (final p in pts)
      if (p.alt != null) p.alt!,
  ];
  if (alts.length < 2) return null;
  var gain = 0.0, base = alts.first;
  for (final a in alts.skip(1)) {
    if (a < base) {
      base = a;
    } else if (a - base >= 3) {
      gain += a - base;
      base = a;
    }
  }
  return gain;
}

class _RoutePaint extends CustomPainter {
  final List<RoutePoint> points;
  final RouteMosaic? mosaic;
  final ui.Image? closer;
  final Rect closerAt;
  final Color ground, line;

  /// The card's zoom. The line and the two marks are drawn against it, so
  /// they keep one size on screen while the map under them grows.
  final TransformationController view;
  _RoutePaint({
    required this.points,
    required this.mosaic,
    this.closer,
    this.closerAt = Rect.zero,
    required this.ground,
    required this.line,
    required this.view,
  }) : super(repaint: view);

  @override
  void paint(Canvas canvas, Size size) {
    final zoom = view.value.getMaxScaleOnAxis();
    final m = mosaic;
    List<Offset> path;
    if (m != null) {
      canvas.drawImageRect(
        m.image,
        Rect.fromLTWH(0, 0, m.width, m.height),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
      if (closer case final near? when zoom > 1) {
        canvas.drawImageRect(
          near,
          Rect.fromLTWH(0, 0, near.width.toDouble(), near.height.toDouble()),
          closerAt,
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
      final sx = size.width / m.width, sy = size.height / m.height;
      path = [for (final o in m.path) Offset(o.dx * sx, o.dy * sy)];
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = ground);
      path = _project(size);
    }
    if (path.length < 2) return;
    final pp = Path()..moveTo(path.first.dx, path.first.dy);
    for (final o in path.skip(1)) {
      pp.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      pp,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4 / zoom
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    // The start: a dark disc ringed in white. The finish: a chequered disc.
    final r = 9 / zoom, ring = 2 / zoom;
    canvas.drawCircle(path.first, r, Paint()..color = C.char);
    canvas.drawCircle(
      path.first,
      r,
      Paint()
        ..color = C.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = ring,
    );
    final f = path.last;
    canvas.drawCircle(f, r, Paint()..color = C.white);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: f, radius: r - ring)));
    final sq = r / 3;
    for (var i = -5; i < 5; i++) {
      for (var j = -5; j < 5; j++) {
        if ((i + j).isEven) {
          canvas.drawRect(
            Rect.fromLTWH(f.dx + i * sq, f.dy + j * sq, sq, sq),
            Paint()..color = C.char,
          );
        }
      }
    }
    canvas.restore();
  }

  /// No basemap: the route projected onto the card, north up.
  List<Offset> _project(Size size) {
    var loLat = points.first.lat, hiLat = loLat;
    var loLng = points.first.lng, hiLng = loLng;
    for (final p in points) {
      loLat = math.min(loLat, p.lat);
      hiLat = math.max(hiLat, p.lat);
      loLng = math.min(loLng, p.lng);
      hiLng = math.max(hiLng, p.lng);
    }
    final k = math.cos((loLat + hiLat) / 2 * math.pi / 180);
    final w = math.max(1e-9, (hiLng - loLng) * k),
        h = math.max(1e-9, hiLat - loLat);
    final pad = S.x12;
    final scale = math.min(
      (size.width - pad * 2) / w,
      (size.height - pad * 2) / h,
    );
    final ox = (size.width - w * scale) / 2, oy = (size.height - h * scale) / 2;
    return [
      for (final p in points)
        Offset(ox + (p.lng - loLng) * k * scale, oy + (hiLat - p.lat) * scale),
    ];
  }

  @override
  bool shouldRepaint(_RoutePaint o) =>
      o.mosaic != mosaic || o.closer != closer || o.points != points;
}
