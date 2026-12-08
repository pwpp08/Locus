// When a day counts as "journal filled in" — the tick on the journal's day
// strip and on Home's MY JOURNAL week.
//
// The journal store also holds things the person logged somewhere else: a
// weight from the log-weight sheet, a moment tag from the strap's double-tap.
// Those show wherever they always showed, but they are not the journal being
// filled in, and neither is an answer the app filled in itself (the alarm
// question). Only an answer the person gave, a note, or a tag they chose counts.
// Pure, so every case is a test.

import 'dart:convert';

import '../state/prefs.dart';

/// Fields written from outside the journal screen.
const Set<String> kJournalIndependentFields = {'weight_kg'};

/// Where the app-filled answers are remembered: `{day: [field keys]}`. The
/// store has no source column, so the marker lives beside it.
const String kJournalAutoPref = 'journal.auto';

/// The strap's double-tap stamps `moment HH:mm`; it is a bookmark, not an answer.
bool isMomentTag(String tag) => tag.startsWith('moment ');

/// Whether a day holds anything the person put in the journal themselves.
bool journalDayFilled({
  Iterable<String> tags = const [],
  String note = '',
  Iterable<String> metricKeys = const [],
  Set<String> autoKeys = const {},
}) {
  if (note.trim().isNotEmpty) return true;
  if (tags.any((t) => !isMomentTag(t))) return true;
  return metricKeys.any(
    (k) => !kJournalIndependentFields.contains(k) && !autoKeys.contains(k),
  );
}

Map<String, Set<String>> _readAuto() {
  try {
    final j = jsonDecode(Prefs.getString(kJournalAutoPref, '{}'));
    if (j is Map) {
      return {
        for (final e in j.entries)
          '${e.key}': {for (final k in (e.value as List)) '$k'},
      };
    }
  } catch (_) {/* a broken pref reads as none marked */}
  return {};
}

/// The fields of [day] whose stored answer was filled in by the app.
Set<String> journalAutoKeys(String day) => _readAuto()[day] ?? const {};

/// Replaces [day]'s app-filled fields with [keys].
void setJournalAutoKeys(String day, Set<String> keys) {
  final all = _readAuto();
  if (keys.isEmpty) {
    all.remove(day);
  } else {
    all[day] = keys;
  }
  Prefs.setString(kJournalAutoPref, jsonEncode({
    for (final e in all.entries) e.key: e.value.toList()..sort(),
  }));
}
