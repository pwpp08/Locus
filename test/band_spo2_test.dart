// The strap's own overnight SpO2 (gen4 v24 inner[82], gen5 v18 inner[74]):
// which bytes are percentages, how a night becomes one value, and that the
// pipeline publishes it — and abstains when the band reported nothing.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/band_spo2.dart';
import 'package:openstrap_edge/compute/derive_prepare.dart'
    show substrateFromDecodedPage;
import 'package:openstrap_edge/compute/onehz_pipeline.dart';

void main() {
  group('bandSpo2Percent', () {
    test('70-100 are readings', () {
      expect(bandSpo2Percent(70), 70);
      expect(bandSpo2Percent(96), 96);
      expect(bandSpo2Percent(100), 100);
    });
    test('no reading, status codes and error bits are not', () {
      for (final raw in [null, 0, 1, 2, 3, 4, 8, 16, 32, 69, 101, 128]) {
        expect(bandSpo2Percent(raw), 0, reason: '$raw');
      }
    });
    test('an error-flagged value (bit 7 over a reading) is refused', () {
      expect(bandSpo2Percent(128 + 96), 0);
    });
    test('the firmware fallback 98 is withheld', () {
      expect(bandSpo2Percent(98), 0);
    });
    test('either generation byte serves a row', () {
      expect(bandSpo2PercentOfRow(g4Byte82: 95), 95);
      expect(bandSpo2PercentOfRow(g5Byte74: 97), 97);
      expect(bandSpo2PercentOfRow(g4Byte82: 0, g5Byte74: 0), 0);
    });
  });

  group('nightlyBandSpo2', () {
    test('no reading is null, never a number', () {
      expect(nightlyBandSpo2(const []), isNull);
      expect(nightlyBandSpo2(List<int>.filled(3600, 0)), isNull);
    });
    test('median of the readings, a latched run counted once', () {
      final night = [
        ...List<int>.filled(100, 0),
        95, 95, 95, 95, 95, // one reading held over five seconds
        ...List<int>.filled(100, 0),
        97,
        ...List<int>.filled(100, 0),
        96,
      ];
      expect(nightlyBandSpo2(night), 96);
    });
    test('even count takes the middle pair', () {
      expect(nightlyBandSpo2([94, 0, 97]), 95.5);
    });
  });

  test('decoded rows carry the band byte into the substrate', () {
    expect(
      substrateFromDecodedPage([
        {'rec_ts': 1780000000, 'hr': 60, 'g4_u8_82': 96},
        {'rec_ts': 1780000001, 'hr': 60, 'g4_u8_82': 0},
        {'rec_ts': 1780000002, 'hr': 60, 'g5_u8_74': 97},
        {'rec_ts': 1780000003, 'hr': 60, 'g5_u8_74': 128 + 97},
        {'rec_ts': 1780000004, 'hr': 60},
      ], const []).bandSpo2,
      [96, 0, 97, 0, 0],
    );
  });

  group('pipeline', () {
    Map<String, dynamic> bundle(List<int> sleepBandSpo2) {
      const t0 = 1780000000;
      const n = 3600;
      return deriveDayBundle(
        DayBundleInput(
          date: '2026-06-01',
          dayTsSec: [for (var i = 0; i < n; i++) t0 + i],
          dayHr: List<int>.filled(n, 60),
          sleepTsSec: [for (var i = 0; i < n; i++) t0 + i],
          sleepHr: List<int>.filled(n, 55),
          sleepRrTsMs: const [],
          sleepRrMs: const [],
          sleepSkinTemp: const [],
          sleepBandSpo2: sleepBandSpo2,
          sleepJson: const {},
          hypnoStages: const [],
          sleepOnsetSec: t0,
          sleepOffsetSec: t0 + n,
          profile: const {},
          deviceFamily: 'gen4',
        ).toJson(),
      );
    }

    test("publishes the band's nightly value", () {
      final night = List<int>.filled(3600, 0)
        ..[600] = 95
        ..[1800] = 97
        ..[3000] = 96;
      final b = bundle(night);
      expect((b['scalars'] as Map)['spo2'], 96);
      final block = b['spo2'] as Map;
      expect(block['value'], 96);
      expect(block['source'], 'band');
      expect(block['band_readings'], 3);
      // ODI is still not computed.
      expect(block['odi_per_hour'], isNull);
    });

    test('abstains when the band reported nothing', () {
      final b = bundle(List<int>.filled(3600, 0));
      expect((b['scalars'] as Map)['spo2'], isNull);
      expect((b['spo2'] as Map)['value'], isNull);
    });
  });
}
