// HOME — decision-oriented. "What matters today?"
//
// Three rings that decide the day — what the night gave back, what the day has
// cost, what the night was made of — three signals worth a glance under them,
// and the small set of things the app can honestly say are worth doing.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../compute/day_streak.dart' show loadDayStreak;
import '../profile/profile.dart' show ProfileAvatar;
import '../profile/streak_milestone.dart' show celebrateStreak;
import '../../compute/profile.dart' show Profile;
import '../../compute/whoop_age.dart' show whoopVo2Target;
import '../../data/day_label.dart'
    show dayLabelBefore, dayLabelOf, localDayStartSec, todayLabel;
import '../../data/db.dart' show DbRebuild, LocalDb;
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../models/metric.dart';
import '../../state/app_state.dart';
import '../../state/prefs.dart';
import '../../state/units_controller.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../activity/day_strain.dart' show DayStrainDetail;
import '../profile/alarm.dart'
    show
        AlarmArmState,
        alarmArmOf;
import '../../models/activity_suggestion.dart';
import '../profile/wearable_numbers.dart'
    show WearableCells, kHomeWearableRows;
import '../ui2.dart';
import '../../ai/briefing.dart' show BriefingPeriod, currentBriefingPeriod;
import 'add_activity.dart' show openAddActivity, saveRestWindow;
import 'log_workout.dart' show appOf;
import 'time_in_bed_sheet.dart' show openTimeInBed;
import 'window_editor.dart' show WindowKind;
import 'calibration.dart' show Calibration, CalibrationCard;
import 'home/home_calibrating.dart' show HomeStressCard, PersonalizingCard;
import 'home/home_get_started.dart' show GetStartedSection;
import 'home/home_journal.dart' show HomeJournal;
import 'home/illness_card.dart' show IllnessHomeCard;
import '../../compute/stood_out.dart';
import '../plans/plan_home_card.dart' show HomeMyPlan;
import '../../state/ai_master.dart';
import 'coach.dart' show coachReady, coachReadyNow, openCoachSheet;
import 'coach_workout.dart' show TodayPlanCard;
import '../../coach/workout_plan.dart';
import '../activity/catalogue.dart' show activityByName;
import 'day_heart.dart';
import 'detected_activities.dart';
import 'health_monitor.dart'
    show HealthGlance, healthGlanceOf;
import '../../compute/energy_reserve.dart';
import '../../data/day_naps.dart';
import 'home/home_energy.dart';
import 'home/home_card_deck.dart';
import 'home/home_news_card.dart';
import 'home/battery_watch.dart' show BatteryWatch;
import 'home/home_connect.dart';
import 'home/home_cards.dart';
import 'home/home_insights.dart';
import 'behavior_insights.dart' show BehaviorInsightsData, BehaviorInsightsScreen;
import '../../compute/insights_unlocked.dart';
import 'home/home_daily_cards.dart';
import 'home/home_healthspan.dart' show healthspanCard;
import 'home/home_hidden.dart';
import 'home/home_weekly_story.dart' show weeklyStoryCard;
import 'home/day_recap.dart';
import 'home/home_dashboard_edit.dart';
import 'home/home_data.dart';
import 'home/home_dials.dart';
import 'home/home_header.dart';
import 'home/home_my_day.dart';
import 'home/home_rings.dart';
import 'home/home_skeleton.dart' show HomeSkeleton;
import '../../import/strava_share.dart' show StravaShare;
import 'home/home_tonights_sleep.dart';
import 'journal_compose.dart';
import 'nap_detail.dart' show NapDetailScreen;
import 'plus_menu.dart';
import 'readiness_detail.dart';
import 'recovery_calendar.dart' show openRecoveryCalendar;
import 'sleep_detail.dart';
import 'sleep_planner.dart'
    show
        alarmItemsOf,
        armedWakeMin,
        firstAlarmWakeMin,
        plannedBedMin,
        plannedWakeMin;
import 'start_activity.dart';
import 'strain_recovery_card.dart';
import 'strength_trainer.dart';
import 'sick_period.dart' show SickPeriodScreen;
import 'stress_monitor.dart';
import 'compare_metrics.dart';
import 'trend_view.dart';
import 'workout_detail.dart';
import 'health_tab.dart' show HealthTabData;

// Re-export submodules for clean public API and test compatibility.
export 'home/home_card_deck.dart';
export 'home/home_cards.dart';
export 'home/home_daily_cards.dart';
export 'home/home_dashboard_edit.dart';
export 'home/home_data.dart';
export 'home/home_dials.dart';
export 'home/home_header.dart';
export 'home/home_monitors.dart';
export 'home/home_my_day.dart';
export 'home/home_rings.dart';
export 'home/home_tonights_sleep.dart';

// Aliases for private names used throughout Home widgets.
typedef _Dials = HomeDials;
typedef _SectionHead = HomeSectionHead;
typedef _MyDay = HomeMyDay;
typedef _TonightsSleep = HomeTonightsSleep;
typedef _DeviceStatus = HomeDeviceStatus;

// ═══════════════════ shared plumbing ═══════════════════

/// Page padding. Tab roots replace the bottom with `S.navClear(context)`.
const pad = EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x16 + S.x8);

/// Push a detail screen.
void go(BuildContext c, Widget w) => Navigator.of(c)
    .push(themedRoute((_) => w,
        name: w.runtimeType.toString(), wide: w is DayHeartScreen));

/// The repo, or null when there is no AppState above us.
LocalRepository? repoOf(BuildContext c) {
  try {
    return c.read<AppState>().repo;
  } catch (_) {
    return null;
  }
}

/// The user's unit system, or null in a golden.
UnitsController? unitsOf(BuildContext c) {
  try {
    return c.watch<UnitsController>();
  } catch (_) {
    return null;
  }
}

/// The band-sync trigger, or null when there is no AppState above us.
VoidCallback? syncOf(BuildContext c) {
  try {
    final app = c.read<AppState>();
    return app.syncNow;
  } catch (_) {
    return null;
  }
}

/// Whether a band or any other device is paired; false with no AppState
/// above us (a golden), which reads as a first run.
bool anyDeviceOf(BuildContext c) {
  try {
    final app = c.read<AppState>();
    return app.isPaired || app.sensors.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Whether the database had to be rebuilt to start this launch.
DbRebuild? dbRebuiltOf(BuildContext c) {
  try {
    return c.read<AppState>().dbRebuild;
  } catch (_) {
    return null;
  }
}

/// The armed alarm and its state, or null when absent.
(DateTime?, AlarmArmState)? alarmArmOfContext(BuildContext c) {
  try {
    return c.select<AppState, (DateTime?, AlarmArmState)>(alarmArmOf);
  } catch (_) {
    return null;
  }
}

/// Whether a live workout is open, or false in a golden.
bool workoutLiveOf(BuildContext c) {
  try {
    return c.select<AppState, bool>((a) => a.activeWorkout != null);
  } catch (_) {
    return false;
  }
}

// ═══════════════════ the screen ═══════════════════

/// A day for Home to show, asked for by another screen (a report's best and
/// worst day). Home takes it and clears it; see [openDayOnHome].
final homeDayRequest = ValueNotifier<String?>(null);

/// Back to the Home tab, showing [day] as its pager would.
void openDayOnHome(BuildContext c, String day) {
  homeDayRequest.value = day;
  final app = c.read<AppState?>();
  if (app != null) {
    // Tab 0 is Home; the shell pops to itself and switches.
    app.navRequest.value = 0;
  } else {
    Navigator.of(c).popUntil((r) => r.isFirst);
  }
}

class HomeScreen extends StatefulWidget {
  final HomeData? data;
  final int? hour;
  final bool? workoutLive;
  final DateTime? now;
  final Map<String, dynamic>? night;
  final List<Map<String, dynamic>>? sessions;
  final Map<String, List<ChartPoint>>? charts;

  const HomeScreen(
      {super.key,
      this.data,
      this.hour,
      this.workoutLive,
      this.now,
      this.night,
      this.sessions,
      this.charts});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// Today's Home as last read, kept for the life of the process: a Home built
/// again (a tab switch re-keys the shell) opens drawn from it and refreshes
/// in place, instead of starting from a skeleton and re-reading every series.
class _HomeSnap {
  /// The store it was read from: another store (a test, a restored backup)
  /// never opens on it.
  final Object repo;
  final String day;
  final HomeData d;
  final List<String> days;
  final Map<String, dynamic> night;
  final List<Map<String, dynamic>> sessions, naps;
  final List<ActivitySuggestion> detected;
  final Map<String, Map<String, double>> daily;
  final Map<String, List<Map<String, double>>> layers;
  final Map<String, ({double bed, double wake})>? spans;
  final TrendLoader? loader;
  final List<DailyCard> cards;
  final EnergyReserve? energy;
  final int energyMidnight;
  final double? vo2Target;
  final String? firstDay;
  final HealthGlance? health;
  final StressMonitorData? stress;
  final List<String> insightTitles;
  const _HomeSnap(
      this.repo,
      this.day,
      this.d,
      this.days,
      this.night,
      this.sessions,
      this.naps,
      this.detected,
      this.daily,
      this.layers,
      this.spans,
      this.loader,
      this.cards,
      this.energy,
      this.energyMidnight,
      this.vo2Target,
      this.firstDay,
      this.health,
      this.stress,
      this.insightTitles);

  static _HomeSnap? last;
}

class _HomeScreenState extends State<HomeScreen> with RevisionReload {
  HomeData? _d;
  bool _loading = true;

  /// True from the first paint of the dials until the first read of everything
  /// under them (cards, My Day, the dashboard) lands. Only the first load: a
  /// later reload keeps what is shown, so nothing blinks away on every sync.
  bool _extrasPending = true;
  String? _day;
  List<String> _days = const [];
  bool _failed = false;
  bool _syncTapped = false;
  Timer? _syncTapTimer;

  final _scroll = ScrollController();
  final _stackKey = GlobalKey();
  final _dialKeys = {for (final k in kDialOrder) k: GlobalKey()};
  final _dialRest = <HomeRingKind, (Offset, double)>{};

  /// Where each dial rests, in scroll-content coordinates. Measured AFTER a
  /// frame (layout and offset agree then) — on every home build and after
  /// every scroll frame — and kept when a dial is scrolled out of the list:
  /// dropping it snapped the flying rings straight into the bar, and
  /// measuring only on a home build left them starting from where the dials
  /// sat before a card above them loaded. Both read as a jumpy fold.
  void _measureDials() {
    _measureQueued = false;
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (!mounted || stack == null || !stack.attached) return;
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    var moved = false;
    for (final k in kDialOrder) {
      final rb = _dialKeys[k]!.currentContext?.findRenderObject() as RenderBox?;
      if (rb == null || !rb.attached || !rb.hasSize) continue;
      final top = stack.globalToLocal(rb.localToGlobal(Offset.zero));
      final rest = (
        Offset(top.dx + rb.size.width / 2, top.dy + rb.size.height / 2 + offset),
        rb.size.width,
      );
      final was = _dialRest[k];
      if (was == null ||
          (was.$1 - rest.$1).distance > .5 ||
          (was.$2 - rest.$2).abs() > .5) {
        moved = true;
      }
      _dialRest[k] = rest;
    }
    // The fold is drawn from these; a changed rest must redraw it now.
    if (moved && _scroll.hasClients && _scroll.offset > .5) setState(() {});
  }

  bool _measureQueued = false;

  void _queueMeasure() {
    if (_measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureDials());
  }

  static const _tapGrace = Duration(seconds: 20);

  void _tapSync(VoidCallback sync) {
    sync();
    setState(() => _syncTapped = true);
    _syncTapTimer?.cancel();
    _syncTapTimer = Timer(_tapGrace, () {
      if (mounted) setState(() => _syncTapped = false);
    });
  }

  @override
  void dispose() {
    homeDayRequest.removeListener(_dayAsked);
    _syncTapTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  String? _takeAsked() {
    final d = homeDayRequest.value;
    if (d != null) homeDayRequest.value = null;
    return d;
  }

  /// Taken after the frame, and only while still mounted: switching tabs from
  /// code re-keys the shell, and the Home being replaced must not eat the
  /// request the new one opens on.
  void _dayAsked() {
    if (homeDayRequest.value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final d = _takeAsked();
      if (d != null) _goDay(d);
    });
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_queueMeasure);
    if (widget.data != null) {
      _d = widget.data;
      _night = widget.night ?? const {};
      _sessions = widget.sessions ?? const [];
      _daily = {
        for (final e in (widget.charts ?? const <String, List<ChartPoint>>{}).entries)
          e.key: {
            for (final p in e.value)
              dayLabelOf(DateTime.fromMillisecondsSinceEpoch(p.t * 1000)): p.v,
          },
      };
      _loading = false;
      _extrasPending = false;
      return;
    }
    _day = _takeAsked();
    _restoreSnap();
    homeDayRequest.addListener(_dayAsked);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// Opens on today's last read, when there is one from today.
  void _restoreSnap() {
    final snap = _HomeSnap.last;
    if (snap == null || _day != null || snap.day != todayLabel()) return;
    Object? repo;
    try {
      repo = repoOf(context);
    } catch (_) {}
    if (repo == null || !identical(repo, snap.repo)) return;
    _d = snap.d;
    _days = snap.days;
    _night = snap.night;
    _sessions = snap.sessions;
    _naps = snap.naps;
    _detected = snap.detected;
    _daily = snap.daily;
    _layers = snap.layers;
    _spans = snap.spans;
    _loader = snap.loader;
    _cards = snap.cards;
    _energy = snap.energy;
    _energyMidnight = snap.energyMidnight;
    _vo2Target = snap.vo2Target;
    _firstDay = snap.firstDay;
    _health = snap.health;
    _stress = snap.stress;
    _insightTitles = snap.insightTitles;
    _loading = false;
    _extrasPending = false;
  }

  void _keepSnap() {
    final d = _d;
    final today = todayLabel();
    if (d == null || (_day != null && _day != today)) return;
    if ((d.dayId ?? today) != today) return;
    Object? repo;
    try {
      repo = repoOf(context);
    } catch (_) {}
    if (repo == null) return;
    _HomeSnap.last = _HomeSnap(
        repo,
        today,
        d,
        _days,
        _night,
        _sessions,
        _naps,
        _detected,
        _daily,
        _layers,
        _spans,
        _loader,
        _cards,
        _energy,
        _energyMidnight,
        _vo2Target,
        _firstDay,
        _health,
        _stress,
        _insightTitles);
  }

  @override
  bool get revisionReloads => widget.data == null;

  @override
  void reload() => _load();

  /// One read at a time: a tap on the day arrows while a read runs asks for
  /// the next one to start when it ends, instead of piling a read on top of it
  /// (the screen only ever shows the newest). [fresh] false is a day switch:
  /// the series every card draws (all days at once) are kept, and only what
  /// belongs to the day is read.
  bool _busy = false, _again = false, _againFresh = false;

  Future<void> _load({bool fresh = true}) async {
    if (_busy) {
      _again = true;
      _againFresh = _againFresh || fresh;
      return;
    }
    _busy = true;
    try {
      await _loadOnce(fresh);
    } finally {
      _busy = false;
      if (_again && mounted) {
        final again = _againFresh;
        _again = _againFresh = false;
        unawaited(_load(fresh: again));
      }
    }
  }

  Future<void> _loadOnce(bool fresh) async {
    final repo = repoOf(context);
    if (repo == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final t = beginRead(#home);
    try {
      final day = _day;
      final l = AppLocalizations.of(context);
      final reuse = !fresh && _loader != null && _days.isNotEmpty;
      // The day's figures and the list of days are independent reads: started
      // together, so neither waits behind the other.
      final loading = day == null || day == todayLabel()
          ? HomeData.load(repo, l)
          : HomeData.loadForDay(repo, day, l);
      final daysRead = reuse ? Future.value(_days) : repo.availableDays();
      // If the first read throws, the second's failure has no one waiting.
      daysRead.ignore();
      var d = await loading;
      // Just past midnight, before the new night is in: last night's sleep
      // and recovery stay on the dials instead of every dial going empty.
      if ((day == null || day == todayLabel()) &&
          HomeData.carriesLastNight(d, DateTime.now())) {
        final yDay = dayLabelBefore(todayLabel(), 1);
        if (yDay != null) {
          try {
            final y = await HomeData.loadForDay(repo, yDay, l);
            if (y.sleepMin.value != null || y.readiness.value != null) {
              d = d.withLastNight(y, yDay);
            }
          } catch (_) {}
        }
      }
      final days = await daysRead;
      // The very first read of a cold start: the three dials (and what sits
      // above them) are all that is on screen, so they are shown the moment
      // they are read, instead of after every dashboard series under them has
      // loaded too (about three seconds of "--"). Later reads, and a switch
      // of day, keep what is on screen until all of it is ready, so yesterday's
      // sessions are never under today's dials.
      if (_d == null && stillNewest(#home, t)) {
        setState(() => (_d = d, _days = days, _loading = false, _failed = false));
      }
      unawaited(_loadStreak(repo));
      await _loadExtras(repo, d, reuse: reuse);
      if (stillNewest(#home, t)) {
        setState(() => (
              _d = d,
              _days = days,
              _loading = false,
              _failed = false,
              _extrasPending = false
            ));
        _keepSnap();
        // The Health tab, loaded while Home is read, so it opens filled.
        unawaited(HealthTabData.prefetch(repo));
        // Strava's new activities, when import is on (at most every 6 h).
        unawaited(StravaShare.autoImport());
      }
    } catch (_) {
      if (stillNewest(#home, t)) {
        setState(() => (_loading = false, _failed = true, _extrasPending = false));
      }
    }
  }

  Future<void> _openCalendar(BuildContext c, String cur) async {
    final today = todayLabel(widget.now);
    final day = await openRecoveryCalendar(c,
        today: today,
        selected: cur,
        recovery: _daily['recovery'] ?? const {},
        days: {..._days, today});
    if (day != null && mounted) _goDay(day);
  }

  void _goDay(String day) {
    setState(() {
      _day = day;
      _loading = true;
    });
    _load(fresh: false);
  }

  Widget? _phaseStatusCard(BuildContext c, AppLocalizations? l,
      {bool sleepComputed = false, bool firstRun = true}) {
    final syncing = syncingNowOf(c);
    final deriving = derivingOf(c);
    if ((syncing || deriving) && _syncTapped) {
      _syncTapped = false;
      _syncTapTimer?.cancel();
    }
    if (!deriving && !syncing && !_syncTapped) return null;
    if (!syncing && _syncTapped) {
      _syncTapped = false;
      _syncTapTimer?.cancel();
    }
    final spinner = SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(strokeWidth: 2, color: P.of(c).ink3),
    );

    if (deriving && !sleepComputed && firstRun) {
      return StatusCard(
        l?.homeAnalyzingTitle ?? 'Crunching last night\'s numbers',
        l?.homeAnalyzingBody ?? 'The data is in — sleep, recovery and strain '
            'are next.',
        leading: spinner,
      );
    }
    if (_syncTapped) {
      return StatusCard(
        l?.homeConnectingTitle ?? 'Connecting to your band',
        l?.homeConnectingBody ?? 'Hang on — this usually takes a few seconds.',
        leading: spinner,
      );
    }
    return null;
  }

  Widget _bareStatusCard(BuildContext c, HomeData d, AppLocalizations? l,
      {required bool pastDay}) {
    if (pastDay) {
      return const StatusCard(
        'No data for this day',
        'Nothing was recorded on this day.',
        fix: '',
        icon: LucideIcons.calendarOff,
      );
    }
    final phase = _phaseStatusCard(c, l, firstRun: d.heldOverNight == null);
    if (phase != null) return phase;

    // A first run: nothing to sync without a device, and with one the
    // calibration card below already says to wear it tonight.
    if (d.heldOverNight == null) {
      return anyDeviceOf(c)
          ? const SizedBox.shrink()
          : const ConnectDeviceCard();
    }
    final sync = syncOf(c);
    return StatusCard(
      l?.homeNothingTodayTitle ?? 'Nothing recorded for today',
      (l?.homeNothingTodayBody(prettyDay(d.heldOverNight, l)) ??
              'The last night this app scored was '
                  '${prettyDay(d.heldOverNight, l)}. Nothing has reached it since.'),
      fix: sync == null ? '' : (l?.homeSyncBand ?? 'Sync the band'),
      icon: DeviceGlyph.band,
      onFix: sync == null ? null : () => _tapSync(sync),
    );
  }

  Map<String, dynamic> _night = const {};
  List<Map<String, dynamic>> _sessions = const [];
  List<Map<String, dynamic>> _naps = const [];
  List<ActivitySuggestion> _detected = const [];
  StressMonitorData? _stress;
  HealthGlance? _health;
  StressSource? _stressSource;

  int _stressAsk = 0;

  Future<void> _loadStress(LocalRepository repo, String day) async {
    final ask = ++_stressAsk;
    final clock = Stopwatch()..start();
    try {
      final d = await (_stressSource ??= StressSource(repo)).load(day);
      debugPrint('[OpenStrap] [home] stress $day: last minute ${d.last}, '
          'baseline ${d.baseline != null}, ${clock.elapsedMilliseconds} ms');
      // Only the latest ask lands: Home reloads as a sync lands, and an older,
      // slower read must not replace a newer one.
      if (mounted && ask == _stressAsk) {
        setState(() => _stress = d);
        _keepSnap();
      }
    } catch (e, st) {
      // Not swallowed silently: an empty Stress Monitor on Home has no other
      // trace of why.
      debugPrint('[OpenStrap] [home] stress load failed: $e $st');
    }
  }

  List<String> _tiles = dashboardTilesOf();
  Set<String> _expanded = dashboardExpandedOf();
  Set<String> _small = dashboardSmallOf();
  Set<String> _wide = dashboardWideOf();

  Future<void> _loadExtras(LocalRepository repo, HomeData d,
      {bool reuse = false}) async {
    final day = d.dayId ?? _day ?? todayLabel();
    // The day (and the evening before it, which its night starts in) is read
    // fresh each load; older days stay cached.
    _stressSource
      ?..forget(day)
      ..forget(shiftDay(day, -1))
      ..forget(shiftDay(day, 1));
    // Started first and left to run beside the rest: fifteen days of minutes
    // are read for it, and it used to start only once every dashboard series
    // had loaded (or never, when one of them threw), so the card sat empty.
    unawaited(_loadStress(repo, day));
    var night = const <String, dynamic>{};
    var sessions = const <Map<String, dynamic>>[];
    var naps = const <Map<String, dynamic>>[];
    var detected = const <ActivitySuggestion>[];
    // The four reads of the day are independent: asked together.
    Future<void> readNight() async {
      try {
        night = await repo.getDaySleepV2(day);
      } catch (_) {}
    }

    Future<void> readSessions() async {
    try {
      final start = localDayStartSec(day);
      final dd = DateTime.tryParse(day);
      final end = dd == null
          ? null
          : localDayStartSec(dayLabelOf(DateTime(dd.year, dd.month, dd.day + 1)));
      if (start != null && end != null) {
        sessions = [
          ...await repo.getSessions(from: start, to: end, includeDetected: false)
        ]..sort((a, b) => ((a['start_ts'] as num?) ?? 0)
            .compareTo((b['start_ts'] as num?) ?? 0));
      }
    } catch (_) {}
    }

    Future<void> readDetected() async {
    try {
      detected = [
        for (final s in await repo.pendingActivities())
          if (dayLabelOf(DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000)) ==
                  day)
            s,
      ];
    } catch (_) {}
    }

    Future<void> readNaps() async {
    try {
      final nd = await repo.getDayNaps(day);
      final raw = (nd['naps'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
      final manualEdits = await LocalDb.napEdits(day);
      final merged = <Map<String, dynamic>>[...raw];
      for (final e in manualEdits) {
        if (e['source'] == 'manual') {
          final start = e['start_ts'] as int?;
          final end = e['end_ts'] as int?;
          if (start != null &&
              end != null &&
              !merged.any((m) => m['start'] == start && m['end'] == end)) {
            merged.add({
              'start': start,
              'end': end,
              'duration_min': ((end - start) / 60).round(),
              'source': 'manual',
            });
          }
        }
      }
      naps = merged..sort((a, b) =>
          ((a['start'] as num?) ?? 0).compareTo((b['start'] as num?) ?? 0));
    } catch (_) {}
    }

    // Every day's figures for every card come in one read each, and none of it
    // depends on which day is open: a day switch keeps what it has.
    final loader = reuse ? _loader! : TrendLoader(repo);
    final daily = reuse ? _daily : <String, Map<String, double>>{};
    final layers = reuse ? _layers : <String, List<Map<String, double>>>{};
    Map<String, ({double bed, double wake})>? spans = reuse ? _spans : null;
    Future<void> readSeries() async {
      if (reuse) return;
      // Asked together: the loader keeps each series once however many cards
      // want it, and one after another they were a queue of reads, each
      // waiting for the one before (a card per tile, a second or more in all).
      final reads = <Future<void>>[
        for (final k in {..._tiles, 'strain', 'recovery'})
          if (trendMetricOf(k) case final m?)
            loader.daily(m).then((v) => daily[k] = v),
      ];
      // What the expanded cards draw besides the daily figure: the layers of a
      // stacked or paired metric, and bed and wake for nights on a clock.
      var spansAsked = spans != null;
      for (final k in _tiles) {
        final m = trendMetricOf(k);
        if (m == null) continue;
        if (m.kind == TrendKind.stacked || m.kind == TrendKind.dual) {
          reads.add(loader.layers(m).then((v) => layers[k] = v));
        } else if (m.kind == TrendKind.floating && !spansAsked) {
          spansAsked = true;
          reads.add(loader.sleepSpans().then((v) => spans = v));
        }
      }
      await Future.wait(reads);
    }

    String? first = reuse ? _firstDay : null;
    double? vo2Target;
    Future<void> readFirst() async {
      if (!reuse) first = await loader.firstDay();
    }

    Future<void> readProfile() async {
      try {
        final pr = Profile.fromMap(await repo.getProfile());
        if (pr.ageYears != null) {
          vo2Target = whoopVo2Target(pr.ageYears!, pr.sex);
        }
      } catch (_) {}
    }

    // The day's four reads, every series, the first day and the profile are
    // all independent: asked together rather than one wave after another
    // (Home used to wait for the day's reads before asking for any series).
    await Future.wait([
      readNight(),
      readSessions(),
      readDetected(),
      readNaps(),
      readSeries(),
      readFirst(),
      readProfile(),
    ]);
    // Today's cards only: a past day has nothing left to act on.
    var cards = const <DailyCard>[];
    var standouts = const <StoodOut>[];
    Future<void> readStandouts() async {
      try {
        standouts = stoodOut(day, {
          for (final m in kStoodOutMetrics) m.key: await loader.series(m.key),
        });
      } catch (_) {}
    }

    Future<void> readCards() async {
      final got = await Future.wait<Object?>([
        loadDailyCards(d, loader.series)
            .then<Object?>((v) => v)
            .catchError((Object _) => null),
        // A new Locus Age week leads the deck until it is opened.
        healthspanCard(loader, day)
            .then<Object?>((v) => v)
            .catchError((Object _) => null),
        // Last week's story, from Monday until it is opened or put away.
        weeklyStoryCard(repo, day)
            .then<Object?>((v) => v)
            .catchError((Object _) => null),
      ]);
      var c = (got[0] as List<DailyCard>?) ?? const <DailyCard>[];
      if (got[1] case final DailyCard hs) c = [hs, ...c];
      if (got[2] case final DailyCard story) {
        c = [...c.take(1), story, ...c.skip(1)];
      }
      cards = c;
    }

    EnergyReserve? energy;
    final midnightAt = DateTime.parse(day);
    final midnight = midnightAt.millisecondsSinceEpoch ~/ 1000;
    Future<void> readEnergy() async {
      try {
        energy = await _energyFor(repo, day, daily, naps, midnight);
      } catch (_) {}
    }

    // The deck and the energy reserve need the series but not each other.
    if (day == todayLabel()) {
      await Future.wait([readCards(), readEnergy(), readStandouts()]);
      // What stood out joins the deck after the week's specials (Locus Age,
      // the weekly story) and ahead of the day's own cards.
      if (stoodOutDailyCard(standouts) case final so?) {
        final lead = cards
            .takeWhile((k) =>
                k.kind == DailyCardKind.healthspan ||
                k.kind == DailyCardKind.weeklyStory)
            .length;
        cards = [...cards.take(lead), so, ...cards.skip(lead)];
      }
    }
    if (!mounted) return;
    unawaited(_refreshInsights(repo, day));
    // Each stretch of effort says which activity it was, where one was logged.
    if (energy case final e?) {
      energy = e.withActivities(
          nameEnergyEvents(e.activities, sessions, detected));
    }
    _energy = energy;
    _energyMidnight = midnight;
    _cards = cards;
    _layers = layers;
    _spans = spans;
    _loader = loader;
    _night = night;
    _sessions = sessions;
    _naps = naps;
    _detected = detected;
    _daily = daily;
    _vo2Target = vo2Target;
    _firstDay = first;
    unawaited(healthGlanceOf(context).then((h) {
      if (mounted) {
        setState(() => _health = h);
        _keepSnap();
      }
    }).catchError((Object _) {}));
  }

  /// Today's energy reserve, carried over from yesterday's: yesterday's run
  /// to last night's onset gives the level the night starts from, as the
  /// battery-style scores do. Without a yesterday, the morning is anchored on
  /// today's recovery instead.
  Future<EnergyReserve?> _energyFor(
    LocalRepository repo,
    String day,
    Map<String, Map<String, double>> daily,
    List<Map<String, dynamic>> naps,
    int midnight,
  ) async {
    final src = _stressSource ??= StressSource(repo);
    final custom = Prefs.getInt('custom_max_hr', 0);

    List<(int, double)> hrOf(Map<String, dynamic> timeline) => [
          for (final e in (timeline['hr'] as List?) ?? const [])
            if (e is Map && e['t'] is num && e['v'] is num)
              ((e['t'] as num).round(), (e['v'] as num).toDouble()),
        ];

    Future<List<(int, double)>> scoresOf(String d) async {
      final start = localDayStartSec(d);
      if (start == null) return const [];
      try {
        final data = await src.load(d);
        return [
          for (var i = 0; i < data.scores.length; i++)
            if (data.scores[i] != null) (start + i * 60, data.scores[i]!),
        ];
      } catch (_) {
        return const [];
      }
    }

    // Independent reads, asked together.
    final today = await Future.wait<Object>([
      repo.getDayTimeline(day),
      repo.getDayStrain(day),
      repo.getDayOverview(day),
      repo.getDaySleepV2(day),
      scoresOf(day),
    ]);
    final timeline = today[0] as Map<String, dynamic>;
    final strain = today[1] as Map<String, dynamic>;
    final overview = today[2] as Map<String, dynamic>;
    final sleep = today[3] as Map<String, dynamic>;
    final hasNight = sleep['has_sleep'] == true;
    final onset = hasNight ? (sleep['onset_ts'] as num?)?.round() : null;
    final wake = hasNight ? (sleep['wake_ts'] as num?)?.round() : null;
    final restingHr = (overview['resting_hr'] as num?)?.toDouble();
    final maxHr = custom > 0
        ? custom.toDouble()
        : (strain['max_hr_used'] as num?)?.toDouble();
    final todayHr = hrOf(timeline);
    final todayScores = today[4] as List<(int, double)>;

    // Yesterday, run up to last night's onset. What it covers from midnight
    // on is drawn too: a night shift's early sleep and morning lie there.
    double? onsetLevel;
    EnergyReserve? before;
    final yday = dayLabelBefore(day, 1);
    if (onset != null && yday != null) {
      try {
        final y = await Future.wait<Object>([
          repo.getDaySleepV2(yday),
          repo.getDayOverview(yday),
          repo.getDayStrain(yday),
          repo.getDayTimeline(yday),
          scoresOf(yday),
          dayNapsOf(repo, yday),
        ]);
        final ySleep = y[0] as Map<String, dynamic>;
        final yOverview = y[1] as Map<String, dynamic>;
        final yStrain = y[2] as Map<String, dynamic>;
        final yHasNight = ySleep['has_sleep'] == true;
        final yRun = energyReserve(
          hr: [...hrOf(y[3] as Map<String, dynamic>), ...todayHr],
          onsetTs: yHasNight ? (ySleep['onset_ts'] as num?)?.round() : null,
          wakeTs: yHasNight ? (ySleep['wake_ts'] as num?)?.round() : null,
          recovery: daily['recovery']?[yday],
          restingHr: (yOverview['resting_hr'] as num?)?.toDouble() ?? restingHr,
          maxHr: custom > 0
              ? custom.toDouble()
              : (yStrain['max_hr_used'] as num?)?.toDouble() ?? maxHr,
          midnight: localDayStartSec(yday) ?? midnight,
          stress: [...y[4] as List<(int, double)>, ...todayScores],
          naps: [
            for (final n in [
              ...y[5] as List<Map<String, dynamic>>,
              ...naps,
            ])
              if (n['start'] is num && n['end'] is num)
                ((n['start'] as num).round(), (n['end'] as num).round()),
          ],
          until: onset,
          countFrom: midnight,
        );
        onsetLevel = yRun?.level;
        before = yRun;
      } catch (_) {}
    }

    final run = energyReserve(
      hr: todayHr,
      onsetTs: onset,
      wakeTs: wake,
      recovery: daily['recovery']?[day],
      restingHr: restingHr,
      maxHr: maxHr,
      midnight: midnight,
      naps: [
        for (final n in naps)
          if (n['start'] is num && n['end'] is num)
            ((n['start'] as num).round(), (n['end'] as num).round()),
      ],
      stress: todayScores,
      onsetLevel: onsetLevel,
    );
    return run == null ? null : carryEnergyFromMidnight(run, before, midnight);
  }

  EnergyReserve? _energy;

  /// Behaviors whose insight has just unlocked, waiting to be announced.
  List<String> _insightTitles = const [];

  /// Looks for newly unlocked behavior insights, once a day (it reads 90 days),
  /// and shows what is waiting.
  Future<void> _refreshInsights(LocalRepository repo, String day) async {
    if (day != todayLabel()) return;
    try {
      const store = InsightsUnlockedStore();
      if (await store.dueOn(day)) {
        final r = await BehaviorInsightsData.load(repo, day);
        await store.update(r.data.behaviors, day);
      }
      final titles = await store.pendingTitles();
      if (mounted && titles.join('|') != _insightTitles.join('|')) {
        setState(() => _insightTitles = titles);
      }
    } catch (_) {/* no card rather than a wrong one */}
  }
  int _energyMidnight = 0;
  Map<String, Map<String, double>> _daily = const {};

  /// The VO₂ max target for the person's age and sex, for the dashboard's
  /// VO₂ max tile; null until the profile has an age.
  double? _vo2Target;
  List<DailyCard> _cards = const [];
  Map<String, List<Map<String, double>>> _layers = const {};
  Map<String, ({double bed, double wake})>? _spans;
  TrendLoader? _loader;
  String? _firstDay;

  // The streak is loaded only for its milestone popup; Home does not show it.
  Future<void> _loadStreak(LocalRepository repo) async {
    try {
      final s = await loadDayStreak(repo);
      if (mounted) celebrateStreak(context, s);
    } catch (_) {
      // No streak figure: no popup.
    }
  }

  Widget _header(BuildContext c, String? dayId) {
    final today = todayLabel(widget.now);
    final cur = _day ?? dayId ?? today;
    return Padding(
      padding: const EdgeInsets.only(top: S.half, bottom: S.x2),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        LayoutBuilder(builder: (c, box) {
          // The pager may take all the width between the avatar and the
          // battery and band, less a gap each side. It sits centred when it
          // fits there and moves off centre only as far as it must.
          final room = box.maxWidth -
              S.x8 -
              HomeDeviceStatus.widestOf(c) -
              2 * S.x3;
          return SizedBox(
            height: S.tap,
            child: CustomMultiChildLayout(delegate: _HeaderLayout(), children: [
              LayoutId(
                id: #pager,
                child: DayPager(
                  day: cur,
                  today: today,
                  days: _days,
                  onDay: _goDay,
                  onCalendar: () => _openCalendar(c, cur),
                  maxWidth: math.max(S.x16 * 2, room),
                  loading: _loading,
                ),
              ),
              LayoutId(
                  id: #avatar,
                  child: const ProfileAvatar(accent: C.dialStrain, size: S.x8)),
              LayoutId(id: #status, child: _DeviceStatus()),
            ]),
          );
        }),
      ]),
    );
  }

  @override
  Widget build(BuildContext c) {
    // The back gesture leaves My Dashboard's edit mode first (the user,
    // 2026-12-03). A tab kept alive off screen must not catch it.
    return PopScope<Object?>(
      canPop: !(_dashEditing && TickerMode.valuesOf(c).enabled),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) setState(() => _dashEditing = false);
      },
      child: _homeBody(c),
    );
  }

  Widget _homeBody(BuildContext c) {
    final l = AppLocalizations.of(c);
    final d = _d;

    if (d == null) {
      return _scrolling(padding: pad.copyWith(bottom: S.navClear(c)), children: [
        _header(c, null),
        const SizedBox(height: S.x5),
        const SizedBox(height: S.x3),
        if (_loading)
          // Home is here at once: the three dials stand with "--" while the
          // stored day is read, and fill in when it arrives (no loader).
          _Dials(
            d: const HomeData(),
            onOpen: (_) {},
            keys: _dialKeys,
            scroll: _scroll,
            note: null,
            onNote: null,
          )
        else if (_failed)
          StatusCard(
            l?.homeLoadFailedTitle ?? 'Today could not be read',
            l?.homeLoadFailedBody ??
                'The stored day failed to load. Nothing was deleted — this is a '
                'read that went wrong, not missing data.',
            fix: l?.homeTryAgain ?? 'Try again',
            icon: LucideIcons.databaseZap,
            onFix: () {
              setState(() => (_loading = true, _failed = false));
              _load();
            },
          )
        else
          Builder(builder: (c) {
            final phase = _phaseStatusCard(c, l);
            if (phase != null) return phase;
            return anyDeviceOf(c)
                ? const SizedBox.shrink()
                : const ConnectDeviceCard();
          }),
        if (!_loading && !_failed && widget.data == null) ...[
          const SizedBox(height: S.x3),
          CalibrationCard(Calibration.of(days: _days.length)),
        ],
      ]);
    }

    final bare = d.readiness.isEmpty &&
        d.sleepMin.isEmpty &&
        d.strain.isEmpty &&
        d.rhr.isEmpty &&
        d.steps.value == null &&
        d.calories.isEmpty;

    final isToday = _day == null || _day == todayLabel();
    final quietDay = newDayNothingYet(
        bare: bare,
        isToday: isToday,
        hasHistory: d.heldOverNight != null,
        lastData: lastDataAtOf(c),
        now: DateTime.now());
    final showBare = bare && !quietDay;

    final cal = Calibration.of(
      days: _days.length,
      baselineNights: baselineCountsFromNote(d.readiness.note)?.have,
      sleep: d.sleepMin.value != null,
      strain: !d.strain.isEmpty,
      stress: switch (_stress) { final s? => s.baseline != null, null => null },
      stressDays: _stress?.usableDays,
      recovery: !d.readiness.isEmpty,
      health: _health != null,
    );
    final firstWeeks = isToday && widget.data == null && !cal.complete;

    final rebuilt = dbRebuiltCard(dbRebuiltOf(c), l);
    void openDial(HomeRingKind k) => go(
        c,
        switch (k) {
          // Last night's scores open last night's day.
          HomeRingKind.recovery =>
            ReadinessDetail(day: isToday ? d.lastNight : _day),
          HomeRingKind.strain => DayStrainDetail(day: isToday ? null : _day),
          HomeRingKind.sleep => SleepDetail(day: isToday ? d.lastNight : _day),
        });
    final dialsShown = !showBare;

    _queueMeasure();
    return Stack(key: _stackKey, children: [
     _scrolling(
        controller: _scroll,
        padding: pad.copyWith(bottom: S.navClear(c)),
        children: [
      _header(c, d.dayId),
      // Today's sync bar, once the band has sent anything at all.
      if (isToday)
        if (lastDataAtOf(c) case final at?)
          HomeSyncBanner(
            key: const ValueKey('sync-banner'),
            state: syncBarStateOf(
                syncing: _pulling || syncingNowOf(c),
                at: at,
                now: DateTime.now()),
            syncedTo: syncedToText(at, todayLabel(widget.now), l),
            onTap: switch (syncOf(c)) {
              final sync? => () => _tapSync(sync),
              null => null,
            },
          ),
      if (rebuilt != null) ...[rebuilt, const SizedBox(height: S.x3)],
      const SizedBox(height: S.x2 + S.half),

      const PaneMark.start(),
      if (isToday) const IllnessHomeCard(),
      if (!bare && isToday)
        if (_phaseStatusCard(
          c,
          l,
          sleepComputed: d.sleepMin.value != null || d.readiness.value != null,
          firstRun: d.heldOverNight == null,
        ) case final phase?) ...[
          phase,
          const SizedBox(height: S.x3),
        ],

      if (showBare) ...[
        isToday && (widget.workoutLive ?? workoutLiveOf(c))
            ? workoutHoldCard(l)
            : _bareStatusCard(c, d, l, pastDay: !isToday),
        if (firstWeeks) ...[
          const _SectionHead('Welcome to Locus'),
          CalibrationCard(cal, name: d.name),
        ],
      ] else ...[
        // The three dials are always here, "--" where a score is not worked
        // out; when none has a number, one short neutral line under them
        // says why and opens the explanation (it used to replace the dials
        // with a card and a big button).
        _Dials(
            d: d,
            onOpen: openDial,
            keys: _dialKeys,
            scroll: _scroll,
            note: quietDay
                ? 'No sleep yet today.'
                : d.lastNight != null
                    ? 'Sleep and recovery are from last night until you sleep again.'
                    : noScoreNote(d, l),
            onNote: quietDay || d.lastNight != null || noScoreNote(d, l) == null
                ? null
                : () => go(c, ReadinessDetail(day: isToday ? null : _day))),
        if (isToday && !_extrasPending) ...[
          // The Health and Stress Monitor cards live on the Health tab.
          DailyCardDeck(cards: _cards, day: todayLabel()),
        ],
        if (firstWeeks) ...[
          const _SectionHead('Welcome to Locus'),
          CalibrationCard(cal, name: d.name),
        ],
      ],

      // Everything under the dials waits for its first read (a cold start
      // shows the dials alone for that moment). A reload later keeps it.
      if (!_extrasPending) ...[
      // The first weeks: what to set up, under the dials.
      if (firstWeeks) const GetStartedSection(),

      // New in Locus: the patterns card, until it is put away. Not in the
      // first weeks, when everything is new and there is no pattern yet.
      if (isToday && !firstWeeks) const PatternsNewsCard(),

      if (widget.data == null) ...[
        const SizedBox(height: S.x3),
        WearableCells(kHomeWearableRows, date: isToday ? null : _day),
      ],

      // No spacer here: the section head's own top margin is the gap, on a
      // past day and under today's cards alike.
      _SectionHead(
        'My Day',
        top: S.x2,
        inset: S.x1,
        shift: S.x1,
        style: F.homeTitle,
        trailing: Builder(builder: (b) {
          return PlusButton(onTap: () async {
            final box = b.findRenderObject() as RenderBox?;
            if (box == null) return;
            final at = box.localToGlobal(Offset.zero) & box.size;
            final pick = await showPlusMenu(c, at);
            if (pick == null || !c.mounted) return;
            switch (pick) {
              case PlusChoice.start:
                go(c, const StartActivityScreen());
              case PlusChoice.add:
                if (await openAddActivity(c, day: _day) == true) _load();
              case PlusChoice.strength:
                go(c, const StrengthTrainerScreen());
              case PlusChoice.journal:
                go(c, const JournalCompose());
              case PlusChoice.sick:
                go(c, const SickPeriodScreen());
            }
          });
        }),
      ),
      // The day's outlook, once: after it has been opened the strip is the
      // way into the coach.
      if (isToday)
        ValueListenableBuilder<int>(
          valueListenable: AiMaster.changed,
          builder: (c, _, _) => ValueListenableBuilder<int>(
            valueListenable: DayReviewRow.seen,
            builder: (c, _, _) => StatefulBuilder(builder: (c, set) {
            final now = DateTime.now();
            final period = currentBriefingPeriod(now);
            final today = todayLabel();
            final read =
                Prefs.getString(DailyOutlookRow.readPref, '') == today;
            // From about an hour and a half before the usual bedtime the
            // outlook gives way to Your Day In Review. It works without AI:
            // the coach's evening review when there is one, else the day's
            // heart-rate breakdown.
            // Once it has been opened, the strip is the coach bar again.
            if (!DayReviewRow.seenToday(today) &&
                DayReviewRow.due(now.hour * 60 + now.minute,
                    d.plan.usualBedMin ?? d.bedtime.value?.round())) {
              return DayReviewRow(
                onOpen: () => unawaited(runDayReview(c,
                    d: d,
                    day: today,
                    sessions: _sessions,
                    stress: _stress)),
              );
            }
            // No AI, no outlook: it is the coach's briefing.
            if (!AiMaster.on) return const SizedBox.shrink();
            return DailyOutlookRow(
              evening: period == BriefingPeriod.evening,
              read: read,
              needsSetup: !coachReady(c),
              onOutlook: () {
                // Going off to set the coach up is not reading an outlook.
                if (read || !coachReadyNow(c)) {
                  openCoachSheet(c);
                  return;
                }
                Prefs.setString(DailyOutlookRow.readPref, today);
                set(() {});
                openCoachSheet(c, outlook: period);
              },
            );
          }),
          ),
        ),
      // The workout committed in the coach for today, ready to start.
      if (isToday)
        ValueListenableBuilder<int>(
          valueListenable: WorkoutPlanStore.changed,
          builder: (c, _, _) {
            final plan = WorkoutPlanStore.forDay(todayLabel());
            if (plan == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: S.x3),
              child: TodayPlanCard(
                plan,
                onDrop: WorkoutPlanStore.clear,
                onStart: () {
                  // The plan's strain is the session's goal on Start.
                  Prefs.setString(Prefs.activityStrainTarget,
                      plan.strain?.toStringAsFixed(1) ?? '');
                  go(c, StartActivityScreen(
                      initial: activityByName(plan.sport)));
                },
              ),
            );
          },
        ),
      _MyDay(
        day: d.dayId ?? _day ?? todayLabel(),
        night: _night,
        sessions: _sessions,
        naps: _naps,
        detected: _detected,
        onDetected: (s) async {
          final answer = s.kind == ActivityKind.nap
              ? Navigator.of(c)
                  .push<bool>(themedRoute(
                      (_) => NapDetailScreen.review(s,
                          day: isToday ? null : _day),
                      name: 'NapDetailScreen'))
                  .then((v) => v ?? false)
              : identifyDetected(c, s);
          if (await answer && mounted) _load();
        },
        onExpand: () => go(
            c,
            DayHeartScreen(
              day: d.dayId ?? _day ?? todayLabel(),
              night: _night,
              sessions: _sessions,
              naps: _naps,
              strain: d.strain.value?.toDouble(),
            )),
        onSleep: () => go(c, SleepDetail(day: isToday ? null : _day)),
        onNap: (nap) async {
          final changed = await Navigator.of(c).push<bool>(themedRoute(
              (_) => NapDetailScreen(nap: nap, day: isToday ? null : _day),
              name: 'NapDetailScreen'));
          if (changed == true && mounted) _load();
        },
        onSession: (s) async {
          final changed = await Navigator.of(c).push<bool>(themedRoute(
              (_) => WorkoutDetailScreen(session: s),
              name: 'WorkoutDetailScreen'));
          if (changed == true && mounted) _load();
        },
        onAdd: () async {
          if (await openAddActivity(c, day: _day) == true) _load();
        },
        onStart: isToday ? () => go(c, const StartActivityScreen()) : null,
        onAddSleep: () => _addSleep(c, d.dayId ?? _day ?? todayLabel()),
      ),
      HideableSection(HomeSection.journal,
          child: HomeJournal(insightsDay: d.dayId)),
      if (isToday)
        HideableSection(HomeSection.sleep, child: Builder(builder: (c) {
          final alarm = alarmArmOfContext(c);
          // The wake time is the first alarm when one is set (the same rule
          // the Sleep Planner plans by), else the recommended one.
          final items = alarmItemsOf(c);
          final now = DateTime.now();
          final first = firstAlarmWakeMin(alarm, items: items, now: now);
          final wake = plannedWakeMin(d.plan, alarm, items: items, now: now);
          // The band's alarm only when it is this night's: after a skipped
          // morning it already holds the next one.
          final tonight =
              first != null && armedWakeMin(alarm, now) != null ? alarm : null;
          return BatteryWatch(
            wakeMin: first ?? wake,
            builder: (c, wontLast) => _TonightsSleep(
              bedtimeMin:
                  plannedBedMin(d.plan, wake) ?? d.bedtime.value?.round(),
              wakeMin: tonight == null ? wake : null,
              wakeIsAlarm: first != null,
              chargeBeforeBed: wontLast,
              alarm: tonight,
            ),
          );
        })),

      if (isToday && _energy != null)
        // Its own long press offers the size as well as hiding it.
        HideableSection(HomeSection.energy, hold: false, child: EnergyReserveCard(
          data: _energy!,
          midnight: _energyMidnight,
          sleep: [
            if (_night['has_sleep'] == true &&
                _night['onset_ts'] is num &&
                _night['wake_ts'] is num)
              (
                (_night['onset_ts'] as num).round(),
                (_night['wake_ts'] as num).round()
              ),
            for (final n in _naps)
              if (n['start'] is num && n['end'] is num)
                ((n['start'] as num).round(), (n['end'] as num).round()),
          ],
        )),

      if (isToday && _insightTitles.isNotEmpty) ...[
        const SizedBox(height: S.x4),
        InsightUnlockedCard(
          titles: _insightTitles,
          onOpen: () {
            const InsightsUnlockedStore().dismiss();
            final shown = _insightTitles;
            setState(() => _insightTitles = const []);
            if (shown.isNotEmpty) go(c, BehaviorInsightsScreen(day: d.dayId));
          },
          onDismiss: () {
            const InsightsUnlockedStore().dismiss();
            setState(() => _insightTitles = const []);
          },
        ),
      ],

      const PaneMark.split(),
      // My Plan sits above the dashboard, as the reference's does.
      const HideableSection(HomeSection.plan, gap: 0, child: HomeMyPlan()),

      _SectionHead(
        'My Dashboard',
        // A salmon-to-violet pill, as the reference's. In edit mode: a + to
        // add a card and Done.
        trailing: _dashEditing
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                Pressable(
                  onTap: _addDashboardCard,
                  semanticLabel: 'Add to My Dashboard',
                  child: SizedBox.square(
                    dimension: S.tap,
                    child: Icon(LucideIcons.plus,
                        size: I.md, color: P.of(c).ink),
                  ),
                ),
                _dashPill('DONE', LucideIcons.check,
                    'Done editing My Dashboard',
                    () => setState(() => _dashEditing = false)),
              ])
            : _dashPill('CUSTOMIZE', LucideIcons.pencil,
                'Customize My Dashboard',
                () => setState(() => _dashEditing = true)),
      ),
      // Before the first night: what the dashboard is waiting for.
      if (firstWeeks && cal.nights == 0) ...[
        const PersonalizingCard(),
        const SizedBox(height: S.x2),
      ],
      DashboardRows(
        ids: _tiles,
        expanded: _expanded,
        small: _small,
        wide: _wide,
        stepGoal: d.stepGoal,
        vo2Target: _vo2Target,
        daily: _daily,
        layers: _layers,
        spans: _spans,
        today: d.dayId ?? todayLabel(widget.now),
        firstDay: _firstDay,
        onOpen: (k) => go(c, TrendViewScreen(initial: k)),
        editing: _dashEditing,
        onStartEdit: () => setState(() => _dashEditing = true),
        onReorder: (ids) => _saveDashboard(tiles: ids),
        onRemove: (id) =>
            _saveDashboard(tiles: [..._tiles]..remove(id)),
        onResize: _resizeDashboardCard,
        tiles: {
          if (_loader != null)
            kCompareTile: CompareMetricsCard(
              loader: _loader!,
              today: d.dayId ?? todayLabel(widget.now),
              firstDay: _firstDay,
              onOpen: () =>
                  go(c, const TrendViewScreen(initial: kCompareTile)),
            ),
          kStrainRecoveryTile: StrainRecoveryCard(
            days: [
              for (var i = 6; i >= 0; i--)
                shiftDay(d.dayId ?? _day ?? todayLabel(widget.now), -i),
            ],
            strain: _daily['strain'] ?? const {},
            recovery: _daily['recovery'] ?? const {},
            comingSoon: firstWeeks,
          ),
          kStressTile: HomeStressCard(
            // Only the day on screen's own scores: the last day's would show
            // under the new date while its read is still running.
            data: _stress?.day == (d.dayId ?? _day ?? todayLabel(widget.now))
                ? _stress
                : null,
            past: !isToday,
            calibrating: isToday && !cal.stress ? cal.milestones[2] : null,
            onOpen: () => go(
                c,
                StressMonitorScreen(
                    day: isToday
                        ? null
                        : d.dayId ?? _day ?? todayLabel(widget.now))),
          ),
        },
      ),
      const HiddenSectionsLink(),
      ] else if (widget.data == null)
        // The first read of everything under the dials is still out: the
        // blocks it will fill, not an empty page (2026-12-11).
        const HomeSkeleton(),
    ]),
      if (dialsShown) _foldedDials(c, d, openDial),
    ]);
  }

  Widget _foldedDials(
      BuildContext c, HomeData d, void Function(HomeRingKind) open) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: _scroll,
        builder: (c, _) {
          final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
          final offset = _scroll.hasClients ? _scroll.offset : 0.0;
          if (stack == null || !stack.attached || offset <= .5) {
            return const SizedBox.shrink();
          }
          final w = stack.size.width;
          const ring = S.x8, barH = ring + S.x3 * 2, barY = barH / 2;
          final colW = (w - S.gutter * 2) / 3;

          double progress(HomeRingKind k) {
            final rest = _dialRest[k];
            if (rest == null) return 1;
            return (offset / math.max(1, rest.$1.dy - barY)).clamp(0.0, 1.0);
          }

          final all = kDialOrder.map(progress).reduce(math.max);
          final bar = ((all - .35) / .65).clamp(0.0, 1.0);
          final names = ((all - .75) / .25).clamp(0.0, 1.0);

          final rings = <Widget>[];
          final labels = <Widget>[];
          for (var i = 0; i < kDialOrder.length; i++) {
            final k = kDialOrder[i];
            final r = ringOf(k, d, l);
            final (value, suffix, frac, arc) = dialFace(r, d, p);
            final rest = _dialRest[k];
            final t = progress(k);
            final e = Curves.easeInOutCubic.transform(t);
            final slotX = S.gutter + colW * i + ring / 2;
            final x = rest == null ? slotX : lerpDouble(rest.$1.dx, slotX, e)!;
            final y = rest == null ? barY : lerpDouble(rest.$1.dy - offset, barY, e)!;
            final size = rest == null ? ring : lerpDouble(rest.$2, ring, e)!;
            final stroke = size * lerpDouble(.058, .125, e)!;
            final target = k == HomeRingKind.strain && e < .5 ? strainBand(d) : null;
            rings.add(Positioned(
              left: x - size / 2,
              top: y - size / 2,
              width: size,
              height: size,
              child: IgnorePointer(
                child: Stack(alignment: Alignment.center, children: [
                  CustomPaint(
                    size: Size.infinite,
                    painter: r.calibrating
                        ? DashedRing(frac ?? 0, p.ink3, p.track,
                            stroke: stroke, segments: r.need ?? 24)
                        : Ring(frac ?? 0, arc, p.track,
                            stroke: stroke,
                            solid: true,
                            flatStart: true,
                            band: target?.band,
                            bandColor: Color.alphaBlend(
                                p.ink.withValues(alpha: .24), p.track),
                            tick: target?.optimal,
                            tickColor: p.ink,
                            tickWidth: .26),
                  ),
                  Opacity(
                    opacity: (1 - e * 2.4).clamp(0.0, 1.0),
                    child: Padding(
                      padding: EdgeInsets.all(size * .2),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: DialNumber(value, suffix,
                            color: r.provisional ? p.ink3 : p.ink),
                      ),
                    ),
                  ),
                ]),
              ),
            ));
            labels.add(Positioned(
              left: S.gutter + colW * i,
              top: 0,
              width: colW,
              height: barH,
              child: IgnorePointer(
                ignoring: all < .99,
                child: Pressable(
                  onTap: () => open(k),
                  semanticLabel:
                      '${dialName(k, l)}. ${r.measured ? '$value$suffix' : r.value}',
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: ring + S.x2),
                      child: Opacity(
                        opacity: names,
                        child: Text(dialName(k, l).toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: F.caps.copyWith(
                                color: p.ink, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                ),
              ),
            ));
          }

          return Stack(children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: barH,
              child: Opacity(
                opacity: bar,
                child: Transform.translate(
                  offset: Offset(0, -(1 - bar) * S.x2),
                  child: PageGround(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          p.bgTop,
                          Color.alphaBlend(p.bg.withValues(alpha: .5), p.bgTop),
                        ],
                      ),
                      border: Border(bottom: BorderSide(color: p.line)),
                    ),
                  ),
                ),
              ),
            ),
            ...labels,
            ...rings,
          ]);
        },
      ),
    );
  }

  /// ADD SLEEP on a day with no night: the night that ends on [day], first
  /// guessed as 23:00 to 07:00 (never past now), set on the time-in-bed sheet.
  Future<void> _addSleep(BuildContext c, String day) async {
    final d = DateTime.parse(day);
    final now = DateTime.now();
    var wake = DateTime(d.year, d.month, d.day, 7);
    if (wake.isAfter(now)) {
      wake = DateTime(now.year, now.month, now.day, now.hour, now.minute ~/ 5 * 5);
    }
    var bed = DateTime(d.year, d.month, d.day - 1, 23);
    if (!bed.isBefore(wake.subtract(const Duration(minutes: 30)))) {
      bed = wake.subtract(const Duration(hours: 8));
    }
    final got = await openTimeInBed(c, bed: bed, wake: wake);
    if (got == null || !mounted) return;
    await saveRestWindow(appOf(context), WindowKind.sleep, got.$1, got.$2);
    if (mounted) _load();
  }

  /// My Dashboard is being edited in place (home_dashboard_edit.dart).
  bool _dashEditing = false;

  /// The section head's pill: CUSTOMIZE, or DONE while editing.
  Widget _dashPill(
          String word, IconData icon, String label, VoidCallback onTap) =>
      Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: SizedBox(
          height: S.tap,
          child: Center(
            child: Container(
              height: S.x6 + S.x1,
              padding: const EdgeInsets.symmetric(horizontal: S.x3),
              decoration: const BoxDecoration(
                borderRadius: R.rMd,
                gradient: LinearGradient(colors: [CB.pillA, CB.pillB]),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(word,
                    style: F.dLabel
                        .copyWith(color: C.white, fontWeight: FontWeight.w800)),
                const SizedBox(width: S.x2),
                Icon(icon, size: I.sm, color: C.white),
              ]),
            ),
          ),
        ),
      );

  /// Every edit is kept the moment it is made; there is no Save.
  void _saveDashboard({
    List<String>? tiles,
    Set<String>? expanded,
    Set<String>? small,
    Set<String>? wide,
    bool reload = false,
  }) {
    setState(() {
      _tiles = tiles ?? _tiles;
      _expanded = expanded ?? _expanded;
      _small = small ?? _small;
      _wide = wide ?? _wide;
    });
    Prefs.setString(Prefs.dashboardTiles, _tiles.join(','));
    Prefs.setString(Prefs.dashboardExpanded, _expanded.join(','));
    Prefs.setString(Prefs.dashboardSmall, _small.join(','));
    Prefs.setString(Prefs.dashboardWide, _wide.join(','));
    Prefs.setBool(Prefs.dashboardChartChosen, true);
    Prefs.setBool(Prefs.dashboardStressChosen, true);
    // A new card, or a week chart, may need data not read yet.
    if (reload) _load();
  }

  void _resizeDashboardCard(String id, DashSize to) {
    Set<String> sized(Set<String> was, DashSize z) =>
        {for (final k in was) if (k != id) k, if (to == z) id};
    _saveDashboard(
      expanded: sized(_expanded, DashSize.large),
      small: sized(_small, DashSize.small),
      wide: sized(_wide, DashSize.wide),
      reload: to == DashSize.large,
    );
  }

  Future<void> _addDashboardCard() async {
    final hidden = [
      for (final k in [
        kStressTile,
        kStrainRecoveryTile,
        kCompareTile,
        for (final m in kTrendCatalogue) m.id,
      ])
        if (!_tiles.contains(k))
          switch (trendMetricOf(k)) {
            final m? => (k, m.title, m.icon),
            null => switch (k) {
                kCompareTile => (k, 'Compare metrics', ActIcons.mCompare),
                kStressTile => (k, 'Stress Monitor', ActIcons.mStress),
                _ => (k, 'Strain & Recovery', ActIcons.mStrainRecovery),
              },
          },
    ];
    final ids = await Navigator.of(context).push<List<String>>(
        themedRoute((_) => DashboardAddScreen(hidden),
            name: 'DashboardAddScreen'));
    if (ids == null || ids.isEmpty || !mounted) return;
    _saveDashboard(tiles: [..._tiles, ...ids], reload: true);
  }

  /// The page: the pull ([PullToRefresh]) first, then the list.
  Widget _scrolling({
    ScrollController? controller,
    required EdgeInsets padding,
    required List<Widget> children,
  }) =>
      CustomScrollView(
        controller: controller,
        physics: kPullPhysics,
        slivers: [
          PullToRefresh(onRefresh: _pullToSync),
          SliverPadding(
            padding: padding,
            sliver: SliverList(
                delegate: SliverChildListDelegate(panes(context, children))),
          ),
        ],
      );

  /// A pull: the black data bar comes up as catching up at once, the band is
  /// synced and the day re-read, and the bar stays until the band's data is
  /// in (then says caught up and folds away). The second read, for the scores
  /// the sync's derive lands a moment later, runs after the bar has cleared:
  /// it is the app catching up, not the band, and kept the bar spinning.
  Future<void> _pullToSync() async {
    AppState? app;
    try {
      app = context.read<AppState>();
    } catch (_) {}
    final isToday = _day == null || _day == todayLabel();
    final syncs = app != null && app.isPaired && isToday && widget.data == null;
    if (syncs) setState(() => _pulling = true);
    try {
      await Future.wait([
        if (syncs)
          app
              .syncNow()
              .timeout(const Duration(seconds: 90))
              .then<void>((_) {}, onError: (Object _) {}),
        _load(),
      ]);
    } finally {
      if (mounted && _pulling) setState(() => _pulling = false);
    }
    // The sync's derive lands after it reports done: read once more.
    if (syncs && mounted) await _load();
  }

  /// A pull's sync is running: the data bar shows it whatever the band link
  /// reports.
  bool _pulling = false;
}

/// The Home header: the avatar at the start, the battery and band at the end,
/// the day pager centred between them unless it needs to move to fit.
class _HeaderLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final a = layoutChild(#avatar, BoxConstraints.loose(size));
    final s = layoutChild(#status, BoxConstraints.loose(size));
    final room = math.max(0.0, size.width - a.width - s.width - 2 * S.x3);
    final p = layoutChild(#pager, BoxConstraints.loose(Size(room, size.height)));
    double mid(Size z) => (size.height - z.height) / 2;
    positionChild(#avatar, Offset(0, mid(a)));
    positionChild(#status, Offset(size.width - s.width, mid(s)));
    final lo = a.width + S.x3;
    final hi = math.max(lo, size.width - s.width - S.x3 - p.width);
    positionChild(
        #pager, Offset(((size.width - p.width) / 2).clamp(lo, hi), mid(p)));
  }

  @override
  bool shouldRelayout(_HeaderLayout old) => false;
}
