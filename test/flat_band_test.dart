// The charge reminder: a low, not-charging band that has been silent for
// 45 minutes is taken for flat, once per reading.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/sync/background_sync.dart';

void main() {
  const now = 1_800_000_000;
  bool due({
    double? pct = 9,
    bool charging = false,
    int? batTs = now - 3600,
    int? recTs = now - 3000,
    int? reminded,
  }) =>
      flatBandDue(
        lastPct: pct,
        lastCharging: charging,
        lastBatteryTs: batTs,
        lastRecordTs: recTs,
        nowSec: now,
        lowPct: 15,
        remindedForTs: reminded,
      );

  test('low and quiet for 45 minutes', () => expect(due(), isTrue));
  test('not low', () => expect(due(pct: 40), isFalse));
  test('charging', () => expect(due(charging: true), isFalse));
  test('heard from recently', () => expect(due(recTs: now - 600), isFalse));
  test('once per reading',
      () => expect(due(reminded: now - 3600), isFalse));
  test('no battery known', () => expect(due(pct: null), isFalse));
}
