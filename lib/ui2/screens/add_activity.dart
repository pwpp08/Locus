// ADD ACTIVITY — the sheet behind Home's "+ Add activity" button: name what you
// did, say when it started and ended, save. A workout writes through the same
// seam as the Log-a-workout form (`logManualWorkout`), so the session is scored
// from the band's own heart rate over those times, or saved unscored and says
// so. A sleep or a nap (the Sleep tab) is stored the way the Sleep and Naps
// screens store one entered by hand: a sleep window for the night it ends on,
// or a manual nap, and the day re-analysed from it.
//
// The sheet has two pages, as one sheet: the form, and the list the form's
// "Select activity" row opens ([ActivityChooser]: searchable, with the strain,
// recovery and sleep kinds apart; Start Activity opens the same list). Saving
// stays out of reach until an activity is chosen and the window can be saved.

import 'dart:async';

import 'package:flutter/material.dart';

import '../../compute/main_sleep_rule.dart' show ManualSleepPlan;
import '../../compute/manual_session.dart';
import '../../data/day_label.dart';
import '../../data/db.dart' show LocalDb;
import '../../health/health_export.dart';
import '../../l10n/app_localizations.dart';
import '../../notify/sleep_notice.dart';
import '../../state/app_state.dart';
import '../../state/prefs.dart';
import '../activity/catalogue.dart';
import '../activity/custom_activities.dart'
    show isCustomActivity, removeCustomActivity;
import '../ui2.dart';
import 'custom_activity_sheet.dart';
import 'home_screen.dart' show monthShortName, repoOf;
import 'log_workout.dart' show appOf;
import '../../state/clock_format.dart' show formatClock, formatClockOf;
import 'activity_window_chart.dart';
import 'movement_lane.dart' show MovePoint;
import 'window_editor.dart';

/// Opens the sheet, its times on [day] (a day label) when the person is
/// looking at an earlier one. Resolves true when an activity was saved.
Future<bool?> openAddActivity(BuildContext c, {DateTime? now, String? day}) =>
    AppSheet.open<bool>(
      c,
      builder: (_) => _AddActivitySheet(now: now, day: day),
      scroll: true,
      bare: true,
    );

/// The session an Edit Activity sheet changes: its id, what it is, and when.
typedef EditedSession = ({
  String id,
  Activity activity,
  DateTime start,
  DateTime end,
});

/// Opens the same sheet on a saved session: its activity and its times, and
/// SAVE writes them back over it. Resolves true when it was saved.
Future<bool?> openEditActivity(
  BuildContext c,
  EditedSession session, {
  DateTime? now,
  HrReader? hr,
  Future<List<MovePoint>> Function(int from, int to)? movement,
}) => AppSheet.open<bool>(
  c,
  builder: (_) =>
      _AddActivitySheet(now: now, edit: session, hr: hr, movement: movement),
  scroll: true,
  bare: true,
);

/// What the list hands back: an activity, or a sleep or a nap.
typedef ActivityChoice = ({Activity? activity, WindowKind? sleep});

/// The activity list on a sheet of its own, for Start Activity: with the Sleep
/// tab, since a sleep or a nap can be started and ended by hand there. Where
/// only an activity makes sense (naming a window, correcting a session's
/// type) pass `sleep: false`. Null when it was closed.
Future<ActivityChoice?> chooseActivity(BuildContext c, {bool sleep = true}) =>
    AppSheet.open<ActivityChoice>(
      c,
      builder: (sheet) => _SheetFrame(
        child: ActivityChooser(
          sleep: sleep,
          close: true,
          onPick: (r) => Navigator.of(sheet).pop(r),
          onBack: () => Navigator.of(sheet).pop(),
        ),
      ),
      scroll: true,
      bare: true,
    );

/// What the detected-activity list hands back: which activity it was, or
/// that it was not one at all.
typedef DetectedAnswer = ({Activity? activity, bool discard});

/// The line above the list when the band found something it cannot name.
const kDetectedNote =
    "We picked up an activity but couldn't tell which one. Name it and we'll "
    'recognize it better next time.';

/// What the note says when the detector has a guess.
String detectedGuessNote(BuildContext c, Activity guess) =>
    'This looks like ${guess.displayName(c).toLowerCase()}. Confirm it, or '
    "pick what it was and we'll recognize it better next time.";

/// The activity list for a detected workout: straight to the question, the
/// detector's [guess] first, then the last thing logged. Null when it was
/// closed.
Future<DetectedAnswer?> chooseDetectedActivity(
  BuildContext c, {
  Activity? recent,
  Activity? guess,
}) => AppSheet.open<DetectedAnswer>(
  c,
  builder: (sheet) => _SheetFrame(
    compact: true,
    child: ActivityChooser(
      sleep: false,
      note: guess == null ? kDetectedNote : detectedGuessNote(c, guess),
      recent: recent,
      guess: guess,
      onPick: (r) =>
          Navigator.of(sheet).pop((activity: r.activity, discard: false)),
      onDiscard: () =>
          Navigator.of(sheet).pop((activity: null, discard: true)),
      onBack: () => Navigator.of(sheet).pop(),
    ),
  ),
  scroll: true,
  bare: true,
);

/// A sleep is the night it ends on, re-derived from the window; a nap is a
/// manual nap on the day it starts, and the day's naps re-read. The one write
/// behind Add Activity's Sleep tab and the end of a started sleep or nap.
///
/// The write is durable when this returns; the re-analysis of the night or the
/// day's naps is not waited for unless [wait] is set. A started sleep ends the
/// moment the person says so, and Home catches up when the derive lands.
///
/// Returns how a sleep landed under the longest-sleep rule (null for a nap,
/// or with no app): a shorter, separate sleep is kept as a nap.
Future<ManualSleepPlan?> saveRestWindow(
  AppState? app,
  WindowKind k,
  DateTime start,
  DateTime end, {
  bool wait = false,
}) async {
  ManualSleepPlan? plan;
  if (k == WindowKind.sleep) {
    // The person has just said when the night ended: mark it and take the
    // ongoing notification down BEFORE anything slow, so no prompt (the
    // Sleeping notice, a stale started-sleep) can ask them to end it again.
    if (dayLabelOf(end) == todayLabel()) {
      Prefs.setString(Prefs.awakeMarkedDay, todayLabel());
    }
    Prefs.setString(Prefs.restPending, '');
    unawaited(SleepNotice.end());
    plan = await app?.setSleepOverride(dayLabelOf(end), start, end, wait: wait);
  } else {
    await LocalDb.putNapEdit(
      dayId: dayLabelOf(start),
      startTs: start.millisecondsSinceEpoch ~/ 1000,
      endTs: end.millisecondsSinceEpoch ~/ 1000,
      source: 'manual',
    );
    final rederive = app?.reanalyzeForNapEdit().catchError((Object _) {});
    if (wait) await rederive;
  }
  app?.insightsRevision.value++;
  return plan;
}

/// Says a sleep or nap is saved, on the screen that is left behind (Home), so
/// the Save is never silent. Pass the messenger taken before the pop.
/// [plan] says how a sleep landed: kept as a nap, or the main sleep with
/// the earlier one kept as a nap.
void sayRestSaved(
    ScaffoldMessengerState? m, WindowKind k, DateTime start, DateTime end,
    {ManualSleepPlan? plan}) {
  if (m == null) return;
  final mins = end.difference(start).inMinutes;
  final len = mins >= 60 ? '${mins ~/ 60}h ${mins % 60}m' : '${mins}m';
  final asNap = k != WindowKind.sleep || plan == ManualSleepPlan.becomeNap;
  final tail = plan == ManualSleepPlan.becomeNap
      ? ' · a longer sleep is the main one'
      : plan == ManualSleepPlan.becomeMain
          ? ' · the shorter sleep is now a nap'
          : '';
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text('${asNap ? 'Nap' : 'Sleep'} saved · '
        '${formatClockOf(start)} – ${formatClockOf(end)} · $len$tail'),
  ));
}

/// The activity filter: the chooser's sheet, header and rows, with the
/// chosen row white. [options] are (icon, name); the index picked, or null
/// when it was closed.
Future<int?> chooseActivityFilter(
  BuildContext c,
  List<(IconData, String)> options,
  int selected,
) =>
    AppSheet.open<int>(
      c,
      builder: (sheet) {
        final p = P.of(sheet);
        return ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheet).height * .86),
          child: Container(
            decoration: sheetGround,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: SH.toHandle - S.x1),
              const SheetHandle(),
              _sheetHeader(sheet, p, 'Activity',
                  leading: LucideIcons.x,
                  onLeading: () => Navigator.of(sheet).pop()),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.fromLTRB(PH.chooseMargin, S.x5,
                      PH.chooseMargin, S.x6 + MediaQuery.paddingOf(sheet).bottom),
                  children: [
                    for (var i = 0; i < options.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: PH.chooseGap),
                        child: Pressable(
                          onTap: () => Navigator.of(sheet).pop(i),
                          semanticLabel: options[i].$2,
                          child: Container(
                            height: PH.chooseRow,
                            padding: const EdgeInsets.symmetric(
                                horizontal: PH.chooseMargin),
                            decoration: BoxDecoration(
                              color: i == selected ? p.ink : PH.chooseRowFill,
                              borderRadius:
                                  BorderRadius.circular(PH.chooseRadius),
                            ),
                            child: Row(children: [
                              SizedBox(
                                width: PH.chooseIcon,
                                child: Icon(options[i].$1,
                                    size: I.lg,
                                    color: i == selected ? p.bg : p.ink3),
                              ),
                              const SizedBox(width: PH.chooseIconGap),
                              Expanded(
                                child: Text(
                                  options[i].$2.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: F.caps.copyWith(
                                      color: i == selected ? p.bg : p.ink),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ]),
          ),
        );
      },
      scroll: true,
      bare: true,
    );

/// The shared sheet ground and handle, then [child].
class _SheetFrame extends StatelessWidget {
  final Widget child;

  /// Taller, with the shorter handle of the detected-activity sheet.
  final bool compact;
  const _SheetFrame({required this.child, this.compact = false});

  @override
  Widget build(BuildContext c) {
    return FractionallySizedBox(
      heightFactor: compact ? .92 : .86,
      alignment: Alignment.bottomCenter,
      child: Container(
        decoration: sheetGround,
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: Column(
          children: [
            const SizedBox(height: SH.toHandle - S.x1),
            const SheetHandle(),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

class _AddActivitySheet extends StatefulWidget {
  final DateTime? now;
  final String? day;

  /// Set when this edits a saved session instead of adding one.
  final EditedSession? edit;

  /// The chart's heart rate and movement; the band's store when null.
  final HrReader? hr;
  final Future<List<MovePoint>> Function(int from, int to)? movement;
  const _AddActivitySheet(
      {this.now, this.day, this.edit, this.hr, this.movement});

  @override
  State<_AddActivitySheet> createState() => _AddActivitySheetState();
}

class _AddActivitySheetState extends State<_AddActivitySheet> {
  late DateTime _start, _end;
  Activity? _activity;

  /// A sleep or a nap, picked from the Sleep tab, in place of an activity.
  WindowKind? _sleep;
  bool _picking = false, _saving = false;
  String? _message;
  List<SessionSpan> _spans = const [];

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e == null) {
      _hourToNow();
    } else {
      _activity = e.activity;
      _start = e.start;
      _end = e.end;
    }
    _loadSpans();
  }

  /// This time of day on the asked day; now when none was asked for.
  DateTime get _on {
    final n = _now;
    final d = DateTime.tryParse(widget.day ?? '');
    if (d == null) return n;
    final at = DateTime(d.year, d.month, d.day, n.hour, n.minute);
    return at.isBefore(n) ? at : n;
  }

  /// An hour, ending at [_on] to the minute.
  void _hourToNow() {
    final n = _on;
    _end = DateTime(n.year, n.month, n.day, n.hour, n.minute);
    _start = DateTime(n.year, n.month, n.day, n.hour - 1, n.minute);
  }

  /// Last night: eight hours to 07:00, or to now on a morning before it.
  void _lastNight() {
    final on = _on, n = _now;
    var end = DateTime(on.year, on.month, on.day, 7);
    if (end.isAfter(n)) {
      end = DateTime(n.year, n.month, n.day, n.hour, n.minute);
    }
    _end = end;
    _start = DateTime(end.year, end.month, end.day, end.hour - 8, end.minute);
  }

  Future<void> _loadSpans() async {
    final repo = repoOf(context);
    if (repo == null) return;
    try {
      final s = await repo.savedSessionSpans();
      if (mounted) setState(() => _spans = s);
    } catch (_) {
      /* the write seam checks again */
    }
  }

  int get _startSec => _start.millisecondsSinceEpoch ~/ 1000;
  int get _endSec => _end.millisecondsSinceEpoch ~/ 1000;

  /// Why the window cannot be saved for what is picked, or null.
  String? get _problem {
    final k = _sleep;
    if (k != null) return windowProblem(k, _start, _end, _now);
    return validateManualWindow(
      startSec: _startSec,
      endSec: _endSec,
      nowSec: _now.millisecondsSinceEpoch ~/ 1000,
      existing: _spans,
      editingId: widget.edit?.id ?? manualSessionId(_startSec),
    )?.message;
  }

  bool get _chosen => _activity != null || _sleep != null;
  bool get _canSave => _chosen && _problem == null && !_saving;

  Future<void> _pickDate({required bool start}) async {
    final at = start ? _start : _end;
    final picked = await pickDate(context,
      initial: at,
      first: DateTime(2000),
      last: _now,
    );
    if (picked == null || !mounted) return;
    setState(() {
      final moved = DateTime(
        picked.year,
        picked.month,
        picked.day,
        at.hour,
        at.minute,
      );
      if (start) {
        final span = _end.difference(_start);
        _start = moved;
        _end = _start.add(span);
      } else {
        _end = moved;
      }
    });
  }

  Future<void> _pickTime({required bool start}) async {
    final at = start ? _start : _end;
    final picked = await pickTime(
      context,
      initial: TimeOfDay(hour: at.hour, minute: at.minute),
      title: start ? 'Start time' : 'End time',
    );
    if (picked == null || !mounted) return;
    setState(() {
      final moved = DateTime(
        at.year,
        at.month,
        at.day,
        picked.hour,
        picked.minute,
      );
      if (start) {
        final span = _end.difference(_start);
        _start = moved;
        _end = _start.add(span);
      } else {
        // Past midnight: a late run that finishes at 00:20 is the next day.
        _end = moved.isAfter(_start)
            ? moved
            : DateTime(
                at.year,
                at.month,
                at.day + 1,
                picked.hour,
                picked.minute,
              );
      }
    });
  }

  void _choose(ActivityChoice r) {
    setState(() {
      _picking = false;
      _message = null;
      final was = _sleep;
      _activity = r.activity;
      _sleep = r.sleep;
      // A sleep starts from last night; leaving one goes back to the hour.
      if (_sleep == WindowKind.sleep && was != WindowKind.sleep) _lastNight();
      if (_sleep != WindowKind.sleep && was == WindowKind.sleep) _hourToNow();
    });
  }

  Future<void> _save() async {
    if (!_canSave) return;
    if (_sleep != null) return _saveSleep(_sleep!);
    final repo = repoOf(context);
    final a = _activity;
    if (repo == null || a == null) return;
    final nav = Navigator.of(context);
    final app = appOf(context);
    final l = AppLocalizations.of(context);
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final edit = widget.edit;
      final r = edit == null
          ? await repo.logManualWorkout(
              startTs: _startSec,
              endTs: _endSec,
              type: a.typeKey,
            )
          : await repo.setWorkoutWindow(
              edit.id,
              startTs: _startSec,
              endTs: _endSec,
              type: a.typeKey,
            );
      await HealthExporter.exportWorkoutId(
        (r['workout_id'] ?? widget.edit?.id) as String?,
      );
      app?.insightsRevision.value++;
      if (r['unscored'] == true) {
        // Saved, with only its times: say so rather than pop silently.
        if (!mounted) return;
        setState(() {
          _saving = false;
          _message =
              l?.logWorkoutUnscoredSaved ??
              'Saved. No heart rate was recorded over that window, so it has '
                  'no strain and no calorie figure — the times are all this '
                  'one carries.';
        });
        return;
      }
      nav.pop(true);
    } on ManualWindowException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = e.error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message =
            l?.logWorkoutCouldNotSave ?? 'Could not save that — try again.';
      });
    }
  }

  /// A sleep is the night it ends on, re-derived from the window; a nap is a
  /// manual nap on the day it starts, and the day's naps re-read.
  Future<void> _saveSleep(WindowKind k) async {
    final app = appOf(context);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      // The window is saved at once; the re-analysis lands on its own.
      final plan = await saveRestWindow(app, k, _start, _end);
      sayRestSaved(messenger, k, _start, _end, plan: plan);
      nav.pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Could not save that — try again.';
      });
    }
  }

  @override
  Widget build(BuildContext c) {
    return _SheetFrame(
      child: _picking
          ? ActivityChooser(
              sleep: widget.edit == null,
              onPick: _choose,
              onBack: () => setState(() => _picking = false),
            )
          : _form(c, P.of(c)),
    );
  }

  // ── page one: the form ───────────────────────────────────────────────────
  Widget _form(BuildContext c, P p) {
    final l = AppLocalizations.of(c);
    final bad = _problem;
    final a = _activity;
    final k = _sleep ?? (_activity != null ? WindowKind.workout : null);
    final name = _sleep == WindowKind.sleep
        ? 'Sleep'
        : (_sleep == WindowKind.nap ? 'Nap' : a?.displayName(c));
    final icon = _sleep == WindowKind.sleep
        ? ActIcons.sleep
        : (_sleep == WindowKind.nap ? ActIcons.nap : a?.icon);
    return Column(
      children: [
        _sheetHeader(
          c,
          p,
          widget.edit == null ? 'Add activity' : 'Edit activity',
          leading: LucideIcons.x,
          onLeading: () => Navigator.of(c).pop(),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x5, S.x4, S.x6),
            children: [
              Pressable(
                onTap: () => setState(() => _picking = true),
                semanticLabel: 'Select activity',
                child: Container(
                  height: S.x12 + S.x2,
                  padding: const EdgeInsets.symmetric(horizontal: S.x5),
                  decoration: BoxDecoration(
                    color: p.ink.withValues(alpha: .11),
                    borderRadius: R.rLg,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon ?? ActIcons.walking,
                        size: I.md,
                        color: p.ink2,
                      ),
                      const SizedBox(width: S.x5),
                      Expanded(
                        child: Text(
                          (name ?? 'Select activity').toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: F.caps.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.6,
                          ),
                        ),
                      ),
                      BoldChevron(left: false, height: S.x4, color: p.ink),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: S.x8),
              _rule(p, 'Time'),
              const SizedBox(height: S.x8),
              // The heart rate across the window, its lines to drag, and the
              // wrist's movement under it: the times are set where they show.
              if (k != null) ...[
                ActivityWindowChart(
                  start: _startSec,
                  end: _endSec,
                  hr: widget.hr,
                  movement: widget.movement,
                  latest: _now.millisecondsSinceEpoch ~/ 1000,
                  onChanged: (s, e) => setState(() {
                    _start = DateTime.fromMillisecondsSinceEpoch(s * 1000);
                    _end = DateTime.fromMillisecondsSinceEpoch(e * 1000);
                  }),
                ),
                const SizedBox(height: S.x4),
              ],
              _timeRow(c, p, 'Start Time', _start, true),
              const SizedBox(height: S.x4),
              _timeRow(c, p, 'End Time', _end, false),
              if (bad != null && _chosen) ...[
                const SizedBox(height: S.x5),
                Text(
                  bad,
                  style: F.cap.copyWith(color: p.on(C.strainDown), height: 1.4),
                ),
              ],
              if (_message != null) ...[
                const SizedBox(height: S.x5),
                Text(
                  _message!,
                  style: F.cap.copyWith(color: p.ink2, height: 1.4),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
              S.x6, S.x2, S.x6, S.x6 + MediaQuery.paddingOf(c).bottom),
          child: _SaveButton(
            label: _saving ? (l?.logWorkoutSaving ?? 'Saving…') : 'Save',
            enabled: _canSave,
            onTap: _save,
          ),
        ),
      ],
    );
  }

  /// "Start Time" and its moment on one pill, "23 Aug at 7:12 AM": the day
  /// opens the calendar, the time the clock.
  Widget _timeRow(BuildContext c, P p, String label, DateTime at, bool start) {
    final l = AppLocalizations.of(c);
    final style =
        F.num(F.body).copyWith(color: p.ink, fontWeight: FontWeight.w700);
    final day = '${at.day} ${monthShortName(at.month, l)}';
    final time = formatClock(at.hour, at.minute);
    return Row(
      children: [
        const SizedBox(width: S.x4),
        Expanded(
          child: Text(label, style: F.body.copyWith(color: p.ink)),
        ),
        Container(
          height: S.x8 + S.x1,
          decoration: BoxDecoration(
            color: p.ink.withValues(alpha: .11),
            borderRadius: R.rSm,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Pressable(
              onTap: () => _pickDate(start: start),
              semanticLabel: '$label, date: $day',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(S.x3, 0, S.half, 0),
                child: Center(child: Text('$day at', style: style)),
              ),
            ),
            Pressable(
              onTap: () => _pickTime(start: start),
              semanticLabel: '$label, time: $time',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(S.half, 0, S.x3, 0),
                child: Center(child: Text(time, style: style)),
              ),
            ),
          ]),
        ),
        const SizedBox(width: S.x4),
      ],
    );
  }
}

Widget _sheetHeader(
  BuildContext c,
  P p,
  String title, {
  required IconData leading,
  required VoidCallback onLeading,
  Widget? trailing,
  TextStyle? titleStyle,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(S.x3, S.x2, S.x3, 0),
    child: SizedBox(
      height: S.tap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Semantics(
            header: true,
            child: Text(
              title.toUpperCase(),
              style: (titleStyle ??
                      F.cap.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                      ))
                  .copyWith(color: p.ink),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Pressable(
              onTap: onLeading,
              semanticLabel: leading == LucideIcons.x ? 'Close' : 'Back',
              child: SizedBox(
                width: S.tap,
                height: S.tap,
                child: Icon(leading, size: I.lg, color: p.ink),
              ),
            ),
          ),
          if (trailing != null)
            Align(alignment: Alignment.centerRight, child: trailing),
        ],
      ),
    ),
  );
}

Widget _rule(P p, String text) => Row(
  children: [
    Text(text.toUpperCase(), style: F.over.copyWith(color: p.ink2)),
    const SizedBox(width: S.x3),
    Expanded(child: Container(height: 1, color: p.ink.withValues(alpha: .12))),
  ],
);

/// SELECT YOUR ACTIVITY: every activity, searchable, under ALL, STRAIN and
/// RECOVERY tabs, and a SLEEP tab with a sleep and a nap when [sleep] is set.
/// Add Activity shows it as its second page; Start Activity on a sheet.
class ActivityChooser extends StatefulWidget {
  final ValueChanged<ActivityChoice> onPick;
  final VoidCallback onBack;

  /// Offer the Sleep tab.
  final bool sleep;

  /// A close cross in the corner rather than a back chevron.
  final bool close;

  /// The detected-activity form of the list: this line in place of the tabs,
  /// [recent] on a row of its own above the rest, and the rows smaller.
  final String? note;
  final Activity? recent;

  /// The detector's own reading of the bout, above [recent].
  final Activity? guess;

  /// With [note]: a bin in the corner, for what was not an activity at all.
  final VoidCallback? onDiscard;

  const ActivityChooser({
    super.key,
    required this.onPick,
    required this.onBack,
    this.sleep = true,
    this.close = false,
    this.note,
    this.recent,
    this.guess,
    this.onDiscard,
  });

  @override
  State<ActivityChooser> createState() => _ActivityChooserState();
}

class _ActivityChooserState extends State<ActivityChooser> {
  String _q = '';
  int _tab = 0;

  /// Recovery work is the still kind (stretching, yoga, breathwork); the rest
  /// is strain. Sleep is a sleep or a nap, entered by its times.
  List<String> get _tabs => [
    'All',
    'Strain',
    'Recovery',
    if (widget.sleep) 'Sleep',
  ];

  bool get _detected => widget.note != null;

  Widget _row(
    BuildContext c,
    P p,
    IconData icon,
    String name,
    VoidCallback onTap, {
    VoidCallback? onLongPress,
  }) => Padding(
    padding: EdgeInsets.only(bottom: _detected ? PH.pickGap : PH.chooseGap),
    child: Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      semanticLabel: name,
      child: Container(
        height: _detected ? PH.pickRow : PH.chooseRow,
        padding: EdgeInsets.symmetric(
          horizontal: _detected ? PH.pickPad : PH.chooseMargin,
        ),
        decoration: BoxDecoration(
          color: _detected ? p.ink.withValues(alpha: .06) : PH.chooseRowFill,
          borderRadius: _detected
              ? R.rMd
              : BorderRadius.circular(PH.chooseRadius),
        ),
        child: Row(
          children: [
            SizedBox(
              width: _detected ? I.lg : PH.chooseIcon,
              child: Icon(
                icon,
                size: _detected ? I.lg : PH.chooseIcon,
                color: p.ink,
              ),
            ),
            SizedBox(width: _detected ? PH.pickPad : PH.chooseIconGap),
            Expanded(
              child: Text(
                name.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _detected
                    ? PH.kicker.copyWith(color: p.ink)
                    : F.caps.copyWith(color: p.ink),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _detectedRule(P p, String text) => Row(
    children: [
      Text(text, style: PH.pickRule.copyWith(color: p.ink3)),
      const SizedBox(width: S.x3),
      Expanded(
        child: Container(height: PH.hair, color: p.ink.withValues(alpha: .12)),
      ),
    ],
  );

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final q = _q.trim().toLowerCase();
    final sleepTab = widget.sleep && _tab == 3;
    final items = sleepTab
        ? const <Activity>[]
        : ([
            for (final a in allActivities)
              if (_tab == 0 || (_tab == 1) == (a.track != Track.stillness))
                if (q.isEmpty ||
                    a.displayName(c).toLowerCase().contains(q) ||
                    a.name.toLowerCase().contains(q))
                  a,
          ]..sort((x, y) => x.displayName(c).compareTo(y.displayName(c))));
    // A sleep and a nap lead the list on All as well as filling the Sleep tab:
    // they are what most people reach for first.
    final sleeps = [
      for (final (k, icon, name) in const [
        (WindowKind.sleep, ActIcons.sleep, 'Sleep'),
        (WindowKind.nap, ActIcons.nap, 'Nap'),
      ])
        if (widget.sleep &&
            (sleepTab || _tab == 0) &&
            (q.isEmpty || name.toLowerCase().contains(q)))
          (k, icon, name),
    ];
    final pinned = sleepTab ? const [] : sleeps;
    final empty = sleepTab ? sleeps.isEmpty : items.isEmpty && pinned.isEmpty;
    // The detected form's list opens with these, and they scroll with it.
    final guess = widget.guess;
    final recent =
        widget.recent?.typeKey == guess?.typeKey ? null : widget.recent;
    final head = <Widget>[
      if (_detected) ...[
        if (guess != null && q.isEmpty) ...[
          _detectedRule(p, 'BEST GUESS'),
          const SizedBox(height: PH.ruleToPick),
          _row(
            c,
            p,
            guess.icon,
            guess.displayName(c),
            () => widget.onPick((activity: guess, sleep: null)),
          ),
          const SizedBox(height: PH.pickToRule),
        ],
        if (recent != null && q.isEmpty) ...[
          _detectedRule(p, 'MOST RECENT'),
          const SizedBox(height: PH.ruleToPick),
          _row(
            c,
            p,
            recent.icon,
            recent.displayName(c),
            () => widget.onPick((activity: recent, sleep: null)),
          ),
          const SizedBox(height: PH.pickToRule),
        ],
        _detectedRule(p, 'ALL A-Z'),
        const SizedBox(height: PH.ruleToPick),
      ],
    ];
    return Column(
      children: [
        _sheetHeader(
          c,
          p,
          'Select your activity',
          leading: widget.close ? LucideIcons.x : LucideIcons.chevronLeft,
          onLeading: widget.onBack,
          titleStyle: _detected ? PH.pickTitle : null,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            // The person's own type, made here and picked at once.
            Pressable(
              onTap: () async {
                final a = await createCustomActivity(c);
                if (a != null) widget.onPick((activity: a, sleep: null));
              },
              semanticLabel: 'Create activity type',
              child: SizedBox(
                width: S.tap,
                height: S.tap,
                child: Icon(LucideIcons.plus, size: I.lg, color: p.ink),
              ),
            ),
            if (widget.onDiscard != null)
              Pressable(
                onTap: widget.onDiscard,
                semanticLabel:
                    AppLocalizations.of(c)?.activityNotAWorkout ??
                    'Not a workout',
                child: SizedBox(
                  width: S.tap,
                  height: S.tap,
                  child: Icon(LucideIcons.trash2, size: I.md, color: p.ink3),
                ),
              ),
          ]),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            _detected ? S.x4 : PH.chooseMargin,
            _detected ? S.x2 + S.hair : S.x5,
            _detected ? S.x4 : PH.chooseMargin,
            _detected ? 0 : S.x3,
          ),
          child: Container(
                  height: _detected ? PH.pickSearch : PH.chooseSearch,
                  padding: EdgeInsets.symmetric(
                      horizontal: _detected ? S.x3 + S.half : S.x4),
                  decoration: BoxDecoration(
                    color: PH.pickGround,
                    borderRadius: _detected
                        ? R.rMd
                        : BorderRadius.circular(PH.chooseRadius),
                    border: Border.all(
                      color: p.ink.withValues(alpha: .08),
                      width: PH.hair,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.search, size: I.sm, color: p.ink2),
                      const SizedBox(width: S.x2),
                      Expanded(
                        child: AppField(
                          bare: true,
                          semanticLabel: 'Search for Activities',
                          textStyle: PH.pickField,
                          onChanged: (v) => setState(() => _q = v),
                          hint: 'Search for Activities',
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        if (widget.note case final note?)
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(note, style: PH.pickNote.copyWith(color: p.ink2)),
            ),
          )
        else
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Row(
            children: [
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: Pressable(
                    onTap: () => setState(() => _tab = i),
                    semanticLabel: _tabs[i],
                    child: SizedBox(
                      height: S.tap,
                      child: Center(
                        child: IntrinsicWidth(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                _tabs[i].toUpperCase(),
                                textAlign: TextAlign.center,
                                style: F.caps.copyWith(
                                  color: i == _tab ? p.ink : p.ink2,
                                ),
                              ),
                              const SizedBox(height: S.x1),
                              Container(
                                height: 2,
                                color: i == _tab
                                    ? p.ink
                                    : const Color(0x00000000),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (!_detected)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                PH.chooseMargin, S.x2, PH.chooseMargin, S.x2),
            child: _rule(p, sleepTab ? 'Sleep' : 'All A-Z'),
          ),
        Expanded(
          child: empty
              ? Padding(
                  padding: const EdgeInsets.all(S.x6),
                  child: Text(
                    'No activity by that name',
                    style: F.body.copyWith(color: p.ink3),
                  ),
                )
              : sleepTab
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(
                      PH.chooseMargin, S.x2, PH.chooseMargin, S.x6),
                  children: [
                    for (final (k, icon, name) in sleeps)
                      _row(
                        c,
                        p,
                        icon,
                        name,
                        () => widget.onPick((activity: null, sleep: k)),
                      ),
                  ],
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    _detected ? S.x4 : PH.chooseMargin,
                    _detected ? S.x1 : S.x2,
                    _detected ? S.x4 : PH.chooseMargin,
                    S.x6,
                  ),
                  itemCount: head.length + pinned.length + items.length,
                  itemBuilder: (_, n) {
                    if (n < head.length) return head[n];
                    final at = n - head.length;
                    if (at < pinned.length) {
                      final (k, icon, name) = pinned[at];
                      return _row(c, p, icon, name,
                          () => widget.onPick((activity: null, sleep: k)));
                    }
                    final i = at - pinned.length;
                    final a = items[i];
                    return _row(
                      c,
                      p,
                      a.icon,
                      a.displayName(c),
                      () => widget.onPick((activity: a, sleep: null)),
                      // A custom type is removed with a long press; sessions
                      // already logged under it keep their name.
                      onLongPress: !isCustomActivity(a.typeKey)
                          ? null
                          : () async {
                              final ok = await confirmRemove(
                                c,
                                title: 'Remove ${a.name}?',
                                body: 'It leaves the list. Sessions you '
                                    'logged as ${a.name} keep their name.',
                                remove: 'Remove',
                              );
                              if (ok && mounted) {
                                setState(() => removeCustomActivity(a.typeKey));
                              }
                            },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// The sheet's one action: an outline until it can be pressed, then a white
/// pill.
class _SaveButton extends StatelessWidget {
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  const _SaveButton({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: enabled ? onTap : null,
      semanticLabel: label,
      child: Container(
        height: S.x12 + S.x1 + S.half,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: enabled ? p.ink : const Color(0x00000000),
          borderRadius: R.rButton,
          border: Border.all(
            color: enabled ? p.ink : p.ink.withValues(alpha: .3),
            width: 2,
          ),
        ),
        child: Text(
          label.toUpperCase(),
          style: F.cap.copyWith(
            color: enabled ? p.inkOn(p.ink) : p.ink.withValues(alpha: .4),
            fontWeight: FontWeight.w800,
            letterSpacing: 1.6,
          ),
        ),
      ),
    );
  }
}
