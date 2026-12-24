// The heads-up before an alarm: "Alarm in 30 minutes", with a button to turn
// today's ring off (exactly Skip once) and two to push it later (today only).
//
// ARMED, not stored: one OS-scheduled one-shot for the next ring of the alarms
// list, re-armed whenever that list changes, after each headless sync and on
// every foreground pass. The buttons act on the list in SharedPreferences, the
// one store the foreground manager, the headless sync and this file all read,
// so they work with the app closed.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'dart:ui' show DartPluginRegistrant, IsolateNameServer;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/alarm_item.dart';
import '../state/alarm_manager.dart';
import '../state/clock_format.dart' show formatClockOf;
import '../sync/background_sync.dart' show runHeadlessSync;
import 'notification_service.dart';

/// How long before the ring the heads-up lands.
const int kAlarmHeadsUpMin = 30;

const String kAlarmHeadsUpCategory = 'alarm_headsup';
const String kAlarmActionSkip = 'alarm_skip';
const String kAlarmActionPlus15 = 'alarm_plus15';
const String kAlarmActionPlus30 = 'alarm_plus30';

/// The Stop button on the phone's alarm sound.
const String kAlarmActionStopSound = 'alarm_stop_sound';

/// The phone's own alarm sound, as the user set it in its Clock app.
const String kPhoneAlarmSoundUri = 'content://settings/system/alarm_alert';

/// Android's Notification.FLAG_INSISTENT: the sound loops until the
/// notification goes.
const int kFlagInsistent = 4;

/// The longest the phone rings with nobody stopping it.
const int kAlarmSoundMaxMin = 10;

/// The ring the wearer last answered (stopped the phone, shook, double-tapped
/// the band), as its set time in epoch ms. That ring's sound is never armed
/// again: answering an early buzz must not leave the phone to ring at the set
/// time after a re-arm.
const String kAlarmSoundAnswered = 'alarm_sound_answered_ms';

/// A stop answers the ring whose set time is at most this far ahead (an
/// early buzz comes up to a Smart Wake window before it)…
const Duration kAlarmRingAnswerAhead = Duration(minutes: 90);

/// …or at most this far behind (the ring that is going now).
const Duration kAlarmRingAnswerBehind = Duration(minutes: 15);

/// The payload of the phone's alarm sound: which alarm it is for.
String alarmSoundPayload(String alarmId) => 'alarm_sound:$alarmId';

/// The payload of a heads-up: which alarm it is for.
String alarmHeadsUpPayload(String alarmId) => 'alarm_headsup:$alarmId';

String? alarmIdFromPayload(String? payload) {
  const p = 'alarm_headsup:';
  return payload != null && payload.startsWith(p) && payload.length > p.length
      ? payload.substring(p.length)
      : null;
}

/// The minutes an action moves the ring, or null for the skip (and for an
/// action that is not ours).
int? alarmActionMinutes(String actionId) => switch (actionId) {
      kAlarmActionPlus15 => 15,
      kAlarmActionPlus30 => 30,
      _ => null,
    };

/// [storedJson] (the alarms list) after [actionId] on alarm [alarmId] at
/// [now]; null when the action is not ours, the alarm is gone, or nothing is
/// ahead to change.
String? applyAlarmAction(
    String storedJson, String actionId, String alarmId, DateTime now) {
  if (actionId != kAlarmActionSkip && alarmActionMinutes(actionId) == null) {
    return null;
  }
  final alarms = AlarmItem.decodeList(storedJson);
  final i = alarms.indexWhere((a) => a.id == alarmId);
  if (i == -1) return null;
  final minutes = alarmActionMinutes(actionId);
  final changed = minutes == null
      ? alarms[i].skippedNext(now)
      : alarms[i].delayedNext(minutes, now);
  if (changed == null) return null;
  alarms[i] = changed;
  return AlarmItem.encodeList(alarms);
}

/// The alarm that rings next and when: our own alarms only (the phone's own
/// next alarm is not ours to skip).
({AlarmItem alarm, DateTime at})? nextOwnRing(
    List<AlarmItem> alarms, DateTime now) {
  ({AlarmItem alarm, DateTime at})? best;
  for (final a in alarms) {
    final at = a.nextOccurrence(now);
    if (at != null && (best == null || at.isBefore(best.at))) {
      best = (alarm: a, at: at);
    }
  }
  return best;
}

/// Arms the heads-up for the next ring in [storedJson], or cancels it when
/// there is none, or it is already inside [kAlarmHeadsUpMin] minutes.
Future<void> armAlarmHeadsUp(NotificationService svc, String? storedJson,
    {DateTime? now}) async {
  final t = now ?? DateTime.now();
  await svc.cancel(NotificationService.idAlarmHeadsUp);
  if (storedJson == null || storedJson.isEmpty) return;
  final next = nextOwnRing(AlarmItem.decodeList(storedJson), t);
  if (next == null) return;
  final at = next.at.subtract(const Duration(minutes: kAlarmHeadsUpMin));
  if (!at.isAfter(t)) return;
  final label = next.alarm.label.trim();
  await svc.scheduleAlarmHeadsUp(
    at: at,
    title: 'Upcoming alarm',
    body: label.isEmpty || label == 'Alarm'
        ? 'Your ${formatClockOf(next.at)} alarm rings in $kAlarmHeadsUpMin minutes.'
        : 'Your ${formatClockOf(next.at)} alarm ($label) rings in '
            '$kAlarmHeadsUpMin minutes.',
    payload: alarmHeadsUpPayload(next.alarm.id),
  );
}

/// The title and body the phone's alarm sound shows for [alarm] at [at].
({String title, String body}) alarmSoundText(AlarmItem alarm, DateTime at) {
  final label = alarm.label.trim();
  return (
    title: label.isEmpty || label == 'Alarm' ? 'Alarm' : label,
    body: 'Your ${formatClockOf(at)} alarm is ringing.',
  );
}

/// Arms the phone's alarm sound for the next ring in [storedJson] when that
/// alarm has "Phone sound" on; cancels it otherwise. Unlike the heads-up it
/// is armed right up to the ring.
Future<void> armAlarmSound(NotificationService svc, String? storedJson,
    {DateTime? now, int? answeredMs}) async {
  final t = now ?? DateTime.now();
  if (storedJson == null || storedJson.isEmpty) {
    await svc.cancel(NotificationService.idAlarmSound);
    return;
  }
  final next = phoneSoundRing(AlarmItem.decodeList(storedJson), t,
      answeredMs: answeredMs ?? await _answeredMs());
  // Not while it rings: cancelling would silence it, and the stop that
  // answers it re-arms anyway.
  if (await svc.isShowing(NotificationService.idAlarmSound)) return;
  await svc.cancel(NotificationService.idAlarmSound);
  if (next == null) return;
  final text = alarmSoundText(next.alarm, next.at);
  await svc.scheduleAlarmSound(
    at: next.at,
    title: text.title,
    body: text.body,
    payload: alarmSoundPayload(next.alarm.id),
  );
}

Future<int?> _answeredMs() async {
  try {
    final sp = await SharedPreferences.getInstance();
    return sp.getInt(kAlarmSoundAnswered);
  } catch (_) {
    return null;
  }
}

/// The ring the phone's sound is armed for: the next ring of [alarms] after
/// [now], past one already answered; null when that alarm has no phone sound.
({AlarmItem alarm, DateTime at})? phoneSoundRing(
    List<AlarmItem> alarms, DateTime now,
    {int? answeredMs}) {
  var next = nextOwnRing(alarms, now);
  if (next != null && next.at.millisecondsSinceEpoch == answeredMs) {
    next = nextOwnRing(alarms, next.at);
  }
  return next != null && next.alarm.phoneSound ? next : null;
}

/// Everything the OS holds for the next ring: the heads-up and the phone's
/// sound. Every path that re-arms one re-arms both.
Future<void> armAlarmNotifications(NotificationService svc, String? storedJson,
    {DateTime? now}) async {
  await armAlarmHeadsUp(svc, storedJson, now: now);
  await armAlarmSound(svc, storedJson, now: now);
}

/// Set by the app's main isolate: the phone's alarm sound was stopped from
/// its notification, so stop the band's buzz too. Null in a background
/// isolate, which has no link to the band.
Future<void> Function()? onAlarmSoundStopped;

/// Set by the app's main isolate: after a button changed the stored list,
/// reload the live manager (which re-arms the band). Null in a background
/// isolate, which has no manager and re-arms the band headlessly instead.
Future<void> Function()? onAlarmListChangedByAction;

/// Set by the background entry: re-arm the band from the stored list with no
/// foreground app (the headless sync's own pass).
Future<void> Function()? headlessRearm;

const String _kActionPort = 'locus.alarm_action';
ReceivePort? _actionPort;

/// Called by the app's main isolate. Android runs a button in an isolate of
/// its own, which has no band link and no live alarm manager; while the app is
/// alive the button is handed over to it here.
void listenForAlarmActions() {
  _actionPort?.close();
  final port = _actionPort = ReceivePort();
  IsolateNameServer.removePortNameMapping(_kActionPort);
  IsolateNameServer.registerPortWithName(port.sendPort, _kActionPort);
  port.listen((message) {
    final m = message as List<Object?>;
    final actionId = m[0] as String?;
    final payload = m[1] as String?;
    (m[2]! as SendPort).send(true);
    unawaited(handleAlarmHeadsUpAction(NotificationResponse(
      notificationResponseType:
          NotificationResponseType.selectedNotificationAction,
      actionId: actionId,
      payload: payload,
    )));
  });
}

/// True when the main isolate took the button. False when there is none (or
/// its port outlived it), and the caller handles the button itself. [boot] is
/// how long to give a main isolate that is still starting to show up.
Future<bool> forwardAlarmAction(NotificationResponse r,
    {Duration timeout = const Duration(seconds: 5),
    Duration boot = Duration.zero}) async {
  var to = IsolateNameServer.lookupPortByName(_kActionPort);
  for (final started = Stopwatch()..start();
      to == null && started.elapsed < boot;) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    to = IsolateNameServer.lookupPortByName(_kActionPort);
  }
  if (to == null) return false;
  final reply = ReceivePort();
  try {
    to.send([r.actionId, r.payload, reply.sendPort]);
    await reply.first.timeout(timeout);
    return true;
  } on TimeoutException {
    return false;
  } finally {
    reply.close();
  }
}

/// Runs one button. Foreground and background alike.
Future<void> handleAlarmHeadsUpAction(NotificationResponse r) async {
  if (r.actionId == kAlarmActionStopSound) {
    try {
      await onAlarmSoundStopped?.call();
    } catch (e) {
      debugPrint('[alarm] stopping the buzz from the sound failed: $e');
    }
    return;
  }
  try {
    final id = alarmIdFromPayload(r.payload);
    final action = r.actionId;
    if (id == null || action == null || action.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final stored = prefs.getString(AlarmManager.kAlarmsList);
    if (stored == null) return;
    final updated = applyAlarmAction(stored, action, id, DateTime.now());
    if (updated == null) return;
    await prefs.setString(AlarmManager.kAlarmsList, updated);
    await prefs.setBool(AlarmManager.kUserEdit, true);
    final live = onAlarmListChangedByAction;
    if (live != null) {
      await live();
    } else {
      await headlessRearm?.call();
    }
    final svc = NotificationService.instance;
    await svc.init();
    await armAlarmNotifications(svc, updated);
  } catch (e) {
    debugPrint('[alarm] heads-up action failed: $e');
  }
}

/// The entry the plugin starts in its own isolate when a button is pressed
/// with the app closed.
@pragma('vm:entry-point')
Future<void> alarmHeadsUpBackground(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  // On an iPhone this is a second engine in the app's own process: the app
  // isolate starts with it and owns the band. Band ownership is kept per
  // isolate, so a sync from here would be a second one beside the app's.
  if (Platform.isIOS) {
    if (!await forwardAlarmAction(r, boot: const Duration(seconds: 15))) {
      await handleAlarmHeadsUpAction(r);
    }
    return;
  }
  if (await forwardAlarmAction(r)) return;
  // No live manager here: the band is re-armed by a headless sync pass, which
  // reads the stored list. It skips itself when the foreground owns the band.
  headlessRearm = () async {
    await runHeadlessSync().timeout(const Duration(seconds: 60));
  };
  await handleAlarmHeadsUpAction(r);
}
