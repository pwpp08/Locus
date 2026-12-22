// Prefs — a tiny synchronous façade over SharedPreferences for UI selection
// state (selected tab, per-metric range toggles, etc.). Local-first, no auth.
//
// Screens need to RESTORE a saved selection in initState() without an async gap
// (which would flash the default first). So we keep a cached SharedPreferences
// instance, loaded once at startup via [ensureLoaded] (awaited in main before
// runApp). Reads are then synchronous; writes persist in the background.
//
// If a screen is somehow built before [ensureLoaded] completes, reads fall back
// to the provided default — never throws, never blocks.

import 'package:shared_preferences/shared_preferences.dart';

class Prefs {
  Prefs._();

  static SharedPreferences? _sp;

  /// Load + cache the SharedPreferences instance. Call once before runApp.
  /// Idempotent and best-effort — failures leave reads on their defaults.
  static Future<void> ensureLoaded() async {
    try {
      _sp ??= await SharedPreferences.getInstance();
    } catch (_) {/* reads fall back to defaults */}
  }

  /// Whether storage is actually available, i.e. whether a `getX` default is
  /// "the key is unset" or "we cannot see what you chose".
  ///
  /// For a tab index those are the same answer. For a CONSENT they are not:
  /// an on-by-default switch read through unavailable storage would send on
  /// behalf of somebody who turned it off. Anything gating an outbound call
  /// checks this first — see `offLookupAllowed`.
  static bool get loaded => _sp != null;

  // ── synchronous read (fall back to default until loaded) ────────────────────
  static int getInt(String key, int fallback) => _sp?.getInt(key) ?? fallback;
  static String getString(String key, String fallback) =>
      _sp?.getString(key) ?? fallback;
  static bool getBool(String key, bool fallback) =>
      _sp?.getBool(key) ?? fallback;

  // ── fire-and-forget write (kept in sync with the cache for immediate reads) ──
  static void setInt(String key, int value) {
    _sp?.setInt(key, value);
  }

  static void setString(String key, String value) {
    _sp?.setString(key, value);
  }

  static void setBool(String key, bool value) {
    _sp?.setBool(key, value);
  }

  /// The same write, with SharedPreferences' own acknowledgement handed back —
  /// false when there is no storage, or when the platform refused it.
  ///
  /// For a tab index nobody can be hurt by a write that quietly failed. For a
  /// CONSENT they can: SharedPreferences updates its cache OPTIMISTICALLY and
  /// never rolls it back, so a failed revocation reads as off for the rest of
  /// the session and is back ON at the next launch, with nobody told. The one
  /// caller that must know is `setOffLookupAllowed`.
  /// A THROW is the same answer as a false: the write did not land. Letting it
  /// propagate is worse than useless here — it skips the caller's "we could not
  /// save that" warning and takes out the flow that was asking (the scanner
  /// exits before the camera opens), so the one path that exists to TELL the
  /// person never runs. Failure is reported, never raised.
  static Future<bool> setBoolAcked(String key, bool value) async {
    try {
      return await _sp?.setBool(key, value) ?? false;
    } catch (_) {
      return false;
    }
  }

  // ── selection keys (one namespace; keep them disjoint) ──────────────────────
  /// The tab bar's tabs, in order, as comma-separated `ShellDomain` names.
  /// Empty = the default four. A tab missing from the list is hidden.
  static const String navTabs = 'ui.nav_tabs';

  /// My Dashboard's tiles, in order, comma-separated keys. Empty = default.
  // v2: the Trend View catalogue. The old tile keys are a different list, so
  // a saved v1 order is not carried over.
  static const String dashboardTiles = 'ui.dashboard_tiles.v2';

  /// True once the user has saved My Dashboard with the Strain & Recovery chart
  /// as a tile of its own. A list saved before that keeps the chart, first.
  static const String dashboardChartChosen = 'ui.dashboard_chart_chosen';

  /// True once My Dashboard has been saved with the Stress Monitor tile on
  /// offer. A list saved before that gets the tile, above the chart.
  static const String dashboardStressChosen = 'ui.dashboard_stress_chosen';

  /// My Dashboard's metrics drawn as a full week chart rather than a row,
  /// comma-separated keys. Empty = every one a row.
  static const String dashboardExpanded = 'ui.dashboard_expanded';

  /// My Dashboard's metrics drawn as a half-width tile (1×1) and as a
  /// full-width tile with the week's columns (2×1), comma-separated keys.
  static const String dashboardSmall = 'ui.dashboard_small';
  static const String dashboardWide = 'ui.dashboard_wide';

  /// The two metrics Compare metrics sets side by side, "a,b".
  static const String comparePair = 'ui.compare_pair';

  /// The day (local label) the user swiped the "Your first weeks" card away.
  /// It stays gone for the rest of that day and is back the next.
  static const String firstWeeksDismissedOn = 'ui.first_weeks_dismissed_on';

  /// The daily cards under Home's dials put away today: `YYYY-MM-DD|kind,kind`
  /// (local day). One key, so a new day overwrites the last and nothing piles up.
  static const String dailyCardsDismissed = 'ui.daily_cards_dismissed';

  /// The strain the person set as the goal of an activity on Start Activity,
  /// as text ('8.5'); empty when no goal is set.
  static const String activityStrainTarget = 'activity.strain_target';

  /// The countdown set on Start Activity for a timed activity (sauna, cold
  /// plunge, meditation…): 'type_key|minutes'; empty when none.
  static const String activityTimer = 'activity.timer';

  /// The highest zone (1 to 4) the person set for the next workout on Start
  /// Activity; the band buzzes above it. Empty when none.
  static const String activityZoneLimit = 'activity.zone_limit';

  /// The distance target set on Start Activity, km as text ('5.0'); empty
  /// when none.
  static const String activityDistanceTarget = 'activity.distance_target';

  /// Buzz half way through the countdown, and half way to the distance.
  static const String activityTimerHalf = 'activity.timer_half';
  static const String activityDistanceHalf = 'activity.distance_half';

  /// The time-in-zones target set on Start Activity: 'zone|minutes', the
  /// minutes to spend in that zone or above; empty when none.
  static const String activityZoneTarget = 'activity.zone_target';

  /// A sleep or a nap started by hand and not yet ended: 'sleep|(epoch ms)' or
  /// 'nap|(epoch ms)'. Empty when none is running.
  static const String restPending = 'rest.pending';

  /// The day "I'm awake" was pressed for, so Home keeps showing "Scoring
  /// your night" until recovery lands instead of offering the button again.
  static const String awakeMarkedDay = 'awake.marked_day';

  /// Detected sleeps thrown away with the x on the Sleep Detected card, as a
  /// JSON list of [onset, until] epoch seconds (see data/sleep_discard.dart).
  static const String sleepDiscarded = 'sleep.discarded';

  /// The day the phone-vs-watch step factor was last re-learned.
  static const String stepRefDay = 'steps.ref_day';

  /// The running hand-started sleep or nap: whether it is a sleep, and the
  /// epoch second it started. Null when none is running.
  static ({bool sleep, int sinceSec})? get restRecording =>
      parseRestPending(getString(restPending, ''));

  /// [restPending]'s text as its parts; null for anything else.
  static ({bool sleep, int sinceSec})? parseRestPending(String raw) {
    final parts = raw.split('|');
    final ms = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (ms == null || (parts[0] != 'sleep' && parts[0] != 'nap')) return null;
    return (sleep: parts[0] == 'sleep', sinceSec: ms ~/ 1000);
  }

  /// A wake time typed in the Sleep Planner without an alarm, minute of day,
  /// and the morning (`YYYY-MM-DD`) it is for. It counts for that one morning
  /// only; unset (-1) or another morning: the alarm, else your usual times.
  static const String sleepPlannerWakeMin = 'sleep_planner.wake_min';
  static const String sleepPlannerWakeDay = 'sleep_planner.wake_day';

  /// What the planner plans for: 'optimize' (the bedtime that covers the sleep
  /// need) or 'consistent' (the usual bedtime).
  static const String sleepPlannerGoal = 'sleep_planner.goal';

  /// The wake day (a day label) the planner's low-battery banner was closed
  /// for: it is put away for that night only.
  static const String plannerLowBatteryDismissed =
      'sleep_planner.low_battery_dismissed';

  /// A VO₂ max test taken in a lab, entered by hand: `yyyy-MM-dd|value`.
  static const String vo2maxLab = 'vo2max.lab';
  static const String recapRange = 'ui.recap_range';
  static const String workoutsRange = 'ui.workouts_range';

  /// Automatic local backup: the chosen cadence, and when one last ran.
  static const String backupCadence = 'backup.cadence';
  static const String backupLastRunMs = 'backup.last_run_ms';
  static const String backupFolder = 'backup.folder';
  static const String backupLastError = 'backup.last_error';

  /// Developer mode. Off unless somebody deliberately turned it on — it is a
  /// tool for us, not a feature, so it has no switch in the normal settings
  /// list and nothing reads it except the surfaces it reveals.
  static const String devMode = 'dev.mode';

  /// Per-metric range toggle on the shared MetricScreen (Today/Week/Month/3M).
  /// Keyed by the metric id so Sleep / Heart / Body each remember independently.
  static String metricTab(String metric) => 'ui.metric_tab.$metric';

  /// One-shot: a second framed band's ASK provisioning is requested and should
  /// run at the next start-up, before anything touches flutter_blue_plus (the
  /// only moment the ASK picker can show — see AppState._provisionAdditionalAccessory).
  /// Cleared in a `finally` regardless of outcome.
  static const String kAskAddPendingKey = 'ble.ask_add_pending';

  /// The live-workout HR-zone-crossing haptic: buzz when HR crosses into or
  /// out of [zoneAlertTargetZone]. Off by default — an existing user did not
  /// ask their band to start buzzing mid-run.
  static const String zoneAlertEnabled = 'workout.zone_alert_enabled';

  /// The zone (1..5) the crossing alert watches. Zone 3 by default: a
  /// reasonable "stay in this effort band" target with no session history to
  /// personalise it from.
  static const String zoneAlertTargetZone = 'workout.zone_alert_target_zone';

  /// Whether values we estimate where the wearable gives nothing are shown.
  /// On by default; each carries an "Estimated" label either way.
  static const String wearableShowEstimates = 'ui.wearable_show_estimates';

  /// The last day-streak milestone celebrated with the full-screen popup; -1
  /// before the first run has seeded it.
  static const String streakCelebrated = 'streak.celebrated';
}
