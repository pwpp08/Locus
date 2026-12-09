// CUSTOM EXERCISE: a lift the library does not have. A name, a line about it,
// the library lift it moves like (so muscular load has a movement to borrow
// from) and its equipment and muscle group. SAVE TO LIBRARY keeps it, and it
// shows in the list from then on.

import 'package:flutter/material.dart';

import '../activity/catalogue.dart';
import '../activity/custom_exercises.dart';
import '../ui2.dart';
import 'strength_flow_parts.dart';
import 'strength_pick.dart';

const _equipment = [
  'Bodyweight',
  'Barbell',
  'Dumbbell',
  'Kettlebell',
  'Machine',
  'Cable machine',
  'Band',
  'Other',
];
const _muscles = ['Arms', 'Back', 'Chest', 'Core', 'Legs', 'Shoulders', 'Full body'];

class CustomExerciseScreen extends StatefulWidget {
  /// Test seams: the form's starting values.
  final String name, description, equipment, muscle;
  final String? linked;
  const CustomExerciseScreen({
    super.key,
    this.name = '',
    this.description = '',
    this.equipment = '',
    this.muscle = '',
    this.linked,
  });

  @override
  State<CustomExerciseScreen> createState() => _CustomExerciseScreenState();
}

class _CustomExerciseScreenState extends State<CustomExerciseScreen> {
  late final _name = TextEditingController(text: widget.name);
  late final _desc = TextEditingController(text: widget.description);
  late String _equipmentV = widget.equipment;
  late String _muscleV = widget.muscle;
  late String? _linked = widget.linked;
  bool _saved = false;

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  bool get _ready =>
      _name.text.trim().isNotEmpty &&
      _linked != null &&
      _equipmentV.isNotEmpty &&
      _muscleV.isNotEmpty;

  Future<void> _link() async {
    final key = await Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (_) => const StrengthPickScreen(link: true, marks: false)));
    if (key != null && mounted) setState(() => _linked = key);
  }

  Future<String?> _choose(String title, List<String> options, String now) =>
      AppSheet.show<String>(context,
          title: title,
          child: Column(children: [
            for (final o in options)
              Builder(
                builder: (sheet) => Pressable(
                  onTap: () => Navigator.of(sheet).pop(o),
                  semanticLabel: o,
                  child: SizedBox(
                    height: S.x12,
                    child: Row(children: [
                      Expanded(
                          child: Text(o,
                              style: F.body.copyWith(color: P.of(sheet).ink))),
                      if (o == now)
                        Icon(LucideIcons.check,
                            size: I.md, color: P.of(sheet).ink),
                    ]),
                  ),
                ),
              ),
          ]));

  Future<void> _save() async {
    if (!_ready) return;
    final key = await saveCustomExercise((
      name: _name.text.trim(),
      description: _desc.text.trim(),
      linked: _linked,
      equipment: _equipmentV,
      muscle: _muscleV,
    ));
    if (!mounted) return;
    setState(() => _saved = true);
    await Future<void>.delayed(Motion.roll);
    if (mounted) Navigator.of(context).pop(key);
  }

  Widget _label(P p, String t, {bool small = false}) => Padding(
        padding: const EdgeInsets.only(bottom: S.x2),
        child: Text(t.toUpperCase(),
            style: small
                ? F.stCaption.copyWith(color: p.ink3)
                : F.stCaps.copyWith(color: p.ink2, letterSpacing: 1.1)),
      );

  Widget _box(P p, Widget child, {double? height}) => Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: S.x4),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: p.bg.withValues(alpha: .7),
          borderRadius: R.rSm,
          border: Border.all(color: p.ink.withValues(alpha: .08)),
        ),
        child: child,
      );

  Widget _drop(P p, String hint, String value, VoidCallback onTap) =>
      Pressable(
        onTap: onTap,
        semanticLabel: hint,
        child: Container(
          height: S.x12 + S.x1,
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          decoration: BoxDecoration(
              color: p.ink.withValues(alpha: .08), borderRadius: R.rMd),
          child: Row(children: [
            Expanded(
                child: Text((value.isEmpty ? hint : value).toUpperCase(),
                    style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.1))),
            Icon(LucideIcons.chevronDown, size: I.md, color: p.ink),
          ]),
        ),
      );

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    if (_saved) return const SwCheckBody('Saved');
    final linked = _linked == null ? null : exerciseByKey(_linked!);
    return Scaffold(
      body: Column(children: [
        const SwBar('Custom exercise'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x6),
            children: [
              _label(p, 'Exercise name'),
              _box(
                p,
                AppField(
                  bare: true,
                  controller: _name,
                  hint: 'Name your custom exercise',
                  semanticLabel: 'Exercise name',
                  textStyle: F.swField,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                ),
                height: S.x10 + S.x1,
              ),
              const SizedBox(height: S.x4 + 1),
              _label(p, 'Description'),
              Container(
                height: 110,
                padding: const EdgeInsets.symmetric(
                    horizontal: S.x4, vertical: S.x3),
                decoration: BoxDecoration(
                  color: p.bg.withValues(alpha: .7),
                  borderRadius: R.rSm,
                  border: Border.all(color: p.ink.withValues(alpha: .08)),
                ),
                child: AppField(
                  bare: true,
                  controller: _desc,
                  hint: 'Write a brief description of your custom exercise here.',
                  semanticLabel: 'Description',
                  textStyle: F.swField,
                  minLines: 3,
                  maxLines: 4,
                  keyboardType: TextInputType.multiline,
                ),
              ),
              const SizedBox(height: S.x8 - 2),
              Row(children: [
                Expanded(
                    child: Text('Track Muscular Load',
                        style: F.swSection.copyWith(color: p.ink))),
                Pressable(
                  onTap: () => AppSheet.show<void>(c,
                      title: 'Muscular load',
                      child: Text(
                          'Muscular load is worked out from the lifts you '
                          'log. A lift of your own has no movement to read '
                          'it from, so it borrows one: link the library '
                          'lift it is closest to.',
                          style: F.body.copyWith(
                              color: P.of(c).ink2, height: 1.45))),
                  semanticLabel: 'About muscular load',
                  child: SizedBox.square(
                      dimension: S.x8,
                      child: Icon(LucideIcons.info, size: I.md, color: p.ink3)),
                ),
              ]),
              const SizedBox(height: S.x2),
              Text(
                  'In order to provide accurate Muscular Load, you can link '
                  'your custom exercise to a similar existing exercise.',
                  style: F.stNote.copyWith(color: p.ink3, height: 1.4)),
              const SizedBox(height: S.x4),
              if (linked == null)
                Pressable(
                  onTap: _link,
                  semanticLabel: 'Link an exercise',
                  child: Container(
                    height: S.x12 + 3,
                    padding: const EdgeInsets.symmetric(horizontal: S.x4),
                    decoration: BoxDecoration(
                        color: p.ink.withValues(alpha: .08),
                        borderRadius: R.rMd),
                    child: Row(children: [
                      Expanded(
                          child: Text('LINK AN EXERCISE',
                              style: F.stCaps
                                  .copyWith(color: p.ink, letterSpacing: 1.1))),
                      Icon(LucideIcons.chevronRight, size: I.md, color: p.ink),
                    ]),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(S.x2),
                  decoration: BoxDecoration(
                      color: p.ink.withValues(alpha: .08),
                      borderRadius: R.rMd),
                  child: Row(children: [
                    SwTile(linked),
                    const SizedBox(width: S.x3),
                    Expanded(
                        child: Text(linked.label,
                            style: F.stRow.copyWith(color: p.ink))),
                    Pressable(
                      onTap: () => setState(() => _linked = null),
                      semanticLabel: 'Remove link',
                      child: SizedBox.square(
                          dimension: S.x10 + S.x2,
                          child: Icon(LucideIcons.x, size: I.md, color: p.ink)),
                    ),
                  ]),
                ),
              const SizedBox(height: S.x8 - 2),
              Text('Exercise Tags', style: F.swSection.copyWith(color: p.ink)),
              const SizedBox(height: S.x4),
              _label(p, 'Equipment', small: true),
              _drop(p, 'Select equipment', _equipmentV, () async {
                final v = await _choose('Equipment', _equipment, _equipmentV);
                if (v != null && mounted) setState(() => _equipmentV = v);
              }),
              const SizedBox(height: S.x4),
              _label(p, 'Muscle group', small: true),
              _drop(p, 'Select muscle group', _muscleV, () async {
                final v = await _choose('Muscle group', _muscles, _muscleV);
                if (v != null && mounted) setState(() => _muscleV = v);
              }),
            ],
          ),
        ),
        SwFoot(child: SwButton('Save to library', onTap: _ready ? _save : null)),
      ]),
    );
  }
}
