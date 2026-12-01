// custom_activities.dart — activity types the person made themselves.
//
// "Climbing gym", "Padel with Tom": a name, one of the catalogue's icons and
// how it is tracked. Stored in Prefs as a small JSON list and merged into the
// catalogue, so every screen that resolves a session type ([activityByName],
// the chooser, My Day, the detector's suggestions) knows it. The detector
// learns a custom type the same way as a built-in one: sessions kept under
// its name become [KeptSession]s, and a bout that fits them is proposed by
// name.
//
// No MET: the compendium cannot price a sport it has never seen, and a
// guessed MET would be a fabricated calorie figure. The session still gets
// heart-rate calories afterwards (see [Activity.met]).

import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../../state/prefs.dart';
import '../activity_icons.dart';
import '../theme.dart' show C;
import 'catalogue.dart';

const String kCustomActivitiesPref = 'activity.custom_types';

/// The icons a custom type can wear, by stored key.
const Map<String, IconData> kCustomActivityIcons = {
  'exercise': ActIcons.exercise,
  'fitness': ActIcons.fitnessCenter,
  'weight': ActIcons.weight,
  'run': ActIcons.directionsRun,
  'walk': ActIcons.directionsWalk,
  'bike': ActIcons.directionsBike,
  'hike': ActIcons.hiking,
  'pool': ActIcons.pool,
  'rowing': ActIcons.rowing,
  'kayak': ActIcons.kayaking,
  'surf': ActIcons.surfing,
  'ski': ActIcons.downhillSkiing,
  'snowboard': ActIcons.snowboarding,
  'skate': ActIcons.skateboarding,
  'soccer': ActIcons.sportsSoccer,
  'basketball': ActIcons.sportsBasketball,
  'tennis': ActIcons.sportsTennis,
  'volleyball': ActIcons.sportsVolleyball,
  'golf': ActIcons.sportsGolf,
  'martial': ActIcons.sportsMartialArts,
  'mma': ActIcons.sportsMma,
  'gymnastics': ActIcons.sportsGymnastics,
  'yoga': ActIcons.selfImprovement,
  'spa': ActIcons.spa,
  'music': ActIcons.musicNote,
  'bolt': ActIcons.bolt,
  'fire': ActIcons.localFireDepartment,
  'timer': ActIcons.timer,
  'handyman': ActIcons.handyman,
  'yard': ActIcons.yard,
  'pets': ActIcons.pets,
  'trophy': ActIcons.emojiEvents,
};

/// How a custom type is tracked, by stored key.
const Map<String, Track> kCustomActivityTracks = {
  'duration': Track.duration,
  'sets': Track.sets,
  'distance': Track.distance,
  'stillness': Track.stillness,
};

/// One stored custom type.
typedef CustomActivitySpec = ({String name, String icon, String track});

List<CustomActivitySpec>? _cache;

/// The stored types, oldest first. Unreadable entries are skipped.
List<CustomActivitySpec> customActivitySpecs() {
  if (_cache != null) return _cache!;
  final out = <CustomActivitySpec>[];
  try {
    final raw = jsonDecode(Prefs.getString(kCustomActivitiesPref, '[]'));
    if (raw is List) {
      for (final e in raw) {
        if (e is! Map) continue;
        final name = e['name'], icon = e['icon'], track = e['track'];
        if (name is String && name.trim().isNotEmpty) {
          out.add((
            name: name.trim(),
            icon: icon is String && kCustomActivityIcons.containsKey(icon)
                ? icon
                : 'exercise',
            track: track is String && kCustomActivityTracks.containsKey(track)
                ? track
                : 'duration',
          ));
        }
      }
    }
  } catch (_) {}
  return _cache = out;
}

Activity customActivityOf(CustomActivitySpec s) {
  final track = kCustomActivityTracks[s.track] ?? Track.duration;
  return Activity(
    s.name,
    kCustomActivityIcons[s.icon] ?? ActIcons.exercise,
    C.dialStrain,
    track,
    null,
    gps: track == Track.distance,
  );
}

/// The person's own types as catalogue entries.
List<Activity> customActivities() =>
    [for (final s in customActivitySpecs()) customActivityOf(s)];

/// Why [name] cannot be a new type, or null when it can: empty, too long, or
/// already a type (built-in or custom) under the same key.
String? customActivityNameProblem(String name) {
  final n = name.trim();
  if (n.isEmpty) return 'Give it a name.';
  if (n.length > 32) return 'Keep it under 32 characters.';
  if (activityByName(n) != null) return 'There is already an activity called that.';
  return null;
}

void _save(List<CustomActivitySpec> list) {
  _cache = list;
  Prefs.setString(
    kCustomActivitiesPref,
    jsonEncode([
      for (final s in list) {'name': s.name, 'icon': s.icon, 'track': s.track},
    ]),
  );
}

/// Adds a type and returns it as a catalogue entry.
Activity addCustomActivity(CustomActivitySpec s) {
  _save([...customActivitySpecs(), s]);
  return customActivityOf(s);
}

/// Removes the type stored under [typeKey]. Sessions already logged keep
/// their type name; they show with the unknown-activity icon.
void removeCustomActivity(String typeKey) {
  _save([
    for (final s in customActivitySpecs())
      if (customActivityOf(s).typeKey != typeKey) s,
  ]);
}

/// Test seam: forget the cached list so the next read hits Prefs.
@visibleForTesting
void resetCustomActivityCache() => _cache = null;

/// Whether [typeKey] is one of the person's own types.
bool isCustomActivity(String typeKey) =>
    customActivitySpecs().any((s) => customActivityOf(s).typeKey == typeKey);
