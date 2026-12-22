// The Health Connect origin: the package name is stored as the row's source
// and shown as the app's real name.

import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:openstrap_edge/health/hc_wearable.dart';
import 'package:openstrap_edge/health/health_rhr_seed.dart';
import 'package:openstrap_edge/health/health_source.dart';
import 'package:openstrap_edge/health/health_workout_import.dart';
import 'package:openstrap_edge/ui2/pairing/device_picker.dart';

HealthDataPoint _workout(String origin) => HealthDataPoint(
      uuid: 'w1',
      value: WorkoutHealthValue(
          workoutActivityType: HealthWorkoutActivityType.RUNNING),
      type: HealthDataType.WORKOUT,
      unit: HealthDataUnit.NO_UNIT,
      dateFrom: DateTime(2026, 8, 1, 9),
      dateTo: DateTime(2026, 8, 1, 10),
      sourcePlatform: HealthPlatformType.googleHealthConnect,
      sourceDeviceId: 'dev',
      sourceId: '',
      sourceName: origin,
    );

void main() {
  test('known packages map to app names', () {
    expect(healthSourceName('com.sec.android.app.shealth'), 'Samsung Health');
    expect(healthSourceName('com.google.android.apps.fitness'), 'Google Fit');
    expect(healthSourceName('com.fitbit.FitbitMobile'), 'Fitbit');
    expect(healthSourceName('com.huawei.health'), 'Huawei Health');
  });

  test('every package in the device picker has a name', () {
    for (final d in kHcDevices) {
      expect(kHealthAppNames.containsKey(d.package), isTrue,
          reason: d.package);
    }
  });

  test('unknown packages are prettified', () {
    expect(healthSourceName('com.acme.android.runnerpro'), 'Runnerpro');
    expect(healthSourceName('io.zwift.companion_app'), 'Companion App');
    expect(healthSourceName('com.foo.MyTracker'), 'My Tracker');
    expect(healthSourceName(''), 'Unknown app');
    expect(healthSourceName('Strava'), 'Strava');
  });

  test('labels are the bare app name, no Health Connect mention', () {
    expect(healthSourceLabel('com.sec.android.app.shealth'), 'Samsung Health');
    expect(healthSourceLabel('Strava'), 'Strava');
    expect(healthSourceLabel('HealthKit'), 'HealthKit');
  });

  test('hcAppName falls back to a prettified name, not the raw package', () {
    expect(hcAppName('com.ouraring.oura'), 'Oura');
    expect(hcAppName('com.acme.android.runnerpro'), 'Runnerpro');
  });

  test('a workout import stores the origin package as its source', () {
    final w = workoutsFrom([_workout('com.sec.android.app.shealth')]).single;
    expect(w.source, 'com.sec.android.app.shealth');
    expect(healthSourceLabel(w.source), 'Samsung Health');
  });

  test('rhr seed label names a single origin', () {
    expect(seedSourceLabel({'com.garmin.android.apps.connectmobile'}),
        'Garmin Connect');
    expect(seedSourceLabel({'a.b.c', 'd.e.f'}), 'Health Connect');
    expect(seedSourceLabel({}), 'Health Connect');
  });

  group('Apple Health names the writer by bundle id', () {
    HealthDataPoint from(String id, String name) => HealthDataPoint(
          uuid: 'h1',
          value: NumericHealthValue(numericValue: 60),
          type: HealthDataType.HEART_RATE,
          unit: HealthDataUnit.BEATS_PER_MINUTE,
          dateFrom: DateTime(2026, 12, 1),
          dateTo: DateTime(2026, 12, 1),
          sourcePlatform: HealthPlatformType.appleHealth,
          sourceDeviceId: 'dev',
          sourceId: id,
          sourceName: name,
        );

    test('a known app has the key it has on Android', () {
      final key = healthSourceKey(from('com.ouraring.x', 'Oura'), apple: true);
      expect(key, kHcAppFor['oura']);
      expect(healthSourceKey(from('c', 'Connect'), apple: true),
          kHcAppFor['garmin']);
    });

    test('any other keeps its bundle id and shows its own name', () {
      final watch = from('com.apple.health.ABC', 'Apple Watch');
      expect(healthSourceKey(watch, apple: true), 'com.apple.health.ABC');
      expect(hcAppName('com.apple.health.ABC'), 'Apple Watch');
    });

    test('on Android the package is in the name', () {
      expect(healthSourceKey(from('', 'com.other.app'), apple: false),
          'com.other.app');
    });
  });
}
