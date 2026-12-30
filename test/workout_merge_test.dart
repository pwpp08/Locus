import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_analytics/onehz.dart' as ana;
import 'package:openstrap_edge/compute/workout_merge.dart';

ana.DetectedWorkout _b(int startMin, int endMin, int avg, int peak) =>
    ana.DetectedWorkout(
      startSec: startMin * 60,
      endSec: endMin * 60,
      avgBpm: avg,
      peakBpm: peak,
      durationMin: endMin - startMin,
      sport: 'weightlifting',
    );

void main() {
  test('lifting with five-minute rests is one workout', () {
    // The user's day: 15:54-16:18, 16:23-16:38, 16:44-16:57.
    final m = mergeCloseBouts([_b(954, 978, 120, 150), _b(983, 998, 110, 140),
        _b(1004, 1017, 130, 160)]);
    expect(m, hasLength(1));
    expect(m.single.startSec, 954 * 60);
    expect(m.single.endSec, 1017 * 60);
    expect(m.single.durationMin, 63);
    expect(m.single.peakBpm, 160);
    // Weighted by duration: (120*24 + 110*15 + 130*13) / 52.
    expect(m.single.avgBpm, ((120 * 24 + 110 * 15 + 130 * 13) / 52).round());
  });

  test('a session an hour later stays its own', () {
    final m = mergeCloseBouts([_b(600, 630, 120, 150), _b(700, 730, 120, 150)]);
    expect(m, hasLength(2));
  });

  test('exactly eight minutes apart merges; nine does not', () {
    expect(mergeCloseBouts([_b(0, 10, 100, 120), _b(18, 28, 100, 120)]), hasLength(1));
    expect(mergeCloseBouts([_b(0, 10, 100, 120), _b(19, 29, 100, 120)]), hasLength(2));
  });

  test('a logged session in the gap keeps them apart', () {
    final m = mergeCloseBouts([_b(0, 10, 100, 120), _b(16, 26, 100, 120)],
        keepApart: [[11 * 60, 15 * 60]]);
    expect(m, hasLength(2));
  });

  test('light pre-run bout does not merge onto a hard run', () {
    final m = mergeCloseBouts([
      _b(0, 30, 98, 118),
      _b(35, 64, 158, 178),
    ]);
    expect(m, hasLength(2));
  });

  test('distinct non-empty sports do not merge', () {
    final m = mergeCloseBouts([
      ana.DetectedWorkout(
        startSec: 0,
        endSec: 10 * 60,
        avgBpm: 120,
        peakBpm: 135,
        durationMin: 10,
        sport: 'walking',
      ),
      ana.DetectedWorkout(
        startSec: 14 * 60,
        endSec: 34 * 60,
        avgBpm: 135,
        peakBpm: 155,
        durationMin: 20,
        sport: 'running',
      ),
    ]);
    expect(m, hasLength(2));
  });

  test('order in does not matter', () {
    final m = mergeCloseBouts([_b(16, 26, 100, 120), _b(0, 10, 100, 120)]);
    expect(m.single.startSec, 0);
  });
}
