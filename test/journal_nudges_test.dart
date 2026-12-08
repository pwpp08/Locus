// The journal notification: one constant title, a line that rotates by day.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/notify/journal_nudges.dart';

void main() {
  test('the title is constant and the line rotates through every variant', () {
    expect(kJournalNudgeTitle, 'Daily Journal');
    final seen = {
      for (var i = 0; i < kJournalNudges.length; i++)
        journalNudgeFor(DateTime(2026, 12, 1 + i)),
    };
    expect(seen.length, kJournalNudges.length);
  });

  test('the same all day, so re-arming replaces it with itself', () {
    expect(journalNudgeFor(DateTime(2026, 12, 4, 0, 5)),
        journalNudgeFor(DateTime(2026, 12, 4, 23, 55)));
  });
}
