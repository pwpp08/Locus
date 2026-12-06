import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ble/ble_state.dart';
import 'package:openstrap_edge/state/alarm_shake.dart';

void main() {
  group('AlarmPayloads.setPayloadForBand on gen4', () {
    final when = DateTime.utc(2026, 10, 23, 6, 30);

    test('no haptics → the 9-byte rev-1 form, unchanged', () {
      expect(AlarmPayloads.setPayloadForBand(when, isGen5: false),
          AlarmPayloads.rev1(when));
    });

    test('custom haptics → the 20-byte rich form carrying them', () {
      const h = [47, 152, 47, 152, 47, 152, 47, 152, 0, 0, 15, 60];
      final p =
          AlarmPayloads.setPayloadForBand(when, isGen5: false, haptics: h);
      expect(p, hasLength(20));
      expect(p.first, 0x04);
      expect(p.sublist(8), h);
    });
  });

  group('AlarmShakeDetector', () {
    List<double> still(int n) => List.filled(n, 1.0);

    // Three seconds of quiet wear: past the warm-up, rest learned.
    AlarmShakeDetector warm() {
      final d = AlarmShakeDetector();
      expect(d.add(still(300), 1000), isFalse);
      return d;
    }

    test('four sharp jolts inside the window is a shake, and says why', () {
      final d = warm();
      var fired = false;
      for (var i = 0; i < 4 && !fired; i++) {
        final f = still(25)..[10] = 3.0;
        fired = d.add(f, 2000 + i * 250);
      }
      expect(fired, isTrue);
      expect(d.lastAccepted, contains('4 jolts'));
      expect(d.lastAccepted, contains('strongest'));
    });

    test('a groggy 2 g shake is enough', () {
      final d = warm();
      var fired = false;
      for (var i = 0; i < 5 && !fired; i++) {
        final f = still(30)..[12] = 2.1;
        fired = d.add(f, 2000 + i * 300);
      }
      expect(fired, isTrue);
    });

    test('three jolts are not a shake', () {
      final d = warm();
      var fired = false;
      for (var i = 0; i < 3; i++) {
        final f = still(25)..[10] = 3.0;
        fired = fired || d.add(f, 2000 + i * 250);
      }
      expect(fired, isFalse);
    });

    test('a single long roll-over excursion is not a shake', () {
      final d = warm();
      expect(d.add(List.filled(60, 2.6), 2000), isFalse);
      expect(d.add(still(100), 3000), isFalse);
    });

    test('jolts spread over more than the window do not add up', () {
      final d = warm();
      var fired = false;
      for (var i = 0; i < 6; i++) {
        final f = still(10)..[5] = 3.0;
        fired = fired || d.add(f, 2000 + i * 1500);
      }
      expect(fired, isFalse);
    });

    test('a hard shake that never lands near 1 g is a shake', () {
      final d = warm();
      // Swinging 2.6 g / 0.2 g every 120 ms, straight across the band.
      final f = [for (var i = 0; i < 80; i++) (i ~/ 12).isEven ? 2.6 : 0.2];
      expect(d.add(f, 2000), isTrue);
    });

    test('a shake that only turns the wrist (|a| flat) is a shake', () {
      final d = warm();
      // Gravity flips between +x and -x every 150 ms; |a| stays 1 g.
      final n = 120;
      final xs = [for (var i = 0; i < n; i++) (i ~/ 15).isEven ? 1.0 : -1.0];
      final z = List.filled(n, 0.0);
      expect(d.add(still(n), 2000, xs: xs, ys: z, zs: z), isTrue);
    });

    test('frames that arrive in one burst still count as separate jolts', () {
      final d = warm();
      var fired = false;
      for (var i = 0; i < 4 && !fired; i++) {
        final f = still(25)..[10] = 3.0;
        fired = d.add(f, 2000); // same arrival time: a batched delivery
      }
      expect(fired, isTrue);
    });

    test('a band whose rest reads 0.5 g still sees a shake', () {
      final d = AlarmShakeDetector();
      expect(d.add(List.filled(300, 0.5), 1000), isFalse);
      var fired = false;
      for (var i = 0; i < 4 && !fired; i++) {
        final f = List.filled(25, 0.5)..[10] = 1.5;
        fired = d.add(f, 2000 + i * 250);
      }
      expect(fired, isTrue);
    });

    test('the buzz itself (vibration of 0.3 to 0.6 g) is not a shake', () {
      final d = warm();
      // A strong buzz, sample by sample, for a minute.
      for (var k = 0; k < 60; k++) {
        final f = [for (var i = 0; i < 100; i++) i.isEven ? 1.6 : 0.5];
        expect(d.add(f, 2000 + k * 1000), isFalse);
      }
    });

    test('the buzz on the axes (vector swing under 1 g) is not a shake', () {
      final d = warm();
      for (var k = 0; k < 60; k++) {
        final xs = [for (var i = 0; i < 100; i++) i.isEven ? 0.5 : -0.5];
        final z = List.filled(100, 0.0);
        expect(d.add(still(100), 2000 + k * 1000, xs: xs, ys: z, zs: z),
            isFalse);
      }
    });

    test('the jump as the motion stream starts never counts', () {
      // First frames of a fresh stream: zeros, then big values, then rest.
      final d = AlarmShakeDetector();
      final f = [
        ...List.filled(10, 0.0),
        for (var i = 0; i < 90; i++) i % 12 < 6 ? 3.2 : 0.1,
      ];
      expect(d.add(f, 1000), isFalse);
      expect(d.add(still(50), 1500), isFalse);
    });

    test('a stream that stops and restarts warms up again', () {
      final d = warm();
      // 10 s later the stream is back, opening with a start-up burst.
      final f = [for (var i = 0; i < 100; i++) i % 12 < 6 ? 3.0 : 0.1];
      expect(d.add(f, 12000), isFalse);
    });
  });

  test('alarm shake window owns the IMU stream', () {
    final i = desiredLiveStreams(
      const LiveStreamOwners(alarmShakeWatch: true),
      gen5: true,
      standardHrFallback: false,
    );
    expect(i.imu, isTrue);
    expect(i.hr, isFalse);
  });
}
