import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/discard_learning.dart';

int _at(int day, int h, int m) =>
    DateTime(2026, 11, day, h, m).millisecondsSinceEpoch ~/ 1000;

void main() {
  // Tue 17, Wed 18, Thu 19 Nov 2026: a 30-min "workout" at about 19:00.
  final said = [
    for (final d in [17, 18, 19])
      (startSec: _at(d, 19, d - 15), endSec: _at(d, 19, 30 + d - 15), avgBpm: 104),
  ];

  test('three lookalike discards hold back the fourth', () {
    expect(
        looksLikeDiscarded(
            (startSec: _at(24, 19, 10), endSec: _at(24, 19, 42), avgBpm: 108),
            said),
        isTrue);
  });

  test('a different time, length, heart rate or day kind still comes through', () {
    expect(
        looksLikeDiscarded(
            (startSec: _at(24, 7, 0), endSec: _at(24, 7, 30), avgBpm: 104), said),
        isFalse);
    expect(
        looksLikeDiscarded(
            (startSec: _at(24, 19, 0), endSec: _at(24, 20, 30), avgBpm: 104), said),
        isFalse);
    expect(
        looksLikeDiscarded(
            (startSec: _at(24, 19, 0), endSec: _at(24, 19, 30), avgBpm: 140), said),
        isFalse);
    // Sat 28 Nov.
    expect(
        looksLikeDiscarded(
            (startSec: _at(28, 19, 0), endSec: _at(28, 19, 30), avgBpm: 104), said),
        isFalse);
  });

  test('two are not enough', () {
    expect(
        looksLikeDiscarded(
            (startSec: _at(24, 19, 0), endSec: _at(24, 19, 30), avgBpm: 104),
            said.take(2)),
        isFalse);
  });
}
