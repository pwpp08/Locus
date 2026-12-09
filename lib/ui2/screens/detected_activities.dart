import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/db.dart' show LocalDb;
import '../../l10n/app_localizations.dart';
import '../../models/activity_suggestion.dart';
import '../../state/app_state.dart';
import '../../state/clock_format.dart' show formatClock;
import '../../compute/manual_session.dart'
    show ManualWindowErrorMessage, ManualWindowException;
import '../../data/local_repository.dart';
import '../activity/catalogue.dart';
import '../activity/live.dart';
import '../ui2.dart';
import 'add_activity.dart';
import 'home_screen.dart';
import 'log_workout.dart' show bumpInsights;
import 'window_editor.dart';
import 'workout_screen.dart' show activityHost, loadSetHistory;

/// The last activity logged that the catalogue can name, or null.
Future<Activity?> recentActivityOf(LocalRepository repo) async {
  for (final s in await repo.getSessions(includeDetected: false)) {
    if (activityByName(s['type']?.toString()) case final a?) return a;
  }
  return null;
}

/// Puts a detected workout's answer on record: saved as that activity, or
/// thrown away. False when it could not be, and the reason has been said.
Future<bool> settleDetected(
  BuildContext c,
  ActivitySuggestion s,
  DetectedAnswer answer,
) async {
  final repo = repoOf(c);
  if (repo == null) return false;
  final messenger = ScaffoldMessenger.maybeOf(c);
  try {
    // The window can have moved as more data arrived since the row was drawn;
    // the store only takes the revision it holds now.
    final latest =
        (await repo.pendingActivities()).where((p) => p.id == s.id).firstOrNull ??
        s;
    final a = answer.activity;
    if (answer.discard || a == null) {
      await repo.discardActivity(latest);
    } else {
      await repo.confirmActivity(latest, workoutType: a.typeKey);
    }
  } on ManualWindowException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.error.message)));
    return false;
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.toString())));
    return false;
  }
  if (c.mounted) bumpInsights(c);
  return true;
}

/// A detected workout's row, tapped: what was it? True when it was answered
/// and My Day should read again.
Future<bool> identifyDetected(BuildContext c, ActivitySuggestion s) async {
  final repo = repoOf(c);
  if (repo == null) return false;
  Activity? recent;
  try {
    recent = await recentActivityOf(repo);
  } catch (_) {
    // The list works without its shortcut.
  }
  if (!c.mounted) return false;
  final answer = await chooseDetectedActivity(c,
      recent: recent, guess: activityByName(s.sport));
  if (answer == null || !c.mounted) return false;
  return settleDetected(c, s, answer);
}

/// Where the "Did you work out?" notification lands: the same question as the
/// row in My Day, as a page.
class IdentifyActivityScreen extends StatefulWidget {
  const IdentifyActivityScreen({super.key, this.focusId});

  /// The bout the notification was about; the oldest waiting when it has gone.
  final String? focusId;

  @override
  State<IdentifyActivityScreen> createState() => _IdentifyActivityScreenState();
}

class _IdentifyActivityScreenState extends State<IdentifyActivityScreen> {
  ActivitySuggestion? _s;
  Activity? _recent;
  var _loading = true;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    ActivitySuggestion? s;
    Activity? recent;
    try {
      final all = [
        for (final p in await repo!.pendingActivities())
          if (p.kind == ActivityKind.workout) p,
      ];
      s = all.where((p) => p.id == widget.focusId).firstOrNull ?? all.firstOrNull;
      recent = await recentActivityOf(repo);
    } catch (_) {
      // Nothing to ask about: the empty state says so.
    }
    if (mounted) {
      setState(() {
        _s = s;
        _recent = recent;
        _loading = false;
      });
    }
  }

  Future<void> _answer(DetectedAnswer answer) async {
    final s = _s;
    if (s == null || _busy) return;
    setState(() => _busy = true);
    final done = await settleDetected(context, s, answer);
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return Scaffold(
      body: SafeArea(
        child: _s != null
            ? ActivityChooser(
                sleep: false,
                note: activityByName(_s!.sport) == null
                    ? kDetectedNote
                    : detectedGuessNote(c, activityByName(_s!.sport)!),
                recent: _recent,
                guess: activityByName(_s!.sport),
                onPick: (r) => _answer((activity: r.activity, discard: false)),
                onDiscard: () => _answer((activity: null, discard: true)),
                onBack: () => Navigator.of(c).maybePop(),
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: S.x4),
                    child: NavBar(l?.activityReviewTitle ?? 'Detected activities'),
                  ),
                  if (_loading)
                    const Expanded(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    Padding(
                      padding: pad,
                      child: StatusCard(
                        l?.activityNothing ?? 'Nothing to review',
                        'Activities the band finds will appear in My Day.',
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// The naps the band thinks it saw, for a yes or a no. A detected workout is
/// not reviewed here: it waits in My Day to be named.
class DetectedActivitiesScreen extends StatefulWidget {
  const DetectedActivitiesScreen({super.key, this.focusId});
  final String? focusId;
  @override
  State<DetectedActivitiesScreen> createState() =>
      _DetectedActivitiesScreenState();
}

class _DetectedActivitiesScreenState extends State<DetectedActivitiesScreen>
    with RevisionReload {
  List<ActivitySuggestion>? _items;
  String? _error;
  bool _busy = false;
  final _focusKey = GlobalKey();
  bool _focused = false;
  int _loadRevision = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void reload() {
    if (!_busy) _load();
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    try {
      final items = [
        for (final s in await repoOf(context)!.pendingActivities())
          if (s.kind == ActivityKind.nap) s,
      ];
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _items = items;
        _error = null;
      });
      if (!_focused && items.any((s) => s.id == widget.focusId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final target = _focusKey.currentContext;
          if (target != null) {
            _focused = true;
            Scrollable.ensureVisible(target);
          }
        });
      }
    } catch (_) {
      if (mounted && revision == _loadRevision) {
        setState(
          () => _error =
              AppLocalizations.of(context)?.activityLoadFailed ??
              'Could not load activities. Try again.',
        );
      }
    }
  }

  /// Confirms [s] at the window its card shows; the detected one stays null,
  /// so an untouched card confirms exactly as it did before it could be edited.
  Future<void> _confirm(ActivitySuggestion s, int a, int b) => _act(s,
      start: a == s.startTs ? null : a, end: b == s.endTs ? null : b);

  Future<void> _act(
    ActivitySuggestion s, {
    bool discard = false,
    int? start,
    int? end,
  }) async {
    if (_busy) return;
    final repo = repoOf(context);
    if (repo == null) return;
    setState(() => _busy = true);
    String? error;
    try {
      if (discard) {
        await repo.discardActivity(s);
      } else {
        await repo.confirmActivity(s, startTs: start, endTs: end);
      }
    } catch (e) {
      error = e.toString();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    bumpInsights(context);
    await _load();
    if (mounted && error != null) setState(() => _error = error);
  }

  Future<void> _edit(ActivitySuggestion s) async {
    final result = await editNapWindow(context, s);
    if (result != null && mounted) {
      await _act(s, start: result.$1, end: result.$2);
    }
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final items = _items;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: NavBar(l?.activityReviewTitle ?? 'Detected activities'),
            ),
            Expanded(
              child: ListView(
                padding: pad,
                children: [
                  if (_error != null)
                    StatusCard(
                      l?.activityReviewProblem ?? 'Could not finish',
                      _error!,
                      fix: l?.homeTryAgain ?? 'Try again',
                      onFix: _load,
                    ),
                  if (items == null && _error == null)
                    const Center(child: CircularProgressIndicator()),
                  if (_error == null && items != null && items.isEmpty)
                    StatusCard(
                      l?.activityNothing ?? 'Nothing to review',
                      'Possible naps will appear here.',
                    ),
                  if (items != null)
                    for (final s in items)
                      Padding(
                        key: widget.focusId == s.id
                            ? _focusKey
                            : ValueKey(s.id),
                        padding: const EdgeInsets.only(bottom: S.x3),
                        child: ActivityProposalCard(
                          suggestion: s,
                          highlighted: widget.focusId == s.id,
                          onConfirm: _busy ? null : (a, b) => _confirm(s, a, b),
                          onEdit: _busy ? null : () => _edit(s),
                          onDiscard: _busy
                              ? null
                              : () => _act(s, discard: true),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ActivityProposalCard extends StatefulWidget {
  const ActivityProposalCard({
    super.key,
    required this.suggestion,
    this.highlighted = false,
    this.onConfirm,
    this.onEdit,
    this.onDiscard,
    this.hr,
    this.bare = false,
    this.editLabel,
    this.confirmLabel,
  });
  final ActivitySuggestion suggestion;
  final bool highlighted;

  /// Inside a sheet: no card of its own, and the sheet's title names it.
  final bool bare;

  /// The middle and the filled answer's words, when not Edit and Confirm.
  final String? editLabel, confirmLabel;

  /// Confirms the window as it stands on the card: what the detector found, or
  /// where the person moved its lines to.
  final void Function(int startTs, int endTs)? onConfirm;
  final VoidCallback? onEdit, onDiscard;

  /// Where the preview's heart rate comes from; the band's store when null.
  final HrReader? hr;

  @override
  State<ActivityProposalCard> createState() => _ActivityProposalCardState();
}

class _ActivityProposalCardState extends State<ActivityProposalCard> {
  late int _start = widget.suggestion.startTs, _end = widget.suggestion.endTs;

  @override
  void didUpdateWidget(ActivityProposalCard old) {
    super.didUpdateWidget(old);
    // A different proposal in the same slot starts from its own window.
    if (old.suggestion.id != widget.suggestion.id) {
      _start = widget.suggestion.startTs;
      _end = widget.suggestion.endTs;
    }
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final p = P.of(c);
    final suggestion = widget.suggestion;
    final start = DateTime.fromMillisecondsSinceEpoch(_start * 1000);
    final end = DateTime.fromMillisecondsSinceEpoch(_end * 1000);
    final material = MaterialLocalizations.of(c);
    String clock(DateTime value) => material.formatTimeOfDay(
        TimeOfDay.fromDateTime(value),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(c));
    // The date once; the end repeats it only when the window crosses midnight.
    final sameDay = start.year == end.year &&
        start.month == end.month &&
        start.day == end.day;
    final minutes = math.max(0, (_end - _start) ~/ 60);
    final when = '${material.formatMediumDate(start)} · ${clock(start)} – '
        '${sameDay ? '' : '${material.formatMediumDate(end)} '}${clock(end)}';
    final body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The title, with the nap's length on the right; when it was, under.
          if (!widget.bare) Row(
            children: [
              Icon(LucideIcons.moon, color: p.ink2, size: I.md),
              const SizedBox(width: S.x2),
              Expanded(
                child: Text(
                  (l?.activityPossibleNap ?? 'Possible nap').toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.caps.copyWith(color: p.ink),
                ),
              ),
              if (widget.highlighted) ...[
                Icon(LucideIcons.bell, color: p.on(C.dialStrain), size: I.sm),
                const SizedBox(width: S.x2),
              ],
              Text(
                l?.activityLengthMinutes(minutes) ?? '$minutes min',
                style: F.num(F.cap).copyWith(color: p.ink),
              ),
            ],
          ),
          if (!widget.bare) const SizedBox(height: S.half),
          Padding(
            padding: EdgeInsets.only(left: widget.bare ? 0 : I.md + S.x2),
            child: Text(
              widget.bare
                  ? '$when · ${l?.activityLengthMinutes(minutes) ?? '$minutes min'}'
                  : when,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: F.cap.copyWith(color: p.ink3),
            ),
          ),
          const SizedBox(height: S.x2),
          // The heart rate and the wrist's movement around it, the window drawn
          // on them the way the editor draws it. Its two lines can be dragged
          // to where the nap or the session really began and ended; two
          // fingers zoom.
          WindowPreview(
            start: suggestion.startTs,
            end: suggestion.endTs,
            kind: WindowKind.nap,
            hr: widget.hr,
            zoomable: true,
            // The card's title says what the window is.
            mark: false,
            title: false,
            height: S.x16 * 2 - S.x2,
            onChanged: (a, b) => setState(() {
              _start = a;
              _end = b;
            }),
          ),
          const SizedBox(height: S.x4),
          // One row of compact buttons: the two quiet answers, then Confirm,
          // the one filled and the widest. A discard is kept by window and
          // wins over every re-detection; same words as the correction on a
          // logged nap and a night.
          Row(
            children: [
              Expanded(
                flex: 4,
                child: BigButton(
                  l?.napsNotANapLabel ?? 'Not a nap',
                  compact: true,
                  fill: true,
                  soft: true,
                  onTap: widget.onDiscard,
                ),
              ),
              const SizedBox(width: S.x2),
              Expanded(
                flex: 3,
                child: BigButton(
                  widget.editLabel ?? l?.activityEdit ?? 'Edit',
                  compact: true,
                  fill: true,
                  soft: true,
                  onTap: widget.onEdit,
                ),
              ),
              const SizedBox(width: S.x2),
              Expanded(
                flex: 5,
                child: BigButton(
                  widget.confirmLabel ?? l?.activityConfirm ?? 'Confirm',
                  compact: true,
                  fill: true,
                  onTap: widget.onConfirm == null
                      ? null
                      : () => widget.onConfirm!(_start, _end),
                ),
              ),
            ],
          ),
        ],
      );
    return widget.bare ? body : Surface(child: body);
  }
}

/// A detected nap's times, on the heart rate: the window editor seeded with
/// the proposal. Epoch seconds, or null when it was left.
Future<(int, int)?> editNapWindow(BuildContext c, ActivitySuggestion s,
    {String? save}) async {
  final l = AppLocalizations.of(c);
  final r = await openWindowEditor(
    c,
    kind: WindowKind.nap,
    title: l?.activityEditNap ?? 'Edit nap',
    start: DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000),
    end: DateTime.fromMillisecondsSinceEpoch(s.endTs * 1000),
    save: save ?? l?.activitySaveConfirm ?? 'Save and confirm',
  );
  if (r == null) return null;
  return (
    r.$1.millisecondsSinceEpoch ~/ 1000,
    r.$2.millisecondsSinceEpoch ~/ 1000,
  );
}

/// Where "Workout in progress?" lands: the band sees a workout that has not
/// ended. Tracking it starts a live session from where the bout began, with
/// the heart rate so far already in it, and the activity left as a general
/// workout: it is named when it ends, never guessed from half of it.
class OngoingWorkoutScreen extends StatefulWidget {
  const OngoingWorkoutScreen({super.key, this.focusId, this.autoTrack = false});

  /// The bout the notification was about.
  final String? focusId;

  /// The notification's own Track it button: start without asking again.
  final bool autoTrack;

  @override
  State<OngoingWorkoutScreen> createState() => _OngoingWorkoutScreenState();
}

class _OngoingWorkoutScreenState extends State<OngoingWorkoutScreen> {
  ActivitySuggestion? _s;
  var _loading = true;
  var _busy = false;
  String? _refused;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    ActivitySuggestion? s;
    try {
      final all = [
        for (final p in await repoOf(context)!.pendingActivities())
          if (p.kind == ActivityKind.workout) p,
      ];
      s = all.where((p) => p.id == widget.focusId).firstOrNull ?? all.lastOrNull;
    } catch (_) {
      // Nothing to track: the empty state says so.
    }
    if (!mounted) return;
    setState(() {
      _s = s;
      _loading = false;
    });
    if (widget.autoTrack && s != null) unawaited(_track());
  }

  Future<void> _track() async {
    final s = _s;
    if (s == null || _busy) return;
    final app = context.read<AppState>();
    final nav = Navigator.of(context);
    if (app.activeWorkout != null) {
      setState(
        () => _refused = 'A session is already running. Only one can be live at a time.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _refused = null;
    });
    final a = activityByName('General workout') ?? allActivities.first;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    var earlier = const <(int, int)>[];
    try {
      earlier = [
        for (final r in await LocalDb.hrSamplesInRange(s.startTs, nowSec))
          ((r['rec_ts'] as num).toInt(), (r['hr'] as num).toInt()),
      ];
    } catch (_) {
      // The clock still runs from the start; the minutes before the tap just
      // have no heart rate in them.
    }
    final history = await loadSetHistory();
    if (!mounted) return;
    app.startWorkout(
      type: a.typeKey,
      startedAt: DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000),
      earlierHr: earlier,
    );
    if (app.activeWorkout == null) {
      setState(() {
        _busy = false;
        _refused = 'The session could not start. Try again.';
      });
      return;
    }
    LiveDraft.begin(a, private: a.private, weightKg: null);
    await nav.pushReplacement(MaterialPageRoute<void>(
      builder: (_) => liveFor(
        a,
        private: a.private,
        weightKg: null,
        host: activityHost(app, history: history),
      ),
    ));
  }

  @override
  Widget build(BuildContext c) {
    final s = _s;
    final since = s == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: NavBar(
                'Workout in progress?',
                onBack: () => Navigator.of(c).maybePop(),
              ),
            ),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else
              Padding(
                padding: pad,
                child: Column(
                  children: [
                    StatusCard(
                      s == null ? 'Nothing in progress' : 'Looks like a workout',
                      s == null
                          ? 'The band does not see a workout going on now.'
                          : 'Your band has seen you working out since '
                              '${formatClock(since!.hour, since.minute)}. '
                              'Track it live to get the whole session, with '
                              'the heart rate so far already in it. It is '
                              'named when you finish.',
                      icon: LucideIcons.activity,
                    ),
                    if (_refused != null) ...[
                      const SizedBox(height: S.x3),
                      Text(_refused!,
                          textAlign: TextAlign.center,
                          style: F.cap.copyWith(color: P.of(c).ink3)),
                    ],
                    if (s != null) ...[
                      const SizedBox(height: S.x4),
                      BigButton('Track it', busy: _busy, onTap: _track),
                      const SizedBox(height: S.x3),
                      BigButton('Not now',
                          outline: true,
                          onTap: () => Navigator.of(c).maybePop()),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
