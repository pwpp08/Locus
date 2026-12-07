// Where the weekly plan lives: the plan in force, the weeks it has been
// through, and the last week whose results were shown. Small JSON in Prefs,
// read synchronously so a screen can draw it on its first frame.

import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../compute/weekly_plan.dart';
import '../state/prefs.dart';
import 'journal_fields.dart' show kJournalStarterBehaviors;

class PlanStore {
  PlanStore._();

  static const _activeKey = 'plan.active';
  static const _historyKey = 'plan.history';
  static const _seenKey = 'plan.results_seen';
  static const _journalKey = 'journal.behaviors';

  /// Weeks kept: a year.
  static const keepWeeks = 52;

  /// Bumped on every write, so a card on Home reloads.
  static final revision = ValueNotifier<int>(0);

  static ActivePlan? active() {
    final raw = Prefs.getString(_activeKey, '');
    if (raw.isEmpty) return null;
    try {
      return ActivePlan.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  static void setActive(ActivePlan? plan) {
    Prefs.setString(_activeKey, plan == null ? '' : jsonEncode(plan.toJson()));
    revision.value++;
  }

  /// Starts [plan] today, and asks its behaviors in the journal.
  static void start(WeeklyPlan plan, String today) {
    setActive(ActivePlan(plan, today));
    addToJournal([for (final b in plan.behaviors) b.key]);
  }

  /// Puts [keys] among the journal's questions, after those already there.
  static void addToJournal(List<String> keys) {
    if (keys.isEmpty) return;
    var have = <String>[];
    final raw = Prefs.getString(_journalKey, '');
    if (raw.isNotEmpty) {
      try {
        final j = jsonDecode(raw);
        if (j is List) have = [for (final k in j) '$k'];
      } catch (_) {
        /* a broken list reads as never chosen */
      }
    }
    // Never chosen: the journal shows its starter set, so keep those.
    if (raw.isEmpty) have = [...kJournalStarterBehaviors];
    final next = [
      ...have,
      for (final k in keys)
        if (!have.contains(k)) k,
    ];
    if (next.length != have.length || raw.isEmpty) {
      Prefs.setString(_journalKey, jsonEncode(next));
    }
  }

  static List<WeekResult> history() {
    final raw = Prefs.getString(_historyKey, '');
    if (raw.isEmpty) return const [];
    try {
      final j = jsonDecode(raw);
      if (j is! List) return const [];
      return [for (final e in j) ?WeekResult.fromJson(e)];
    } catch (_) {
      return const [];
    }
  }

  /// Writes [r] as its week's result, replacing any already written for it.
  static void addResult(WeekResult r) {
    final all = [
      for (final e in history())
        if (e.weekStart != r.weekStart) e,
      r,
    ]..sort((a, b) => a.weekStart.compareTo(b.weekStart));
    final kept = all.length > keepWeeks
        ? all.sublist(all.length - keepWeeks)
        : all;
    Prefs.setString(
      _historyKey,
      jsonEncode([for (final e in kept) e.toJson()]),
    );
  }

  /// The last week whose results were shown (its Monday), or null.
  static String? resultsSeen() {
    final s = Prefs.getString(_seenKey, '');
    return s.isEmpty ? null : s;
  }

  static void markResultsSeen(String weekStart) =>
      Prefs.setString(_seenKey, weekStart);
}
