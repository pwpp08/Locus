// tap_router.dart — PURE mapping from a notification's deep-link route string
// to what the app should do with it: which shell tab to land on, and (new)
// which sub-screen to push on top. AppState feeds taps through here; the shell
// consumes both requests. Unknown routes fall back to Today (never crash on a
// stale payload from an old build).

/// Sub-screen deep links (notification payloads). The 5 tab routes
/// (/today /sleep /heart /body /workouts) stay as they were.
const String kRouteAiMorning = '/ai/morning';
const String kRouteAiEvening = '/ai/evening';
const String kRouteJournalCompose = '/journal/compose';
const String kRouteBreathing = '/breathing';

/// The hydration reminder. It lands on the one-tap water log rather than the
/// Nutrition tab: the notification asks you to log a glass, and a destination
/// that still needs a scroll to find the control is a different promise.
const String kRouteWater = '/water';

/// "Did you work out?" auto-detect notification. Lands on the Workouts tab and
/// pushes a focused review of the detected activity (log or adjust) — the plain
/// `/workouts` route only selected the tab, leaving the suggestion buried in the
/// history list (issue #113).
///
/// Carries the bout it is about as `?id=<workout_suggestions.id>` — see
/// [workoutSuggestionRoute]. The bare path still resolves (older payloads, and
/// anything that just wants the review screen).
const String kRouteDetectedActivities = '/activities/review';
String activitySuggestionRoute(String id, String kind) => Uri(
  path: kRouteDetectedActivities, queryParameters: {'id': id, 'kind': kind}).toString();

const String kRouteWorkoutSuggestion = '/workouts/suggestion';

/// "Workout in progress?": a bout the band sees that has not ended yet. Opens
/// the offer to track it live. Carries the bout as `?id=`; `track=1` is the
/// notification's own Track it button, which starts the session on arrival.
/// Its own path, for the same reason as [kRouteWorkoutSuggestion]: the OS gate
/// is route-keyed, and the reminders-at-normal pair stays closed to the rest.
const String kRouteWorkoutOngoing = '/workouts/ongoing';
String workoutOngoingRoute(String id, {bool track = false}) => Uri(
      path: kRouteWorkoutOngoing,
      queryParameters: {'id': id, if (track) 'track': '1'},
    ).toString();

/// The sedentary/movement nudges ("time to move", the desk-posture check).
///
/// A DEDICATED PATH, not the plain `/today`, and that is load-bearing: the
/// notification gate classifies on category + priority + route, and
/// reminders-at-low was deliberately the pair every deleted nudge used to
/// arrive on. Keying the movement prompt to this route is what lets it (and
/// only it) through while every other reminders event stays dropped — the same
/// mechanism `kRouteWorkoutSuggestion` uses.
///
/// Opens today's steps, which is what the nudge is about.
const String kRouteMovement = '/today/movement';

/// "Your recovery is ready" — the morning recovery note. DEDICATED PATH for
/// the same reason [kRouteMovement] is: the recovery channel was where dead
/// nudges went (`classOf` dropped all of it), so re-opening the CHANNEL would
/// resurrect them; keying on this route sanctions exactly one event. Its off
/// switch is NotificationPrefs.recoveryEnabled (the retained pref for that
/// channel). Lands on Home/Today, where the recovery ring lives.
const String kRouteRecovery = '/today/recovery';

/// "Step goal reached" — same mechanism again: reminders-at-low was a dropped
/// pair, so the achievement rides its own route at prompt class. Off switch:
/// NotificationPrefs.stepGoalEnabled.
const String kRouteSteps = '/today/steps';

/// The goal app blocker's screen, for `pkg` (and its `name`), opened by
/// `AppBlocker.kt` when a blocked app comes to the front.
const String kRouteAppBlock = '/app-block';

/// The deep link for ONE detected bout. The id is the `workout_suggestions`
/// row's, so the screen can open on that bout rather than a list the user has
/// to find it in.
String workoutSuggestionRoute(String id) =>
    Uri(path: kRouteWorkoutSuggestion, queryParameters: {'id': id}).toString();

/// The forgotten-workout nudge ("Still working out?" — see
/// `WorkoutIdleWatch`) and the live workout's own notification. Opens the live
/// session screen. A dedicated path rather than the bare `/workouts` tab route, because `classOf`'s sanction
/// for it is route-keyed and the tab route must not open the
/// reminders-at-normal pair for everything that names it.
const String kRouteWorkoutIdle = '/workouts/idle';

/// The day's health exception (illness, an anomaly, a temperature or
/// resting-HR shift, an irregular rhythm). Lands on Health Monitor, where those
/// vitals are. The path is the old Heart tab's, so a payload from an older
/// build still opens the same place.
const String kRouteHealth = '/heart';

/// The old Sleep tab's path, now the Sleep screen itself.
const String kRouteSleep = '/sleep';

/// A deep link's path, without the `?id=` a route may carry.
///
/// EVERY route comparison goes through this. The tables below, `classOf`,
/// `shouldFireOs`'s auto-detect switch and app.dart's two switches all match on
/// route EQUALITY, so an id-carrying payload silently misses all of them —
/// which for the gate means the off switch stops working.
String routePath(String route) => Uri.tryParse(route)?.path ?? route;

/// The bout/record id a deep link carries, or null when it carries none.
String? routeId(String route) => Uri.tryParse(route)?.queryParameters['id'];

/// The medication reminder. Lands on the Medication checklist (Wellness,
/// pushed over Health), the thing that records the dose — see
/// `screenForRoute` in app.dart.
const String kRouteMeds = '/meds';

/// Emitted by the battery forecast and the device alerts. Profile is reached
/// from the avatar on every tab rather than a tab of its own, so the base is
/// Today and `screenForRoute` pushes the profile on top of it.
const String kRouteProfile = '/profile';

/// Emitted by the weekly recap. It used to resolve to the Health domain and
/// push nothing, because there was no recap screen to push — `screenForRoute`
/// returned null for it deliberately. There is one now (`WhatChangedScreen`),
/// so the notification finally lands on the findings it is about.
///
/// It still has to be listed here, because a route absent from this table
/// produces no screen request at all and the shell then falls back to the tab
/// index, which is Home. That is how both of these used to land on Home while
/// `domainForRoute` claimed otherwise.
const String kRouteRecap = '/recap';

/// Emitted by the two alarm safety notifications (latch-failure, the 7pm
/// no-alarm-tonight check-in) and the alarm-fired note. Lands on the Alarm
/// screen itself, the one place any of them can be acted on — see
/// `screenForRoute` in app.dart.
const String kRouteAlarm = '/alarm';

class TapTarget {
  /// Shell tab index to land on (always valid; unknown → 0 = Today).
  final int tab;

  /// When non-null, a sub-screen route the shell should push on top of the tab
  /// (one of the kRoute* consts above).
  final String? screen;

  const TapTarget(this.tab, [this.screen]);
}

// Only Home is a tab a notification can name now; the old Sleep and Heart
// tabs are screens (below), and Body and Workouts land on Home.
const Map<String, int> _tabRoutes = {
  '/today': 0,
  '/body': 0,
  '/workouts': 0,
};

// Sub-screen routes → the shell tab they sit on top of. Most briefing/journal
// deep links live over Today (0), and so do the detected-workout and
// detected-activity reviews: Home is where they are surfaced and land on close.
//
// /profile and /recap were BOTH being emitted with neither table knowing them,
// so resolveTapRoute fell through to Today and every band-battery alert landed
// on the home screen — three taps from the battery it was about. The
// destinations exist in app.dart; this is the half that was missing.
const Map<String, int> _screenRoutes = {
  kRouteAiMorning: 0,
  kRouteAiEvening: 0,
  kRouteJournalCompose: 0,
  kRouteBreathing: 0,
  kRouteWater: 0,
  // Medication has no index in this vocabulary, so the base is Today and
  // `domainForRoute` is what actually decides where it lands. The entry
  // still has to exist: a route absent from this table produces no screen
  // request at all, and the shell then falls back to the tab index.
  kRouteMeds: 0,
  kRouteAppBlock: 0,
  kRouteWorkoutSuggestion: 0,
  kRouteWorkoutOngoing: 0,
  kRouteDetectedActivities: 0,
  kRouteProfile: 0,
  kRouteRecap: 2, // Heart, i.e. Health — domainForRoute decides anyway
  kRouteAlarm: 0,
  // Each of these used to be absent, so the tap only selected Home: nothing
  // at all when Home was already showing.
  kRouteRecovery: 0,
  kRouteSteps: 0,
  kRouteHealth: 0,
  kRouteSleep: 0,
  // The running session: the shell opens its live screen.
  kRouteWorkoutIdle: 0,
  kRouteMovement: 0,
};

TapTarget resolveTapRoute(String route) {
  // Match on the PATH; hand the full route (id and all) back as the screen
  // request, so whatever the shell pushes still knows which bout it is about.
  final path = routePath(route);
  final tab = _tabRoutes[path];
  if (tab != null) return TapTarget(tab);
  final base = _screenRoutes[path];
  if (base != null) return TapTarget(base, route);
  return const TapTarget(0); // unknown payload from an older build → Today
}
