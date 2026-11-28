import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:openstrap_edge/ble/adapters/_registry.dart';
import 'package:openstrap_edge/compute/inputs/canonical.dart';
import 'package:openstrap_edge/health/hc_wearable.dart';

const _oura = 'com.ouraring.oura';
var _n = 0;

HealthDataPoint _p(HealthDataType type, DateTime from, double value,
        {String source = _oura, DateTime? to}) =>
    HealthDataPoint(
      uuid: 'u${_n++}',
      value: NumericHealthValue(numericValue: value),
      type: type,
      unit: HealthDataUnit.NO_UNIT,
      dateFrom: from,
      dateTo: to ?? from,
      sourceId: '',
      sourcePlatform: HealthPlatformType.googleHealthConnect,
      sourceDeviceId: 'dev',
      sourceName: source,
    );

void main() {
  final t = DateTime(2026, 11, 20, 23);

  test('heart rate: the chosen app only, one per second, nonsense dropped', () {
    final s = hcHrSamples([
      _p(HealthDataType.HEART_RATE, t, 58),
      _p(HealthDataType.HEART_RATE, t, 60), // same second: the later wins
      _p(HealthDataType.HEART_RATE, t.add(const Duration(minutes: 5)), 55),
      _p(HealthDataType.HEART_RATE, t.add(const Duration(minutes: 10)), 300),
      _p(HealthDataType.HEART_RATE, t, 90, source: 'com.other.watch'),
    ], _oura);
    expect([for (final x in s) x.hr], [60, 55]);
    expect(s.first.tsEpoch, t.millisecondsSinceEpoch ~/ 1000);
  });

  test('sleep: stages become epochs, plain asleep is not made a stage', () {
    final e = hcSleepEpochs([
      _p(HealthDataType.SLEEP_DEEP, t, 0,
          to: t.add(const Duration(minutes: 30))),
      _p(HealthDataType.SLEEP_REM, t.add(const Duration(minutes: 30)), 0,
          to: t.add(const Duration(minutes: 50))),
      _p(HealthDataType.SLEEP_ASLEEP, t, 0,
          to: t.add(const Duration(hours: 7))),
    ], _oura);
    expect([for (final x in e) x.stage], ['deep', 'rem']);
  });

  test('steps add up per day and HRV is the day\'s mean, as the app\'s own', () {
    final o = hcObservations([
      _p(HealthDataType.STEPS, DateTime(2026, 11, 21, 9), 1200),
      _p(HealthDataType.STEPS, DateTime(2026, 11, 21, 18), 800),
      _p(HealthDataType.HEART_RATE_VARIABILITY_RMSSD,
          DateTime(2026, 11, 21, 3), 40),
      _p(HealthDataType.HEART_RATE_VARIABILITY_RMSSD,
          DateTime(2026, 11, 21, 4), 60),
    ], _oura, 'Oura');
    final steps = o.singleWhere((x) => x.vendorKey == 'steps');
    final hrv = o.singleWhere((x) => x.vendorKey == 'hrv_avg');
    expect(steps.value, 2000);
    expect(steps.date, '2026-11-21');
    expect(hrv.value, 50);
    expect(steps.attribution, 'Oura');
    expect(kDeviceValueSlot[hrv.vendorKey], 'rmssd');
  });

  test('the apps that wrote heart rate, counted', () {
    expect(
        hcSourcesOf([
          _p(HealthDataType.HEART_RATE, t, 60),
          _p(HealthDataType.HEART_RATE, t, 61),
          _p(HealthDataType.HEART_RATE, t, 70, source: 'com.other.watch'),
          _p(HealthDataType.STEPS, t, 10, source: 'com.phone'),
        ]),
        {_oura: 2, 'com.other.watch': 1});
  });

  test('a Health Connect wearable is a wearable with a column', () {
    expect(categoryOf(kHealthConnectFamily), DeviceCategory.wearable);
    expect(columnFor(kHealthConnectFamily), isNotNull);
    expect(hcAppName(_oura), 'Oura');
    expect(hcDeviceId(_oura), 'hc:$_oura');
  });
}
