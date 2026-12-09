// THE LIBRARY TAB: ready-made routines in a two-column grid. Each card is a
// picture with a level tag in its corner, the routine's name in tracked caps
// and its length underneath. A card opens the routine in the workout editor,
// where it can be changed and started; nothing here is logged until it is.
//
// The routines are built from the exercises in the catalogue, with plain sets
// and reps and no load: the load is the lifter's to enter.

import 'package:flutter/material.dart';

import '../../data/strength_store.dart';
import '../ui2.dart';
import 'strength_art.dart';
import 'strength_start.dart' show openRoutineDetails;

typedef LibraryRoutine = ({
  String id,
  String name,
  String level,
  String description,
  int minutes,
  IconData icon,
  List<PlannedExercise> exercises,
});

PlannedExercise _ex(String key, int sets, int reps) =>
    PlannedExercise(key, [for (var i = 0; i < sets; i++) PlannedSet(reps)]);

/// The routines on offer. Every key is in the exercise catalogue.
final List<LibraryRoutine> strengthLibrary = [
  (
    id: 'upper_push',
    name: 'Upper Body Push',
    level: 'ADVANCED',
    description: 'Heavy pressing for the chest, shoulders and triceps, finished with push-ups.',
    minutes: 60,
    icon: LucideIcons.dumbbell,
    exercises: [
      _ex('bench_press', 4, 8),
      _ex('incline_db_press', 3, 10),
      _ex('overhead_press', 3, 8),
      _ex('cable_fly', 3, 12),
      _ex('triceps_pushdown', 3, 12),
      _ex('push_up', 2, 15),
    ],
  ),
  (
    id: 'leg_day',
    name: 'Leg Day Strength',
    level: 'INTERMEDIATE',
    description: 'Squats, hinges and single-leg work for the whole lower body.',
    minutes: 65,
    icon: LucideIcons.dumbbell,
    exercises: [
      _ex('back_squat', 4, 6),
      _ex('romanian_deadlift', 3, 8),
      _ex('leg_press', 3, 10),
      _ex('walking_lunge', 3, 12),
      _ex('lying_leg_curl', 3, 12),
      _ex('standing_calf_raise', 4, 15),
    ],
  ),
  (
    id: 'full_body',
    name: 'Full Body Circuit',
    level: 'INTERMEDIATE',
    description: 'A move for every region in one short circuit: legs, push, pull, hips and core.',
    minutes: 45,
    icon: LucideIcons.dumbbell,
    exercises: [
      _ex('goblet_squat', 3, 12),
      _ex('push_up', 3, 12),
      _ex('dumbbell_row', 3, 12),
      _ex('dumbbell_shoulder_press', 3, 10),
      _ex('hip_thrust', 3, 12),
      _ex('russian_twist', 3, 20),
    ],
  ),
  (
    id: 'core',
    name: 'Core & Conditioning',
    level: 'ADVANCED',
    description: 'Hanging, rolling and twisting work for the trunk, with a back extension to balance it.',
    minutes: 30,
    icon: LucideIcons.dumbbell,
    exercises: [
      _ex('hanging_leg_raise', 3, 10),
      _ex('ab_roller', 3, 10),
      _ex('cable_crunch', 3, 15),
      _ex('russian_twist', 3, 20),
      _ex('back_extension', 3, 12),
    ],
  ),
  (
    id: 'pull_grip',
    name: 'Pull & Grip',
    level: 'ADVANCED',
    description: 'Vertical and horizontal pulls, then curls, to build the back, arms and grip.',
    minutes: 60,
    icon: LucideIcons.dumbbell,
    exercises: [
      _ex('pull_up', 4, 8),
      _ex('barbell_row', 4, 8),
      _ex('lat_pulldown', 3, 10),
      _ex('seated_cable_row', 3, 12),
      _ex('face_pull', 3, 15),
      _ex('barbell_curl', 3, 10),
      _ex('hammer_curl', 3, 12),
    ],
  ),
  (
    id: 'athletic',
    name: 'Athletic Power',
    level: 'INTERMEDIATE',
    description: 'Fast, heavy lifts for power: squat, press, pull and drive from the hips.',
    minutes: 50,
    icon: LucideIcons.dumbbell,
    exercises: [
      _ex('front_squat', 4, 5),
      _ex('push_press', 4, 5),
      _ex('deadlift', 3, 5),
      _ex('bulgarian_split_squat', 3, 8),
      _ex('hip_thrust', 3, 8),
      _ex('pull_up', 3, 6),
    ],
  ),
];

class StrengthLibraryTab extends StatelessWidget {
  final bool tabMode;
  const StrengthLibraryTab({super.key, this.tabMode = false});

  Future<void> _open(BuildContext c, LibraryRoutine r) => openRoutineDetails(c, (
        name: r.name,
        by: 'Locus',
        description: r.description,
        minutes: r.minutes,
        exercises: r.exercises,
      ));

  @override
  Widget build(BuildContext c) {
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(
          S.gutter, S.x3, S.gutter, tabMode ? S.navClear(c) : S.x16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: S.x4,
        mainAxisSpacing: S.x4,
        childAspectRatio: 168 / 189,
      ),
      itemCount: strengthLibrary.length,
      itemBuilder: (_, i) => _RoutineCard(
          routine: strengthLibrary[i],
          onTap: () => _open(c, strengthLibrary[i])),
    );
  }
}

class _RoutineCard extends StatelessWidget {
  final LibraryRoutine routine;
  final VoidCallback onTap;
  const _RoutineCard({required this.routine, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ground = Color.alphaBlend(p.ink.withValues(alpha: .04), p.bg);
    return Pressable(
      onTap: onTap,
      semanticLabel:
          '${routine.name}, ${routine.level.toLowerCase()}, ${routine.minutes} minutes',
      child: ClipRRect(
        borderRadius: R.rXl,
        child: Container(
          color: ground,
          child: Stack(fit: StackFit.expand, children: [
            // The picture fills the top and melts into the card.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 150,
              child: Stack(fit: StackFit.expand, children: [
                StrengthArt('library_${routine.id}', icon: routine.icon),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, .45, 1],
                      colors: [
                        const Color(0x00000000),
                        const Color(0x00000000),
                        ground,
                      ],
                    ),
                  ),
                ),
              ]),
            ),
            Positioned(
              top: S.x1,
              right: S.x1,
              child: Container(
                height: S.x4 + S.x1,
                padding: const EdgeInsets.symmetric(horizontal: S.x2),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: C.char.withValues(alpha: .5),
                    borderRadius: R.rSm / 2),
                child: Text(routine.level,
                    style: F.stTag.copyWith(color: p.ink)),
              ),
            ),
            Positioned(
              left: S.x3,
              right: S.x3,
              bottom: S.x3 + S.half / 2,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(routine.name.toUpperCase(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: F.stName.copyWith(
                            color: p.ink, height: 17 / 12.5, letterSpacing: .8)),
                    const SizedBox(height: S.x2 - S.half),
                    Text('${routine.minutes} min',
                        style: F.stNote.copyWith(color: p.ink2)),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}
