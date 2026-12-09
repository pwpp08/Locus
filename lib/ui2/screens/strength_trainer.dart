// THE STRENGTH TRAINER: three tabs under a cross, a title and an (i).
//
//   PROGRESS     total volume load (Σ reps × load) over a month or six, and the
//                personal records: pulled from the sets the person logged,
//                added or changed by hand. A record opens its progress chart.
//   MY WORKOUTS  build one (by hand or from notes with the person's own AI
//                key), open it, start it.
//   LIBRARY      ready-made routines to open and start.
//
// The first open shows the welcome (strength_intro.dart); the first look at
// Progress shows one coach mark. Everything on Progress is derived on read
// from `strength_set` and the records typed by hand (compute/strength_stats
// .dart); nothing is estimated.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../compute/strength_stats.dart';
import '../../data/day_label.dart';
import '../../data/strength_store.dart';
import '../../l10n/app_localizations.dart';
import '../../state/prefs.dart';
import '../../state/app_state.dart';
import '../activity/catalogue.dart';
import '../activity/exercise_image.dart';
import '../activity/live.dart';
import '../ui2.dart';
import 'home_screen.dart' show monthShortName, repoOf, weekdayShortName;
import 'strength_info.dart';
import 'strength_intro.dart';
import 'strength_library.dart';
import 'strength_record.dart';
import 'strength_start.dart' show startStrengthWorkout;
import 'strength_art.dart';
import 'strength_workout.dart';
import 'workout_screen.dart' show activityHost, loadSetHistory;

/// Starts a strength session now: the same live session as any other start,
/// with the exercises (and the sets planned for them) already on its list.
/// False when one is already running or it would not start.
Future<bool> startStrengthSession(BuildContext c,
    {List<PlannedExercise> plan = const [],
    String? name,
    String? workoutId}) async {
  final AppState app;
  try {
    app = c.read<AppState>();
  } catch (_) {
    return false;
  }
  final a = activityByName('Weightlifting');
  if (a == null || app.activeWorkout != null) return false;
  final nav = Navigator.of(c);
  final repo = repoOf(c);
  double? weight;
  try {
    weight = ((await repo?.getProfile())?['weight_kg'] as num?)?.toDouble();
  } catch (_) {}
  final history = await loadSetHistory();
  app.startWorkout(type: a.typeKey, trackRoute: false);
  if (app.activeWorkout == null) return false;
  LiveDraft.begin(a, weightKg: weight);
  if (name != null) LiveDraft.current?.put('workout_name', name);
  if (workoutId != null) LiveDraft.current?.put('routine_id', workoutId);
  if (plan.isNotEmpty) {
    LiveDraft.current?.put('groups', {
      for (final e in plan)
        if (e.group != null) e.key: e.group,
    });
    LiveDraft.current?.put('exercise_plan', [for (final e in plan) e.key]);
    LiveDraft.current?.put('planned', {
      for (final e in plan)
        e.key: [for (final s in e.sets) {'reps': s.reps, 'kg': s.kg}],
    });
  }
  await nav.push(MaterialPageRoute<void>(
    builder: (_) => liveFor(a,
        weightKg: weight, host: activityHost(app, history: history)),
  ));
  return true;
}

/// "1,846": a whole number of kilograms with its thousands marked.
String groupedKg(double v) {
  final s = v.round().toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}


class StrengthTrainerScreen extends StatefulWidget {
  /// 0 Progress, 1 My workouts, 2 Library.
  final int tab;

  /// Whether hosted as a tab in the AppShell bar (clears nav bar, hides X close button).
  final bool tabMode;

  /// Whether the welcome and the coach mark may show. Null: they do unless the
  /// data was handed in (a test).
  final bool? guides;

  /// Handed in by a test; read from the store when null.
  final ({List<LoggedRow> rows, List<TypedRecord> typed, List<StrengthWorkout> workouts})?
      data;
  const StrengthTrainerScreen(
      {super.key, this.tab = 0, this.data, this.tabMode = false, this.guides});

  @override
  State<StrengthTrainerScreen> createState() => _StrengthTrainerScreenState();
}

const _markKey = 'strength_coach_mark_seen';

class _StrengthTrainerScreenState extends State<StrengthTrainerScreen> {
  late int _tab = widget.tab;
  List<LoggedRow> _rows = const [];
  List<TypedRecord> _typed = const [];
  List<StrengthWorkout> _workouts = const [];
  bool _loaded = false;

  bool get _guides => widget.guides ?? widget.data == null;

  /// The coach mark over Progress, until it is dismissed once.
  late bool _mark = _guides && !Prefs.getBool(_markKey, false);

  /// The app's session, watched so a workout that ends — finished here, from
  /// the minimised bar, or from My Workouts — reloads Progress. This screen
  /// read the store once and kept showing the volume and records from before
  /// the session, which read as the session never being counted.
  AppState? _app;
  bool _wasLive = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AppState? app;
    try {
      app = context.read<AppState>();
    } catch (_) {}
    if (identical(app, _app)) return;
    _app?.removeListener(_onApp);
    _app = app;
    _wasLive = app?.activeWorkout != null;
    app?.addListener(_onApp);
  }

  void _onApp() {
    final live = _app?.activeWorkout != null;
    if (_wasLive && !live) _load();
    _wasLive = live;
  }

  @override
  void dispose() {
    _app?.removeListener(_onApp);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    if (d != null) {
      _rows = d.rows;
      _typed = d.typed;
      _workouts = d.workouts;
      _loaded = true;
    } else {
      _load();
    }
    if (_guides && !strengthIntroSeen()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => const StrengthIntroScreen()));
      });
    }
  }

  Future<void> _load() async {
    if (widget.data != null) return;
    try {
      final rows = await StrengthStore.loggedRows();
      final typed = await StrengthStore.typedRecords();
      final workouts = await StrengthStore.workouts();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _typed = typed;
        _workouts = workouts;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  void _info() => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const StrengthInfoScreen()));

  void _gotIt() {
    Prefs.setBool(_markKey, true);
    setState(() => _mark = false);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, .6],
            colors: [p.bgTop, p.bg],
          ),
        ),
        child: SafeArea(
          child: Stack(children: [
            Column(children: [
              // ── the header ──
              SizedBox(
                height: S.x12,
                child: Row(children: [
                  if (widget.tabMode)
                    const SizedBox(width: S.x16 + S.x3)
                  else
                    Pressable(
                      onTap: () => Navigator.of(c).maybePop(),
                      semanticLabel: 'Close',
                      child: SizedBox(
                        width: S.x16 + S.x3,
                        height: S.x12,
                        child: Icon(LucideIcons.x, size: I.xl, color: p.ink),
                      ),
                    ),
                  Expanded(
                    child: Center(
                      child: Semantics(
                        header: true,
                        child: Text('STRENGTH TRAINER',
                            style: F.stTitle.copyWith(color: p.ink)),
                      ),
                    ),
                  ),
                  Pressable(
                    onTap: _info,
                    semanticLabel: 'About the strength trainer',
                    child: SizedBox(
                      width: S.x16 + S.x3,
                      height: S.x12,
                      child: Center(
                        child: Container(
                          width: S.x6 + S.x1,
                          height: S.x6 + S.x1,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: p.ink, width: 1.5),
                          ),
                          child: Text('i',
                              style: F.head.copyWith(
                                  color: p.ink,
                                  fontWeight: FontWeight.w800,
                                  height: 1)),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: S.x5 + S.half / 2),
              // ── the tabs ──
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.gutter),
                child: Row(children: [
                  _tabLabel(p, 'PROGRESS', 0),
                  const SizedBox(width: S.x6 + S.x1),
                  _tabLabel(p, 'MY WORKOUTS', 1),
                  const SizedBox(width: S.x6 + S.x1),
                  _tabLabel(p, 'LIBRARY', 2),
                ]),
              ),
              Expanded(
                child: !_loaded
                    ? const Center(child: CircularProgressIndicator())
                    : switch (_tab) {
                        0 => _ProgressTab(
                            rows: _rows,
                            typed: _typed,
                            onChanged: _load,
                            tabMode: widget.tabMode),
                        1 => _WorkoutsTab(
                            workouts: _workouts,
                            onChanged: _load,
                            tabMode: widget.tabMode),
                        _ => StrengthLibraryTab(tabMode: widget.tabMode),
                      },
              ),
            ]),
            if (_mark && _tab == 0 && _loaded) _CoachMark(onDone: _gotIt),
          ]),
        ),
      ),
    );
  }

  Widget _tabLabel(P p, String label, int i) => Pressable(
        onTap: () => setState(() => _tab = i),
        semanticLabel: label[0] + label.substring(1).toLowerCase(),
        child: SizedBox(
          height: S.tap,
          child: IntrinsicWidth(
            child: Column(children: [
              const SizedBox(height: S.x2 + S.half),
              Text(label,
                  style: F.stTab.copyWith(
                      color: i == _tab ? p.ink : p.ink2, height: 14 / 10)),
              const SizedBox(height: S.x2),
              Container(
                  height: S.half,
                  color: i == _tab ? p.ink : const Color(0x00000000)),
            ]),
          ),
        ),
      );
}

/// The one coach mark: a black wash over the foot of Progress with a title,
/// a line, and GOT IT. It is the person's to dismiss once; it is not shown
/// again.
class _CoachMark extends StatelessWidget {
  final VoidCallback onDone;
  const _CoachMark({required this.onDone});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Positioned.fill(
      top: MediaQuery.sizeOf(c).height * .4,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, .27, .46, 1],
            colors: [
              C.char.withValues(alpha: 0),
              C.char.withValues(alpha: .72),
              C.char.withValues(alpha: .95),
              C.char,
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(S.x10 - S.half, 0, S.x8, S.x16 + S.x8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Visualize your\ntraining journey',
                  style: F.stIntroHead.copyWith(color: p.ink, height: 31 / 24.5)),
              const SizedBox(height: S.x1 + S.half),
              Text(
                  'Track weighted and non-weighted exercises, hit new personal '
                  'bests, and celebrate every milestone for a complete picture '
                  'of your training.',
                  style: F.stNote.copyWith(color: p.ink2)),
              const SizedBox(height: S.x6 + S.x1),
              Pressable(
                onTap: onDone,
                semanticLabel: 'Got it',
                child: Container(
                  width: S.x16 + S.x12 - S.half,
                  height: S.x10 - S.half / 2,
                  padding: const EdgeInsets.all(S.half * .75),
                  decoration: const BoxDecoration(
                    borderRadius: R.rButton,
                    gradient: LinearGradient(colors: [C.rose, C.coachGoA]),
                  ),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        color: C.char, borderRadius: R.rButton),
                    child: Text('GOT IT',
                        style: F.stTab
                            .copyWith(color: C.lavender, letterSpacing: 1.5)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ══════════════════ PROGRESS ══════════════════

/// The lifts the empty Progress shows, so the list is not blank.
const _starterLifts = [
  'deadlift',
  'overhead_press',
  'bench_press',
  'barbell_row',
];

class _ProgressTab extends StatefulWidget {
  final List<LoggedRow> rows;
  final List<TypedRecord> typed;
  final Future<void> Function() onChanged;
  final bool tabMode;
  const _ProgressTab(
      {required this.rows,
      required this.typed,
      required this.onChanged,
      this.tabMode = false});

  @override
  State<_ProgressTab> createState() => _ProgressTabState();
}

class _ProgressTabState extends State<_ProgressTab> {
  // The switch is Month and 6 months; the window is weeks in one, months in
  // the other.
  int _range = 0;
  int _back = 0;
  int? _at;

  VolumeSpan get _span => _range == 0 ? VolumeSpan.month : VolumeSpan.sixMonths;

  Future<void> _open(String key) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => StrengthRecordScreen(exerciseKey: key)));
    await widget.onChanged();
  }

  Future<void> _add() async {
    if (await addRecordByHand(context) == true) await widget.onChanged();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final records = mergeRecords(loggedRecords(widget.rows), widget.typed);
    final empty = widget.rows.isEmpty && records.isEmpty;
    final pad = EdgeInsets.fromLTRB(
        S.gutter, S.x3, S.gutter, widget.tabMode ? S.navClear(c) : S.x16);

    final head = Row(children: [
      Expanded(
        child: Text('Personal Records', style: F.stHead.copyWith(color: p.ink)),
      ),
      Pressable(
        onTap: _add,
        semanticLabel: 'Add a record',
        child: Container(
          height: S.x8,
          padding: const EdgeInsets.symmetric(horizontal: S.x3),
          decoration: BoxDecoration(
              color: p.ink.withValues(alpha: .1), borderRadius: R.rSm),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(LucideIcons.plus, size: I.sm, color: p.ink),
            const SizedBox(width: S.x1),
            Text('ADD', style: F.stTab.copyWith(color: p.ink)),
          ]),
        ),
      ),
    ]);

    final rows = <Widget>[
      if (empty)
        for (final k in _starterLifts)
          _PrRow(exKey: k, record: null, onTap: () => _open(k))
      else
        for (final r in records)
          _PrRow(exKey: r.key, record: r, onTap: () => _open(r.key)),
    ];

    if (empty) {
      return ListView(padding: pad, children: [
        const _EmptyCard(
          ring: C.dialStrain,
          title: 'Start Tracking Your Progress',
          body: 'Complete a workout with Strength Trainer and you’ll see '
              'your progress and trends here.',
        ),
        const SizedBox(height: S.x3 + S.hair),
        head,
        const SizedBox(height: S.x2),
        for (final r in rows) ...[r, const SizedBox(height: S.x3)],
      ]);
    }

    final w = volumeWindow(widget.rows, _span, today: todayLabel(), back: _back);
    final tallest =
        w.bars.fold<double>(0, (a, b) => a > (b.kg ?? 0) ? a : (b.kg ?? 0));
    final axis = _axis(tallest);
    final ticks = [for (var v = 0.0; v <= axis.hi + 1; v += axis.step) v];
    final at = _at;
    final bar = at == null || at >= w.bars.length ? null : w.bars[at];

    String two(String label) {
      final d = DateTime.parse(label);
      return switch (_span) {
        VolumeSpan.week => '${weekdayShortName(d.weekday, l)}\n${d.day}',
        VolumeSpan.month => '${monthShortName(d.month, l)}\n${d.day}',
        VolumeSpan.sixMonths => monthShortName(d.month, l),
      };
    }

    final shown = bar == null ? w.average : bar.kg;
    return ListView(padding: pad, children: [
      Text('Total Volume Load', style: F.stHead.copyWith(color: p.ink)),
      const SizedBox(height: S.x4 + S.half),
      // The figure left, the range switch right, the window pager under it.
      SizedBox(
        height: S.x10 + S.half / 2,
        child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              maxHeight: S.x16,
              child: _Readout(
                caption: bar == null ? 'AVG VOLUME LOAD' : _barCaption(bar, l),
                value: shown == null ? '--' : groupedKg(shown),
                unit: shown == null ? null : 'kg',
              ),
            ),
          ),
          const SizedBox(width: S.x3),
          RangeSegments(
            const ['M', '6M'],
            _range,
            (i) => setState(() {
              _range = i;
              _back = 0;
              _at = null;
            }),
            width: S.x16 * 2 + S.x10,
            height: S.x10 + S.half / 2,
            labelStyle: F.stCaps,
          ),
        ],
      )),
      const SizedBox(height: S.x1),
      Align(
        alignment: Alignment.centerRight,
        child: Transform.translate(
          offset: const Offset(S.x3, 0),
          child: WindowPager(
            _rangeText(w, l),
            tracking: 1.0,
            onEarlier: () => setState(() {
              _back++;
              _at = null;
            }),
            onLater: _back == 0
                ? null
                : () => setState(() {
                      _back--;
                      _at = null;
                    }),
          ),
        ),
      ),
      const SizedBox(height: S.x4 + S.hair),
      Padding(
        padding: const EdgeInsets.only(right: S.x4),
        child: ScrubColumns(
          values: [for (final b in w.bars) b.kg],
          xLabels: [for (final b in w.bars) two(b.from)],
          lo: 0,
          hi: axis.hi,
          ticks: ticks,
          tickText: (v) => groupedKg(v),
          color: C.dialStrain,
          barWidth: S.x2 - S.half / 2,
          height: S.x16 * 4 + S.x2 * 2,
          gutter: S.x12 + S.half,
          highlight: _at,
          label: 'Total volume load',
          describe: (i) => '${_barCaption(w.bars[i], l)}, '
              '${w.bars[i].kg == null ? 'nothing logged' : '${groupedKg(w.bars[i].kg!)} kilograms'}',
          onScrub: (i) => setState(() => _at = i),
        ),
      ),
      const SizedBox(height: S.x5 + S.half),
      head,
      const SizedBox(height: S.x2),
      if (rows.isEmpty)
        Text('Log a lift and its record appears here, or add one by hand.',
            style: F.stBody.copyWith(color: p.ink3))
      else
        for (final r in rows) ...[r, const SizedBox(height: S.x3)],
    ]);
  }

  /// 0 to the next round figure above the tallest bar, with air over it.
  ({double hi, double step}) _axis(double top) {
    final a = volumeAxis(top);
    if (top <= 0) return a;
    var hi = (top / a.step).ceil() * a.step;
    if (hi - top < a.step * .15) hi += a.step;
    return (hi: hi, step: a.step);
  }

  String _barCaption(VolumeBar b, AppLocalizations? l) {
    final d = DateTime.parse(b.from);
    final e = DateTime.parse(b.to);
    if (_span == VolumeSpan.week) {
      return '${weekdayShortName(d.weekday, l)} ${monthShortName(d.month, l)} ${d.day}'
          .toUpperCase();
    }
    if (_span == VolumeSpan.sixMonths) {
      return '${monthShortName(d.month, l)} ${d.year}'.toUpperCase();
    }
    return '${monthShortName(d.month, l)} ${d.day} – ${monthShortName(e.month, l)} ${e.day}'
        .toUpperCase();
  }

  String _rangeText(VolumeWindow w, AppLocalizations? l) {
    final a = DateTime.parse(w.from), b = DateTime.parse(w.to);
    return '${monthShortName(a.month, l)} ${a.day} - ${monthShortName(b.month, l)} ${b.day}, '
            '${(b.year % 100).toString().padLeft(2, '0')}'
        .toUpperCase();
  }
}

/// The caption over the big figure: small tracked caps, the number in the
/// numeral face, its unit beside it.
class _Readout extends StatelessWidget {
  final String caption, value;
  final String? unit;
  const _Readout({required this.caption, required this.value, this.unit});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(caption.toUpperCase(),
            style: F.stCaption.copyWith(color: p.ink2)),
        const SizedBox(height: S.x1 + S.half / 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(value,
                style: F.stFigure
                    .copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            if (unit != null) ...[
              const SizedBox(width: S.x1),
              Text(unit!,
                  style: F.head.copyWith(
                      color: p.ink, fontWeight: FontWeight.w500)),
            ],
          ],
        ),
      ],
    );
  }
}

/// The bordered empty card: the dumbbell, a head, two or three lines, and
/// optionally the button under them.
class _EmptyCard extends StatelessWidget {
  final Color ring;
  final String title, body;
  final Widget? action;
  const _EmptyCard(
      {required this.ring,
      required this.title,
      required this.body,
      this.action});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      padding: EdgeInsets.fromLTRB(S.x6 + S.x1, action == null ? S.x10 + S.half : S.x8,
          S.x6 + S.x1, action == null ? S.x10 : S.x8),
      decoration: BoxDecoration(
        borderRadius: R.rXl,
        border: Border.all(color: p.ink.withValues(alpha: .16), width: S.hair),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        StrengthDumbbell(ring: ring, width: S.x16 + S.x12 - S.x2),
        SizedBox(height: action == null ? S.x8 : S.x6),
        Text(title,
            textAlign: TextAlign.center,
            style: F.stCardHead.copyWith(color: p.ink)),
        const SizedBox(height: S.half / 2),
        Text(body,
            textAlign: TextAlign.center,
            style: F.stBody.copyWith(color: p.ink3)),
        if (action != null) ...[const SizedBox(height: S.x5), action!],
      ]),
    );
  }
}

/// One personal record: the lift's photo, its name, its figure. With no
/// record yet the figure is two dashes.
class _PrRow extends StatelessWidget {
  final String exKey;
  final PersonalRecord? record;
  final VoidCallback onTap;
  const _PrRow(
      {required this.exKey, required this.record, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final def = exerciseByKey(exKey);
    final name = def?.label ?? exKey;
    final v = record?.value;
    final text = v == null
        ? '--'
        : v == v.roundToDouble()
            ? '${v.round()}'
            : v.toStringAsFixed(1);
    final unit = record?.kind == RecordKind.reps ? 'reps' : 'kg';
    return Pressable(
      onTap: onTap,
      semanticLabel:
          v == null ? '$name, no record yet' : '$name, record $text $unit',
      child: Container(
        height: S.x16 - S.half / 2,
        padding: const EdgeInsets.fromLTRB(S.x1 - S.half / 2, 0, S.x4, 0),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rMd),
        child: Row(children: [
          ExerciseImage(
              def: def,
              width: S.x16 + S.x2,
              height: S.x12 + S.x8 + S.x1 - S.half * 2,
              radius: R.rSm),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: F.stRow.copyWith(color: p.ink)),
          ),
          const SizedBox(width: S.x2),
          Text(text,
              style: F.stValue.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          const SizedBox(width: S.x1),
          Text(unit,
              style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w500)),
          const SizedBox(width: S.x4),
          Icon(LucideIcons.chevronRight, size: I.sm, color: p.ink),
          const SizedBox(width: S.x2),
        ]),
      ),
    );
  }
}

// ══════════════════ MY WORKOUTS ══════════════════

class _WorkoutsTab extends StatelessWidget {
  final List<StrengthWorkout> workouts;
  final Future<void> Function() onChanged;
  final bool tabMode;
  const _WorkoutsTab(
      {required this.workouts,
      required this.onChanged,
      this.tabMode = false});

  Future<void> _quick(BuildContext c) async {
    final ok = await startStrengthWorkout(c);
    await onChanged();
    if (!ok && c.mounted) {
      AppSheet.show<void>(c,
          title: 'Could not start',
          child: Text(
              'A session is already running, or this one would not start. '
              'Only one can be live at a time.',
              style: F.body.copyWith(color: P.of(c).ink2, height: 1.45)));
    }
  }

  Future<void> _open(BuildContext c, StrengthWorkout w) async {
    await openStrengthWorkout(c, w);
    await onChanged();
  }

  Future<void> _ai(BuildContext c) async {
    await generateWorkoutWithAi(c);
    await onChanged();
  }

  Future<void> _manual(BuildContext c) async {
    await buildWorkoutManually(c);
    await onChanged();
  }

  Future<void> _menu(BuildContext c, StrengthWorkout w) async {
    final p = P.of(c);
    final pick = await AppSheet.show<String>(c,
        title: w.name,
        child: Column(children: [
          for (final (id, icon, label) in const [
            ('start', LucideIcons.play, 'Start'),
            ('edit', LucideIcons.pencil, 'Edit'),
            ('copy', LucideIcons.copy, 'Duplicate'),
            ('delete', LucideIcons.trash2, 'Delete'),
          ])
            Pressable(
              onTap: () => Navigator.of(c).pop(id),
              semanticLabel: label,
              child: SizedBox(
                height: S.x12,
                child: Row(children: [
                  Icon(icon, size: I.md, color: p.ink2),
                  const SizedBox(width: S.x4),
                  Text(label.toUpperCase(),
                      style: F.caps.copyWith(
                          color: p.ink, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
        ]));
    if (pick == null || !c.mounted) return;
    switch (pick) {
      case 'start':
        await startStrengthWorkout(c,
            plan: w.exercises, name: w.name, workoutId: w.id);
      case 'edit':
        await _open(c, w);
      case 'copy':
        await StrengthStore.saveWorkout(
            StrengthWorkout.fresh('${w.name} copy', w.exercises));
        await onChanged();
      case 'delete':
        final ok = await confirmRemove(c,
            title: 'Delete ${w.name}?',
            body: 'The workout goes. The sets you have logged stay.',
            remove: 'Delete');
        if (ok) {
          await StrengthStore.deleteWorkout(w.id);
          await onChanged();
        }
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final manual = Pressable(
      onTap: () => _manual(c),
      semanticLabel: 'Build manually',
      child: Container(
        height: S.x12 - S.half / 2,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
        child: Text('BUILD MANUALLY',
            style: F.stTab.copyWith(color: p.ink, letterSpacing: 1.3)),
      ),
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(
          S.gutter, S.x4, S.gutter, tabMode ? S.navClear(c) : S.x16),
      children: [
        if (workouts.isEmpty)
          _EmptyCard(
            ring: C.lavender,
            title: 'Create Your First Workout',
            body: 'Build a workout in seconds with AI. Type it out or paste '
                'your notes, and it does the rest.',
            action: Pressable(
              onTap: () => _ai(c),
              semanticLabel: 'Generate with AI',
              child: Container(
                height: S.x12 - S.half,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p.ink, borderRadius: R.rLg),
                child: Text('GENERATE WITH AI',
                    style: F.stCaps
                        .copyWith(color: p.inkOn(p.ink), letterSpacing: 1.3)),
              ),
            ),
          )
        else
          _AiCard(onTap: () => _ai(c)),
        const SizedBox(height: S.x4),
        manual,
        if (workouts.isNotEmpty) ...[
          const SizedBox(height: S.x6 + S.x1),
          Row(children: [
            Text('MY WORKOUTS',
                style: F.stTab.copyWith(color: p.ink3, letterSpacing: 1.3)),
            const SizedBox(width: S.x2),
            Expanded(
                child: Container(
                    height: S.hair, color: p.ink.withValues(alpha: .12))),
          ]),
          const SizedBox(height: S.x4 + S.half),
          for (final w in workouts) ...[
            _WorkoutRow(
                workout: w,
                onTap: () => _open(c, w),
                onMenu: () => _menu(c, w)),
            const SizedBox(height: S.x3 + S.half / 2),
          ],
        ],
        const SizedBox(height: S.x4),
        Center(
          child: Pressable(
            onTap: () => _quick(c),
            semanticLabel: 'Quick start',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.play, size: I.sm, color: p.ink2),
                const SizedBox(width: S.x2),
                Text('QUICK START',
                    style: F.stTab.copyWith(color: p.ink2, letterSpacing: 1.3)),
              ]),
            ),
          ),
        ),
      ],
    );
  }
}

/// "Generate with AI": the one tinted card, a violet-to-teal wash with a
/// thin rim, the way in to building from notes.
class _AiCard extends StatelessWidget {
  final VoidCallback onTap;
  const _AiCard({required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Generate with AI',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x4),
        decoration: BoxDecoration(
          borderRadius: R.rXl,
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Color.alphaBlend(C.coachEdgeA.withValues(alpha: .22), p.card),
              Color.alphaBlend(C.coachEdgeB.withValues(alpha: .2), p.card),
            ],
          ),
          border: Border.all(
              color: Color.alphaBlend(
                  C.coachEdgeA.withValues(alpha: .5), p.card2),
              width: S.hair),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Generate with AI', style: F.stCardHead.copyWith(color: p.ink)),
          Text(
              'Describe your workout and it is built for you. Type it out '
              'or paste your notes, then check it over before you start.',
              style: F.stBody.copyWith(color: p.ink2)),
          const SizedBox(height: S.x2 + S.half),
          Row(children: [
            Text('GET STARTED',
                style: F.stTab.copyWith(color: C.lavender, letterSpacing: 1.5)),
            const SizedBox(width: S.x1 + S.half),
            const Icon(LucideIcons.arrowRight, size: I.md, color: C.lavender),
          ]),
        ]),
      ),
    );
  }
}

class _WorkoutRow extends StatelessWidget {
  final StrengthWorkout workout;
  final VoidCallback onTap, onMenu;
  const _WorkoutRow(
      {required this.workout, required this.onTap, required this.onMenu});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      height: S.x12 + S.x2 - S.half / 2,
      decoration: BoxDecoration(color: p.card, borderRadius: R.rMd),
      child: Row(children: [
        Expanded(
          child: Pressable(
            onTap: onTap,
            semanticLabel: workout.name,
            child: Padding(
              padding: const EdgeInsets.only(left: S.x4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(workout.name.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.stName.copyWith(color: p.ink, letterSpacing: 1.25)),
              ),
            ),
          ),
        ),
        Pressable(
          onTap: onMenu,
          semanticLabel: 'More, ${workout.name}',
          child: SizedBox(
            width: S.x12 + S.x4,
            height: S.x12,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: S.x1 + S.half / 2),
                Container(
                  width: S.x2 - S.half / 2,
                  height: S.x2 - S.half / 2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: p.ink, width: 1.2),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}
