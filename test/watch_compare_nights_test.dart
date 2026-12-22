import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/health/watch_compare.dart';

void main() {
  test('stages without a session join into nights', () {
    DateTime at(int d, int h, [int m = 0]) => DateTime(2026, 12, d, h, m);
    expect(
        nightsOf([
          (at(2, 1), at(2, 2)),
          (at(1, 23), at(2, 1)),
          (at(2, 2, 40), at(2, 6)), // up for 40 minutes: the same night
          (at(2, 14), at(2, 15)), // a nap
        ]),
        [(at(1, 23), at(2, 6)), (at(2, 14), at(2, 15))]);
    expect(nightsOf(const []), isEmpty);
  });
}
