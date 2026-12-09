part of 'live.dart';

// ══════════════ STRENGTH — everything here is typed ══════════════
//
// The session runs in four phases, each with its own ring (live_strength_parts
// .dart): WARMUP until the first set starts, ACTIVE while a set is lifted, REST
// between sets and COOLDOWN after the last. The bottom button moves it on:
// START FIRST SET, END SET, START SET (again and again), END WORKOUT. The
// EXERCISES tab is the same session as a list: every exercise a card, every
// set a row to type into, jump to (▶) or redo (↻).
//
// Nothing is invented: the heart rate and the zones are the band's and the
// person's own, the loads are what was typed (shown in the app's unit), and
// every set is banked the moment it ends.

class LiveStrength extends StatefulWidget {
  final Activity a;
  final LiveFeedSource? feed;
  final double? weightKg;
  final bool private;
  final Map<String, SetHistory> history;
  final SessionFinish? onFinish;

  /// Banks the log on every change. See [ActivityHost.onSets].
  final void Function(List<LoggedSet>)? onSets;

  /// Writes the finished plan back to the routine the session started from.
  final Future<void> Function(String id, List<PlannedExercise> plan)?
      onSaveRoutine;

  const LiveStrength(this.a,
      {super.key,
      this.feed,
      this.weightKg,
      this.private = false,
      this.history = const {},
      this.onFinish,
      this.onSets,
      this.onSaveRoutine});

  @override
  State<LiveStrength> createState() => _LiveStrengthState();
}

/// The coach mark over the EXERCISES tab, shown once.
const kStrengthExercisesMark = 'strength.exercises_mark_seen';

const _warmupText =
    'Warming up before a workout activates your muscles and helps prevent '
    'injury. 5-10 minutes of light cardio at 50-60% of your max HR and '
    'stretching is recommended for warm ups.';
const _cooldownText =
    'Cooling down means not halting immediately after a workout. Doing 5-10 '
    'minutes of light cardio at 50-60% of your max HR followed by stretching '
    'lets you gradually return to baseline.';

/// Which box of a set row is being typed into.
typedef _Edit = ({String key, int row, bool reps});

class _LiveStrengthState extends State<LiveStrength> {
  /// The exercises this session has touched, in the order they were added.
  final plan = <String>[];

  /// The exercise the session is on: the one being lifted, or last lifted.
  int index = 0;

  final logged = <LoggedSet>[];

  /// The row of its exercise each entry of [logged] was lifted as, so a set
  /// started out of order still reads back in its own row.
  final _loggedRow = <int>[];

  /// Superset numbers, from the routine; exercises sharing one are one block.
  final _groups = <String, int>{};

  /// The saved workout this session came from, if any.
  String? _routineId;

  StrengthPhase _phase = StrengthPhase.warmup;
  late DateTime _phaseAt = LiveDraft.current?.startedAt ?? DateTime.now();

  /// The set being lifted: its exercise and row. Null between sets.
  ({String key, int row})? _active;

  /// When the open set began; null between sets.
  DateTime? _setStartedAt;

  /// How the person rated the whole session (1 to 20); null is unrated.
  int? _rpe20;

  /// 0 the live session, 1 the exercise list.
  int _tab = 0;

  /// The exercises whose set tables are open on the list.
  final _open = <String>{};

  /// The planned rows per exercise, editable until logged.
  final _rows = <String, List<_SetRow>>{};

  /// The box being typed into, what is typed, and whether the next digit
  /// replaces it (a fresh focus) or follows it.
  _Edit? _edit;
  String _buf = '';
  bool _fresh = false;

  late bool _mark = !Prefs.getBool(kStrengthExercisesMark, false);
  final _shell = GlobalKey<LiveShellState>();

  @override
  void initState() {
    super.initState();
    _restore();
    if (plan.isNotEmpty) _open.add(plan[index]);
  }

  /// Plan, sets and phase written before this screen was rebuilt — the session
  /// was minimised, or the process was killed and relaunched.
  void _restore() {
    final draft = LiveDraft.current;
    if (draft == null) return;
    final savedPlan = draft.data['exercise_plan'];
    if (savedPlan is List) {
      for (final value in savedPlan) {
        if (value is String && value.isNotEmpty && !plan.contains(value)) {
          plan.add(value);
        }
      }
    }
    final groups = draft.data['groups'];
    if (groups is Map) {
      for (final e in groups.entries) {
        final g = e.value;
        if (e.key is String && g is num) _groups[e.key as String] = g.toInt();
      }
    }
    final rid = draft.data['routine_id'];
    if (rid is String && rid.isNotEmpty) _routineId = rid;
    final saved = draft.data['sets'];
    if (saved is List) {
      final perRow = <String, int>{};
      for (final e in saved) {
        if (e is! Map) continue;
        final k = e['k'];
        if (k is! String) continue;
        logged.add(LoggedSet(
          k,
          (e['reps'] as num?)?.toInt() ?? 0,
          loadKg: (e['kg'] as num?)?.toDouble(),
          rpe: (e['rpe'] as num?)?.toInt(),
          restSec: (e['rest'] as num?)?.toInt(),
          at: DateTime.fromMillisecondsSinceEpoch(
              (e['at'] as num?)?.toInt() ?? 0),
        ));
        // A draft from before rows were tracked: in order.
        final n = perRow[k] = (perRow[k] ?? 0) + 1;
        _loggedRow.add((e['row'] as num?)?.toInt() ?? n - 1);
        if (!plan.contains(k)) plan.add(k);
      }
    }
    if (plan.isEmpty) return;
    final savedIndex = (draft.data['exercise_index'] as num?)?.toInt();
    if (savedIndex != null && savedIndex >= 0 && savedIndex < plan.length) {
      index = savedIndex;
    } else if (logged.isNotEmpty) {
      index = plan.indexOf(logged.last.exerciseKey);
    }
    final ph = draft.data['phase'];
    final at = (draft.data['phase_at'] as num?)?.toInt();
    if (ph is String) {
      _phase = StrengthPhase.values.firstWhere((v) => v.name == ph,
          orElse: () => StrengthPhase.warmup);
    } else if (logged.isNotEmpty) {
      _phase = StrengthPhase.rest;
    }
    if (at != null) {
      _phaseAt = DateTime.fromMillisecondsSinceEpoch(at);
    } else if (logged.isNotEmpty) {
      _phaseAt = logged.last.at;
    }
    final act = draft.data['active'];
    final setAt = (draft.data['set_at'] as num?)?.toInt();
    if (_phase == StrengthPhase.active && act is Map && setAt != null) {
      final k = act['k'];
      final r = (act['row'] as num?)?.toInt();
      if (k is String && r != null && plan.contains(k)) {
        _active = (key: k, row: r);
        _setStartedAt = DateTime.fromMillisecondsSinceEpoch(setAt);
      }
    }
    if (_phase == StrengthPhase.active && _active == null) {
      _phase = logged.isEmpty ? StrengthPhase.warmup : StrengthPhase.rest;
    }
  }

  /// Write the log through — to the draft, so minimising cannot lose it, and
  /// to the app, which banks it against the open session row. Called on every
  /// change rather than at finish: `saveStrengthSets` replaces by sequence, so
  /// re-sending the whole log is the same rows every time.
  void _persist() {
    LiveDraft.current?.put('sets', [
      for (var i = 0; i < logged.length; i++)
        {
          'k': logged[i].exerciseKey,
          'row': _loggedRow[i],
          'reps': logged[i].reps,
          'kg': logged[i].loadKg,
          'rpe': logged[i].rpe,
          'rest': logged[i].restSec,
          'at': logged[i].at.millisecondsSinceEpoch,
        },
    ]);
    _persistPlan();
    widget.onSets?.call(List.of(logged));
  }

  void _persistPlan() {
    LiveDraft.current?.put('exercise_plan', List<String>.of(plan));
    LiveDraft.current?.put('exercise_index', index);
    _persistPhase();
  }

  void _persistPhase() {
    final d = LiveDraft.current;
    if (d == null) return;
    d.put('phase', _phase.name);
    d.put('phase_at', _phaseAt.millisecondsSinceEpoch);
    d.put('active', _active == null ? null : {'k': _active!.key, 'row': _active!.row});
    d.put('set_at', _setStartedAt?.millisecondsSinceEpoch);
  }

  void _setPhase(StrengthPhase p) {
    _phase = p;
    _phaseAt = DateTime.now();
  }

  String get key => plan[index];
  StrengthLog get log => StrengthLog(logged);

  // ── adding exercises ─────────────────────────────────────────────────────

  Future<void> addExercise() async {
    final picked = await showExercisePicker(
      context,
      mode: plan.isEmpty ? ExercisePickMode.choose : ExercisePickMode.add,
      selectedKeys: plan.toSet(),
      recentKeys: _recentKeys,
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (!plan.contains(picked)) plan.add(picked);
      index = plan.indexOf(picked);
      _open.add(picked);
      _wake();
    });
    _persistPlan();
  }

  /// More to do after the cool-down began: back to resting between sets.
  void _wake() {
    if (_phase == StrengthPhase.cooldown && _next() != null) {
      _setPhase(StrengthPhase.rest);
    }
  }

  List<String> get _recentKeys {
    final entries = widget.history.entries.toList()
      ..sort((a, b) {
        final aa = a.value.previous?.at.millisecondsSinceEpoch ?? 0;
        final bb = b.value.previous?.at.millisecondsSinceEpoch ?? 0;
        return bb.compareTo(aa);
      });
    return [for (final entry in entries) entry.key];
  }

  // ── the planned rows ─────────────────────────────────────────────────────

  int _done(String k) => logged.where((s) => s.exerciseKey == k).length;

  /// Where row [r] of [k] sits in [logged], or -1 when it has not been lifted.
  int _loggedAt(String k, int r) {
    for (var i = 0; i < logged.length; i++) {
      if (logged[i].exerciseKey == k && _loggedRow[i] == r) return i;
    }
    return -1;
  }

  /// A built workout's plan, else last time's set three times, else 8 reps at
  /// 40 kg (or bodyweight for a bodyweight lift) — the old stepper's start.
  List<_SetRow> _rowsFor(String k) => _rows.putIfAbsent(k, () {
        final all = LiveDraft.current?.data['planned'];
        final list = all is Map ? all[k] : null;
        if (list is List && list.isNotEmpty) {
          return [
            for (final e in list)
              if (e is Map)
                _SetRow((e['reps'] as num?)?.toInt() ?? 8,
                    (e['kg'] as num?)?.toDouble()),
          ];
        }
        final prev = widget.history[k]?.previous;
        final bw = prev != null
            ? prev.loadKg == null
            : exerciseByKey(k)?.bodyweight ?? false;
        final kg0 = bw ? null : (prev?.loadKg ?? 40.0);
        return [for (var i = 0; i < 3; i++) _SetRow(prev?.reps ?? 8, kg0)];
      });

  int _rowCount(String k) => math.max(_rowsFor(k).length, _done(k));

  void _persistRows() {
    final all = LiveDraft.current?.data['planned'];
    LiveDraft.current?.put('planned', {
      if (all is Map) ...all,
      for (final e in _rows.entries)
        e.key: [for (final r in e.value) {'reps': r.reps, 'kg': r.kg}],
    });
  }

  /// The order the sets are lifted in: an exercise's rows one after another,
  /// and a superset's exercises taking turns round by round.
  List<({String key, int row})> _sequence() {
    final out = <({String key, int row})>[];
    var i = 0;
    while (i < plan.length) {
      final g = _groups[plan[i]];
      var j = i + 1;
      if (g != null) {
        while (j < plan.length && _groups[plan[j]] == g) {
          j++;
        }
      }
      if (j - i > 1) {
        var most = 0;
        for (var n = i; n < j; n++) {
          most = math.max(most, _rowCount(plan[n]));
        }
        for (var r = 0; r < most; r++) {
          for (var n = i; n < j; n++) {
            if (r < _rowCount(plan[n])) out.add((key: plan[n], row: r));
          }
        }
      } else {
        for (var r = 0; r < _rowCount(plan[i]); r++) {
          out.add((key: plan[i], row: r));
        }
      }
      i = j;
    }
    return out;
  }

  /// The next set not yet lifted, or null when all are.
  ({String key, int row})? _next() {
    for (final s in _sequence()) {
      if (_loggedAt(s.key, s.row) < 0) return s;
    }
    return null;
  }

  // ── the phases ───────────────────────────────────────────────────────────

  /// The bottom button.
  void _primary() {
    if (plan.isEmpty) {
      addExercise();
      return;
    }
    switch (_phase) {
      case StrengthPhase.active:
        _endSet();
      case StrengthPhase.cooldown:
        _endWorkout();
      case StrengthPhase.warmup || StrengthPhase.rest:
        final n = _next();
        if (n == null) {
          setState(() => _setPhase(StrengthPhase.cooldown));
          _persistPhase();
        } else {
          _startSet(n.key, n.row);
        }
    }
  }

  void _startSet(String k, int r) {
    HapticFeedback.selectionClick();
    setState(() {
      _edit = null;
      _active = (key: k, row: r);
      _setStartedAt = DateTime.now();
      index = plan.indexOf(k);
      _open.add(k);
      _setPhase(StrengthPhase.active);
    });
    _persistPlan();
  }

  void _endSet() {
    final a = _active;
    if (a == null) return;
    final rows = _rowsFor(a.key);
    while (a.row >= rows.length) {
      rows.add(rows.isEmpty ? _SetRow(8, null) : rows.last.copy());
    }
    final r = rows[a.row];
    HapticFeedback.mediumImpact();
    final now = DateTime.now();
    // The rest ACTUALLY taken before this set, not a target.
    final prior = logged.isEmpty ? null : logged.last.at;
    setState(() {
      logged.add(LoggedSet(a.key, r.reps,
          loadKg: r.kg,
          restSec: prior == null ? null : now.difference(prior).inSeconds,
          at: now));
      _loggedRow.add(a.row);
      _active = null;
      _setStartedAt = null;
      _setPhase(
          _next() == null ? StrengthPhase.cooldown : StrengthPhase.rest);
    });
    _persistRows();
    _persist();
  }

  /// Drops the set being lifted without logging it.
  void _cancelSet() {
    setState(() {
      _active = null;
      _setStartedAt = null;
      _setPhase(logged.isEmpty ? StrengthPhase.warmup : StrengthPhase.rest);
      if (logged.isEmpty) {
        _phaseAt = LiveDraft.current?.startedAt ?? _phaseAt;
      }
    });
    _persistPhase();
  }

  /// A row's ▶: the open set ends, this one starts.
  void _play(String k, int r) {
    if (_active != null) {
      if (_active!.key == k && _active!.row == r) return;
      _endSet();
    }
    _startSet(k, r);
  }

  /// A row's ↻: take the logged set back and lift it again.
  void _redo(String k, int r) {
    final i = _loggedAt(k, r);
    if (i < 0) return;
    if (_active != null) _endSet();
    setState(() {
      logged.removeAt(i);
      _loggedRow.removeAt(i);
    });
    _persist();
    _startSet(k, r);
  }

  /// The END WORKOUT button: how was it, then the shell's save.
  Future<void> _endWorkout() async {
    final end = await askStrengthEnd(context,
        canSaveRoutine: _routineId != null && widget.onSaveRoutine != null);
    if (end == null || !mounted) return;
    _rpe20 = end.rpe;
    if (end.saveRoutine) {
      try {
        await widget.onSaveRoutine!(_routineId!, _routinePlan());
      } catch (_) {
        // The session itself still saves; the routine can be edited by hand.
      }
    }
    if (!mounted) return;
    unawaited(_shell.currentState?.finish());
  }

  /// The plan as it stands now: every exercise with the rows typed this session.
  List<PlannedExercise> _routinePlan() => [
        for (final k in plan)
          PlannedExercise(
              k, [for (final r in _rowsFor(k)) PlannedSet(r.reps, r.kg)],
              group: _groups[k]),
      ];

  // ── editing rows ─────────────────────────────────────────────────────────

  void _reorder(List<List<String>> blocks, int from, int to) {
    if (to > from) to--;
    if (from == to) return;
    final current = key;
    setState(() {
      final moved = blocks.removeAt(from);
      blocks.insert(to, moved);
      plan
        ..clear()
        ..addAll([for (final b in blocks) ...b]);
      index = plan.indexOf(current);
    });
    _persistPlan();
  }

  void _removeExercise(String k) {
    if (_done(k) > 0 || plan.length < 2) return;
    final current = key;
    setState(() {
      plan.remove(k);
      _rows.remove(k);
      _groups.remove(k);
      _open.remove(k);
      index = math.max(0, plan.indexOf(current));
    });
    _persistPlan();
    _persistRows();
    LiveDraft.current?.put('groups', Map<String, int>.of(_groups));
  }

  void _addRow(String k) {
    final rows = _rowsFor(k);
    setState(() {
      rows.add(rows.isEmpty ? _SetRow(8, null) : rows.last.copy());
      _wake();
    });
    _persistRows();
    _persistPhase();
  }

  void _dropRow(String k) {
    final rows = _rowsFor(k);
    if (rows.length <= math.max(1, _done(k))) return;
    // A set already lifted keeps its row.
    if (_loggedAt(k, rows.length - 1) >= 0) return;
    if (_active?.key == k && _active?.row == rows.length - 1) return;
    setState(() {
      rows.removeLast();
      if (_next() == null && _phase == StrengthPhase.rest) {
        _setPhase(StrengthPhase.cooldown);
      }
    });
    _persistRows();
    _persistPhase();
  }

  /// The unit setting, read (not watched): these run from taps, not build.
  UnitsController? get _units {
    try {
      return context.read<UnitsController>();
    } catch (_) {
      return null;
    }
  }

  void _startEdit(String k, int r, bool reps) {
    final row = _rowsFor(k)[r];
    final u = _units;
    setState(() {
      _edit = (key: k, row: r, reps: reps);
      _buf = reps ? '${row.reps}' : (row.kg == null ? '' : _fmt(row.kg!, u));
      _fresh = true;
    });
  }

  void _typeKey(String k) {
    final e = _edit;
    if (e == null) return;
    setState(() {
      if (k == '<') {
        _buf = _fresh || _buf.isEmpty ? '' : _buf.substring(0, _buf.length - 1);
      } else if (k == '.') {
        if (!e.reps && !(_fresh ? false : _buf.contains('.'))) {
          _buf = _fresh || _buf.isEmpty ? '0.' : '$_buf.';
        }
      } else if ((_fresh ? '' : _buf).length < 5) {
        _buf = '${_fresh ? '' : _buf}$k';
      }
      _fresh = false;
    });
    _applyEdit(e);
  }

  /// What is typed goes into the row at once — and into the set, if that row
  /// has already been lifted.
  void _applyEdit(_Edit e) {
    final rows = _rowsFor(e.key);
    if (e.row >= rows.length) return;
    final row = rows[e.row];
    final u = _units;
    if (e.reps) {
      row.reps = int.tryParse(_buf) ?? 0;
    } else {
      row.kg = _buf.isEmpty || _buf == '.'
          ? null
          : (u?.weightToKg(_buf) ?? double.tryParse(_buf));
    }
    final i = _loggedAt(e.key, e.row);
    if (i >= 0) {
      final old = logged[i];
      logged[i] = LoggedSet(old.exerciseKey, row.reps,
          loadKg: row.kg, rpe: old.rpe, restSec: old.restSec, at: old.at);
      _persist();
    }
    _persistRows();
  }

  /// ▲ ▼: the box before or after, within this exercise.
  void _stepEdit(int d) {
    final e = _edit;
    if (e == null) return;
    final n = _rowCount(e.key) * 2;
    final at = e.row * 2 + (e.reps ? 0 : 1) + d;
    if (at < 0 || at >= n) return;
    _startEdit(e.key, at ~/ 2, at.isEven);
  }

  // ── the screen ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext c) {
    final shell = LiveShell(
      widget.a,
      key: _shell,
      private: widget.private,
      weightKg: widget.weightKg,
      onFinish: widget.onFinish,
      savingPages: true,
      bareBottom: true,
      result: (elapsed) => _baseResult(widget.a,
              widget.feed?.call() ?? LiveFeed.none, widget.weightKg, elapsed,
              widget.private,
              strength: log)
          // sessions.rpe is on a ten-point scale; the popup's 1 to 20 is
          // halved onto it, and left empty when it was not rated.
          .copyWith(rpe: _rpe20 == null ? null : _rpe20! / 2),
      leading: _barButton(c, const SwMark.rings(), 'More', _more),
      headerCenter: Builder(builder: _header),
      trailing: _barButton(
          c,
          const SwMark.plus(),
          AppLocalizations.of(c)?.activityLiveAddExerciseTitle ??
              'Add exercise',
          addExercise),
      bodyFollowsClock: false,
      scrollBody: false,
      body: (ctx, _) => _body(ctx),
      bottom: _bottom,
    );
    if (!(_mark && _tab == 1 && plan.isNotEmpty)) return shell;
    return Stack(children: [
      shell,
      SwCoachMark(
        title: 'Exercises Tab',
        body: 'Edit your workout in real time and skip between sets or '
            'exercises with the play icon.',
        button: 'Got it',
        at: .66,
        onDone: () {
          Prefs.setBool(kStrengthExercisesMark, true);
          setState(() => _mark = false);
        },
      ),
    ]);
  }

  /// A bare 48 pt glyph button, as the reference's header draws them.
  Widget _barButton(BuildContext c, Widget mark, String label, VoidCallback f) =>
      Pressable(
        semanticLabel: label,
        onTap: f,
        child: SizedBox.square(dimension: S.x12, child: Center(child: mark)),
      );

  Widget _header(BuildContext c) {
    final p = P.of(c);
    final name = LiveDraft.current?.data['workout_name'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x3),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(
            (name is String && name.isNotEmpty ? name : widget.a.displayName(c))
                .toUpperCase(),
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: F.stTitle.copyWith(color: p.ink, height: 1.5)),
        LiveTick((tc, e) => Text(_hms(e),
            style: F.stNote.copyWith(
                color: p.ink3,
                fontFeatures: const [FontFeature.tabularFigures()]))),
      ]),
    );
  }

  static String _hms(int sec) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(sec ~/ 3600)}:${two(sec % 3600 ~/ 60)}:${two(sec % 60)}';
  }

  static String _mmss(int sec) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(sec ~/ 60)}:${two(sec % 60)}';
  }

  /// The bottom button, or the keypad while a box is being typed into.
  Widget _bottom(BuildContext c, VoidCallback finish) {
    final p = P.of(c);
    if (_edit != null) {
      return SwKeypad(
        decimal: !_edit!.reps,
        onKey: _typeKey,
        onDone: () => setState(() => _edit = null),
        onPrev: () => _stepEdit(-1),
        onNext: () => _stepEdit(1),
      );
    }
    final label = plan.isEmpty
        ? (AppLocalizations.of(c)?.activityExercisePickerChooseTitle ??
            'Choose exercise')
        : switch (_phase) {
            StrengthPhase.warmup when logged.isEmpty => 'Start first set',
            StrengthPhase.active => 'End set',
            StrengthPhase.cooldown => 'End workout',
            _ => 'Start set',
          };
    return Padding(
      padding: EdgeInsets.fromLTRB(
          S.x10 - 1, S.x3, S.x10 - 1, MediaQuery.paddingOf(c).bottom),
      child: SwButton(label,
          rim: _phase == StrengthPhase.rest && plan.isNotEmpty
              ? C.optimal
              : p.ink,
          onTap: _primary),
    );
  }

  Widget _body(BuildContext c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwTabs(
          labels: const ['Live session', 'Exercises'],
          index: _tab,
          onTap: (i) => setState(() {
                _tab = i;
                _edit = null;
              })),
      Expanded(
        child: plan.isEmpty
            ? ListView(padding: const EdgeInsets.all(S.x5), children: [
                StatusCard(
                  AppLocalizations.of(c)?.activityExercisePickerChooseTitle ??
                      'Choose exercise',
                  AppLocalizations.of(c)?.activityLiveChooseExerciseBody ??
                      'Pick the first exercise before logging a set.',
                  icon: LucideIcons.dumbbell,
                ),
              ])
            : _tab == 0
                ? _liveTab(c)
                : _exercisesTab(c),
      ),
    ]);
  }

  // ── LIVE SESSION ─────────────────────────────────────────────────────────

  Widget _liveTab(BuildContext c) {
    final u = unitsOf(c);
    return LayoutBuilder(builder: (_, box) {
      final ring = (box.maxHeight - 300).clamp(150.0, 244.0);
      final shown = _phase == StrengthPhase.active
          ? _active
          : _phase == StrengthPhase.rest
              ? _next()
              : null;
      Widget? card;
      if (shown != null) {
        final d = exerciseByKey(shown.key);
        final row = shown.row < _rowsFor(shown.key).length
            ? _rowsFor(shown.key)[shown.row]
            : null;
        card = SwSetCard(
          def: d,
          name: d?.labelFor(Localizations.localeOf(c).languageCode) ??
              shown.key,
          tag: _phase == StrengthPhase.rest ? 'Next' : null,
          set: '${shown.row + 1}/${_rowCount(shown.key)}',
          reps: row == null ? '--' : '${row.reps}',
          load: row?.kg == null ? '--' : _fmt(row!.kg!, u),
          unit: uiText(c, u?.weightUnit ?? 'kg').toUpperCase(),
          onInfo: () => openExerciseDetail(c, shown.key),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x12 - S.half, S.x4, S.x4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: LiveTick((_, _) => SwPhaseRing(
                phase: _phase,
                size: ring,
                time: _mmss(DateTime.now().difference(_phaseAt).inSeconds))),
          ),
          const SizedBox(height: 53),
          LiveTick((_, _) {
            final f = widget.feed?.call() ?? LiveFeed.none;
            return SwHeart(
                hr: f.hr,
                lowerBpm: f.zoneLowerBpm,
                maxHr: f.zoneMaxHr,
                zone: f.zone);
          }),
          const SizedBox(height: S.x6),
          if (card != null)
            card
          else if (_phase == StrengthPhase.cooldown)
            const SwPeriodNote(title: 'Cooldown period', body: _cooldownText)
          else
            const SwPeriodNote(title: 'Warmup period', body: _warmupText),
        ]),
      );
    });
  }

  // ── EXERCISES ────────────────────────────────────────────────────────────

  /// The plan as blocks: a lift on its own, or a superset's run of lifts.
  List<List<String>> _blocks() {
    final out = <List<String>>[];
    var i = 0;
    while (i < plan.length) {
      final g = _groups[plan[i]];
      var j = i + 1;
      if (g != null) {
        while (j < plan.length && _groups[plan[j]] == g) {
          j++;
        }
      }
      out.add(plan.sublist(i, j));
      i = j;
    }
    return out;
  }

  Widget _exercisesTab(BuildContext c) {
    final blocks = _blocks();
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x4),
      itemCount: blocks.length,
      onReorder: (a, b) => _reorder(blocks, a, b),
      itemBuilder: (bc, i) {
        final b = blocks[i];
        final k = ValueKey('block-${b.first}');
        if (b.length < 2) {
          return Padding(
            key: k,
            padding: const EdgeInsets.only(bottom: S.x2),
            child: _card(bc, b.first, handleIndex: i),
          );
        }
        final p = P.of(bc);
        return Padding(
          key: k,
          padding: const EdgeInsets.only(bottom: S.x2),
          child: SwDashed(
            child: Padding(
              padding: const EdgeInsets.all(S.x2),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.x2, S.x1, 0, S.x2),
                  child: Row(children: [
                    Icon(LucideIcons.repeat, size: I.md, color: p.ink3),
                    const SizedBox(width: S.x2),
                    Text('SUPERSET',
                        style: F.stCaps.copyWith(color: p.ink3)),
                    const Spacer(),
                    ReorderableDragStartListener(
                      index: i,
                      child: const SizedBox(
                          width: S.x10,
                          height: S.x6,
                          child: Center(child: SwHandle())),
                    ),
                  ]),
                ),
                for (var n = 0; n < b.length; n++) ...[
                  if (n > 0) const SizedBox(height: S.x2),
                  _card(bc, b[n]),
                ],
              ]),
            ),
          ),
        );
      },
    );
  }

  /// One exercise: its photo, name and set count; open, its set table.
  Widget _card(BuildContext c, String k, {int? handleIndex}) {
    final p = P.of(c);
    final u = unitsOf(c);
    final d = exerciseByKey(k);
    final rows = _rowsFor(k);
    final count = _rowCount(k);
    final done = _done(k);
    final open = _open.contains(k);
    final finished = count > 0 && done >= count;
    final unit = uiText(c, u?.weightUnit ?? 'kg').toUpperCase();
    final dumbbell =
        d?.equipment.any((e) => e.toLowerCase().contains('dumbbell')) ?? false;
    final bodyweight = d?.bodyweight ?? false;
    final name = d?.labelFor(Localizations.localeOf(c).languageCode) ?? k;
    Widget head = Pressable(
      semanticLabel: name,
      onTap: () => setState(() {
        open ? _open.remove(k) : _open.add(k);
        _edit = null;
      }),
      child: Padding(
        padding: const EdgeInsets.all(S.x2),
        child: Row(children: [
          SwTile(d),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: F.stRow.copyWith(color: p.ink)),
                  Text('$count ${count == 1 ? 'Set' : 'Sets'}',
                      style: F.stTag.copyWith(color: p.ink3, letterSpacing: .2)),
                ]),
          ),
          if (finished)
            Container(
              width: 26,
              height: 26,
              margin: const EdgeInsets.only(right: S.x3),
              decoration:
                  const BoxDecoration(color: C.optimal, shape: BoxShape.circle),
              child: Icon(LucideIcons.check, size: I.sm, color: p.bg),
            )
          else if (handleIndex != null)
            ReorderableDragStartListener(
              index: handleIndex,
              child: const SizedBox(
                  width: S.x12, height: S.x12, child: Center(child: SwHandle())),
            )
          else
            const SizedBox(width: S.x12),
        ]),
      ),
    );
    Widget header(String t, int flex) => Expanded(
          flex: flex,
          child: Text(t, style: F.stTag.copyWith(color: p.ink2, letterSpacing: 1)),
        );
    return ClipRRect(
      borderRadius: R.rMd,
      child: Container(
        color: p.ink.withValues(alpha: .1),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          head,
          if (open)
            Container(
              color: p.ink.withValues(alpha: .05),
              padding: const EdgeInsets.only(bottom: S.x3),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (bodyweight || dumbbell)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            S.x6, S.x4, S.x4, 0),
                        child: Text(
                            bodyweight
                                ? 'Exclude your bodyweight when inputting weight.'
                                : 'If lifting two dumbbells, enter the combined weight of both.',
                            style: F.stNote.copyWith(color: p.ink3)),
                      ),
                    const SizedBox(height: S.x4),
                    Row(children: [
                      const SizedBox(width: _kNum),
                      header('REPS', 96),
                      const SizedBox(width: S.x3),
                      header(
                          bodyweight ? '+ WEIGHT ($unit)' : 'WEIGHT ($unit)',
                          137),
                      const SizedBox(width: _kPlay),
                    ]),
                    const SizedBox(height: S.x2),
                    for (var r = 0; r < count; r++)
                      _setRow(c, k, r, r < rows.length ? rows[r] : null),
                    const SizedBox(height: S.x1),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: S.x4),
                      child: Row(children: [
                        _mini(c, LucideIcons.minus, 'Remove a set',
                            () => _dropRow(k)),
                        const SizedBox(width: S.x2),
                        _mini(c, LucideIcons.plus, 'Add a set',
                            () => _addRow(k)),
                        const Spacer(),
                        if (done == 0 && plan.length > 1)
                          Pressable(
                            semanticLabel: 'Remove exercise',
                            onTap: () => _removeExercise(k),
                            child: SizedBox.square(
                              dimension: S.x10,
                              child: Icon(LucideIcons.trash2,
                                  size: I.md, color: p.ink3),
                            ),
                          ),
                      ]),
                    ),
                  ]),
            ),
        ]),
      ),
    );
  }

  static const _kNum = 55.0, _kPlay = 66.0;

  /// SET · REPS · WEIGHT · ▶: the set being lifted is outlined with a spinner
  /// at its end; a lifted one has ↻ to do it again.
  Widget _setRow(BuildContext c, String k, int r, _SetRow? row) {
    final p = P.of(c);
    final u = unitsOf(c);
    final li = _loggedAt(k, r);
    final isDone = li >= 0;
    final running = _active?.key == k && _active?.row == r;
    final ed = _edit;
    Widget cell(bool reps, String text, String hint) {
      final on = ed != null && ed.key == k && ed.row == r && ed.reps == reps;
      final shown = on ? _buf : text;
      return Pressable(
        semanticLabel: reps ? 'Reps, set ${r + 1}' : 'Weight, set ${r + 1}',
        onTap: row == null ? null : () => _startEdit(k, r, reps),
        child: Container(
          height: S.x8 + S.x1,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: S.x3),
          decoration: BoxDecoration(
            color: p.bg.withValues(alpha: .7),
            borderRadius: R.rSm,
            border: Border.all(
                color: on ? p.ink : Colors.transparent, width: 1),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(shown.isEmpty && !on ? hint : shown,
                style: F.swField.copyWith(
                    color: shown.isEmpty && !on ? p.ink3 : p.ink)),
            if (on)
              Container(
                  width: 1.5,
                  height: S.x5,
                  margin: const EdgeInsets.only(left: S.half),
                  color: C.optimal),
          ]),
        ),
      );
    }

    final Widget trailing;
    if (running) {
      trailing = const SizedBox.square(
        dimension: I.md,
        child: CircularProgressIndicator(strokeWidth: 2.5, color: C.optimal),
      );
    } else if (isDone) {
      trailing = Pressable(
        semanticLabel: 'Redo set ${r + 1}',
        onTap: () => _redo(k, r),
        child: SizedBox.square(
            dimension: S.x10,
            child: Icon(LucideIcons.rotateCcw, size: I.md, color: p.ink2)),
      );
    } else {
      trailing = Pressable(
        semanticLabel: 'Start set ${r + 1}',
        onTap: () => _play(k, r),
        child: SizedBox.square(
            dimension: S.x10,
            child: const Center(child: SwMark.play())),
      );
    }
    return Container(
      height: S.x10 + S.x1,
      margin: const EdgeInsets.only(bottom: S.x2 + S.hair),
      decoration: BoxDecoration(
        color: running ? C.optimal.withValues(alpha: .08) : null,
        borderRadius: R.rSm,
        border: running ? Border.all(color: C.optimal, width: 1.5) : null,
      ),
      child: Row(children: [
        SizedBox(
          width: _kNum,
          child: Text('${r + 1}',
              textAlign: TextAlign.center,
              style: F.swField.copyWith(color: p.ink2)),
        ),
        Expanded(
            flex: 96,
            child: cell(true, row == null ? '' : '${row.reps}', '0')),
        const SizedBox(width: S.x3),
        Expanded(
            flex: 137,
            child: cell(false,
                row?.kg == null ? '' : _fmt(row!.kg!, u), '--')),
        SizedBox(width: _kPlay, child: Center(child: trailing)),
      ]),
    );
  }

  Widget _mini(BuildContext c, IconData i, String label, VoidCallback f) {
    final p = P.of(c);
    return Pressable(
      semanticLabel: label,
      onTap: f,
      child: Container(
        width: S.x8,
        height: S.x8,
        decoration:
            BoxDecoration(color: p.ink.withValues(alpha: .1), borderRadius: R.rSm),
        child: Icon(i, size: I.sm, color: p.ink2),
      ),
    );
  }

  // ── THE ••• MENU ─────────────────────────────────────────────────────────

  /// Cancel the set, minimise, end, or throw the workout away.
  void _more() {
    final nav = Navigator.of(context);
    AppSheet.open<void>(
      context,
      bare: true,
      scroll: true,
      builder: (sheet) {
        // Close the menu first, then act, so a popup the action opens
        // stands on the session and not on the menu.
        VoidCallback then(VoidCallback go) => () {
              Navigator.of(sheet).pop();
              go();
            };
        return IconActionSheet(actions: [
          if (_active != null) (LucideIcons.x, 'Cancel set', then(_cancelSet)),
          if (_active == null && plan.isNotEmpty)
            (LucideIcons.square, 'End workout', then(_endWorkout)),
          // The session lives on [LiveDraft], so leaving the screen puts it
          // away; the bar above the tab bar brings it back.
          (LucideIcons.chevronDown, 'Minimise', then(() => nav.maybePop())),
          (LucideIcons.trash2, 'Discard workout', then(_askDiscard)),
        ]);
      },
    );
  }

  Future<void> _askDiscard() async {
    final ok = await showCardDialog<bool>(
      context,
      builder: (d) => CardDialog(
        title: 'Discard workout',
        body: 'You will lose all of your data from this session. Are you '
            'sure you want to discard this workout?',
        actions: [
          CardButton('Discard', onTap: () => Navigator.of(d).pop(true)),
          CardButton('Cancel',
              outline: true, onTap: () => Navigator.of(d).pop(false)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _shell.currentState?.discard();
  }

  /// [d] is always in kg (storage unit); [u] converts + rounds for display
  /// the same way its edit-field does. Null [u] (a golden, or no unit
  /// context) shows metric untouched.
  String _fmt(double d, [UnitsController? u]) =>
      u?.weightField(d) ??
      (d == d.roundToDouble() ? d.round().toString() : d.toStringAsFixed(1));
}

/// One planned row of a strength card: what the next set will be logged as.
class _SetRow {
  int reps;
  double? kg;
  _SetRow(this.reps, this.kg);
  _SetRow copy() => _SetRow(reps, kg);
}
