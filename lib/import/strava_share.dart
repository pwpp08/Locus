// Strava, both ways: the person's choices for the connection (import their
// Strava activities, share finished workouts to Strava, which kinds), and the
// upload itself.
//
// SHARING. A finished workout goes up once, when it is saved, if sharing is
// on and its kind is ticked. One with a route goes up as a GPX file (the
// route, with heart rate per point); one without as a manual activity (kind,
// start, length). Strava's own figures are then Strava's: nothing comes back
// into ours. Each upload is tagged `locus-<session id>`, and the activity id
// Strava gives back is remembered, so the import never brings our own
// workouts back in as Strava ones.
//
// IMPORT. With import on, the activity list is read when the app opens, at
// most every six hours (strava_import.dart does the reading).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/db.dart';
import '../gps/gpx_export.dart';
import '../gps/route_models.dart';
import 'strava_import.dart';

/// The connection's choices, in shared preferences.
class StravaPrefs {
  StravaPrefs._();

  static const kImport = 'strava_import_on';
  static const kShare = 'strava_share_on';
  static const kTypes = 'strava_share_types';
  static const kShared = 'strava_shared_sessions';
  static const kUploaded = 'strava_uploaded_ids';
  static const kAutoAt = 'strava_auto_import_at';

  static Future<SharedPreferences> get _p => SharedPreferences.getInstance();

  static Future<bool> importOn() async => (await _p).getBool(kImport) ?? true;
  static Future<void> setImport(bool on) async =>
      (await _p).setBool(kImport, on);

  static Future<bool> shareOn() async => (await _p).getBool(kShare) ?? false;
  static Future<void> setShare(bool on) async => (await _p).setBool(kShare, on);

  /// The kinds shared, as activity keys ("running", "weightlifting"); null
  /// means every kind.
  static Future<Set<String>?> shareTypes() async {
    return (await _p).getStringList(kTypes)?.toSet();
  }

  static Future<void> setShareTypes(Set<String>? keys) async {
    final p = await _p;
    if (keys == null) {
      await p.remove(kTypes);
    } else {
      await p.setStringList(kTypes, keys.toList()..sort());
    }
  }

  /// Strava activity ids that are our own uploads.
  static Future<Set<String>> uploadedIds() async =>
      ((await _p).getStringList(kUploaded) ?? const []).toSet();

  static Future<bool> _shared(String sessionId) async =>
      ((await _p).getStringList(kShared) ?? const []).contains(sessionId);

  static Future<void> _markShared(String sessionId, String? stravaId) async {
    final p = await _p;
    // The last few hundred are plenty to stop a second upload of the same one.
    List<String> add(String k, String v) {
      final l = [...(p.getStringList(k) ?? const <String>[]), v];
      return l.length > 400 ? l.sublist(l.length - 400) : l;
    }

    await p.setStringList(kShared, add(kShared, sessionId));
    if (stravaId != null) await p.setStringList(kUploaded, add(kUploaded, stravaId));
  }
}

/// A stored `sessions.type` as an activity key: "Trail running" →
/// "trail_running", "Track & field" → "track_and_field".
String activityKeyOf(String? type) => (type ?? '')
    .trim()
    .toLowerCase()
    .replaceAll('&', ' and ')
    .replaceAll(RegExp(r'\s+'), '_');

/// Strava's sport type for one of our activity keys; "Workout" for the rest.
String stravaSportFor(String key) => switch (key) {
      'running' => 'Run',
      'trail_running' => 'TrailRun',
      'walking' => 'Walk',
      'hiking' => 'Hike',
      'cycling' => 'Ride',
      'mountain_biking' => 'MountainBikeRide',
      'indoor_bike' || 'spin' => 'VirtualRide',
      'swimming' => 'Swim',
      'weightlifting' || 'powerlifting' => 'WeightTraining',
      'yoga' => 'Yoga',
      'pilates' => 'Pilates',
      'functional' || 'functional_fitness' || 'crossfit' => 'Crossfit',
      'rowing' => 'Rowing',
      'elliptical' => 'Elliptical',
      'stair_climber' => 'StairStepper',
      'football' || 'soccer' => 'Soccer',
      'tennis' => 'Tennis',
      'badminton' => 'Badminton',
      'padel' => 'Padel',
      'squash' => 'Squash',
      'golf' => 'Golf',
      'climbing' => 'RockClimbing',
      'skiing' => 'AlpineSki',
      'snowboarding' => 'Snowboard',
      'skating' => 'IceSkate',
      'kayaking' => 'Kayaking',
      'surfing' => 'Surfing',
      'hiit' => 'HighIntensityIntervalTraining',
      _ => 'Workout',
    };

/// The GPX `<type>` Strava's file importer reads for a sport.
String _gpxType(String sport) => switch (sport) {
      'Run' || 'TrailRun' => 'running',
      'Walk' => 'walking',
      'Hike' => 'hiking',
      'Ride' || 'MountainBikeRide' || 'VirtualRide' => 'cycling',
      'Swim' => 'swimming',
      _ => 'workout',
    };

/// What one share did: the Strava activity (or upload) id, or why not.
typedef StravaShareResult = ({String? id, String? error});

class StravaShare {
  StravaShare._();

  /// Shares the saved session [id] if sharing is on, it is connected with
  /// permission to upload, its kind is ticked and it has not gone up before.
  /// [route] reads its route, when it has one. Never throws.
  static Future<StravaShareResult?> shareSessionId(
    String id, {
    Future<WorkoutRoute?> Function(String id)? route,
    StravaAccount? account,
  }) async {
    try {
      if (!await StravaPrefs.shareOn()) return null;
      final acct = account ?? StravaAccount();
      if (!await acct.connected() || !await acct.canWrite()) return null;
      if (await StravaPrefs._shared(id)) return null;
      final row = await LocalDb.session(id);
      if (row == null || row['private'] == 1) return null;
      final key = activityKeyOf(row['type'] as String?);
      final types = await StravaPrefs.shareTypes();
      if (types != null && !types.contains(key)) return null;
      final r = await upload(acct, row, route == null ? null : await route(id));
      if (r.error == null) await StravaPrefs._markShared(id, r.id);
      return r;
    } catch (e) {
      debugPrint('[strava] share $id: $e');
      return (id: null, error: 'Could not reach Strava.');
    }
  }

  /// Puts one session on Strava: the route as GPX when it has one, else a
  /// manual activity.
  static Future<StravaShareResult> upload(
    StravaAccount acct,
    Map<String, dynamic> row,
    WorkoutRoute? route, {
    http.Client? client,
  }) async {
    final token = await acct.accessToken();
    if (token == null) return (id: null, error: 'Sign in to Strava again.');
    final http.Client c = client ?? http.Client();
    final id = '${row['id']}';
    final type = (row['type'] as String?)?.trim();
    final sport = stravaSportFor(activityKeyOf(type));
    final name = (type == null || type.isEmpty) ? 'Workout' : type;
    final start = (row['start_ts'] as num?)?.toInt();
    final end = (row['end_ts'] as num?)?.toInt();
    if (start == null || end == null || end <= start) {
      return (id: null, error: 'This workout has no start or end.');
    }
    final strain = (row['strain'] as num?)?.toDouble();
    final kcal = (row['calories'] as num?)?.round();
    final description = [
      if (strain != null) 'Strain ${strain.toStringAsFixed(1)}',
      if (kcal != null && kcal > 0) '$kcal kcal',
      'Tracked with Locus',
    ].join(' · ');
    try {
      final http.Response r;
      if (route != null && route.hasPath) {
        final gpx = buildGpx(route, name: name)
            .replaceFirst('<trkseg>', '<type>${_gpxType(sport)}</type><trkseg>');
        final req = http.MultipartRequest(
            'POST', Uri.https('www.strava.com', '/api/v3/uploads'))
          ..headers['Authorization'] = 'Bearer $token'
          ..fields.addAll({
            'data_type': 'gpx',
            'name': name,
            'description': description,
            'external_id': 'locus-$id.gpx',
          })
          ..files.add(http.MultipartFile.fromBytes(
              'file', utf8.encode(gpx),
              filename: 'locus-$id.gpx'));
        r = await http.Response.fromStream(await c.send(req));
      } else {
        r = await c.post(
          Uri.https('www.strava.com', '/api/v3/activities'),
          headers: {'Authorization': 'Bearer $token'},
          body: {
            'name': name,
            'sport_type': sport,
            'start_date_local': _localIso(start),
            'elapsed_time': '${end - start}',
            'description': description,
            'external_id': 'locus-$id',
          },
        );
      }
      if (r.statusCode == 401 || r.statusCode == 403) {
        return (id: null, error: 'Allow Locus to upload to Strava: connect again.');
      }
      if (r.statusCode == 429) {
        return (id: null, error: 'Strava is limiting requests. Try again later.');
      }
      if (r.statusCode != 200 && r.statusCode != 201) {
        return (id: null, error: 'Strava answered ${r.statusCode}.');
      }
      final j = jsonDecode(r.body);
      final got = j is Map ? (j['activity_id'] ?? j['id']) : null;
      return (id: got?.toString(), error: null);
    } finally {
      if (client == null) c.close();
    }
  }

  /// Reads Strava's activities when import is on and the last read is over
  /// six hours old. Never throws.
  static Future<void> autoImport({StravaAccount? account}) async {
    try {
      if (!await StravaPrefs.importOn()) return;
      final acct = account ?? StravaAccount();
      if (!await acct.connected()) return;
      final p = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - (p.getInt(StravaPrefs.kAutoAt) ?? 0) < 6 * 3600 * 1000) return;
      await p.setInt(StravaPrefs.kAutoAt, now);
      await acct.sync();
    } catch (e) {
      debugPrint('[strava] auto import: $e');
    }
  }

  /// The wall-clock time Strava wants for a manual activity: local, with no
  /// zone ("2026-12-12T07:30:00").
  static String _localIso(int sec) {
    final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}T'
        '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }
}
