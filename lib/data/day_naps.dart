// day_naps.dart — the naps of one day as Home reads them: the derived naps
// plus the ones the user added by hand, oldest first. Shared by Home's
// energy chart and the Stress Monitor so both shade the same sleep.

import 'db.dart' show LocalDb;
import 'local_repository.dart';

/// Each map has 'start' and 'end' (epoch seconds), 'duration_min', 'source'.
/// Empty when the day cannot be read.
Future<List<Map<String, dynamic>>> dayNapsOf(
    LocalRepository repo, String day) async {
  try {
    final nd = await repo.getDayNaps(day);
    final raw = (nd['naps'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final merged = <Map<String, dynamic>>[...raw];
    for (final e in await LocalDb.napEdits(day)) {
      if (e['source'] != 'manual') continue;
      final start = e['start_ts'] as int?;
      final end = e['end_ts'] as int?;
      if (start != null &&
          end != null &&
          !merged.any((m) => m['start'] == start && m['end'] == end)) {
        merged.add({
          'start': start,
          'end': end,
          'duration_min': ((end - start) / 60).round(),
          'source': 'manual',
        });
      }
    }
    return merged
      ..sort((a, b) =>
          ((a['start'] as num?) ?? 0).compareTo((b['start'] as num?) ?? 0));
  } catch (_) {
    return const [];
  }
}
