// SLEEP PLANNER — tonight's recommended bedtime, built backwards from the wake
// time you choose, and the arithmetic behind it.
//
// Nothing here is a new model. Every number comes off `sleep_coach` and
// `sleep_debt` in the cross-day rollup (crossday_pipeline.dart), which already
// computes, from your own nights:
//
//   need       = clamp(baseline + debt + strain bonus − nap credit, 6 h, 11 h)
//   baseline   = your free-night sleep duration, clamped to 7–9.5 h
//   time in bed = need ÷ your usual sleep efficiency
//   bedtime    = wake − time in bed
//
// The planner only swaps "your usual wake time" for the one you pick (or your
// alarm), so bedtime and the breakdown always describe the same night. A part
// the pipeline did not measure is a dash, never a zero.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/alarm_item.dart';
import '../../state/alarm_manager.dart';
import '../../state/alarm_mode.dart';
import '../../state/app_state.dart';
import '../../state/prefs.dart';
import '../profile/alarm.dart' show AlarmArmState, AlarmScreen;
import '../../data/local_repository.dart' show LocalRepository;
import '../../data/day_label.dart' show dayLabelOf;
import '../ui2.dart';
import 'alarm_mode_sheet.dart';
import 'home/battery_watch.dart' show BatteryWatch;
import 'home_screen.dart' show alarmArmOfContext, clock, go, repoOf;
import 'travel_plan_screen.dart' show TravelLink;

/// Tonight's sleep need, its parts, and the time in bed that covers it.
class SleepPlan {
  /// Tonight's need, minutes of SLEEP.
  final int? needMin;

  /// Your personal baseline need (free-night duration, 7–9.5 h).
  final int? baselineMin;

  /// What today's strain added. Null: no strain reading today — not a rest day.
  final int? strainMin;

  /// What today's naps took off. Null: no nap reading today.
  final int? napMin;

  /// Minutes in bed the need takes at your usual efficiency.
  final int? inBedMin;

  /// Your usual wake time, minute of day, as the coach learned it.
  final int? usualWakeMin;

  /// Your actual bedtime and wake time: the medians of your last seven
  /// recorded nights (three at least). Null under that.
  final int? habitBedMin, habitWakeMin;

  /// The average wake time of your last three recorded nights. The planner's
  /// wake time when no alarm is set for the morning.
  final int? recentWakeMin;

  const SleepPlan({
    this.needMin,
    this.baselineMin,
    this.strainMin,
    this.napMin,
    this.inBedMin,
    this.usualWakeMin,
    this.habitBedMin,
    this.habitWakeMin,
    this.recentWakeMin,
  });

  /// Sleep debt, as it ACTUALLY landed in [needMin]: the need less every
  /// other part. The pipeline clamps the sum to 6–11 h after adding, so this
  /// is the honest residual rather than the raw debt figure — the rows always
  /// add up to the need printed above them.
  int? get debtMin {
    if (needMin == null || baselineMin == null) return null;
    final residual =
        needMin! - baselineMin! - (strainMin ?? 0) + (napMin ?? 0);
    // A surplus is no debt: 0 or a time, never below.
    return residual < 0 ? 0 : residual;
  }

  /// Average time awake in bed: the gap between time in bed and sleep.
  int? get awakeMin =>
      needMin == null || inBedMin == null ? null : inBedMin! - needMin!;

  /// The bedtime that gives [inBedMin] in bed before [wakeMin].
  int? bedtimeFor(int? wakeMin) =>
      wakeMin == null || inBedMin == null ? null : (wakeMin - inBedMin!) % 1440;

  /// The optimal night: in bed early enough to cover the whole need before
  /// your usual wake time.
  int? get optimalBedMin => bedtimeFor(usualWakeMin);

  /// Your usual bedtime, the one "stay consistent" keeps: the time you really
  /// go to bed. Until a few nights give one, the optimal one.
  int? get usualBedMin => habitBedMin ?? optimalBedMin;

  /// The wake time that keeps you consistent: the time you really wake, until
  /// a few nights give one the usual wake time the coach learned.
  int? get consistentWakeMin => habitWakeMin ?? usualWakeMin;

  static int? _min(Object? v) => v is num ? v.round() : null;

  static Map<String, dynamic>? _value(Object? env) {
    if (env is! Map) return null;
    final v = env['value'];
    return v is Map ? v.cast<String, dynamic>() : null;
  }

  /// The rollup and the newest nights' wake times, read for the planner and
  /// Home alike. A repository that cannot list nights still gives a plan.
  static Future<SleepPlan> load(LocalRepository repo,
      [Map<String, dynamic>? insights]) async {
    final cd = insights ?? await repo.getInsights();
    var windows = const <Map<String, dynamic>>[];
    try {
      windows = await repo.sleepWindows(days: 14);
    } catch (_) {}
    return of(cd, windows: windows);
  }

  /// The average of the newest three wake times on [windows] (rows of
  /// `sleepWindows`, newest first), minute of day. A wake late in the evening
  /// counts as just before midnight, so 23:50 and 00:10 average to midnight.
  static int? averageRecentWakeMin(List<Map<String, dynamic>> windows,
      {int nights = 3}) {
    final mins = <int>[];
    for (final w in windows) {
      final ts = w['wake_ts'];
      if (ts is! num) continue;
      final t = DateTime.fromMillisecondsSinceEpoch(ts.toInt() * 1000);
      final m = t.hour * 60 + t.minute;
      mins.add(m >= 18 * 60 ? m - 1440 : m);
      if (mins.length == nights) break;
    }
    if (mins.isEmpty) return null;
    return (mins.reduce((a, b) => a + b) / mins.length).round() % 1440;
  }

  /// Read off the cross-day rollup (`getInsights()`), and the wake times of
  /// the newest nights ([windows], rows of `sleepWindows`).
  static SleepPlan of(Map<String, dynamic> insights,
      {List<Map<String, dynamic>> windows = const []}) {
    final recentWake = averageRecentWakeMin(windows);
    final coach = insights['sleep_coach'];
    if (coach is! Map) return SleepPlan(recentWakeMin: recentWake);
    final needSec = _value(coach['need'])?['need_sec'] as num?;
    final bed = _value(coach['bedtime'])?['bedtime_min_of_day'] as num?;
    final wake = _value(coach['wake'])?['wake_min_of_day'] as num?;
    final osdH = _value(insights['sleep_debt'])?['osd_hours'] as num?;
    return SleepPlan(
      needMin: needSec == null ? null : (needSec / 60).round(),
      // The same clamp the pipeline applies before it builds the need.
      baselineMin:
          osdH == null ? null : (osdH.toDouble().clamp(7.0, 9.5) * 60).round(),
      strainMin: _min(coach['strain_bonus_min']),
      napMin: _min(coach['nap_credit_min']),
      // wake = bedtime + time in bed, by construction (recommendedWake).
      inBedMin: bed == null || wake == null
          ? null
          : ((wake - bed) % 1440).round(),
      usualWakeMin: wake?.round(),
      habitBedMin: _min(coach['habit_bed_min']),
      habitWakeMin: _min(coach['habit_wake_min']),
      recentWakeMin: recentWake,
    );
  }
}

/// The alarms on My Schedule, or null where there is no app state to read.
List<AlarmItem>? alarmItemsOf(BuildContext c) {
  try {
    return c.read<AppState>().alarmManager.alarms;
  } catch (_) {
    return null;
  }
}

/// The morning the planner plans for: tomorrow from midday on, today before.
DateTime wakeDayOf(DateTime now) => now.hour >= 12
    ? DateTime(now.year, now.month, now.day + 1)
    : DateTime(now.year, now.month, now.day);

/// Whether an alarm on [items] that would ring on the next wake day is
/// skipped for it.
bool wakeDaySkipped(Iterable<AlarmItem> items, DateTime now) {
  final key = AlarmItem.dayKey(wakeDayOf(now));
  return items.any((a) => a.enabled && a.skipDay == key);
}

/// The wake time of the next wake day on [items]: tomorrow's from midday on,
/// today's before it. The earliest of the alarms that cover that day; null
/// when none does (an unscheduled day, or one whose alarm is skipped).
int? scheduledWakeMin(Iterable<AlarmItem> items, DateTime now) {
  final day = wakeDayOf(now);
  final key = AlarmItem.dayKey(day);
  int? best;
  for (final a in items) {
    if (!a.enabled) continue;
    final covers = a.days.isEmpty
        ? () {
            final next = a.nextOccurrence(now);
            return next != null &&
                next.year == day.year &&
                next.month == day.month &&
                next.day == day.day;
          }()
        : a.days.contains(day.weekday) && a.skipDay != key;
    if (!covers) continue;
    final m = a.hour * 60 + a.minute;
    if (best == null || m < best) best = m;
  }
  return best;
}

/// The band's armed alarm, as a minute of day, when it rings on the next wake
/// day. One armed for a later morning (the one after a skipped day) is not
/// this night's.
int? armedWakeMin((DateTime?, AlarmArmState)? alarm, DateTime now) {
  final at = alarm?.$1;
  if (at == null) return null;
  final day = wakeDayOf(now);
  if (at.year != day.year || at.month != day.month || at.day != day.day) {
    return null;
  }
  return at.hour * 60 + at.minute;
}

/// The first alarm of the next wake day: the earliest on My Schedule, else
/// the one the band has armed for it. Null with no alarm that morning.
int? firstAlarmWakeMin((DateTime?, AlarmArmState)? alarm,
    {Iterable<AlarmItem>? items, DateTime? now}) {
  final at = now ?? DateTime.now();
  if (items != null) {
    final scheduled = scheduledWakeMin(items, at);
    if (scheduled != null) return scheduled;
    // A skipped morning: the band may still hold that alarm for a moment.
    if (wakeDaySkipped(items, at)) return null;
  }
  return armedWakeMin(alarm, at);
}

/// The wake time typed in the planner for the next wake day, or null.
int? typedWakeMin(DateTime now) {
  final min = Prefs.getInt(Prefs.sleepPlannerWakeMin, -1);
  if (min < 0) return null;
  final day = Prefs.getString(Prefs.sleepPlannerWakeDay, '');
  return day == AlarmItem.dayKey(wakeDayOf(now)) ? min : null;
}

/// Keeps [min] as the next wake day's wake time; null forgets it.
void setTypedWakeMin(int? min, DateTime now) {
  Prefs.setInt(Prefs.sleepPlannerWakeMin, min ?? -1);
  Prefs.setString(
      Prefs.sleepPlannerWakeDay, min == null ? '' : AlarmItem.dayKey(wakeDayOf(now)));
}

/// The wake time the planner plans to. An alarm wins: the first one set is
/// the wake time, on the planner and on Home alike. With no alarm that
/// morning (none set, or skipped), one typed here for it, else the average
/// wake time of the last three nights, else your usual one.
int? plannedWakeMin(SleepPlan plan, (DateTime?, AlarmArmState)? alarm,
    {Iterable<AlarmItem>? items, DateTime? now}) {
  final at = now ?? DateTime.now();
  return firstAlarmWakeMin(alarm, items: items, now: at) ??
      typedWakeMin(at) ??
      plan.recentWakeMin ??
      plan.consistentWakeMin;
}

/// Whether the planner's goal is to keep the usual schedule rather than to
/// reach the sleep need.
bool get plannerKeepsConsistent =>
    Prefs.getString(Prefs.sleepPlannerGoal, 'optimize') == 'consistent';

/// Tonight's bedtime for the planner's goal: the usual one to stay consistent,
/// else the one that covers the sleep need before [wake]. The planner and Home
/// both read it, so they never suggest two bedtimes.
int? plannedBedMin(SleepPlan plan, int? wake) =>
    plannerKeepsConsistent ? plan.usualBedMin : plan.bedtimeFor(wake);

/// `8:43`; with [sign], `+0:12` / `−0:05`.
String hMm(int? min, {bool sign = false}) {
  if (min == null) return '--';
  final a = min.abs();
  final s = '${a ~/ 60}:${(a % 60).toString().padLeft(2, '0')}';
  if (!sign) return min < 0 ? '−$s' : s;
  return '${min < 0 ? '−' : '+'}$s';
}

/// The id of the alarm the planner sets: one night's wake-up, kept apart from
/// the repeating ones on My Schedule.
const String kPlannerAlarmId = 'planner';

class SleepPlannerScreen extends StatefulWidget {
  /// Tests: the answer to "will the band last the night" without a band.
  @visibleForTesting
  final bool? lowBattery;

  const SleepPlannerScreen({super.key, this.lowBattery});

  @override
  State<SleepPlannerScreen> createState() => _SleepPlannerScreenState();
}

class _SleepPlannerScreenState extends State<SleepPlannerScreen> {
  /// The page's natural height above the dock: below this it scales down.
  static const double _minBodyH = 500;

  SleepPlan? _plan;

  /// The warning is put away for one night: the wake day it was closed for.
  late String _dismissedFor = Prefs.getString(Prefs.plannerLowBatteryDismissed, '');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    var plan = const SleepPlan();
    if (repo != null) {
      try {
        plan = await SleepPlan.load(repo);
      } catch (_) {
        // A failed read is an empty plan: every number a dash.
      }
    }
    if (mounted) setState(() => _plan = plan);
  }

  AlarmManager? get _mgr {
    try {
      return context.read<AppState>().alarmManager;
    } catch (_) {
      return null;
    }
  }

  AlarmItem? get _alarm {
    final items = _mgr?.alarms ?? const <AlarmItem>[];
    for (final a in items) {
      if (a.id == kPlannerAlarmId && a.enabled) return a;
    }
    return null;
  }

  /// The wake time, then the question the original asks: just the wake time,
  /// or an alarm too.
  Future<void> _pickWake(int? current) async {
    final t = await pickTime(
      context,
      initial: current == null
          ? const TimeOfDay(hour: 7, minute: 0)
          : TimeOfDay(hour: current ~/ 60, minute: current % 60),
      title: 'Wake time',
    );
    if (t == null || !mounted) return;
    final min = t.hour * 60 + t.minute;
    setTypedWakeMin(min, DateTime.now());
    setState(() {});
    final alarm = await AppSheet.open<bool>(
      context,
      bare: true,
      builder: (_) => _AskAlarm(wake: min),
    );
    // With an alarm, the alarm is the wake time: skipping it later must not
    // leave this one standing in its place.
    if (alarm == true && mounted) {
      setTypedWakeMin(null, DateTime.now());
      await _setAlarm(min);
    }
  }

  /// Arms the planner's alarm for [wake], asking its mode first.
  Future<void> _setAlarm(int wake) async {
    final mode =
        await openAlarmModeSheet(context, current: _alarm?.mode ?? AlarmMode.exact);
    final mgr = _mgr;
    if (mode == null || mgr == null) return;
    final item = AlarmItem(
      id: kPlannerAlarmId,
      hour: wake ~/ 60,
      minute: wake % 60,
      label: 'Sleep Planner',
      mode: mode,
    );
    if (mgr.alarms.any((a) => a.id == kPlannerAlarmId)) {
      await mgr.updateAlarm(item);
    } else {
      await mgr.addAlarm(item);
    }
    if (mounted) setState(() {});
  }

  /// The switch speaks for every alarm of the next wake day, not only the
  /// planner's own: off turns the planner's alarm off and skips that morning
  /// on My Schedule; on rings a skipped morning after all, else sets one.
  Future<void> _toggleAlarm(bool on, int? wake) async {
    final mgr = _mgr;
    if (mgr == null) return;
    final now = DateTime.now();
    final key = AlarmItem.dayKey(wakeDayOf(now));
    if (!on) {
      await mgr.toggleAlarm(kPlannerAlarmId, false);
      for (final a in [...mgr.alarms]) {
        if (a.id == kPlannerAlarmId || !a.enabled || a.days.isEmpty) continue;
        if (a.days.contains(wakeDayOf(now).weekday) && a.skipDay != key) {
          await mgr.skipNext(a.id, now);
        }
      }
      if (mounted) setState(() {});
      return;
    }
    final skipped = [
      for (final a in mgr.alarms)
        if (a.enabled && a.skipDay == key) a.id
    ];
    if (skipped.isNotEmpty) {
      for (final id in skipped) {
        await mgr.clearSkip(id);
      }
      if (mounted) setState(() {});
      return;
    }
    if (wake == null) return _pickWake(null);
    await _setAlarm(wake);
  }

  Future<void> _pickGoal() async {
    final goal = await AppSheet.open<String>(
      context,
      bare: true,
      builder: (_) => const _GoalSheet(),
    );
    if (goal == null) return;
    Prefs.setString(Prefs.sleepPlannerGoal, goal);
    if (mounted) setState(() {});
  }

  /// `11:31 PM`, the way a sentence says a time (the bar keeps the clock's own).
  static String _said(int min) {
    final h = min ~/ 60 % 24, m = min % 60;
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:${m.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final plan = _plan ?? const SleepPlan();
    final alarm = alarmArmOfContext(c);
    final items = _mgr?.alarms ?? const <AlarmItem>[];
    final now = DateTime.now();
    final wake = plannedWakeMin(plan, alarm, items: items, now: now);
    final consistent = plannerKeepsConsistent;
    final usualWake = plan.usualWakeMin;
    final usualBed = plan.usualBedMin;
    var bed = plannedBedMin(plan, wake);
    // Anywhere inside the window, past the suggested bedtime and still before
    // the wake time: it is now, however long the window is.
    final nowMin = now.hour * 60 + now.minute;
    var isNow = false;
    if (bed != null && wake != null) {
      final left = (wake - nowMin) % 1440;
      if (left > 0 && left < (wake - bed) % 1440) {
        isNow = true;
        bed = nowMin;
      }
    }
    final inBed = bed == null || wake == null ? null : (wake - bed) % 1440;
    final planAlarm = _alarm;
    // This night's alarm only: the band's next one may be for a later morning.
    final armedAt = planAlarm != null
        ? planAlarm.hour * 60 + planAlarm.minute
        : firstAlarmWakeMin(alarm, items: items, now: now);
    final skipped = armedAt == null && wakeDaySkipped(items, now);
    final scheduleOn = items.any((a) => a.enabled && a.id != kPlannerAlarmId);

    // How much of the need the night in bed covers, at your usual efficiency.
    final covers = inBed == null || plan.inBedMin == null || plan.inBedMin! <= 0
        ? null
        : (inBed / plan.inBedMin! * 100).round();
    final String headline;
    if (consistent) {
      final needPart = covers == null || wake == null
          ? ''
          : covers >= 100
              ? ' It covers your full Sleep Need by ${_said(wake)}.'
              : ' It covers $covers% of your Sleep Need by ${_said(wake)}.';
      headline = usualBed == null || bed == null
          ? 'Sleep Planner needs a few nights to learn your usual bedtime.'
          : isNow
              ? 'Try getting to bed now to stay close to your usual bedtime '
                  'of ${_said(usualBed)}.$needPart'
              : 'Try getting to bed by ${_said(bed)}, your usual time, to '
                  'stay consistent.$needPart';
    } else {
      // Late in the evening there may no longer be time for the whole need:
      // promise only the share the hours left can still cover.
      final share = covers == null || covers >= 100
          ? 'achieve 100% Sleep Need'
          : 'get $covers% of your Sleep Need';
      headline = plan.needMin == null || bed == null || wake == null
          ? 'Sleep Planner needs a few nights to learn your sleep need.'
          : isNow
              ? 'Try getting to bed now to $share by ${_said(wake)}.'
              : 'Try getting to bed by ${_said(bed)} to $share by '
                  '${_said(wake)}.';
    }

    Widget dockButton(String label, String value, VoidCallback onTap) => Expanded(
          child: Pressable(
            onTap: onTap,
            semanticLabel: '$label $value',
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                  horizontal: S.x3, vertical: S.x3),
              decoration: BoxDecoration(
                color: Color.alphaBlend(C.slate.withValues(alpha: .35), p.bg),
                borderRadius: R.rSm,
                border: Border.all(
                    color: C.char.withValues(alpha: .7), width: S.half),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(label,
                      textAlign: TextAlign.center,
                      style: F.caps.copyWith(
                          color: p.ink3,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2)),
                  const SizedBox(height: S.x2),
                  Text(value,
                      style: F.head.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .5)),
                ],
              ),
            ),
          ),
        );

    final night = dayLabelOf(wakeDayOf(now));
    return BatteryWatch(
      wakeMin: wake,
      builder: (c, watched) {
        final low = widget.lowBattery ?? watched;
        final warn = low && wake != null && _dismissedFor != night;
        return Scaffold(
      body: Stack(children: [
        // Full screen deep slate-to-obsidian gradient
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.alphaBlend(C.slate.withValues(alpha: .45), p.bg),
                  Color.alphaBlend(C.char.withValues(alpha: .6), p.bg),
                  p.bg,
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
          ),
        ),
        SafeArea(
          child: Column(children: [
            Expanded(
              // One fixed page. The spare height is shared between the
              // groups; a phone too short for it scales the page down rather
              // than scrolling it.
              child: LayoutBuilder(builder: (c, box) {
                // Larger system text needs a taller page before it scales.
                final minH = _minBodyH * MediaQuery.textScalerOf(c).scale(1);
                return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: box.maxWidth,
                  height: box.maxHeight < minH ? minH : box.maxHeight,
                  child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: S.x4),
                  child: Column(children: [
                Row(children: [
                  Pressable(
                    onTap: () => Navigator.of(c).maybePop(),
                    semanticLabel: 'Back',
                    child: SizedBox(
                      width: S.tap,
                      height: S.tap,
                      child: Center(
                          child: BoldChevron(left: true, height: S.x4 + S.half, color: p.ink)),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Text('SLEEP PLANNER',
                          style: F.body.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.6)),
                    ),
                  ),
                  Pressable(
                    onTap: () => go(c, const AlarmScreen()),
                    semanticLabel: 'My schedule',
                    // The ring sits on the title's own line; ON / OFF hangs
                    // under it without taking any of the row's height.
                    child: SizedBox(
                      width: S.tap,
                      height: S.tap,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          // The calendar with a moon in it: the nightly
                          // schedule.
                          Container(
                            width: S.x8 + S.x1,
                            height: S.x8 + S.x1,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: p.ink, width: S.half),
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Icon(LucideIcons.calendar,
                                    size: I.md, color: p.ink),
                                Padding(
                                  padding:
                                      const EdgeInsets.only(top: S.x1 + S.half),
                                  child: Icon(LucideIcons.moon,
                                      size: S.x3, color: p.ink),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            top: S.tap - S.x1,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: S.x2, vertical: S.half / 2),
                              decoration: BoxDecoration(
                                color: p.ink.withValues(alpha: .12),
                                borderRadius: R.rSm,
                              ),
                              child: Text(scheduleOn ? 'ON' : 'OFF',
                                  style: F.over.copyWith(
                                      color: p.ink3,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.8)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: S.x2),
                Center(
                  child: Container(
                    width: S.x8 + S.x1,
                    height: S.x8 + S.x1,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: p.ink, width: S.half),
                    ),
                    padding: const EdgeInsets.all(S.half),
                    child: CustomPaint(
                        painter: LocusMarkPainter(ink: p.ink)),
                  ),
                ),
                const SizedBox(height: S.x4),
                // Three lines high whatever it says, so what is under it does
                // not move when the sentence changes length.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: S.x16 + S.x2),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: S.x6),
                    child: Text(headline,
                        textAlign: TextAlign.center,
                        style: F.head.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w500,
                            height: 1.3)),
                  ),
                ),
                const Spacer(flex: 1),
                Center(
                  child: Text('TOMORROW I WANT TO',
                      style: F.over.copyWith(
                          color: p.ink3, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
                ),
                const SizedBox(height: S.x2),
                Center(
                  child: Pressable(
                    onTap: _pickGoal,
                    semanticLabel: 'Planner goal',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: S.x8, vertical: S.x3),
                      decoration: BoxDecoration(
                        color: Color.alphaBlend(C.char.withValues(alpha: .5), p.bg),
                        borderRadius: R.rPill,
                        border: Border.all(color: p.ink, width: S.half),
                      ),
                      child: Text(
                          consistent ? 'STAY CONSISTENT' : 'REACH MY SLEEP NEED',
                          textAlign: TextAlign.center,
                          style: F.caps.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2)),
                    ),
                  ),
                ),
                const Spacer(flex: 2),
                // Drawn to fixed heights, and its times are already large.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1,
                  child: _PlannerBar(
                  bed: bed,
                  wake: wake,
                  bedLabel: isNow ? 'Now' : (bed == null ? '--' : clock(bed)),
                  wakeLabel: wake == null ? '--' : clock(wake),
                  inBedLabel: hMm(inBed),
                  recFrom: plan.optimalBedMin,
                  recTo: usualWake,
                  onWake: () => _pickWake(wake),
                  onInBed: () => showSleepRecommendation(c, plan),
                )),
                const Spacer(flex: 1),
                const Center(child: TravelLink()),
                const Spacer(flex: 1),
              ]),
                  ),
                ),
              );
              }),
            ),
            if (warn)
              _LowBatteryBanner(
                text: 'Charge your band so your alarm goes off by '
                    '${_said(wake).replaceAll(' ', ' ')}.',
                onClose: () {
                  Prefs.setString(Prefs.plannerLowBatteryDismissed, night);
                  setState(() => _dismissedFor = night);
                },
              ),
            // The alarm dock.
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                  S.x3, S.x3, S.x3, S.x3 + MediaQuery.paddingOf(c).bottom),
              decoration: BoxDecoration(
                color: Color.alphaBlend(C.slate.withValues(alpha: .45), p.bg),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(R.xl)),
                border: Border(
                  top: BorderSide(
                    color: p.ink.withValues(alpha: .08),
                    width: S.half,
                  ),
                ),
              ),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Row(children: [
                  StrapIcon(color: low ? C.recRed : p.ink, height: S.x5),
                  if (low) ...[
                    const SizedBox(width: S.x2),
                    Text('LOW\nBATTERY',
                        style: F.over.copyWith(
                            color: C.recRed,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .6,
                            height: 1.1)),
                  ],
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Text('ALARM',
                        style: F.body.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.6)),
                  ),
                  if (armedAt != null && alarm?.$2 == AlarmArmState.confirmed) ...[
                    const ConfirmedBadge(),
                    const SizedBox(width: S.x3),
                  ],
                  AppSwitch(
                    armedAt != null,
                    (v) => _toggleAlarm(v, wake),
                    semanticLabel: 'Alarm',
                  ),
                ]),
                const SizedBox(height: S.x3),
                Row(children: [
                  dockButton(
                      'ALARM SET TO',
                      armedAt != null
                          ? clock(armedAt)
                          : (skipped ? 'SKIPPED' : 'OFF'),
                      () => planAlarm != null && wake != null
                          ? _setAlarm(wake)
                          : _toggleAlarm(true, wake)),
                  const SizedBox(width: S.x5),
                  dockButton('WAKE TIME SET TO', wake == null ? '--' : clock(wake),
                      () => _pickWake(wake)),
                ]),
              ]),
            ),
          ]),
        ),
      ]),
    );
      },
    );
  }
}

/// "Set an alarm too, or just the wake time?"
class _AskAlarm extends StatelessWidget {
  final int wake;
  const _AskAlarm({required this.wake});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      width: double.infinity,
      decoration: sheetGround,
      padding: EdgeInsets.fromLTRB(
          S.gutter, S.x3, S.gutter, S.x6 + MediaQuery.paddingOf(c).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SheetHandle(),
        const SizedBox(height: S.x4),
        Text('Wake time set to ${clock(wake)}',
            textAlign: TextAlign.center,
            style: F.t2.copyWith(color: p.ink, fontWeight: FontWeight.w500)),
        const SizedBox(height: S.x2),
        Text('Do you want an alarm too, or only to plan your night around it?',
            textAlign: TextAlign.center,
            style: F.body.copyWith(color: p.ink2, fontWeight: FontWeight.w400)),
        const SizedBox(height: S.x6),
        BigButton('SET AN ALARM', color: C.white, onTap: () => Navigator.of(c).pop(true)),
        const SizedBox(height: S.x3),
        BigButton('WAKE TIME ONLY',
            color: C.white, soft: true, onTap: () => Navigator.of(c).pop(false)),
      ]),
    );
  }
}

/// What the plan is for.
class _GoalSheet extends StatelessWidget {
  const _GoalSheet();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final current = Prefs.getString(Prefs.sleepPlannerGoal, 'optimize');
    Widget option(String id, String title, String sub) => Padding(
          padding: const EdgeInsets.only(bottom: S.x2),
          child: Pressable(
            onTap: () => Navigator.of(c).pop(id),
            semanticLabel: '$title. $sub',
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                  horizontal: S.x4, vertical: S.x6),
              decoration: BoxDecoration(
                color: Color.alphaBlend(C.char.withValues(alpha: .35), p.bg),
                borderRadius: R.rMd,
                border: Border.all(
                    color: id == current ? p.ink : C.char.withValues(alpha: .9),
                    width: S.half),
              ),
              child: Column(children: [
                Text(title,
                    style: F.head.copyWith(
                        color: p.ink, fontWeight: FontWeight.w800, letterSpacing: 1.6)),
                const SizedBox(height: S.x2),
                Text(sub,
                    textAlign: TextAlign.center,
                    style: F.body.copyWith(color: p.ink2, fontWeight: FontWeight.w400)),
              ]),
            ),
          ),
        );

    return Container(
      width: double.infinity,
      decoration: sheetGround,
      padding: EdgeInsets.fromLTRB(
          S.gutter, S.x3, S.gutter, S.x8 + MediaQuery.paddingOf(c).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SheetHandle(),
        const SizedBox(height: S.x4),
        Text('Tomorrow I want to',
            style: F.t2.copyWith(color: p.ink, fontWeight: FontWeight.w500)),
        const SizedBox(height: S.x5),
        option('optimize', 'REACH MY SLEEP NEED',
            'Bed early enough to get your full sleep need'),
        option('consistent', 'STAY CONSISTENT',
            'Bed at your usual time, from your own nights'),
      ]),
    );
  }
}

/// Where minute-of-day [t] stands on the night bar that runs from [bed] to
/// [wake] between [xl] and [xr]: minutes after bedtime, or up to [lead] before
/// it, kept between [min] and [max]. Null with no bed, wake or time.
@visibleForTesting
double? nightBarX(
  int? t, {
  required int? bed,
  required int? wake,
  required double xl,
  required double xr,
  required double min,
  required double max,
  int lead = 6 * 60,
}) {
  if (t == null || bed == null || wake == null) return null;
  final span = (wake - bed) % 1440;
  if (span == 0) return null;
  var rel = (t - bed) % 1440;
  if (rel > 1440 - lead) rel -= 1440;
  return (xl + rel / span * (xr - xl)).clamp(min, max);
}

/// The night as a bar: where it starts and ends, the time in bed between, and
/// under it the optimal window your own nights give. It slides a little under
/// a finger and springs back to the time in bed, centred, when let go.
class _PlannerBar extends StatefulWidget {
  final int? bed, wake, recFrom, recTo;
  final String bedLabel, wakeLabel, inBedLabel;
  final VoidCallback onWake, onInBed;

  const _PlannerBar({
    required this.bed,
    required this.wake,
    required this.bedLabel,
    required this.wakeLabel,
    required this.inBedLabel,
    required this.recFrom,
    required this.recTo,
    required this.onWake,
    required this.onInBed,
  });

  // Where the two ends of the night stand across the screen, and where the
  // times written over them are centred (a little inside the ends).
  static const _lo = .125, _hi = .875, _loText = .19, _hiText = .81;

  // Down the bar, from the top of the times.
  static const _labelsH = 72.0, _barTop = 100.0, _barH = 34.0, _height = 190.0;

  /// The furthest the bar slides: it gives less the further it is pulled.
  static const _reach = S.x16;

  /// How far before bedtime a time still reads as "before bed" on the bar,
  /// rather than as late the next day.
  static const _leadMin = 6 * 60;

  @override
  State<_PlannerBar> createState() => _PlannerBarState();
}

class _PlannerBarState extends State<_PlannerBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(vsync: this)
    ..addListener(() => setState(() {
          _dx = _from * (1 - Ease.emphasized.transform(_back.value));
        }));
  double _pull = 0, _dx = 0, _from = 0;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _drag(double dx) {
    _pull += dx;
    // Rubber band: follows the finger at first, then stiffens to _reach.
    const r = _PlannerBar._reach;
    setState(() => _dx = r * (2 / (1 + math.exp(-2 * _pull / r)) - 1));
  }

  void _release(double _) {
    _pull = 0;
    // A cancel also comes as the page closes: nothing to spring back then.
    if (_dx == 0) return;
    _from = _dx;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final bed = widget.bed, wake = widget.wake;
    _back.duration = motion(c, Motion.slow);
    return SideDrag(
      onStart: _back.stop,
      onDrag: _drag,
      onRelease: _release,
      child: Transform.translate(
        offset: Offset(_dx, 0),
        child: LayoutBuilder(builder: (c, box) {
          final w = box.maxWidth + S.gutter * 2;
          // In this widget's own coordinates (the screen's, less the gutter).
          double x(double f) => w * f - S.gutter;
          final xl = x(_PlannerBar._lo), xr = x(_PlannerBar._hi);
          // A time on the bar's own scale: minutes after bedtime, or up to
          // [lead] before it. Kept on screen.
          double? xAt(int? t, {int lead = _PlannerBar._leadMin}) => nightBarX(
                t,
                bed: bed,
                wake: wake,
                xl: xl,
                xr: xr,
                min: S.x2 - S.gutter,
                max: w - S.gutter - S.x2,
                lead: lead,
              );

          Widget time(String t, String caption, double cx,
                  {VoidCallback? onTap}) =>
              Positioned(
                left: cx - S.x16,
                width: S.x16 * 2,
                top: 0,
                height: _PlannerBar._labelsH,
                child: Pressable(
                  onTap: onTap,
                  semanticLabel: '$caption $t',
                  child: Column(children: [
                    Text(t,
                        style: F.n34
                            .copyWith(color: p.ink, fontWeight: FontWeight.w800)),
                    const SizedBox(height: S.x2),
                    Text(caption,
                        textAlign: TextAlign.center,
                        style: F.over.copyWith(
                            color: p.ink3,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .9)),
                  ]),
                ),
              );

          // The optimal bedtime can sit far BEFORE the chosen one (a big need,
          // after a hard day, asks for a very early night). Within a day of it
          // it is simply off the left of the bar, so it is placed there rather
          // than wrapped round to the right — which put it after the wake time
          // and made the whole window vanish.
          final from = xAt(widget.recFrom, lead: 12 * 60), to = xAt(widget.recTo);
          final haveRec = from != null && to != null && to > from;
          // The times themselves are known whenever the plan has them, on the
          // bar or not. Only a plan with no times is "not enough nights".
          final haveTimes = widget.recFrom != null && widget.recTo != null;
          final muted = C.dialSleep.withValues(alpha: .85);
          const barTop = _PlannerBar._barTop, barH = _PlannerBar._barH;
          return SizedBox(
            height: _PlannerBar._height,
            child: Stack(clipBehavior: Clip.none, children: [
              time(widget.bedLabel, 'SUGGESTED\nTIME TO BED',
                  x(_PlannerBar._loText)),
              time(widget.wakeLabel, 'YOUR\nWAKE TIME', x(_PlannerBar._hiText),
                  onTap: widget.onWake),
              Positioned(
                left: -S.gutter,
                right: -S.gutter,
                top: 0,
                height: _PlannerBar._height,
                child: CustomPaint(
                  painter: _BarPaint(
                    ink: p.ink,
                    stripe: p.ink.withValues(alpha: .3),
                    band: Color.alphaBlend(C.char.withValues(alpha: .85), p.bg),
                    dash: p.ink3,
                    xl: w * _PlannerBar._lo,
                    xr: w * _PlannerBar._hi,
                    from: haveRec ? from + S.gutter : null,
                    to: haveRec ? to + S.gutter : null,
                    barTop: barTop,
                    barH: barH,
                    dropFrom: _PlannerBar._labelsH + S.half,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: barTop - S.x5 - S.half,
                child: Text('TIME IN BED',
                    textAlign: TextAlign.center,
                    style: F.over.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2)),
              ),
              // The time in bed opens what it is made of.
              Positioned(
                left: 0,
                right: 0,
                top: barTop - S.x1 - S.half,
                child: Center(
                  child: Pressable(
                    onTap: widget.onInBed,
                    semanticLabel:
                        'Time in bed ${widget.inBedLabel}. How it is made',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: S.x5, vertical: S.x2),
                      decoration: BoxDecoration(
                        color:
                            Color.alphaBlend(C.char.withValues(alpha: .95), p.bg),
                        borderRadius: R.rMd,
                        border: Border.all(color: p.ink, width: S.half),
                      ),
                      child: Text(widget.inBedLabel,
                          style: F.n24.copyWith(
                              color: p.ink, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              ),
              // The optimal night your own nights give, or why there is none.
              Positioned(
                left: 0,
                right: 0,
                top: barTop + barH + S.x4,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('OPTIMAL',
                        style: F.caps.copyWith(
                            color: muted,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1)),
                    const SizedBox(height: S.x1),
                    if (haveTimes)
                      Text(
                          '${clock(widget.recFrom!)} – ${clock(widget.recTo!)}',
                          style: F.num(F.cap).copyWith(color: p.ink3))
                    else
                      Text(
                          'Three nights of sleep needed to calculate\n'
                          'optimal bed and wake times.',
                          textAlign: TextAlign.center,
                          style: F.over.copyWith(
                              color: muted,
                              fontWeight: FontWeight.w500,
                              height: 1.5)),
                  ]),
                ),
              ),
            ]),
          );
        }),
      ),
    );
  }
}

class _BarPaint extends CustomPainter {
  final Color ink, stripe, band, dash;
  final double xl, xr, barTop, barH, dropFrom;
  final double? from, to;
  _BarPaint({
    required this.ink,
    required this.stripe,
    required this.band,
    required this.dash,
    required this.xl,
    required this.xr,
    required this.from,
    required this.to,
    required this.barTop,
    required this.barH,
    required this.dropFrom,
  });

  @override
  void paint(Canvas canvas, Size size) {
    void dashed(Path path, Paint paint, double on, double off) {
      for (final m in path.computeMetrics()) {
        for (var d = 0.0; d < m.length; d += on + off) {
          canvas.drawPath(m.extractPath(d, d + on), paint);
        }
      }
    }

    final line = Paint()
      ..color = dash
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    // The dashed drops from the times to the ends of the bar.
    for (final x in [xl, xr]) {
      dashed(Path()..moveTo(x, dropFrom)..lineTo(x, barTop), line, S.x1, S.x1);
    }
    // The band, edge to edge, hatched between the two ends.
    final run = Rect.fromLTRB(-size.width, barTop, size.width * 2, barTop + barH);
    canvas.drawRect(run, Paint()..color = band);
    final edge = Paint()
      ..color = ink.withValues(alpha: .16)
      ..strokeWidth = 1;
    for (final y in [barTop, barTop + barH]) {
      canvas.drawLine(Offset(run.left, y), Offset(run.right, y), edge);
    }
    const inset = S.x1 + S.half;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(xl, barTop + inset, xr, barTop + barH - inset));
    final hatch = Paint()
      ..color = stripe
      ..strokeWidth = 2;
    final h = barH - inset * 2;
    for (var x = xl - h; x < xr; x += S.x2 + S.x1) {
      canvas.drawLine(Offset(x, barTop + barH - inset), Offset(x + h, barTop + inset), hatch);
    }
    canvas.restore();
    final end = Paint()
      ..color = ink
      ..strokeWidth = 3;
    for (final x in [xl, xr]) {
      canvas.drawLine(Offset(x, barTop + inset), Offset(x, barTop + barH - inset), end);
    }

    final f = from, t = to;
    final top = barTop + barH + S.x2;
    final y = top + S.x5;
    final mid = size.width / 2, gap = S.x16 + S.x2;
    if (f != null && t != null) {
      // The recommended window: a dashed bracket under the bar.
      const r = S.x3;
      final left = Path()
        ..moveTo(f, top)
        ..lineTo(f, y - r)
        ..quadraticBezierTo(f, y, f + r, y)
        ..lineTo(math.max(f + r, mid - gap), y);
      final right = Path()
        ..moveTo(math.min(t - r, mid + gap), y)
        ..lineTo(t - r, y)
        ..quadraticBezierTo(t, y, t, y - r)
        ..lineTo(t, top);
      dashed(left, line, S.x1, S.x1);
      dashed(right, line, S.x1, S.x1);
    } else {
      // Nothing to recommend yet: a dashed rule each side of the word.
      dashed(Path()..moveTo(xl, y)..lineTo(mid - S.x10, y), line, S.x1, S.x1);
      dashed(Path()..moveTo(mid + S.x10, y)..lineTo(xr, y), line, S.x1, S.x1);
    }
  }

  @override
  bool shouldRepaint(_BarPaint old) =>
      old.xl != xl || old.xr != xr || old.from != from || old.to != to;
}

/// YOUR SLEEP RECOMMENDATION: what the time in bed is made of, opened from
/// the time in bed itself. A dialog: a line on how it is worked out, then a
/// mint-tinted panel with the need, its parts, the time awake and the time in
/// bed they add up to.
Future<void> showSleepRecommendation(BuildContext c, SleepPlan plan) =>
    showAppDialog<void>(
      c,
      builder: (_) => _RecommendationDialog(plan),
    );

class _RecommendationDialog extends StatelessWidget {
  final SleepPlan plan;
  const _RecommendationDialog(this.plan);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final caps = F.caps.copyWith(color: p.ink);
    final sub = F.caps.copyWith(color: p.ink3);
    final val = F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700);
    final subNum = F.body.copyWith(color: p.ink2, fontWeight: FontWeight.w600);

    Widget row(String label, String value, {bool minor = false}) => Padding(
          padding: EdgeInsets.only(
              left: minor ? S.x2 : 0, top: S.x2, bottom: S.x2),
          child: Row(children: [
            Expanded(child: Text(label, style: minor ? sub : caps)),
            Text(value, style: minor ? subNum : val),
          ]),
        );

    return SheetFrame(children: [
      const SheetHeading('Your sleep recommendation',
          body: 'Locus uses your own nights — how long you sleep when nothing '
              'cuts it short, and how efficiently you sleep — to set a time in '
              'bed that covers tonight’s sleep need, including what today’s '
              'strain, recent sleep debt and naps add or take away.'),
      const SizedBox(height: S.x5),
            Container(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x4),
              decoration: BoxDecoration(
                // The old mint panel, as a tint on the dark card.
                color: Color.alphaBlend(C.optimal.withValues(alpha: .1), p.card),
                borderRadius: R.rSm,
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                row('SLEEP NEED', hMm(plan.needMin)),
                _Dashes(p.ink3),
                row('BASELINE', hMm(plan.baselineMin), minor: true),
                row('RECENT STRAIN', hMm(plan.strainMin, sign: true),
                    minor: true),
                row('SLEEP DEBT', hMm(plan.debtMin, sign: true), minor: true),
                // A nap credit takes sleep OFF the need.
                row('RECENT NAPS',
                    plan.napMin == null ? '--' : '−${hMm(plan.napMin)}',
                    minor: true),
                _Dashes(p.ink3),
                row('SLEEP GOAL', hMm(plan.needMin)),
                row('AVERAGE AWAKE TIME', hMm(plan.awakeMin, sign: true)),
                const SizedBox(height: S.x2),
                Container(height: S.half, color: p.ink),
                const SizedBox(height: S.x4),
                Row(children: [
                  Expanded(
                      child: Text('RECOMMENDED\nTIME IN BED', style: caps)),
                  Text(hMm(plan.inBedMin),
                      style: F.n34.copyWith(
                          color: p.ink, fontWeight: FontWeight.w700)),
                ]),
              ]),
            ),
      const SizedBox(height: SH.toButtons),
      SheetActions(go: 'Done', onGo: () => Navigator.of(c).pop()),
    ]);
  }
}

/// A dashed rule across the panel.
class _Dashes extends StatelessWidget {
  final Color color;
  const _Dashes(this.color);

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x1),
        child: SizedBox(
          height: S.half,
          width: double.infinity,
          child: CustomPaint(painter: _DashPainter(color)),
        ),
      );
}

class _DashPainter extends CustomPainter {
  final Color color;
  const _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.height;
    const dash = S.x2, gap = S.x1;
    for (var x = 0.0; x < size.width; x += dash + gap) {
      canvas.drawLine(Offset(x, size.height / 2),
          Offset((x + dash).clamp(0, size.width), size.height / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// "Band battery low": a red banner over the alarm dock, its pointer tail
/// over the band icon, closed with the cross.
class _LowBatteryBanner extends StatelessWidget {
  final String text;
  final VoidCallback onClose;
  const _LowBatteryBanner({required this.text, required this.onClose});

  @override
  Widget build(BuildContext c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x3, 0, S.x3, 0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x2, S.x3),
          decoration:
              const BoxDecoration(color: C.recRed, borderRadius: R.rSm),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Band battery low',
                        style: F.body.copyWith(
                            color: C.white, fontWeight: FontWeight.w800)),
                    const SizedBox(height: S.x1),
                    Text(text, style: F.cap.copyWith(color: C.white)),
                  ]),
            ),
            Pressable(
              onTap: onClose,
              semanticLabel: 'Dismiss for tonight',
              child: const SizedBox(
                width: S.tap - S.x4,
                height: S.tap - S.x4,
                child: Center(
                    child: Icon(LucideIcons.x, size: I.md, color: C.white)),
              ),
            ),
          ]),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: S.x6),
            child: CustomPaint(
                size: const Size(S.x3 + S.x1, S.x2), painter: _TailPaint()),
          ),
        ),
      ]),
    );
  }
}

/// The banner's pointer: a small triangle hanging from its foot.
class _TailPaint extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width / 2, size.height)
        ..close(),
      Paint()..color = C.recRed,
    );
  }

  @override
  bool shouldRepaint(_TailPaint o) => false;
}
