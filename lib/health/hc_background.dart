// Health Connect read with the app closed: a watch or ring's data arrives
// without opening Locus.
//
// Android's HealthConnectReadWorker wakes the app's one engine every ~30 min
// and calls [HcBackgroundRead.handle] over 'openstrap/hc_background'. The read
// runs here, inside the app's own state, so nothing opens the database from a
// second isolate; what it banks is re-derived through the same hook as a
// foreground read. Health Connect only answers a closed app that holds its
// background-read permission, so without it a wake reads nothing.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';

import '../data/db.dart';
import '../state/prefs.dart';
import 'hc_wearable.dart';

/// Flutter prefs key the native worker reads on a cold start: on while a
/// Health Connect device is connected.
const String kHcBackgroundPref = 'hc_background_read';

/// What one background wake did.
enum HcWakeOutcome { ok, denied, busy, off, error }

class HcBackgroundRead {
  HcBackgroundRead._();

  static const _wake = MethodChannel('openstrap/hc_background');
  static const _native = MethodChannel('openstrap/android_background');

  /// Answers the worker. Attached once the app's state has its derive hook,
  /// so a wake that lands earlier is told to ask again.
  static void attach() {
    if (!Platform.isAndroid) return;
    _wake.setMethodCallHandler((call) async {
      if (call.method != 'read') throw MissingPluginException();
      return (await handle()).name;
    });
  }

  /// One wake: read every Health Connect device when the background read is
  /// allowed. [authorized] and [read] are seams for tests.
  static Future<HcWakeOutcome> handle({
    Future<bool> Function()? authorized,
    Future<bool> Function()? read,
  }) async {
    try {
      if (!await hasHcDevice()) return HcWakeOutcome.off;
      final ok = await (authorized ?? _authorized)();
      if (!ok) return HcWakeOutcome.denied;
      final ran = await (read ?? HcWearable.readAll)();
      return ran ? HcWakeOutcome.ok : HcWakeOutcome.busy;
    } catch (e) {
      debugPrint('[hc_background] wake: $e');
      return HcWakeOutcome.error;
    }
  }

  static Future<bool> _authorized() async {
    final h = Health();
    await h.configure();
    return h.isHealthDataInBackgroundAuthorized();
  }

  /// Whether any device is connected through Health Connect.
  static Future<bool> hasHcDevice() async {
    for (final row in await LocalDb.deviceRows()) {
      final id = row['id'] as String? ?? '';
      if (row['adapter_id'] == kHealthConnectFamily && id.startsWith('hc:')) {
        return true;
      }
    }
    return false;
  }

  /// Arms or stops the worker to match whether a Health Connect device is
  /// connected. Cheap and idempotent: the app's start and every connect call
  /// it.
  static Future<void> sync() async {
    if (!Platform.isAndroid) return;
    try {
      final on = await hasHcDevice();
      await Prefs.setBoolAcked(kHcBackgroundPref, on);
      await _native.invokeMethod<bool>('scheduleHcBackgroundRead', on);
    } catch (e) {
      debugPrint('[hc_background] sync: $e');
    }
  }

  /// Asks for Health Connect's background-read permission, where this
  /// Health Connect offers it. True when it is held afterwards.
  static Future<bool> ask() async {
    if (!Platform.isAndroid) return false;
    try {
      final h = Health();
      await h.configure();
      if (!await h.isHealthDataInBackgroundAvailable()) return false;
      if (await h.isHealthDataInBackgroundAuthorized()) return true;
      return await h.requestHealthDataInBackgroundAuthorization();
    } catch (e) {
      debugPrint('[hc_background] ask: $e');
      return false;
    }
  }
}
