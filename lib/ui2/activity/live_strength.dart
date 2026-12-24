part of 'live.dart';

// ══════════════ STRENGTH — everything here is typed ══════════════
//
// The session runs in four phases, each with its own ring (live_strength_parts
// .dart): WARMUP until the first set starts, ACTIVE while a set is lifted, REST
// between sets and COOLDOWN after the last. The bottom button moves it on:
// START FIRST SET, END SET, START SET (again and again), END WORKOUT. The
// EXERCISES tab is the same session as a list: every exercise a card, every
// set a row to type into and tick off when it is done (a tick taken back
// un-logs it), or swipe left to delete. The live notification shows the set
// the session is on with a Complete Set button that works over the lock
// screen ([LiveActivity.strengthSet]).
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

  /// Each exercise card, so the list can bring one to its middle.
  final _cardKeys = <String, GlobalKey>{};

  /// The planned rows per exercise, editable until logged.
  final _rows = <String, List<_SetRow>>{};

  /// A lift's alternatives, keyed by the one on the plan now (see
  /// [PlannedExercise.options]).
  final _options = <String, List<String>>{};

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
    // Kept past this screen: the notification's sets are built off the draft
    // while it is shut, and they carry last week's numbers too.
    weekAgoSets
      ..clear()
      ..addAll({
        for (final e in widget.history.entries)
          if (e.value.weekAgo.isNotEmpty) e.key: e.value.weekAgo,
      });
    _restore();
    if (plan.isNotEmpty) _open.add(plan[index]);
    // Every exercise's rows go on the draft at once, so the notification's
    // Complete Set can log a set while this screen is closed.
    for (final k in plan) {
      _rowsFor(k);
    }
    if (plan.isNotEmpty) _persistRows();
    LiveActivity.onCompleteSet = _completeCurrent;
    LiveActivity.onAdjustSet = _adjustCurrent;
  }

  @override
  void dispose() {
    // Minimised: the session lives on the draft, and so does Complete Set.
    final bank = widget.onSets;
    if (LiveActivity.onCompleteSet == _completeCurrent) {
      LiveActivity.onCompleteSet = () => completeStrengthSetInDraft(bank);
      LiveActivity.onAdjustSet = adjustStrengthSetInDraft;
    }
    super.dispose();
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
    final opts = draft.data['options'];
    if (opts is Map) {
      for (final e in opts.entries) {
        final v = e.value;
        if (e.key is String && v is List) {
          final list = [for (final o in v) if (o is String) o];
          if (list.length > 1) _options[e.key as String] = list;
        }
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
          kind: SetKind.of(e['kind']),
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
          'kind': logged[i].kind.name,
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
    _notice();
  }

  /// The set the session is on, for the notification: the one being lifted,
  /// else the next one; none when every set is done.
  void _notice() {
    final s = _active ?? _next();
    if (s == null) {
      LiveActivity.strengthSet(null);
      return;
    }
    final rows = _rowsFor(s.key);
    final row = s.row < rows.length ? rows[s.row] : null;
    LiveActivity.strengthSet(strengthNotice(
      s.key,
      row: s.row,
      of: _rowCount(s.key),
      reps: row?.reps,
      kg: row?.kg,
    ));
  }

  /// The tick on the notification: the set the session is on is done.
  void _completeCurrent() {
    if (!mounted) return;
    final a = _active;
    if (a != null) {
      _endSet();
      return;
    }
    final n = _next();
    if (n != null) _check(n.key, n.row);
  }

  /// The card's − and +: the set it is on is now [reps] at [kg].
  void _adjustCurrent(int reps, double? kg) {
    if (!mounted) return;
    final s = _active ?? _next();
    if (s == null) return;
    final rows = _rowsFor(s.key);
    if (s.row >= rows.length) return;
    setState(() {
      rows[s.row]
        ..reps = reps
        ..kg = kg;
      _edit = null;
    });
    _persistRows();
  }

  void _setPhase(StrengthPhase p) {
    _phase = p;
    _phaseAt = DateTime.now();
  }

  String get key => plan[index];
  StrengthLog get log => StrengthLog(logged);

  // ── adding exercises ─────────────────────────────────────────────────────

  /// The full picker: tick several lifts at once, join some into a superset,
  /// ADD hands them all back.
  Future<void> addExercise() async {
    final used = {..._groups.values};
    final first = (used.isEmpty ? 0 : used.reduce(math.max)) + 1;
    final picked = await pickStrengthExercises(context, firstId: first);
    if (!mounted || picked == null || picked.isEmpty) return;
    setState(() {
      for (final e in picked) {
        if (plan.contains(e.key)) continue;
        plan.add(e.key);
        if (e.group != null) _groups[e.key] = e.group!;
        _rowsFor(e.key);
      }
      final k = picked.first.key;
      index = plan.indexOf(k);
      _open.add(k);
      _wake();
    });
    LiveDraft.current?.put('groups', Map<String, int>.of(_groups));
    _persistRows();
    _persistPlan();
  }

  /// More to do after the cool-down began: back to resting between sets.
  void _wake() {
    if (_phase == StrengthPhase.cooldown && _next() != null) {
      _setPhase(StrengthPhase.rest);
    }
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

  /// A built workout's plan, else the reference session set by set, else last
  /// time's set three times, else three sets of 8 with no weight: a load
  /// nobody typed must never be banked as lifted.
  List<_SetRow> _rowsFor(String k) => _rows.putIfAbsent(k, () {
        final all = LiveDraft.current?.data['planned'];
        final list = all is Map ? all[k] : null;
        if (list is List && list.isNotEmpty) {
          return [
            for (final e in list)
              if (e is Map)
                _SetRow((e['reps'] as num?)?.toInt() ?? 8,
                    (e['kg'] as num?)?.toDouble(),
                    SetKind.of(e['kind'])),
          ];
        }
        final ref = widget.history[k]?.reference ?? const <LoggedSet>[];
        if (ref.isNotEmpty) {
          return [for (final s in ref) _SetRow(s.reps, s.loadKg, s.kind)];
        }
        final prev = widget.history[k]?.previous;
        return [
          for (var i = 0; i < 3; i++) _SetRow(prev?.reps ?? 8, prev?.loadKg),
        ];
      });

  int _rowCount(String k) => math.max(_rowsFor(k).length, _done(k));

  void _persistRows() {
    final all = LiveDraft.current?.data['planned'];
    LiveDraft.current?.put('planned', {
      if (all is Map) ...all,
      for (final e in _rows.entries)
        e.key: [
          for (final r in e.value)
            {'reps': r.reps, 'kg': r.kg, 'kind': r.kind.name},
        ],
    });
    _notice();
  }

  /// The order the sets are lifted in: an exercise's rows one after another,
  /// and a superset's exercises taking turns round by round.
  List<({String key, int row})> _sequence() =>
      strengthSequence(plan, _groups, _rowCount);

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
    // No start/end per set any more: the button ticks off the next set, as
    // the notification's Complete Set does, and ends the workout once every
    // set is done. (A set still open from an older draft is ended.)
    if (_active != null) {
      _endSet();
      return;
    }
    final n = _next();
    if (n == null) {
      _endWorkout();
    } else {
      _check(n.key, n.row);
    }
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
          at: now,
          kind: r.kind));
      _loggedRow.add(a.row);
      _active = null;
      _setStartedAt = null;
      _setPhase(
          _next() == null ? StrengthPhase.cooldown : StrengthPhase.rest);
    });
    _persistRows();
    _persist();
    _feelPr();
    _advanceIfDone(a.key);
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

  /// A row's tick: the set is done now. The set being lifted ends; any other
  /// row is logged as it stands, and a set in progress elsewhere keeps going.
  void _check(String k, int r) {
    if (_active?.key == k && _active?.row == r) {
      _endSet();
      return;
    }
    if (_loggedAt(k, r) >= 0) return;
    final rows = _rowsFor(k);
    while (r >= rows.length) {
      rows.add(rows.isEmpty ? _SetRow(8, null) : rows.last.copy());
    }
    final row = rows[r];
    HapticFeedback.mediumImpact();
    final now = DateTime.now();
    final prior = logged.isEmpty ? null : logged.last.at;
    setState(() {
      _edit = null;
      logged.add(LoggedSet(k, row.reps,
          loadKg: row.kg,
          restSec: prior == null ? null : now.difference(prior).inSeconds,
          at: now,
          kind: row.kind));
      _loggedRow.add(r);
      index = plan.indexOf(k);
      if (_active == null) {
        _setPhase(
            _next() == null ? StrengthPhase.cooldown : StrengthPhase.rest);
      }
    });
    _persistRows();
    _persist();
    _feelPr();
    _advanceIfDone(k);
  }

  /// Every set of [k] ticked: its table folds away, the next exercise with a
  /// set to do opens, and the list brings that card to its middle.
  void _advanceIfDone(String k) {
    if (_done(k) < _rowCount(k)) return;
    final n = _next();
    setState(() {
      _open.remove(k);
      if (n != null) {
        _open.add(n.key);
        index = plan.indexOf(n.key);
      }
    });
    if (n == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _cardKeys[n.key]?.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(ctx,
          alignment: .5,
          duration: motion(ctx, Motion.base),
          curve: Curves.easeOutCubic);
    });
  }

  /// A ticked row's tick, taken back: the set is no longer logged.
  void _uncheck(String k, int r) {
    final i = _loggedAt(k, r);
    if (i < 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      logged.removeAt(i);
      _loggedRow.removeAt(i);
      if (_active == null) {
        if (logged.isEmpty) {
          _setPhase(StrengthPhase.warmup);
          _phaseAt = LiveDraft.current?.startedAt ?? _phaseAt;
        } else if (_phase == StrengthPhase.cooldown) {
          _setPhase(StrengthPhase.rest);
        }
      }
    });
    _persist();
  }

  /// A row swiped away: its plan, and its logged set if it had one, go; the
  /// rows under it move up one.
  void _deleteRow(String k, int r) {
    final rows = _rowsFor(k);
    setState(() {
      _edit = null;
      if (r < rows.length) rows.removeAt(r);
      final i = _loggedAt(k, r);
      if (i >= 0) {
        logged.removeAt(i);
        _loggedRow.removeAt(i);
      }
      for (var j = 0; j < logged.length; j++) {
        if (logged[j].exerciseKey == k && _loggedRow[j] > r) _loggedRow[j]--;
      }
      final a = _active;
      if (a != null && a.key == k) {
        if (a.row == r) {
          _active = null;
          _setStartedAt = null;
          _setPhase(logged.isEmpty ? StrengthPhase.warmup : StrengthPhase.rest);
        } else if (a.row > r) {
          _active = (key: k, row: a.row - 1);
        }
      }
      if (_active == null &&
          _phase == StrengthPhase.rest &&
          _next() == null) {
        _setPhase(StrengthPhase.cooldown);
      }
    });
    _persistRows();
    _persist();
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
              group: _groups[k], options: _options[k] ?? const []),
      ];

  /// Today it is [to], not [from]: a swipe between alternatives. Only before
  /// a set of [from] is logged; the rows start from [to]'s own last session.
  void _swap(String from, String to) {
    if (from == to || plan.contains(to) || _done(from) > 0) return;
    if (_active?.key == from) return;
    HapticFeedback.selectionClick();
    setState(() {
      plan[plan.indexOf(from)] = to;
      final g = _groups.remove(from);
      if (g != null) _groups[to] = g;
      final o = _options.remove(from);
      if (o != null) _options[to] = o;
      _rows.remove(from);
      if (_open.remove(from)) _open.add(to);
      final ck = _cardKeys.remove(from);
      if (ck != null) _cardKeys[to] = ck;
      _rowsFor(to);
    });
    LiveDraft.current?.put('options', Map<String, List<String>>.of(_options));
    LiveDraft.current?.put('groups', Map<String, int>.of(_groups));
    _persistRows();
    _persistPlan();
  }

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

  /// The card's bin: asks first, then takes the exercise off the session.
  Future<void> _askRemoveExercise(String k, String name) async {
    final ok = await showCardDialog<bool>(
      context,
      builder: (d) => CardDialog(
        title: 'Delete exercise',
        body: 'Take $name and its sets off this workout?',
        actions: [
          CardButton('Delete', onTap: () => Navigator.of(d).pop(true)),
          CardButton('Cancel',
              outline: true, onTap: () => Navigator.of(d).pop(false)),
        ],
      ),
    );
    if (ok == true && mounted) _removeExercise(k);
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
          loadKg: row.kg,
          rpe: old.rpe,
          restSec: old.restSec,
          at: old.at,
          kind: row.kind);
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
        body: 'Edit your workout in real time. Tick a set off when it is '
            'done, or swipe it left to delete it.',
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
        : (_active != null || _next() != null)
            ? 'Complete set'
            : 'End workout';
    return Padding(
      padding: EdgeInsets.fromLTRB(
          S.x10 - 1, S.x3, S.x10 - 1, MediaQuery.paddingOf(c).bottom),
      child: SwButton(label, rim: p.ink, onTap: _primary),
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
                      // Opaque: the two bars are 2 px tall, and a finger
                      // that lands between them would otherwise miss.
                      child: const ColoredBox(
                        color: Colors.transparent,
                        child: SizedBox(
                            width: S.x10,
                            height: S.x6,
                            child: Center(child: SwHandle())),
                      ),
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
    Widget headFor(String k) {
    final d = exerciseByKey(k);
    final name = d?.labelFor(Localizations.localeOf(c).languageCode) ?? k;
    return Pressable(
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
              // Opaque: the two bars are 2 px tall, and a finger that lands
              // between them used to fall through to the card's tap.
              child: const ColoredBox(
                color: Colors.transparent,
                child: SizedBox(
                    width: S.x12,
                    height: S.x12,
                    child: Center(child: SwHandle())),
              ),
            )
          else
            const SizedBox(width: S.x12),
        ]),
      ),
    );
    }

    final options = _options[k] ?? const <String>[];
    final Widget head = options.length < 2
        ? headFor(k)
        : SwAltSwipe(
            key: ValueKey('alt-$k'),
            options: options,
            current: k,
            // The tile plus padding, with room for a name on two lines.
            height: 46 + S.x2 * 2 + S.x2,
            enabled: done == 0 && _active?.key != k,
            build: headFor,
            onPick: (to) => _swap(k, to),
          );
    Widget header(String t, int flex) => Expanded(
          flex: flex,
          child: Text(t, style: F.stTag.copyWith(color: p.ink2, letterSpacing: 1)),
        );
    return ClipRRect(
      key: _cardKeys.putIfAbsent(k, GlobalKey.new),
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
                    ..._referenceLine(c, k),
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
                      SwipeToDelete(
                        key: ValueKey('row-$k-$r-$count'),
                        label: 'Delete set ${r + 1}',
                        onDelete: () => _deleteRow(k, r),
                        child: _setRow(
                            c, k, r, r < rows.length ? rows[r] : null),
                      ),
                    const SizedBox(height: S.x1),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: S.x4),
                      child: Row(children: [
                        Expanded(child: _addSetButton(c, () => _addRow(k))),
                        if (done == 0 && plan.length > 1) ...[
                          const SizedBox(width: S.x2),
                          Pressable(
                            semanticLabel: 'Delete exercise',
                            onTap: () => _askRemoveExercise(k, name),
                            child: SizedBox.square(
                              dimension: S.x10,
                              child: Icon(LucideIcons.trash2,
                                  size: I.md, color: p.ink3),
                            ),
                          ),
                        ],
                      ]),
                    ),
                  ]),
            ),
        ]),
      ),
    );
  }

  static const _kNum = 55.0, _kPlay = 66.0;

  /// What this exercise was last week (or, if it was not trained that day,
  /// last time), set by set, over its table:
  /// "LAST WEEK  80 × 8 · 82.5 × 7 · 80 × 8". Nothing when it is new.
  List<Widget> _referenceLine(BuildContext c, String k) {
    final h = widget.history[k];
    final sets = h?.reference ?? const <LoggedSet>[];
    if (sets.isEmpty) return const [];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final at = sets.first.at;
    final label = h!.weekAgo.isNotEmpty
        ? 'Last week'
        : 'Last time, ${at.day} ${months[at.month - 1]}';
    final p = P.of(c);
    final u = unitsOf(c);
    String one(LoggedSet s) => s.loadKg == null
        ? '${s.reps}'
        : '${_fmt(s.loadKg!, u)} × ${s.reps}';
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(S.x6, S.x4, S.x4, 0),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
                text: '${label.toUpperCase()}  ',
                style: F.stTag.copyWith(color: p.ink3)),
            TextSpan(
                text: [for (final s in sets) one(s)].join('  ·  '),
                style: F.stNote.copyWith(color: p.ink2)),
          ]),
          semanticsLabel:
              '$label: ${[for (final s in sets) one(s)].join(', ')}',
        ),
      ),
    ];
  }

  /// SET · REPS · WEIGHT · ✓: the set being lifted is outlined; a done one is
  /// tinted with its tick filled, and tapping the tick takes it back.
  /// Whether logged set [i] beat this lift's best estimated one-rep max:
  /// the history's best and every earlier set of this session. A lift never
  /// logged before has nothing to beat, so its first set is no record.
  bool _isPr(int i) {
    final s = logged[i];
    final v = recordOneRepMax(s);
    if (v == null) return false;
    final h = widget.history[s.exerciseKey];
    double? before;
    void take(double? x) {
      if (x != null && (before == null || x > before!)) before = x;
    }

    if (h?.best != null) take(recordOneRepMax(h!.best!));
    if (h?.previous != null) take(recordOneRepMax(h!.previous!));
    for (var j = 0; j < i; j++) {
      if (logged[j].exerciseKey == s.exerciseKey) {
        take(recordOneRepMax(logged[j]));
      }
    }
    return before != null && v > before! + .01;
  }

  /// A record is felt as well as seen.
  void _feelPr() {
    if (logged.isNotEmpty && _isPr(logged.length - 1)) {
      HapticFeedback.heavyImpact();
    }
  }

  /// The set number's menu: what this set is for.
  void _pickKind(String k, int r) {
    final rows = _rowsFor(k);
    if (r >= rows.length) return;
    AppSheet.open<void>(
      context,
      bare: true,
      builder: (sheet) => IconActionSheet(actions: [
        for (final kind in SetKind.values)
          (
            _kindIcon(kind),
            kind.label,
            () {
              Navigator.of(sheet).pop();
              setState(() => rows[r].kind = kind);
              final i = _loggedAt(k, r);
              if (i >= 0) {
                final o = logged[i];
                logged[i] = LoggedSet(o.exerciseKey, o.reps,
                    loadKg: o.loadKg,
                    rpe: o.rpe,
                    restSec: o.restSec,
                    at: o.at,
                    kind: kind);
                _persist();
              }
              _persistRows();
            },
          ),
      ]),
    );
  }

  static IconData _kindIcon(SetKind k) => switch (k) {
        SetKind.working => LucideIcons.dumbbell,
        SetKind.warmup => LucideIcons.flame,
        SetKind.drop => LucideIcons.trendingDown,
        SetKind.failure => LucideIcons.zap,
      };

  static Color _kindColor(SetKind k) => switch (k) {
        SetKind.working => C.white,
        SetKind.warmup => C.amber,
        SetKind.drop => C.dialStrain,
        SetKind.failure => C.rose,
      };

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

    final pr = isDone && _isPr(li);
    final kind = row?.kind ?? SetKind.working;
    final trailing = Pressable(
      semanticLabel: pr
          ? 'Set ${r + 1} done, a new record, undo'
          : isDone
              ? 'Set ${r + 1} done, undo'
              : 'Complete set ${r + 1}',
      onTap: () => isDone ? _uncheck(k, r) : _check(k, r),
      child: AnimatedContainer(
        duration: motion(c, Motion.fast),
        width: S.x8 + S.x1,
        height: S.x8 + S.x1,
        decoration: BoxDecoration(
          color: pr
              ? C.amber
              : isDone
                  ? C.setDoneTick
                  : p.ink.withValues(alpha: .1),
          borderRadius: R.rSm,
          border: running && !isDone
              ? Border.all(color: C.optimal, width: 1.5)
              : null,
        ),
        // A record pops in: the trophy springs up past its size and
        // settles, once, when the set that made it is ticked.
        child: pr
            ? TweenAnimationBuilder<double>(
                key: ValueKey('pr-$k-$r'),
                tween: Tween(begin: .4, end: 1),
                duration: motion(c, Motion.hero),
                curve: Ease.emphasized,
                builder: (c, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Icon(LucideIcons.trophy, size: I.md, color: C.char),
              )
            : Icon(LucideIcons.check,
                size: I.md, color: isDone ? p.ink : p.ink3),
      ),
    );
    // A working set shows its number among the sets that count; any other
    // shows its letter in its colour. Tap to change it.
    final rows = _rowsFor(k);
    var shown = 0;
    for (var i = 0; i <= r && i < rows.length; i++) {
      if (rows[i].kind != SetKind.warmup) shown++;
    }
    final number = Pressable(
      semanticLabel: 'Set ${r + 1}, ${kind.label}. Change set type',
      onTap: row == null ? null : () => _pickKind(k, r),
      child: SizedBox(
        width: _kNum,
        height: S.x10,
        child: Center(
          child: AnimatedSwitcher(
            duration: motion(c, Motion.base),
            transitionBuilder: (w, a) => ScaleTransition(
                scale: a, child: FadeTransition(opacity: a, child: w)),
            child: Text(
              kind.letter ?? '$shown',
              key: ValueKey('${kind.name}-$shown'),
              textAlign: TextAlign.center,
              style: F.swField.copyWith(
                  color: kind == SetKind.working
                      ? p.ink2
                      : _kindColor(kind),
                  fontWeight:
                      kind == SetKind.working ? null : FontWeight.w800),
            ),
          ),
        ),
      ),
    );
    return Container(
      height: S.x10 + S.x1,
      margin: const EdgeInsets.only(bottom: S.x2 + S.hair),
      decoration: BoxDecoration(
        // A done set keeps its row as it was: only the tick box turns green.
        color: isDone
            ? null
            : running
                ? C.optimal.withValues(alpha: .08)
                : null,
        borderRadius: R.rSm,
        border: running ? Border.all(color: C.optimal, width: 1.5) : null,
      ),
      child: Row(children: [
        number,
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

  /// The full-width + Add Set under a card's rows.
  Widget _addSetButton(BuildContext c, VoidCallback f) {
    final p = P.of(c);
    return Pressable(
      semanticLabel: 'Add set',
      onTap: f,
      child: Container(
        height: S.x10 + S.x1,
        decoration: BoxDecoration(
            color: p.ink.withValues(alpha: .1), borderRadius: R.rSm),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(LucideIcons.plus, size: I.md, color: p.ink),
          const SizedBox(width: S.x2),
          Text('Add Set', style: F.stRow.copyWith(color: p.ink)),
        ]),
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
  SetKind kind;
  _SetRow(this.reps, this.kg, [this.kind = SetKind.working]);

  /// The next row after this one: the same numbers, and a working set
  /// after a warm-up (the warm-ups are over once a row is added past them).
  _SetRow copy() =>
      _SetRow(reps, kg, kind == SetKind.warmup ? SetKind.working : kind);
}

/// The order a session's sets are lifted in: an exercise's rows one after
/// another, a superset's exercises taking turns round by round. Shared by the
/// screen and by Complete Set on the notification while the screen is shut.
List<({String key, int row})> strengthSequence(List<String> plan,
    Map<String, int> groups, int Function(String key) rowCount) {
  final out = <({String key, int row})>[];
  var i = 0;
  while (i < plan.length) {
    final g = groups[plan[i]];
    var j = i + 1;
    if (g != null) {
      while (j < plan.length && groups[plan[j]] == g) {
        j++;
      }
    }
    if (j - i > 1) {
      var most = 0;
      for (var n = i; n < j; n++) {
        most = math.max(most, rowCount(plan[n]));
      }
      for (var r = 0; r < most; r++) {
        for (var n = i; n < j; n++) {
          if (r < rowCount(plan[n])) out.add((key: plan[n], row: r));
        }
      }
    } else {
      for (var r = 0; r < rowCount(plan[i]); r++) {
        out.add((key: plan[i], row: r));
      }
    }
    i = j;
  }
  return out;
}

/// What the notification says about a set: the exercise, "Set 1/4 – 40 kg ×
/// 3 reps", and its picture. The load is in the app's unit, as typed.
/// Each exercise's sets from the same weekday a week ago, for the session
/// running now. Set when its screen opens.
final weekAgoSets = <String, List<LoggedSet>>{};

/// "80 kg × 8 reps", "8 reps", "176 lb × 5 reps".
String setWords(int? reps, double? kg, {required bool imperial}) {
  String? load;
  if (kg != null) {
    final v = imperial
        ? (kg / 0.45359237).round().toString()
        : (kg == kg.roundToDouble() ? '${kg.round()}' : kg.toStringAsFixed(1));
    load = '$v ${imperial ? 'lb' : 'kg'}';
  }
  final r = reps == null ? null : '$reps ${reps == 1 ? 'rep' : 'reps'}';
  return [?load, ?r].join(' × ');
}

/// The same set a week ago, for the card: "Last week 80 kg × 8 reps".
String? weekAgoRef(String key, int row, {required bool imperial}) {
  final sets = weekAgoSets[key];
  if (sets == null || row >= sets.length) return null;
  final s = sets[row];
  return 'Last week ${setWords(s.reps, s.loadKg, imperial: imperial)}';
}

StrengthNotice strengthNotice(String key,
    {required int row, required int of, int? reps, double? kg}) {
  final d = exerciseByKey(key);
  final imperial = Prefs.getString('units_system', '') == 'imperial';
  final what = setWords(reps, kg, imperial: imperial);
  return (
    name: d?.label ?? key,
    line: 'Set ${row + 1}/$of${what.isEmpty ? '' : ' – $what'}',
    image: d == null ? null : photoOf(d)?.imagePath(0),
    set: 'Set ${row + 1}/$of',
    reps: reps ?? 0,
    kg: kg,
    imperial: imperial,
    ref: weekAgoRef(key, row, imperial: imperial),
  );
}

/// The set the card is on, read off the draft: the one being lifted, else
/// the next one not yet logged. With the draft's own plan, rows and log, so
/// the card works with the session screen shut.
({
  ({String key, int row})? target,
  Map planned,
  List<Map<String, Object?>> sets,
  List<String> plan,
  int Function(String) count,
  ({String key, int row})? Function() next,
}) _draftView(LiveDraft d) {
  final plan = [
    for (final v in (d.data['exercise_plan'] as List?) ?? const [])
      if (v is String) v,
  ];
  final groups = <String, int>{
    if (d.data['groups'] case final Map g)
      for (final e in g.entries)
        if (e.key is String && e.value is num) e.key as String: (e.value as num).toInt(),
  };
  final planned = d.data['planned'] is Map ? d.data['planned'] as Map : const {};
  final sets = [
    for (final e in (d.data['sets'] as List?) ?? const [])
      if (e is Map) Map<String, Object?>.from(e),
  ];
  int rowCount(String k) => planned[k] is List ? (planned[k] as List).length : 0;
  int done(String k) => sets.where((e) => e['k'] == k).length;
  int count(String k) => math.max(rowCount(k), done(k));
  bool isLogged(String k, int r) => sets.any(
      (e) => e['k'] == k && (e['row'] as num?)?.toInt() == r);
  ({String key, int row})? next() {
    for (final s in strengthSequence(plan, groups, count)) {
      if (!isLogged(s.key, s.row)) return s;
    }
    return null;
  }

  ({String key, int row})? target;
  final act = d.data['active'];
  if (act is Map && act['k'] is String && act['row'] is num) {
    target = (key: act['k'] as String, row: (act['row'] as num).toInt());
  }
  target ??= next();
  if (target != null && isLogged(target.key, target.row)) target = null;
  return (
    target: target,
    planned: planned,
    sets: sets,
    plan: plan,
    count: count,
    next: next,
  );
}

/// The card's − and + with the session screen shut: the planned row of the
/// set it is on becomes [reps] at [kg] on the draft, and the card follows.
void adjustStrengthSetInDraft(int reps, double? kg) {
  final d = LiveDraft.current;
  if (d == null) return;
  final v = _draftView(d);
  final t = v.target;
  if (t == null) return;
  final rows = [
    for (final r in (v.planned[t.key] is List ? v.planned[t.key] as List : const []))
      if (r is Map) Map<String, Object?>.from(r),
  ];
  while (rows.length <= t.row) {
    rows.add({'reps': reps, 'kg': kg});
  }
  rows[t.row] = {...rows[t.row], 'reps': reps, 'kg': kg};
  d.put('planned', {...v.planned, t.key: rows});
  LiveActivity.strengthSet(strengthNotice(t.key,
      row: t.row, of: v.count(t.key), reps: reps, kg: kg));
}

/// Complete Set from the notification while the session screen is shut: the
/// set being lifted, else the next one, is logged on the draft, which is what
/// the screen reads back when it opens. [bank] writes the log through to the
/// open session, as the screen does on every set.
void completeStrengthSetInDraft(void Function(List<LoggedSet>)? bank) {
  final d = LiveDraft.current;
  if (d == null) return;
  final v = _draftView(d);
  final plan = v.plan, planned = v.planned, sets = v.sets, count = v.count;
  final next = v.next;
  List<Map> rowsOf(String k) => [
        for (final r in (planned[k] is List ? planned[k] as List : const []))
          if (r is Map) r,
      ];
  final target = v.target;
  if (target == null) return;
  final rows = rowsOf(target.key);
  final row = target.row < rows.length
      ? rows[target.row]
      : (rows.isEmpty ? null : rows.last);
  final now = DateTime.now();
  final prior = sets.isEmpty ? null : (sets.last['at'] as num?)?.toInt();
  final reps = (row?['reps'] as num?)?.toInt() ?? 8;
  final kg = (row?['kg'] as num?)?.toDouble();
  sets.add({
    'k': target.key,
    'row': target.row,
    'reps': reps,
    'kg': kg,
    'rpe': null,
    'rest': prior == null ? null : (now.millisecondsSinceEpoch - prior) ~/ 1000,
    'at': now.millisecondsSinceEpoch,
    'kind': row?['kind'] ?? SetKind.working.name,
  });
  HapticFeedback.mediumImpact();
  final after = next();
  d.put('sets', sets);
  d.put('active', null);
  d.put('set_at', null);
  d.put('phase', after == null ? StrengthPhase.cooldown.name : StrengthPhase.rest.name);
  d.put('phase_at', now.millisecondsSinceEpoch);
  d.put('exercise_index', math.max(0, plan.indexOf(target.key)));
  bank?.call([
    for (final e in sets)
      LoggedSet(e['k']! as String, (e['reps'] as num?)?.toInt() ?? 0,
          loadKg: (e['kg'] as num?)?.toDouble(),
          rpe: (e['rpe'] as num?)?.toInt(),
          restSec: (e['rest'] as num?)?.toInt(),
          at: DateTime.fromMillisecondsSinceEpoch(
              (e['at'] as num?)?.toInt() ?? 0),
          kind: SetKind.of(e['kind'])),
  ]);
  if (after == null) {
    LiveActivity.strengthSet(null);
  } else {
    final ar = rowsOf(after.key);
    final a = after.row < ar.length ? ar[after.row] : null;
    LiveActivity.strengthSet(strengthNotice(after.key,
        row: after.row,
        of: count(after.key),
        reps: (a?['reps'] as num?)?.toInt(),
        kg: (a?['kg'] as num?)?.toDouble()));
  }
}
