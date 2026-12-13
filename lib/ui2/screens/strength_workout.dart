// A STRENGTH WORKOUT, built or opened: its name, its exercises in order (and
// the supersets they are joined in) and each exercise's planned sets. Tap a
// card to open its sets, drag the handle to reorder, + adds from the library,
// SAVE keeps what was changed and START WORKOUT begins it.
//
// The entry points the hub calls live here too:
//   · buildWorkoutManually(c)      name → pick exercises → this editor
//   · buildWorkoutFromNotes(c)     the AI chat → a proposed workout
//   · generateWorkoutWithAi(c)     the AI chat, then this editor
//   · openStrengthWorkout(c, w)    a saved workout in this editor
//   · startStrengthWorkout(c, …)   wrist → countdown → the live session

import 'package:flutter/material.dart';

import '../../data/strength_store.dart';
import '../activity/catalogue.dart';
import '../activity/live.dart' show SetHistory;
import '../../state/prefs.dart';
import '../ui2.dart';
import 'home_screen.dart' show unitsOf;
import 'strength_ai.dart';
import 'strength_detail.dart';
import 'strength_flow_parts.dart';
import 'strength_name.dart';
import 'strength_pick.dart';
import 'strength_start.dart';
import 'workout_screen.dart' show loadSetHistory;

/// A workout the AI proposed, matched against the library.
typedef BuiltWorkout = ({String name, List<PlannedExercise> exercises});

/// The AI chat: a person's words in, a proposed workout out. Null when it was
/// left, or when the AI key is not set up (the chat says so and offers the
/// setup).
Future<BuiltWorkout?> buildWorkoutFromNotes(BuildContext c) =>
    Navigator.of(c).push<BuiltWorkout>(
        MaterialPageRoute(builder: (_) => const StrengthAiScreen()));

/// The AI chat, then the proposed workout in the editor.
Future<void> generateWorkoutWithAi(BuildContext c) async {
  final r = await buildWorkoutFromNotes(c);
  if (r == null || !c.mounted) return;
  await Navigator.of(c).push(MaterialPageRoute<void>(
      builder: (_) => StrengthWorkoutScreen(
          workout: StrengthWorkout.fresh(r.name, r.exercises), isNew: true)));
}

/// Name it, pick its exercises, then arrange the sets.
Future<void> buildWorkoutManually(BuildContext c) async {
  final name = await Navigator.of(c).push<String>(
      MaterialPageRoute(builder: (_) => const NameWorkoutScreen()));
  if (name == null || !c.mounted) return;
  final picked = await pickStrengthExercises(c);
  if (picked == null || picked.isEmpty || !c.mounted) return;
  await Navigator.of(c).push(MaterialPageRoute<void>(
      builder: (_) => StrengthWorkoutScreen(
          workout: StrengthWorkout.fresh(name, picked), isNew: true)));
}

/// A saved workout, open in the editor.
Future<void> openStrengthWorkout(BuildContext c, StrengthWorkout w) =>
    Navigator.of(c).push(MaterialPageRoute<void>(
        builder: (_) => StrengthWorkoutScreen(workout: w)));

// ══════════════════ THE EDITOR ══════════════════

/// The mutable twin of a [PlannedExercise] while it is being edited.
class _Ex {
  final int id;
  String key;
  final List<_Set> sets;

  /// Every lift this one can be (see [PlannedExercise.options]); [key] among
  /// them, or empty when it has no alternative.
  final List<String> options;
  _Ex(this.id, this.key, this.sets, [List<String>? options])
      : options = options ?? [];
}

/// One lift picked to stand in for [ex] on some days: it joins the options
/// and becomes today's. Null when nothing was picked.
Future<String?> pickAlternative(BuildContext c, String current) =>
    Navigator.of(c).push<String>(MaterialPageRoute(
        builder: (_) => StrengthPickScreen(
            link: true,
            marks: false,
            note: 'Pick a lift to swap in on some days. Swipe the exercise '
                'sideways to choose which one it is today.')));

class _Set {
  final int id;
  int reps;
  double? kg;
  _Set(this.id, this.reps, this.kg);
}

/// One thing in the list: a lift on its own, or a superset of several.
class _Block {
  final int id;
  final bool superset;
  final List<_Ex> items;
  _Block(this.id, this.superset, this.items);
}

class StrengthWorkoutScreen extends StatefulWidget {
  final StrengthWorkout workout;

  /// Not saved yet: it is, on SAVE.
  final bool isNew;

  /// Test seams: which exercises start open, and whether the "tap to expand"
  /// coach mark shows (null: the first time only).
  final bool openAll;
  final bool? mark;
  const StrengthWorkoutScreen({
    super.key,
    required this.workout,
    this.isNew = false,
    this.openAll = false,
    this.mark,
  });

  @override
  State<StrengthWorkoutScreen> createState() => _StrengthWorkoutScreenState();
}

const _markPref = 'strength.expand_mark_seen';

class _StrengthWorkoutScreenState extends State<StrengthWorkoutScreen> {
  late String _name = widget.workout.name;
  late final List<_Block> _blocks;
  int _ids = 0;
  final Set<int> _open = {};
  late bool _dirty = widget.isNew;
  late bool _mark =
      widget.mark ?? (!widget.isNew && !Prefs.getBool(_markPref, false));
  Map<String, SetHistory> _history = const {};
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _blocks = [];
    final ex = widget.workout.exercises;
    for (var i = 0; i < ex.length; i++) {
      final e = _from(ex[i]);
      final g = ex[i].group;
      if (g != null &&
          _blocks.isNotEmpty &&
          _blocks.last.superset &&
          _groupOf[_blocks.last.id] == g) {
        _blocks.last.items.add(e);
      } else {
        final b = _Block(_ids++, g != null, [e]);
        if (g != null) _groupOf[b.id] = g;
        _blocks.add(b);
      }
    }
    // A superset with one lift left is just a lift.
    for (final b in _blocks) {
      if (b.superset && b.items.length < 2) _blocks[_blocks.indexOf(b)] = _Block(b.id, false, b.items);
    }
    if (widget.openAll) {
      for (final b in _blocks) {
        _open.addAll(b.items.map((e) => e.id));
      }
    }
    loadSetHistory().then((h) {
      if (mounted) _history = h;
    }).catchError((Object _) {});
  }

  final Map<int, int> _groupOf = {};

  _Ex _from(PlannedExercise e) => _Ex(_ids++, e.key,
      [for (final s in e.sets) _Set(_ids++, s.reps, s.kg)], [...e.options]);

  List<PlannedExercise> get _plan {
    final out = <PlannedExercise>[];
    var g = 0;
    for (final b in _blocks) {
      final gid = b.superset ? ++g : null;
      for (final e in b.items) {
        out.add(PlannedExercise(
            e.key, [for (final s in e.sets) PlannedSet(s.reps, s.kg)],
            group: gid, options: e.options.length > 1 ? [...e.options] : const []));
      }
    }
    return out;
  }

  int get _count => _blocks.fold(0, (a, b) => a + b.items.length);

  void _changed() => setState(() => _dirty = true);

  Future<void> _save() async {
    if (_count == 0) return;
    try {
      await StrengthStore.saveWorkout(
          widget.workout.copyWith(name: _name, exercises: _plan));
    } catch (_) {/* the SAVE can be tapped again */}
    if (!mounted) return;
    setState(() => _done = true);
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: _name);
    final v = await AppSheet.show<String>(context,
        title: 'Name',
        child: Builder(
            builder: (sheet) => Column(children: [
                  AppField(
                      controller: c,
                      autofocus: true,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (t) => Navigator.of(sheet).pop(t)),
                  const SizedBox(height: S.x4),
                  BigButton('Save', onTap: () => Navigator.of(sheet).pop(c.text)),
                ])));
    c.dispose();
    final t = v?.trim();
    if (t == null || t.isEmpty || !mounted) return;
    setState(() {
      _name = t;
      _dirty = true;
    });
  }

  Future<void> _add() async {
    final picked = await pickStrengthExercises(context,
        firstId: _blocks.where((b) => b.superset).length + 1, marks: false);
    if (picked == null || !mounted) return;
    setState(() {
      final fresh = <int, _Block>{};
      for (final pe in picked) {
        final prev = _history[pe.key]?.previous;
        final e = _from(pe);
        if (prev != null && e.sets.length == 1) {
          e.sets.first
            ..reps = prev.reps
            ..kg = exerciseByKey(pe.key)?.bodyweight == true ? null : prev.loadKg;
        }
        _open.add(e.id);
        final g = pe.group;
        if (g == null) {
          _blocks.add(_Block(_ids++, false, [e]));
        } else {
          (fresh[g] ??= _Block(_ids++, true, [])).items.add(e);
        }
      }
      for (final b in fresh.values) {
        if (b.items.length < 2) {
          _blocks.add(_Block(b.id, false, b.items));
        } else {
          _blocks.add(b);
        }
      }
      _dirty = true;
    });
  }

  Future<void> _start() async {
    final ok = await startStrengthWorkout(context,
        plan: _plan,
        name: _name,
        // Only a saved workout can take the session's changes back.
        workoutId: widget.isNew && !_done ? null : widget.workout.id);
    if (!ok && mounted) {
      AppSheet.show<void>(context,
          title: 'Could not start',
          child: Text(
              'A session is already running, or this one would not start.',
              style: F.body.copyWith(color: P.of(context).ink2, height: 1.45)));
    }
  }

  Future<void> _back() async {
    if (!_dirty || _count == 0) {
      Navigator.of(context).pop();
      return;
    }
    final leave = await AppDialog.show(context,
        title: 'Leave without saving?',
        body: 'The changes to this workout are lost.',
        destructive: 'Leave',
        secondary: 'Cancel');
    if (leave == DialogChoice.destructive && mounted) {
      Navigator.of(context).pop();
    }
  }

  void _removeEx(_Block b, _Ex e) {
    if (e.options.length > 1) {
      setState(() {
        final i = e.options.indexOf(e.key);
        e.options.remove(e.key);
        e.key = e.options[i.clamp(0, e.options.length - 1)];
        if (e.options.length < 2) e.options.clear();
        _dirty = true;
      });
      return;
    }
    setState(() {
      b.items.remove(e);
      _open.remove(e.id);
      if (b.items.isEmpty) {
        _blocks.remove(b);
      } else if (b.superset && b.items.length < 2) {
        _blocks[_blocks.indexOf(b)] = _Block(b.id, false, b.items);
      }
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    if (_done) {
      return SwCheckPage(
          label: 'Complete', onDone: () => Navigator.of(c).pop());
    }
    return PopScope(
      canPop: !_dirty || _count == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: Stack(children: [
          Column(children: [
            Stack(children: [
              SwBar(_name, onLead: _back,
                  trailing: SwBarButton(LucideIcons.plus, 'Add exercise', onTap: _add)),
              Positioned.fill(
                left: S.x16 + S.x4,
                right: S.x16 + S.x4,
                child: Pressable(
                    onTap: _rename,
                    semanticLabel: 'Workout name, $_name. Rename',
                    child: const SizedBox.expand()),
              ),
            ]),
            const SizedBox(height: S.x3),
            Expanded(
              child: _blocks.isEmpty
                  ? Center(
                      child: Text('Tap + to add exercises.',
                          style: F.stBody.copyWith(color: p.ink3)))
                  : ReorderableListView(
                      padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x4),
                      buildDefaultDragHandles: false,
                      proxyDecorator: (child, _, _) => Material(
                          type: MaterialType.transparency, child: child),
                      onReorder: (a, b) {
                        setState(() {
                          if (b > a) b--;
                          _blocks.insert(b, _blocks.removeAt(a));
                          _dirty = true;
                        });
                      },
                      children: [
                        for (var i = 0; i < _blocks.length; i++)
                          Padding(
                            key: ValueKey('b${_blocks[i].id}'),
                            padding: const EdgeInsets.only(
                                bottom: S.x2 + S.half),
                            child: _blocks[i].superset
                                ? _SupersetBlock(
                                    index: i,
                                    block: _blocks[i],
                                    open: _open,
                                    onChanged: _changed,
                                    onToggle: (e) => setState(() =>
                                        _open.contains(e.id)
                                            ? _open.remove(e.id)
                                            : _open.add(e.id)),
                                    onRemove: _removeEx,
                                    nextId: () => _ids++,
                                  )
                                : _ExerciseCard(
                                    handleIndex: i,
                                    ex: _blocks[i].items.first,
                                    open: _open.contains(_blocks[i].items.first.id),
                                    onToggle: () => setState(() {
                                      final id = _blocks[i].items.first.id;
                                      _open.contains(id)
                                          ? _open.remove(id)
                                          : _open.add(id);
                                    }),
                                    onChanged: _changed,
                                    onRemove: () =>
                                        _removeEx(_blocks[i], _blocks[i].items.first),
                                    nextId: () => _ids++,
                                  ),
                          ),
                      ],
                    ),
            ),
            SwFoot(
              child: SwButton(_dirty ? 'Save' : 'Start workout',
                  onTap: _count == 0 ? null : (_dirty ? _save : _start)),
            ),
          ]),
          if (_mark)
            SwCoachMark(
              title: 'Tap to Expand & Collapse',
              body: 'Tap on an exercise tile once to expand it, then tap on '
                  'it again to collapse.',
              at: .733,
              onDone: () {
                Prefs.setBool(_markPref, true);
                setState(() => _mark = false);
              },
            ),
        ]),
      ),
    );
  }
}

/// A superset: a dashed frame, its label and handle, and the cards inside.
class _SupersetBlock extends StatelessWidget {
  final int index;
  final _Block block;
  final Set<int> open;
  final VoidCallback onChanged;
  final void Function(_Ex) onToggle;
  final void Function(_Block, _Ex) onRemove;
  final int Function() nextId;
  const _SupersetBlock({
    required this.index,
    required this.block,
    required this.open,
    required this.onChanged,
    required this.onToggle,
    required this.onRemove,
    required this.nextId,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return SwDashed(
      radius: R.lg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(S.x3, 0, S.x3, S.x3),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.only(top: S.x2),
            child: SizedBox(
            height: 41 - S.x2,
            child: Row(children: [
              const SizedBox(width: S.x2),
              Icon(LucideIcons.repeat, size: I.lg, color: p.ink3),
              const SizedBox(width: S.x2 + S.x1),
              Expanded(
                child: Text('SUPERSET',
                    style: F.stCaps.copyWith(color: p.ink3, letterSpacing: 1.4)),
              ),
              ReorderableDragStartListener(
                index: index,
                child: const ColoredBox(
                  color: Colors.transparent,
                  child: SizedBox(
                      width: S.x8, height: S.x8, child: Center(child: SwHandle())),
                ),
              ),
              const SizedBox(width: S.half),
            ]),
          )),
          for (final e in block.items)
            Padding(
              key: ValueKey('e${e.id}'),
              padding: const EdgeInsets.only(bottom: S.x1 * 2 - 1),
              child: _ExerciseCard(
                ex: e,
                open: open.contains(e.id),
                onToggle: () => onToggle(e),
                onChanged: onChanged,
                onRemove: () => onRemove(block, e),
                nextId: nextId,
              ),
            ),
        ]),
      ),
    );
  }
}

/// One exercise's card: photo, name, set count, handle — and when open, the
/// table of its sets.
class _ExerciseCard extends StatelessWidget {
  final int? handleIndex;
  final _Ex ex;
  final bool open;
  final VoidCallback onToggle, onChanged, onRemove;
  final int Function() nextId;
  const _ExerciseCard({
    this.handleIndex,
    required this.ex,
    required this.open,
    required this.onToggle,
    required this.onChanged,
    required this.onRemove,
    required this.nextId,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final u = unitsOf(c);
    final def = exerciseByKey(ex.key);
    final n = ex.sets.length;
    final bw = def?.bodyweight ?? false;
    final unit = (u?.weightUnit ?? 'kg').toUpperCase();
    final label = def?.label ?? ex.key;
    final both = label.toLowerCase().contains('alternating') ||
        label.toLowerCase().contains('single');
    final dumb = def?.equipment.any((e) => e.toLowerCase().contains('dumbbell')) ?? false;
    final hint = [
      if (bw) 'Exclude your bodyweight when inputting weight.',
      if (both) 'Enter the total reps done on both sides.'
      else if (dumb && !bw) 'If lifting two dumbbells, enter the combined weight of both.',
    ].join('\n');
    String w(double? kg) => kg == null
        ? ''
        : (u?.weightField(kg) ??
            (kg == kg.roundToDouble() ? '${kg.round()}' : '$kg'));
    Widget head(String k) {
      final def = exerciseByKey(k);
      final label = def?.label ?? k;
      return Pressable(
          onTap: onToggle,
          semanticLabel: '$label, $n sets',
          child: Container(
            height: 63,
            padding: const EdgeInsets.all(S.x2),
            color: p.ink.withValues(alpha: open ? .1 : .08),
            child: Row(children: [
              SwTile(def),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: F.stRow.copyWith(color: p.ink, height: 1.35)),
                      Text('$n ${n == 1 ? 'Set' : 'Sets'}',
                          style: F.trendNote.copyWith(color: p.ink3, height: 1.2)),
                    ]),
              ),
              if (handleIndex != null)
                ReorderableDragStartListener(
                  index: handleIndex!,
                  // Opaque: a finger between the two 2 px bars would miss.
                  child: const ColoredBox(
                    color: Colors.transparent,
                    child: SizedBox(
                        width: S.x12,
                        height: S.x12,
                        child: Center(child: SwHandle())),
                  ),
                )
              else
                const SizedBox(
                    width: S.x12, height: S.x12, child: Center(child: SwHandle())),
              const SizedBox(width: S.x1 + 1),
            ]),
          ),
        );
    }

    return ClipRRect(
      borderRadius: R.rLg,
      child: Column(children: [
        SwAltSwipe(
          options: ex.options,
          current: ex.key,
          height: 63,
          build: head,
          onPick: (k) {
            ex.key = k;
            onChanged();
          },
        ),
        if (open)
          Container(
            color: p.ink.withValues(alpha: .05),
            padding: EdgeInsets.fromLTRB(S.x4, hint.isEmpty ? S.x3 : S.x5, S.x2, S.x2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (hint.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(left: S.x2),
                  child: Text(hint,
                      style: F.stNote.copyWith(color: p.ink3, height: 1.5)),
                ),
                const SizedBox(height: S.x4),
              ],
              Row(children: [
                const SizedBox(width: S.x8 + S.x1),
                SizedBox(
                  width: 94 + S.x3,
                  child: Text('REPS',
                      style: F.stTag.copyWith(color: p.ink2, letterSpacing: 1.1)),
                ),
                SizedBox(
                  width: 133,
                  child: Text('${bw ? '+ ' : ''}WEIGHT ($unit)',
                      style: F.stTag.copyWith(color: p.ink2, letterSpacing: 1.1)),
                ),
              ]),
              const SizedBox(height: S.x1),
              for (var i = 0; i < ex.sets.length; i++)
                Padding(
                  key: ValueKey(ex.sets[i].id),
                  padding: const EdgeInsets.only(bottom: S.x2 + 1),
                  child: Row(children: [
                    SizedBox(
                      width: S.x8 + S.x1,
                      child: Text('${i + 1}',
                          style: F.n17.copyWith(color: p.ink3)),
                    ),
                    SizedBox(
                      width: 94,
                      child: SwInput(
                        height: 37,
                        text: ex.sets[i].reps == 0 ? '' : '${ex.sets[i].reps}',
                        semantic: 'Set ${i + 1} reps',
                        onChanged: (t) {
                          final v = int.tryParse(t.trim()) ?? 0;
                          if (v >= 0 && v <= 1000) {
                            ex.sets[i].reps = v;
                            onChanged();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: S.x3),
                    Expanded(
                      child: SwInput(
                        height: 37,
                        text: w(ex.sets[i].kg) == '0' ? '' : w(ex.sets[i].kg),
                        semantic: 'Set ${i + 1} weight',
                        keyboard: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (t) {
                          final s = t.trim().replaceAll(',', '.');
                          if (s.isEmpty) {
                            ex.sets[i].kg = null;
                          } else {
                            final v = u?.weightToKg(s) ?? double.tryParse(s);
                            if (v == null || v < 0 || v > 2000) return;
                            ex.sets[i].kg = v;
                          }
                          onChanged();
                        },
                      ),
                    ),
                    Pressable(
                      onTap: () {
                        ex.sets.remove(ex.sets[i]);
                        onChanged();
                      },
                      semanticLabel: 'Remove set ${i + 1}',
                      child: SizedBox(
                          width: S.x10,
                          height: S.x10,
                          child: Icon(LucideIcons.x, size: I.md, color: p.ink)),
                    ),
                  ]),
                ),
              Row(children: [
                Pressable(
                  onTap: () {
                    final last = ex.sets.isEmpty ? null : ex.sets.last;
                    ex.sets.add(_Set(nextId(), last?.reps ?? 0, last?.kg));
                    onChanged();
                  },
                  semanticLabel: 'Add set',
                  child: SizedBox(
                    height: S.x10,
                    child: Row(children: [
                      const SizedBox(width: S.x2 + S.x1),
                      Text('ADD SET',
                          style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.3)),
                      const SizedBox(width: S.x2 + S.x1),
                      Icon(LucideIcons.plus, size: I.md, color: p.ink),
                    ]),
                  ),
                ),
                Pressable(
                  onTap: () async {
                    final k = await pickAlternative(c, ex.key);
                    if (k == null || k == ex.key) return;
                    if (ex.options.isEmpty) ex.options.add(ex.key);
                    if (!ex.options.contains(k)) ex.options.add(k);
                    ex.key = k;
                    onChanged();
                  },
                  semanticLabel: 'Add alternative',
                  child: SizedBox(
                    height: S.x10,
                    child: Row(children: [
                      const SizedBox(width: S.x3),
                      Text('ALTERNATIVE',
                          style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.3)),
                      const SizedBox(width: S.x2 + S.x1),
                      Icon(LucideIcons.repeat, size: I.md, color: p.ink),
                    ]),
                  ),
                ),
                const Spacer(),
                Pressable(
                  onTap: onRemove,
                  semanticLabel: ex.options.length > 1
                      ? 'Remove this alternative'
                      : 'Remove exercise',
                  child: SizedBox(
                      width: S.x10 + S.x2,
                      height: S.x10,
                      child: Icon(LucideIcons.trash2, size: I.md, color: p.ink3)),
                ),
              ]),
            ]),
          ),
      ]),
    );
  }
}

/// The detail page of a lift, from a card's tile.
// ignore: unused_element
void _info(BuildContext c, String key) => openExerciseDetail(c, key);
