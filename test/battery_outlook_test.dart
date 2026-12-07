import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/battery_outlook.dart';
import 'package:openstrap_edge/notify/battery_forecast.dart';

void main() {
  final now = DateTime(2026, 12, 7, 22);
  final wake = DateTime(2026, 12, 8, 6); // 8 h away

  List<BatterySample> run(double start, double perHour, {int hours = 6}) => [
        for (var h = hours; h >= 0; h--)
          BatterySample(
            tsSec: now.subtract(Duration(hours: h)).millisecondsSinceEpoch ~/ 1000,
            pct: start - perHour * (hours - h),
            charging: false,
          ),
      ];

  test('unknown battery never warns', () {
    expect(
        batteryWontLastUntil(
            pct: null, charging: false, now: now, wakeAt: wake),
        isFalse);
  });

  test('on the charger never warns', () {
    expect(
        batteryWontLastUntil(pct: 5, charging: true, now: now, wakeAt: wake),
        isFalse);
  });

  test('no history: the default drain and the margin decide', () {
    // 8 h at 1.2 %/h = 9.6, plus the 10 margin = 19.6.
    expect(batteryWontLastUntil(pct: 19, charging: false, now: now, wakeAt: wake),
        isTrue);
    expect(batteryWontLastUntil(pct: 21, charging: false, now: now, wakeAt: wake),
        isFalse);
  });

  test('a band draining faster than the default warns on its own rate', () {
    // 3 %/h: 8 h = 24, and 30% leaves 6, inside the 10 margin. The default
    // 1.2 %/h would have left 20 and stayed quiet.
    final s = run(48, 3);
    expect(
        batteryWontLastUntil(
            pct: 30, charging: false, now: now, wakeAt: wake, samples: s),
        isTrue);
    expect(batteryWontLastUntil(pct: 30, charging: false, now: now, wakeAt: wake),
        isFalse);
  });

  test('a slow observed drain beats the cautious default', () {
    final s = run(31, .5); // 0.5 %/h: 4 + 10 = 14 needed, 28 left
    expect(
        batteryWontLastUntil(
            pct: 28, charging: false, now: now, wakeAt: wake, samples: s),
        isFalse);
  });

  test('a wake time already past warns about nothing', () {
    expect(
        batteryWontLastUntil(
            pct: 3, charging: false, now: now, wakeAt: now),
        isFalse);
  });
}
