// The live screens.
//
// Same interaction grammar — one shell, one clock, one pause/stop control —
// with a completely different middle. That difference is the point of the
// file: what the user is asked for depends on what nothing can measure.
//
//   MEASURED    route, journey, power        nothing to type; sensors do it
//   ENTERED     strength                     load, reps, RPE, rest
//               laps                         + LAP, pool length, stroke
//               flow                         pose, hold, breath
//               match                        score
//               interval                     rounds run themselves
//
// Nothing in here invents a measurement. [LiveFeed] is the seam to the band —
// every field nullable, and an absent one renders as a StatusCard rather than
// a zero. Calories are the one derived number, and they are derived from the
// activity's published MET and the user's weight (never from nothing), which
// is why they carry estimated confidence everywhere they appear.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import '../lucide.dart';

// The permission enum only — a pure value type, no geolocator call from this
// file. The rule this file keeps is no AppState and no LocalDb: the live
// screens describe a session, the caller owns it. Prefs is a synchronous
// key/value façade, not the app.
import '../../gps/gps_source.dart' show GpsPermissionStatus;
import '../../l10n/app_localizations.dart';
import '../../l10n/display_text.dart';
import '../../state/clock_format.dart';
import '../../gps/route_types.dart';
import '../../live/live_activity.dart';
import '../../state/prefs.dart';
import '../../state/workout_alerts.dart';
import '../../state/units_controller.dart';
import 'package:provider/provider.dart' show ReadContext;
import '../screens/home_screen.dart' show unitsOf;
import '../activity_icons.dart';
import '../charts.dart';
import '../grammar.dart';
import '../paint_activity.dart';
import '../theme.dart';
import '../wide.dart';
import '../sheet_parts.dart' show IconActionSheet, showCardDialog, CardDialog, CardButton;
import 'catalogue.dart';
import 'live_map.dart';
import '../screens/workout_detail.dart' show WorkoutDetailScreen;
import '../screens/start_activity.dart' show HeartPainter;
import 'summary.dart';
import 'live_strength_parts.dart';
import '../screens/strength_detail.dart' show openExerciseDetail;
import '../screens/strength_flow_parts.dart' show SwAltSwipe, SwButton, SwCoachMark, SwDashed, SwHandle, SwTile;
import '../../data/strength_store.dart' show PlannedExercise, PlannedSet;
import '../screens/strength_pick.dart' show pickStrengthExercises;

part 'live_strength.dart';

/// What the band and the phone know right now. Read once per tick.
///
/// There is no `watts`: nothing in this stack measures power (see [Arch]).
class LiveFeed {
  final int? hr;

  /// Spike-suppressed session peak, from the same accumulator the finished
  /// session banks — not `max(hr seen by this screen)`.
  final int? maxHr;
  final int? zone; // 1..5
  final int? calories;
  final double? strain;
  final double? distanceKm;
  final int? steps;
  final List<double> zoneMinutes; // five, Z1..Z5

  /// The stamp on the set [zoneMinutes] is binned with, and the ceiling it is
  /// 100 % of — `LiveWorkoutState.zoneSet`, pinned at session start. Carried so
  /// the summary this screen hands over on stop describes the same anchors the
  /// live bar was drawn against.
  final String? zoneSource;
  final num? zoneMaxHr;

  /// The five lower edges, in bpm, of that same set.
  final List<num>? zoneLowerBpm;

  /// Per-minute mean heart rate for the session so far, DENSE — one slot per
  /// session minute, `null` where the band recorded nothing.
  ///
  /// It has to carry the holes: `ActivityResult.hr` is `List<double?>` and the
  /// painter breaks its line at a null, so a compacted list here drew a band
  /// dropout as continuous and shifted every later reading earlier.
  ///
  /// The average of this IS the session average — a single instantaneous
  /// sample is not.
  final List<double?> hrCurve;

  /// The last minutes' heart rate every few seconds, holes kept: the heart
  /// rate page's line.
  final List<double?> hrTrace;
  final List<Offset> route;

  /// The route so far as (lat, lng), for the live map.
  final List<(double, double)> routeGeo;

  /// Whether a route recorder is actually running and taking fixes. The
  /// catalogue's `gps` flag says an activity DESERVES a route; only this says
  /// one is being recorded.
  final bool gpsActive;

  /// Why no route is being recorded, when the reason is a location permission
  /// the user can still fix. Null when nothing is wrong. Without this a denied
  /// permission simply produced no map and no sentence.
  final GpsPermissionStatus? routeIssue;

  /// What to do about [routeIssue] — re-ask, or open Settings. It rides on the
  /// feed because the feed is the one thing every live screen already has, and
  /// the caller owns which of the two it is.
  final VoidCallback? onFixRoute;

  /// Whether the band is connected right now. An absent heart rate means one
  /// thing when the band is streaming and something else entirely when it
  /// dropped ten minutes ago.
  final bool bandConnected;

  const LiveFeed({
    this.hr,
    this.maxHr,
    this.zone,
    this.calories,
    this.strain,
    this.distanceKm,
    this.steps,
    this.zoneMinutes = const [],
    this.zoneSource,
    this.zoneMaxHr,
    this.zoneLowerBpm,
    this.hrCurve = const [],
    this.hrTrace = const [],
    this.route = const [],
    this.routeGeo = const [],
    this.gpsActive = false,
    this.routeIssue,
    this.onFixRoute,
    this.bandConnected = false,
  });

  static const none = LiveFeed();

  /// Mean of the per-minute curve — the session's real average heart rate,
  /// null until a full minute has been folded in.
  /// Over the minutes that HAVE a reading. A dropout must not be averaged in
  /// as a zero, and it must not divide by minutes that measured nothing.
  int? get avgHr {
    final v = [for (final x in hrCurve) ?x];
    if (v.isEmpty) return null;
    return (v.reduce((a, b) => a + b) / v.length).round();
  }
}

typedef LiveFeedSource = LiveFeed Function();

/// Ends the session the app started: stops the live engine, persists what the
/// user typed against the session id, and returns the result ENRICHED with
/// whatever the stores now hold (the GPS route, above all).
///
/// It returns a result rather than taking one so this file stays free of
/// `AppState` and `LocalDb` — the live screens describe a session, the caller
/// owns it. A screen built without one still runs; it just does not persist,
/// which is exactly what the widget tests want.
typedef SessionFinish = Future<ActivityResult> Function(ActivityResult draft);

/// Starts a session in the app before the live screen opens. Returns false if
/// the app refused (one is already running).
typedef SessionStart = Future<bool> Function(Activity a);

/// Previous and best set for one exercise — the two references a lifter
/// actually uses. Absent for a lift they have never logged.
class SetHistory {
  final LoggedSet? previous, best;

  /// The sets of this exercise logged on the same weekday a week ago, in the
  /// order they were lifted: today's set 2 is read against [weekAgo][1].
  /// Empty when it was not trained that day.
  final List<LoggedSet> weekAgo;

  const SetHistory({this.previous, this.best, this.weekAgo = const []});
}

/// Everything the activity screens need FROM the app, in one object.
///
/// Picker → setup → live is three constructors deep, and every one of these
/// used to be an optional parameter that no caller passed — which is how the
/// setup screen ended up saying "No band connected" while the band was
/// streaming. One object, threaded once, and a default that is honest about
/// having no app behind it (tests, previews).
class ActivityHost {
  /// The band and phone, read once per tick.
  final LiveFeedSource? feed;

  /// Opens a real session in the app. False means it refused — one is
  /// already running — and the live screen must not open.
  final SessionStart? onStart;

  /// Closes it, persists what was typed, and enriches the result.
  final SessionFinish? onFinish;

  /// Banks the sets logged SO FAR, on every change. A typed set is the one
  /// thing in a session that no sensor can reproduce, so it is written the
  /// moment it exists rather than at finish — the whole log used to live in
  /// widget state until the user pressed stop.
  final void Function(List<LoggedSet> sets)? onSets;

  /// Previous and best set per exercise key, from the user's own log.
  final Map<String, SetHistory> history;

  /// Whether the band is connected right now.
  final bool bandConnected;

  /// When the session went quiet, if it has been quiet long enough to look
  /// forgotten; null while it is active. Stop then offers to end it there.
  final DateTime? Function()? quietSince;

  /// Moves the end of the session [onFinish] is about to close back to this
  /// instant. Called just before [onFinish], only when the user chose it.
  final void Function(DateTime endAt)? endAt;

  /// Throws the running session away: nothing is saved.
  final Future<void> Function()? discard;

  /// The stored row of a finished session, for the after-workout screen.
  final Future<Map<String, dynamic>?> Function(String id)? sessionRow;

  /// Writes the sets, reps and loads the person ended a session with back to
  /// the saved workout [id] it was started from.
  final Future<void> Function(String id, List<PlannedExercise> plan)?
      saveRoutine;

  const ActivityHost({
    this.feed,
    this.onStart,
    this.onFinish,
    this.onSets,
    this.history = const {},
    this.bandConnected = false,
    this.quietSince,
    this.endAt,
    this.discard,
    this.sessionRow,
    this.saveRoutine,
  });

  /// No app behind the screens: they still render, nothing is persisted.
  static const none = ActivityHost();
}

// ══════════════ THE SESSION, ABOVE THE ROUTE ══════════════

/// The running session's own state, held above the screen that draws it.
///
/// The live screen used to own every byte of a session. The header's
/// "Minimise" called `Navigator.maybePop` and an iOS back-swipe did the same,
/// so the sets, laps and score the user had typed died with the route while
/// `AppState.activeWorkout` stayed open — after which the app refused every
/// further workout and offered no way back into the one it was holding.
///
/// The entries live here instead, mirrored into Prefs on every change: a
/// minimised session outlives its route, and a killed process loses the
/// screen rather than the typing. [begin] is called by whoever starts the
/// session (setup), [clear] by whoever ends it. A screen built without a
/// draft — a test, a preview — simply has nothing to restore and nothing to
/// save, which is exactly the old behaviour.
class LiveDraft {
  static const _key = 'live.session_draft';

  /// The catalogue key of the activity being done, so the bar that reopens a
  /// minimised session knows which screen to build.
  final String activityKey;
  final bool private;
  final double? weightKg;
  final DateTime startedAt;

  /// Interval config chosen on the setup screen — null for every archetype
  /// but [Track.interval], where 45/30/8 used to be a constant nothing let
  /// the user change.
  final int? workSec;
  final int? restSec;
  final int? rounds;

  /// Seconds banked in earlier pauses, and when the current pause began. The
  /// clock is wall time minus these, so it stays true across a long
  /// background spell or a relaunch instead of counting screen-on seconds.
  int pausedSec;
  DateTime? pausedAt;

  /// The archetype's own entries — sets, laps, score. Opaque here: whichever
  /// screen wrote a key is the one that reads it back.
  final Map<String, Object?> data;

  LiveDraft._(this.activityKey,
      {required this.startedAt,
      this.private = false,
      this.weightKg,
      this.workSec,
      this.restSec,
      this.rounds,
      this.pausedSec = 0,
      this.pausedAt,
      Map<String, Object?>? data})
      : data = data ?? <String, Object?>{};

  static LiveDraft? _current;
  static bool _loaded = false;

  /// The session in progress, or null. Read from Prefs once per process, so a
  /// relaunch after a kill still finds a workout that was never finished.
  static LiveDraft? get current {
    if (!_loaded) {
      _loaded = true;
      _current = _decode(Prefs.getString(_key, ''));
    }
    return _current;
  }

  /// Open a draft for a session the app has just accepted.
  ///
  /// [startedAt] is the session's own start when it began before this call
  /// (a tracked bout is backdated to where the effort began); now otherwise.
  static LiveDraft begin(Activity a,
      {bool private = false,
      double? weightKg,
      int? workSec,
      int? restSec,
      int? rounds,
      DateTime? startedAt}) {
    _loaded = true;
    final now = DateTime.now();
    _current = LiveDraft._(a.typeKey,
        startedAt:
            startedAt != null && startedAt.isBefore(now) ? startedAt : now,
        private: private,
        weightKg: weightKg,
        workSec: workSec,
        restSec: restSec,
        rounds: rounds);
    _save();
    return _current!;
  }

  /// Drop the in-memory copy WITHOUT touching what was written. The next read
  /// comes off Prefs again — which is what a relaunch after a kill does, and
  /// the only way to test that the entries actually survive one.
  @visibleForTesting
  static void debugForget() {
    _loaded = false;
    _current = null;
  }

  /// The session is over (or was never really there).
  static void clear() {
    _loaded = true;
    _current = null;
    Prefs.setString(_key, '');
  }

  /// Wall-clock seconds this session has been running, pauses removed.
  int get elapsedSec {
    final now = DateTime.now();
    final inPause = pausedAt == null ? 0 : now.difference(pausedAt!).inSeconds;
    final v = now.difference(startedAt).inSeconds - pausedSec - inPause;
    return v < 0 ? 0 : v;
  }

  void setPaused(bool on) {
    if (on) {
      pausedAt ??= DateTime.now();
    } else if (pausedAt != null) {
      pausedSec += DateTime.now().difference(pausedAt!).inSeconds;
      pausedAt = null;
    }
    _save();
  }

  /// Record one of the archetype's entries. Written straight through — the
  /// point of the draft is that nothing waits for a "save".
  void put(String key, Object? value) {
    data[key] = value;
    _save();
  }

  static void _save() {
    final d = _current;
    if (d == null) return Prefs.setString(_key, '');
    Prefs.setString(
        _key,
        jsonEncode({
          'a': d.activityKey,
          'private': d.private,
          'weight': d.weightKg,
          'work_sec': d.workSec,
          'rest_sec': d.restSec,
          'rounds': d.rounds,
          'start': d.startedAt.millisecondsSinceEpoch,
          'paused_sec': d.pausedSec,
          'paused_at': d.pausedAt?.millisecondsSinceEpoch,
          'data': d.data,
        }));
  }

  static LiveDraft? _decode(String raw) {
    if (raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final key = m['a'];
      final start = m['start'];
      if (key is! String || start is! num) return null;
      return LiveDraft._(
        key,
        startedAt: DateTime.fromMillisecondsSinceEpoch(start.toInt()),
        private: m['private'] == true,
        weightKg: (m['weight'] as num?)?.toDouble(),
        workSec: (m['work_sec'] as num?)?.toInt(),
        restSec: (m['rest_sec'] as num?)?.toInt(),
        rounds: (m['rounds'] as num?)?.toInt(),
        pausedSec: (m['paused_sec'] as num?)?.toInt() ?? 0,
        pausedAt: (m['paused_at'] as num?) == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (m['paused_at'] as num).toInt()),
        data: (m['data'] as Map?)?.cast<String, Object?>(),
      );
    } catch (_) {
      // A draft we cannot read is a draft we do not have.
      return null;
    }
  }
}

/// The live screen for [a]. One switch, nine archetypes, six screens — route,
/// journey, power and basic all measure rather than ask, so they share one.
Widget liveFor(
  Activity a, {
  bool private = false,
  double? weightKg,
  ActivityHost host = ActivityHost.none,

  /// Explicit interval config, from the setup screen that just chose it.
  /// Null falls back to [LiveDraft.current] (a resume/minimise, where the
  /// screen that reopens the session never chose anything itself) and then
  /// to the old 45/30/8 defaults.
  int? intervalWorkSec,
  int? intervalRestSec,
  int? intervalRounds,
}) {
  final p = private || a.private;
  final feed = host.feed;
  final history = host.history;
  final onFinish = host.onFinish;
  final screen = switch (archOf(a)) {
    Arch.strength => LiveStrength(a,
        feed: feed,
        weightKg: weightKg,
        history: history,
        private: p,
        onFinish: onFinish,
        onSets: host.onSets,
        onSaveRoutine: host.saveRoutine),
    Arch.laps => LiveSwim(a,
        feed: feed, weightKg: weightKg, private: p, onFinish: onFinish),
    Arch.flow when !kMeasuredStillness.contains(a.typeKey) => LiveFlow(a,
        feed: feed, weightKg: weightKg, private: p, onFinish: onFinish),
    Arch.match => LiveMatch(a,
        feed: feed, weightKg: weightKg, private: p, onFinish: onFinish),
    Arch.interval => LiveInterval(a,
        feed: feed,
        weightKg: weightKg,
        private: p,
        onFinish: onFinish,
        workSec: intervalWorkSec ?? LiveDraft.current?.workSec ?? 45,
        restSec: intervalRestSec ?? LiveDraft.current?.restSec ?? 30,
        rounds: intervalRounds ?? LiveDraft.current?.rounds ?? 8),
    _ => LiveMeasured(a,
        feed: feed, weightKg: weightKg, private: p, onFinish: onFinish),
  };
  // No app behind it (tests, previews): nothing to ask on stop.
  return host.quietSince == null
      ? screen
      : _HostScope(host: host, child: screen);
}

/// Still activities with nothing to log: a countdown and the heart, on the
/// measured screen rather than the pose logger.
const kMeasuredStillness = {
  'sauna', 'cold_plunge', 'meditation', 'breathwork',
  'foam_rolling',
  'non-sleep_deep_rest',
  'sound_healing',
  'increase_alertness',
  'increase_relaxation',
  'vagus_nerve_stimulation',
  'infrared_sauna',
  'steam_room',
  'hot_tub',
  'warm_bath',
  'cold_shower',
  'contrast_therapy',
  'massage_therapy',
  'percussive_massage',
  'acupuncture',
  'chiropractor',
  'air_compression',
  'bright_light_therapy',
  'red_light_therapy',
  'other_-_recovery',
};

/// The host, reachable from the shell's stop without threading it through
/// every archetype's constructor.
class _HostScope extends InheritedWidget {
  final ActivityHost host;
  const _HostScope({required this.host, required super.child});

  @override
  bool updateShouldNotify(_HostScope old) => old.host != host;
}

/// "You stopped moving at 15:58" — end there, or keep the whole session.
/// True ends it at [at], false keeps it, null backs out of stopping.
Future<bool?> _askTrim(BuildContext c, DateTime at) {
  final clock = formatClockMinute(at.hour * 60 + at.minute);
  return AppSheet.show<bool>(
    c,
    title: 'You stopped moving at $clock',
    child: Text(
      'Your heart rate has been at rest since then. End the session there, '
      'so the quiet time does not count as training?',
      style: F.cap.copyWith(color: P.of(c).ink2, height: 1.5),
    ),
    actions: [
      Builder(
        builder: (s) => BigButton('End at $clock',
            icon: LucideIcons.clock, onTap: () => Navigator.of(s).pop(true)),
      ),
      Builder(
        builder: (s) => BigButton('Keep the whole session',
            soft: true, onTap: () => Navigator.of(s).pop(false)),
      ),
    ],
  );
}

// ══════════════ THE SHELL ══════════════

class LiveShell extends StatefulWidget {
  final Activity a;
  final String subtitle;
  final bool private;
  final double? weightKg;

  /// The archetype's middle. Rebuilt every tick with elapsed seconds, unless
  /// [bodyFollowsClock] says it has nothing that changes with the clock.
  final Widget Function(BuildContext c, int elapsed) body;

  /// Whether [body] shows anything that moves with the clock or the band.
  /// False builds it once per rebuild of this shell and leaves the 1 Hz tick
  /// alone: a strength session is entirely typed, so ticking redrew a set list
  /// that cannot have changed, once a second, for the length of the workout.
  final bool bodyFollowsClock;

  /// Anything pinned above the transport controls — the strength logger's
  /// "Log set", for instance. It gets no clock: it is rebuilt when the screen
  /// that owns it changes, not on the tick.
  final Widget Function(BuildContext c)? footer;

  /// What this session became, built when the user stops it.
  final ActivityResult Function(int elapsed) result;

  /// Replaces the activity's name and [subtitle] in the header (the strength
  /// logger names the exercise there), and the button at its right.
  final Widget? headerCenter, trailing;

  /// Hands the finished session to the app to be persisted, and takes back
  /// whatever the stores can add to it. Absent in tests and previews.
  final SessionFinish? onFinish;

  /// Replaces the minimise chevron at the header's left.
  final Widget? leading;

  /// Replaces [footer] and the pause / finish row: the screen draws its own
  /// bottom bar and is handed the shell's finish.
  final Widget Function(BuildContext c, VoidCallback finish)? bottom;

  /// False when [body] scrolls itself (a reorderable list cannot sit inside
  /// the shell's own ListView).
  final bool scrollBody;

  /// [bottom] draws its own padding and the safe area under it (a keypad that
  /// reaches the screen's foot).
  final bool bareBottom;

  /// Shows the black SAVING… then SAVED pages while the session is written.
  final bool savingPages;

  const LiveShell(
    this.a, {
    super.key,
    required this.body,
    required this.result,
    this.bodyFollowsClock = true,
    this.subtitle = '',
    this.private = false,
    this.weightKg,
    this.footer,
    this.onFinish,
    this.headerCenter,
    this.trailing,
    this.leading,
    this.bottom,
    this.scrollBody = true,
    this.bareBottom = false,
    this.savingPages = false,
  });

  @override
  State<LiveShell> createState() => LiveShellState();
}

/// Once ever: on a phone that has Live Updates ("Live Alerts") but has them
/// off for this app, offer the phone's switch. The status row on the Live
/// activity settings page stays as the way back later.
Future<void> maybeAskLiveAlerts(BuildContext context) async {
  if (!LiveActivity.enabled || !LiveActivity.chip || LiveActivity.promoAsked) {
    return;
  }
  if (await LiveActivity.promotedStatus() != PromotedStatus.off) return;
  LiveActivity.promoAsked = true;
  if (!context.mounted) return;
  await AppSheet.show<void>(
    context,
    title: 'Turn on live alerts',
    child: Builder(
      builder: (c) => Text(
        'Your phone can pin a running workout to the status bar and the '
        'lock screen, with its heart rate and time. It is off for Locus: '
        'turn on live alerts in the next screen.',
        style: F.cap.copyWith(color: P.of(c).ink2, height: 1.5),
      ),
    ),
    actions: [
      Builder(
        builder: (s) => BigButton('Open settings', onTap: () {
          Navigator.of(s).pop();
          unawaited(LiveActivity.openPromotionSettings());
        }),
      ),
      Builder(
        builder: (s) => BigButton('Not now',
            soft: true, onTap: () => Navigator.of(s).pop()),
      ),
    ],
  );
}

class LiveShellState extends State<LiveShell> {
  /// How many live screens are up, so a tapped workout notification does not
  /// open a second one.
  static int showing = 0;

  /// Set by the notification's End button; the live screen asks before it
  /// ends anything, then runs its own finish (trim, short-session, summary).
  static final ValueNotifier<bool> endRequested = ValueNotifier<bool>(false);

  /// Seeded from the draft, so reopening a minimised session — or relaunching
  /// after a kill — carries on from where the session actually is rather than
  /// from zero.
  ///
  /// A listenable rather than a field behind `setState`: the tick used to
  /// rebuild and re-lay-out this whole screen once a second for the length of
  /// a workout — header, transport controls and all — when the only thing that
  /// moves is the middle.
  late final ValueNotifier<int> clock =
      ValueNotifier<int>(LiveDraft.current?.elapsedSec ?? 0);
  int get elapsed => clock.value;
  late bool paused = LiveDraft.current?.pausedAt != null;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    showing++;
    endRequested.addListener(_onEndRequested);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (endRequested.value) return _onEndRequested();
      await _askLockScreenAccess();
      if (mounted) await maybeAskLiveAlerts(context);
    });
    // The session clock is real time, not motion: it runs whether or not the
    // platform wants animation, and it stops in dispose so nothing outlives
    // the screen. With a draft it is READ from wall time rather than counted
    // in ticks — a screen that was backgrounded for ten minutes must not come
    // back ten minutes behind the session it is drawing.
    _t = Timer.periodic(Motion.tick, (_) {
      if (!mounted) return;
      final d = LiveDraft.current;
      if (d != null) {
        clock.value = d.elapsedSec;
      } else if (!paused) {
        clock.value++;
      }
    });
  }

  /// Once, on the first live screen: waking the phone shows the workout over
  /// the lock screen only if the phone lets this app do that (Android 14+
  /// makes it a setting). Never asked again, whatever the answer.
  Future<void> _askLockScreenAccess() async {
    const asked = 'live_activity.fsi_asked';
    if (!LiveActivity.enabled || Prefs.getBool(asked, false)) return;
    if (await LiveActivity.canUseFullScreenIntent()) return;
    Prefs.setBool(asked, true);
    if (!mounted) return;
    await AppSheet.show<void>(
      context,
      title: 'Workout on the lock screen',
      child: Builder(
        builder: (c) => Text(
          'Allow full screen notifications and waking your phone during a '
          'workout shows it right away, without unlocking.',
          style: F.cap.copyWith(color: P.of(c).ink2, height: 1.5),
        ),
      ),
      actions: [
        Builder(
          builder: (s) => BigButton('Open settings', onTap: () {
            Navigator.of(s).pop();
            unawaited(LiveActivity.openFullScreenSettings());
          }),
        ),
        Builder(
          builder: (s) => BigButton('Not now',
              soft: true, onTap: () => Navigator.of(s).pop()),
        ),
      ],
    );
  }

  Future<void> _onEndRequested() async {
    if (!endRequested.value || !mounted || _finishing) return;
    endRequested.value = false;
    await _askEnd();
  }

  /// END WORKOUT, then the finish itself.
  Future<void> _askEnd() async {
    final ok = await _askLive(context,
        title: 'End workout',
        body: 'Are you sure you want to end this workout?\n'
            'All your data will be saved.',
        action: 'Save');
    if (ok && mounted) await finish(asked: true);
  }

  Future<void> _askDiscard() async {
    final ok = await _askLive(context,
        title: 'Discard workout',
        body: 'Are you sure you want to discard this workout?\n'
            'All its data will be lost.',
        action: 'Discard');
    if (ok && mounted) await discard();
  }

  @override
  void dispose() {
    showing--;
    endRequested.removeListener(_onEndRequested);
    _t?.cancel();
    clock.dispose();
    super.dispose();
  }

  bool _finishing = false;

  /// Throws the session away: the app's open session is deleted, the draft is
  /// cleared and every screen of the set-up goes with it.
  Future<void> discard() async {
    _t?.cancel();
    final nav = Navigator.of(context);
    final host = context.getInheritedWidgetOfExactType<_HostScope>()?.host;
    try {
      await host?.discard?.call();
    } catch (_) {}
    LiveDraft.clear();
    nav.popUntil((r) => r.isFirst);
  }

  /// [asked]: the person has just said Save, so a short session is not asked
  /// about a second time.
  Future<void> finish({bool asked = false}) async {
    // Stopping twice would stop the app's session twice and save the strength
    // log twice; the second tap must do nothing at all.
    if (_finishing) return;
    _finishing = true;
    // A session that went quiet long ago was probably forgotten: ask whether
    // to end it where the user stopped, before anything is torn down.
    final host = context.getInheritedWidgetOfExactType<_HostScope>()?.host;
    final quiet = host?.quietSince?.call();
    var endElapsed = elapsed;
    if (quiet != null && host?.endAt != null) {
      final trim = await _askTrim(context, quiet);
      if (!mounted) return;
      if (trim == null) {
        _finishing = false;
        return;
      }
      if (trim) {
        final cut = DateTime.now().difference(quiet).inSeconds;
        endElapsed = math.max(0, elapsed - cut);
        host!.endAt!(quiet);
      }
    }
    if (!asked && endElapsed < 3 * 60 && host?.discard != null) {
      final keep = await AppDialog.show(context,
          title: 'Short session',
          body: 'This session is under 3 minutes. Save it, or discard it?',
          primary: 'Save',
          destructive: 'Discard');
      if (!mounted) return;
      if (keep == null) {
        _finishing = false;
        return;
      }
      if (keep == DialogChoice.destructive) {
        await discard();
        return;
      }
    }
    _t?.cancel();
    final draft = widget.result(endElapsed);
    // The app writes the session, flushes the GPS tail and hands back what it
    // could add. A failure here must still land the user on their summary —
    // losing the screen is worse than losing the enrichment.
    var result = draft;
    // A throw here is `stopWorkout` or the strength write failing, which means
    // the session is NOT in the database. The summary still opens, because
    // losing the screen is worse — but it is told, so it can say so and offer
    // the retry instead of drawing a plausible summary of nothing.
    final onFinish = widget.onFinish;
    Future<ActivityResult> Function()? retrySave;
    final saved = ValueNotifier<bool>(false);
    if (widget.savingPages) {
      unawaited(Navigator.of(context).push(PageRouteBuilder<void>(
          opaque: true,
          pageBuilder: (_, _, _) => SwSavingPage(saved: saved),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero)));
    }
    try {
      result = await onFinish?.call(draft) ?? draft;
    } catch (_) {
      result = draft;
      retrySave = onFinish == null ? null : () => onFinish(draft);
    }
    if (widget.savingPages && retrySave == null) {
      saved.value = true;
      await Future<void>.delayed(Motion.roll);
    }
    // The session is over: no draft to reopen, and no resume bar.
    LiveDraft.clear();
    // Saved, and not a lift (whose sets only the summary lays out): the
    // activity's own detail screen, the same one My Day opens.
    final id = result.sessionId;
    Map<String, dynamic>? row;
    if (retrySave == null &&
        id != null &&
        result.arch != Arch.strength &&
        host?.sessionRow != null) {
      try {
        row = await host!.sessionRow!(id);
      } catch (_) {}
    }
    if (!mounted) return;
    if (row != null) {
      final session = row;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
            builder: (_) => WorkoutDetailScreen(session: session)),
        (r) => r.isFirst,
      );
      return;
    }
    // Everything under the summary belongs to setting this session up —
    // picker, setup, the live screen itself. Back from a summary used to land
    // on "choose an activity", immediately after finishing one.
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        // `justFinished` — TS-09's prompt is asked here and only here. On a
        // failed write `result` is the draft, which carries no session id, so
        // the prompt does not appear over a session that is not in the
        // database.
        builder: (_) => ActivitySummary(result,
            weightKg: widget.weightKg,
            onRetrySave: retrySave,
            justFinished: true),
      ),
      (r) => r.isFirst,
    );
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final a = widget.a;
    return Builder(builder: (c) => _shell(c, P.of(c), l, a));
  }

  /// The countdown set on Start Activity for this activity, in seconds.
  late final int? _countdown = WorkoutAlerts.timerFor(
      Prefs.getString(Prefs.activityTimer, ''), widget.a.typeKey);

  /// Every screen but the strength logger (which draws its own header and
  /// bottom bar) gets the blue header with the transport in it.
  bool get _blue => widget.headerCenter == null && widget.bottom == null;

  void _togglePause() => setState(() {
        paused = !paused;
        LiveDraft.current?.setPaused(paused);
      });

  /// Running: a flag and the clock, one button that pauses. Paused: Discard
  /// and End & Save, over a black bar that carries on.
  Widget _blueHeader(BuildContext c, P p, AppLocalizations? l, Activity a) {
    final top = MediaQuery.paddingOf(c).top;
    Widget time() => ExcludeSemantics(
          child: ValueListenableBuilder<int>(
            valueListenable: clock,
            builder: (_, e, _) => Text(_hhmmss(e),
                style: LVA.clock.copyWith(color: C.white)),
          ),
        );
    Widget action(IconData i, String label, VoidCallback f) => Expanded(
          child: Pressable(
            onTap: f,
            semanticLabel: label,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(i, size: I.md, color: C.white),
                const SizedBox(width: S.x2),
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LVA.action.copyWith(color: C.white)),
                ),
              ],
            ),
          ),
        );
    final running = Stack(alignment: Alignment.center, children: [
      Pressable(
        onTap: _togglePause,
        semanticLabel: l?.activityLivePauseLabel ?? 'Pause',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x5),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              const CustomPaint(
                  size: Size.square(I.md), painter: _FlagPainter(C.white)),
              const SizedBox(width: S.x2),
              time(),
            ]),
            if (widget.subtitle.isNotEmpty)
              Text(widget.subtitle.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      F.over.copyWith(color: C.white.withValues(alpha: .85))),
            if (_countdown case final t?)
              ExcludeSemantics(
                child: ValueListenableBuilder<int>(
                  valueListenable: clock,
                  builder: (_, e, _) => Text(
                      e >= t ? 'TIME IS UP' : '${clock2(t - e)} LEFT',
                      style: F.over.copyWith(
                          color: C.white.withValues(alpha: .85))),
                ),
              ),
          ]),
        ),
      ),
      Positioned(
        left: S.x1,
        child: Pressable(
          onTap: () => Navigator.maybePop(c),
          semanticLabel: l?.activityLiveMinimiseLabel ?? 'Minimise',
          child: Icon(LucideIcons.chevronDown,
              size: I.lg, color: C.white.withValues(alpha: .85)),
        ),
      ),
      if (widget.private)
        const Positioned(
          right: S.x4,
          child: Icon(LucideIcons.lock, size: I.md, color: C.white),
        ),
    ]);
    return PageGround(
      decoration: const BoxDecoration(color: C.dialStrain),
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: LVA.headH),
          child: !paused
              ? SizedBox(
                  width: double.infinity,
                  child: running,
                )
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    height: LVA.headH - LVA.pausedH,
                    child: Row(children: [
                      action(LucideIcons.trash2, 'Discard', _askDiscard),
                      action(LucideIcons.save, 'End & Save', _askEnd),
                    ]),
                  ),
                  SizedBox(
                    height: LVA.pausedH,
                    child: PageGround.flat(
                    LVA.black,
                    child: Pressable(
                      onTap: _togglePause,
                      semanticLabel: l?.activityLiveResumeLabel ?? 'Resume',
                      child: SizedBox(
                        width: double.infinity,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const CustomPaint(
                                size: Size.square(I.sm),
                                painter: _PlayPainter(C.white)),
                            const SizedBox(width: S.x3),
                            time(),
                          ],
                        ),
                      ),
                    ),
                  )),
                ]),
        ),
      ),
    );
  }

  Widget _shell(BuildContext c, P p, AppLocalizations? l, Activity a) {
    final blue = _blue;
    return Scaffold(
      // The clock reaches the header and the bottom bar too: a strength
      // session draws its timer in the header and its set clock in the pill.
      body: _LiveClock(clock, child: SafeArea(
        top: !blue,
        bottom: !widget.bareBottom,
        child: Column(children: [
          if (blue) _blueHeader(c, p, l, a),
          if (!blue)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x5),
            child: Row(children: [
              // A real minimise: the session lives on [LiveDraft], not on this
              // route, so leaving the screen — by this chevron, by Android
              // back, or by an iOS edge-swipe — puts it away rather than
              // destroying it. The bar above the tab bar brings it back.
              widget.leading ??
                  RoundIconButton(
                    LucideIcons.chevronDown,
                    () => Navigator.maybePop(c),
                    l?.activityLiveMinimiseLabel ?? 'Minimise',
                  ),
                  Expanded(
                    child: widget.headerCenter ?? Column(
                      children: [
                        Text(
                          a.displayName(c).toUpperCase(),
                          style: F.over.copyWith(color: p.on(a.color)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  if (widget.subtitle.isNotEmpty)
                    Text(widget.subtitle,
                        style: F.over.copyWith(color: p.ink3),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                ]),
              ),
              // Balances the minimise button, so the title stays centred.
              widget.trailing ??
                  SizedBox(
                    width: S.x12,
                    child: widget.private
                        ? Icon(LucideIcons.lock, size: I.md, color: p.ink3)
                        : null,
                  ),
            ]),
          ),
          Expanded(
            // The tick reaches the body and stops there. A body that does not
            // follow the clock is handed through as `child`, which is the same
            // widget instance on every tick — so its whole subtree is skipped
            // rather than rebuilt — and the parts of it that DO move once a
            // second ask for the tick themselves, through [LiveTick].
            child: _LiveClock(
              clock,
              child: !widget.scrollBody
                  ? Builder(builder: (bc) => widget.body(bc, clock.value))
                  : Builder(
                builder: (bc) => ValueListenableBuilder<int>(
                  valueListenable: clock,
                  child: widget.bodyFollowsClock
                      ? null
                      : widget.body(bc, clock.value),
                  builder: (bc2, e, child) => ListView(
                    padding: const EdgeInsets.fromLTRB(S.x5, 0, S.x5, S.x4),
                    children: [child ?? widget.body(bc2, e)],
                  ),
                ),
              ),
            ),
          ),
          if (widget.bottom != null)
            widget.bareBottom
                ? widget.bottom!(c, finish)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(S.x5, S.x3, S.x5, S.x4),
                    child: widget.bottom!(c, finish),
                  ),
          if (widget.bottom == null && widget.footer != null)
            Padding(
              padding: EdgeInsets.fromLTRB(S.x5, 0, S.x5, blue ? S.x4 : 0),
              child: widget.footer!(c),
            ),
          if (widget.bottom == null && !blue)
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x5, S.x4, S.x5, S.x5),
            child: Row(children: [
              // A control with no callback is announced as content and does
              // nothing when activated. Locking the screen is not implemented,
              // so the affordance is not drawn.
              //
              // The screen's one primary control, in the START pill's blue,
              // unless the screen has a bigger one above it (Log set), which
              // then keeps the blue to itself.
              Expanded(
                child: Pressable(
                  semanticLabel: paused
                      ? (l?.activityLiveResumeLabel ?? 'Resume')
                      : (l?.activityLivePauseLabel ?? 'Pause'),
                  onTap: _togglePause,
                  child: Container(
                    height: S.x12 + S.x2,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: widget.footer == null ? C.dialStrain : p.card2,
                        borderRadius: R.rButton),
                    child: Icon(
                        paused ? LucideIcons.play : LucideIcons.pause,
                        size: I.lg,
                        color: widget.footer == null ? C.white : p.ink),
                  ),
                ),
              ),
              const SizedBox(width: S.x4),
              _round(p, LucideIcons.square, p.card2, p.on(C.dialStrain),
                  l?.activityLiveFinishSessionLabel ?? 'Finish session',
                  finish),
            ]),
          ),
        ]),
      )),
    );
  }

  Widget _round(P p, IconData i, Color bg, Color fg, String label,
          VoidCallback? onTap) =>
      Pressable(
        semanticLabel: label,
        onTap: onTap,
        child: Container(
          width: S.x12 + S.x2,
          height: S.x12 + S.x2,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: Icon(i, size: I.md, color: fg),
        ),
      );
}

/// The shell's clock, offered to the body without subscribing anyone to it.
/// Looked up with `getInheritedWidgetOfExactType` (see [LiveTick]) rather than
/// depended on, because depending on it is the 1 Hz whole-screen rebuild this
/// exists to avoid.
class _LiveClock extends InheritedWidget {
  final ValueNotifier<int> clock;
  const _LiveClock(this.clock, {required super.child});

  @override
  bool updateShouldNotify(_LiveClock old) => old.clock != clock;
}

/// The one part of a body that does follow the clock, in a body that mostly
/// does not. Outside a [LiveShell] it builds once at zero, which is what a
/// preview or a widget test wants.
class LiveTick extends StatelessWidget {
  final Widget Function(BuildContext c, int elapsed) builder;
  const LiveTick(this.builder, {super.key});

  @override
  Widget build(BuildContext c) {
    final clock = c.getInheritedWidgetOfExactType<_LiveClock>()?.clock;
    return clock == null
        ? builder(c, 0)
        : ValueListenableBuilder<int>(
            valueListenable: clock,
            builder: (bc, e, _) => builder(bc, e));
  }
}

// ══════════════ SHARED PIECES ══════════════

/// "00:00:08": the live header's clock, hours always shown.
String _hhmmss(int s) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(s ~/ 3600)}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}

/// "12:41" for a countdown's remainder.
String clock2(int s) => clock(s);

/// The one big number. [F.n48] and no bigger — a display size that only
/// exists on one screen is how seven type steps became forty.
/// Speak a transition. A haptic reaches a wrist and nothing else — the two
/// moments a paced session actually has to announce (rest is over, work
/// begins) were buzz-only, so a screen-reader user driving an interval workout
/// had no signal at all.
void say(BuildContext c, String what) =>
    SemanticsService.sendAnnouncement(View.of(c), what, TextDirection.ltr);

/// [ExcludeSemantics] because it is rebuilt every second for the length of a
/// workout: left in the tree it re-announces itself at 1 Hz, which makes a
/// screen reader unusable for exactly as long as the session lasts. The
/// elapsed time is on the shell's own label; the moments worth hearing are
/// announced explicitly (see [say]).
Widget bigNum(P p, String v, String unit) => ExcludeSemantics(
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
            child: Text(v,
                style: F.n48.copyWith(color: p.ink),
                maxLines: 1,
                overflow: TextOverflow.ellipsis)),
        if (unit.isNotEmpty) ...[
          const SizedBox(width: S.x2),
          Text(unit, style: F.t2.copyWith(color: p.ink3)),
        ],
      ],
    ));

/// Up to three supporting numbers. A stat with nothing behind it is omitted,
/// never rendered as a dash — and an entirely empty row is no row.
Widget statRow(P p, List<(String, String)> items) => items.isEmpty
    ? const SizedBox.shrink()
    : Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) Container(width: 1, height: 36, color: p.line),
          Expanded(
            child: Column(children: [
              Text(items[i].$1, style: F.n24.copyWith(color: p.ink)),
              const SizedBox(height: S.x1),
              Text(items[i].$2,
                  style: F.over.copyWith(color: p.ink3),
                  textAlign: TextAlign.center),
            ]),
          ),
        ],
      ],
      );

Widget counterButton(P p, IconData i, Color col, String label,
        VoidCallback onTap,
        {double size = 56}) =>
    Pressable(
      semanticLabel: label,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: p.card2, shape: BoxShape.circle),
        child: Icon(i, size: size * .42, color: col),
      ),
    );

/// The live heart-rate block, or an honest absence.
class LiveHeart extends StatelessWidget {
  final LiveFeed feed;
  const LiveHeart(this.feed, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    if (feed.hr == null) {
      // One card used to cover both, and it told a user whose band had
      // dropped mid-session to adjust the fit of a band that was not there.
      return feed.bandConnected
          ? StatusCard(
              l?.activityLiveNoHrYetTitle ?? 'No heart rate yet',
              l?.activityLiveNoHrYetBody ??
                  'The band is connected but has not reported a beat, so it '
                      'needs to be snug, a finger-width above the wrist bone.',
              icon: LucideIcons.heartPulse,
            )
          : StatusCard(
              l?.activityLiveNoHrTitle ?? 'No heart rate',
              l?.activityLiveNoHrBody ??
                  'The band is not connected, so nothing is arriving for '
                      'this session.',
              icon: LucideIcons.heartPulse,
            );
    }
    final z = feed.zone;
    return Column(children: [
      // A Wrap, not a Row: the beat, its unit and the zone pill fit one line
      // at a normal text size and overflowed the live screen by 64 px at an
      // accessibility one. Two lines is the honest answer; a clipped heart
      // rate on a screen the user is exercising in front of is not.
      //
      // The heart rate is the screen's hero, at n64 — scaled down inside
      // the line rather than clipped when an accessibility size makes it wider
      // than the phone.
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: S.x2,
        runSpacing: S.x1,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Icon(LucideIcons.heart, size: I.lg, color: p.ink),
                  const SizedBox(width: S.x2),
                  Text('${feed.hr}', style: F.n64.copyWith(color: p.ink)),
                  const SizedBox(width: S.x1),
                  Text(l?.activityLiveBpmUnit ?? 'bpm',
                      style: F.body.copyWith(color: p.ink3)),
                ]),
          ),
          if (z != null)
            // The zone's OWN colour, the one the bar underneath paints it in. A
            // fixed green said "zone 5" and "zone 1" in the same breath.
            Pill(l?.activityLiveZoneLabel(z) ?? 'Zone $z',
                ZoneRows.pigment[(z - 1).clamp(0, 4)]),
        ],
      ),
      // The session so far, minute by minute, in coral: the live line. A
      // shape under the number, not a chart to read values off — the summary
      // is where the curve gets its axis. Gaps stay gaps (the painter breaks
      // at a null), and with fewer than two minutes there is no line.
      if (feed.hrCurve.whereType<double>().length >= 2) ...[
        const SizedBox(height: S.x3),
        ExcludeSemantics(
          child: SizedBox(
            height: S.x16,
            child: CustomPaint(
              size: Size.infinite,
              painter: LineChart(feed.hrCurve, p.on(C.dialStrain),
                  fill: false, dotInk: p.bg),
            ),
          ),
        ),
      ],
      if (feed.zoneMinutes.length == 5) ...[
        const SizedBox(height: S.x4),
        ZoneRows(feed.zoneMinutes,
            lowerBpm: feed.zoneLowerBpm,
            title: l?.activityLiveTimeInZonesTitle ?? 'Time in zones'),
      ],
    ]);
  }

}

/// Why this session is being recorded without a route, and the one thing that
/// would fix it. The session keeps running either way — a missing map is not a
/// reason to stop a run — but it is named rather than left blank.
Widget? _routeIssueCard(
    BuildContext c, GpsPermissionStatus? issue, VoidCallback? onFix) {
  final l = AppLocalizations.of(c);
  return switch (issue) {
    null => null,
    // Title and action, no body. The body was cut as slop; the AFFORDANCE is
    // not slop — denied is the one branch a user can actually resolve from
    // here, and dropping the whole card left them with a missing map and no
    // way to fix it.
    GpsPermissionStatus.denied => StatusCard(
        l?.activityLiveNoRouteNotAllowedTitle ??
            'No route: location not allowed',
        '',
        fix: l?.activityLiveAllowLocation ?? 'Allow location',
        onFix: onFix,
        icon: LucideIcons.mapPin,
      ),
    GpsPermissionStatus.serviceOff => StatusCard(
        l?.activityLiveNoRouteOffTitle ?? 'No route: location is off',
        l?.activityLiveNoRouteOffBody ??
            'Location services are off on this phone, so no fixes are '
                'arriving.',
        fix: l?.activityLiveTurnOnLocation ?? 'Turn on location',
        onFix: onFix,
        icon: LucideIcons.mapPin,
      ),
    GpsPermissionStatus.deniedForever => StatusCard(
        l?.activityLiveNoRouteNotAllowedTitle ??
            'No route: location not allowed',
        l?.activityLiveDeniedForeverBody ??
            'Location is denied for this app, which only Settings can '
                'change.',
        fix: l?.activityLiveOpenSettings ?? 'Open Settings',
        onFix: onFix,
        icon: LucideIcons.mapPin,
      ),
    // `granted` cannot reach here: it is never stored as an issue.
    _ => StatusCard(
        l?.activityLiveNoRouteFailedTitle ?? 'No route: location failed',
        l?.activityLiveNoRouteFailedBody ??
            'The phone returned an error when asked for a fix.',
        fix: l?.activityLiveTryAgain ?? 'Try again',
        onFix: onFix,
        icon: LucideIcons.mapPin,
      ),
  };
}

/// MET-derived calories for the elapsed time, or the feed's own figure when
/// the band produced one. Null when body weight is unknown — the whole point
/// of the MET formula is that it needs a mass.
int? _kcal(Activity a, LiveFeed feed, double? weightKg, int elapsed) =>
    feed.calories ?? a.kcal(weightKg, (elapsed / 60).round());

/// Display text for a swim stroke — [key] stays the canonical English value
/// stored on the session (see [LiveSwim]'s `strokes` and [_baseResult]'s
/// `stroke:`); only what the user reads is translated.
String _strokeLabel(BuildContext c, String key) {
  final l = AppLocalizations.of(c);
  return switch (key) {
    'Free' => l?.activityLiveStrokeFree ?? 'Free',
    'Back' => l?.activityLiveStrokeBack ?? 'Back',
    'Breast' => l?.activityLiveStrokeBreast ?? 'Breast',
    'Fly' => l?.activityLiveStrokeFly ?? 'Fly',
    _ => key,
  };
}

/// Display text for a yoga pose — [key] stays the canonical English value
/// stored in [LiveFlow]'s `poses` and passed to [_baseResult]'s `poses:`.
String _poseLabel(BuildContext c, String key) {
  final l = AppLocalizations.of(c);
  return switch (key) {
    'Mountain' => l?.activityLivePoseMountain ?? 'Mountain',
    'Forward fold' => l?.activityLivePoseForwardFold ?? 'Forward fold',
    'Plank' => l?.activityLivePosePlank ?? 'Plank',
    'Warrior II' => l?.activityLivePoseWarriorTwo ?? 'Warrior II',
    'Triangle' => l?.activityLivePoseTriangle ?? 'Triangle',
    'Chair' => l?.activityLivePoseChair ?? 'Chair',
    'Pigeon' => l?.activityLivePosePigeon ?? 'Pigeon',
    'Bridge' => l?.activityLivePoseBridge ?? 'Bridge',
    "Child's pose" => l?.activityLivePoseChildsPose ?? "Child's pose",
    'Savasana' => l?.activityLivePoseSavasana ?? 'Savasana',
    _ => key,
  };
}

/// The three-up row every live screen ends with.
List<(String, String)> _commonStats(
    BuildContext c, Activity a, LiveFeed feed, double? weightKg, int elapsed) {
  final l = AppLocalizations.of(c);
  final kcal = _kcal(a, feed, weightKg, elapsed);
  final goal = double.tryParse(Prefs.getString(Prefs.activityStrainTarget, ''));
  return [
    if (kcal != null) ('$kcal', l?.activityLiveKcalEstUnit ?? 'kcal · est'),
    if (feed.strain != null)
      (
        // Against the goal set on Start Activity, when there is one.
        goal == null
            ? feed.strain!.toStringAsFixed(1)
            : '${feed.strain!.toStringAsFixed(1)}/${goal.toStringAsFixed(1)}',
        l?.activityLiveStrainUnit ?? 'strain'
      ),
    if (feed.steps != null) ('${feed.steps}', l?.activityLiveStepsUnit ?? 'steps'),
  ];
}

ActivityResult _baseResult(
  Activity a,
  LiveFeed feed,
  double? weightKg,
  int elapsed,
  bool private, {
  StrengthLog strength = StrengthLog.empty,
  List<int> lapSecs = const [],
  int? poolLengthM,
  String? stroke,
  List<IntervalRound> rounds = const [],
  List<String> poses = const [],
  List<(int, int)> gameScore = const [],
}) =>
    ActivityResult(
      a,
      // When the session was really started. Derived from the elapsed clock
      // only without a draft (tests, previews) — and that derivation is wrong
      // for a paused session, which began earlier than `now - elapsed`.
      //
      // `Motion.tick * elapsed` rather than a literal: theme.dart is the only
      // file allowed to spell a Duration, and one second times N seconds is
      // exactly what this is.
      start: LiveDraft.current?.startedAt ??
          DateTime.now().subtract(Motion.tick * elapsed),
      duration: Motion.tick * elapsed,
      private: private,
      // The AVERAGE, from the per-minute curve. This used to be `feed.hr` —
      // the single instantaneous sample that happened to be on screen when
      // the user pressed stop, labelled "Avg HR" on the summary.
      avgHr: feed.avgHr,
      maxHr: feed.maxHr,
      calories: _kcal(a, feed, weightKg, elapsed),
      strain: feed.strain,
      hr: feed.hrCurve,
      zoneMinutes: feed.zoneMinutes,
      zoneSource: feed.zoneSource,
      zoneMaxHr: feed.zoneMaxHr,
      zoneLowerBpm: feed.zoneLowerBpm,
      // The same count the live screen has printed all session, carried onto
      // the summary it hands over to. Null stays null: `stopWorkout` only banks
      // `sessions.steps` when there is one, so an unmeasured session reads the
      // same before and after it is stored.
      steps: feed.steps,
      route: feed.route,
      distanceKm: feed.distanceKm,
      strength: strength,
      lapSecs: lapSecs,
      poolLengthM: poolLengthM,
      stroke: stroke,
      rounds: rounds,
      poses: poses,
      gameScore: gameScore,
    );

// ══════════════ MEASURED — route, journey, power, basic ══════════════

class LiveMeasured extends StatelessWidget {
  final Activity a;
  final LiveFeedSource? feed;
  final double? weightKg;
  final bool private;
  final SessionFinish? onFinish;

  /// The tab it opens on (0 strain, 1 heart rate, 2 map).
  final int tab;

  const LiveMeasured(this.a,
      {super.key,
      this.feed,
      this.weightKg,
      this.private = false,
      this.onFinish,
      this.tab = 0});

  @override
  Widget build(BuildContext c) {
    return LiveShell(
      a,
      private: private,
      weightKg: weightKg,
      onFinish: onFinish,
      result: (elapsed) =>
          _baseResult(a, feed?.call() ?? LiveFeed.none, weightKg, elapsed,
              private),
      scrollBody: false,
      bodyFollowsClock: false,
      // Its ground runs to the bottom edge; the page doors clear the inset.
      bareBottom: true,
      body: (ctx, _) => _MeasuredTabs(a,
          feed: feed, weightKg: weightKg, private: private, tab: tab),
    );
  }
}

/// HEART RATE, ACTIVITY STRAIN and, for an activity that records a route,
/// MAP: three pages side by side under the blue header, swiped between, with
/// the neighbours named beside the dots at the foot. Each page ticks itself.
class _MeasuredTabs extends StatefulWidget {
  final Activity a;
  final LiveFeedSource? feed;
  final double? weightKg;
  final bool private;
  final int tab;
  const _MeasuredTabs(this.a,
      {this.feed, this.weightKg, this.private = false, this.tab = 0});

  @override
  State<_MeasuredTabs> createState() => _MeasuredTabsState();
}

class _MeasuredTabsState extends State<_MeasuredTabs> {
  /// Strain is the page it opens on, with heart rate to its left.
  late int _page = switch (widget.tab) { 1 => 0, 2 => 2, _ => 1 };
  late final PageController _pages = PageController(initialPage: _page);

  LiveFeed get _f => widget.feed?.call() ?? LiveFeed.none;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int to) {
    if (Motion.enabled(context)) {
      _pages.animateToPage(to, duration: Motion.slow, curve: Curves.easeOut);
    } else {
      _pages.jumpToPage(to);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final map = typeRecordsRoute(widget.a.typeKey) || _f.gpsActive;
    final names = ['Heart Rate', 'Activity Strain', if (map) 'Map'];
    final i = _page.clamp(0, names.length - 1);
    return PageGround(
      decoration: const BoxDecoration(gradient: LVA.ground),
      child: Column(children: [
        Expanded(
          child: PageView(
            controller: _pages,
            onPageChanged: (k) => setState(() => _page = k),
            children: [
              LiveTick((tc, e) => _heartPage(tc, p, _f, e)),
              LiveTick((tc, e) => _strainPage(tc, p, _f, e)),
              if (map) LiveTick((tc, e) => _mapPage(tc, p, _f, e)),
            ],
          ),
        ),
        _foot(names, i),
      ]),
    );
  }

  /// "← Heart Rate   • ● •   Map →".
  Widget _foot(List<String> names, int i) {
    Widget door(int to, {required bool left}) => to < 0 || to >= names.length
        ? const SizedBox.shrink()
        : Align(
            alignment: left ? Alignment.centerLeft : Alignment.centerRight,
            child: Pressable(
              onTap: () => _go(to),
              semanticLabel: 'Show ${names[to].toLowerCase()}',
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (left) ...[
                  const Icon(LucideIcons.arrowLeft, size: S.x3, color: LVA.soft),
                  const SizedBox(width: S.x1),
                ],
                Flexible(
                  child: Text(names[to],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LVA.nav.copyWith(color: LVA.soft)),
                ),
                if (!left) ...[
                  const SizedBox(width: S.x1),
                  const Icon(LucideIcons.arrowRight, size: S.x3, color: LVA.soft),
                ],
              ]),
            ),
          );
    return Padding(
      padding: EdgeInsets.fromLTRB(
          S.x2, S.x1, S.x2, MediaQuery.paddingOf(context).bottom),
      child: Row(children: [
        Expanded(child: door(i - 1, left: true)),
        ExcludeSemantics(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var k = 0; k < names.length; k++)
              Container(
                width: S.x2,
                height: S.x2,
                margin: const EdgeInsets.symmetric(horizontal: S.x1 + S.hair),
                decoration: BoxDecoration(
                    color: k == i ? C.white : LVA.rule, shape: BoxShape.circle),
              ),
          ]),
        ),
        Expanded(child: door(i + 1, left: false)),
      ]),
    );
  }

  /// A page as tall as the room there is, scrolling when the text is larger:
  /// [head] fills what [foot] leaves, and never less than [least].
  Widget _room(double least, Widget Function(Size s) head, List<Widget> foot) =>
      LayoutBuilder(
        builder: (_, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(
              child: Column(children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                        minHeight: least, minWidth: double.infinity),
                    child: _Slack(
                        child: LayoutBuilder(
                            builder: (_, room) => head(room.biggest))),
                  ),
                ),
                ...foot,
              ]),
            ),
          ),
        ),
      );

  /// What is missing and what to do about it, under the figures.
  List<Widget> _notes(List<Widget?> cards) => [
        for (final card in cards)
          if (card != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, 0),
              child: card,
            ),
      ];

  Widget _strainPage(BuildContext c, P p, LiveFeed f, int e) {
    final goal =
        double.tryParse(Prefs.getString(Prefs.activityStrainTarget, ''));
    final s = f.strain;
    final kcal = _kcal(widget.a, f, widget.weightKg, e);
    final under = s == null
        ? (e < 60 ? 'READY IN ${60 - e}' : 'CALIBRATING')
        : goal != null
            ? 'GOAL ${goal.toStringAsFixed(1)}'
            : _strainWord(s);
    return _room(
      S.x16 * 4,
      (size) {
        final d = math.min(size.width * .737, size.height * .86);
        return Align(
          alignment: const Alignment(0, .3),
          child: SizedBox.square(
            dimension: d,
            child: CustomPaint(
              painter: _StrainRing(
                  s == null ? 0 : s / 21, goal == null ? null : goal / 21),
              child: Padding(
                padding: EdgeInsets.all(d * .09),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('ACTIVITY STRAIN',
                        style: LVA.title.copyWith(color: C.white)),
                    const SizedBox(height: S.x3),
                    Text(s == null ? '--' : s.toStringAsFixed(1),
                        style: LVA.hero.copyWith(color: C.white)),
                    const SizedBox(height: S.x2),
                    Text(under, style: LVA.sub.copyWith(color: LVA.soft)),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
      [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('HEART RATE', style: LVA.label.copyWith(color: LVA.soft)),
            const SizedBox(height: S.x1),
            Text(f.hr == null ? '--' : '${f.hr}',
                style: LVA.value.copyWith(color: C.white)),
            const SizedBox(height: S.x4),
            ZoneKnobBar(
                hr: f.hr, lowerBpm: f.zoneLowerBpm, maxHr: f.zoneMaxHr),
          ]),
        ),
        const SizedBox(height: S.x6),
        _LiveStats([
          (const _HeartMark(), 'AVG HR', [('${f.avgHr ?? '--'}', true)]),
          (const _HeartMark(up: true), 'MAX HR', [('${f.maxHr ?? '--'}', true)]),
          (_mark(ActIcons.flameIcon), 'CALORIES', [('${kcal ?? '--'}', true)]),
        ]),
        // No beat: which absence it is (band gone, or there and not reading).
        ..._notes([
          if (f.hr == null) LiveHeart(f),
          _routeIssueCard(c, f.routeIssue, f.onFixRoute),
        ]),
        const SizedBox(height: S.x3),
      ],
    );
  }

  Widget _heartPage(BuildContext c, P p, LiveFeed f, int e) {
    final kcal = _kcal(widget.a, f, widget.weightKg, e);
    final z = zoneOf(f.hr, f.zoneLowerBpm);
    // A session picked up after a relaunch has its minutes but no fine line
    // yet: the minutes stand in until there is one.
    final fine = f.hrTrace.whereType<double>().length;
    final line = fine >= 10 || f.hrCurve.length < 3 ? f.hrTrace : f.hrCurve;
    return _room(
      S.x16 * 5,
      (size) {
        final d = math.min(size.width * .51, size.height * .46);
        final cy = size.height * .39;
        return Stack(children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: CustomPaint(painter: _PulseField(line, d, cy)),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: cy - d / 2,
            height: d,
            child: Center(
              child: SizedBox.square(
                dimension: d * .9,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('HEART RATE',
                        style: LVA.sub.copyWith(color: C.white)),
                    const SizedBox(height: S.x2),
                    Text(f.hr == null ? '--' : '${f.hr}',
                        style: LVA.hero.copyWith(color: C.white)),
                    const SizedBox(height: S.x2),
                    Text(z == null ? 'No reading' : 'Zone $z',
                        style: LVA.zone.copyWith(
                            color: z == null || z == 0
                                ? LVA.soft
                                : ZoneKnobBar.colorOf(p, z))),
                  ]),
                ),
              ),
            ),
          ),
        ]);
      },
      [
        _LiveStats([
          (const _HeartMark(), 'AVG HR', [('${f.avgHr ?? '--'}', true)]),
          (
            _mark(ActIcons.weightlifting),
            'STRAIN',
            [(f.strain?.toStringAsFixed(1) ?? '--', true)]
          ),
          (_mark(ActIcons.flameIcon), 'CALORIES', [('${kcal ?? '--'}', true)]),
        ]),
        const SizedBox(height: S.x8),
      ],
    );
  }

  Widget _mapPage(BuildContext c, P p, LiveFeed f, int e) {
    final u = unitsOf(c);
    final km = f.distanceKm;
    final unit = u?.distanceUnit ?? 'km';
    final dist =
        km == null ? null : (u == null ? km : u.distanceValue(km * 1000));
    // Under 10 m the pace is GPS noise over a stopped clock.
    final pace = dist == null || dist < .01
        ? null
        : UnitsController.formatPace(e / dist)?.split(':');
    return Column(children: [
      Expanded(
        child: Stack(fit: StackFit.expand, children: [
          LiveMap(route: f.routeGeo),
          if (!f.gpsActive || f.routeGeo.isEmpty)
            Positioned(
              left: S.x4,
              right: S.x4,
              top: S.x4,
              child: _routeIssueCard(c, f.routeIssue, f.onFixRoute) ??
                  StatusCard(
                      f.routeGeo.isEmpty ? 'Waiting for GPS' : 'GPS paused',
                      'The route draws once the phone has a fix and you '
                          'start moving.',
                      icon: LucideIcons.mapPin),
            ),
        ]),
      ),
      const SizedBox(height: S.x3),
      _LiveStats([
        (
          const Icon(LucideIcons.arrowRight, size: I.md, color: LVA.soft),
          'DISTANCE',
          [
            (dist == null ? '--' : dist.toStringAsFixed(2), true),
            (unit, false),
          ]
        ),
        (
          _mark(ActIcons.running),
          'PACE',
          pace == null
              ? [('--', true), (' / $unit', false)]
              : [
                  (pace.first, true),
                  (':${pace.skip(1).join(':')} / $unit', false),
                ]
        ),
        (
          const Icon(LucideIcons.timer, size: I.lg, color: LVA.soft),
          'DURATION',
          [
            ('${e ~/ 3600}:${(e ~/ 60 % 60).toString().padLeft(2, '0')}', true),
          ]
        ),
      ]),
      const SizedBox(height: S.x4),
    ]);
  }

  Widget _mark(IconData i) => Icon(i, size: I.xl, color: LVA.icon);
}

/// Takes whatever room it is given and asks for none, so a page can size its
/// picture to what the figures leave (a LayoutBuilder cannot be asked).
class _Slack extends SingleChildRenderObjectWidget {
  const _Slack({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext c) => _RenderSlack();
}

class _RenderSlack extends RenderProxyBox {
  @override
  double computeMinIntrinsicHeight(double width) => 0;
  @override
  double computeMaxIntrinsicHeight(double width) => 0;
  @override
  double computeMinIntrinsicWidth(double height) => 0;
  @override
  double computeMaxIntrinsicWidth(double height) => 0;
}

/// The word under a live strain, on the scale the target dial uses.
String _strainWord(double s) => s > 18
    ? 'ALL-OUT'
    : s > 14
        ? 'STRENUOUS'
        : s > 10
            ? 'MODERATE'
            : 'LIGHT';

/// Three figures side by side, a hairline between: a dim icon, the label,
/// then the number (its large and small runs).
class _LiveStats extends StatelessWidget {
  final List<(Widget, String, List<(String, bool)>)> items;
  const _LiveStats(this.items);

  @override
  Widget build(BuildContext c) => IntrinsicHeight(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: LVA.statH),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 1, child: ColoredBox(color: LVA.rule)),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                      left: i == 0 ? S.x8 - S.x1 : S.x4 + S.x1, right: S.x1),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        height: LVA.statIcon,
                        child: Align(
                            alignment: Alignment.bottomLeft,
                            widthFactor: 1,
                            child: items[i].$1),
                      ),
                      const SizedBox(height: S.x1),
                      Text(items[i].$2,
                          maxLines: 1,
                          style: LVA.label.copyWith(color: LVA.soft)),
                      const SizedBox(height: S.x1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text.rich(TextSpan(children: [
                          for (final (t, big) in items[i].$3)
                            TextSpan(
                                text: t,
                                style: (big ? LVA.value : LVA.unit)
                                    .copyWith(color: C.white)),
                        ])),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// The strain ring: a dark track and, from the top, a square-ended arc
/// deepening from navy into blue, with a tick at the goal.
class _StrainRing extends CustomPainter {
  final double v;
  final double? goal;
  const _StrainRing(this.v, this.goal);

  @override
  void paint(Canvas cv, Size s) {
    final stroke = s.width * .063;
    final r = Rect.fromLTWH(0, 0, s.width, s.height).deflate(stroke / 2);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    cv.drawOval(r, pen..color = LVA.track);
    final sweep = v.clamp(0.0, 1.0) * 2 * math.pi;
    if (sweep > 0) {
      // Turned so the gradient's seam sits under the arc's square start.
      cv.save();
      cv.translate(s.width / 2, s.height / 2);
      cv.rotate(-math.pi / 2);
      cv.translate(-s.width / 2, -s.height / 2);
      cv.drawArc(
          r,
          0,
          sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..shader = SweepGradient(
                    endAngle: sweep, colors: const [LVA.arcA, LVA.arcB])
                .createShader(r));
      cv.restore();
    }
    if (goal case final g?) {
      cv.drawArc(r, -math.pi / 2 + g.clamp(0.0, 1.0) * 2 * math.pi - .012, .024,
          false, pen..color = C.white);
    }
  }

  @override
  bool shouldRepaint(_StrainRing o) => o.v != v || o.goal != goal;
}

/// Behind the heart rate: a wide halo, the black disc, and over them the
/// last minutes' line across the whole width, filled to the foot.
class _PulseField extends CustomPainter {
  final List<double?> hr;
  final double d, cy;
  const _PulseField(this.hr, this.d, this.cy);

  @override
  void paint(Canvas cv, Size s) {
    final c = Offset(s.width / 2, cy);
    final dot = Paint();
    cv.drawCircle(c, d * .86, dot..color = LVA.halo);
    cv.drawCircle(c, d * .535, dot..color = LVA.track);
    cv.drawCircle(c, d / 2, dot..color = LVA.black);

    final got = hr.whereType<double>();
    if (got.length < 2) return;
    final lo = got.reduce(math.min), hi = got.reduce(math.max);
    // At least 40 beats from foot to top, so a steady heart is a calm line.
    final span = math.max(40.0, hi - lo), mid = (lo + hi) / 2;
    final top = s.height * .47, foot = s.height * .72;
    Offset at(int i) => Offset(
        hr.length < 2 ? 0 : i / (hr.length - 1) * s.width,
        foot - ((hr[i]! - mid) / span + .5) * (foot - top));
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          C.dialStrain.withValues(alpha: .16),
          C.dialStrain.withValues(alpha: .22),
          C.dialStrain.withValues(alpha: 0),
        ],
        stops: const [0, .4, 1],
      ).createShader(Rect.fromLTRB(0, top, s.width, s.height));
    final pen = Paint()
      ..color = C.dialStrain
      ..style = PaintingStyle.stroke
      ..strokeWidth = LVA.line
      ..strokeJoin = StrokeJoin.round;
    // One stretch per run of readings; a dropout of a few seconds is bridged,
    // a longer one leaves its gap.
    var run = <Offset>[];
    var last = -1;
    void flush() {
      if (run.length > 1) {
        final line = Path()..addPolygon(run, false);
        cv.drawPath(
            Path.from(line)
              ..lineTo(run.last.dx, s.height)
              ..lineTo(run.first.dx, s.height)
              ..close(),
            fill);
        cv.drawPath(line, pen);
      }
      run = [];
    }

    for (var i = 0; i < hr.length; i++) {
      if (hr[i] == null) continue;
      if (last >= 0 && i - last > 5) flush();
      run.add(at(i));
      last = i;
    }
    flush();
  }

  @override
  bool shouldRepaint(_PulseField o) => true;
}

/// A filled heart, with an arrow [up] beside it for the peak.
class _HeartMark extends StatelessWidget {
  final bool up;
  const _HeartMark({this.up = false});

  @override
  Widget build(BuildContext c) => Row(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(size: const Size.square(I.lg), painter: HeartPainter(LVA.icon)),
        if (up) const Icon(LucideIcons.arrowUp, size: I.md, color: LVA.icon),
      ]);
}

/// The header's flag: a pole and a filled, waving cloth.
class _FlagPainter extends CustomPainter {
  final Color color;
  const _FlagPainter(this.color);

  @override
  void paint(Canvas cv, Size s) {
    cv.scale(s.width / 24, s.height / 24);
    final ink = Paint()..color = color;
    cv.drawPath(
        Path()
          ..moveTo(2.4, 2.6)
          ..lineTo(4.4, 2.2)
          ..lineTo(7.6, 21.6)
          ..lineTo(5.6, 22)
          ..close(),
        ink);
    cv.drawPath(
        Path()
          ..moveTo(5.4, 3.4)
          ..cubicTo(10, .8, 13.4, 5.6, 21.6, 3)
          ..lineTo(22.8, 13.6)
          ..cubicTo(15.4, 16, 12, 11.4, 7.1, 13.8)
          ..close(),
        ink);
  }

  @override
  bool shouldRepaint(_FlagPainter o) => o.color != color;
}

/// A filled play triangle.
class _PlayPainter extends CustomPainter {
  final Color color;
  const _PlayPainter(this.color);

  @override
  void paint(Canvas cv, Size s) => cv.drawPath(
      Path()
        ..moveTo(s.width * .08, 0)
        ..lineTo(s.width, s.height / 2)
        ..lineTo(s.width * .08, s.height)
        ..close(),
      Paint()..color = color);

  @override
  bool shouldRepaint(_PlayPainter o) => o.color != color;
}

/// The live screen's question: a white card near the top over a near-black
/// scrim, Cancel and [action] side by side. True only for [action].
Future<bool> _askLive(BuildContext context,
    {required String title,
    required String body,
    required String action}) async {
  final ok = await showCardDialog<bool>(
    context,
    builder: (d) {
      Widget button(String label, Color ink, bool answer) => Expanded(
            child: Pressable(
              semanticLabel: label,
              onTap: () => Navigator.of(d).pop(answer),
              child: Container(
                height: LVA.buttonH,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    borderRadius: R.rPill,
                    border: Border.all(color: ink, width: S.half)),
                child: Text(label.toUpperCase(),
                    maxLines: 1, style: LVA.cardButton.copyWith(color: ink)),
              ),
            ),
          );
      return Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: Align(
            alignment: const Alignment(0, -.55),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: S.x5),
              child: Container(
                constraints: const BoxConstraints(maxWidth: LVA.cardW),
                padding: const EdgeInsets.fromLTRB(S.x8 - S.x1, S.x6, S.x8 - S.x1, S.x6),
                decoration: const BoxDecoration(
                    color: LVA.card,
                    borderRadius: BorderRadius.all(Radius.circular(LVA.cardR))),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Semantics(
                    header: true,
                    child: Text(title.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: LVA.cardTitle.copyWith(color: LVA.cardInk)),
                  ),
                  const SizedBox(height: S.x3),
                  Text(body,
                      textAlign: TextAlign.center,
                      style: LVA.cardBody.copyWith(color: LVA.cardSoft)),
                  const SizedBox(height: S.x4),
                  Row(children: [
                    button('Cancel', LVA.cardSoft, false),
                    const SizedBox(width: S.x2),
                    button(action, LVA.cardInk, true),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      );
    },
  );
  return ok ?? false;
}

/// The zone (0–5) a heart rate falls in against the five lower edges of
/// zones 1–5; null without a reading or the edges.
int? zoneOf(int? hr, List<num>? lower) {
  if (hr == null || lower == null || lower.length != 5) return null;
  var z = 0;
  for (var i = 0; i < 5; i++) {
    if (hr >= lower[i]) z = i + 1;
  }
  return z;
}

/// Zones 0–5 as one thin segmented bar, a white dot where the heart rate is
/// now, and each zone's name under it: the live one lit, the rest dimmed.
class ZoneKnobBar extends StatelessWidget {
  final int? hr;
  final List<num>? lowerBpm;
  final num? maxHr;
  const ZoneKnobBar({super.key, this.hr, this.lowerBpm, this.maxHr});

  static Color colorOf(P p, int z) =>
      z == 0 ? p.track : ZoneRows.pigment[z - 1];

  /// 0…1 across the six segments, inside the zone by where the beat sits.
  static double? spot(int? hr, List<num>? lower, num? maxHr) {
    final z = zoneOf(hr, lower);
    if (z == null) return null;
    final lo = z == 0 ? lower![0] * .7 : lower![z - 1];
    final hi = z == 5 ? (maxHr ?? lower[4] * 1.1) : lower[z];
    final inside = hi <= lo ? .5 : ((hr! - lo) / (hi - lo)).clamp(0.0, 1.0);
    return (z + inside) / 6;
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final at = spot(hr, lowerBpm, maxHr);
    final now = at == null ? null : (at * 6).floor().clamp(0, 5);
    return Column(children: [
        SizedBox(
          height: LVA.knob,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: 0,
              right: 0,
              top: (LVA.knob - LVA.barH) / 2,
              height: LVA.barH,
              child: Row(children: [
                for (var z = 0; z < 6; z++) ...[
                  if (z > 0) const SizedBox(width: S.hair),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: p.on(colorOf(p, z)).withValues(
                            alpha: now == z ? 1 : (z == 0 ? .7 : .25)),
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(z == 0 ? LVA.barH / 2 : 0),
                          right: Radius.circular(z == 5 ? LVA.barH / 2 : 0),
                        ),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
            if (at != null)
              Align(
                alignment: Alignment(at * 2 - 1, 0),
                child: Container(
                  width: LVA.knob,
                  height: LVA.knob,
                  decoration: const BoxDecoration(
                      color: C.white, shape: BoxShape.circle),
                ),
              ),
          ]),
        ),
        const SizedBox(height: S.x1),
        Row(children: [
          for (var z = 0; z < 6; z++)
            Expanded(
              child: Text('Zone $z',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: LVA.zoneTick.copyWith(
                      color: now == z
                          ? (z == 0 ? C.white : colorOf(p, z))
                          : Color.lerp(LVA.icon, colorOf(p, z), z == 0 ? 0 : .35))),
            ),
        ]),
    ]);
  }
}

// ══════════════ SWIMMING — laps are counted, not measured ══════════════

class LiveSwim extends StatefulWidget {
  final Activity a;
  final LiveFeedSource? feed;
  final double? weightKg;
  final bool private;
  final SessionFinish? onFinish;
  const LiveSwim(this.a,
      {super.key,
      this.feed,
      this.weightKg,
      this.private = false,
      this.onFinish});

  @override
  State<LiveSwim> createState() => _LiveSwimState();
}

class _LiveSwimState extends State<LiveSwim> {
  int poolLen = 25;
  int stroke = 0;
  final lapAt = <int>[]; // elapsed seconds at each lap
  static const strokes = ['Free', 'Back', 'Breast', 'Fly'];
  static const pools = [20, 25, 33, 50];

  /// One lap per tap. A separate counter beside the timestamps is how this
  /// screen and the summary came to report different distances for the same
  /// swim.
  int get laps => lapAt.length;

  /// Seconds per lap, from the taps. The FIRST lap is measured from the start
  /// of the session; taking only the gaps between taps produced one time
  /// fewer than there were laps, and the summary — which counts these — then
  /// reported every swim one lap and one pool length short.
  ///
  /// Real units: the relative bar heights are derived from these on the way to
  /// the painter, not stored instead of them.
  List<int> get lapSecs => [
        for (var i = 0; i < lapAt.length; i++)
          lapAt[i] - (i == 0 ? 0 : lapAt[i - 1]),
      ];

  @override
  void initState() {
    super.initState();
    // Laps are counted by hand — nothing can recount them. Restore whatever
    // was tapped before this screen was rebuilt.
    final d = LiveDraft.current;
    if (d == null) return;
    for (final e in (d.data['lap_at'] as List? ?? const [])) {
      if (e is num) lapAt.add(e.toInt());
    }
    poolLen = (d.data['pool'] as num?)?.toInt() ?? poolLen;
    stroke = (d.data['stroke'] as num?)?.toInt() ?? stroke;
  }

  void _persist() {
    final d = LiveDraft.current;
    if (d == null) return;
    d.put('lap_at', List<int>.of(lapAt));
    d.put('pool', poolLen);
    d.put('stroke', stroke);
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return LiveShell(
      widget.a,
      subtitle: l?.activityLivePoolSubtitle(
              poolLen, _strokeLabel(c, strokes[stroke]).toUpperCase()) ??
          '${poolLen}M POOL · ${strokes[stroke].toUpperCase()}',
      private: widget.private,
      weightKg: widget.weightKg,
      onFinish: widget.onFinish,
      result: (elapsed) => _baseResult(widget.a,
          widget.feed?.call() ?? LiveFeed.none, widget.weightKg, elapsed,
          widget.private,
          lapSecs: lapSecs,
          poolLengthM: poolLen,
          stroke: strokes[stroke]),
      body: (ctx, elapsed) {
        final p = P.of(ctx);
        final l = AppLocalizations.of(ctx);
        final f = widget.feed?.call() ?? LiveFeed.none;
        return Column(children: [
          const SizedBox(height: S.x5),
          bigNum(p, '${laps * poolLen}', 'm'),
          const SizedBox(height: S.x2),
          Text(
              l?.activityLiveLapsCount(laps, _strokeLabel(ctx, strokes[stroke])) ??
                  '$laps ${laps == 1 ? 'lap' : 'laps'} · ${strokes[stroke]}',
              style: F.body.copyWith(color: p.ink3)),
          const SizedBox(height: S.x6),
          statRow(p, [
            (clock(elapsed), l?.activityLiveTimeUnit ?? 'time'),
            if (laps > 0)
              (clock(elapsed ~/ laps), l?.activityLivePerLapUnit ?? 'per lap'),
            ..._commonStats(ctx, widget.a, f, widget.weightKg, elapsed),
          ].take(3).toList()),
          const SizedBox(height: S.x8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            counterButton(p, LucideIcons.minus, p.ink,
                l?.activityLiveOneLapFewer ?? 'One lap fewer', () {
              if (lapAt.isEmpty) return;
              setState(() => lapAt.removeLast());
              _persist();
            }),
            const SizedBox(width: S.x6),
            Pressable(
              semanticLabel: l?.activityLiveAddALap ?? 'Add a lap',
              onTap: () {
                HapticFeedback.mediumImpact();
                setState(() => lapAt.add(elapsed));
                _persist();
              },
              child: Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                    color: p.fill(C.dialStrain), shape: BoxShape.circle),
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(LucideIcons.plus, size: I.xl, color: p.inkOn(p.fill(C.dialStrain))),
                      Text(l?.activityLiveLapButtonLabel ?? 'LAP',
                          style: F.over.copyWith(color: p.inkOn(p.fill(C.dialStrain)))),
                    ]),
              ),
            ),
            const SizedBox(width: S.x6),
            counterButton(p, LucideIcons.repeat2, p.ink,
                l?.activityLiveChangeStroke ?? 'Change stroke', () {
              setState(() => stroke = (stroke + 1) % strokes.length);
              _persist();
            }),
          ]),
          const SizedBox(height: S.x6),
          Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final len in pools) ...[
                  Pressable(
                    semanticLabel:
                        l?.activityLiveMetrePoolLabel(len) ?? '$len metre pool',
                    onTap: () {
                      setState(() => poolLen = len);
                      _persist();
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: S.x1),
                      padding: const EdgeInsets.symmetric(
                          horizontal: S.x3, vertical: S.x2),
                      decoration: BoxDecoration(
                          color:
                              poolLen == len ? p.wash(C.dialStrain) : p.card2,
                          borderRadius: R.rSm),
                      child: Text(
                        '$len ${uiText(context, 'm')}',
                          style: F.cap.copyWith(
                              color: poolLen == len
                                  ? p.on(C.dialStrain)
                                  : p.ink2)),
                    ),
                  ),
                ],
              ]),
          const SizedBox(height: S.x5),
          Builder(builder: (_) {
            final secs = lapSecs;
            if (secs.isEmpty) return const SizedBox.shrink();
            final fastest = secs.reduce((x, y) => x < y ? x : y);
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(
                header: true,
                child: Text(l?.activityLiveLapsChartTitle ?? 'Laps',
                    style: F.cap.copyWith(
                        color: p.ink, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: S.x3),
              LapRows(secs, C.dialStrain),
              const SizedBox(height: S.x3),
              Text(
                  l?.activityLiveLapsFootnote(clock(fastest)) ??
                      'Fastest ${clock(fastest)} · bar length is speed '
                          'against it.',
                  style: F.cap.copyWith(color: p.ink3)),
            ]);
          }),
          const SizedBox(height: S.x5),
          LiveHeart(f),
        ]);
      },
    );
  }
}

// ══════════════ FLOW — poses are stepped, breath is paced ══════════════

class LiveFlow extends StatefulWidget {
  final Activity a;
  final LiveFeedSource? feed;
  final double? weightKg;
  final bool private;
  final SessionFinish? onFinish;
  const LiveFlow(this.a,
      {super.key,
      this.feed,
      this.weightKg,
      this.private = false,
      this.onFinish});

  @override
  State<LiveFlow> createState() => _LiveFlowState();
}

class _LiveFlowState extends State<LiveFlow>
    with SingleTickerProviderStateMixin {
  static const poses = [
    'Mountain', 'Forward fold', 'Plank', 'Warrior II', 'Triangle',
    'Chair', 'Pigeon', 'Bridge', 'Child\'s pose', 'Savasana',
  ];

  int pose = 0;

  /// The furthest pose this session actually reached.
  ///
  /// The record used to be `poses.sublist(0, pose + 1)` off the LIVE index,
  /// so stepping back to hold Bridge again deleted the two poses after it from
  /// a session in which they were done — and going back to Mountain at the end
  /// recorded '1 poses'.
  int reached = 0;
  int hold = 30;
  Timer? _hold;

  /// The breath ring's phase. Owned here, not by the painter, and it only
  /// runs while the platform allows animation — the ring is a pacer, so with
  /// motion off it simply rests open instead of looping invisibly.
  late final AnimationController breath =
      AnimationController(vsync: this, duration: Motion.breath)
        ..addStatusListener((s) {
          if (!mounted) return;
          if (s == AnimationStatus.completed) breath.reverse();
          if (s == AnimationStatus.dismissed) breath.forward();
        });

  @override
  void initState() {
    super.initState();
    pose = (LiveDraft.current?.data['pose'] as num?)?.toInt() ?? 0;
    reached = (LiveDraft.current?.data['pose_max'] as num?)?.toInt() ?? pose;
    // No `setState`: this body follows the shell's clock, which already
    // rebuilds it once a second, so the wrapper only bought a second rebuild
    // of the same subtree at the same rate.
    //
    // WHICH IS WHY THE PAUSE CHECK IS HERE. A paused session stops advancing
    // `elapsedSec`, so the shell stops repainting — and a hold that kept
    // counting behind a frozen screen would sit there wrong and then jump on
    // resume. It is a pacer for a pose being held; a paused session is not
    // holding anything.
    _hold = Timer.periodic(Motion.tick, (_) {
      if (!mounted || LiveDraft.current?.pausedAt != null) return;
      hold = hold > 0 ? hold - 1 : 30;
    });
  }

  /// Where in the sequence the session is. The hold countdown is not saved —
  /// it is a pacer, and restarting it on resume is honest.
  void _go(int to) {
    setState(() {
      pose = to.clamp(0, poses.length - 1);
      if (pose > reached) reached = pose;
      hold = 30;
    });
    LiveDraft.current?.put('pose', pose);
    LiveDraft.current?.put('pose_max', reached);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Both directions. The gate used to guard only the START, so turning
    // reduced motion on mid-session left the ring looping anyway — and there is
    // no way to turn it back off from inside a yoga flow.
    final on = Motion.enabled(context);
    if (on && !breath.isAnimating) {
      breath.forward();
    } else if (!on && breath.isAnimating) {
      breath.stop();
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return LiveShell(
      widget.a,
      subtitle: l?.activityLivePoseOf(pose + 1, poses.length) ??
          'POSE ${pose + 1} OF ${poses.length}',
      private: widget.private,
      weightKg: widget.weightKg,
      onFinish: widget.onFinish,
      result: (elapsed) => _baseResult(widget.a,
          widget.feed?.call() ?? LiveFeed.none, widget.weightKg, elapsed,
          widget.private,
          poses: poses.sublist(0, reached + 1)),
      body: (ctx, elapsed) {
        final p = P.of(ctx);
        final l = AppLocalizations.of(ctx);
        final f = widget.feed?.call() ?? LiveFeed.none;
        return Column(children: [
          const SizedBox(height: S.x4),
          bigNum(p, clock(elapsed), ''),
          const SizedBox(height: S.x6),
          Container(
            height: 210,
            decoration: BoxDecoration(
                borderRadius: R.rXl, color: p.wash(C.stressLow)),
            child: Stack(alignment: Alignment.center, children: [
              AnimatedBuilder(
                animation: breath,
                // Through `animate`, or reduced motion draws the pacer
                // PERMANENTLY COLLAPSED: `forward()` never runs, the value
                // stays 0, and `BreathRing` bottoms out at 55% of its radius.
                // Reduced motion made the ring wrong, not still.
                builder: (_, _) => CustomPaint(
                    size: const Size(170, 170),
                    painter: BreathRing(
                        animate(ctx, Curves.easeInOut.transform(breath.value)),
                        p.on(C.stressLow))),
              ),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.personStanding,
                    size: I.hero, color: p.on(C.stressLow)),
                const SizedBox(height: S.x2),
                Text(_poseLabel(ctx, poses[pose]),
                    style: F.t2.copyWith(color: p.ink)),
                const SizedBox(height: S.x1),
                Text(l?.activityLiveHoldTime(clock(hold)) ??
                    'Hold · ${clock(hold)}',
                    style: F.cap.copyWith(color: p.on(C.stressLow))),
              ]),
            ]),
          ),
          const SizedBox(height: S.x4),
          Row(children: [
            Expanded(
              child: BigButton(l?.activityLivePreviousLabel ?? 'Previous',
                  icon: LucideIcons.chevronLeft,
                  color: C.stressLow,
                  soft: true,
                  onTap: () => _go(pose - 1)),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: BigButton(l?.activityLiveNextPose ?? 'Next pose',
                  icon: LucideIcons.chevronRight,
                  color: C.stressLow,
                  onTap: () => _go(pose + 1)),
            ),
          ]),
          const SizedBox(height: S.x5),
          Row(
            children: List.generate(
                poses.length,
                (i) => Expanded(
                      child: Container(
                        margin: EdgeInsets.only(
                            right: i == poses.length - 1 ? 0 : 3),
                        height: 5,
                        decoration: BoxDecoration(
                            color: i <= pose ? p.on(C.stressLow) : p.track,
                            borderRadius: R.rPill),
                      ),
                    )),
          ),
          const SizedBox(height: S.x6),
          LiveHeart(f),
        ]);
      },
    );
  }
}

// ══════════════ MATCH — the score is the parameter ══════════════

class LiveMatch extends StatefulWidget {
  final Activity a;
  final LiveFeedSource? feed;
  final double? weightKg;
  final bool private;
  final SessionFinish? onFinish;
  const LiveMatch(this.a,
      {super.key,
      this.feed,
      this.weightKg,
      this.private = false,
      this.onFinish});

  @override
  State<LiveMatch> createState() => _LiveMatchState();
}

class _LiveMatchState extends State<LiveMatch> {
  int me = 0, them = 0;
  final sets = <(int, int)>[];

  @override
  void initState() {
    super.initState();
    // The score is typed, so it restores with the session. Stored flat —
    // [me, them, me, them, …] — because JSON has no tuples.
    final d = LiveDraft.current;
    if (d == null) return;
    final v = [
      for (final e in (d.data['score'] as List? ?? const []))
        if (e is num) e.toInt(),
    ];
    for (var i = 0; i + 1 < v.length; i += 2) {
      sets.add((v[i], v[i + 1]));
    }
    me = (d.data['me'] as num?)?.toInt() ?? 0;
    them = (d.data['them'] as num?)?.toInt() ?? 0;
  }

  /// Change the score and bank it in the same breath.
  void _score(VoidCallback change) {
    setState(change);
    _persist();
  }

  /// Every point and every closed set, the moment it is entered.
  void _persist() {
    final d = LiveDraft.current;
    if (d == null) return;
    d.put('score', [for (final s in sets) ...[s.$1, s.$2]]);
    d.put('me', me);
    d.put('them', them);
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return LiveShell(
      widget.a,
      subtitle: l?.activityLiveMatchSetSubtitle(sets.length + 1) ??
          'SET ${sets.length + 1}',
      private: widget.private,
      weightKg: widget.weightKg,
      onFinish: widget.onFinish,
      result: (elapsed) => _baseResult(widget.a,
          widget.feed?.call() ?? LiveFeed.none, widget.weightKg, elapsed,
          widget.private,
          gameScore: [...sets, if (me > 0 || them > 0) (me, them)]),
      body: (ctx, elapsed) {
        final p = P.of(ctx);
        final l = AppLocalizations.of(ctx);
        final f = widget.feed?.call() ?? LiveFeed.none;
        return Column(children: [
          const SizedBox(height: S.x4),
          bigNum(p, clock(elapsed), ''),
          const SizedBox(height: S.x6),
          Row(children: [
            Expanded(
                child: _side(ctx, p, l?.activityLiveYouLabel ?? 'YOU', me,
                    p.on(widget.a.color),
                    () => _score(() => me++),
                    () => _score(() => me = (me - 1).clamp(0, 99)))),
            Container(width: 1, height: 120, color: p.line),
            Expanded(
                child: _side(ctx, p, l?.activityLiveOpponentLabel ?? 'OPPONENT',
                    them, p.ink2,
                    () => _score(() => them++),
                    () => _score(() => them = (them - 1).clamp(0, 99)))),
          ]),
          const SizedBox(height: S.x5),
          BigButton(l?.activityLiveEndSet ?? 'End set',
              color: widget.a.color,
              soft: true,
              onTap: () => _score(() {
                    sets.add((me, them));
                    me = 0;
                    them = 0;
                  })),
          const SizedBox(height: S.x5),
          if (sets.isNotEmpty) ...[
            Align(
                alignment: Alignment.centerLeft,
                child: Text(l?.activityLiveSetsListHeader ?? 'SETS',
                    style: F.over.copyWith(color: p.ink3))),
            const SizedBox(height: S.x3),
            Surface(
              pad: const EdgeInsets.symmetric(horizontal: S.x4),
              child: Column(children: [
                for (var i = 0; i < sets.length; i++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: S.x3),
                    child: Row(children: [
                      Expanded(
                          child: Text(
                              l?.activityLiveSetNumber(i + 1) ?? 'Set ${i + 1}',
                              style: F.body.copyWith(color: p.ink3))),
                      Text('${sets[i].$1} — ${sets[i].$2}',
                          style: F.n17.copyWith(
                              color: sets[i].$1 > sets[i].$2
                                  ? p.on(widget.a.color)
                                  : p.ink3)),
                    ]),
                  ),
                  if (i < sets.length - 1) Divider(color: p.line, height: 1),
                ],
              ]),
            ),
            const SizedBox(height: S.x5),
          ],
          LiveHeart(f),
        ]);
      },
    );
  }

  Widget _side(BuildContext c, P p, String label, int v, Color col,
      VoidCallback up, VoidCallback down) {
    final l = AppLocalizations.of(c);
    return Column(children: [
        Text(label, style: F.over.copyWith(color: p.ink3)),
        const SizedBox(height: S.x3),
        Pressable(
          semanticLabel: l?.activityLivePointLabel(label) ?? '$label point',
          onTap: () {
            HapticFeedback.mediumImpact();
            up();
          },
          child: Text('$v', style: F.n48.copyWith(color: col)),
        ),
        const SizedBox(height: S.x3),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          counterButton(p, LucideIcons.minus, p.ink2,
              l?.activityLiveDecrease(label) ?? '$label down', down,
              size: 40),
          const SizedBox(width: S.x3),
          counterButton(p, LucideIcons.plus, col,
              l?.activityLiveIncrease(label) ?? '$label up', up, size: 40),
        ]),
      ]);
  }
}

// ══════════════ INTERVAL — the rounds run themselves ══════════════

class LiveInterval extends StatefulWidget {
  final Activity a;
  final LiveFeedSource? feed;
  final double? weightKg;
  final bool private;
  final SessionFinish? onFinish;

  /// Chosen on the setup screen (defaults match the old hardcoded values —
  /// nothing to migrate for a draft that predates this).
  final int workSec;
  final int restSec;
  final int rounds;
  const LiveInterval(this.a,
      {super.key,
      this.feed,
      this.weightKg,
      this.private = false,
      this.onFinish,
      this.workSec = 45,
      this.restSec = 30,
      this.rounds = 8});

  @override
  State<LiveInterval> createState() => _LiveIntervalState();
}

class _LiveIntervalState extends State<LiveInterval> {
  // ponytail: the round position is not written to the draft — minimising a
  // HIIT session restarts it at round 1. Nothing here is typed, so nothing is
  // LOST; it is a timer, and a timer that keeps running while the screen is
  // gone needs the countdown to live on the draft's clock. Do that if anyone
  // actually minimises intervals.
  /// [widget.rounds] is how many pips the row starts with, NOT a plan the
  /// session runs to: nothing stops this timer at that round, so a session
  /// that keeps going simply grows the row.
  int round = 1;
  late int left;
  bool work = true;
  final done = <IntervalRound>[];
  Timer? _t;

  /// Heart-rate samples taken during the CURRENT round, so each finished
  /// round carries a real mean rather than the reading that happened to be on
  /// screen when it ended.
  final _roundHr = <int>[];

  @override
  void initState() {
    super.initState();
    left = widget.workSec;
    _t = Timer.periodic(Motion.tick, (_) {
      if (!mounted) return;
      // PAUSE STOPS THE INTERVAL ENGINE. Without this the countdown kept
      // running while the session was paused: it buzzed and announced
      // "Work"/"Rest" at a phone in your pocket, advanced the round pips, and
      // BANKED IntervalRounds you never performed — so a five-minute pause
      // wrote four rounds of 45 s work into the summary while the elapsed
      // clock, which does subtract pauses, said the session was shorter than
      // the rounds it listed.
      //
      // The heart-rate sample is skipped too: readings taken while you stand
      // still would drag the round's mean down toward resting.
      if (LiveDraft.current?.pausedAt != null) return;
      final hr = widget.feed?.call().hr;
      if (hr != null && hr > 0) _roundHr.add(hr);
      setState(() {
        if (left > 0) {
          left--;
          return;
        }
        HapticFeedback.mediumImpact();
        final l = AppLocalizations.of(context);
        say(
            context,
            work
                ? (l?.activityLiveRestWord ?? 'Rest')
                : (l?.activityLiveWorkWord ?? 'Work'));
        if (work) {
          work = false;
          left = widget.restSec;
        } else {
          done.add(IntervalRound(widget.workSec, widget.restSec,
              avgHr: _roundHr.isEmpty
                  ? null
                  : (_roundHr.reduce((x, y) => x + y) / _roundHr.length)
                      .round()));
          _roundHr.clear();
          work = true;
          left = widget.workSec;
          // UNCAPPED. `done` is unconditional and the timer never stops at the
          // configured round count, so `if (round < widget.rounds) round++`
          // froze the live counter while the summary counted more — two
          // screens, one session, two round counts. [widget.rounds] is the
          // pip row's floor now, not a limit the session has.
          round++;
        }
      });
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return LiveShell(
      widget.a,
      subtitle: l?.activityLiveIntervalSubtitle(widget.workSec, widget.restSec) ??
          '${widget.workSec} S WORK · ${widget.restSec} S REST',
      private: widget.private,
      weightKg: widget.weightKg,
      onFinish: widget.onFinish,
      result: (elapsed) => _baseResult(widget.a,
          widget.feed?.call() ?? LiveFeed.none, widget.weightKg, elapsed,
          widget.private,
          rounds: done),
      body: (ctx, elapsed) {
        final p = P.of(ctx);
        final l = AppLocalizations.of(ctx);
        final f = widget.feed?.call() ?? LiveFeed.none;
        final col = work ? C.dialStrain : C.stressLow;
        // At least [widget.rounds] the row is drawn for, and more once the
        // session has done more. '/ 8' was a denominator nothing enforced.
        final pips = round > widget.rounds ? round : widget.rounds;
        return Column(children: [
          const SizedBox(height: S.x5),
          Text(l?.activityLiveRoundLabel(round) ?? 'ROUND $round',
              style: F.over.copyWith(color: p.ink3)),
          const SizedBox(height: S.x4),
          Text(clock(left), style: F.n48.copyWith(color: p.on(col))),
          const SizedBox(height: S.x2),
          Text(
              (work
                      ? (l?.activityLiveWorkWord ?? 'Work')
                      : (l?.activityLiveRestWord ?? 'Rest'))
                  .toUpperCase(),
              style: F.t2.copyWith(color: p.on(col), letterSpacing: 3)),
          const SizedBox(height: S.x5),
          ClipRRect(
            borderRadius: R.rPill,
            child: LinearProgressIndicator(
                value: left / (work ? widget.workSec : widget.restSec),
                minHeight: 10,
                backgroundColor: p.track,
                valueColor: AlwaysStoppedAnimation(p.on(col))),
          ),
          const SizedBox(height: S.x6),
          Surface(
            child: Row(children: [
              Text(l?.activityLiveNextLabel ?? 'NEXT',
                  style: F.over.copyWith(color: p.ink3)),
              const Spacer(),
              Text(
                  work
                      ? (l?.activityLiveNextRest(clock(widget.restSec)) ??
                          'Rest · ${clock(widget.restSec)}')
                      : (l?.activityLiveNextWork(clock(widget.workSec)) ??
                          'Work · ${clock(widget.workSec)}'),
                  style: F.body
                      .copyWith(color: p.ink, fontWeight: FontWeight.w600)),
            ]),
          ),
          const SizedBox(height: S.x5),
          Row(
            children: List.generate(
                pips,
                (i) => Expanded(
                      child: Container(
                        margin:
                            EdgeInsets.only(right: i == pips - 1 ? 0 : S.x1),
                        height: 6,
                        decoration: BoxDecoration(
                            color: i < round ? p.on(C.dialStrain) : p.track,
                            borderRadius: R.rPill),
                      ),
                    )),
          ),
          const SizedBox(height: S.x6),
          statRow(p, _commonStats(ctx, widget.a, f, widget.weightKg, elapsed)),
          const SizedBox(height: S.x6),
          LiveHeart(f),
        ]);
      },
    );
  }
}
