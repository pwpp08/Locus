// SELECT EXERCISES: the library as one page. A search field and a filter, the
// "Add Custom Exercise" row, the lifts under their first letters. Tap rows to
// pick them (they turn white), SUPERSET joins the picked ones into a block,
// ADD hands them back. The clipboard mark at the top counts what is picked.

import 'package:flutter/material.dart';

import '../../data/strength_store.dart';
import '../../state/prefs.dart';
import '../activity/catalogue.dart';
import '../activity/custom_exercises.dart';
import '../ui2.dart';
import 'strength_custom.dart';
import 'strength_detail.dart';
import 'strength_flow_parts.dart';

/// What the picker hands back: the lifts in the order they were picked, each
/// as one planned set, with the supersets they were joined into.
typedef Picked = List<PlannedExercise>;

const _marksPref = 'strength.picker_marks_seen';

/// Opens the picker page. [firstId] is the next free superset number in the
/// workout the lifts go into, so a new block never reuses one.
Future<Picked?> pickStrengthExercises(BuildContext c,
        {int firstId = 1, bool marks = true}) =>
    Navigator.of(c).push<Picked>(MaterialPageRoute(
        builder: (_) => StrengthPickScreen(firstId: firstId, marks: marks)));

class StrengthPickScreen extends StatefulWidget {
  final int firstId;

  /// Show the two coach marks the first time.
  final bool marks;

  /// Test seams: start with a query, the filter tags, the picked keys, or a
  /// given coach mark (0 none, 1 the library, 2 supersets).
  final String query;
  final List<String> tags;
  final List<String> picked;
  final int? mark;

  /// Pick ONE lift to link a custom exercise to: a close mark, a line of
  /// explanation, no custom row and no bottom buttons; a tap hands the key
  /// back.
  final bool link;

  /// The line under the bar in [link] mode; null: the custom-exercise one.
  final String? note;
  const StrengthPickScreen({
    super.key,
    this.link = false,
    this.note,
    this.firstId = 1,
    this.marks = true,
    this.query = '',
    this.tags = const [],
    this.picked = const [],
    this.mark,
  });

  @override
  State<StrengthPickScreen> createState() => _StrengthPickScreenState();
}

class _StrengthPickScreenState extends State<StrengthPickScreen> {
  late final _search = TextEditingController(text: widget.query);
  late String _q = widget.query;
  late final List<String> _tags = [...widget.tags];
  late final List<String> _picked = [...widget.picked];
  final List<Set<String>> _groups = [];
  late int _mark = widget.mark ??
      (widget.marks && !widget.link && !Prefs.getBool(_marksPref, false)
          ? 1
          : 0);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<ExerciseDef> get _all {
    // One row per name (ignoring case and punctuation), the one with a photo
    // winning.
    final byName = <String, ExerciseDef>{};
    for (final e in [...customExerciseDefs().values, ...exerciseLibrary]) {
      final k = e.label.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
      final have = byName[k];
      if (have == null || (have.imageId == null && e.imageId != null)) {
        byName[k] = e;
      }
    }
    final out = byName.values.toList();
    out.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return out;
  }

  bool _hasTag(ExerciseDef e, String tag) {
    final t = tag.toLowerCase();
    if (t == 'bodyweight') return e.bodyweight;
    return e.category.toLowerCase() == t ||
        e.equipment.any((x) => x.toLowerCase() == t) ||
        e.primaryMuscles.any((x) => x.toLowerCase() == t) ||
        e.label.toLowerCase().contains(t);
  }

  List<ExerciseDef> _visible(String lang) {
    final q = _q.trim();
    return [
      for (final e in _all)
        if (_tags.every((t) => _hasTag(e, t)) &&
            (q.isEmpty || e.matches(q, lang)))
          e,
    ];
  }

  void _toggle(String key) {
    setState(() {
      if (_picked.remove(key)) {
        for (final g in _groups) {
          g.remove(key);
        }
        _groups.removeWhere((g) => g.length < 2);
      } else {
        _picked.add(key);
      }
    });
  }

  bool get _canSuperset =>
      _picked.where((k) => !_groups.any((g) => g.contains(k))).length >= 2;

  void _superset() {
    final free = [
      for (final k in _picked)
        if (!_groups.any((g) => g.contains(k))) k,
    ];
    if (free.length < 2) return;
    setState(() => _groups.add(free.toSet()));
  }

  Picked _result() {
    final ids = <int, int>{};
    int? idOf(String k) {
      final i = _groups.indexWhere((g) => g.contains(k));
      return i < 0 ? null : ids.putIfAbsent(i, () => widget.firstId + ids.length);
    }

    return [
      for (final k in _picked)
        PlannedExercise(k, const [PlannedSet(0)], group: idOf(k)),
    ];
  }

  Future<void> _custom() async {
    final key = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const CustomExerciseScreen()));
    if (key != null && mounted) {
      setState(() {
        _search.text = '';
        _q = '';
        if (!_picked.contains(key)) _picked.add(key);
      });
    }
  }

  Future<void> _filter() async {
    final r = await AppSheet.show<List<String>>(context,
        title: 'Filter',
        child: _FilterSheet(initial: _tags));
    if (r != null && mounted) setState(() => _tags..clear()..addAll(r));
  }

  void _nextMark() {
    if (_mark == 1) {
      setState(() => _mark = 2);
    } else {
      Prefs.setBool(_marksPref, true);
      setState(() => _mark = 0);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final lang = Localizations.localeOf(c).languageCode;
    final listed = _visible(lang);
    bool isLetter(ExerciseDef e) =>
        e.label.isNotEmpty && RegExp('[A-Za-z]').hasMatch(e.label[0]);
    // Names that start with a digit close the list, under a "#".
    final q = _q.trim().toLowerCase();
    int rank(ExerciseDef e) {
      final n = e.labelFor(lang).toLowerCase();
      if (n.startsWith(q)) return 0;
      return n.contains(' $q') ? 1 : 2;
    }

    // A search lists its best matches first, with no letters between them.
    final items = q.isEmpty
        ? [...listed.where(isLetter), ...listed.where((e) => !isLetter(e))]
        : ([...listed]..sort((a, b) => rank(a).compareTo(rank(b))));
    // A flat list: a letter, then its rows.
    final flat = <Object>[];
    String? last;
    for (final e in items) {
      if (q.isNotEmpty) {
        flat.add(e);
        continue;
      }
      final ch = e.label.isEmpty ? '#' : e.label[0].toUpperCase();
      final head = RegExp('[A-Z]').hasMatch(ch) ? ch : '#';
      if (head != last) {
        flat.add(head);
        last = head;
      }
      flat.add(e);
    }
    final n = _picked.length;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Stack(children: [
        Column(children: [
          SwBar('Select exercises',
              lead: widget.link ? SwLead.close : SwLead.back,
              trailing: n == 0 || widget.link
                  ? null
                  : Stack(clipBehavior: Clip.none, children: [
                      const SwBarButton(LucideIcons.clipboardList, 'Picked'),
                      Positioned(
                        right: S.x2,
                        bottom: S.x2,
                        child: Container(
                          width: S.x4 + S.x1,
                          height: S.x4 + S.x1,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                              color: C.optimal, shape: BoxShape.circle),
                          child: Text('$n',
                              style: F.stTag
                                  .copyWith(color: C.char)),
                        ),
                      ),
                    ])),
          const SizedBox(height: S.x6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Row(children: [
              Expanded(
                child: Container(
                  height: S.x12,
                  padding: const EdgeInsets.only(left: S.x3),
                  decoration: BoxDecoration(
                    color: p.bg.withValues(alpha: .7),
                    borderRadius: R.rMd,
                    border: Border.all(
                        color: _focus.hasFocus
                            ? p.ink
                            : p.ink.withValues(alpha: .12)),
                  ),
                  child: Row(children: [
                    Icon(LucideIcons.search, size: I.md, color: p.ink),
                    const SizedBox(width: S.x2 + S.x1),
                    Expanded(
                      child: AppField(
                        bare: true,
                        controller: _search,
                        focusNode: _focus,
                        hint: 'Search for an exercise…',
                        semanticLabel: 'Search exercises',
                        textStyle: F.swField,
                        onChanged: (t) => setState(() => _q = t),
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(width: S.x2),
              Pressable(
                onTap: _filter,
                semanticLabel: 'Filter',
                child: Container(
                  width: S.x12,
                  height: S.x12,
                  decoration: BoxDecoration(
                      color: p.ink.withValues(alpha: .08),
                      borderRadius: R.rMd),
                  child: Icon(LucideIcons.listFilter,
                      size: I.md, color: p.ink),
                ),
              ),
            ]),
          ),
          if (_tags.isNotEmpty) ...[
            const SizedBox(height: S.x5),
            SizedBox(
              height: S.x6 + S.x1,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                children: [
                  for (final t in _tags)
                    Padding(
                      padding: const EdgeInsets.only(right: S.x3),
                      child: Pressable(
                        onTap: () => setState(() => _tags.remove(t)),
                        semanticLabel: 'Remove $t',
                        child: Container(
                          padding: const EdgeInsets.only(
                              left: S.x2 + S.x1, right: S.x2),
                          decoration: BoxDecoration(
                              color: p.ink.withValues(alpha: .08),
                              borderRadius: R.rSm),
                          child: Row(children: [
                            Text(t.toUpperCase(),
                                style: F.stCaps.copyWith(
                                    color: p.ink, letterSpacing: .9)),
                            const SizedBox(width: S.x2),
                            Icon(LucideIcons.x, size: I.sm, color: p.ink),
                          ]),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: S.x3 + S.x1 - 1),
          ] else if (widget.link)
            Padding(
              padding: const EdgeInsets.fromLTRB(S.x4 + S.x1, S.x5, S.x4 + S.x1, S.x3),
              child: Text(
                  widget.note ??
                      'In order to provide accurate Muscular Load, you must link '
                          'your custom exercise to a similar existing exercise.',
                  style: F.stBody.copyWith(color: p.ink3, height: 1.6)),
            )
          else
            const SizedBox(height: S.x6 + S.x3),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x4),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: flat.length + (widget.link ? 0 : 1),
              itemBuilder: (bc, i) {
                if (!widget.link && i == 0) return _AddCustomRow(onTap: _custom);
                final it = flat[widget.link ? i : i - 1];
                if (it is String) {
                  if (widget.link) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(
                        top: S.x6 + S.x1, bottom: S.x3),
                    child: Text(it,
                        style: F.stCaps.copyWith(color: p.ink3)),
                  );
                }
                final e = it as ExerciseDef;
                return Padding(
                  padding: const EdgeInsets.only(bottom: S.x3),
                  child: SwRow(
                    def: e,
                    label: e.labelFor(lang),
                    selected: _picked.contains(e.key),
                    onTap: widget.link
                        ? () => Navigator.of(bc).pop(e.key)
                        : () => _toggle(e.key),
                    onInfo: () => openExerciseDetail(bc, e.key),
                  ),
                );
              },
            ),
          ),
          if (!widget.link)
          SwFoot(
            side: S.x4,
            child: Row(children: [
              Expanded(
                  child: SwButton('Superset',
                      onTap: _canSuperset ? _superset : null)),
              const SizedBox(width: S.x2 - 1),
              Expanded(
                child: SwButton(n == 0 ? 'Add' : 'Add ($n)',
                    onTap: n == 0
                        ? null
                        : () => Navigator.of(c).pop(_result())),
              ),
            ]),
          ),
        ]),
        if (_mark == 1)
          SwCoachMark(
            title: 'Exercise Library',
            body: 'Tap on the exercises you’d like to add to your workout '
                'or select the “info” icon to learn more about each '
                'movement.',
            onDone: _nextMark,
            at: .713,
          ),
        if (_mark == 2)
          SwCoachMark(
            title: 'Supersets & Circuits',
            body: 'If you’d like to perform 2 or more exercises in the form '
                'of a superset, select all of the exercises and tap the '
                '“Superset” button.',
            onDone: _nextMark,
            at: .309,
          ),
      ]),
    );
  }
}

class _AddCustomRow extends StatelessWidget {
  final VoidCallback onTap;
  const _AddCustomRow({required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Add custom exercise',
      child: SwDashed(
        fill: p.ink.withValues(alpha: .05),
        child: SizedBox(
          height: S.x12,
          child: Row(children: [
            Container(
              width: 72,
              height: 42,
              margin: const EdgeInsets.only(left: S.x1 - 1),
              decoration: BoxDecoration(
                  color: p.ink.withValues(alpha: .1), borderRadius: R.rSm),
              child: Icon(LucideIcons.plus, size: I.lg, color: p.ink),
            ),
            const SizedBox(width: S.x3),
            Text('Add Custom Exercise',
                style: F.stRow.copyWith(color: p.ink)),
          ]),
        ),
      ),
    );
  }
}

/// The tags the list can be narrowed by: equipment and muscle group.
class _FilterSheet extends StatefulWidget {
  final List<String> initial;
  const _FilterSheet({required this.initial});

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final Set<String> _on = {...widget.initial};

  static const _equipment = [
    'Bodyweight',
    'Barbell',
    'Dumbbell',
    'Kettlebell',
    'Machine',
    'Cable machine',
    'Bench',
    'Pull-up bar',
  ];
  static const _groups = ['Abs', 'Arms', 'Back', 'Chest', 'Legs', 'Shoulders'];

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget group(String head, List<String> names) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(head.toUpperCase(),
              style: F.stCaps.copyWith(color: p.ink3)),
          const SizedBox(height: S.x3),
          Wrap(spacing: S.x2, runSpacing: S.x2, children: [
            for (final n in names)
              Pressable(
                onTap: () => setState(
                    () => _on.contains(n) ? _on.remove(n) : _on.add(n)),
                semanticLabel: n,
                child: Container(
                  height: S.x8,
                  padding: const EdgeInsets.symmetric(horizontal: S.x3),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _on.contains(n)
                        ? p.ink
                        : p.ink.withValues(alpha: .08),
                    borderRadius: R.rSm,
                  ),
                  child: Text(n,
                      style: F.stRow.copyWith(
                          color: _on.contains(n) ? p.bg : p.ink)),
                ),
              ),
          ]),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      group('Equipment', _equipment),
      const SizedBox(height: S.x5),
      group('Muscle group', _groups),
      const SizedBox(height: S.x5),
      Row(children: [
        Expanded(
            child: SwButton('Clear', onTap: () => setState(_on.clear))),
        const SizedBox(width: S.x3),
        Expanded(
            child: SwButton('Apply',
                filled: true,
                onTap: () => Navigator.of(c).pop(_on.toList()))),
      ]),
    ]);
  }
}
