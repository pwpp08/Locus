// Tests for the battery-audit PR's pure policy surfaces that shipped without
// any: DeriveDebouncer's background tier (the biggest behaviour change in the
// PR — one pass per 16-min maxWait instead of per 5-min fresh window),
// isLinkStale's no-stream bar (the keep-alive poll swap's correctness
// condition), and the widget snapshot fingerprint (which already shipped one
// silent-freeze bug inside this PR — a missing key — that a reviewer caught
// rather than a test).

import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/ble/ble_state.dart';
import 'package:openstrap_edge/sync/sync_policy.dart';
import 'package:openstrap_edge/widget/widget_service.dart';

DeriveDebouncer _deb() => const DeriveDebouncer();

void main() {
  group('DeriveDebouncer.nextCheckDelay — background tier', () {
    test('background beats fresh/stale whenever isBackgrounded', () {
      // Fresh data + backgrounded: the background tier (1 min quiet / 16 min
      // max) wins over fresh's 1-min quiet / 5-min max.
      final d = _deb().nextCheckDelay(
        sinceLastRecord: const Duration(seconds: 5),
        sinceFirstPending: const Duration(seconds: 5),
        dataStaleness: const Duration(minutes: 1),
        isBackgrounded: true,
      );
      // quiet(1m) - 5s sinceLast vs maxWait(16m) - 5s pending → 55s
      expect(d, const Duration(seconds: 55));
    });

    test('background tier is 1 min quiet / 16 min max', () {
      const deb = DeriveDebouncer();
      expect(deb.backgroundQuietPeriod, const Duration(minutes: 1));
      expect(deb.backgroundMaxWait, const Duration(minutes: 16));
      // One 15-min offload interval must be able to fire a derive: the max
      // wait is longer than the offload cadence, the quiet period is not.
      expect(deb.backgroundMaxWait,
          greaterThan(const Duration(seconds: kBackfillIntervalSeconds)));
      expect(deb.backgroundQuietPeriod,
          lessThan(const Duration(seconds: kBackfillIntervalSeconds)));
    });

    test('an offload burst derives one minute after it goes quiet', () {
      final deb = _deb();
      bool fire(Duration sinceLast) => deb.shouldDerive(
            hasPending: true,
            sinceLastRecord: sinceLast,
            sinceFirstPending: sinceLast + const Duration(seconds: 20),
            dataStaleness: const Duration(minutes: 2),
            isBackgrounded: true,
          );
      expect(fire(const Duration(seconds: 59)), isFalse);
      expect(fire(const Duration(minutes: 1)), isTrue);
    });

    test('background maxWait caps at 16 min of pending work', () {
      final d = _deb().nextCheckDelay(
        sinceLastRecord: Duration.zero,
        sinceFirstPending: const Duration(minutes: 15, seconds: 30),
        dataStaleness: const Duration(minutes: 3),
        isBackgrounded: true,
      );
      expect(d, const Duration(seconds: 30),
          reason: 'maxWait 16m - 15m30s pending = 30s (quiet 1m is later)');
    });

    test('foreground still wins over background when both set', () {
      final d = _deb().nextCheckDelay(
        sinceLastRecord: const Duration(seconds: 2),
        sinceFirstPending: const Duration(seconds: 2),
        dataStaleness: const Duration(hours: 5),
        isForeground: true,
        isBackgrounded: false,
      );
      expect(d, lessThan(const Duration(seconds: 15)),
          reason: 'a human is staring at the screen');
    });

    test('never returns less than the 1 s floor', () {
      final d = _deb().nextCheckDelay(
        sinceLastRecord: const Duration(minutes: 30),
        sinceFirstPending: const Duration(minutes: 50),
        dataStaleness: const Duration(minutes: 31),
        isBackgrounded: true,
      );
      expect(d, equals(const Duration(seconds: 1)));
    });
  });

  group('ViewRefreshPolicy — refresh on view', () {
    test('fresh data does not ask', () {
      expect(
          ViewRefreshPolicy.shouldRequest(const Duration(minutes: 4), null),
          isFalse);
    });

    test('data 5 min old, or none at all, asks', () {
      expect(
          ViewRefreshPolicy.shouldRequest(const Duration(minutes: 5), null),
          isTrue);
      expect(ViewRefreshPolicy.shouldRequest(null, null), isTrue);
    });

    test('rate limit: no second ask inside the min gap, then allowed', () {
      const stale = Duration(minutes: 20);
      expect(
          ViewRefreshPolicy.shouldRequest(stale, const Duration(seconds: 119)),
          isFalse);
      expect(
          ViewRefreshPolicy.shouldRequest(stale, const Duration(minutes: 2)),
          isTrue);
      expect(ViewRefreshPolicy.minGap,
          greaterThan(const Duration(seconds: 90)),
          reason: 'must sit above the engine 90 s foreground floor');
    });

    test('ageOfMinute: minutes since the last scored minute, never negative',
        () {
      final now = DateTime(2026, 12, 8, 10, 30);
      expect(ViewRefreshPolicy.ageOfMinute(null, now), isNull);
      expect(ViewRefreshPolicy.ageOfMinute(10 * 60 + 10, now),
          const Duration(minutes: 20));
      expect(ViewRefreshPolicy.ageOfMinute(11 * 60, now), Duration.zero);
    });
  });

  group('isLinkStale no-stream bar vs the keep-alive poll cadence', () {
    test('one dropped poll reply does NOT trip the bar', () {
      // Poll forced after 45 s silence on ~30 s ticks; a dropped REPLY is
      // retried within the next tick, so a healthy quiet link shows ≤ ~80 s.
      const bar = Duration(seconds: kLinkFreshnessNoStreamSeconds);
      const worstHealthyAfterOneDrop = Duration(seconds: 80);
      expect(worstHealthyAfterOneDrop < bar, isTrue);
      expect(isLinkStale(worstHealthyAfterOneDrop, liveStreamArmed: false),
          isFalse);
    });

    test('two consecutive missed polls DO trip it', () {
      expect(isLinkStale(const Duration(seconds: kLinkFreshnessNoStreamSeconds),
          liveStreamArmed: false), isTrue);
    });

    test('streaming bar stays tighter than the fuse', () {
      expect(kLinkFreshnessSeconds, lessThan(kLivenessFuseSeconds));
      expect(isLinkStale(const Duration(seconds: 30)), isTrue);
      expect(isLinkStale(const Duration(seconds: 29)), isFalse);
    });
  });

  group('widget snapshot fingerprint', () {
    test('covers every key push writes', () {
      // The gate silently freezes any key absent from the fingerprint. This
      // assertion IS the review fix: #261 added ring_*/sleep_efficiency to
      // push() and the shipped fingerprint did not know. Keep in lockstep
      // with push().
      for (final key in [
        'statusDay',
        'has_data',
        'readiness',
        'readiness_tier',
        'readiness_band',
        'hrv',
        'hrv_baseline',
        'strain',
        'sleep_min',
        'sleep_need_min',
        'rhr',
        'sleep_efficiency',
        'overnight_why',
        'coach_line',
        'ring_recovery_state',
        'ring_recovery_value',
        'ring_recovery_sub',
        'ring_recovery_why',
        'ring_recovery_frac',
        'ring_strain_state',
        'ring_strain_frac',
        'ring_sleep_state',
        'ring_sleep_frac',
        // updated_at deliberately excluded: write-time metadata.
      ]) {
        if (key == 'updated_at') continue;
        expect(
          WidgetService.fingerprintKeyOrder,
          contains(key),
          reason: '$key is written by push() but not fingerprinted — '
              'it would freeze until the next real change',
        );
      }
      expect(WidgetService.fingerprintKeyOrder, isNot(contains('updated_at')));
    });
  });
}
