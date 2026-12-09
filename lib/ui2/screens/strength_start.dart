// BEFORE THE SESSION: a routine's WORKOUT DETAILS page and its exercise list,
// the DEVICE LOCATION question (which wrist the band is on), the three-two-one
// countdown, and the one call that runs them in order and then opens the live
// session.

import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/strength_store.dart';
import '../../state/prefs.dart';
import '../activity/catalogue.dart';
import '../ui2.dart';
import 'strength_detail.dart';
import 'strength_flow_parts.dart';
import 'strength_trainer.dart' show startStrengthSession;
import 'strength_workout.dart';

/// Which wrist the band is on, kept for the next session.
const kWristPref = 'strength.wrist';

/// A routine from the library: what its details page shows.
typedef StrengthRoutine = ({
  String name,
  String by,
  String description,
  int? minutes,
  List<PlannedExercise> exercises,
});

/// The picture behind a routine's details page. One lookup, so real pictures
/// can be added later by name; until then the page is a dark gradient.
ImageProvider? routineHero(String name) => null;

/// Details → exercise list → the editor, with START WORKOUT at its foot.
Future<void> openRoutineDetails(BuildContext c, StrengthRoutine r) =>
    Navigator.of(c).push(MaterialPageRoute<void>(
        builder: (_) => WorkoutDetailsScreen(routine: r)));

/// Wrist, countdown, then the live session. False when it could not start.
Future<bool> startStrengthWorkout(BuildContext c,
    {List<PlannedExercise> plan = const [],
    String? name,
    String? workoutId}) async {
  final nav = Navigator.of(c);
  final wrist = await nav.push<String>(MaterialPageRoute(
      builder: (_) =>
          DeviceLocationScreen(initial: Prefs.getString(kWristPref, 'left'))));
  if (wrist == null || !c.mounted) return true;
  Prefs.setString(kWristPref, wrist);
  await nav.push<void>(PageRouteBuilder(
      opaque: true,
      pageBuilder: (_, _, _) => const CountdownScreen(),
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero));
  if (!c.mounted) return true;
  return startStrengthSession(c, plan: plan, name: name, workoutId: workoutId);
}

// ══════════════════ WORKOUT DETAILS ══════════════════

class WorkoutDetailsScreen extends StatelessWidget {
  final StrengthRoutine routine;
  const WorkoutDetailsScreen({super.key, required this.routine});

  int get _sets => routine.exercises.fold(0, (a, e) => a + e.sets.length);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final r = routine;
    final defs = [for (final e in r.exercises) exerciseByKey(e.key)];
    final equipment = {
      for (final d in defs)
        if (d != null)
          if (d.bodyweight || d.equipment.isEmpty) 'Bodyweight' else ...d.equipment,
    }.toList();
    final groups = {
      for (final d in defs)
        if (d != null && d.category.isNotEmpty) d.category,
    }.toList();
    final mins = r.minutes ?? (_sets * 2 + 5);
    final img = routineHero(r.name);
    Widget fig(String v, String? unit, String label) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(v,
                    style: F.head.copyWith(
                        color: p.ink, fontWeight: FontWeight.w600)),
                if (unit != null) ...[
                  const SizedBox(width: S.x1),
                  Text(unit, style: F.stBody.copyWith(color: p.ink2)),
                ],
              ]),
          const SizedBox(height: S.x1),
          Text(label,
              style: F.stTag.copyWith(color: p.ink3, letterSpacing: 1.1)),
        ]);
    return Scaffold(
      body: Stack(children: [
        // The hero: the routine's picture, or a dark gradient, fading into
        // the page.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 520,
          child: Stack(fit: StackFit.expand, children: [
            if (img != null) Image(image: img, fit: BoxFit.cover),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    p.bg.withValues(alpha: img == null ? 0 : .35),
                    p.bg.withValues(alpha: img == null ? 0 : .55),
                    p.bg,
                  ],
                  stops: const [0, .5, 1],
                ),
              ),
            ),
          ]),
        ),
        Column(children: [
          const SwBar('Workout details', lead: SwLead.close),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x6),
              children: [
                const SizedBox(height: 94),
                Text(r.name,
                    style: F.stIntroHead.copyWith(color: p.ink, height: 1.43)),
                const SizedBox(height: S.x2),
                Text('By ${r.by}',
                    style: F.stRow.copyWith(color: p.ink2)),
                const SizedBox(height: S.x5),
                Row(children: [
                  fig('$mins', 'min', 'EST DURATION'),
                  const SizedBox(width: S.x16 - S.x2),
                  fig('${r.exercises.length}', null, 'EXERCISES'),
                  const SizedBox(width: S.x16 - S.x4),
                  fig('$_sets', null, 'TOTAL SETS'),
                ]),
                const SizedBox(height: S.x6 + S.x1),
                Text(r.description,
                    style: F.stBody.copyWith(
                        color: p.ink,
                        height: 1.41,
                        fontWeight: FontWeight.w500)),
                const SizedBox(height: S.x5),
                Divider(color: p.ink.withValues(alpha: .1), height: 1),
                const SizedBox(height: S.x5),
                Text('EQUIPMENT',
                    style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.3)),
                const SizedBox(height: S.x2),
                Text(equipment.join(', '),
                    style: F.stNote.copyWith(color: p.ink3)),
                const SizedBox(height: S.x5),
                Text('MUSCLE GROUPS',
                    style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.3)),
                const SizedBox(height: S.x2),
                Text(groups.join(', '),
                    style: F.stNote.copyWith(color: p.ink3)),
              ],
            ),
          ),
          SwFoot(
            child: SwButton('Next',
                onTap: () => Navigator.of(c).push(MaterialPageRoute<void>(
                    builder: (_) => RoutineExercisesScreen(routine: r)))),
          ),
        ]),
      ]),
    );
  }
}

/// The routine's lifts as a plain list: tile, name, info. NEXT opens the
/// editor.
class RoutineExercisesScreen extends StatelessWidget {
  final StrengthRoutine routine;
  const RoutineExercisesScreen({super.key, required this.routine});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      body: Column(children: [
        const SwBar('Workout details', lead: SwLead.close),
        const SizedBox(height: S.x6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Row(children: [
            Text('EXERCISES',
                style: F.stCaps.copyWith(color: p.ink3, letterSpacing: 1.3)),
            const SizedBox(width: S.x3),
            Expanded(child: Divider(color: p.ink.withValues(alpha: .12), height: 1)),
          ]),
        ),
        const SizedBox(height: S.x3),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x4),
            children: [
              for (final e in routine.exercises)
                Padding(
                  padding: const EdgeInsets.only(bottom: S.x3),
                  child: SwRow(
                    def: exerciseByKey(e.key),
                    label: exerciseByKey(e.key)?.label ?? e.key,
                    onInfo: () => openExerciseDetail(c, e.key),
                  ),
                ),
            ],
          ),
        ),
        SwFoot(
          child: SwButton('Next', onTap: () {
            Navigator.of(c).push(MaterialPageRoute<void>(
                builder: (_) => StrengthWorkoutScreen(
                    workout: StrengthWorkout.fresh(
                        routine.name, routine.exercises))));
          }),
        ),
      ]),
    );
  }
}

// ══════════════════ DEVICE LOCATION ══════════════════

class DeviceLocationScreen extends StatefulWidget {
  final String initial;
  const DeviceLocationScreen({super.key, this.initial = 'left'});

  @override
  State<DeviceLocationScreen> createState() => _DeviceLocationScreenState();
}

class _DeviceLocationScreenState extends State<DeviceLocationScreen> {
  late String _wrist = widget.initial;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget seg(String id, String label) => Expanded(
          child: Pressable(
            onTap: () => setState(() => _wrist = id),
            semanticLabel: label,
            child: Container(
              height: S.x12,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _wrist == id ? p.ink : p.ink.withValues(alpha: .1),
                borderRadius: R.rSm,
              ),
              child: Text(label.toUpperCase(),
                  style: F.stName.copyWith(
                      color: _wrist == id ? p.bg : p.ink, letterSpacing: 1.4)),
            ),
          ),
        );
    return Scaffold(
      body: Column(children: [
        const SwBar('Device location'),
        Padding(
          padding: const EdgeInsets.fromLTRB(S.x6, S.x2 + 1, S.x6, S.x5),
          child: Text(
              'Select which wrist your device is on and ensure the sensor is '
              'on the outside of your wrist. This information is essential '
              'for accurately calculating your muscular load.',
              style: F.stNote.copyWith(color: p.ink3)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x6),
          child: Row(children: [
            seg('left', 'Left wrist'),
            const SizedBox(width: S.x2),
            seg('right', 'Right wrist'),
          ]),
        ),
        const Spacer(),
        SwFoot(
            child: SwButton('Continue',
                onTap: () => Navigator.of(c).pop(_wrist))),
      ]),
    );
  }
}

// ══════════════════ COUNTDOWN ══════════════════

/// 3, 2, 1 on a blue ground, then it closes itself.
class CountdownScreen extends StatefulWidget {
  /// Test seam: freeze on this number instead of counting.
  final int? hold;
  const CountdownScreen({super.key, this.hold});

  @override
  State<CountdownScreen> createState() => _CountdownScreenState();
}

class _CountdownScreenState extends State<CountdownScreen> {
  late int _n = widget.hold ?? 3;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (widget.hold != null) return;
    _t = Timer.periodic(Motion.tick, (t) {
      if (!mounted) return;
      if (_n <= 1) {
        t.cancel();
        Navigator.of(context).pop();
      } else {
        setState(() => _n--);
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [C.countTop, C.countMid, C.countFoot],
            stops: [0, .45, 1],
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Align(
            alignment: const Alignment(0, .04),
            child: Transform.scale(
              scale: 1.15,
              child: Text('$_n', style: F.n80.copyWith(color: C.white)),
            ),
          ),
        ),
      );
}
