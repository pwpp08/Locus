// illness_mode.dart — "I feel ill", logged by the user.
//
// Three days from the day it is logged (today and the two after), extended
// three more by "Still ill", ended early by "I feel well again". While it
// runs: today's strain target is the recover band (crossday_pipeline reads
// `ill_until` off the profile map), the AI coach is told and keeps it gentle,
// and the goal app blocker lets every app open.
//
// The user's word, not a detector's: nothing here is inferred from the data.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/day_label.dart' show todayLabel, dayLabelOf;

/// How long one "I feel ill" lasts, in days, counting the day it is logged.
const int kIllDays = 3;

class IllnessMode extends ChangeNotifier {
  IllnessMode._();
  static final IllnessMode instance = IllnessMode._();

  static const _kSince = 'ill_since';
  static const _kUntil = 'ill_until';

  String? since;
  String? until;
  bool _loaded = false;

  /// Whether the mode runs on [day] (today by default).
  bool activeOn([String? day]) {
    final u = until;
    return u != null && (day ?? todayLabel()).compareTo(u) <= 0;
  }

  bool get active => activeOn();

  /// Which day of the mode today is, 1-based, and how many it has.
  ({int day, int of})? get progress {
    final s = since, u = until;
    if (s == null || u == null || !active) return null;
    final a = DateTime.parse(s), b = DateTime.parse(u);
    final t = DateTime.parse(todayLabel());
    return (day: t.difference(a).inDays + 1, of: b.difference(a).inDays + 1);
  }

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    since = p.getString(_kSince);
    until = p.getString(_kUntil);
    _loaded = true;
    notifyListeners();
  }

  static String _plus(String day, int n) {
    final d = DateTime.parse(day);
    return dayLabelOf(DateTime(d.year, d.month, d.day + n, 12));
  }

  /// "I feel ill": today and the next [kIllDays] − 1 days.
  Future<void> start() async {
    final t = todayLabel();
    since = active ? since : t;
    until = _plus(t, kIllDays - 1);
    await _save();
  }

  /// "Still ill": three more days from the later of today and the end.
  Future<void> extend() async {
    final t = todayLabel();
    final from = until != null && until!.compareTo(t) > 0 ? until! : t;
    since ??= t;
    until = _plus(from, kIllDays);
    await _save();
  }

  /// "I feel well again".
  Future<void> end() async {
    until = null;
    await _save();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    if (until == null) {
      await p.remove(_kUntil);
    } else {
      await p.setString(_kUntil, until!);
      await p.setString(_kSince, since!);
    }
    notifyListeners();
  }

  /// The last ill day, for the derivation (read straight from prefs: it runs
  /// before any screen has loaded this object). Null when not ill today.
  /// Never throws: a derive with no preferences to read (a bare isolate, a
  /// test without the binding) is simply not ill.
  static Future<String?> untilForDerive() async {
    try {
      final u = (await SharedPreferences.getInstance()).getString(_kUntil);
      return u != null && todayLabel().compareTo(u) <= 0 ? u : null;
    } catch (_) {
      return null;
    }
  }

  /// The line the coach is given while the mode runs, else null.
  String? get coachNote {
    if (!active) return null;
    final pr = progress;
    return 'The user said they feel ill (since $since; day ${pr?.day} of '
        '${pr?.of}). Keep every suggestion gentle: rest, sleep, fluids, easy '
        'walking at most. Do not suggest training hard, chasing strain or '
        'step goals. Advise seeing a doctor if symptoms are severe or '
        'lasting.';
  }
}
