// custom_exercises.dart — lifts the person added to the library themselves.
//
// A name, a line about it, the library lift it is linked to (so muscular load
// has a movement to borrow from), and an equipment and muscle-group tag. Kept
// in Prefs as a small JSON list under `cx:` keys and merged into
// [exerciseByKey], so every screen that resolves a lift knows it.

import 'dart:convert';

import '../../state/prefs.dart';
import 'catalogue.dart';

const String kCustomExercisesPref = 'strength.custom_exercises';

/// One stored custom lift.
typedef CustomExerciseSpec = ({
  String name,
  String description,
  String? linked,
  String equipment,
  String muscle,
});

List<CustomExerciseSpec>? _cache;
Map<String, ExerciseDef>? _defs;

String customExerciseKey(String name) =>
    'cx:${name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_')}';

/// The stored lifts, oldest first.
List<CustomExerciseSpec> customExerciseSpecs() {
  if (_cache != null) return _cache!;
  final out = <CustomExerciseSpec>[];
  try {
    final raw = jsonDecode(Prefs.getString(kCustomExercisesPref, '[]'));
    if (raw is List) {
      for (final e in raw) {
        if (e is! Map) continue;
        final name = (e['name'] as String?)?.trim() ?? '';
        if (name.isEmpty) continue;
        out.add((
          name: name,
          description: (e['description'] as String?) ?? '',
          linked: e['linked'] as String?,
          equipment: (e['equipment'] as String?) ?? '',
          muscle: (e['muscle'] as String?) ?? '',
        ));
      }
    }
  } catch (_) {}
  return _cache = out;
}

/// The stored lifts as library entries. A linked lift lends its photo and its
/// muscles; the person's own tags win when they set them.
Map<String, ExerciseDef> customExerciseDefs() => _defs ??= {
      for (final s in customExerciseSpecs())
        customExerciseKey(s.name): _def(s),
    };

ExerciseDef _def(CustomExerciseSpec s) {
  final from = s.linked == null ? null : exerciseByKey(s.linked!);
  return ExerciseDef(
    customExerciseKey(s.name),
    s.name,
    s.muscle.isNotEmpty ? [s.muscle] : (from?.primaryMuscles ?? const []),
    secondaryMuscles: from?.secondaryMuscles ?? const [],
    category: from?.category ?? '',
    equipment: s.equipment.isNotEmpty ? [s.equipment] : (from?.equipment ?? const []),
    bodyweight: s.equipment.toLowerCase() == 'bodyweight' ||
        (s.equipment.isEmpty && (from?.bodyweight ?? false)),
    imageId: from?.imageId,
    imageFrames: from?.imageFrames ?? 0,
  );
}

/// Saves a new custom lift (or replaces one of the same name) and returns its
/// key.
Future<String> saveCustomExercise(CustomExerciseSpec s) async {
  final all = [
    for (final e in customExerciseSpecs())
      if (customExerciseKey(e.name) != customExerciseKey(s.name)) e,
    s,
  ];
  Prefs.setString(kCustomExercisesPref, jsonEncode([
    for (final e in all)
      {
        'name': e.name,
        'description': e.description,
        'linked': e.linked,
        'equipment': e.equipment,
        'muscle': e.muscle,
      },
  ]));
  _cache = all;
  _defs = null;
  return customExerciseKey(s.name);
}

/// Forgets what was read, so the next lookup reads Prefs again (tests).
void resetCustomExercises() {
  _cache = null;
  _defs = null;
}
