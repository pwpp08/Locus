import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/nap_merge.dart';

void main() {
  test('two dozes nine minutes apart are one nap', () {
    // 19:40–20:30 and 20:39–21:20, as in the report.
    const t = 1_764_000_000;
    final out = mergeCloseNaps([
      {'start': t, 'end': t + 50 * 60, 'duration_min': 44, 'confidence': .8},
      {'start': t + 59 * 60, 'end': t + 100 * 60, 'duration_min': 38, 'confidence': .6},
    ]);
    expect(out, hasLength(1));
    expect(out.single['end'], t + 100 * 60);
    expect(out.single['duration_min'], 82);
    expect(out.single['in_bed_min'], 100);
    expect(out.single['confidence'], .6);
  });

  test('a long gap or a logged nap keeps them apart', () {
    const t = 1_764_000_000;
    expect(
        mergeCloseNaps([
          {'start': t, 'end': t + 1800},
          {'start': t + 1800 + 20 * 60, 'end': t + 7200},
        ]),
        hasLength(2));
    expect(
        mergeCloseNaps([
          {'start': t, 'end': t + 1800, 'source': 'manual'},
          {'start': t + 1900, 'end': t + 3600},
        ]),
        hasLength(2));
  });
}
