// sleep_discard.dart: detected sleeps the person threw away with the x on
// Home's Sleep Detected card ("I was awake, this was not sleep").
//
// A discard is a stored stretch (onset, until): the stager's onset for the
// night as it stood, and the moment of the tap. Nothing derived is touched
// and nothing is invented: every reader that would show that stretch as
// sleep (Home's card and dials, the ongoing notification, the stress
// monitor's shading, the day timeline) asks [SleepDiscard.covers] first.
// Additive and idempotent: the same stretch twice stores once, and an entry
// only ever hides a window that starts inside it, so a later sleep is never
// swallowed.

import 'dart:convert';

import '../state/prefs.dart';

class SleepDiscard {
  SleepDiscard._();

  /// A window that began up to this long before a discarded onset is still
  /// that stretch: the stager moves its onset a little as data arrives.
  static const int slackSec = 60 * 60;

  /// Kept entries: a fortnight of discards is far more than a person makes.
  static const int _keep = 30;

  /// The stored (onset, until) pairs, oldest first.
  static List<(int, int)> all() {
    try {
      final raw = Prefs.getString(Prefs.sleepDiscarded, '');
      if (raw.isEmpty) return const [];
      final out = <(int, int)>[];
      for (final e in jsonDecode(raw) as List) {
        if (e is List && e.length == 2 && e[0] is num && e[1] is num) {
          out.add(((e[0] as num).toInt(), (e[1] as num).toInt()));
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Whether a detected window that starts at [onsetSec] was discarded.
  static bool covers(int? onsetSec) {
    if (onsetSec == null) return false;
    for (final (on, until) in all()) {
      if (onsetSec >= on - slackSec && onsetSec <= until) return true;
    }
    return false;
  }

  /// Records that the stretch from [onsetSec] to [untilSec] was not sleep.
  static void add(int onsetSec, int untilSec) {
    if (untilSec < onsetSec) return;
    final list = [...all()];
    final at = list.indexWhere((e) => e.$1 == onsetSec);
    if (at >= 0) {
      if (list[at].$2 >= untilSec) return;
      list[at] = (onsetSec, untilSec);
    } else {
      list.add((onsetSec, untilSec));
    }
    final kept = list.length > _keep ? list.sublist(list.length - _keep) : list;
    Prefs.setString(Prefs.sleepDiscarded,
        jsonEncode([for (final (a, b) in kept) [a, b]]));
  }
}
