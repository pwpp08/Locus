// health_source.dart — which app wrote a Health Connect record.
//
// `health` 12.x puts a record's data origin (the writing app's package name)
// in `HealthDataPoint.sourceName` on Android; `sourceId` is empty there. The
// importers store that raw string as the row's `source`, which keeps it a
// stable key. This file turns it into a name for people, at display time only.
//
// HealthKit is the other way round: `sourceId` is the writer's bundle id and
// `sourceName` what the app calls itself. [healthSourceKey] is the one key
// that works for both.

import 'dart:io' show Platform;

import 'package:health/health.dart';

/// Package -> what people call the app.
const Map<String, String> kHealthAppNames = {
  'com.sec.android.app.shealth': 'Samsung Health',
  'com.google.android.apps.fitness': 'Google Fit',
  'com.google.android.apps.healthdata': 'Health Connect',
  'com.google.android.apps.adm': 'Pixel Watch',
  'com.fitbit.FitbitMobile': 'Fitbit',
  'com.garmin.android.apps.connectmobile': 'Garmin Connect',
  'com.huawei.health': 'Huawei Health',
  'com.xiaomi.hm.health': 'Zepp Life',
  'com.huami.watch.hmwatchmanager': 'Zepp',
  'com.mi.health': 'Mi Fitness',
  'com.xiaomi.wearable': 'Mi Fitness',
  'com.ouraring.oura': 'Oura',
  'fi.polar.polarflow': 'Polar Flow',
  'com.polar.polarflow': 'Polar Flow',
  'com.suunto.android': 'Suunto',
  'com.suunto.connectivity.suunto': 'Suunto',
  'com.withings.wiscale2': 'Withings Health Mate',
  'com.withings.wiom': 'Withings',
  'com.strava': 'Strava',
  'com.coros.coros': 'COROS',
  'com.ultrahuman.android': 'Ultrahuman',
  'com.whoop.android': 'WHOOP',
  'com.runtastic.android': 'Adidas Running',
  'com.nike.ntc': 'Nike Training Club',
  'com.peloton.callisto': 'Peloton',
};

/// What an app calls itself in Apple Health -> its Android package, so a ring
/// or watch has the same key on both phones (kHcAppFor, saved device rows).
const Map<String, String> _packageOfAppleName = {
  'oura': 'com.ouraring.oura',
  'connect': 'com.garmin.android.apps.connectmobile',
  'garmin connect': 'com.garmin.android.apps.connectmobile',
  'zepp': 'com.huami.watch.hmwatchmanager',
  'zepp life': 'com.xiaomi.hm.health',
  'ultrahuman': 'com.ultrahuman.android',
  'fitbit': 'com.fitbit.FitbitMobile',
  'google health': 'com.fitbit.FitbitMobile',
  'google fit': 'com.google.android.apps.fitness',
  'polar flow': 'fi.polar.polarflow',
  'withings': 'com.withings.wiscale2',
  'health mate': 'com.withings.wiscale2',
  'coros': 'com.coros.coros',
  'suunto': 'com.suunto.android',
  'samsung health': 'com.sec.android.app.shealth',
  'huawei health': 'com.huawei.health',
  'mi fitness': 'com.xiaomi.wearable',
  'strava': 'com.strava',
  'whoop': 'com.whoop.android',
};

/// Names seen on Apple Health records whose app is not in the table above.
final Map<String, String> _appleNames = {};

/// The stable key of the app that wrote [p]: its package on Android; on iPhone
/// the same package for an app we know, its bundle id for any other.
String healthSourceKey(HealthDataPoint p, {bool? apple}) {
  if (!(apple ?? Platform.isIOS)) return p.sourceName;
  final known = _packageOfAppleName[p.sourceName.trim().toLowerCase()];
  if (known != null) return known;
  if (p.sourceId.isEmpty) return p.sourceName;
  if (p.sourceName.trim().isNotEmpty) {
    _appleNames[p.sourceId] = p.sourceName.trim();
  }
  return p.sourceId;
}

bool _looksLikePackage(String s) =>
    s.contains('.') && !s.contains(' ') && !s.endsWith('.');

/// [raw] (a package name, or a name an importer already chose such as
/// "Strava") as people know it. An unknown package is prettified from its last
/// meaningful segment; anything that is not a package passes through.
String healthSourceName(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return 'Unknown app';
  final known = kHealthAppNames[s] ?? _appleNames[s];
  if (known != null) return known;
  if (!_looksLikePackage(s)) return s;
  const skip = {
    'android', 'app', 'apps', 'mobile', 'main', 'free', 'pro', 'wear',
    'health', 'fitness',
  };
  final parts = s.split('.').where((p) => p.isNotEmpty).toList();
  // Drop the tld-like head (com / org / fi ...), keep the rest.
  final rest = parts.length > 2 ? parts.sublist(1) : parts.sublist(parts.length - 1);
  var pick = rest.last;
  for (final p in rest.reversed) {
    if (!skip.contains(p.toLowerCase())) {
      pick = p;
      break;
    }
  }
  final words = pick
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .split(RegExp(r'[_\-\s]+'))
      .where((w) => w.isNotEmpty);
  return words.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
}

/// The label for a source line: just the app's name ("Samsung Health"), never
/// a mention of Health Connect. Same as [healthSourceName]; kept as the one
/// call display code uses.
String healthSourceLabel(String? raw) => healthSourceName(raw);

/// A stored device label as shown. Health Connect apps connected before
/// labels became the bare app name were saved as "Oura (Health Connect)".
String? shownDeviceLabel(String? label) =>
    label?.replaceAll(' (Health Connect)', '');
