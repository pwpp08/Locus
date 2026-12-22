// A ring or watch read through Health Connect (Apple Health on iPhone) instead
// of over Bluetooth, so it keeps working with its own app.
//
// The vendor's app (Oura, Garmin Connect, Zepp…) writes what the device
// measured into Health Connect; this reads it back and banks it as a wearable
// of its own, family [kHealthConnectFamily], device id `hc:<package>`:
//   * heart rate -> `decoded_onehz` (one row per reading), so resting HR, the
//     night's dip, strain and readiness are worked out by the same engine as
//     on any other wearable, at the cadence the app wrote ([kHrCadenceSec]);
//   * sleep stages -> `vendor_sleep_epoch`, the night through the
//     `vendor_staged` rung. A night written as plain "asleep" has no stages,
//     and none are made up for it: the HR-led window covers it;
//   * steps and HRV (RMSSD) -> `observation`, shown as the app's own values,
//     never an input to ours (the canonical column's device cells).
//
// Only the chosen app's rows are read (Health Connect names the package that
// wrote each one), so a phone's step counter or a second watch never lands in
// this wearable's day.
//
// ponytail: the app writes on its own schedule (often hourly), so the day is
// as fresh as its last write; the foreground cadence pulls what is new.

import 'dart:async' show Completer, unawaited;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../ble/adapters/_registry.dart' show TimeAnchor;
import '../ble/adapters/adapter.dart' show NeutralSample;
import '../ble/adapters/host.dart' show BandHost;
import '../compute/inputs/canonical.dart'
    show activeWearableId, setActiveWearable, wearableEnabledCursor;
import '../compute/inputs/garmin_inputs.dart' show kHealthConnectFamily;
import '../compute/vendor_sleep.dart' show VendorEpoch;
import '../data/day_label.dart';
import '../data/db.dart';
import '../data/observation.dart';
import 'health_read_access.dart';
import 'health_source.dart';

export '../compute/inputs/garmin_inputs.dart' show kHealthConnectFamily;

/// The device row of [pkg]'s data.
String hcDeviceId(String pkg) => 'hc:$pkg';

/// The package a device's own app writes to Health Connect under, by
/// registry id: the source a setup looks for first.
const Map<String, String> kHcAppFor = {
  'oura': 'com.ouraring.oura',
  'garmin': 'com.garmin.android.apps.connectmobile',
  'helio': 'com.huami.watch.hmwatchmanager',
  'ultrahuman': 'com.ultrahuman.android',
  'miband234': 'com.xiaomi.hm.health',
  'fitbit_air': 'com.fitbit.FitbitMobile',
};

/// What people call the apps that write wearable data.
const Map<String, String> kHcAppNames = {
  'com.ouraring.oura': 'Oura',
  'com.garmin.android.apps.connectmobile': 'Garmin Connect',
  'com.huami.watch.hmwatchmanager': 'Zepp',
  'com.ultrahuman.android': 'Ultrahuman',
  'com.xiaomi.hm.health': 'Zepp Life',
  'com.fitbit.FitbitMobile': 'Google Health',
  'com.google.android.apps.fitness': 'Google Fit',
  'com.sec.android.app.shealth': 'Samsung Health',
  'fi.polar.polarflow': 'Polar Flow',
  'com.withings.wiscale2': 'Withings',
  'com.coros.coros': 'COROS',
  'com.suunto.android': 'Suunto',
};

/// [pkg] as people know it, the package itself for an app not listed.
String hcAppName(String pkg) => kHcAppNames[pkg] ?? healthSourceName(pkg);

/// The cursor holding the last second read for [pkg].
String hcCursor(String pkg) => 'hc_wearable_read:$pkg';

/// Days read on a first connect.
const int kHcFirstReadDays = 14;

const List<HealthDataType> _sleepStages = [
  HealthDataType.SLEEP_DEEP,
  HealthDataType.SLEEP_LIGHT,
  HealthDataType.SLEEP_REM,
  HealthDataType.SLEEP_AWAKE,
];

/// Everything a connect reads. Apple Health has no RMSSD, only SDNN, which is
/// a different number: an iPhone shows no HRV from the app rather than that.
final List<HealthDataType> kHcWearableTypes = [
  HealthDataType.HEART_RATE,
  if (!Platform.isIOS) HealthDataType.HEART_RATE_VARIABILITY_RMSSD,
  HealthDataType.STEPS,
  ..._sleepStages,
];

bool _from(HealthDataPoint p, String pkg) => healthSourceKey(p) == pkg;

double? _num(HealthDataPoint p) {
  final v = p.value;
  return v is NumericHealthValue ? v.numericValue.toDouble() : null;
}

int _sec(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// [pkg]'s heart-rate readings as wearable rows, one per second (the latest
/// wins). Outside 25–250 bpm is not a heart rate: dropped.
@visibleForTesting
List<NeutralSample> hcHrSamples(List<HealthDataPoint> pts, String pkg) {
  final bySec = <int, int>{};
  for (final p in pts) {
    if (p.type != HealthDataType.HEART_RATE || !_from(p, pkg)) continue;
    final v = _num(p);
    if (v == null || v < 25 || v > 250) continue;
    bySec[_sec(p.dateFrom)] = v.round();
  }
  final secs = bySec.keys.toList()..sort();
  return [
    for (final s in secs)
      NeutralSample(anchor: TimeAnchor.measured, tsEpoch: s, hr: bySec[s]),
  ];
}

/// [pkg]'s staged sleep as epochs. Plain "asleep" is not a stage and is left
/// out.
@visibleForTesting
List<VendorEpoch> hcSleepEpochs(List<HealthDataPoint> pts, String pkg) => [
      for (final p in pts)
        if (_from(p, pkg) && p.dateTo.isAfter(p.dateFrom))
          if (switch (p.type) {
            HealthDataType.SLEEP_DEEP => 'deep',
            HealthDataType.SLEEP_LIGHT => 'light',
            HealthDataType.SLEEP_REM => 'rem',
            HealthDataType.SLEEP_AWAKE => 'wake',
            _ => null,
          } case final stage?)
            VendorEpoch(_sec(p.dateFrom), _sec(p.dateTo), stage),
    ]..sort((a, b) => a.startSec.compareTo(b.startSec));

/// [pkg]'s steps (a day's total) and HRV (a day's mean RMSSD) as its own
/// values, one per local day, under [label].
@visibleForTesting
List<Observation> hcObservations(
    List<HealthDataPoint> pts, String pkg, String label) {
  final steps = <String, double>{};
  final hrv = <String, List<double>>{};
  for (final p in pts) {
    if (!_from(p, pkg)) continue;
    final v = _num(p);
    if (v == null) continue;
    final day = dayLabelOf(p.dateFrom);
    if (p.type == HealthDataType.STEPS && v > 0) {
      steps[day] = (steps[day] ?? 0) + v;
    } else if (p.type == HealthDataType.HEART_RATE_VARIABILITY_RMSSD &&
        v > 0 &&
        v < 300) {
      (hrv[day] ??= []).add(v);
    }
  }
  DateTime at(String day) => DateTime.parse(day);
  return [
    for (final e in steps.entries)
      Observation(
          sourceKind: ObservationSource.imported,
          vendorKey: 'steps',
          value: e.value.round(),
          unit: 'steps',
          attribution: label,
          at: at(e.key)),
    for (final e in hrv.entries)
      Observation(
          sourceKind: ObservationSource.imported,
          vendorKey: 'hrv_avg',
          value: e.value.reduce((a, b) => a + b) / e.value.length,
          unit: 'ms',
          attribution: label,
          at: at(e.key)),
  ];
}

/// How many heart-rate readings each app wrote over [pts]: which apps a
/// wearable's data could come from.
@visibleForTesting
Map<String, int> hcSourcesOf(List<HealthDataPoint> pts) {
  final out = <String, int>{};
  for (final p in pts) {
    if (p.type != HealthDataType.HEART_RATE || p.sourceName.isEmpty) continue;
    final key = healthSourceKey(p);
    out[key] = (out[key] ?? 0) + 1;
  }
  return out;
}

/// What a read banked.
typedef HcReadResult = ({int readings, int nights, int days});

class HcWearable {
  HcWearable({Health? health}) : _health = health ?? Health();
  final Health _health;

  /// Health Connect on Android; Apple Health on an iPhone that may use it.
  static bool get available =>
      Platform.isAndroid || (Platform.isIOS && healthSigned);

  /// Ask to read what a wearable needs. True when anything may be read.
  Future<bool> requestAccess() =>
      requestAnyHealthRead(_health, kHcWearableTypes);

  /// The apps that wrote heart rate over the last three days, most first.
  Future<List<(String, int)>> sources({DateTime? now}) async {
    final end = now ?? DateTime.now();
    try {
      await _health.configure();
      final pts = await readEachHealthType(_health,
          types: const [HealthDataType.HEART_RATE],
          start: end.subtract(const Duration(days: 3)),
          end: end);
      return hcSourcesOf(pts).entries.map((e) => (e.key, e.value)).toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
    } catch (e) {
      debugPrint('[hc_wearable] sources: $e');
      return const [];
    }
  }

  /// Makes [pkg] a wearable: its device row, its flag on, the day's source
  /// when there is none yet, and a first read.
  Future<HcReadResult> connect(String pkg) async {
    final id = hcDeviceId(pkg);
    await LocalDb.upsertDevice(
        id: id,
        adapterId: kHealthConnectFamily,
        label: hcAppName(pkg));
    await LocalDb.setCursor(wearableEnabledCursor(kHealthConnectFamily), '1');
    if (await activeWearableId() == null) await setActiveWearable(id);
    return read(pkg);
  }

  /// Reads [pkg]'s rows since the last read (a fortnight on the first) and
  /// banks them. Never throws: a refused read banks nothing.
  Future<HcReadResult> read(String pkg, {DateTime? now}) async {
    final end = now ?? DateTime.now();
    final last = int.tryParse(await LocalDb.getCursor(hcCursor(pkg)) ?? '');
    // An hour back over the last read: an app writes a stretch late.
    final start = last == null
        ? end.subtract(const Duration(days: kHcFirstReadDays))
        : DateTime.fromMillisecondsSinceEpoch((last - 3600) * 1000);
    final id = hcDeviceId(pkg);
    try {
      await _health.configure();
      final pts = await readEachHealthType(_health,
          types: kHcWearableTypes,
          // A night that ends inside the window started before it.
          start: start.subtract(const Duration(hours: 12)),
          end: end);
      // A locked iPhone refuses every read, which looks like an empty store:
      // leave the cursor, so the next read covers this stretch.
      if (Platform.isIOS && pts.isEmpty) {
        return (readings: 0, nights: 0, days: 0);
      }
      final hr = hcHrSamples(pts, pkg);
      final epochs = hcSleepEpochs(pts, pkg);
      final obs = hcObservations(pts, pkg, hcAppName(pkg));
      if (hr.isNotEmpty) {
        await LocalDb.commitSyncBatch(const [], const [],
            deviceId: id, deviceFamily: kHealthConnectFamily, neutrals: hr);
      }
      await LocalDb.putVendorSleepEpochs(epochs,
          deviceId: id, source: kHealthConnectFamily);
      await LocalDb.putObservations(obs,
          deviceId: id, cursors: {hcCursor(pkg): '${_sec(end)}'});
      if (hr.isNotEmpty || epochs.isNotEmpty) {
        unawaited(LocalDb.markDeviceSynced(id).catchError((_) {}));
        BandHost.onWearableStored?.call();
      }
      return (
        readings: hr.length,
        nights: {
          for (final e in epochs)
            dayLabelOf(DateTime.fromMillisecondsSinceEpoch(e.endSec * 1000)),
        }.length,
        days: {for (final o in obs) o.date}.length,
      );
    } catch (e) {
      debugPrint('[hc_wearable] read $pkg: $e');
      return (readings: 0, nights: 0, days: 0);
    }
  }

  static Future<void>? _readingAll;

  /// Reads every wearable connected through Health Connect. The foreground
  /// cadence and the background worker (hc_background.dart) call this; it
  /// never asks for access. One read at a time: false when another was
  /// already running, which covers this one.
  static Future<bool> readAll() async {
    if (!available) return true;
    if (_readingAll != null) return false;
    final done = Completer<void>();
    _readingAll = done.future;
    try {
      final w = HcWearable();
      for (final row in await LocalDb.deviceRows()) {
        final id = row['id'] as String? ?? '';
        if (row['adapter_id'] != kHealthConnectFamily ||
            !id.startsWith('hc:')) {
          continue;
        }
        await w.read(id.substring(3));
      }
      return true;
    } finally {
      _readingAll = null;
      done.complete();
    }
  }
}
