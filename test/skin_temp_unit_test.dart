// The skin-temperature read: every family lands in centi-°C. gen4's
// `skin_temp_raw` (u16 @68) is not a temperature and is never read; its real
// skin sensor is the inner[72] word in tenths of °C (`g4_i16_72`).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derive_prepare.dart';

void main() {
  group('skin temperature via substrateFromDecodedPage',
      () {
    test('a raw-only day has no skin temperature: u16 @68 is not one', () {
      final frames = [
        for (var t = 0; t < 5; t++)
          {'rec_ts': 1000 + t, 'hr': 60, 'skin_temp_raw': 30000 + t},
      ];
      final sub = substrateFromDecodedPage(frames, const []);
      expect(sub.skinTemp, [0, 0, 0, 0, 0]);
    });

    test('a c-only day converts to centi-°C unchanged', () {
      final frames = [
        for (var t = 0; t < 3; t++)
          {'rec_ts': 2000 + t, 'hr': 60, 'skin_temp_c': 33.0 + t / 10},
      ];
      final sub = substrateFromDecodedPage(frames, const []);
      expect(sub.skinTemp, [3300, 3310, 3320]);
    });

    test('a gen4 row reads its inner[72] word as tenths of °C', () {
      final frames = [
        // Stored before skin_temp_c was filled for gen4: only the word.
        {'rec_ts': 3000, 'hr': 60, 'skin_temp_raw': 700, 'g4_i16_72': 337},
        // 700 is the firmware's "no reading" value: absent, not 70 °C.
        {'rec_ts': 3001, 'hr': 60, 'skin_temp_raw': 701, 'g4_i16_72': 700},
        // skin_temp_c wins when both are there.
        {'rec_ts': 3002, 'hr': 60, 'skin_temp_c': 33.9, 'g4_i16_72': 339},
      ];
      final sub = substrateFromDecodedPage(frames, const []);
      expect(sub.skinTemp, [3370, 0, 3390]);
    });
  });

  group('structural: skin_temp_raw and skin_temp_c never write from each '
      'other\'s value', () {
    test('no lib/ file crosses skin_temp_raw <-> skin_temp_c', () {
      // Cites lib/ble/adapters/adapter.dart's per-family signal-declaration
      // doc comment as the invariant being enforced: a family reports at
      // most one of these two per row, and no writer may launder one into
      // the other's column.
      final rawKey = RegExp(r"'skin_temp_raw'\s*:");
      final cKey = RegExp(r"'skin_temp_c'\s*:");
      final crossedNameOnRawLine = RegExp(r'skinTempC|skin_temp_c');
      final crossedNameOnCLine = RegExp(r'skinTempRaw|skin_temp_raw');
      final offenders = <String>[];
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        for (final line in f.readAsStringSync().split('\n')) {
          if (rawKey.hasMatch(line) && crossedNameOnRawLine.hasMatch(line)) {
            offenders.add('${f.path}: $line');
          }
          if (cKey.hasMatch(line) && crossedNameOnCLine.hasMatch(line)) {
            offenders.add('${f.path}: $line');
          }
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });
  });
}
