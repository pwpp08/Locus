// notification_service.dart — the ONE place OS-level notifications are presented.
//
// It is source-agnostic: device alerts (battery/charging), derive-driven insights
// (illness, recovery), and scheduled nudges (wind-down, weekly recap, move) all
// flow through here. NotificationCenter decides *whether* to fire; this class is
// purely the OS presentation + scheduling layer.
//
// Design guarantees:
//   • Two gates, two rules. NotificationPrefs.shouldFireOs decides what may be
//     PRESENTED, and holds the three-class rule there. [schedulableIds] decides
//     what may be SCHEDULED — the OS fires a zonedSchedule with no Dart
//     running, so the presentation gate never sees one, and a scheduled slot is
//     allowed on a different test: the user asked for it by name, at a time or
//     interval they picked, and it has something to say when it fires.
//   • One channel per category (NotifCategory) so Android users mute each kind
//     independently. The `health` channel is max-importance (illness alerts).
//   • Notification ids are partitioned by NotificationEvent.osId; fixed device +
//     scheduled-reminder ids live in disjoint low bands (< 3000).
//   • One init, one permission prompt.
//   • Local + scheduled only — NO FCM/APNs (this app is cloud-free by design).
//     `kServerIdBase` stays reserved-but-unused for any future push layer.
//
// Tap routing: a tapped notification's payload (a deep-link route) is pushed onto
// [taps]; AppState listens and navigates.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../platform/phone_alarm.dart';
import 'alarm_headsup.dart';
import 'notification_event.dart';
import 'notification_ids.dart';
import 'tap_router.dart'
    show kRouteSleep, kRouteWorkoutOngoing, routeId, routePath, workoutOngoingRoute;

/// The button on "Workout in progress?": start tracking the bout live.
const String kOngoingActionTrack = 'ongoing_track';

/// iOS names a notification's buttons by category, set up once in [init].
const String _kIosOngoing = 'workout_ongoing';
const String _kIosAlarmSound = 'alarm_sound';

/// The next wall-clock instant at [hour]:[minute] — optionally the next
/// [weekday] — strictly after [now], in [now]'s own timezone.
///
/// CALENDAR arithmetic, never an absolute [Duration]. `d.add(const
/// Duration(days: 1))` adds exactly 24 hours of ELAPSED time, which is NOT "the
/// same wall-clock time tomorrow" across a DST transition: a Sunday-18:00
/// weekly recap computed over a spring-forward landed at 19:00 (and 17:00 over
/// a fall-back), and the bedtime/hydration dailies drifted the same hour.
/// Rebuilding the [tz.TZDateTime] from its calendar fields pins the wall-clock
/// time and lets the tz database resolve whatever offset that day carries.
@visibleForTesting
tz.TZDateTime nextInstanceOf(
  tz.TZDateTime now,
  int hour,
  int minute, {
  int? weekday,
}) {
  final loc = now.location;
  tz.TZDateTime at(int y, int m, int d) =>
      tz.TZDateTime(loc, y, m, d, hour, minute);
  var d = at(now.year, now.month, now.day);
  if (weekday != null) {
    // Bounded: any weekday is at most 6 calendar days away.
    for (var i = 0; i < 7 && d.weekday != weekday; i++) {
      d = at(d.year, d.month, d.day + 1);
    }
  }
  if (!d.isAfter(now)) {
    d = at(d.year, d.month, d.day + (weekday != null ? 7 : 1));
  }
  return d;
}

/// The same wall-clock time on the following calendar day (DST-safe — see
/// [nextInstanceOf]).
@visibleForTesting
tz.TZDateTime nextCalendarDay(tz.TZDateTime d) =>
    tz.TZDateTime(d.location, d.year, d.month, d.day + 1, d.hour, d.minute);

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _inited = false;
  bool _tzdbLoaded = false;
  bool? _granted;

  /// Deep-link routes from tapped notifications. AppState listens & navigates.
  final StreamController<String> _taps = StreamController<String>.broadcast();
  Stream<String> get taps => _taps.stream;

  // ── Channels (one per category — keep them disjoint) ────────────────────────
  static const AndroidNotificationChannel _deviceChannel =
      AndroidNotificationChannel(
    'device_alerts',
    'Device alerts',
    description: 'Band battery and charging',
    importance: Importance.high,
  );
  static const AndroidNotificationChannel _healthChannel =
      AndroidNotificationChannel(
    'health',
    'Health alerts',
    description: 'Illness, unusual physiology and temperature signals',
    importance: Importance.max,
  );
  static const AndroidNotificationChannel _recoveryChannel =
      AndroidNotificationChannel(
    'recovery',
    'Recovery',
    description: 'Your daily recovery score',
    importance: Importance.defaultImportance,
  );
  static const AndroidNotificationChannel _remindersChannel =
      AndroidNotificationChannel(
    'reminders',
    'Reminders',
    description: 'Wind-down, movement nudges, goals and weekly recaps',
    importance: Importance.defaultImportance,
  );

  /// The on-the-charger card. Low importance by default: no sound, no
  /// heads-up, so a percent update never lights the phone up. The user can
  /// raise it in the phone's settings.
  static const AndroidNotificationChannel _chargingChannel =
      AndroidNotificationChannel(
    'band_charging',
    'Band charging',
    description: 'A quiet card while your band is on the charger',
    importance: Importance.low,
    playSound: false,
    enableVibration: false,
    showBadge: false,
  );

  /// The slim "Sleeping · since 23:10" line while a sleep is in progress.
  /// Low importance: no sound, no heads-up, one quiet row in the shade.
  static const AndroidNotificationChannel _sleepChannel =
      AndroidNotificationChannel(
    'sleep_status',
    'Sleep in progress',
    description: 'A quiet line while your sleep is being tracked',
    importance: Importance.low,
    playSound: false,
    enableVibration: false,
    showBadge: false,
  );

  /// The phone's own alarm sound beside the band's buzz, for an alarm with
  /// "Phone sound" on. A channel of its own: its sound and its ALARM audio
  /// usage are fixed when the channel is made (Android plays it on the alarm
  /// stream, and Do Not Disturb lets alarms through by default), and the user
  /// can still mute it in the phone's settings apart from every other kind.
  static const AndroidNotificationChannel _alarmSoundChannel =
      AndroidNotificationChannel(
    'alarm_sound',
    'Alarm sound',
    description: "Your phone's alarm sound, with the band's buzz",
    importance: Importance.max,
    sound: UriAndroidNotificationSound(kPhoneAlarmSoundUri),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    enableVibration: false,
  );

  // ── Fixed ids: device alerts + scheduled reminders (disjoint low band) ───────
  static const int idLowBattery = 1001;
  static const int idCharging = 1002;
  static const int idFullyCharged = 1003; // immediate ("band at 100%")
  static const int idWindDown = 2002; // scheduled daily ("time to sleep")
  static const int idWeeklyRecap = 2003; // scheduled weekly
  static const int idJournalLog = 2004; // scheduled daily ("log your day")
  static const int idMorningBrief = 2005; // scheduled daily (AI morning briefing)
  static const int idEveningBrief = 2006; // scheduled daily (AI evening recap)
  static const int idAlarmLatchFailed = 2007; // immediate ("alarm not confirmed")
  static const int idAlarmNightCheck = 2008; // scheduled daily, one-shot 19:00
  static const int idAlarmHeadsUp = 2009; // one-shot, 30 min before the next alarm
  static const int idAlarmSound = 2010; // one-shot at the next ring: the phone rings too
  static const int idSleeping = 2250; // ongoing while a sleep is in progress
  static const int idStillness = 2200; // provisional one-shot ("time to move", issue #123)
  static const int idCheckIn = 2201; // daily ("how was today?" → the journal)
  static const int idCheckInLater = 2202; // one-off "remind me later" (journal)

  /// Slot band [idMedsBase .. idMedsBase + maxMedSlots) — one ONE-SHOT per
  /// scheduled dose that is still upcoming, armed by
  /// [NotificationCenter.scheduleStandingReminders] from the user's own
  /// `med_def` schedule. One-shot rather than a daily repeat because whether a
  /// dose is still due changes every day and a repeat cannot know: it would go
  /// on asking for a dose already taken, which is the fastest way to get every
  /// notification in the app turned off. Re-armed on each foreground pass.
  static const int idMedsBase = 2300;
  static const int maxMedSlots = 12;

  /// Slot band [idWaterBase .. idWaterBase + maxWaterSlots) — one daily-repeating
  /// OS notification per hydration slot, armed by
  /// [NotificationCenter.scheduleStandingReminders] from the SAME slot list the
  /// strap buzz uses, so the two land together. The buzz alone was not a
  /// reminder: it needs a live BLE link and a live isolate, so a band in a
  /// drawer or an app the OS killed meant nothing happened at all. Do not reuse
  /// these ids for anything else.
  static const int idWaterBase = 2100;
  static const int maxWaterSlots = 24;

  /// Reserved for a future server/push layer (unused — app is cloud-free).
  static const int kServerIdBase = 2000;

  /// The OS scheduler's allow-list.
  ///
  /// [NotificationPrefs.shouldFireOs] gates what may be PRESENTED; a
  /// `zonedSchedule` never passes through it (the OS fires those with no Dart
  /// running), so what may be SCHEDULED is gated here instead.
  ///
  /// The rule this enforces is not "three classes" — it is that a scheduled
  /// slot must be one the user ASKED FOR by name, with a time or an interval
  /// they chose, and must have something to say when it fires:
  ///   • [idWeeklyRecap] — armed only for a week that actually contained a
  ///     finding.
  ///   • the hydration band ([isWaterSlot]) — armed only while the water
  ///     reminder is switched on, at the interval the user picked.
  ///   • [idEveningBrief] — armed only when the nightly sweep found something
  ///     unusual for this user, and its body IS the finding.
  ///   • [idStillness] — armed only while `NotificationPrefs.movementEnabled`
  ///     is on (opt-in, off by default), and only by two hours of no movement
  ///     in the band's own live IMU. Its body IS that measurement. It was
  ///     refused here for as long as it had no switch, which is the real reason
  ///     issue #123 never fired: the cancel on every foreground resume was the
  ///     visible half, but `scheduleOnce` had been dropping it at this gate
  ///     before the cancel ever mattered.
  ///   • [idCheckIn] — armed only while `NotificationPrefs.checkInEnabled` is
  ///     on (opt-in, off by default), at a time derived from the user's own
  ///     bedtime, and NOT armed for a day whose self-report is already
  ///     written.
  ///   • the medication band ([isMedSlot]) — armed only while
  ///     `NotificationPrefs.medsEnabled` is on, at the times in the user's own
  ///     `med_def` schedule, and only for a dose still upcoming.
  ///   • [idWindDown] — armed only from a LEARNED bedtime (Sleep Coach), never
  ///     a population fallback, and only while `windDownEnabled` is on.
  ///   • [idMorningBrief] — armed by `aiReminderPlan` only for a user with a
  ///     BYOK key AND their own AI morning switch on. Its body is static (the
  ///     constraint above: no model text in the schedule); the screen it opens
  ///     computes on arrival.
  ///   • [idAlarmSound] — armed only for the next ring of an alarm the user
  ///     set and gave "Phone sound", at that alarm's own time.
  /// The AI journal prompt ([idJournalLog]) is none of those and is still
  /// refused. Its caller keeps CANCELLING, which is how an upgrade cleans out
  /// whatever an older build left standing.
  static const Set<int> schedulableIds = {
    idWeeklyRecap,
    idEveningBrief,
    idMorningBrief,
    idWindDown,
    idStillness,
    idCheckIn,
    idCheckInLater,
    idAlarmNightCheck,
    idAlarmHeadsUp,
    idAlarmSound,
  };

  /// Whether [id] is one of the hydration slots. A band rather than a set
  /// member, which is the only reason [maySchedule] exists as a function.
  static bool isWaterSlot(int id) =>
      id >= idWaterBase && id < idWaterBase + maxWaterSlots;

  /// Whether [id] is one of the medication slots — same band reasoning as
  /// [isWaterSlot].
  static bool isMedSlot(int id) =>
      id >= idMedsBase && id < idMedsBase + maxMedSlots;

  /// The gate itself — see [schedulableIds]. Public because
  /// [NotificationCenter.scheduleAiReminders] filters its plan through it
  /// rather than arming a slot and having it refused one line later.
  static bool maySchedule(int id) =>
      schedulableIds.contains(id) || isWaterSlot(id) || isMedSlot(id);

  AndroidNotificationChannel _channelFor(NotifCategory c) => switch (c) {
        NotifCategory.health => _healthChannel,
        NotifCategory.recovery => _recoveryChannel,
        NotifCategory.reminders => _remindersChannel,
        NotifCategory.device => _deviceChannel,
      };

  Importance _importanceFor(NotifCategory c) =>
      c == NotifCategory.health ? Importance.max : Importance.defaultImportance;
  Priority _priorityFor(NotifCategory c) =>
      c == NotifCategory.health ? Priority.max : Priority.defaultPriority;

  /// Point `tz.local` at the phone's CURRENT zone.
  ///
  /// Deliberately not behind [_inited]: this used to run once at cold start, so
  /// a 22:00 reminder armed in London stayed armed for 22:00 London after the
  /// user landed in Tokyo — every reschedule read the same frozen `tz.local`
  /// and could never correct it. And a single plugin failure at launch left
  /// `tz.local` as UTC for the life of the install. Re-resolving before each
  /// arm fixes both. Cheap: one channel call, and only on the schedule path.
  Future<void> ensureTimezone() async {
    try {
      // The database load is the expensive half and never changes; only the
      // zone the phone is standing in does.
      if (!_tzdbLoaded) {
        tzdata.initializeTimeZones();
        _tzdbLoaded = true;
      }
      final name = await FlutterTimezone.getLocalTimezone();
      if (name != tz.local.name) tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {/* tz stays as-is (UTC on a cold failure); we retry next arm */}
  }

  /// Set up the plugin, channels, timezone db and the tap handler. Idempotent.
  /// Does NOT prompt for permission.
  Future<void> init() async {
    if (_inited) return;
    await ensureTimezone();

    const AndroidInitializationSettings android =
        AndroidInitializationSettings('@mipmap/launcher_icon');
    final DarwinInitializationSettings darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          kAlarmHeadsUpCategory,
          actions: [
            DarwinNotificationAction.plain(kAlarmActionSkip, 'Turn off today'),
            DarwinNotificationAction.plain(kAlarmActionPlus15, '+15 min'),
            DarwinNotificationAction.plain(kAlarmActionPlus30, '+30 min'),
          ],
        ),
        DarwinNotificationCategory(
          _kIosAlarmSound,
          actions: [
            DarwinNotificationAction.plain(kAlarmActionStopSound, 'Stop'),
          ],
        ),
        DarwinNotificationCategory(
          _kIosOngoing,
          actions: [
            DarwinNotificationAction.plain(kOngoingActionTrack, 'Track it',
                options: {DarwinNotificationActionOption.foreground}),
          ],
        ),
      ],
    );
    await _plugin.initialize(
      InitializationSettings(android: android, iOS: darwin),
      onDidReceiveNotificationResponse: _onTap,
      onDidReceiveBackgroundNotificationResponse: alarmHeadsUpBackground,
    );
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.createNotificationChannel(_deviceChannel);
    await androidImpl?.createNotificationChannel(_healthChannel);
    await androidImpl?.createNotificationChannel(_recoveryChannel);
    await androidImpl?.createNotificationChannel(_remindersChannel);
    await androidImpl?.createNotificationChannel(_alarmSoundChannel);
    await androidImpl?.createNotificationChannel(_sleepChannel);
    await androidImpl?.createNotificationChannel(_chargingChannel);
    _inited = true;
  }

  void _onTap(NotificationResponse r) {
    // A button on the alarm heads-up, not a tap on the card.
    final route = _routeOf(r);
    if (r.actionId == kOngoingActionTrack) {
      if (route != null) _taps.add(route);
      return;
    }
    if (r.actionId != null && r.actionId!.isNotEmpty) {
      unawaited(handleAlarmHeadsUpAction(r));
      return;
    }
    if (route != null && route.isNotEmpty) _taps.add(route);
  }

  /// Where a response goes: its payload, or for the Track it button the same
  /// bout's route with `track=1` so the screen starts the session on arrival.
  static String? _routeOf(NotificationResponse r) {
    final route = r.payload;
    if (r.actionId == kOngoingActionTrack && route != null) {
      final id = routeId(route);
      return id == null ? route : workoutOngoingRoute(id, track: true);
    }
    return route;
  }

  /// If the app was launched by tapping a notification, replay its route once.
  Future<void> consumeLaunchRoute() async {
    try {
      final d = await _plugin.getNotificationAppLaunchDetails();
      if (d?.didNotificationLaunchApp ?? false) {
        final r = d?.notificationResponse;
        final route = r == null ? null : _routeOf(r);
        if (route != null && route.isNotEmpty) _taps.add(route);
      }
    } catch (_) {}
  }

  /// Request notification permission once (iOS always; Android 13+). Cached.
  ///
  /// [allowPrompt] gates whether this may show the OS's interactive
  /// authorization dialog. Apple's notification docs ("Asking permission to
  /// use notifications") document that authorization should be requested in
  /// CONTEXT — the interactive prompt assumes an active foreground scene to
  /// present from — never automatically, and never from a background
  /// execution context (a headless BGTaskScheduler/BGAppRefreshTask run or a
  /// Dart background isolate has no such scene). Callers that know they're
  /// running headless (see background_sync.dart's checkSyncStaleness) must
  /// pass `allowPrompt: false`; every foreground/contextual caller keeps the
  /// default `true`. With `false` and no prior decision cached, this checks
  /// (never requests) via `checkPermissions()` and fails closed to `false`
  /// rather than attempting to prompt — matching the "in-app feed is ALWAYS
  /// written, OS presentation is best-effort" contract in NotificationCenter.
  ///
  /// A cached DENIAL is never final. `_granted` used to latch false for the
  /// whole process with nothing to reset it, so a user who denied the prompt
  /// (fired at pairing time), went to OS Settings, enabled notifications and
  /// came back got ZERO notifications and ZERO scheduled reminders until a full
  /// app restart — every presentEvent/scheduleDaily/scheduleWeekly/scheduleOnce
  /// early-returned on the stale `false`. Only a GRANT is cached now; a denial
  /// is re-read from the live OS state (non-prompting, cheap) on the next call.
  /// [invalidatePermissionCache] additionally drops a cached grant so a
  /// REVOCATION is noticed too — app.dart calls it on every foreground resume.
  Future<bool> ensurePermission({bool allowPrompt = true}) async {
    if (_granted == true) return true;
    final request = debugRequestPermission;
    if (request == null) await init();

    if (_granted == false) {
      // Denied earlier in this process — re-read the OS rather than trusting a
      // stale no. Never re-prompts: once denied, both platforms no-op the
      // request anyway, and Settings is the only real path back.
      final live = await hasPermission();
      if (live) _granted = true;
      return live;
    }

    if (!allowPrompt) return hasPermission();

    bool granted;
    if (request != null) {
      granted = await request();
    } else {
      granted = true;
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        granted = await ios.requestPermissions(
                alert: true, badge: true, sound: true) ??
            false;
      }
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        granted = await android.requestNotificationsPermission() ?? false;
      }
    }
    _granted = granted;
    return granted;
  }

  /// Drop the cached authorization decision so the next [ensurePermission] /
  /// [hasPermission] re-reads the live OS state. Called on every foreground
  /// resume (app.dart): the user may have flipped our notification switch
  /// either way in Settings while we were backgrounded.
  void invalidatePermissionCache() => _granted = null;

  /// Test seams for the platform permission plumbing (there is no plugin to
  /// talk to in a unit test). [debugRequestPermission] stands in for the
  /// interactive request, [debugProbePermission] for the non-prompting check.
  @visibleForTesting
  Future<bool> Function()? debugRequestPermission;
  @visibleForTesting
  Future<bool> Function()? debugProbePermission;

  /// Non-mutating: whether notifications are currently enabled, WITHOUT ever
  /// showing the OS authorization prompt. Safe to call from any context,
  /// including headless/background. Does not populate [_granted] — a
  /// not-yet-decided status here shouldn't get permanently cached as
  /// "denied" just because a background check happened to run first.
  Future<bool> hasPermission() async {
    try {
      final probe = debugProbePermission;
      if (probe != null) return await probe();
      await init();
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) return (await ios.checkPermissions())?.isEnabled ?? false;
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        return await android.areNotificationsEnabled() ?? false;
      }
      return true; // other platforms (macOS/Linux) — no gating here
    } catch (_) {
      return false;
    }
  }

  /// The charging card: silent, cannot be swiped away (DeviceAlerts cancels
  /// it when the charge is over or the band is full), and an update never
  /// alerts again.
  static const NotificationDetails _chargingDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'band_charging',
      'Band charging',
      channelDescription: 'A quiet card while your band is on the charger',
      importance: Importance.low,
      priority: Priority.low,
      icon: '@mipmap/launcher_icon',
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: true,
      playSound: false,
      enableVibration: false,
      silent: true,
    ),
    iOS: DarwinNotificationDetails(
        presentSound: false, interruptionLevel: InterruptionLevel.passive),
  );

  NotificationDetails _details(NotifCategory c,
      {bool ongoing = false, bool trackAction = false}) {
    final ch = _channelFor(c);
    return NotificationDetails(
      android: AndroidNotificationDetails(
        ch.id,
        ch.name,
        channelDescription: ch.description,
        importance: _importanceFor(c),
        priority: _priorityFor(c),
        icon: '@mipmap/launcher_icon',
        // Device alerts reuse FIXED ids (idLowBattery/idCharging), so a re-post
        // is an UPDATE of a card the user is already looking at — it shouldn't
        // buzz again. Android only, and deliberately NOT load-bearing: the flag
        // suppresses sound only while a notification with that id is still
        // showing, so dismissing the card re-arms it. The real de-dupe lives in
        // DeviceAlerts/ChargeAlertPolicy; this just stops a redundant update
        // from making noise. iOS has no equivalent on DarwinNotificationDetails.
        onlyAlertOnce: c == NotifCategory.device,
        // The on-the-charger card cannot be swiped away; DeviceAlerts cancels
        // it when the charge is over.
        ongoing: ongoing,
        // "Workout in progress?" carries its one button. It opens the app (a
        // live session needs the band link and the screen), so it is a tap
        // with a verb rather than a background action.
        actions: trackAction
            ? const [
                AndroidNotificationAction(kOngoingActionTrack, 'Track it',
                    showsUserInterface: true, cancelNotification: true),
              ]
            : null,
      ),
      iOS: DarwinNotificationDetails(
          categoryIdentifier: trackAction ? _kIosOngoing : null),
    );
  }

  /// Present a NotificationEvent on its category channel. Same osId replaces, so
  /// re-firing the same logical event never stacks duplicates. Never throws.
  ///
  /// Returns true when the event was actually shown (permission granted, no
  /// error), false otherwise — [NotificationCenter.emit] uses this to record a
  /// key as fired only on a real present, so a permission-denied no-op doesn't
  /// permanently consume the dedupeKey.
  ///
  /// [allowPermissionPrompt] — see [ensurePermission]'s doc. Pass `false` from
  /// any caller that knows it's running headless/in the background.
  Future<bool> presentEvent(
    NotificationEvent e, {
    bool allowPermissionPrompt = true,
  }) async {
    try {
      if (!await ensurePermission(allowPrompt: allowPermissionPrompt)) {
        return false;
      }
      // Collision-free allocated id (NOT the old hashCode-modulo) — see
      // notification_ids.dart. Two same-category events used to be able to
      // share an id, and `show` REPLACES: one of them vanished silently.
      // e.osId overrides only for a caller that also cancels by id (see
      // NotificationEvent.osId).
      await _plugin.show(
        e.osId ?? await NotificationIds.instance.idFor(e),
        e.title,
        e.body.isEmpty ? null : e.body,
        e.osId == idCharging
            ? _chargingDetails
            : _details(e.category,
                trackAction:
                    routePath(e.route ?? '') == kRouteWorkoutOngoing),
        payload: e.route,
      );
      return true;
    } catch (_) {
      return false; /* best-effort */
    }
  }

  // ── Scheduling (wall-clock, OS-fired with no Dart running) ──────────────────

  tz.TZDateTime _nextInstanceOf(int hour, int minute, {int? weekday}) =>
      nextInstanceOf(tz.TZDateTime.now(tz.local), hour, minute,
          weekday: weekday);

  /// The next [hour]:[minute] in local wall-clock time — today if it is still
  /// ahead, else tomorrow. For arming a slot whose BODY is about one specific
  /// day (the nightly sweep) as a one-shot; the caller checks which day it
  /// landed on.
  DateTime nextDailyInstant(int hour, int minute) =>
      _nextInstanceOf(hour, minute);

  /// Shared gate for every scheduled slot — see [schedulableIds].
  bool _maySchedule(int id) {
    if (maySchedule(id)) return true;
    debugPrint('[notify] schedule refused for id $id — not an allow-listed '
        'scheduled slot');
    return false;
  }

  Future<void> scheduleDaily({
    required int id,
    required NotifCategory category,
    required String title,
    required String body,
    required int hour,
    required int minute,
    String? route,
    bool skipToday = false,
  }) async {
    try {
      if (!_maySchedule(id)) return;
      if (!await ensurePermission(allowPrompt: false)) return;
      await ensureTimezone();
      var when = _nextInstanceOf(hour, minute);
      // skipToday: tonight's instance is already handled (e.g. the journal was
      // logged before the prompt time) — start the daily repeat tomorrow.
      if (skipToday) {
        final now = tz.TZDateTime.now(tz.local);
        if (when.year == now.year &&
            when.month == now.month &&
            when.day == now.day) {
          // Calendar day, not +24h — see nextInstanceOf's DST note.
          when = nextCalendarDay(when);
        }
      }
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        when,
        _details(category),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: route,
      );
    } catch (_) {}
  }

  Future<void> scheduleWeekly({
    required int id,
    required NotifCategory category,
    required String title,
    required String body,
    required int weekday, // DateTime.monday..sunday
    required int hour,
    required int minute,
    String? route,
  }) async {
    try {
      if (!_maySchedule(id)) return;
      if (!await ensurePermission(allowPrompt: false)) return;
      await ensureTimezone();
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        _nextInstanceOf(hour, minute, weekday: weekday),
        _details(category),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        payload: route,
      );
    } catch (_) {}
  }

  /// One-shot absolute-time schedule (unlike [scheduleDaily]/[scheduleWeekly],
  /// no `matchDateTimeComponents` — this fires exactly once at [at] and is not
  /// re-armed by the plugin). Calling again with the same [id] before it fires
  /// replaces the pending instance (same "cancel, then reschedule" convention
  /// [scheduleStandingReminders] already uses for the recurring reminders).
  /// This is how the weekly lookback is armed — once, for a week that actually
  /// found something. (It also still carries the "time to move" nudge's call,
  /// which [schedulableIds] now refuses.)
  Future<void> scheduleOnce({
    required int id,
    required NotifCategory category,
    required String title,
    required String body,
    required DateTime at,
    String? route,
  }) async {
    try {
      if (!_maySchedule(id)) return;
      if (!await ensurePermission(allowPrompt: false)) return;
      final when = tz.TZDateTime.from(at, tz.local);
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        when,
        _details(category),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: route,
      );
    } catch (_) {}
  }

  /// The heads-up before an alarm: a one-shot at [at], with a button to turn
  /// today's ring off and two to push it later. Never throws.
  Future<void> scheduleAlarmHeadsUp({
    required DateTime at,
    required String title,
    required String body,
    required String payload,
  }) async {
    try {
      if (!_maySchedule(idAlarmHeadsUp)) return;
      if (!await ensurePermission(allowPrompt: false)) return;
      final ch = _channelFor(NotifCategory.reminders);
      await _plugin.zonedSchedule(
        idAlarmHeadsUp,
        title,
        body,
        tz.TZDateTime.from(at, tz.local),
        NotificationDetails(
          android: AndroidNotificationDetails(
            ch.id,
            ch.name,
            channelDescription: ch.description,
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/launcher_icon',
            category: AndroidNotificationCategory.reminder,
            actions: const [
              AndroidNotificationAction(kAlarmActionSkip, 'Turn off today',
                  cancelNotification: true),
              AndroidNotificationAction(kAlarmActionPlus15, '+15 min',
                  cancelNotification: true),
              AndroidNotificationAction(kAlarmActionPlus30, '+30 min',
                  cancelNotification: true),
            ],
          ),
          iOS: const DarwinNotificationDetails(
              categoryIdentifier: kAlarmHeadsUpCategory),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
    } catch (_) {}
  }

  /// The phone's alarm sound as a notification: alarm category and audio,
  /// looping (Android's INSISTENT flag) until it is stopped, dismissed, or ten
  /// minutes pass, with a Stop button.
  NotificationDetails _alarmSoundDetails() => NotificationDetails(
        android: AndroidNotificationDetails(
          _alarmSoundChannel.id,
          _alarmSoundChannel.name,
          channelDescription: _alarmSoundChannel.description,
          importance: Importance.max,
          priority: Priority.max,
          icon: '@mipmap/launcher_icon',
          category: AndroidNotificationCategory.alarm,
          sound: const UriAndroidNotificationSound(kPhoneAlarmSoundUri),
          audioAttributesUsage: AudioAttributesUsage.alarm,
          enableVibration: false,
          ongoing: true,
          autoCancel: true,
          timeoutAfter: kAlarmSoundMaxMin * 60 * 1000,
          additionalFlags: Int32List.fromList(const [kFlagInsistent]),
          actions: const [
            AndroidNotificationAction(kAlarmActionStopSound, 'Stop',
                cancelNotification: true, showsUserInterface: false),
          ],
        ),
        // Where there is no system alarm ([PhoneAlarm]): 29 seconds of ringing,
        // which is all iOS lets a notification play.
        iOS: const DarwinNotificationDetails(
          presentSound: true,
          sound: 'locus_alarm.wav',
          categoryIdentifier: _kIosAlarmSound,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      );

  /// Arms the phone's alarm sound for [at]. An exact alarm-clock schedule, so
  /// doze cannot push it minutes late; a phone that has not allowed exact
  /// alarms gets the nearest schedule it allows. Never throws.
  Future<void> scheduleAlarmSound({
    required DateTime at,
    required String title,
    required String body,
    required String payload,
  }) async {
    if (!_maySchedule(idAlarmSound)) return;
    if (await PhoneAlarm.schedule(at, title)) return;
    try {
      if (!await ensurePermission(allowPrompt: false)) return;
    } catch (_) {
      return;
    }
    for (final mode in const [
      AndroidScheduleMode.alarmClock,
      AndroidScheduleMode.inexactAllowWhileIdle,
    ]) {
      try {
        await _plugin.zonedSchedule(
          idAlarmSound,
          title,
          body,
          tz.TZDateTime.from(at, tz.local),
          _alarmSoundDetails(),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: payload,
        );
        return;
      } catch (e) {
        debugPrint('[alarm] phone sound schedule ($mode) failed: $e');
      }
    }
  }

  /// Rings the phone now: the band buzzed early (smart wake, a goal mode)
  /// while the app was there to hear it. Never throws.
  Future<void> showAlarmSoundNow({
    required String title,
    required String body,
    required String payload,
  }) async {
    if (await PhoneAlarm.schedule(
        DateTime.now().add(const Duration(seconds: 1)), title)) {
      return;
    }
    try {
      if (!await ensurePermission(allowPrompt: false)) return;
      await _plugin.show(
          idAlarmSound, title, body, _alarmSoundDetails(), payload: payload);
    } catch (_) {}
  }

  /// The ongoing "Sleeping · since HH:MM" line. Silent, low importance, not
  /// swipeable, no expanded text. Re-posting with the same id updates it in
  /// place. Never throws; does not prompt for permission.
  Future<void> showSleeping({required String since}) async {
    try {
      if (!await ensurePermission(allowPrompt: false)) return;
      await _plugin.show(
        idSleeping,
        'Sleep tracking',
        'Sleeping since $since.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'sleep_status',
            'Sleep in progress',
            channelDescription: 'A quiet line while your sleep is being tracked',
            importance: Importance.low,
            priority: Priority.low,
            icon: '@mipmap/launcher_icon',
            ongoing: true,
            autoCancel: false,
            playSound: false,
            enableVibration: false,
            onlyAlertOnce: true,
            showWhen: false,
            silent: true,
            category: AndroidNotificationCategory.status,
          ),
          // Into the notification list without a banner, a sound or a lit
          // screen: iOS has no line that stays put.
          iOS: DarwinNotificationDetails(
            presentSound: false,
            presentBanner: false,
            interruptionLevel: InterruptionLevel.passive,
          ),
        ),
        payload: kRouteSleep,
      );
    } catch (_) {}
  }

  Future<void> cancel(int id) async {
    if (id == idAlarmSound) await PhoneAlarm.cancel();
    try {
      await _plugin.cancel(id);
    } catch (_) {}
  }

  /// Whether a card with [id] is still showing. False when it cannot tell.
  Future<bool> isShowing(int id) async {
    if (id == idAlarmSound && await PhoneAlarm.ringing()) return true;
    try {
      final active = await _plugin.getActiveNotifications();
      return active.any((n) => n.id == id);
    } catch (_) {
      return false;
    }
  }

  /// Drop every notification this app has scheduled or posted.
  ///
  /// Part of "Delete everything": a scheduled alarm or wind-down reminder that
  /// survives a full reset fires days later, about data that is gone. The
  /// per-id [cancel] cannot reach them, because the ids live in the
  /// preferences the reset is clearing at the same time.
  Future<void> cancelAll() async {
    await PhoneAlarm.cancel();
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
