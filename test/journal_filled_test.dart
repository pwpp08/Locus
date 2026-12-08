// The journal tick means the person filled the journal in: not a weight
// logged elsewhere, not a moment bookmark, not an answer the app gave.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/journal_fields.dart';
import 'package:openstrap_edge/data/journal_filled.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/journal_compose.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends LocalRepository {
  final metrics = <String, Map<String, JournalMetricValue>>{};
  final rows = <Map<String, dynamic>>[];
  @override
  Future<Map<String, JournalMetricValue>> getJournalMetrics(String d) async =>
      {...?metrics[d]};
  @override
  Future<List<Map<String, dynamic>>> getJournal({String range = '30d'}) async =>
      rows;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
  });

  test('a weight alone does not tick the day; one answer does', () async {
    final repo = _Repo();
    repo.metrics['2026-12-07'] = {'weight_kg': const JournalMetricValue(80)};
    expect(await journalLoggedDays(repo, ['2026-12-07']), isEmpty);
    repo.metrics['2026-12-07']!['bhv_walk'] = const JournalMetricValue(1);
    expect(await journalLoggedDays(repo, ['2026-12-07']), {'2026-12-07'});
  });

  test('a moment bookmark alone does not tick; a chosen tag or note does', () {
    expect(journalDayFilled(tags: ['moment 07:30']), isFalse);
    expect(journalDayFilled(tags: ['moment 07:30', 'sauna']), isTrue);
    expect(journalDayFilled(note: ' hi '), isTrue);
  });

  test('an answer the app filled in does not tick; a changed one does', () async {
    final repo = _Repo();
    const d = '2026-12-07';
    repo.metrics[d] = {'bhv_alarm': const JournalMetricValue(1)};
    setJournalAutoKeys(d, {'bhv_alarm'});
    expect(await journalLoggedDays(repo, [d]), isEmpty);
    setJournalAutoKeys(d, {});
    expect(await journalLoggedDays(repo, [d]), {d});
  });
}
