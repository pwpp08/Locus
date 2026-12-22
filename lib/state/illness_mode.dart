// illness_mode.dart — "I feel ill", logged by the user.
//
// Three days from the day it is logged (today and the two after), extended
// three more by "Still ill". Each start also opens a sick period, which runs
// until the user ends it ("I feel well again", "I'm recovered") and is kept
// as history: the Sick period screen, the recaps and every normal that leaves
// sick days out read it. While it
// runs: today's strain target is the recover band (crossday_pipeline reads
// `ill_until` off the profile map), the AI coach is told and keeps it gentle,
// and the goal app blocker lets every app open.
//
// The user's word, not a detector's: nothing here is inferred from the data.

import 'dart:convert';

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
  static const _kPeriods = 'ill_periods';

  String? since;
  String? until;
  bool _loaded = false;

  /// Every sick period the user has logged, oldest first. The running one
  /// (if any) has a null [SickPeriod.to] until it is ended or lapses.
  List<SickPeriod> periods = [];

  /// The period running now, if any.
  SickPeriod? get openPeriod =>
      periods.where((p) => p.to == null).lastOrNull;

  /// Every day inside a logged period, up to [today] for a running one.
  Set<String> sickDays([String? today]) {
    final t = today ?? todayLabel();
    final out = <String>{};
    for (final p in periods) {
      final end = p.to ?? t;
      for (var d = p.from; d.compareTo(end) <= 0 && d.compareTo(t) <= 0;
          d = _plus(d, 1)) {
        out.add(d);
      }
    }
    return out;
  }

  /// Whether the mode runs on [day] (today by default).
  bool activeOn([String? day]) {
    final d = day ?? todayLabel();
    final u = until;
    if (u != null && d.compareTo(u) <= 0) return true;
    // A sick period runs until the user ends it.
    final open = openPeriod;
    return open != null && open.from.compareTo(d) <= 0;
  }

  bool get active => activeOn();

  /// Which day of the mode today is, 1-based, and how many it has.
  ({int day, int of})? get progress {
    final s = openPeriod?.from ?? since;
    if (s == null || !active) return null;
    final t = todayLabel();
    final day = SickPeriod(s, t).days(t);
    final u = until;
    final of = u == null || u.compareTo(s) < 0 ? day : SickPeriod(s, u).days(t);
    return (day: day, of: of < day ? day : of);
  }

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    since = p.getString(_kSince);
    until = p.getString(_kUntil);
    periods = SickPeriod.decode(p.getString(_kPeriods));
    _loaded = true;
    notifyListeners();
  }

  void _replace(SickPeriod old, SickPeriod? next) {
    final i = periods.indexOf(old);
    if (i < 0) return;
    if (next == null) {
      periods.removeAt(i);
    } else {
      periods[i] = next;
    }
    periods.sort((a, b) => a.from.compareTo(b.from));
  }

  static String _plus(String day, int n) {
    final d = DateTime.parse(day);
    return dayLabelOf(DateTime(d.year, d.month, d.day + n, 12));
  }

  /// "I feel ill": today and the next [kIllDays] − 1 days. [from] is the day
  /// it really began ("Started earlier?"), today by default.
  Future<void> start({String? from}) async {
    final t = todayLabel();
    final f = from != null && from.compareTo(t) < 0 ? from : t;
    since = active ? since : f;
    until = _plus(t, kIllDays - 1);
    final open = openPeriod;
    if (open == null) {
      periods = [...periods, SickPeriod(f, null)]
        ..sort((a, b) => a.from.compareTo(b.from));
    } else if (f.compareTo(open.from) < 0) {
      _replace(open, SickPeriod(f, null));
    }
    await _save();
  }

  /// A past period's dates changed ("Dates"); a null [to] keeps it running.
  Future<void> editPeriod(SickPeriod old, String from, String? to) async {
    _replace(old, SickPeriod(from, to));
    if (old.to == null && to != null) until = null;
    if (old.to == null || to == null) since = from;
    await _save();
  }

  /// "Delete this sick period".
  Future<void> deletePeriod(SickPeriod old) async {
    _replace(old, null);
    if (old.to == null) until = null;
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
    final open = openPeriod;
    if (open != null) {
      final t = todayLabel();
      _replace(open, SickPeriod(open.from, t.compareTo(open.from) < 0 ? open.from : t));
    }
    await _save();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kPeriods, SickPeriod.encode(periods));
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
      final p = await SharedPreferences.getInstance();
      final t = todayLabel();
      final u = p.getString(_kUntil);
      if (u != null && t.compareTo(u) <= 0) return u;
      // A sick period still running keeps today easy.
      final open = SickPeriod.decode(p.getString(_kPeriods))
          .where((x) => x.to == null)
          .lastOrNull;
      return open != null && open.from.compareTo(t) <= 0 ? t : null;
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

/// One logged sick period: its first and last day (local labels, inclusive).
/// [to] is null while it runs.
@immutable
class SickPeriod {
  final String from;
  final String? to;
  const SickPeriod(this.from, this.to);

  /// The number of days in it, counting a running one up to [today].
  int days(String today) {
    final a = DateTime.parse(from);
    final b = DateTime.parse(to ?? today);
    // UTC calendar dates: a DST night is not a short day.
    return DateTime.utc(b.year, b.month, b.day)
            .difference(DateTime.utc(a.year, a.month, a.day))
            .inDays +
        1;
  }

  static List<SickPeriod> decode(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return [
        for (final e in list)
          if (e is Map && e['from'] is String)
            SickPeriod(e['from'] as String, e['to'] as String?),
      ]..sort((a, b) => a.from.compareTo(b.from));
    } catch (_) {
      return [];
    }
  }

  static String encode(List<SickPeriod> ps) => jsonEncode([
        for (final p in ps) {'from': p.from, 'to': p.to},
      ]);

  @override
  bool operator ==(Object other) =>
      other is SickPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}
