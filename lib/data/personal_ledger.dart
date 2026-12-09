// personal_ledger.dart — where the person's own answers are kept for the
// models in compute/personal_learning.dart.
//
// One `compute_freshness` row each (a key and a JSON payload: no schema
// change, nothing to migrate), read and written on the DB-owning isolate.
// The rows are the person's, so a re-derive and an algo bump never touch
// them; they are only ever replaced by a fresher ledger.

import 'dart:convert';

import '../compute/personal_learning.dart';
import 'db.dart';

class PersonalLedger {
  const PersonalLedger._();

  static const String boutKey = 'personal_bouts';
  static const String sleepKey = 'personal_sleep_corrections';

  static Future<List<T>> _read<T>(
      String key, T? Function(Object?) parse) async {
    try {
      final row = await LocalDb.computeFreshness(key);
      final raw = row?['payload_json'];
      if (raw is! String || raw.isEmpty) return const [];
      final j = jsonDecode(raw);
      if (j is! List) return const [];
      return [for (final e in j) ?parse(e)];
    } catch (_) {
      // A ledger that cannot be read is an empty one: the generic rules and
      // the detector's own windows carry on.
      return const [];
    }
  }

  static Future<List<BoutExample>> bouts() =>
      _read(boutKey, BoutExample.fromJson);

  static Future<void> saveBouts(List<BoutExample> all) => LocalDb
      .putComputeFreshness(
          boutKey, jsonEncode([for (final e in all) e.toJson()]));

  /// Adds [added] to the bout examples (a session already in it is replaced).
  /// Writes nothing when nothing changed, so a day re-derived ten times does
  /// not rewrite the row ten times.
  static Future<void> addBouts(List<BoutExample> added) async {
    if (added.isEmpty) return;
    final now = await bouts();
    final merged = mergeBoutExamples(now, added);
    if (jsonEncode([for (final e in merged) e.toJson()]) ==
        jsonEncode([for (final e in now) e.toJson()])) {
      return;
    }
    await saveBouts(merged);
  }

  static Future<List<SleepCorrection>> sleepCorrections() =>
      _read(sleepKey, SleepCorrection.fromJson);

  static Future<void> addSleepCorrection(SleepCorrection c) async {
    final merged = recordCorrection(await sleepCorrections(), c);
    await LocalDb.putComputeFreshness(
        sleepKey, jsonEncode([for (final e in merged) e.toJson()]));
  }

  /// The shift the corrections so far support, or null.
  static Future<SleepShift?> sleepShift({int? nowSec}) async => learnSleepShift(
        await sleepCorrections(),
        nowSec: nowSec ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
}
