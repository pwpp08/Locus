// The alarm editor's countdown line and what Done hands back.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/alarm_editor.dart';

void main() {
  test('the countdown reads in hours and minutes, then days', () {
    final now = DateTime(2026, 12, 2, 22, 47);
    expect(nextAlarmText(DateTime(2026, 12, 3, 6, 10), now),
        'Next alarm in 7 hours 23 minutes');
    expect(nextAlarmText(DateTime(2026, 12, 2, 23, 47), now),
        'Next alarm in 1 hour');
    expect(nextAlarmText(DateTime(2026, 12, 2, 22, 48), now),
        'Next alarm in 1 minute');
    expect(nextAlarmText(DateTime(2026, 12, 4, 4, 55), now),
        'Next alarm in 1 day 6 hours');
    expect(nextAlarmText(now, now), 'Ringing now');
  });
}
