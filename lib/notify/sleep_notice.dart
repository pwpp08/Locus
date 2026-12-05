// sleep_notice.dart: the slim ongoing "Sleeping · since 23:10" notification
// shown while a sleep is in progress, gone the moment it ends (End sleep, or a
// wake the band's data has detected).
//
// Deliberately NOT routed through NotificationCenter.emit: it is a status row
// that mirrors live state, not an event, so it has no fire-once key, no feed
// entry and no prefs gate beyond the OS permission.

import 'dart:convert';

import '../data/day_label.dart';
import '../data/db.dart';
import '../state/prefs.dart';
import 'notification_service.dart';

/// Whether a sleep is in progress, given the three signals Home itself reads.
/// [recoveryState] is today's `recovery_state` ('night_in_progress' while no
/// wake is confirmed; 'provisional' or 'final' once the data has run past a
/// detected wake); [handStarted] a sleep the person started by hand and not
/// ended; [endedToday] "I'm awake" pressed today.
bool sleepInProgress({
  required String? recoveryState,
  required bool handStarted,
  required bool endedToday,
}) {
  if (endedToday) return false;
  if (handStarted) return true;
  return recoveryState == 'night_in_progress';
}

class SleepNotice {
  SleepNotice._();

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Re-read the state and post or cancel. [onsetSec] is the stager's onset
  /// for tonight's night when known (a hand-started sleep carries its own).
  static Future<void> refresh({int? onsetSec}) async {
    try {
      final svc = NotificationService.instance;
      final rest = Prefs.restRecording;
      final handStarted = rest != null && rest.sleep;
      String? state;
      final row = await LocalDb.computeFreshness('today');
      final raw = row?['payload_json'];
      if (raw is String && raw.isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) state = m['recovery_state']?.toString();
      }
      final on = sleepInProgress(
        recoveryState: state,
        handStarted: handStarted,
        endedToday: Prefs.getString(Prefs.awakeMarkedDay, '') == todayLabel(),
      );
      if (!on) {
        await svc.cancel(NotificationService.idSleeping);
        return;
      }
      final since = handStarted ? rest.sinceSec : onsetSec;
      if (since == null) return; // nothing honest to say yet: no line
      await svc.showSleeping(
        since: _clock(DateTime.fromMillisecondsSinceEpoch(since * 1000)),
      );
    } catch (_) {/* best-effort */}
  }

  static Future<void> end() =>
      NotificationService.instance.cancel(NotificationService.idSleeping);
}
