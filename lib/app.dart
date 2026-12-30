import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'ai/briefing.dart' show BriefingPeriod;
import 'community/community_service.dart';
import 'coach/coach_config.dart';
import 'l10n/app_localizations.dart';
import 'live/live_activity.dart';
import 'notify/notification_service.dart';
import 'notify/tap_router.dart';
import 'state/ai_master.dart';
import 'state/app_state.dart';
import 'state/clock_format.dart';
import 'state/locale_controller.dart';
import 'state/prefs.dart';
import 'telemetry/telemetry_service.dart';
import 'updater/update_service.dart';
import 'widget/widget_service.dart';
import 'ui2/activity/catalogue.dart';
import 'ui2/activity/live.dart';
import 'ui2/onboarding/pairing.dart' show OnboardingBypass;
import 'ui2/onboarding/profile_setup.dart';
import 'ui2/pairing/device_picker.dart';
import 'ui2/onboarding/setup_flow.dart';
import 'ui2/profile/alarm.dart';
import 'ui2/profile/profile.dart';
import 'ui2/profile/settings.dart' show AiButtonSettings;
import 'ui2/community/community.dart' show CommunityScreen;
import 'ui2/screens/add_activity.dart' show openAddActivity;
import 'ui2/screens/ai_briefing.dart';
import 'ui2/screens/app_blocked_screen.dart';
import 'ui2/screens/calm_breathing.dart';
import 'ui2/screens/home_screen.dart';
import 'ui2/screens/journal_compose.dart';
import 'ui2/screens/plus_menu.dart' show PlusChoice, showPlusMenu;
import 'ui2/screens/sick_period.dart' show SickPeriodScreen;
import 'ui2/screens/start_activity.dart' show StartActivityScreen;
import 'ui2/screens/detected_activities.dart';
import 'ui2/screens/screens.dart'
    show
        DayStepsDetail,
        HealthMonitorScreen,
        ReadinessDetail,
        SleepDetail,
        coachReady,
        openCoachSheet;
import 'ui2/screens/health_tab.dart';
import 'ui2/screens/strength_trainer.dart';
import 'ui2/screens/wellness_screen.dart';
import 'ui2/screens/workout_screen.dart';
import 'ui2/ui2.dart';

class OpenStrapApp extends StatefulWidget {
  const OpenStrapApp({super.key});
  @override
  State<OpenStrapApp> createState() => _OpenStrapAppState();
}

/// The root navigator: a password-reset link must open its page over
/// whatever is showing, setup as much as the app.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

class _OpenStrapAppState extends State<OpenStrapApp> with WidgetsBindingObserver {
  bool _resetShowing = false;

  /// A reset link landed: the new-password page, once, over whatever is
  /// showing. Listened for at the root, not in the main shell: the link is
  /// most often tapped from the sign-in page during setup, where no shell
  /// exists, and the app then just reopened on that same page. Checked once
  /// at start too, for a link that cold-launched the app.
  void _resetPassword() {
    if (_resetShowing || !CommunityService.instance.passwordRecovery.value) {
      return;
    }
    final nav = rootNavigatorKey.currentState;
    if (nav == null) return;
    _resetShowing = true;
    unawaited(nav
        .push(MaterialPageRoute<void>(builder: (_) => const NewPasswordScreen()))
        .whenComplete(() => _resetShowing = false));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CommunityService.instance.passwordRecovery.addListener(_resetPassword);
    // Hand the BYOK provider config to AppState (briefing generation + the
    // key-aware AI notification schedule live there).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppState>().attachCoachConfig(context.read<CoachConfig>());

      final app = context.read<AppState>();
      if (app.isPaired) app.openSession();
      _resetPassword();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CommunityService.instance.passwordRecovery.removeListener(_resetPassword);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final app = context.read<AppState>();
    if (state == AppLifecycleState.resumed) {
      // The user may have flipped our notification switch either way in OS
      // Settings while we were backgrounded. Drop the cached authorization
      // decision so the next present/schedule re-reads reality — a denial used
      // to latch for the whole process, silencing every notification and
      // scheduled reminder until a full app restart.
      NotificationService.instance.invalidatePermissionCache();
      // A background relaunch while the phone was locked cannot read the
      // keychain, so the BYOK key can be missing from an otherwise healthy
      // process. Coming to the foreground means the phone is unlocked — take
      // the chance to read it. No-op unless a key is known to exist and is
      // currently unreadable.
      unawaited(context.read<CoachConfig>().refreshKeyOnResume());
      // With no workout running, a workout card still up is a leftover: take
      // it down whenever the app comes back, not only when the card is tapped.
      // One running with no card (started with the phone locked) gets one,
      // which only an iPhone needs.
      unawaited(app
          .maybeFinishFromLiveActivity()
          .then((_) => app.liveReconciled)
          .then((_) async {
        if (app.activeWorkout == null) {
          await LiveActivity.end();
        } else if (Platform.isIOS) {
          app.reassertLiveActivity();
        }
      }));
      unawaited(app.maybeStopBreathingFromLiveActivity());
      unawaited(app.alarmManager.reloadFromStore());
      app.alarmManager.refreshSystemAlarm();
      app.refreshAppStatus(); // re-check OTA + admin banner on every foreground
      app.runCadenceChecks(); // evening wind-down / weekly recap nudges (best-effort)
      // A Siri "start breathing" App Intent may have just foregrounded an
      // already-running process (openAppWhenRun doesn't guarantee a fresh
      // launch) — the constructor-time check alone would miss that case.
      unawaited(app.checkPendingSiriRoute());
      // Backups run on foreground, when due — there is no background scheduler
      // that works on both platforms, and a schedule that claims "daily" while
      // delivering whenever the OS feels like it is worse than one that is
      // honest about when it fires.
      unawaited(app.runBackupIfDue());
      // Re-publish the widget snapshot. `has_data` is decided WHEN THE
      // SNAPSHOT IS WRITTEN (WidgetService.push evaluates isStale there), and
      // the widget process never runs Dart — so a snapshot written while fresh
      // stays `has_data: true` forever, and the staleness rule can only ever
      // fire if something re-evaluates it. Foreground is the one moment we
      // know the app is alive and the numbers may have aged: it is cheap (one
      // repository read) and it is what stops a week-old readiness sitting on
      // a lock screen looking current.
      unawaited(WidgetService.refresh(app.repo));
      if (app.isPaired) app.openSession();
    } else if (state == AppLifecycleState.paused) {
      // Backgrounded: hand the band to the iOS restore path so it can wake-and-drain
      // in the background (no-op on Android, where the foreground service holds it).
      app.pauseForBackground();
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.watch<LocaleController>();
    locale.useForPresentation();
    final twelveHour = !context.watch<ClockFormatController>().resolve24h(
        MediaQuery.alwaysUse24HourFormatOf(context));
    return MaterialApp(
      title: 'Locus',
      navigatorKey: rootNavigatorKey,
      debugShowCheckedModeBanner: false,
      // Dark, always: there is one theme and no appearance setting.
      theme: buildTheme(),
      themeMode: ThemeMode.dark,
      locale: locale.locale, // null = follow the OS locale
      // First, so a 12-hour choice reaches the time pickers (see the delegate).
      localizationsDelegates: [
        ClockMaterialLocalizationsDelegate(twelveHour: twelveHour),
        ...AppLocalizations.localizationsDelegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      // Runs even when `locale:` above has a user override — Flutter still
      // calls this callback, just with [locale.locale] as the sole
      // "device" candidate instead of the real device list, so an override
      // resolves through the same language-match path below and comes back
      // unchanged (LocaleController only ever holds a bare language code
      // that's already in supportedLocales). Flutter's own default
      // resolution falls back to supportedLocales.first when nothing
      // matches — which is whichever language sorts first alphabetically
      // among our .arb files (currently German), not English. Match by
      // language only (none of our locales carry a country/script code)
      // and fall back to English explicitly instead of leaving that to
      // alphabetical luck.
      localeListResolutionCallback: (deviceLocales, supported) {
        for (final deviceLocale in deviceLocales ?? const <Locale>[]) {
          for (final s in supported) {
            if (s.languageCode == deviceLocale.languageCode) return s;
          }
        }
        return const Locale('en');
      },
      builder: (context, child) => _ClockScope(child: child!),
      navigatorObservers: [TelemetryNavigatorObserver()],
      home: const _Gate(),
    );
  }
}

/// Applies the 12/24-hour choice: overrides MediaQuery for time pickers (a
/// 12-hour dial in de/es/fr also needs [ClockMaterialLocalizationsDelegate]),
/// hands the locale's AM/PM text to `formatClock*`, and rebuilds everything
/// below once when either flips, since those context-free helpers can't
/// register a dependency.
class _ClockScope extends StatefulWidget {
  const _ClockScope({required this.child});
  final Widget child;

  @override
  State<_ClockScope> createState() => _ClockScopeState();
}

class _ClockScopeState extends State<_ClockScope> {
  (bool, Locale)? _last;

  @override
  Widget build(BuildContext context) {
    final use24 = context
        .watch<ClockFormatController>()
        .resolve24h(MediaQuery.alwaysUse24HourFormatOf(context));
    bindClockLocalizations(MaterialLocalizations.of(context));
    final now = (use24, Localizations.localeOf(context));
    if (_last != null && _last != now) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        void mark(Element e) {
          e.markNeedsBuild();
          e.visitChildren(mark);
        }

        (context as Element).visitChildren(mark);
      });
    }
    _last = now;
    final q = MediaQuery.of(context);
    return MediaQuery(
      data: q.copyWith(
        alwaysUse24HourFormat: use24,
        // Past 1.3x the dials, tiles and chart labels break (words split,
        // times clip), so the phone's font size is honoured up to there.
        textScaler: q.textScaler.clamp(maxScaleFactor: 1.3),
      ),
      child: widget.child,
    );
  }
}

// ══════════════════ THE ONBOARDING GATE ══════════════════

/// The gate, as a pure function of its inputs. Onboarding order bugs are
/// the ones users hit exactly once and never forgive, so this is testable
/// without a band, a database or a widget tree.
///
/// [AppRoute.pairing] short-circuits before AppState ever looks at the
/// profile, so a skipped pairing falls through to profile setup rather than
/// straight to the shell — we still want the four numbers.
///
/// [onboarded] is the difference between "has never had a band" and "has no
/// band right now". `AppState.route` only knows the second: a user who forgets
/// their strap after months of use goes `isPaired == false` →
/// [AppRoute.pairing], and `pairingSkipped` is false for anyone who actually
/// paired, so they landed in FIRST-RUN onboarding with all their data behind
/// it and "Skip for now" as the only way back. Onboarding happens once.
AppRoute resolveRoute(AppRoute route,
    {required bool pairingSkipped,
    required bool profileSeen,
    bool onboarded = false,
    bool setupRunning = false}) {
  var r = route;
  // First-run setup stays on screen until its last page, even once a band it
  // paired would send the route on.
  if (setupRunning && r != AppRoute.loading && r != AppRoute.failed) {
    return AppRoute.welcome;
  }
  if (onboarded && (r == AppRoute.pairing || r == AppRoute.profile)) {
    return AppRoute.shell;
  }
  if (r == AppRoute.pairing && pairingSkipped) r = AppRoute.profile;
  if (r == AppRoute.profile && profileSeen) return AppRoute.shell;
  return r;
}

/// One-way latch: this install has reached the app itself at least once.
///
/// Kept here rather than on [OnboardingBypass] because it is not a bypass —
/// nothing was skipped. It is the record that onboarding HAPPENED, which is
/// the only thing that distinguishes a lost band from a first run.
const String _kOnboarded = 'onboard.completed';

bool get _onboarded => Prefs.getBool(_kOnboarded, false);
void _markOnboarded() {
  if (!_onboarded) Prefs.setBool(_kOnboarded, true);
}

/// Telemetry-only: the last AppRoute we logged, so the gate's build (which
/// also re-runs on a plain theme flip) doesn't double-log.
AppRoute? _telemetryLastRoute;

class _Gate extends StatelessWidget {
  const _Gate();

  @override
  Widget build(BuildContext context) {
    // SELECT, not watch: rebuild only when the ROUTE actually changes (rare) —
    // not on every ~1 Hz AppState tick (live HR, log lines). Watching the whole
    // AppState here used to repaint the entire home stack every second, which
    // starved the background BLE connection on long idle stretches.
    final raw = context.select<AppState, AppRoute>((a) => a.route);
    return ValueListenableBuilder<int>(
      valueListenable: OnboardingBypass.revision,
      builder: (context, _, _) {
        final route = resolveRoute(raw,
            pairingSkipped: OnboardingBypass.pairingSkipped,
            profileSeen: OnboardingBypass.profileSeen,
            onboarded: _onboarded,
            setupRunning: SetupFlow.running);
        if (route != _telemetryLastRoute) {
          _telemetryLastRoute = route;
          TelemetryService.instance.setContext('app_route', route.name);
          TelemetryService.instance.breadcrumb('route: ${route.name}');
        }
        final Widget resolved = switch (route) {
          // Plain background for the instant AppState is still initializing.
          AppRoute.loading => const _Loading(),
          AppRoute.failed => const PageColumn(child: _InitFailed()),
          AppRoute.welcome => const PageColumn(child: SetupFlow()),
          AppRoute.pairing => PageColumn(
              child: DevicePickerScreen(
                  onSkip: () =>
                      OnboardingBypass.mark(OnboardingBypass.kPairing))),
          AppRoute.profile => PageColumn(
              child: ProfileSetupScreen(
                  onDone: () =>
                      OnboardingBypass.mark(OnboardingBypass.kProfile))),
          AppRoute.shell => const _Shell(),
        };
        // No logo cover: the app opens straight on its page; while init runs
        // (AppState needs the database) the plain background shows.
        return resolved;
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(backgroundColor: p.bg);
  }
}

/// Start-up threw. The one screen whose job is to not be a spinner.
///
/// It names the failure with the actual message rather than a friendlier guess,
/// says the data is still on the device (it is — nothing here deletes, and an
/// unopenable database rebuilds itself in `LocalDb`), and offers the retry.
class _InitFailed extends StatelessWidget {
  const _InitFailed();
  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final app = c.watch<AppState>();
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(S.x6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Locus could not start',
                    style: F.t2.copyWith(color: p.ink)),
                const SizedBox(height: S.x2),
                Text(
                  'Your data is still on this device — nothing was deleted. '
                  'This is a start-up step failing, and it will fail the same '
                  'way each launch until it is fixed.',
                  style: F.body.copyWith(color: p.ink2, height: 1.5),
                ),
                const SizedBox(height: S.x4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(S.x3),
                  decoration: BoxDecoration(
                    color: p.card2,
                    borderRadius: R.rMd,
                  ),
                  child: SelectableText(
                    app.initError ?? 'No error was recorded.',
                    style: F.cap.copyWith(color: p.ink2),
                  ),
                ),
                const SizedBox(height: S.x6),
                BigButton('Try again',
                    icon: LucideIcons.refreshCw, onTap: app.retryInit),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ══════════════════ THE SHELL ══════════════════

/// A notification's tab index → the domain that now owns that content.
///
/// The indices come from `tap_router.dart`, which still speaks the original
/// five-tab vocabulary (Today · Sleep · Heart · Body · Workouts). Sleep and
/// workouts are deep dives behind Home's dials now; Heart and Body live in
/// Health. Payloads from older builds keep working, which is the whole point —
/// a notification is scheduled days before it is tapped.
ShellDomain domainForTab(int tab) => switch (tab) {
      1 => ShellDomain.strength,
      2 || 3 => ShellDomain.health,
      _ => ShellDomain.today,
    };

/// A deep-link sub-screen route → the domain it belongs to.
///
/// Every `kRoute*` in `tap_router.dart` is here, and unknown routes fall back
/// to Today rather than crashing a cold launch on a payload from an older
/// build.
ShellDomain domainForRoute(String route) => switch (routePath(route)) {
      kRouteAiMorning || kRouteAiEvening => ShellDomain.today,
      kRouteJournalCompose || kRouteBreathing || kRouteMeds =>
        ShellDomain.today,
      kRouteWater => ShellDomain.today,
      kRouteMovement ||
      kRouteRecovery ||
      kRouteSteps ||
      kRouteDetectedActivities ||
      kRouteWorkoutOngoing ||
      kRouteWorkoutSuggestion =>
        ShellDomain.today,
      kRouteWorkoutIdle => ShellDomain.today,
      kRouteProfile => ShellDomain.more,
      kRouteAlarm => ShellDomain.today,
      _ => ShellDomain.today,
    };

// `/profile` and `/recap` are declared in `tap_router.dart` alongside every
// other deep link. They used to be private literals here, which is exactly why
// both landed on Home: absent from tap_router's table, they produced no screen
// request, so the shell fell back to the tab index and never consulted
// [domainForRoute] at all.

/// The focused screen a deep link pushes on top of its domain, when one
/// exists. Null means the domain itself is the destination.
///
/// `/workouts/suggestion` used to be in that list, and it was the one route
/// where the fallback was a broken promise: "Tap to log it" landed on the
/// plain Workouts tab, because the screen that could log it was deleted with
/// `lib/ui/workouts/` and nothing read `workout_suggestions`. There is a
/// destination again, and confirming on it writes a real session.
///
/// `/ai/*` used to be in that list too. It now lands on the briefing itself,
/// which also carries the exact snapshot that was sent to produce it.
Widget? screenForRoute(String route) => switch (routePath(route)) {
      kRouteAiMorning =>
        const AiBriefingScreen(period: BriefingPeriod.morning),
      kRouteAiEvening =>
        const AiBriefingScreen(period: BriefingPeriod.evening),
      kRouteJournalCompose => const JournalCompose(),
      // The journal with the water row on it, chosen or not: one tap on + logs
      // the glass the reminder asked about.
      kRouteWater => const JournalCompose(ask: 'water_ml'),
      kRouteBreathing => const CalmBreathing(),
      kRouteAppBlock => AppBlockedScreen(
          package: Uri.tryParse(route)?.queryParameters['pkg'] ?? '',
          name: Uri.tryParse(route)?.queryParameters['name'] ?? 'This app'),
      // The medication reminder lands on the checklist itself: Wellness is a
      // pushed page now, so the sub-tab is a constructor argument.
      kRouteMeds => const WellnessScreen(initialTab: WellnessScreen.medsTab),
      // A detected workout goes straight to naming it; a nap to its yes or
      // no. PUSHED by `_consume`, so every tap builds a fresh one and the id
      // reaches it.
      kRouteDetectedActivities =>
        Uri.tryParse(route)?.queryParameters['kind'] == 'workout'
            ? IdentifyActivityScreen(focusId: routeId(route))
            : DetectedActivitiesScreen(focusId: routeId(route)),
      kRouteWorkoutSuggestion => IdentifyActivityScreen(focusId: routeId(route)),
      // The bout is still going: the offer to track it live (the button on
      // the notification itself arrives with `track=1` and starts it).
      kRouteWorkoutOngoing => OngoingWorkoutScreen(
          focusId: routeId(route),
          autoTrack: Uri.tryParse(route)?.queryParameters['track'] == '1'),
      // Battery, band and sources all live behind this one.
      kRouteProfile => const ProfileHome(),
      // The alarm safety notifications land where either can actually be
      // fixed — the schedule itself.
      kRouteAlarm => const AlarmScreen(),
      kRouteRecovery => const ReadinessDetail(),
      kRouteSteps || kRouteMovement => const DayStepsDetail(),
      kRouteHealth => const HealthMonitorScreen(),
      kRouteSleep => const SleepDetail(),
      _ => null,
    };

class _Shell extends StatefulWidget {
  const _Shell();
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> with WidgetsBindingObserver {
  /// A launch always opens on Home: the tab is not kept once the app is
  /// closed, so it never reopens on a screen from the last time.
  ShellDomain _domain = ShellDomain.today;

  /// AppShell owns its own selection and takes only an `initial`, so a
  /// programmatic jump re-keys it.
  // ponytail: re-keying rebuilds the tab stack, so a deep link loses the
  // scroll position of whatever tab was open. Deep links are rare and arrive
  // from outside the app; give AppShell an external controller if that ever
  // stops being true.
  int _rev = 0;

  AppState? _app;

  @override
  void initState() {
    super.initState();
    // A tapped notification asks for a tab via AppState.navRequest. Jump there,
    // then clear the request so it isn't replayed on rebuild.
    _app = context.read<AppState>();
    _app!.navRequest.addListener(_consumeSoon);
    _app!.screenRequest.addListener(_consumeSoon);
    _app!.relaunch.addListener(_startOver);
    // Cold launch from a tapped notification: the route may already be set
    // before this shell mounted (so the listener never fired). Consume it once
    // attached.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Reaching the shell IS the end of onboarding. Latched here rather than
      // at the pairing screen because an install that upgraded into this build
      // never saw one.
      _markOnboarded();
      _consume();
      // After an install this is the new build's first act: the downloaded APK
      // is no longer needed. Then look for a newer one.
      unawaited(UpdateService.instance.cleanupInstalled());
      UpdateService.instance.checkOnStartup(context);
      // Once: a phone with live alerts off for Locus is offered the switch.
      unawaited(maybeAskLiveAlerts(context));
    });
    // Android mostly brings the app back rather than launching it again, so
    // the launch check alone almost never ran. Look again on every return.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      UpdateService.instance.checkOnStartup(context);
    }
  }

  /// Reopened after being swiped away: a fresh Home, with nothing open over it
  /// and no tab, day or scroll position left from before.
  void _startOver() {
    if (!mounted) return;
    homeDayRequest.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() {
      _domain = ShellDomain.today;
      _rev++;
    });
  }

  bool _pending = false;

  /// Both requests come from ONE tap and are written one after the other, so
  /// whichever listener fires second used to win — and which one that is
  /// inverts between a warm tap (screen, then nav) and a cold launch (the
  /// post-frame callback, in whatever order it reads them). A `/breathing`
  /// notification therefore landed on Wellness or on Home depending on
  /// whether the app happened to be running. Read the pair together, once
  /// both have landed.
  void _consumeSoon() {
    if (_pending) return;
    _pending = true;
    scheduleMicrotask(() {
      _pending = false;
      _consume();
    });
  }

  void _consume() {
    final app = _app;
    // Leave the request standing if there is no shell to act on it — the next
    // one consumes it in its post-frame callback rather than finding it eaten.
    if (app == null || !mounted) return;
    final s = app.screenRequest.value;
    final tab = app.navRequest.value;
    app.screenRequest.value = null;
    app.navRequest.value = -1;
    if ((s == null || s.isEmpty) && tab < 0) return;
    final toSession = s != null && routePath(s) == kRouteWorkoutIdle;
    final wantsEnd =
        toSession && Uri.tryParse(s)?.queryParameters['end'] == '1';
    // The live card with no workout behind it: a leftover from a process
    // that died. Clear it rather than land on Home with no way to stop it.
    if (toSession && app.activeWorkout == null) {
      unawaited(_clearIfOrphan(app, s));
      return;
    }
    // The End button: the live screen asks, then finishes the usual way.
    if (wantsEnd) LiveShellState.endRequested.value = true;
    // Already on the live screen: popping it to push it again loses its place.
    if (toSession && LiveShellState.showing > 0) return;
    // Back to the shell first: a tap while another screen is open used to
    // switch the tab underneath it, and nothing visible changed.
    Navigator.of(context).popUntil((r) => r.isFirst);
    // A screen route carries its own domain; the tab index alongside it is
    // the base the payload was built with, not a second destination.
    if (s != null && s.isNotEmpty) {
      _go(domainForRoute(s));
      if (toSession) unawaited(_resumeLiveSession(context));
      final screen = screenForRoute(s);
      if (screen != null) {
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen));
      }
      return;
    }
    if (tab >= 0) _go(domainForTab(tab));
  }

  /// A cold start from the card may land before a killed run's workout is
  /// resumed: wait for that, then either open it (ask again) or clear the
  /// card that has nothing behind it.
  Future<void> _clearIfOrphan(AppState app, String route) async {
    await app.liveReconciled;
    if (!mounted) return;
    if (app.activeWorkout != null) {
      app.screenRequest.value = route;
      return;
    }
    unawaited(LiveActivity.end());
    LiveDraft.clear();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        content: Text('No workout is running. The notification is cleared.')));
  }

  void _go(ShellDomain d) {
    if (d == _domain) return;
    setState(() {
      _domain = d;
      _rev++;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _app?.navRequest.removeListener(_consumeSoon);
    _app?.screenRequest.removeListener(_consumeSoon);
    _app?.relaunch.removeListener(_startOver);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // SELECT, not watch: a bool that flips twice a workout, not the ~1 Hz
    // AppState tick.
    final live = context.select<AppState, bool>((a) => a.activeWorkout != null);
    // The AI switch in settings takes the coach button away (or brings it
    // back) at once.
    return ValueListenableBuilder<int>(
      valueListenable: AiMaster.changed,
      builder: (context, _, _) => AppShell(
        key: ValueKey(_rev),
        initial: _domain,
        banner: live ? const _LiveSessionBar() : null,
        onSelect: (d) => _domain = d,
        onActionAt: (c, at) async {
          final pick = await showPlusMenu(
            c,
            at,
            centerOnAnchor: true,
            closeButton: Builder(
              builder: (d) => Pressable(
                onTap: () => Navigator.of(d).pop(),
                semanticLabel: 'Close the menu',
                child: Center(
                  child: Container(
                    width: S.x10,
                    height: S.x10,
                    decoration: const BoxDecoration(
                      color: C.char,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(LucideIcons.xBold,
                        size: I.lg, color: C.white),
                  ),
                ),
              ),
            ),
          );
          if (pick == null || !c.mounted) return;
          switch (pick) {
            case PlusChoice.start:
              go(c, const StartActivityScreen());
            case PlusChoice.add:
              await openAddActivity(c);
            case PlusChoice.strength:
              go(c, const StrengthTrainerScreen());
            case PlusChoice.journal:
              go(c, const JournalCompose());
            case PlusChoice.sick:
              go(c, const SickPeriodScreen());
          }
        },
        // The floating coach button, once there is a model to ask.
        onAi: coachReady(context) ? openCoachSheet : null,
        onAiHold: (c) => Navigator.of(c).push(MaterialPageRoute<void>(
            builder: (_) => const AiButtonSettings())),
        builder: (c, d) => switch (d) {
          ShellDomain.today => const HomeScreen(),
          ShellDomain.strength => const StrengthTrainerScreen(tabMode: true),
          ShellDomain.health => const HealthTab(),
          ShellDomain.more => const ProfileHome(tab: true),
          ShellDomain.community => const CommunityScreen(tab: true),
        },
      ),
    );
  }
}

/// Opens the live screen of the running session; nothing when there is none.
Future<void> _resumeLiveSession(BuildContext c) async {
  final app = c.read<AppState>();
  final draft = LiveDraft.current;
  final a = _LiveSessionBar._activityFor(app);
  if (a == null) return;
  final nav = Navigator.of(c);
  // The lifter's previous and best. Absent renders as "First time on this
  // lift", which would be a false claim on a resumed session.
  final history = await loadSetHistory();
  await nav.push(MaterialPageRoute<void>(
    builder: (_) => liveFor(a,
        private: draft?.private ?? false,
        weightKg: draft?.weightKg,
        host: activityHost(app, history: history)),
  ));
}

/// The way back into a session that is running while its screen is not on
/// screen — minimised, or left behind when the app was killed and relaunched.
///
/// Without it, leaving the live screen orphaned the session: `activeWorkout`
/// stayed open, every later workout was refused, and the only control that
/// could end it was the iOS Live Activity's Finish button. Android had
/// nothing at all.
///
/// No clock: the elapsed time would be stale the moment it was painted, and a
/// per-second rebuild of the whole shell to keep one number honest is not a
/// trade worth making. The number is on the screen this taps through to.
class _LiveSessionBar extends StatelessWidget {
  const _LiveSessionBar();

  /// The activity behind the open session.
  ///
  /// The draft FIRST (it carries the private flag and the entered weight), but
  /// `activeWorkout.type` as the fallback — a session started by the gesture
  /// path creates no draft, and neither does one rehydrated from a `sessions`
  /// row after a crash. Keying on the draft alone meant both of those left the
  /// workout open with no way to reach or end it, and `startWorkout` refuses
  /// every later workout while one is open.
  static Activity? _activityFor(AppState app) => activityByName(
      LiveDraft.current?.activityKey ?? app.activeWorkout?.type);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final app = c.read<AppState>();
    final a = _activityFor(app);
    // A session the app is holding but this build cannot draw — an older
    // build's type key, say. Never nothing: the bar is the ONLY control that
    // can end an open session, and hiding it left the workout open forever
    // with every later one refused. Offer the one action that is certainly
    // right rather than a button that opens the wrong screen.
    if (a == null) {
      // No ground of its own: the shell floats this inside a Glass pill.
      return Pressable(
          semanticLabel: 'Finish the session that is still running',
          onTap: () => app.stopWorkout(),
          child: Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
            child: Row(children: [
              Expanded(
                child: Text('Session running — tap to finish',
                    style: F.body.copyWith(color: p.ink)),
              ),
              Icon(LucideIcons.square, size: 18, color: p.ink3),
            ]),
          ),
      );
    }
    return Pressable(
        semanticLabel: 'Back to your ${a.name.toLowerCase()} session',
        onTap: () => _resumeLiveSession(c),
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: S.x4, vertical: S.x3),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration:
                  BoxDecoration(color: p.wash(a.color), borderRadius: R.rSm),
              child: Icon(a.icon, size: 16, color: p.on(a.color)),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.name,
                        style: F.body.copyWith(
                            color: p.ink, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    Text('Session running',
                        style: F.over.copyWith(color: p.ink3)),
                  ]),
            ),
            Icon(LucideIcons.chevronUp, size: 20, color: p.ink3),
          ]),
        ),
    );
  }
}
