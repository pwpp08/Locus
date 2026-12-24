// START ACTIVITY — the screen behind Home's START ACTIVITY button, laid out
// after the reference: a header with the band's live heart rate (a disc on a
// blue grid, or, for an activity that records a route, the map with the
// reading at its side and a GPS switch), the selected activity with a row of
// quick picks and a search square, a card of targets (duration, distance on a
// route, strain, time in HR zones) under one switch, and a white START pill.
// The session itself is the one every other start uses: AppState.startWorkout,
// a LiveDraft, and the activity's own live screen.
//
// A sleep or a nap is not a workout: starting one notes the time
// (Prefs.restPending), and ending it writes the window the way Add Activity's
// Sleep tab does. The screen reopens on that running rest until it is ended
// or thrown away.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/db.dart' show LocalDb;
import '../../gps/gps_source.dart';
import '../../gps/route_types.dart';
import '../../models/alarm_item.dart';
import '../../state/app_state.dart';
import '../../state/clock_format.dart';
import '../../state/prefs.dart';
import '../../state/units_controller.dart';
import '../../state/workout_alerts.dart';
import '../../state/zone_alert.dart' show ZoneLimitAlert;
import '../activity/catalogue.dart';
import '../activity/live.dart';
import '../activity/live_map.dart';
import '../profile/alarm.dart' show AlarmCountdown, AlarmScreen;
import '../ui2.dart';
import 'add_activity.dart' show chooseActivity, saveRestWindow, sayRestSaved;
import 'home_screen.dart' show go, repoOf;
import 'window_editor.dart' show WindowKind, windowProblem;
import 'workout_screen.dart' show activityHost, loadSetHistory;

/// The strain scale the target sits on.
const double kStrainScale = 21;

/// What a strain reads as, in the words of its band.
String strainLevelOf(double s) => s > 18
    ? 'all-out'
    : s > 14
    ? 'strenuous'
    : s > 10
    ? 'moderate'
    : 'light';

/// The screen's own ground, measured off the reference: near black with a
/// little blue in it.
const Color _kGround = C.startGround;

/// The target card and the quick-pick squares.
const Color _kCard = C.startCard;
const Color _kSquare = C.startSquare;

/// A value box in a target row.
const Color _kBox = C.startBox;

/// The reference's switch: mint track, white thumb.
const Color _kSwitchOn = C.optimal;

/// A ticked box: the strain blue lifted towards white, as in the reference.
final Color _kTick = Color.lerp(C.dialStrain, C.white, .42)!;

/// The quick picks under the activity name, in the reference's order. An
/// activity chosen from the list that is not one of them takes the last place.
const List<String> kQuickActivities = [
  'Walking',
  'Weightlifting',
  'Running',
  'Functional',
];

/// The minutes the Time in HR Zones target offers.
const List<int> kZoneMinuteChoices = [5, 10, 15, 20, 30, 45, 60, 90];

String _hm(int min) => '${min ~/ 60}:${(min % 60).toString().padLeft(2, '0')}';
String _km(double km) =>
    km == km.roundToDouble() ? '${km.round()}' : km.toStringAsFixed(1);

class StartActivityScreen extends StatefulWidget {
  /// The activity to open on; running when null.
  final Activity? initial;

  /// A workout the band already sees going ("Workout in progress?" → Track
  /// it): the session starts at this moment, where the detector put the
  /// effort's start, not at the tap, and the heart rate since is put into it.
  /// The screen is otherwise the one a manual start shows.
  final DateTime? since;
  const StartActivityScreen({super.key, this.initial, this.since});

  @override
  State<StartActivityScreen> createState() => _StartActivityScreenState();
}

class _StartActivityScreenState extends State<StartActivityScreen> {
  late Activity _a =
      widget.initial ?? activityByName('Running') ?? allActivities.first;

  /// A sleep or a nap chosen in place of an activity, and when it began once it
  /// has. Sleep is what the screen opens on, unless it was opened for a
  /// particular activity (2026-12-03).
  late WindowKind? _rest = widget.initial == null && widget.since == null
      ? WindowKind.sleep
      : null;
  DateTime? _restSince;
  Timer? _tick;

  /// Record the route (the GPS switch).
  bool _gps = true;

  /// Where the phone last was, for the map; null until known (or when
  /// location is off or not allowed — nothing is asked here).
  (double, double)? _here;

  /// The targets: the card's switch, then each row's box and value.
  bool _targets = true;
  bool _durOn = false;
  int _durMin = 60;
  bool _distOn = false;
  double _distKm = 5;

  /// Buzz half way through each, too.
  bool _durHalf = Prefs.getBool(Prefs.activityTimerHalf, false);
  bool _distHalf = Prefs.getBool(Prefs.activityDistanceHalf, false);
  bool _strainOn = false;
  double _strain = 10;
  bool _zoneOn = false;
  int _zone = 3;
  int _zoneMin = 20;

  /// The highest zone you let yourself reach before the band buzzes (1 to 4);
  /// 0 off. Set from the Time in HR Zones sheet.
  int _zoneLimit = 0;

  bool _starting = false;
  String? _refused;

  /// Today's recommended strain, the middle of its range; null until the day
  /// has one.
  double? _recommended;
  double? _weightKg;
  AppState? _liveHrOwner;

  @override
  void initState() {
    super.initState();
    try {
      _liveHrOwner = context.read<AppState>()..retainLiveHrView();
    } catch (_) {}
    _zoneLimit =
        ZoneLimitAlert.parse(Prefs.getString(Prefs.activityZoneLimit, '')) ?? 0;
    final strain = double.tryParse(
      Prefs.getString(Prefs.activityStrainTarget, ''),
    );
    if (strain != null) {
      _strainOn = true;
      _strain = strain.clamp(0.0, kStrainScale);
    }
    final km = double.tryParse(
      Prefs.getString(Prefs.activityDistanceTarget, ''),
    );
    if (km != null && km > 0) {
      _distOn = true;
      _distKm = km.clamp(0.1, 200.9);
    }
    final zg = WorkoutAlerts.zoneGoalOf(
      Prefs.getString(Prefs.activityZoneTarget, ''),
    );
    if (zg != null) {
      _zoneOn = true;
      _zone = zg.$1;
      _zoneMin = zg.$2 ~/ 60;
    }
    _syncDuration();
    final parts = Prefs.getString(Prefs.restPending, '').split('|');
    final ms = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (ms != null && (parts[0] == 'sleep' || parts[0] == 'nap')) {
      _rest = parts[0] == 'sleep' ? WindowKind.sleep : WindowKind.nap;
      _restSince = DateTime.fromMillisecondsSinceEpoch(ms);
      _startTick();
    }
    _load();
    GpsSource.lastKnown().then((h) {
      if (mounted && h != null) setState(() => _here = h);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _liveHrOwner?.releaseLiveHrView();
    super.dispose();
  }

  /// The Duration row for the activity on screen: the countdown last set for
  /// it, else the timed activities' default (sauna 15, cold plunge 3…), else
  /// off.
  void _syncDuration() {
    final k = _a.typeKey;
    final set = WorkoutAlerts.timerFor(
      Prefs.getString(Prefs.activityTimer, ''),
      k,
    );
    final d = kTimerDefaults[k] ?? 0;
    _durOn = set != null || d > 0;
    _durMin = set != null ? set ~/ 60 : (d > 0 ? d : 60);
  }

  void _startTick() {
    _tick?.cancel();
    _tick = Timer.periodic(Motion.tick, (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) return;
    try {
      final today = await repo.getToday();
      final profile = await repo.getProfile();
      final coach = today['coach'];
      final t = coach is Map ? coach['strain_target'] : null;
      final lo = t is Map ? (t['low'] as num?)?.toDouble() : null;
      final hi = t is Map ? (t['high'] as num?)?.toDouble() : null;
      if (!mounted) return;
      setState(() {
        _recommended = lo != null && hi != null && hi > lo
            ? (lo + hi) / 2
            : null;
        if (!_strainOn && _recommended != null) {
          _strain = (_recommended! * 10).round() / 10;
        }
        _weightKg = (profile['weight_kg'] as num?)?.toDouble();
      });
    } catch (_) {}
  }

  bool get _route => _rest == null && typeRecordsRoute(_a.typeKey);

  /// What the live session reads at its first tick: every target on, or
  /// nothing when the card's switch is off.
  void _saveTargets() {
    final on = _targets && _rest == null;
    Prefs.setString(
      Prefs.activityStrainTarget,
      on && _strainOn ? _strain.toStringAsFixed(1) : '',
    );
    Prefs.setString(
      Prefs.activityTimer,
      on && _durOn ? '${_a.typeKey}|$_durMin' : '',
    );
    Prefs.setString(
      Prefs.activityDistanceTarget,
      // Three decimals only when a goal in miles needs them.
      on && _distOn && _route && _gps
          ? _distKm.toStringAsFixed(
              _distKm == (_distKm * 10).round() / 10 ? 1 : 3)
          : '',
    );
    Prefs.setBool(Prefs.activityTimerHalf, _durHalf);
    Prefs.setBool(Prefs.activityDistanceHalf, _distHalf);
    Prefs.setString(
      Prefs.activityZoneTarget,
      on && _zoneOn ? '$_zone|$_zoneMin' : '',
    );
    Prefs.setString(
      Prefs.activityZoneLimit,
      _zoneLimit == 0 ? '' : '$_zoneLimit',
    );
  }

  void _change(VoidCallback f) {
    setState(f);
    _saveTargets();
  }

  void _choose(Activity a) {
    if (_restSince != null) return;
    _change(() {
      _rest = null;
      _a = a;
      _refused = null;
      _syncDuration();
    });
  }

  Future<void> _pick() async {
    if (_restSince != null) return;
    final r = await chooseActivity(context);
    if (r == null || !mounted) return;
    setState(() {
      _rest = r.sleep;
      if (r.activity != null) _a = r.activity!;
      _refused = null;
      _syncDuration();
    });
    if (_rest == null) _saveTargets();
  }

  Future<void> _start() async {
    if (_starting) return;
    final rest = _rest;
    if (rest != null) {
      final now = DateTime.now();
      Prefs.setString(
        Prefs.restPending,
        '${rest == WindowKind.sleep ? 'sleep' : 'nap'}|${now.millisecondsSinceEpoch}',
      );
      setState(() {
        _restSince = now;
        _refused = null;
      });
      _startTick();
      return;
    }
    AppState app;
    try {
      app = context.read<AppState>();
    } catch (_) {
      return;
    }
    setState(() {
      _starting = true;
      _refused = null;
    });
    final nav = Navigator.of(context);
    if (app.activeWorkout != null) {
      setState(() {
        _starting = false;
        _refused =
            'A session is already running. Only one can be live at a time.';
      });
      return;
    }
    final history = await loadSetHistory();
    // Written before the session starts: its first tick reads them.
    _saveTargets();
    final since = widget.since;
    var earlier = const <(int, int)>[];
    if (since != null) {
      try {
        earlier = [
          for (final r in await LocalDb.hrSamplesInRange(
            since.millisecondsSinceEpoch ~/ 1000,
            DateTime.now().millisecondsSinceEpoch ~/ 1000,
          ))
            ((r['rec_ts'] as num).toInt(), (r['hr'] as num).toInt()),
        ];
      } catch (_) {
        // The clock still runs from the start; the minutes before the tap
        // just have no heart rate in them.
      }
    }
    app.startWorkout(
      type: _a.typeKey,
      trackRoute: _gps,
      startedAt: since,
      earlierHr: earlier,
    );
    if (app.activeWorkout == null) {
      if (mounted) {
        setState(() {
          _starting = false;
          _refused = 'The session could not start. Try again.';
        });
      }
      return;
    }
    // The live screen's clock is the draft's: it starts where the session
    // does, so a tracked bout shows its whole length, not the time since the
    // tap (the 2026-12-10 report).
    LiveDraft.begin(
      _a,
      private: _a.private,
      weightKg: _weightKg,
      startedAt: app.activeWorkout?.startTime,
    );
    await nav.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => liveFor(
          _a,
          private: _a.private,
          weightKg: _weightKg,
          host: activityHost(app, history: history),
        ),
      ),
    );
  }

  /// Ends the running sleep or nap: the window from its start to now.
  Future<void> _end() async {
    final k = _rest, since = _restSince;
    if (k == null || since == null || _starting) return;
    final now = DateTime.now();
    final bad = windowProblem(k, since, now, now);
    if (bad != null) {
      setState(() => _refused = bad);
      return;
    }
    AppState? app;
    try {
      app = context.read<AppState>();
    } catch (_) {}
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _starting = true;
      _refused = null;
    });
    try {
      // The window is saved at once; the re-analysis lands on its own.
      final plan = await saveRestWindow(app, k, since, now);
      Prefs.setString(Prefs.restPending, '');
      sayRestSaved(messenger, k, since, now, plan: plan);
      if (mounted) nav.pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _starting = false;
          _refused = 'Could not save that. Try again.';
        });
      }
    }
  }

  void _discard() {
    Prefs.setString(Prefs.restPending, '');
    _tick?.cancel();
    setState(() {
      _restSince = null;
      _refused = null;
    });
  }

  String get _restName => _rest == WindowKind.sleep ? 'Sleep' : 'Nap';

  /// The header's height under the status bar: the reference puts SELECTED
  /// ACTIVITY about 340 below it.
  static const double _kHead = 336;

  @override
  Widget build(BuildContext c) {
    int? hr;
    try {
      hr = c.select<AppState, int?>((a) => a.liveHr);
    } catch (_) {}
    final rest = _rest;
    final running = _restSince != null;
    final route = _route;
    final map = route && _gps;
    final inset = MediaQuery.paddingOf(c);
    final headH = inset.top + _kHead;
    const button = 54.0;
    final barH = button + S.x5 + S.x4 + inset.bottom;
    return FlatScaffold(
      backgroundColor: _kGround,
      body: Stack(
        children: [
          Positioned.fill(
            child: SingleChildScrollView(
              // The ground runs wider than the page on a tablet.
              clipBehavior: Clip.none,
              padding: EdgeInsets.only(bottom: barH + S.x4),
              child: Stack(
                children: [
                  // ── the ground: the map, or the blue grid behind the disc ──
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: headH + (map ? _kUnder : 40),
                    child: PageBleed(
                      behind: map
                          ? _MapGround(here: _here)
                          : _GridGround(centerY: inset.top + 192),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: headH,
                        child: map
                            ? _gpsHead(hr, inset.top)
                            : Padding(
                                padding: EdgeInsets.only(
                                  top: inset.top + 192 - 110,
                                ),
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: _Pulse(
                                    hr: hr,
                                    d: 176,
                                    clock: running
                                        ? _clock(
                                            DateTime.now().difference(
                                              _restSince!,
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                      ),
                      _selected(c, route, running),
                      const SizedBox(height: S.x5),
                      _quick(c),
                      const SizedBox(height: S.x5),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: S.x5),
                        child: rest == null
                            ? _targetCard(c, route)
                            : Column(
                                children: [
                                  if (running)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: S.x3,
                                      ),
                                      child: Text(
                                        '${_restName.toUpperCase()} · SINCE ${formatClockOf(_restSince!)}',
                                        textAlign: TextAlign.center,
                                        style: F.caps.copyWith(
                                          color: C.white.withValues(alpha: .6),
                                        ),
                                      ),
                                    ),
                                  _restAlarmCard(c, P.of(c), rest),
                                ],
                              ),
                      ),
                    ],
                  ),
                  // ── the way out, and the title ──
                  Positioned(
                    left: 0,
                    right: 0,
                    top: inset.top + S.x2,
                    child: SizedBox(
                      height: S.x12,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(
                            'START ACTIVITY',
                            style: F.saTitle.copyWith(color: C.white),
                          ),
                          Positioned(
                            left: S.x3,
                            child: Pressable(
                              onTap: () => Navigator.of(c).maybePop(),
                              semanticLabel: 'Close',
                              child: const SizedBox(
                                width: S.x12,
                                height: S.x12,
                                child: Icon(
                                  LucideIcons.x,
                                  size: I.xl,
                                  color: C.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // ── the start ──
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [_kGround.withValues(alpha: 0), _kGround],
                  stops: const [0, .3],
                ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  S.x5,
                  S.x5,
                  S.x5,
                  S.x4 + inset.bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_refused != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: S.x2),
                        child: Text(
                          _refused!,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: F.cap.copyWith(color: C.strainDown),
                        ),
                      ),
                    SizedBox(
                      height: button,
                      child: Row(
                        children: [
                          if (running) ...[
                            Pressable(
                              onTap: _starting ? null : _discard,
                              semanticLabel: 'Throw this away',
                              child: SizedBox(
                                width: S.x16 + S.x4,
                                height: button,
                                child: Center(
                                  child: Text(
                                    'DISCARD',
                                    style: F.cap.copyWith(
                                      color: C.white.withValues(alpha: .7),
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: S.x2),
                          ],
                          Expanded(
                            child: Pressable(
                              onTap: _starting
                                  ? null
                                  : (running ? _end : _start),
                              semanticLabel: running
                                  ? 'End ${_restName.toLowerCase()}'
                                  : (rest == null
                                        ? 'Start activity'
                                        : 'Start ${_restName.toLowerCase()}'),
                              child: Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: C.white.withValues(
                                    alpha: _starting ? .5 : 1,
                                  ),
                                  borderRadius: R.rPill,
                                ),
                                child: Text(
                                  running
                                      ? (_starting
                                            ? 'SAVING…'
                                            : 'END ${_restName.toUpperCase()}')
                                      : (rest == null
                                            ? 'START'
                                            : 'START ${_restName.toUpperCase()}'),
                                  style: F.saButton.copyWith(color: _kGround),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The map's header: the reading at the left, over the map.
  Widget _gpsHead(int? hr, double top) => Stack(
    children: [
      Positioned(
        left: S.x6,
        top: top + 172,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CustomPaint(
              size: const Size.square(34),
              painter: HeartPainter(C.dialStrain),
            ),
            Text(
              hr == null ? '--' : '$hr',
              style: F.saBpmSide.copyWith(color: C.white),
            ),
            Text(
              'BPM',
              style: F.caps.copyWith(
                color: C.white.withValues(alpha: .85),
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  /// SELECTED ACTIVITY, the name to change it by, and the GPS switch.
  Widget _selected(BuildContext c, bool route, bool running) {
    final name = _rest != null ? _restName : _a.displayName(c);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'SELECTED ACTIVITY',
            style: F.saLabel.copyWith(color: C.white.withValues(alpha: .85)),
          ),
          const SizedBox(height: S.x1),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Pressable(
                    onTap: running ? null : _pick,
                    semanticLabel: 'Activity $name. Change it',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: F.saName.copyWith(color: C.white),
                          ),
                        ),
                        if (!running) ...[
                          const SizedBox(width: S.x1),
                          const Icon(
                            LucideIcons.chevronDown,
                            size: I.xl,
                            color: C.white,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (route) ...[
                const SizedBox(width: S.x3),
                Text(
                  'GPS',
                  style: F.saLabel.copyWith(color: C.white, letterSpacing: 1.2),
                ),
                const SizedBox(width: S.x3),
                _Toggle(
                  _gps,
                  (v) => _change(() => _gps = v),
                  label: 'Record the route with GPS',
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// Four quick picks and the search square that opens the whole list.
  Widget _quick(BuildContext c) {
    final quick = [for (final n in kQuickActivities) ?activityByName(n)];
    final on = _rest == null && quick.any((a) => a.typeKey == _a.typeKey);
    if (_rest == null && !on && quick.isNotEmpty) quick[quick.length - 1] = _a;
    Widget square({
      required Widget child,
      required bool selected,
      required VoidCallback? onTap,
      required String label,
      bool search = false,
    }) => Expanded(
      child: AspectRatio(
        aspectRatio: 1,
        child: Pressable(
          onTap: onTap,
          semanticLabel: label,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? Color.alphaBlend(
                      C.dialStrain.withValues(alpha: .14),
                      _kGround,
                    )
                  : (search ? _kGround : _kSquare),
              borderRadius: R.rLg,
              border: selected
                  ? Border.all(color: C.dialStrain, width: 2.5)
                  : search
                  ? Border.all(
                      color: C.white.withValues(alpha: .22),
                      width: 1.5,
                    )
                  : null,
            ),
            child: child,
          ),
        ),
      ),
    );
    final running = _restSince != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x6),
      child: Row(
        children: [
          for (final a in quick) ...[
            square(
              selected: _rest == null && a.typeKey == _a.typeKey,
              onTap: running ? null : () => _choose(a),
              label: a.displayName(c),
              child: Icon(a.icon, size: I.xl, color: C.white),
            ),
            const SizedBox(width: S.x3 + S.half),
          ],
          square(
            selected: false,
            search: true,
            onTap: running ? null : _pick,
            label: 'Search activities',
            child: const Icon(LucideIcons.search, size: I.xl, color: C.white),
          ),
        ],
      ),
    );
  }

  /// The targets: one switch for all of them, then a row each.
  Widget _targetCard(BuildContext c, bool route) {
    final kmPer = _kmPer(c);
    final rows = <Widget>[
      _TargetRow(
        label: 'Duration',
        unit: 'hrs',
        on: _durOn,
        value: _durOn ? _hm(_durMin) : null,
        onCheck: (v) => _change(() => _durOn = v),
        onEdit: () => _pickDuration(c),
      ),
      if (route && _gps)
        _TargetRow(
          label: 'Distance',
          unit: kmPer == 1 ? 'km' : 'mi',
          on: _distOn,
          value: _distOn ? _km((_distKm / kmPer * 10).round() / 10) : null,
          onCheck: (v) => _change(() => _distOn = v),
          onEdit: () => _pickDistance(c),
        ),
      _TargetRow(
        label: 'Strain',
        on: _strainOn,
        value: _strainOn ? _strain.toStringAsFixed(1) : null,
        onCheck: (v) => _change(() => _strainOn = v),
        onEdit: () => _pickStrain(c),
      ),
      _TargetRow(
        label: 'Time in HR Zones',
        unit: 'mins',
        on: _zoneOn,
        value: _zoneOn ? '$_zoneMin' : null,
        pencil: true,
        onCheck: (v) => _change(() => _zoneOn = v),
        onEdit: () => _pickZones(c),
      ),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(S.x5, S.x5, S.x5, S.x3),
      decoration: const BoxDecoration(
        color: _kCard,
        borderRadius: BorderRadius.all(Radius.circular(S.x5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Toggle(
                _targets,
                (v) => _change(() => _targets = v),
                label: '${_a.displayName(c)} target',
              ),
              const SizedBox(width: S.x5),
              Expanded(
                child: Text(
                  '${_a.displayName(c)} Target',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.saCardHead.copyWith(color: C.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          AnimatedOpacity(
            duration: motion(c, Motion.fast),
            opacity: _targets ? 1 : .35,
            child: IgnorePointer(
              ignoring: !_targets,
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0)
                      Container(
                        height: 1.5,
                        color: C.white.withValues(alpha: .08),
                      ),
                    rows[i],
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Kilometres in one of the person's distance units. The goal is stored in
  /// km and picked in theirs; metric when no unit setting is in scope.
  double _kmPer(BuildContext c, {bool listen = true}) {
    try {
      return Provider.of<UnitsController>(c, listen: listen)
              .distanceUnitMeters /
          1000;
    } catch (_) {
      return 1;
    }
  }

  // ── the target editors ─────────────────────────────────────────────────
  Future<void> _pickDuration(BuildContext c) async {
    final v = await pickGoal(
      c,
      title: 'Duration',
      initial: (whole: _durMin ~/ 60, part: _durMin % 60, half: _durHalf),
      whole: (label: 'Hours', count: 24, text: (i) => '$i h'),
      part: (label: 'Minutes', count: 60, text: (i) => '$i min'),
      between: ':',
      halfWay: (h, m) {
        final s = (h * 60 + m) * 30;
        return s % 60 == 0 ? _hm(s ~/ 60) : '${_hm(s ~/ 60)}:30';
      },
      note:
          'Your band buzzes once a minute before the end and three times '
          'when time is up.',
    );
    if (v != null && mounted) {
      _change(() {
        _durMin = v.whole * 60 + v.part;
        _durHalf = v.half;
        _durOn = true;
      });
    }
  }

  Future<void> _pickDistance(BuildContext c) async {
    final kmPer = _kmPer(c, listen: false);
    final unit = kmPer == 1 ? 'km' : 'mi';
    final tenths = (_distKm / kmPer * 10).round();
    final v = await pickGoal(
      c,
      title: 'Distance',
      initial: (whole: tenths ~/ 10, part: tenths % 10, half: _distHalf),
      whole: (
        label: kmPer == 1 ? 'Kilometres' : 'Miles',
        count: kmPer == 1 ? 201 : 125,
        text: (i) => '$i'
      ),
      part: (label: 'Tenths', count: 10, text: (i) => '$i $unit'),
      between: '.',
      halfWay: (k, t) {
        final half = (k * 10 + t) / 20;
        return '${half.toStringAsFixed(t.isEven ? 1 : 2)} $unit';
      },
      note: 'Your band buzzes twice when the route reaches it.',
    );
    if (v != null && mounted) {
      _change(() {
        _distKm = (v.whole * 10 + v.part) / 10 * kmPer;
        _distHalf = v.half;
        _distOn = true;
      });
    }
  }

  void _setStrain(double v) => _change(() {
    _strain = (v.clamp(0.0, kStrainScale) * 10).round() / 10;
    _strainOn = true;
  });

  void _pickStrain(BuildContext c) {
    if (!_strainOn) _setStrain(_strain);
    AppSheet.show<void>(
      c,
      title: 'Strain target',
      child: StatefulBuilder(
        builder: (sc, set) {
          final p = P.of(sc);
          return _dial(sc, p, (v) {
            _setStrain(v);
            set(() {});
          });
        },
      ),
    );
  }

  void _pickZones(BuildContext c) {
    if (!_zoneOn) _change(() => _zoneOn = true);
    AppSheet.show<void>(
      c,
      title: 'Time in HR Zones',
      child: StatefulBuilder(
        builder: (sc, set) {
          final p = P.of(sc);
          void up(VoidCallback f) {
            _change(f);
            set(() {});
          }

          Text label(String t) => Text(
            t,
            style: F.caps.copyWith(color: p.ink3, fontWeight: FontWeight.w700),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              label('ZONE AND ABOVE'),
              const SizedBox(height: S.x2),
              RangeSegments(
                const ['1', '2', '3', '4', '5'],
                _zone - 1,
                (i) => up(() => _zone = i + 1),
                width: null,
              ),
              const SizedBox(height: S.x5),
              label('MINUTES'),
              const SizedBox(height: S.x2),
              _Chips<int>(
                kZoneMinuteChoices,
                _zoneMin,
                (m) => '$m',
                (m) => up(() => _zoneMin = m),
              ),
              const SizedBox(height: S.x3),
              _Note(
                'Your band buzzes twice once you have spent $_zoneMin minutes '
                'in zone $_zone or above.',
                p,
              ),
              const SizedBox(height: S.x6),
              label('BUZZ ABOVE ZONE'),
              const SizedBox(height: S.x2),
              RangeSegments(
                const ['OFF', '1', '2', '3', '4'],
                _zoneLimit,
                (i) => up(() => _zoneLimit = i),
                width: null,
              ),
              const SizedBox(height: S.x3),
              _Note(
                'The highest zone you want to stay in. Your band buzzes three '
                'times when your heart rate goes above it, and again every 30 '
                'seconds until you ease off.',
                p,
              ),
            ],
          );
        },
      ),
    );
  }

  /// The strain dial: drag round the ring to set the target.
  Widget _dial(BuildContext c, P p, ValueChanged<double> set) {
    final w = MediaQuery.sizeOf(c).width;
    final d = math.min(w * .62, 260.0);
    final goal = _strain;
    final frac = goal / kStrainScale;
    const knob = (S.x12 + S.x4) * 0.65;
    final stroke = d * .0625;
    final tr = d / 2 - stroke / 2;
    final a = frac * 2 * math.pi;
    return Column(
      children: [
        DialScrubber(
          value: frac,
          onChanged: (f) => set(f * kStrainScale),
          label: 'Strain target',
          describe: (f) => '${(f * kStrainScale).toStringAsFixed(1)} strain',
          step: 1 / (kStrainScale * 2),
          child: SizedBox(
            width: d,
            height: d,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: _TargetRing(frac, true, p.track)),
                ),
                Positioned(
                  left: d / 2 + tr * math.sin(a) - knob / 2,
                  top: d / 2 - tr * math.cos(a) - knob / 2,
                  child: Container(
                    width: knob,
                    height: knob,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: p.ink.withValues(alpha: .92),
                    ),
                    child: Icon(LucideIcons.activity, size: I.md, color: p.bg),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'ACTIVITY STRAIN',
                      style: F.caps.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: S.x2),
                    Text(
                      goal.toStringAsFixed(1),
                      style: F.n64.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: S.x2),
                    Text(
                      strainLevelOf(goal).toUpperCase(),
                      style: F.caps.copyWith(
                        color: p.ink3,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: S.x3),
                    Pressable(
                      onTap: () => set(_recommended ?? 10),
                      semanticLabel: _recommended == null
                          ? 'Reset the goal to 10'
                          : 'Reset the goal to today’s recommended strain',
                      child: Container(
                        width: S.x8,
                        height: S.x8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: p.ink3.withValues(alpha: .6),
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          LucideIcons.rotateCcw,
                          size: I.md,
                          color: p.ink3,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: S.x5),
        _Note(
          'A ${goal.toStringAsFixed(1)} Activity Strain represents '
          '${strainLevelOf(goal)} cardiovascular exertion. Your band buzzes '
          'twice when you reach it.',
          p,
        ),
      ],
    );
  }

  static String _clock(Duration d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  Widget _restAlarmCard(BuildContext c, P p, WindowKind rest) {
    final app = context.watch<AppState?>();
    if (app == null) return const SizedBox.shrink();

    final now = DateTime.now();
    final plan = app.alarmManager.computeNextArmedPlan(now);
    final isSleep = rest == WindowKind.sleep;

    // For nap, an alarm is relevant if it's within the next 4 hours
    final isNapAlarmUpcoming =
        !isSleep && plan != null && plan.time.difference(now).inHours < 4;
    final hasAlarm = isSleep ? plan != null : isNapAlarmUpcoming;

    final alarmTime = plan?.time;

    return Container(
      padding: const EdgeInsets.all(S.x3),
      decoration: BoxDecoration(
        color: p.card.withValues(alpha: .95),
        borderRadius: R.rXl,
        border: Border.all(color: p.line.withValues(alpha: .4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                hasAlarm ? LucideIcons.alarmClockCheck : LucideIcons.bellOff,
                size: I.md,
                color: hasAlarm ? C.optimal : p.ink3,
              ),
              const SizedBox(width: S.x2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasAlarm
                          ? (isSleep
                                ? 'Alarm set for ${formatClock(alarmTime!.hour, alarmTime.minute)}'
                                : 'Nap alarm: ${formatClock(alarmTime!.hour, alarmTime.minute)}')
                          : (isSleep
                                ? 'No alarm set for tomorrow'
                                : 'No alarm set for this nap'),
                      style: F.body.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (hasAlarm)
                      AlarmCountdown(
                        alarmTime,
                        style: F.cap.copyWith(color: p.ink2),
                      ),
                  ],
                ),
              ),
              Pressable(
                onTap: () async {
                  if (hasAlarm) {
                    go(c, const AlarmScreen());
                  } else {
                    final initial = isSleep
                        ? const TimeOfDay(hour: 7, minute: 0)
                        : TimeOfDay.fromDateTime(
                            now.add(const Duration(minutes: 30)),
                          );
                    final picked = await pickTime(
                      c,
                      initial: initial,
                      title: isSleep ? 'Wake time' : 'Alarm time',
                    );
                    if (picked != null) {
                      var target = DateTime(
                        now.year,
                        now.month,
                        now.day,
                        picked.hour,
                        picked.minute,
                      );
                      if (target.isBefore(now)) {
                        target = target.add(const Duration(days: 1));
                      }
                      await app.alarmManager.addAlarm(
                        AlarmItem(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          hour: picked.hour,
                          minute: picked.minute,
                          label: isSleep ? 'Wake up' : 'Nap alarm',
                          enabled: true,
                          days: const {},
                        ),
                      );
                      if (mounted) setState(() {});
                    }
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.x2,
                    vertical: S.x1,
                  ),
                  decoration: BoxDecoration(
                    color: p.wash(p.ink).withValues(alpha: .08),
                    borderRadius: R.rSm,
                  ),
                  child: Text(
                    hasAlarm ? 'CHANGE' : 'SET ALARM',
                    style: F.caps.copyWith(
                      color: hasAlarm ? p.ink2 : C.dialStrain,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (!isSleep && !hasAlarm) ...[
            const SizedBox(height: S.x2),
            Row(
              children: [
                Text('QUICK NAP:', style: F.caps.copyWith(color: p.ink3)),
                const SizedBox(width: S.x2),
                for (final mins in [20, 30, 45, 60]) ...[
                  Padding(
                    padding: const EdgeInsets.only(right: S.x1),
                    child: Pressable(
                      onTap: () async {
                        final target = now.add(Duration(minutes: mins));
                        await app.alarmManager.addAlarm(
                          AlarmItem(
                            id: DateTime.now().millisecondsSinceEpoch
                                .toString(),
                            hour: target.hour,
                            minute: target.minute,
                            label: 'Nap $mins min',
                            enabled: true,
                            days: const {},
                          ),
                        );
                        if (mounted) setState(() {});
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: S.x2,
                          vertical: S.half,
                        ),
                        decoration: BoxDecoration(
                          color: C.dialSleep.withValues(alpha: .2),
                          borderRadius: R.rSm,
                          border: Border.all(
                            color: C.dialSleep.withValues(alpha: .4),
                          ),
                        ),
                        child: Text(
                          '${mins}m',
                          style: F.cap.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The reference's switch: a mint track with a white thumb when on.
class _Toggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;
  const _Toggle(this.value, this.onChanged, {required this.label});

  @override
  Widget build(BuildContext c) => Semantics(
    toggled: value,
    child: Pressable(
      onTap: () => onChanged(!value),
      semanticLabel: label,
      child: AnimatedContainer(
        duration: motion(c, Motion.fast),
        curve: Ease.standard,
        width: 54,
        height: 32,
        padding: const EdgeInsets.all(S.half + S.hair),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: value ? _kSwitchOn : C.white.withValues(alpha: .18),
          borderRadius: R.rPill,
        ),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: C.white.withValues(alpha: value ? 1 : .85),
          ),
        ),
      ),
    ),
  );
}

/// One target: a box to tick, the name and its unit, and the value to tap.
class _TargetRow extends StatelessWidget {
  final String label;
  final String? unit;
  final bool on;
  final String? value;
  final bool pencil;
  final ValueChanged<bool> onCheck;
  final VoidCallback onEdit;
  const _TargetRow({
    required this.label,
    this.unit,
    required this.on,
    required this.value,
    this.pencil = false,
    required this.onCheck,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext c) {
    final v = value;
    return SizedBox(
      height: 82,
      child: Row(
        children: [
          Expanded(
            child: Pressable(
              onTap: () => onCheck(!on),
              semanticLabel: '$label target ${on ? 'on' : 'off'}',
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: motion(c, Motion.fast),
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: on ? _kTick : null,
                      borderRadius: R.rMd,
                      border: on
                          ? null
                          : Border.all(
                              color: C.white.withValues(alpha: .42),
                              width: 2,
                            ),
                    ),
                    child: on
                        ? const Icon(
                            LucideIcons.check,
                            size: I.md,
                            color: _kGround,
                          )
                        : null,
                  ),
                  const SizedBox(width: S.x4),
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: label),
                          if (unit != null)
                            TextSpan(
                              text: ' ($unit)',
                              style: TextStyle(
                                color: C.white.withValues(alpha: .55),
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.saRow.copyWith(color: C.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: S.x3),
          Pressable(
            onTap: onEdit,
            semanticLabel: v == null ? 'Set $label' : '$label $v. Change it',
            child: Container(
              height: 42,
              constraints: const BoxConstraints(minWidth: 46),
              padding: const EdgeInsets.symmetric(horizontal: S.x3 + S.half),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: v == null ? _kBox.withValues(alpha: .7) : _kBox,
                borderRadius: R.rLg,
              ),
              child: v != null
                  ? Text(v, style: F.saValue.copyWith(color: C.white))
                  : pencil
                  ? Icon(
                      LucideIcons.pencil,
                      size: I.md,
                      color: C.white.withValues(alpha: .35),
                    )
                  : Text(
                      '--',
                      style: F.num(F.head).copyWith(
                        color: C.white.withValues(alpha: .3),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A wrap of choices, the present one lit.
class _Chips<T> extends StatelessWidget {
  final List<T> all;
  final T now;
  final String Function(T) label;
  final ValueChanged<T> onPick;
  const _Chips(this.all, this.now, this.label, this.onPick);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Wrap(
      spacing: S.x2,
      runSpacing: S.x2,
      children: [
        for (final o in all)
          Pressable(
            onTap: () => onPick(o),
            semanticLabel: label(o),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: S.x4,
                vertical: S.x3,
              ),
              decoration: BoxDecoration(
                color: o == now ? p.inverse : p.card2,
                borderRadius: R.rMd,
              ),
              child: Text(
                label(o),
                style: F.num(F.body).copyWith(
                  color: o == now ? p.onInverse : p.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A line under an editor: what the band does about it.
class _Note extends StatelessWidget {
  final String text;
  final P p;
  const _Note(this.text, this.p);

  @override
  Widget build(BuildContext c) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(LucideIcons.vibrate, size: I.md, color: p.ink3),
      const SizedBox(width: S.x3),
      Expanded(
        child: Text(text, style: F.cap.copyWith(color: p.ink3, height: 1.4)),
      ),
    ],
  );
}

/// The header behind the disc: blue falling off to the ground, a faint grid
/// that fades out from the disc, and a glowing line through it.
class _GridGround extends StatelessWidget {
  final double centerY;
  const _GridGround({required this.centerY});

  @override
  Widget build(BuildContext c) =>
      RepaintBoundary(child: CustomPaint(painter: _GridPainter(centerY)));
}

class _GridPainter extends CustomPainter {
  final double cy;
  _GridPainter(this.cy);

  @override
  void paint(Canvas cv, Size s) {
    final r = Offset.zero & s;
    final c = Offset(s.width / 2, cy);
    cv.drawRect(
      r,
      Paint()
        ..shader = ui.Gradient.linear(
          r.topCenter,
          r.bottomCenter,
          const [C.startGridTop, C.startGridMid, _kGround],
          const [0, .6, 1],
        ),
    );
    cv.drawRect(
      r,
      Paint()
        ..shader = ui.Gradient.radial(c, s.width * .75, [
          C.dialStrain.withValues(alpha: .22),
          C.dialStrain.withValues(alpha: 0),
        ]),
    );
    // The grid, brightest round the disc.
    const step = 27.0;
    final grid = Paint()
      ..strokeWidth = 1
      ..shader = ui.Gradient.radial(c, s.width * .8, [
        C.white.withValues(alpha: .09),
        C.white.withValues(alpha: 0),
      ]);
    for (var x = c.dx % step; x < s.width; x += step) {
      cv.drawLine(Offset(x, 0), Offset(x, s.height), grid);
    }
    for (var y = cy % step; y < s.height; y += step) {
      cv.drawLine(Offset(0, y), Offset(s.width, y), grid);
    }
    // The line through the disc, and its glow.
    final across = ui.Gradient.linear(
      Offset(0, cy),
      Offset(s.width, cy),
      [
        C.dialStrain.withValues(alpha: .25),
        C.dialStrain,
        C.dialStrain,
        C.dialStrain.withValues(alpha: .25),
      ],
      const [0, .32, .68, 1],
    );
    cv.drawLine(
      Offset(0, cy),
      Offset(s.width, cy),
      Paint()
        ..strokeWidth = 7
        ..shader = across
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    cv.drawLine(
      Offset(0, cy),
      Offset(s.width, cy),
      Paint()
        ..strokeWidth = 2
        ..shader = across,
    );
    // Into the ground at the foot, with no edge.
    final foot = Rect.fromLTRB(0, s.height * .72, s.width, s.height);
    cv.drawRect(
      foot,
      Paint()
        ..shader = ui.Gradient.linear(foot.topCenter, foot.bottomCenter, [
          _kGround.withValues(alpha: 0),
          _kGround,
        ]),
    );
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.cy != cy;
}

/// How far the map's ground runs on under the header.
const double _kUnder = 96;

/// The header for a route: where you are on the dark map, faded into the
/// ground at its foot. Plain ground until the phone knows where it is.
class _MapGround extends StatelessWidget {
  final (double, double)? here;
  const _MapGround({required this.here});

  @override
  Widget build(BuildContext c) {
    final shade = Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _kGround.withValues(alpha: .92),
                _kGround.withValues(alpha: .8),
                _kGround.withValues(alpha: 0),
                _kGround.withValues(alpha: 0),
                _kGround,
              ],
              // Dark behind the title, and solid from just above SELECTED
              // ACTIVITY down: no street name runs through either.
              stops: const [0, .18, .36, .55, .74],
            ),
          ),
        ),
        // Darker behind the heart rate at the left, clearing before the dot.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                _kGround.withValues(alpha: .96),
                _kGround.withValues(alpha: .86),
                _kGround.withValues(alpha: 0),
              ],
              stops: const [0, .22, .5],
            ),
          ),
        ),
      ],
    );
    return ColoredBox(
      color: C.startMap,
      child: here == null
          ? shade
          : LiveMap(
              here: here,
              pad: .3,
              shade: shade,
              // Over the shade and clear of the row under the map.
              creditBottom: _kUnder + S.x3,
            ),
    );
  }
}

/// The dial's ring: a track all the way round and, from twelve o'clock to
/// [frac] of a turn, an arc that deepens towards the knob.
class _TargetRing extends CustomPainter {
  final double frac;
  final bool on;
  final Color track;
  _TargetRing(this.frac, this.on, this.track);

  @override
  void paint(Canvas cv, Size s) {
    final stroke = s.width * .0625;
    final r = math.min(s.width, s.height) / 2 - stroke / 2;
    final rect = Rect.fromCircle(
      center: Offset(s.width / 2, s.height / 2),
      radius: r,
    );
    cv.drawCircle(
      rect.center,
      r,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (!on || frac <= 0) return;
    final sweep = frac * 2 * math.pi;
    cv.save();
    cv.translate(rect.center.dx, rect.center.dy);
    cv.rotate(-math.pi / 2);
    cv.translate(-rect.center.dx, -rect.center.dy);
    cv.drawArc(
      rect,
      0,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: math.max(sweep, .01),
          colors: [
            Color.alphaBlend(C.char.withValues(alpha: .55), C.dialStrain),
            C.dialStrain,
          ],
        ).createShader(rect),
    );
    cv.restore();
  }

  @override
  bool shouldRepaint(_TargetRing old) =>
      old.frac != frac || old.on != on || old.track != track;
}

/// The heart-rate disc: a dark circle on the line with a heart, the reading
/// and BPM, that swells a little with each beat. A controller of its own
/// swings out and back at the beat's pace (no `.repeat(`); with reduced motion
/// it sits still. A running sleep or nap puts its clock under it.
class _Pulse extends StatefulWidget {
  final int? hr;
  final double d;
  final String? clock;
  const _Pulse({required this.hr, required this.d, this.clock});

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _t.reverse();
      if (s == AnimationStatus.dismissed) _t.forward();
    });

  /// One beat is a swell and a fall: half of it each way. With no reading the
  /// disc breathes at a resting pace.
  Duration get _half {
    final hr = widget.hr;
    final ms = hr == null || hr <= 0
        ? 500
        : (30000 / hr).clamp(240, 700).round();
    return Motion.fast * (ms / 120);
  }

  void _sync() {
    if (!Motion.enabled(context)) {
      _t.stop();
      return;
    }
    _t.duration = _half;
    if (!_t.isAnimating) _t.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    _t.duration = _half;
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final d = widget.d;
    final hr = widget.hr;
    final clock = widget.clock;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: d * 1.25,
          height: d * 1.25,
          child: AnimatedBuilder(
            animation: _t,
            builder: (_, child) {
              final t = Curves.easeInOut.transform(_t.value);
              return Stack(
                alignment: Alignment.center,
                children: [
                  // The faint ring round the disc.
                  Container(
                    width: d * 1.22,
                    height: d * 1.22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: C.white.withValues(alpha: .025 + .02 * t),
                    ),
                  ),
                  Transform.scale(scale: 1 + .02 * t, child: child),
                ],
              );
            },
            child: Container(
              width: d,
              height: d,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [C.startDisc, C.startDiscEdge],
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // The line's light caught across the middle of the disc.
                  Container(
                    height: d * .3,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          C.dialStrain.withValues(alpha: 0),
                          C.dialStrain.withValues(alpha: .16),
                          C.dialStrain.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CustomPaint(
                        size: const Size.square(36),
                        painter: HeartPainter(C.dialStrain),
                      ),
                      Text(
                        hr == null ? '--' : '$hr',
                        style: F.saBpm.copyWith(color: C.white),
                      ),
                      Text(
                        'BPM',
                        style: F.saLabel.copyWith(
                          color: C.white.withValues(alpha: .8),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (clock != null)
          Text(
            clock,
            style: F.n34.copyWith(color: C.white, fontWeight: FontWeight.w700),
          ),
      ],
    );
  }
}

/// A filled heart on a 24-unit grid, the same outline the stat icons draw,
/// for the pulse disc (Lucide has no filled glyph).
class HeartPainter extends CustomPainter {
  final Color color;
  HeartPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(
      Path()
        ..moveTo(12, 20.6)
        ..cubicTo(12, 20.6, 2.6, 15.4, 2.6, 8.9)
        ..cubicTo(2.6, 5.9, 4.8, 3.9, 7.4, 3.9)
        ..cubicTo(9.3, 3.9, 11, 4.9, 12, 6.6)
        ..cubicTo(13, 4.9, 14.7, 3.9, 16.6, 3.9)
        ..cubicTo(19.2, 3.9, 21.4, 5.9, 21.4, 8.9)
        ..cubicTo(21.4, 15.4, 12, 20.6, 12, 20.6)
        ..close(),
      Paint()..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(HeartPainter old) => old.color != color;
}
