import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/activity_classifier.dart';

/// A day around one lifting session: resting 60 bpm, then 70 minutes of sets
/// (75 s at 135 bpm) and rests (150 s at 102 bpm), then rest again.
({List<int> ts, List<int> hr}) _day({int sessionMin = 70}) {
  const t0 = 1_700_000_000;
  final ts = <int>[], hr = <int>[];
  for (var t = 0; t < 4 * 3600; t++) {
    ts.add(t0 + t);
    final inSession = t >= 3600 && t < 3600 + sessionMin * 60;
    hr.add(inSession ? ((t - 3600) % 225 < 75 ? 135 : 102) : 60);
  }
  return (ts: ts, hr: hr);
}

void main() {
  const t0 = 1_700_000_000;
  test('a lifting session flagged for 20 minutes grows to its full 70', () {
    final d = _day();
    final (s, e) = growIntervalSession(
      tsSec: d.ts,
      hr: d.hr,
      // The detector's hardest stretch: 25 to 45 minutes in.
      startSec: t0 + 3600 + 25 * 60,
      endSec: t0 + 3600 + 45 * 60,
      restingBpm: 60,
      maxBpm: 190,
    );
    expect((s - (t0 + 3600)).abs(), lessThanOrEqualTo(60));
    expect((e - (t0 + 3600 + 70 * 60)).abs(), lessThanOrEqualTo(60));
  });

  test('it never grows into a logged session', () {
    final d = _day();
    final logged = t0 + 3600 + 10 * 60;
    final (s, _) = growIntervalSession(
      tsSec: d.ts,
      hr: d.hr,
      startSec: t0 + 3600 + 25 * 60,
      endSec: t0 + 3600 + 45 * 60,
      restingBpm: 60,
      maxBpm: 190,
      excluded: [
        [t0, logged],
      ],
    );
    expect(s, greaterThanOrEqualTo(logged));
  });

  test('resting either side is not added', () {
    final d = _day(sessionMin: 20);
    final (s, e) = growIntervalSession(
      tsSec: d.ts,
      hr: d.hr,
      startSec: t0 + 3600,
      endSec: t0 + 3600 + 20 * 60,
      restingBpm: 60,
      maxBpm: 190,
    );
    // Within the minute the edge falls in (minutes are epoch-aligned).
    expect((s - (t0 + 3600)).abs(), lessThan(60));
    expect((e - (t0 + 3600 + 20 * 60)).abs(), lessThan(60));
  });
}
