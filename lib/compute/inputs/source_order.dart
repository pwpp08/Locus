// Which device each part of the day comes from: three ordered lists the user
// arranges on the Data sources page, one for sleep, one for workouts and one
// for the rest of the day (the user, 2026-12-03: "for sleep the whoop is the
// main one, but for exercises the samsung watch").
//
// A list is a fallback chain, never a blend. The first device in it that
// recorded the stretch (the night, the workout, the day) supplies it whole,
// and the next one supplies it when the first was off: charging, not worn,
// left at home. Values of two devices are never averaged.
//
// This file is the pure half: which devices fit which list, and the order a
// stored list resolves to once devices come and go. The stored lists, the
// chains the derive walks and the setter live in `canonical.dart` beside the
// wearable cursors they keep in step.

import '../../ble/adapters/_registry.dart' show DeviceCategory, categoryOf;
import '../../data/db.dart' show LocalDb;

/// The three parts of the day a list orders.
enum SourceUse { sleep, workout, day }

/// The cursor one list is stored under, as a JSON list of `devices.id`.
String sourceOrderCursor(SourceUse use) => 'source_order:${use.name}';

/// A paired device a list can hold: its `devices.id` (`''` is the primary
/// band) and its adapter.
typedef SourceDevice = ({String id, String adapter});

/// Workout sensors: armed by a workout, so they only ever fit the Workouts
/// list. Kept here (not imported from canonical.dart) so this file stays
/// free of the derive's imports; `canonical.dart`'s `kWorkoutArmedSensors`
/// is the same set.
const Set<String> kSourceWorkoutSensors = {'ble_hrs', 'polar_pmd'};

/// The adapter the lists give the primary band before it has a device row.
const String kNoBandAdapter = '';

bool isPrimarySource(SourceDevice d) => d.id == LocalDb.kPrimaryDeviceId;

bool isWorkoutSensorSource(SourceDevice d) =>
    !isPrimarySource(d) && kSourceWorkoutSensors.contains(d.adapter);

bool isWearableSource(SourceDevice d) =>
    !isPrimarySource(d) &&
    categoryOf(d.adapter) == DeviceCategory.wearable;

/// Whether [d] belongs in [use]'s list: the band and every wearable in all
/// three, a workout sensor (a chest strap) in Workouts only.
bool sourceFits(SourceUse use, SourceDevice d) =>
    isPrimarySource(d) ||
    isWearableSource(d) ||
    (use == SourceUse.workout && isWorkoutSensorSource(d));

/// The default place of [d] in [use]'s list. Sleep and the day: the band,
/// then the wearables. Workouts: a chest strap first (it measures every
/// beat, the wrist does not), then the band, then the wearables.
int _defaultRank(SourceUse use, SourceDevice d) => switch (use) {
      SourceUse.workout => isWorkoutSensorSource(d)
          ? 0
          : isPrimarySource(d)
              ? 1
              : 2,
      _ => isPrimarySource(d) ? 0 : 1,
    };

/// [use]'s order over the paired [devices], given the [stored] one: the
/// stored ids still paired, in their order, then every paired device the
/// stored list does not name at its default place. With nothing stored this
/// is the default order. [devices] arrive most recently seen first, which
/// orders the wearables among themselves.
List<String> sourceOrderOf(
  SourceUse use,
  List<SourceDevice> devices,
  List<String> stored,
) {
  final fit = [
    for (final d in devices)
      if (sourceFits(use, d)) d,
  ];
  final ids = {for (final d in fit) d.id};
  final kept = <String>[
    for (final id in stored)
      if (ids.contains(id)) id,
  ];
  final keptSet = kept.toSet();
  final rest = [
    for (final d in fit)
      if (!keptSet.contains(d.id)) d,
  ];
  // A stable sort: devices of one rank keep their most-recent-first order.
  final ranked = [
    for (final (i, d) in rest.indexed) (i, _defaultRank(use, d), d.id),
  ]..sort((a, b) => a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
  if (kept.isEmpty) return [for (final r in ranked) r.$3];
  // A device paired after the user arranged the list goes where its default
  // rank puts it among the kept ones: a new chest strap still leads
  // Workouts, a new watch still follows the band.
  final out = [...kept];
  for (final (_, rank, id) in ranked) {
    final dev = fit.firstWhere((d) => d.id == id);
    var at = out.length;
    for (var i = 0; i < out.length; i++) {
      final o = fit.firstWhere((d) => d.id == out[i]);
      if (_defaultRank(use, o) > rank) {
        at = i;
        break;
      }
    }
    out.insert(at, dev.id);
  }
  return out;
}

/// The first id in [order] that [recorded] says has data for the stretch,
/// or null when none does: the fallback walk every list is read by.
String? firstRecorded(List<String> order, bool Function(String id) recorded) {
  for (final id in order) {
    if (recorded(id)) return id;
  }
  return null;
}

/// The ids in [order] ahead of the primary band: the devices that outrank
/// it for this part of the day. Every id when the band is not in the list.
Set<String> aheadOfBand(List<String> order) {
  final i = order.indexOf(LocalDb.kPrimaryDeviceId);
  return (i < 0 ? order : order.sublist(0, i)).toSet();
}
