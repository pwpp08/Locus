import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../state/alarm_manager.dart';
import '../../../state/app_state.dart';
import '../../../state/clock_format.dart' show formatClockOf;
import '../../../theme/theme_switcher.dart' show themedRoute;
import '../../profile/alarm.dart' show AlarmArmState, AlarmScreen;
import '../../profile/alarm_editor.dart' show openAlarmEditor;
import '../../theme.dart' show C, F, I, P, R, S;
import '../../ui2.dart' show LucideIcons, Pressable, Surface;
import '../sleep_planner.dart' show SleepPlannerScreen;
import 'home_data.dart' show clock;

class HomeTonightsSleep extends StatelessWidget {
  final int? bedtimeMin;

  /// The recommended wake time (minute of day), shown when no alarm is set:
  /// a bedtime alone left the night without its other end.
  final int? wakeMin;

  /// [wakeMin] is an alarm on My Schedule the band has not armed yet, not a
  /// recommendation.
  final bool wakeIsAlarm;
  final (DateTime?, AlarmArmState)? alarm;

  /// The band's battery will probably not last until the wake time: the label
  /// under it says to charge first.
  final bool chargeBeforeBed;
  const HomeTonightsSleep(
      {super.key,
      required this.bedtimeMin,
      this.wakeMin,
      this.wakeIsAlarm = false,
      this.chargeBeforeBed = false,
      required this.alarm});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final at = alarm?.$1;
    final state = alarm?.$2 ?? AlarmArmState.none;
    final (String status, Color dot) = at == null
        ? ('ALARM OFF', p.ink3)
        : switch (state) {
            AlarmArmState.confirmed => ('CONFIRMED', C.recGreen),
            AlarmArmState.pending => ('SENDING TO BAND', C.recYellow),
            AlarmArmState.unknown => ('NOT CONFIRMED', C.recYellow),
            AlarmArmState.none => ('ALARM OFF', p.ink3),
          };
    void openAlarm() => Navigator.of(c).push(
        themedRoute((_) => const AlarmScreen(), name: 'AlarmScreen'));
    // With no alarm yet the list is empty, so "Set alarm" goes straight to
    // making one.
    void setAlarm() {
      AlarmManager? mgr;
      try {
        mgr = c.read<AppState>().alarmManager;
      } catch (_) {}
      if (at == null && mgr != null && mgr.alarms.isEmpty) {
        openAlarmEditor(c, mgr);
      } else {
        openAlarm();
      }
    }

    Widget half(IconData icon, String time, Widget under) =>
        Column(children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: I.md, color: p.ink2),
            const SizedBox(width: S.x2),
            Text(time,
                style: F.n24.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: S.half),
          under,
        ]);

    return Surface(
      pad: const EdgeInsets.fromLTRB(S.x4, S.half, S.x4, S.x3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Pressable(
          onTap: () => Navigator.of(c).push(
              themedRoute((_) => const SleepPlannerScreen(), name: 'SleepPlannerScreen')),
          semanticLabel: 'Tonight’s sleep',
          child: Row(children: [
            Expanded(
                child: Text('TONIGHT’S SLEEP',
                    style: F.caps.copyWith(color: p.ink, letterSpacing: .5))),
            Icon(LucideIcons.chevronRight, size: I.sm, color: p.ink3),
          ]),
        ),
        const SizedBox(height: S.x2),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
            child: half(
              LucideIcons.sunset,
              bedtimeMin == null ? '--' : clock(bedtimeMin),
              Text('RECOMMENDED\nBEDTIME',
                  textAlign: TextAlign.center,
                  style: F.over.copyWith(
                      color: p.ink3, letterSpacing: .4)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x2),
            child: Text('· · ·', style: F.cap.copyWith(color: p.ink3)),
          ),
          Expanded(
            child: half(
              at == null && !wakeIsAlarm
                  ? LucideIcons.sunrise
                  : LucideIcons.alarmClock,
              at != null
                  ? formatClockOf(at)
                  : wakeMin == null
                      ? '--'
                      : clock(wakeMin!),
              chargeBeforeBed
                  ? Text('CHARGE BEFORE\nBED',
                      textAlign: TextAlign.center,
                      style: F.over.copyWith(
                          color: C.recRed,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .4))
                  : at == null && wakeMin != null
                  ? Text(wakeIsAlarm ? 'NOT ON THE\nBAND YET' : 'RECOMMENDED\nWAKE',
                      textAlign: TextAlign.center,
                      style: F.over.copyWith(color: p.ink3, letterSpacing: .4))
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: S.x1 + S.half,
                  height: S.x1 + S.half,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: S.x1),
                Flexible(
                  child: Text(status,
                      style: F.over.copyWith(
                          color: dot == p.ink3 ? p.ink3 : dot,
                          letterSpacing: .4)),
                ),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: S.x3),
        Pressable(
          onTap: setAlarm,
          semanticLabel: at == null ? 'Set alarm' : 'Edit alarm',
          child: Container(
            height: S.x10,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(LucideIcons.pencil, size: I.sm, color: p.ink),
              const SizedBox(width: S.x2),
              Text(at == null ? 'SET ALARM' : 'EDIT ALARM',
                  style: F.caps.copyWith(color: p.ink, letterSpacing: .6)),
            ]),
          ),
        ),
      ]),
    );
  }
}
