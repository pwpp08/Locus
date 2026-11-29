// The trip the Sleep planner is moving the body clock for, the tasks ticked on
// it, and the reports of trips that ended. Kept in [Prefs] as JSON: it is a
// handful of numbers, and nothing reads it off the UI isolate.
//
// Every trip also leaves its PROTECTED days, from the plan's first morning to
// the day the user adapted (or the plan's last). The cross-day rollup leaves
// those nights out of Sleep Consistency: the plan asked for them to move, and
// a score that drops for following it would punish the plan. The ranges stay
// after the trip ends, since the rollup is rebuilt from scratch on every
// derive.

import 'dart:convert';

import '../compute/travel_plan.dart';
import 'prefs.dart';

class Trip {
  /// The destination's IANA zone ("Asia/Tokyo") and the place to call it.
  final String zone, place;
  final int homeOffsetMin, destOffsetMin, departSec, arriveSec;
  final Map<String, TravelTicks> ticks;
  final String? adaptedOn;
  final String protectFrom, protectTo;
  const Trip({
    required this.zone,
    required this.place,
    required this.homeOffsetMin,
    required this.destOffsetMin,
    required this.departSec,
    required this.arriveSec,
    this.ticks = const {},
    this.adaptedOn,
    required this.protectFrom,
    required this.protectTo,
  });

  Trip copyWith({
    Map<String, TravelTicks>? ticks,
    String? adaptedOn,
    String? protectFrom,
    String? protectTo,
  }) =>
      Trip(
        zone: zone,
        place: place,
        homeOffsetMin: homeOffsetMin,
        destOffsetMin: destOffsetMin,
        departSec: departSec,
        arriveSec: arriveSec,
        ticks: ticks ?? this.ticks,
        adaptedOn: adaptedOn ?? this.adaptedOn,
        protectFrom: protectFrom ?? this.protectFrom,
        protectTo: protectTo ?? this.protectTo,
      );

  Map<String, dynamic> toJson() => {
        'zone': zone,
        'place': place,
        'home_offset': homeOffsetMin,
        'dest_offset': destOffsetMin,
        'depart': departSec,
        'arrive': arriveSec,
        'ticks': {
          for (final e in ticks.entries)
            e.key: [e.value.sought, e.value.avoided],
        },
        'adapted_on': adaptedOn,
        'protect_from': protectFrom,
        'protect_to': protectTo,
      };

  static Trip? fromJson(Object? j) {
    if (j is! Map) return null;
    final ticks = <String, TravelTicks>{};
    final t = j['ticks'];
    if (t is Map) {
      for (final e in t.entries) {
        final v = e.value;
        if (e.key is String && v is List && v.length == 2) {
          ticks[e.key as String] =
              TravelTicks(sought: v[0] == true, avoided: v[1] == true);
        }
      }
    }
    final ints = [
      for (final k in ['home_offset', 'dest_offset', 'depart', 'arrive'])
        j[k] is num ? (j[k] as num).toInt() : null,
    ];
    if (ints.contains(null) ||
        j['zone'] is! String ||
        j['protect_from'] is! String ||
        j['protect_to'] is! String) {
      return null;
    }
    return Trip(
      zone: j['zone'] as String,
      place: j['place'] is String ? j['place'] as String : j['zone'] as String,
      homeOffsetMin: ints[0]!,
      destOffsetMin: ints[1]!,
      departSec: ints[2]!,
      arriveSec: ints[3]!,
      ticks: ticks,
      adaptedOn: j['adapted_on'] is String ? j['adapted_on'] as String : null,
      protectFrom: j['protect_from'] as String,
      protectTo: j['protect_to'] as String,
    );
  }
}

/// A trip that ended.
class TripReport {
  final String place, from, to;
  final String? adaptedOn;

  /// Days from landing to adapted; null if it never was.
  final int? daysToAdapt;

  /// The mean of the scored days' adherence; null with none scored.
  final int? adherence;
  final int shiftMin;
  final bool earlier;
  const TripReport({
    required this.place,
    required this.from,
    required this.to,
    required this.adaptedOn,
    required this.daysToAdapt,
    required this.adherence,
    required this.shiftMin,
    required this.earlier,
  });

  Map<String, dynamic> toJson() => {
        'place': place,
        'from': from,
        'to': to,
        'adapted_on': adaptedOn,
        'days_to_adapt': daysToAdapt,
        'adherence': adherence,
        'shift': shiftMin,
        'earlier': earlier,
      };

  static TripReport? fromJson(Object? j) {
    if (j is! Map || j['from'] is! String || j['to'] is! String) return null;
    return TripReport(
      place: j['place'] is String ? j['place'] as String : '',
      from: j['from'] as String,
      to: j['to'] as String,
      adaptedOn: j['adapted_on'] is String ? j['adapted_on'] as String : null,
      daysToAdapt: (j['days_to_adapt'] as num?)?.toInt(),
      adherence: (j['adherence'] as num?)?.toInt(),
      shiftMin: (j['shift'] as num?)?.toInt() ?? 0,
      earlier: j['earlier'] == true,
    );
  }
}

class TravelStore {
  TravelStore._();

  static const tripKey = 'travel.trip';
  static const reportsKey = 'travel.reports';

  static Trip? trip() {
    try {
      return Trip.fromJson(jsonDecode(Prefs.getString(tripKey, '')));
    } catch (_) {
      return null;
    }
  }

  static void save(Trip t) => Prefs.setString(tripKey, jsonEncode(t.toJson()));

  /// Drops the trip without a report (it was entered by mistake).
  static void cancel() => Prefs.setString(tripKey, '');

  static List<TripReport> reports() {
    try {
      final j = jsonDecode(Prefs.getString(reportsKey, '[]'));
      return [
        if (j is List)
          for (final r in j) ?TripReport.fromJson(r),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Ends the trip, keeping [report] and its protected days.
  static void finish(TripReport report) {
    final all = [...reports(), report];
    Prefs.setString(
        reportsKey, jsonEncode([for (final r in all) r.toJson()]));
    cancel();
  }

  /// The days whose nights Sleep Consistency leaves out: the trip under way
  /// and every one that ended. `yyyy-MM-dd`, inclusive.
  static List<(String, String)> protectedRanges() => [
        if (trip() case final t?) (t.protectFrom, t.protectTo),
        for (final r in reports()) (r.from, r.to),
      ];

  static bool protects(String date, List<(String, String)> ranges) {
    for (final (from, to) in ranges) {
      if (date.compareTo(from) >= 0 && date.compareTo(to) <= 0) return true;
    }
    return false;
  }
}
