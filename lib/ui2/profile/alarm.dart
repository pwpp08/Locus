// The band alarm screen: a list of alarms laid out as the phone clock's, a +
// to add one, each opening its editor (alarm_editor.dart). The band's state,
// phone sync, shake to stop, test and cancel sit behind the page's menu.

import 'dart:io' show Platform;
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/day_label.dart' show calendarDaysBetween;
import '../../l10n/app_localizations.dart';
import '../../models/alarm_item.dart';
import '../../state/alarm_manager.dart';
import '../../state/alarm_mode.dart';
import '../../state/alarm_schedule.dart';
import '../../state/app_state.dart';
import '../../state/clock_format.dart' show formatClock;
import '../screens/home_screen.dart' show go, weekdayShortName;
import '../ui2.dart';
import 'alarm_dismiss_screen.dart' show openAlarmDismissChallenge;
import 'alarm_editor.dart' show nextAlarmText, openAlarmEditor;

/// What we actually know about the armed alarm.
enum AlarmArmState {
  /// Nothing armed.
  none,

  /// Written to the band; its confirmation event may still be in flight.
  pending,

  /// The band confirmed receipt of the alarm.
  confirmed,

  /// Armed, but unconfirmed.
  unknown,
}

/// The armed instant and what we know about it. Shared by this screen and
/// Home's door so the two can never disagree. Reading it arms nothing.
(DateTime?, AlarmArmState) alarmArmOf(AppState app) {
  final plan = app.alarmManager.computeNextArmedPlan(DateTime.now());
  if (plan != null) {
    return (
      plan.time,
      app.alarmConfirmed
          ? AlarmArmState.confirmed
          : app.alarmPending
              ? AlarmArmState.pending
              : AlarmArmState.unknown,
    );
  }
  final epoch = app.alarmEpoch;
  if (epoch == null) return (null, AlarmArmState.none);
  return (
    DateTime.fromMillisecondsSinceEpoch(epoch * 1000),
    app.alarmConfirmed
        ? AlarmArmState.confirmed
        : app.alarmPending
            ? AlarmArmState.pending
            : AlarmArmState.unknown,
  );
}

/// The next armed alarm and its state, as an "At a glance" tile.
Widget alarmGlanceCard(BuildContext c, DateTime? at, AlarmArmState state,
        {DateTime? now}) =>
    _AlarmTick.wrap(at, now, (n) {
      final l = AppLocalizations.of(c);
      return SignalCard(
        LucideIcons.alarmClock,
        AlarmScreenView._stateColor(state),
        l?.alarmNavTitle ?? 'Alarm',
        at == null
            ? (l?.alarmStateNotSet ?? 'Not set')
            : AlarmScreenView._hhmm(at),
        sub: at == null
            ? (l?.alarmSetAnAlarm ?? 'Set an alarm')
            : at.isAfter(n)
                ? '${AlarmScreenView._whichDay(c, at, n)} · '
                    '${AlarmScreenView._localizedStateLabel(c, state)}'
                : (l?.alarmGlanceInThePast ?? 'Fired or missed'),
        onTap: () => go(c, const AlarmScreen()),
      );
    });

/// How long until [at] rings, read off [now]: "Rings in 7 h 32 min". Rounded
/// up to the minute, so it never says "0 min" while a minute is left.
String alarmCountdownText(DateTime at, DateTime now) {
  final secs = at.difference(now).inSeconds;
  if (secs <= 0) return 'Ringing now';
  final m = (secs / 60).ceil();
  if (m < 60) return 'Rings in $m min';
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? 'Rings in $h h' : 'Rings in $h h $r min';
}

/// The time left until the next alarm, kept current to the minute; "No alarm
/// set" without one. On top of My Schedule and on the start-sleep card.
class AlarmCountdown extends StatefulWidget {
  final DateTime? at;
  final TextStyle style;
  final TextAlign align;

  /// The clock, for a test; the real one when null (and then it ticks).
  final DateTime? now;

  /// "Next alarm in 7 hours 23 minutes" rather than "Rings in 7 h 23 min".
  final bool long;

  const AlarmCountdown(this.at,
      {super.key,
      required this.style,
      this.align = TextAlign.start,
      this.now,
      this.long = false});

  @override
  State<AlarmCountdown> createState() => _AlarmCountdownState();
}

class _AlarmCountdownState extends State<AlarmCountdown> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _next();
  }

  /// Wake on the next whole minute, when the figure changes.
  void _next() {
    _t?.cancel();
    if (widget.now != null || widget.at == null) return;
    final now = clock.now();
    final edge = DateTime(now.year, now.month, now.day, now.hour, now.minute + 1);
    _t = Timer(edge.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _next();
    });
  }

  @override
  void didUpdateWidget(AlarmCountdown old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at) _next();
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final at = widget.at;
    return Text(
      at == null
          ? 'No alarm set'
          : (widget.long ? nextAlarmText : alarmCountdownText)(
              at, widget.now ?? clock.now()),
      textAlign: widget.align,
      style: widget.style,
    );
  }
}

class _AlarmTick extends StatefulWidget {
  final DateTime? at;
  final Widget Function(DateTime now) build;

  const _AlarmTick(this.at, this.build);

  static Widget wrap(DateTime? at, DateTime? now,
          Widget Function(DateTime now) build) =>
      now != null ? build(now) : _AlarmTick(at, build);

  @override
  State<_AlarmTick> createState() => _AlarmTickState();
}

class _AlarmTickState extends State<_AlarmTick> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_AlarmTick old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at) _schedule();
  }

  void _schedule() {
    final now = clock.now();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    final at = widget.at;
    final next =
        at != null && at.isAfter(now) && at.isBefore(midnight) ? at : midnight;
    _t?.cancel();
    _t = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  Widget build(BuildContext c) => widget.build(clock.now());

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }
}

class AlarmScreen extends StatelessWidget {
  const AlarmScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final app = c.watch<AppState>();
    final (armedAt, state) = alarmArmOf(app);
    return AlarmScreenView(
      armedAt: armedAt,
      state: state,
      firedAt: app.alarmFiredAt,
      connected: app.isConnected,
      schedule: app.alarmSchedule,
      alarmManager: app.alarmManager,
      recheckActive: app.alarmRecheckActive,
      recheckDueAt: app.alarmRecheckDueAt,
      recheckProgress: app.alarmRecheckProgress,
      onConfirmAwake: app.confirmAwakeAfterChallenge,
      onToggleDay: (weekday, enabled) =>
          app.setScheduleDay(weekday: weekday, enabled: enabled),
      onSetDayTime: (weekday, hour, minute) =>
          app.setScheduleDay(weekday: weekday, hour: hour, minute: minute),
      onSetSmartWindow: (weekday, minutes) =>
          app.setScheduleDay(weekday: weekday, smartWindowMinutes: minutes),
      onTest: app.testAlarmBuzz,
      onCancel: app.disableAlarm,
    );
  }
}

class AlarmScreenView extends StatefulWidget {
  final DateTime? armedAt;
  final AlarmArmState state;
  final bool connected;
  final DateTime? firedAt;
  final DateTime? now;
  final List<AlarmScheduleEntry> schedule;
  final AlarmManager? alarmManager;
  final bool recheckActive;
  final DateTime? recheckDueAt;
  final double recheckProgress;
  final Future<void> Function()? onConfirmAwake;

  final Future<void> Function(int weekday, bool enabled)? onToggleDay;
  final Future<void> Function(int weekday, int hour, int minute)? onSetDayTime;
  final Future<void> Function(int weekday, int minutes)? onSetSmartWindow;
  final Future<void> Function()? onTest, onCancel;

  const AlarmScreenView({
    super.key,
    this.armedAt,
    this.state = AlarmArmState.none,
    this.connected = false,
    this.firedAt,
    this.now,
    this.schedule = const [],
    this.alarmManager,
    this.recheckActive = false,
    this.recheckDueAt,
    this.recheckProgress = 0,
    this.onConfirmAwake,
    this.onToggleDay,
    this.onSetDayTime,
    this.onSetSmartWindow,
    this.onTest,
    this.onCancel,
  });

  @override
  State<AlarmScreenView> createState() => _AlarmScreenViewState();

  /// The skip line's date for [a] at [now]; null once nothing is ahead.
  static String? skippedLabel(AlarmItem a, DateTime now) =>
      _AlarmScreenViewState.skippedLabel(a, now);

  @visibleForTesting
  static String stateLabel(AlarmArmState s) => switch (s) {
        AlarmArmState.confirmed => 'Confirmed',
        AlarmArmState.pending => 'Waiting',
        AlarmArmState.unknown => 'Not confirmed',
        AlarmArmState.none => 'Not set',
      };

  static String _localizedStateLabel(BuildContext c, AlarmArmState s) {
    final l = AppLocalizations.of(c);
    return switch (s) {
      AlarmArmState.confirmed => l?.alarmStateConfirmed ?? 'Confirmed',
      AlarmArmState.pending => l?.alarmStateWaiting ?? 'Waiting',
      AlarmArmState.unknown => l?.alarmStateNotConfirmed ?? 'Not confirmed',
      AlarmArmState.none => l?.alarmStateNotSet ?? 'Not set',
    };
  }

  static Color _stateColor(AlarmArmState s) => switch (s) {
        AlarmArmState.confirmed => C.optimal,
        AlarmArmState.pending => C.dialStrain,
        AlarmArmState.unknown => C.strainDown,
        AlarmArmState.none => C.dialStrain,
      };

  static IconData _stateIcon(AlarmArmState s) => switch (s) {
        AlarmArmState.confirmed => LucideIcons.badgeCheck,
        AlarmArmState.pending => LucideIcons.loader,
        AlarmArmState.unknown => LucideIcons.circleHelp,
        AlarmArmState.none => LucideIcons.alarmClock,
      };

  static String _hhmm(DateTime d) => _hhmmOf(d.hour, d.minute);

  static String _hhmmOf(int hour, int minute) => formatClock(hour, minute);

  static String _dayAndTime(BuildContext c, DateTime at) =>
      '${weekdayShortName(at.weekday, AppLocalizations.of(c))} ${_hhmm(at)}';

  static String _whichDay(BuildContext c, DateTime d, DateTime now) {
    final l = AppLocalizations.of(c);
    final days = calendarDaysBetween(now, d);
    if (days < 0) {
      return l?.alarmInThePast ??
          'In the past — it has already fired or been missed';
    }
    if (days == 0) return l?.alarmLaterToday ?? 'Later today';
    if (days == 1) return l?.alarmTomorrow ?? 'Tomorrow';
    return l?.alarmInDays(days) ?? 'In $days days';
  }
}

class _AlarmScreenViewState extends State<AlarmScreenView> {
  String? _skippedLabel(AlarmItem a) =>
      skippedLabel(a, widget.now ?? clock.now());

  /// "Thu 7 Nov" for a skip that is still ahead, else null. Ahead means the
  /// skipped ring's own time: at 07:01 on the morning a 07:00 alarm skipped,
  /// there is nothing left to skip and the line goes.
  static String? skippedLabel(AlarmItem a, DateTime now) {
    final key = a.skipDay;
    if (key == null) return null;
    final d = DateTime.tryParse(key);
    if (d == null ||
        !DateTime(d.year, d.month, d.day, a.hour, a.minute).isAfter(now)) {
      return null;
    }
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep',
      'Oct', 'Nov', 'Dec'];
    return '${wd[d.weekday - 1]} ${d.day} ${mo[d.month - 1]}';
  }

  /// A card's switch. Turning off a REPEATING alarm asks first: skip only its
  /// next morning, or turn it off.
  Future<void> _toggle(BuildContext c, AlarmItem alarm, bool on) async {
    final mgr = widget.alarmManager;
    if (mgr == null) return;
    if (on || alarm.isRingOnce) {
      await mgr.toggleAlarm(alarm.id, on);
      if (on) await mgr.clearSkip(alarm.id);
      return;
    }
    final now = widget.now ?? clock.now();
    final next = alarm.nextUnskipped(now);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final skipText = next != null &&
            next.year == tomorrow.year &&
            next.month == tomorrow.month &&
            next.day == tomorrow.day
        ? 'Skip tomorrow'
        : next == null
            ? null
            : 'Skip ${const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][next.weekday - 1]}';
    final pick = await AppSheet.show<String>(
      c,
      title: 'TURN OFF REPEATING ALARM?',
      child: _ChoiceList([
        if (skipText != null) ('skip', skipText),
        ('off', 'Turn off'),
        ('cancel', 'Cancel'),
      ]),
    );
    if (pick == 'skip') await mgr.skipNext(alarm.id, now);
    if (pick == 'off') await mgr.toggleAlarm(alarm.id, false);
  }

  /// One alarm: its time large, how it repeats and its name under it, and
  /// its switch. An alarm that is off, or skipping its next ring, greys out.
  Widget _alarmCard(BuildContext c, P p, AlarmItem alarm) {
    final skipped = alarm.enabled ? _skippedLabel(alarm) : null;
    final on = alarm.enabled && skipped == null;
    final sub = [
      if (!alarm.ring) 'No alarm' else alarm.repeatSummary(),
      if (alarm.label.trim().isNotEmpty && alarm.label != 'Alarm') alarm.label,
      if (alarm.ring && alarm.mode != AlarmMode.exact)
        alarm.mode.title[0] + alarm.mode.title.substring(1).toLowerCase(),
    ].join(' | ');
    final mgr = widget.alarmManager;
    return Pressable(
      onTap: mgr == null ? null : () => openAlarmEditor(c, mgr, alarm: alarm),
      semanticLabel: '${formatClock(alarm.hour, alarm.minute)}, $sub',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(S.x5, S.x4, S.x4, S.x4),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rXl),
        child: Row(children: [
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(formatClock(alarm.hour, alarm.minute),
                      style: F.n34.copyWith(
                          color: on ? p.ink : p.ink3,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: S.half),
                  Text(sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: F.body.copyWith(color: on ? p.ink2 : p.ink3)),
                  if (skipped != null)
                    Row(children: [
                      Flexible(
                        child: Text('Skipping $skipped',
                            style: F.cap.copyWith(color: p.ink2)),
                      ),
                      const SizedBox(width: S.x2),
                      TextAction('Undo',
                          () => widget.alarmManager?.clearSkip(alarm.id)),
                    ]),
                ]),
          ),
          const SizedBox(width: S.x3),
          AppSwitch(on, (v) => _toggle(c, alarm, v),
              semanticLabel:
                  'Alarm ${formatClock(alarm.hour, alarm.minute)} on'),
        ]),
      ),
    );
  }

  /// The page's menu: the armed state on the band, phone clock sync, shake
  /// to stop, and testing or cancelling the buzz.
  Future<void> _options(BuildContext c) {
    final mgr = widget.alarmManager;
    final at = widget.armedAt;
    final now = widget.now ?? DateTime.now();
    final l = AppLocalizations.of(c);
    final alarms = mgr?.alarms ?? const <AlarmItem>[];
    return AppSheet.show<void>(
      c,
      title: 'ALARM OPTIONS',
      child: ListenableBuilder(
        listenable: mgr ?? ValueNotifier(0),
        builder: (c, _) {
          final p = P.of(c);
          Widget more(
                  IconData icon, String title, String sub, Widget trailing) =>
              Row(children: [
                Icon(icon, size: I.lg, color: p.ink2),
                const SizedBox(width: S.x4),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: F.body.copyWith(
                                fontWeight: FontWeight.w600, color: p.ink)),
                        Text(sub,
                            style: F.cap.copyWith(color: p.ink3, height: 1.4)),
                      ]),
                ),
                const SizedBox(width: S.x2),
                trailing,
              ]);
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (at != null) ...[
                  Row(children: [
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l?.alarmNextLabel ?? 'ARMED ON STRAP',
                                style: F.over.copyWith(color: p.ink3)),
                            const SizedBox(height: S.x1),
                            Text(
                                '${AlarmScreenView._dayAndTime(c, at)} · '
                                '${AlarmScreenView._whichDay(c, at, now)}',
                                style: F.body.copyWith(color: p.ink)),
                          ]),
                    ),
                    if (widget.state == AlarmArmState.confirmed)
                      const ConfirmedBadge()
                    else
                      Pill(
                        AlarmScreenView._localizedStateLabel(c, widget.state),
                        AlarmScreenView._stateColor(widget.state),
                        icon: AlarmScreenView._stateIcon(widget.state),
                      ),
                  ]),
                  const SizedBox(height: S.x5),
                ],
                // iOS tells no app when the Clock app's alarms ring.
                if (!Platform.isIOS)
                  more(
                  LucideIcons.smartphone,
                  'Sync with system alarms',
                  mgr?.syncSystem == true && mgr?.systemAlarmTime != null
                      ? 'Next: ${AlarmScreenView._hhmm(mgr!.systemAlarmTime!)}'
                      : "Auto-sync from your phone's Clock app",
                  AppSwitch(mgr?.syncSystem ?? false,
                      (v) => mgr?.setSyncSystem(v),
                      semanticLabel: 'Sync with system alarms'),
                ),
                if (mgr != null) ...[
                  const SizedBox(height: S.x5),
                  more(
                    LucideIcons.vibrate,
                    'Shake to stop',
                    'Shake your wrist a few times to silence the buzz. Needs '
                        'the phone near and connected at alarm time; a double '
                        'tap on the band always works.',
                    AppSwitch(mgr.shakeToStop, (v) => mgr.setShakeToStop(v),
                        semanticLabel: 'Shake to stop'),
                  ),
                  if (mgr.shakeToStop && mgr.lastShakeWatch != null) ...[
                    const SizedBox(height: S.x1),
                    Padding(
                      padding: const EdgeInsets.only(left: I.lg + S.x4),
                      child: Text('Last alarm: ${mgr.lastShakeWatch}',
                          style: F.cap.copyWith(color: p.ink3)),
                    ),
                  ],
                  const SizedBox(height: S.x5),
                  more(
                    LucideIcons.shieldCheck,
                    'Hard dismiss',
                    'Requires 8 stronger wrist jolts to silence by shake, and '
                        '3 math problems plus a 1.5s hold to dismiss in the app.',
                    AppSwitch(mgr.hardDismiss, (v) => mgr.setHardDismiss(v),
                        semanticLabel: 'Hard dismiss'),
                  ),
                  const SizedBox(height: S.x5),
                  more(
                    LucideIcons.activity,
                    'Re-vibrate if no movement (5 min)',
                    'Checks for sustained movement or steps after the alarm. '
                        'If none is detected after 5 minutes, the band buzzes again.',
                    AppSwitch(
                        mgr.recheckNoMovement,
                        (v) => mgr.setRecheckNoMovement(v),
                        semanticLabel: 'Re-vibrate if no movement after 5 minutes'),
                  ),
                  if (mgr.recheckNoMovement && mgr.lastRecheckStatus != null) ...[
                    const SizedBox(height: S.x1),
                    Padding(
                      padding: const EdgeInsets.only(left: I.lg + S.x4),
                      child: Text('Last check: ${mgr.lastRecheckStatus}',
                          style: F.cap.copyWith(color: p.ink3)),
                    ),
                  ],
                  const SizedBox(height: S.x4),
                  BigButton(
                    'Test dismiss challenge',
                    icon: LucideIcons.lock,
                    color: C.dialStrain,
                    soft: true,
                    onTap: () {
                      Navigator.of(c).pop();
                      openAlarmDismissChallenge(context);
                    },
                  ),
                ],
                const SizedBox(height: S.x5),
                if (!widget.connected)
                  StatusCard(
                    l?.alarmNotConnectedTitle ?? 'The band is not connected',
                    l?.alarmNotConnectedBody ??
                        'Changing, testing or cancelling the alarm needs a live connection. An alarm that is already set still works; it lives on the band.',
                    icon: LucideIcons.bluetoothOff,
                  )
                else ...[
                  if (at != null) ...[
                    BigButton(
                      l?.alarmTestTheBuzz ?? 'Test the buzz',
                      icon: LucideIcons.vibrate,
                      color: C.dialStrain,
                      soft: true,
                      onTap: () => _runAction(c, widget.onTest,
                          l?.alarmBuzzingTheBand ?? 'Buzzing the band'),
                    ),
                    const SizedBox(height: S.x3),
                  ],
                  if (at != null || alarms.any((a) => a.enabled))
                    BigButton(
                      l?.alarmCancelTheAlarm ?? 'Cancel the alarm',
                      icon: LucideIcons.bellOff,
                      color: C.dialStrain,
                      soft: true,
                      onTap: () => _runAction(c, widget.onCancel,
                          l?.alarmCancelled ?? 'Alarm cancelled'),
                    ),
                ],
              ]);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final at = widget.armedAt;
    final fired = widget.firedAt;
    final now = widget.now ?? DateTime.now();
    final mgr = widget.alarmManager;
    final alarms = [...?mgr?.alarms]
      ..sort((a, b) => (a.hour * 60 + a.minute) - (b.hour * 60 + b.minute));
    final ahead = at != null && at.isAfter(now) ? at : null;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          // The page gradient every tab draws (DESIGN.md §2.1).
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.center,
            colors: [p.bgTop, p.bg],
          ),
        ),
        child: SafeArea(
          child: Stack(children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(
                  S.gutter, S.x2, S.gutter, S.x16 + S.x12),
              children: [
                Row(children: [
                  Pressable(
                    onTap: () => Navigator.of(c).maybePop(),
                    semanticLabel: 'Back',
                    child: SizedBox(
                      width: S.tap,
                      height: S.tap,
                      child: Center(
                          child: BoldChevron(
                              left: true, height: S.x5, color: p.ink)),
                    ),
                  ),
                  const Spacer(),
                  Pressable(
                    onTap: () => _options(c),
                    semanticLabel: 'Alarm options',
                    child: Container(
                      width: S.tap,
                      height: S.tap,
                      decoration:
                          BoxDecoration(color: p.card, shape: BoxShape.circle),
                      child: Icon(LucideIcons.ellipsisVertical,
                          size: I.md, color: p.ink),
                    ),
                  ),
                ]),
                const SizedBox(height: S.x4),
                Semantics(
                  header: true,
                  child:
                      Text('Alarm', style: F.display.copyWith(color: p.ink)),
                ),
                const SizedBox(height: S.x1),
                AlarmCountdown(
                  ahead,
                  now: widget.now,
                  long: true,
                  style: F.body.copyWith(color: p.ink2),
                ),
                if (ahead != null &&
                    widget.state == AlarmArmState.confirmed) ...[
                  const SizedBox(height: S.x3),
                  const Align(
                      alignment: Alignment.centerLeft,
                      child: ConfirmedBadge()),
                ],
                if (fired != null && calendarDaysBetween(fired, now) == 0) ...[
                  const SizedBox(height: S.x3),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Pill(
                        l?.alarmFiredAt(AlarmScreenView._hhmm(fired)) ??
                            'Fired at ${AlarmScreenView._hhmm(fired)}',
                        C.optimal,
                        icon: LucideIcons.alarmClockCheck),
                  ),
                ],
                if (widget.recheckActive) ...[
                  const SizedBox(height: S.x4),
                  Container(
                    padding: const EdgeInsets.all(S.x4),
                    decoration: BoxDecoration(
                      color: p.card,
                      borderRadius: R.rLg,
                      border: Border.all(
                        color: C.dialStrain.withValues(alpha: .45),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          const Icon(LucideIcons.activity,
                              size: I.md, color: C.dialStrain),
                          const SizedBox(width: S.x3),
                          Expanded(
                            child: Text(
                              'Checking for movement (${(widget.recheckProgress * 100).round()}%)',
                              style: F.body.copyWith(
                                  color: p.ink, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ]),
                        const SizedBox(height: S.x2),
                        Text(
                          widget.recheckDueAt != null
                              ? 'Will re-vibrate at ${AlarmScreenView._hhmm(widget.recheckDueAt!)} if you stay still.'
                              : 'Will re-vibrate after 5 minutes if you stay still.',
                          style: F.cap.copyWith(color: p.ink2),
                        ),
                        const SizedBox(height: S.x3),
                        BigButton(
                          mgr?.hardDismiss == false
                              ? "I'm awake"
                              : 'Dismiss (challenge)',
                          color: C.dialStrain,
                          onTap: () async {
                            if (mgr?.hardDismiss == false) {
                              await widget.onConfirmAwake?.call();
                            } else {
                              await openAlarmDismissChallenge(
                                c,
                                onCompleted: widget.onConfirmAwake,
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: S.x5),
                if (alarms.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: S.x8),
                    child: Text('No alarms yet. Tap + to add one.',
                        textAlign: TextAlign.center,
                        style: F.body.copyWith(color: p.ink3)),
                  ),
                for (final alarm in alarms) ...[
                  _alarmCard(c, p, alarm),
                  const SizedBox(height: S.x3),
                ],
              ],
            ),
            if (mgr != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: S.x6,
                child: Center(
                  child: Pressable(
                    onTap: () => openAlarmEditor(c, mgr),
                    semanticLabel: 'Add alarm',
                    child: Container(
                      width: S.x16,
                      height: S.x16,
                      decoration: BoxDecoration(
                        color: p.fill(C.dialStrain),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color:
                                p.fill(C.dialStrain).withValues(alpha: .35),
                            blurRadius: S.x6,
                          ),
                        ],
                      ),
                      child: Icon(LucideIcons.plus,
                          size: I.lg, color: p.inkOn(p.fill(C.dialStrain))),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  static Future<void> _runAction(
      BuildContext c, Future<void> Function()? action, String ok) async {
    if (action == null) return;
    try {
      await action();
      if (c.mounted) {
        ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(ok)));
      }
    } catch (e) {
      if (c.mounted) {
        ScaffoldMessenger.of(c).showSnackBar(
            SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))));
      }
    }
  }
}

/// Stacked one-line choices in a sheet, hairlines between them; pops the
/// chosen id. Compact rows, like a system action sheet.
class _ChoiceList extends StatelessWidget {
  final List<(String, String)> choices;
  const _ChoiceList(this.choices);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < choices.length; i++) ...[
        if (i > 0) Divider(height: 1, color: p.line),
        Pressable(
          onTap: () => Navigator.of(c).pop(choices[i].$1),
          semanticLabel: choices[i].$2,
          child: SizedBox(
            height: S.x12,
            width: double.infinity,
            child: Center(
              child: Text(choices[i].$2,
                  style: F.body.copyWith(
                      color: choices[i].$1 == 'cancel' ? p.ink2 : p.ink,
                      fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ],
    ]);
  }
}
