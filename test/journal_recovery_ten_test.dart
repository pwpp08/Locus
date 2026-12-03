import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/journal_fields.dart';

void main() {
  test('the ten first-open questions are all real, distinct catalogue entries',
      () {
    expect(kJournalRecoveryTen.length, 10);
    expect(kJournalRecoveryTen.toSet().length, 10);
    for (final k in kJournalRecoveryTen) {
      expect(kJournalBehaviorsByKey.containsKey(k), isTrue, reason: k);
    }
  });
}
