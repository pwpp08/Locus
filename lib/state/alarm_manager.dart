// alarm_manager.dart — handles multiple alarms, occurrence scheduling, and system clock sync.

import 'dart:async';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/alarm_item.dart';
import '../platform/system_alarm.dart';
import 'alarm_mode.dart' show kGoalArmKey;
import 'alarm_schedule.dart' show AlarmScheduleEntry;

class NextArmedPlan {
  final DateTime time;
  final AlarmItem? sourceAlarm;
  final bool isFromSystemClock;

  const NextArmedPlan({
    required this.time,
    this.sourceAlarm,
    this.isFromSystemClock = false,
  });
}

class AlarmManager extends ChangeNotifier {
  /// Where the alarms are kept (SharedPreferences), and whether the phone's
  /// own next alarm joins them. Public: the headless sync reads both, with no
  /// AlarmManager to ask.
  static const String kAlarmsList = 'alarms_list_v2';
  static const String kSyncSystem = 'alarm_sync_system';
  /// Set when the person changes their alarms, cleared once the band has been
  /// told. A change made with the band out of reach must still reach it on the
  /// next connect, so that arm counts as theirs.
  static const String kUserEdit = 'alarm_user_edit';
  static const String _kAlarmsList = kAlarmsList;
  static const String _kSyncSystem = kSyncSystem;

  /// The earliest next ring among the stored alarms [json] after [now], with
  /// [systemAlarm] (the phone's own, when it is synced) counted in. Null when
  /// nothing is due. The same answer [computeNextArmedPlan] gives, for a
  /// caller with no manager: a skipped morning and a spent ring-once alarm
  /// are both left out here too.
  static DateTime? nextFromStored(
    String json,
    DateTime now, {
    DateTime? systemAlarm,
  }) {
    DateTime? best;
    for (final a in AlarmItem.decodeList(json)) {
      final occ = a.nextOccurrence(now);
      if (occ != null && (best == null || occ.isBefore(best))) best = occ;
    }
    if (systemAlarm != null &&
        systemAlarm.isAfter(now) &&
        (best == null || systemAlarm.isBefore(best))) {
      best = systemAlarm;
    }
    return best;
  }

  static const String _kShakeToStop = 'alarm_shake_to_stop';
  static const String _kShakeLast = 'alarm_shake_last';
  static const String _kHardDismiss = 'alarm_hard_dismiss';
  static const String _kRecheckNoMovement = 'alarm_recheck_no_movement';
  static const String _kRecheckLast = 'alarm_recheck_last';

  List<AlarmItem> _alarms = [];
  bool _syncSystem = false;
  bool _shakeToStop = false;
  bool _hardDismiss = true;
  bool _recheckNoMovement = true;
  String? _lastRecheckStatus;
  DateTime? _cachedSystemAlarmTime;
  bool _loaded = false;
  StreamSubscription<void>? _systemAlarmSub;

  /// Earliest time of day first, whatever order they were made in. The sort is
  /// stable, so two alarms at one time keep the order they were added.
  List<AlarmItem> get alarms => List.unmodifiable([..._alarms]
    ..sort((a, b) =>
        (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute)));
  bool get syncSystem => _syncSystem;
  DateTime? get systemAlarmTime => _cachedSystemAlarmTime;
  bool get isLoaded => _loaded;

  /// Watch the band's motion while an alarm rings and stop the buzz on a
  /// wrist shake. Needs the phone connected to the band at alarm time; the
  /// band's own double-tap dismiss works either way.
  bool get shakeToStop => _shakeToStop;

  /// Require a harder shake (8 strong jolts) and the in-app math + hold
  /// challenge to dismiss an alarm.
  bool get hardDismiss => _hardDismiss;

  /// Re-vibrate the band if no proper movement is seen within 5 minutes of
  /// the alarm firing or being dismissed.
  bool get recheckNoMovement => _recheckNoMovement;

  /// Diagnostic line from the last 5-minute movement re-check.
  String? get lastRecheckStatus => _lastRecheckStatus;

  /// Clears all in-memory alarms and preferences mirrors during a full data
  /// wipe without notifying listeners (which would re-arm deleted alarms onto
  /// the band).
  void clearInMemory() {
    _alarms = [];
    _syncSystem = false;
    _shakeToStop = false;
    _hardDismiss = true;
    _recheckNoMovement = true;
    _lastShakeWatch = null;
    _lastRecheckStatus = null;
  }

  Future<void> setShakeToStop(bool v) async {
    _shakeToStop = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kShakeToStop, v);
    notifyListeners();
  }

  Future<void> setHardDismiss(bool v) async {
    _hardDismiss = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kHardDismiss, v);
    notifyListeners();
  }

  Future<void> setRecheckNoMovement(bool v) async {
    _recheckNoMovement = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kRecheckNoMovement, v);
    notifyListeners();
  }

  Future<void> recordRecheckStatus(String line) async {
    _lastRecheckStatus = line;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRecheckLast, line);
  }

  /// What the last shake watch saw, one line ("7:00 · 140 frames · peak
  /// 2.1× · stopped"), so a shake that did nothing leaves evidence of why:
  /// no frames means the motion stream never came on, frames with a small
  /// peak means the shake was too gentle. Null before the first watch.
  String? get lastShakeWatch => _lastShakeWatch;
  String? _lastShakeWatch;

  Future<void> recordShakeWatch(String line) async {
    _lastShakeWatch = line;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kShakeLast, line);
  }

  AlarmManager();

  Future<void> init({List<AlarmScheduleEntry>? legacySchedule}) async {
    final prefs = await SharedPreferences.getInstance();
    _syncSystem = prefs.getBool(_kSyncSystem) ?? false;
    _shakeToStop = prefs.getBool(_kShakeToStop) ?? false;
    _hardDismiss = prefs.getBool(_kHardDismiss) ?? true;
    _recheckNoMovement = prefs.getBool(_kRecheckNoMovement) ?? true;
    _lastShakeWatch = prefs.getString(_kShakeLast);
    _lastRecheckStatus = prefs.getString(_kRecheckLast);
    final jsonStr = prefs.getString(_kAlarmsList);

    if (jsonStr != null && jsonStr.isNotEmpty) {
      _alarms = AlarmItem.decodeList(jsonStr);
    } else if (legacySchedule != null && legacySchedule.isNotEmpty) {
      // Migrate from 7-day schedule
      _alarms = _migrateFromLegacy(legacySchedule);
      await _persist();
    } else {
      // Default: sample wake-up alarm
      _alarms = [
        const AlarmItem(
          id: 'default_1',
          hour: 7,
          minute: 0,
          label: 'Wake up',
          enabled: true,
          days: {1, 2, 3, 4, 5}, // Weekdays
        ),
      ];
      await _persist();
    }

    if (_syncSystem) {
      await refreshSystemAlarm();
    }

    _systemAlarmSub?.cancel();
    _systemAlarmSub = SystemAlarmBridge.onSystemAlarmChanged.listen((_) {
      if (_syncSystem) {
        refreshSystemAlarm();
      }
    });

    _loaded = true;
    notifyListeners();
    await expireSpent(clock.now());
  }

  /// Switches off every ring-once alarm whose instant has passed: it rang (or
  /// its moment went by with the band out of reach), so its card should read
  /// off rather than promise the same time tomorrow.
  Future<void> expireSpent(DateTime now) async {
    var changed = false;
    for (var i = 0; i < _alarms.length; i++) {
      if (_alarms[i].spentAt(now)) {
        _alarms[i] = _alarms[i].copyWith(enabled: false, clearOnce: true);
        changed = true;
      }
    }
    if (!changed) return;
    await _persist(edited: false);
    notifyListeners();
  }

  static List<AlarmItem> _migrateFromLegacy(List<AlarmScheduleEntry> legacy) {
    // Group days with identical wake times
    final Map<String, List<int>> groups = {};
    for (final entry in legacy) {
      if (!entry.enabled) continue;
      final key = '${entry.hour}:${entry.minute}:${entry.smartWindowMinutes}';
      // entry.weekday in AlarmScheduleEntry is 0=Mon..6=Sun
      final wd = entry.weekday + 1; // map to 1=Mon..7=Sun
      groups.putIfAbsent(key, () => []).add(wd);
    }

    if (groups.isEmpty) {
      return [
        const AlarmItem(
          id: 'migrated_1',
          hour: 7,
          minute: 0,
          label: 'Wake up',
          enabled: false,
          days: {1, 2, 3, 4, 5},
        )
      ];
    }

    final items = <AlarmItem>[];
    int idCounter = 1;
    for (final entry in groups.entries) {
      final parts = entry.key.split(':');
      final hour = int.parse(parts[0]);
      final minute = int.parse(parts[1]);
      final smartMin = int.parse(parts[2]);
      items.add(AlarmItem(
        id: 'migrated_${idCounter++}',
        hour: hour,
        minute: minute,
        label: 'Alarm',
        enabled: true,
        days: entry.value.toSet(),
        smartWindowMinutes: smartMin,
      ));
    }
    return items;
  }

  Future<void> setSyncSystem(bool enabled) async {
    _syncSystem = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kSyncSystem, enabled);
    if (enabled) {
      await refreshSystemAlarm();
    } else {
      _cachedSystemAlarmTime = null;
    }
    notifyListeners();
  }

  Future<DateTime?> refreshSystemAlarm() async {
    final info = await SystemAlarmBridge.getNextSystemAlarm();
    final prev = _cachedSystemAlarmTime;
    _cachedSystemAlarmTime = info?.triggerTime;
    if (prev != _cachedSystemAlarmTime) {
      notifyListeners();
    }
    return _cachedSystemAlarmTime;
  }

  @override
  void dispose() {
    _systemAlarmSub?.cancel();
    super.dispose();
  }

  Future<void> addAlarm(AlarmItem item) async {
    _alarms.add(item.stampedAt(clock.now()));
    await _persist();
    notifyListeners();
  }

  Future<void> updateAlarm(AlarmItem updated) async {
    final idx = _alarms.indexWhere((a) => a.id == updated.id);
    if (idx != -1) {
      _alarms[idx] = updated.stampedAt(clock.now());
      await _persist();
      notifyListeners();
    }
  }

  Future<void> toggleAlarm(String id, bool enabled) async {
    final idx = _alarms.indexWhere((a) => a.id == id);
    if (idx != -1) {
      _alarms[idx] =
          _alarms[idx].copyWith(enabled: enabled).stampedAt(clock.now());
      await _persist();
      notifyListeners();
    }
  }

  /// Make sure an alarm rings on [weekday] (1 = Monday), as far as that can
  /// be done without inventing a time: one already on that day has its skip
  /// lifted, else a switched off alarm for that day, else a switched off
  /// ring-once alarm, is switched on. Returns false when there is none.
  Future<bool> enableFor(int weekday, DateTime now) async {
    // The next date that is this weekday, today included.
    final date = DateTime(now.year, now.month,
        now.day + (weekday - now.weekday + DateTime.daysPerWeek) % 7);
    final list = alarms.where((a) => a.ring).toList();
    for (final a in list) {
      if (a.enabled && a.days.contains(weekday)) {
        if (a.skipDay == AlarmItem.dayKey(date)) await clearSkip(a.id);
        return true;
      }
    }
    for (final a in list) {
      if (!a.enabled && a.days.contains(weekday)) {
        await toggleAlarm(a.id, true);
        return true;
      }
    }
    for (final a in list) {
      // A ring-once alarm rings the next time its clock time comes round, so
      // only one whose next time falls on that day will do.
      if (a.days.isEmpty &&
          a.copyWith(enabled: true, clearOnce: true).nextOccurrence(now)
                  ?.weekday ==
              weekday) {
        if (!a.enabled) await toggleAlarm(a.id, true);
        return true;
      }
    }
    return false;
  }

  /// Skip a repeating alarm's next morning only; it rings as usual after.
  Future<void> skipNext(String id, DateTime now) async {
    final idx = _alarms.indexWhere((a) => a.id == id);
    if (idx == -1) return;
    final next = _alarms[idx].nextUnskipped(now);
    if (next == null) return;
    _alarms[idx] = _alarms[idx]
        .copyWith(enabled: true, skipDay: AlarmItem.dayKey(next));
    await _persist();
    notifyListeners();
  }

  /// Ring [minutes] later on the next morning only.
  Future<void> delayNext(String id, int minutes, DateTime now) async {
    final idx = _alarms.indexWhere((a) => a.id == id);
    if (idx == -1) return;
    final moved = _alarms[idx].delayedNext(minutes, now);
    if (moved == null) return;
    _alarms[idx] = moved;
    await _persist();
    notifyListeners();
  }

  /// Read the stored list again: a notification button pressed while the app
  /// was closed changed it behind this object's back.
  Future<void> reloadFromStore() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final stored = prefs.getString(_kAlarmsList);
    if (stored == null || stored.isEmpty) return;
    final fresh = AlarmItem.decodeList(stored);
    if (AlarmItem.encodeList(fresh) == AlarmItem.encodeList(_alarms)) return;
    _alarms = fresh;
    notifyListeners();
  }

  /// Ring on the skipped morning after all.
  Future<void> clearSkip(String id) async {
    final idx = _alarms.indexWhere((a) => a.id == id);
    if (idx == -1 || _alarms[idx].skipDay == null) return;
    _alarms[idx] = _alarms[idx].copyWith(clearSkip: true);
    await _persist();
    notifyListeners();
  }

  Future<void> deleteAlarm(String id) async {
    _alarms.removeWhere((a) => a.id == id);
    await _persist();
    notifyListeners();
  }

  Future<void> clearAll() async {
    _alarms.clear();
    await _persist();
    notifyListeners();
  }

  Future<void> onAlarmFired(int firedEpoch) async {
    final firedDt = DateTime.fromMillisecondsSinceEpoch(firedEpoch * 1000);
    var changed = false;
    for (var i = 0; i < _alarms.length; i++) {
      final a = _alarms[i];
      if (a.enabled && a.isOneShot) {
        if (a.hour == firedDt.hour && (a.minute - firedDt.minute).abs() <= 2) {
          _alarms[i] = a.copyWith(enabled: false, clearOnce: true);
          changed = true;
        }
      }
    }
    if (changed) {
      await _persist(edited: false);
      notifyListeners();
    }
  }

  /// [edited]: the person changed their alarms. A goal wake worked out for
  /// the old alarm is dropped then, so the band goes back to the set time
  /// until the goal is worked out again for the alarm as it is now.
  Future<void> _persist({bool edited = true}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAlarmsList, AlarmItem.encodeList(_alarms));
    if (edited) {
      await prefs.remove(kGoalArmKey);
      await prefs.setBool(kUserEdit, true);
    }
  }

  /// Finds the earliest upcoming alarm occurrence after [now].
  /// Incorporates system alarm if [syncSystem] is true and system alarm is upcoming.
  NextArmedPlan? computeNextArmedPlan(DateTime now) {
    NextArmedPlan? best;

    // Check all user alarms
    for (final alarm in _alarms) {
      if (!alarm.enabled) continue;
      final occ = alarm.nextOccurrence(now);
      if (occ != null) {
        if (best == null || occ.isBefore(best.time)) {
          best = NextArmedPlan(time: occ, sourceAlarm: alarm);
        }
      }
    }

    // Check system alarm
    if (_syncSystem && _cachedSystemAlarmTime != null) {
      final sysTime = _cachedSystemAlarmTime!;
      if (sysTime.isAfter(now)) {
        if (best == null || sysTime.isBefore(best.time)) {
          best = NextArmedPlan(
            time: sysTime,
            isFromSystemClock: true,
          );
        }
      }
    }

    return best;
  }

  /// The enabled alarm armed for [at] (to the minute), if any: what a smart or
  /// goal buzz works from. Null when [at] is nobody's, e.g. a system alarm.
  AlarmItem? alarmArmedFor(DateTime at) {
    for (final a in _alarms) {
      if (!a.enabled) continue;
      final occ = a.nextOccurrence(at.subtract(const Duration(minutes: 1)));
      if (occ != null && occ.difference(at).abs() < const Duration(minutes: 1)) {
        return a;
      }
    }
    return null;
  }

  @visibleForTesting
  void debugSetAlarms(List<AlarmItem> list) {
    _alarms = List.of(list);
    _loaded = true;
  }

  @visibleForTesting
  void debugSetSystemAlarm({required bool syncEnabled, DateTime? systemTime}) {
    _syncSystem = syncEnabled;
    _cachedSystemAlarmTime = systemTime;
  }
}
