// STRESS MONITOR — a 0–3 reading for every minute of the day, from heart rate
// and HRV against your own last 14 days, with motion taken out (see
// `compute/stress_monitor.dart` for the arithmetic).
//
// The gauge reads the end of the day, or the minute under your finger. The
// chart is the day: sleep shaded, workouts marked, the line coloured by how
// high it is. Under it, how long the day spent at each level against a typical
// one. When there is no baseline yet the screen says so; it does not guess.

import 'dart:async';
import 'dart:isolate';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../compute/sleep_stress.dart';
import '../../compute/stress_monitor.dart';
import '../../data/day_label.dart';
import '../../data/day_naps.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../sync/sync_policy.dart' show ViewRefreshPolicy;
import '../activity/catalogue.dart' show activityByName, kUnknownActivityIcon;
import '../../state/clock_format.dart';
import '../ui2.dart';
import 'calibration.dart' show CalibrationStrip, Milestone;
import 'coach_here.dart' show CoachHere;
import 'home/home_energy.dart' show sleepZoneFill;
import 'home_screen.dart' show go, monthShortName, pad, repoOf, weekdayShortName;
import 'trend_view.dart' show TrendViewScreen, shiftDay;

/// The colour of a score: blue when calm, through green and a warm yellow, to
/// orange at the top of the scale.
Color stressColor(double score) {
  const stops = [C.stressLow, C.stressMedium, C.stressWarm, C.stressHigh];
  final t = score.clamp(0.0, 3.0);
  final i = math.min(2, t.floor());
  return Color.lerp(stops[i], stops[i + 1], t - i)!;
}

/// A level's colour, on every screen that splits stress into three.
Color stressLevelColor(StressLevel l) => switch (l) {
      StressLevel.low => C.stressLow,
      StressLevel.medium => C.stressMedium,
      StressLevel.high => C.stressHigh,
    };

String _levelName(StressLevel l) => switch (l) {
      StressLevel.low => 'LOW',
      StressLevel.medium => 'MEDIUM',
      StressLevel.high => 'HIGH',
    };

String _clock(int minuteOfDay) => formatAxisClock(minuteOfDay);

/// Which minutes of a day a stress card reads: all of them, the awake ones
/// outside workouts, or the ones asleep (the reference's Total day, Non
/// activity and Sleep cards).
enum StressPart { total, nonActivity, sleep }

/// A minute's place in the day, for [StressPart].
const _kAwakeMin = 0, _kSleepMin = 1, _kActiveMin = 2;

/// [scores] with every minute outside [part] left unscored.
List<double?> _only(List<double?> scores, List<int> mask, StressPart part) {
  if (part == StressPart.total) return scores;
  final want = part == StressPart.sleep ? _kSleepMin : _kAwakeMin;
  return [
    for (var i = 0; i < scores.length; i++)
      i < mask.length && mask[i] == want ? scores[i] : null,
  ];
}

/// Scored minutes a part needs before its share is read at all.
const kStressPartMinScored = 30;

int _scoredIn(List<double?> s) => s.where((x) => x != null).length;

/// A workout on the day, in minutes since midnight.
class StressSession {
  final int from, to;
  final String type;
  const StressSession(this.from, this.to, this.type);
}

/// Everything the screen draws for one day.
class StressMonitorData {
  final String day;

  /// One score per minute; null where there is no heart rate or no baseline.
  /// What every figure and total is read from.
  final List<double?> scores;

  final StressBaseline? baseline;

  /// Sleep, as [from, to) minute ranges.
  final List<(int, int)> sleep;

  /// The ones of [sleep] that are naps.
  final Set<(int, int)> naps;
  final List<StressSession> sessions;
  final ({int low, int medium, int high}) minutes;

  /// The same minutes outside workouts and sleep, and during sleep.
  final ({int low, int medium, int high}) nonActivity, asleep;

  /// The average day's minutes at each level over the days before, or null
  /// with fewer than three days to average.
  final ({double low, double medium, double high})? typical;
  final ({double low, double medium, double high})? typicalNonActivity,
      typicalSleep;

  /// With no baseline yet: how many of the days before it could use, out of
  /// [kStressBaselineDays].
  final int usableDays;

  const StressMonitorData({
    required this.day,
    required this.scores,
    required this.baseline,
    this.sleep = const [],
    this.naps = const {},
    this.sessions = const [],
    this.minutes = (low: 0, medium: 0, high: 0),
    this.nonActivity = (low: 0, medium: 0, high: 0),
    this.asleep = (low: 0, medium: 0, high: 0),
    this.typical,
    this.typicalNonActivity,
    this.typicalSleep,
    this.usableDays = 0,
  });

  /// The last minute that has a score: where the day "is" for the gauge.
  int? get last {
    for (var i = scores.length - 1; i >= 0; i--) {
      if (scores[i] != null) return i;
    }
    return null;
  }
}

/// Minutes a day needs scored before its share of high stress (or its mean) is
/// read: the same six hours the typical-day split asks for.
const kStressDayMinScored = 360;

double _highPct(List<double?> scores) {
  final m = stressMinutes(scores);
  return m.high / (m.low + m.medium + m.high) * 100;
}

double _meanScore(List<double?> scores) {
  final xs = [for (final s in scores) ?s];
  return xs.reduce((a, b) => a + b) / xs.length;
}

/// Marks in [asleep] every minute of [d] inside a night that ended on its day
/// or starts on its evening ([nights] keyed by wake day), so the chart can
/// shade the sleep. The scores themselves stay on the waking baseline.
void _markNights(
    StressDayInput d, Map<String, NightWindow> nights, List<bool> asleep) {
  for (final wake in [d.day, shiftDay(d.day, 1)]) {
    final night = nights[wake];
    if (night == null) continue;
    for (var ts = night.onset; ts < night.wake; ts += 60) {
      final at = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
      if (dayLabelOf(at) != d.day) continue;
      asleep[at.hour * 60 + at.minute] = true;
    }
  }
}

/// Reads and scores days, keeping each day's series so paging back and forth
/// does not decode the same bundle twice.

class StressSource {
  final LocalRepository repo;
  StressSource(this.repo);

  final _inputs = <String, Future<StressDayInput?>>{};
  final _timelines = <String, Future<Map<String, dynamic>?>>{};

  Future<Map<String, dynamic>?> _timeline(String day) =>
      _timelines[day] ??= () async {
        try {
          final t = await repo.getDayTimeline(day);
          // A bundle served in place of the day asked for is not that day.
          return t['date'] == day ? t : null;
        } catch (e) {
          // Not kept: a read that failed while a sync was writing (the first
          // open after waking) would otherwise stay empty for as long as the
          // source lives.
          debugPrint('[OpenStrap] [stress] $day read failed: $e');
          forget(day);
          return null;
        }
      }();

  /// Drops what was read for [day], so the next read sees what has been
  /// stored since: a day still being recorded changes under a long-lived
  /// source (Home keeps one), and a stale copy read as NO DATA all day.
  void forget(String day) {
    _inputs.remove(day);
    _timelines.remove(day);
  }

  Future<StressDayInput?> _input(String day) => _inputs[day] ??= () async {
        final t = await _timeline(day);
        return t == null ? null : StressDayInput.fromTimeline(day, t);
      }();

  /// The night that ended on [day], or null.
  Future<NightWindow?> _night(String day) async {
    final w = ((await _timeline(day))?['sleep'] as List?)?.whereType<Map>().firstOrNull;
    final on = w?['onset_ts'], off = w?['wake_ts'];
    if (on is! num || off is! num || off <= on) return null;
    return (onset: on.toInt(), wake: off.toInt());
  }

  /// The nights that ended on any of [days], by wake day.
  Future<Map<String, NightWindow>> _nights(Iterable<String> days) async {
    final got = await Future.wait([for (final d in days) _night(d)]);
    return {
      for (final (i, d) in days.indexed) d: ?got[i],
    };
  }

  /// High sleep stress for the night that ended on [day], scored the way the
  /// Stress Monitor scores every minute: against the waking baseline of the
  /// two weeks before. Null when it cannot be said (see [sleepStress]).
  Future<SleepStress?> sleepStressOf(String day) async {
    try {
      final back = [for (var i = 1; i <= 14; i++) shiftDay(day, -i)];
      final all = {day, ...back};
      final got = await Future.wait([for (final d in all) _input(d)]);
      final days = {
        for (final (i, d) in all.indexed) if (got[i] != null) d: got[i]!,
      };
      final night = await _night(day);
      if (night == null) return null;
      final base = stressBaseline([for (final d in back) ?days[d]]);
      if (base == null) return null;
      return sleepStress(night, const [], days, baseline: base);
    } catch (_) {
      return null;
    }
  }

  /// The share of each of [days] in the high stress zone, 0–100, each against
  /// the two weeks before it. A day with too little scored is left out. The
  /// scoring runs off the UI isolate: this is a season of minutes.
  Future<Map<String, double>> highPctByDay(List<String> days) =>
      _perDay(days, _highPct);

  /// Each of [days]' mean score, 0–3, on the same terms as [highPctByDay].
  Future<Map<String, double>> avgByDay(List<String> days) =>
      _perDay(days, _meanScore);

  /// Each of [days]' minutes at each level, on the same terms as
  /// [highPctByDay]: Trend View's total-day stress.
  Future<Map<String, ({int low, int medium, int high})>> minutesByDay(
          List<String> days,
          {StressPart part = StressPart.total}) =>
      _perDay(days, stressMinutes, part: part);

  /// Each of [days]' minute-by-minute place in the day (awake, asleep or in
  /// a workout), for the cards that read a part of it. A night belongs to
  /// the day it ended on or the evening it began.
  Future<Map<String, List<int>>> _masks(Iterable<String> days) async {
    final list = days.toList();
    final nights = await _nights({
      for (final d in list) ...[d, shiftDay(d, 1)],
    });
    final out = <String, List<int>>{};
    for (final d in list) {
      final input = await _input(d);
      if (input == null) continue;
      final asleep = [...input.asleep];
      _markNights(input, nights, asleep);
      out[d] = [for (final a in asleep) a ? _kSleepMin : _kAwakeMin];
    }
    if (list.isEmpty) return out;
    // Workouts, in one read over the whole span.
    final first = localDayStartSec(list.reduce((a, b) => a.compareTo(b) < 0 ? a : b));
    final lastDay = list.reduce((a, b) => a.compareTo(b) > 0 ? a : b);
    final end = localDayEndSec(lastDay);
    if (first == null || end == null) return out;
    try {
      final rows = await repo.getSessions(
          from: first, to: end - 1, includeDetected: false);
      for (final r in rows) {
        final a = r['start_ts'], b = r['end_ts'];
        if (a is! num || b is! num) continue;
        for (final d in list) {
          final m = out[d], ds = localDayStartSec(d);
          if (m == null || ds == null) continue;
          final from = math.max(a.toInt(), ds), to = math.min(b.toInt(), ds + 86400);
          for (var t = from; t < to; t += 60) {
            final i = (t - ds) ~/ 60;
            if (i >= 0 && i < m.length && m[i] == _kAwakeMin) m[i] = _kActiveMin;
          }
        }
      }
    } catch (_) {
      // Without the workouts the card reads every awake minute.
    }
    return out;
  }

  Future<Map<String, T>> _perDay<T>(
      List<String> days, T Function(List<double?>) read,
      {StressPart part = StressPart.total}) async {
    final masks = part == StressPart.total ? null : await _masks(days);
    final inputs = <String, StressDayInput>{};
    final need = {
      for (final d in days)
        for (var i = 0; i <= 14; i++) shiftDay(d, -i),
    };
    for (final d in need) {
      final got = await _input(d);
      if (got != null) inputs[d] = got;
    }
    final want = [...days];
    final prior = {
      for (final d in want)
        d: [for (var i = 1; i <= 14; i++) shiftDay(d, -i)],
    };
    return Isolate.run(() {
      final out = <String, T>{};
      for (final d in want) {
        final today = inputs[d];
        if (today == null) continue;
        final base = stressBaseline([for (final p in prior[d]!) ?inputs[p]]);
        if (base == null) continue;
        final scores = stressScores(today, base);
        if (_scoredIn(scores) < kStressDayMinScored) continue;
        final mask = masks?[d];
        if (part != StressPart.total && mask == null) continue;
        final sub = mask == null ? scores : _only(scores, mask, part);
        if (part == StressPart.total || _scoredIn(sub) >= kStressPartMinScored) {
          out[d] = read(sub);
        }
      }
      return out;
    });
  }

  Future<StressMonitorData> load(String day) async {
    final wanted = [
      day,
      shiftDay(day, 1), // the night starting this evening ends there
      for (var i = 1; i <= 14; i++) shiftDay(day, -i),
    ];
    final fetched = await Future.wait([for (final d in wanted) _input(d)]);
    final today = fetched.first;
    final prior = [for (final d in fetched.skip(2)) ?d];
    final baseline = stressBaseline(prior);
    if (today == null || baseline == null) {
      return StressMonitorData(
          day: day,
          scores: List.filled(1440, null),
          baseline: baseline,
          usableDays: stressUsableDays(prior));
    }
    final nights = await _nights(wanted);
    final scores = stressScores(today, baseline);
    final asleep = [...today.asleep];
    _markNights(today, nights, asleep);
    // Today's naps are sleep too, for the bands and the Sleep part. The
    // waking baseline and the days before are left as they were built.
    final napMinutes = <int>{};
    for (final n in await dayNapsOf(repo, day)) {
      final a = n['start'], b = n['end'];
      if (a is! num || b is! num) continue;
      for (var ts = a.toInt(); ts < b.toInt(); ts += 60) {
        final at = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
        if (dayLabelOf(at) != day) continue;
        final i = at.hour * 60 + at.minute;
        asleep[i] = true;
        napMinutes.add(i);
      }
    }

    // How a typical day splits, from the days before, on the same baseline,
    // and the same for the minutes outside workouts and the ones asleep.
    final priorDays = [for (var i = 1; i <= 14; i++) shiftDay(day, -i)];
    final masks = await _masks([day, ...priorDays]);
    final priorScores = [
      for (final (i, d) in priorDays.indexed)
        if (fetched[i + 2] != null)
          (scores: stressScores(fetched[i + 2]!, baseline), mask: masks[d]),
    ].where((x) => _scoredIn(x.scores) >= kStressDayMinScored).toList();
    ({double low, double medium, double high})? typicalOf(StressPart part) {
      final spent = [
        for (final x in priorScores)
          if (part == StressPart.total)
            stressMinutes(x.scores)
          else if (x.mask != null &&
              _scoredIn(_only(x.scores, x.mask!, part)) >= kStressPartMinScored)
            stressMinutes(_only(x.scores, x.mask!, part)),
      ];
      return spent.length < 3
          ? null
          : (
              low: spent.fold<double>(0, (a, m) => a + m.low) / spent.length,
              medium: spent.fold<double>(0, (a, m) => a + m.medium) / spent.length,
              high: spent.fold<double>(0, (a, m) => a + m.high) / spent.length,
            );
    }

    final mask = masks[day];
    if (mask != null) {
      for (final i in napMinutes) {
        if (mask[i] == _kAwakeMin) mask[i] = _kSleepMin;
      }
    }
    ({int low, int medium, int high}) partOf(StressPart part) =>
        mask == null ? (low: 0, medium: 0, high: 0) : stressMinutes(_only(scores, mask, part));

    final sleep = <(int, int)>[];
    int? from;
    for (var i = 0; i <= 1440; i++) {
      final on = i < 1440 && asleep[i];
      if (on && from == null) from = i;
      if (!on && from != null) {
        sleep.add((from, i));
        from = null;
      }
    }

    return StressMonitorData(
      day: day,
      scores: scores,
      baseline: baseline,
      sleep: sleep,
      naps: {
        for (final s in sleep)
          if ([for (var i = s.$1; i < s.$2; i++) i].every(napMinutes.contains)) s,
      },
      sessions: await _sessions(day),
      minutes: stressMinutes(scores),
      nonActivity: partOf(StressPart.nonActivity),
      asleep: partOf(StressPart.sleep),
      typical: typicalOf(StressPart.total),
      typicalNonActivity: typicalOf(StressPart.nonActivity),
      typicalSleep: typicalOf(StressPart.sleep),
    );
  }

  Future<List<StressSession>> _sessions(String day) async {
    final a = localDayStartSec(day), b = localDayEndSec(day);
    if (a == null || b == null) return const [];
    try {
      final rows = await repo.getSessions(from: a, to: b - 1, includeDetected: false);
      return [
        for (final r in rows)
          if (r['start_ts'] is num && r['end_ts'] is num)
            StressSession(
              ((r['start_ts'] as num).toInt() - a) ~/ 60,
              ((r['end_ts'] as num).toInt() - a) ~/ 60,
              (r['type'] ?? 'Workout').toString(),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// The day's stretches under a stress line showing minutes [from] to [to]:
/// sleep a soft block with a bar along its top, a workout a faint span marked
/// above in blue. [StressMarks] puts the icons over them.
void paintStressBands(Canvas canvas, Rect plot, double Function(int) xOf,
    StressMonitorData d, int from, int to) {
  for (final (a, b) in d.sleep) {
    if (b <= from || a > to) continue;
    final x1 = xOf(math.max(a, from) - from), x2 = xOf(math.min(b, to) - from);
    if (x2 <= x1) continue;
    canvas.drawRect(Rect.fromLTRB(x1, plot.top, x2, plot.bottom),
        Paint()..color = sleepZoneFill(C.stressLow));
    canvas.drawLine(Offset(x1, plot.top), Offset(x2, plot.top),
        Paint()..color = C.stressLow..strokeWidth = 2);
  }
  for (final s in d.sessions) {
    if (s.to < from || s.from > to) continue;
    final x1 = xOf(math.max(s.from, from) - from);
    final x2 = math.max(xOf(math.min(s.to, to) - from), x1 + 2);
    canvas.drawRect(Rect.fromLTRB(x1, plot.top, x2, plot.bottom),
        Paint()..color = C.dialStrain.withValues(alpha: .10));
    canvas.drawLine(Offset(x1, plot.top - 3), Offset(x2, plot.top - 3),
        Paint()..color = C.dialStrain..strokeWidth = 3);
  }
}

/// The icon of every sleep, nap and workout, straight over the middle of its
/// stretch of a stress line laid under this. Ones that would overlap are a
/// [MarkCount] together, and come apart as the line is zoomed.
class StressMarks extends StatelessWidget {
  final StressMonitorData d;

  /// The minutes the line shows, and the width of its axis.
  final int from, to;
  final double gutter;
  const StressMarks(this.d,
      {super.key, required this.from, required this.to, required this.gutter});

  @override
  Widget build(BuildContext c) {
    final marks = [
      for (final s in d.sleep)
        (s.$1, s.$2, d.naps.contains(s) ? ActIcons.nap : LucideIcons.moon),
      for (final s in d.sessions)
        (s.from, s.to, activityByName(s.type)?.icon ?? kUnknownActivityIcon),
    ].where((m) => m.$2 > from && m.$1 <= to).toList();
    return IgnorePointer(
      child: LayoutBuilder(builder: (c, box) {
        final plotW = box.maxWidth - gutter - S.x2;
        double xAt(int m) =>
            gutter + (m.clamp(from, to) - from) / math.max(1, to - from) * plotW;
        final at = [
          for (final (a, b, icon) in marks)
            (x: (xAt(a) + xAt(b)) / 2, icon: icon),
        ];
        final ink = P.of(c).ink;
        return Stack(children: [
          for (final g in clusterMarks(at, (m) => m.x, gap: I.md + S.x1))
            Positioned(
              left: (g.map((m) => m.x).reduce((a, b) => a + b) / g.length -
                      I.md / 2)
                  .clamp(gutter - I.md / 2, box.maxWidth - I.md),
              top: 0,
              child: g.length == 1
                  ? Icon(g.first.icon, size: I.md, color: ink)
                  : MarkCount(g.length, color: ink),
            ),
        ]);
      }),
    );
  }
}

class StressMonitorScreen extends StatefulWidget {
  /// Injected by tests; production builds its own from the repo.
  final StressSource? source;
  final String? today;

  /// The day it opens on; today when null.
  final String? day;
  const StressMonitorScreen({super.key, this.source, this.today, this.day});

  @override
  State<StressMonitorScreen> createState() => _StressMonitorScreenState();
}

class _StressMonitorScreenState extends State<StressMonitorScreen>
    with RevisionReload {
  StressSource? _source;
  late String _day = widget.day ?? _today;
  StressMonitorData? _data;
  String? _loaded;

  /// The stretch in view, (first minute, minutes); null for the whole day.
  (int, int)? _view;
  (int, int) _pinched = (0, 1);

  /// The minute under a finger, or null at rest.
  int? _at;

  String get _today => widget.today ?? todayLabel();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool _askedBand = false;

  /// Looking at today now: when its newest minute is over ~5 min old, pull
  /// what the band has banked since the last offload (up to a quarter of an
  /// hour). Rate-limited in AppState; the derive that follows lands in
  /// [reload].
  void _refreshIfStale(StressMonitorData d) {
    if (_askedBand || widget.source != null || !mounted || d.day != _today) {
      return;
    }
    _askedBand = true;
    try {
      final age = ViewRefreshPolicy.ageOfMinute(d.last, DateTime.now());
      unawaited(context.read<AppState>().refreshForView(age));
    } catch (_) {
      // No AppState above a golden or the gallery.
    }
  }

  /// A sync or a derive wrote newer minutes: read the day again, in place.
  @override
  void reload() {
    for (var i = -1; i <= 1; i++) {
      _source?.forget(shiftDay(_day, i));
    }
    _load();
  }

  Future<void> _load() async {
    if (_source == null) {
      final repo = widget.source == null ? repoOf(context) : null;
      if (widget.source == null && repo == null) {
        if (mounted) setState(() => _loaded = _day);
        return;
      }
      _source = widget.source ?? StressSource(repo!);
    }
    // The trend card reads a month of days: start it with the day, so it
    // is ready when the card first draws.
    unawaited(StressTrendCard.preload(_source!, _day));
    final day = _day;
    final ask = beginRead(#day);
    final d = await _source!.load(day);
    if (!stillNewest(#day, ask) || day != _day) return;
    setState(() {
      _data = d;
      _loaded = day;
    });
    _refreshIfStale(d);
  }

  void _page(int by) {
    setState(() {
      _day = shiftDay(_day, by);
      _at = null;
      _view = null;
      _data = null;
      _loaded = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = _loaded == _day ? _data : null;
    final loading = _loaded != _day;
    final last = d?.last;
    final shown = _at ?? last;
    final score = shown == null
        ? null
        : d?.scores[shown];
    final date = DateTime.parse(_day);

    return Scaffold(
      body: CoachHere(
        topic: () => null,
        screen: 'Stress',
        child: SafeArea(
        child: ListView(
            padding: pad.copyWith(bottom: S.x16 + S.x8), children: [
          NavBar('Stress Monitor'),
          const SizedBox(height: S.x2),
          _pager(p, date, l),
          const SizedBox(height: S.x4),
          _Gauge(
            score: score,
            time: shown == null ? null : formatClockMinute(shown),
            onInfo: () => _info(c, d),
          ),
          const SizedBox(height: S.x6),
          if (loading)
            const SizedBox(
                height: S.x16 * 3, child: Center(child: CircularProgressIndicator()))
          else ...[
            if (d == null)
              const StatusCard('No data', 'Nothing is stored for this day yet.',
                  fix: '', icon: LucideIcons.brain)
            else if (d.baseline == null)
              Surface(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('CALIBRATING',
                          style: F.caps.copyWith(
                              color: p.ink, fontWeight: FontWeight.w800)),
                      const SizedBox(height: S.x2),
                      Text(
                          'Stress is read against your own last 14 days, so '
                          'it needs at least three of them with quiet, awake '
                          'heart rate and HRV.',
                          style: F.cap.copyWith(color: p.ink2)),
                      const SizedBox(height: S.x4),
                      CalibrationStrip(Milestone(
                        title: 'Stress monitor',
                        about: '',
                        icon: LucideIcons.brain,
                        need: kStressBaselineDays,
                        have: d.usableDays,
                        days: true,
                        done: false,
                      )),
                    ]),
              )
            else if (last == null)
              const StatusCard('No heart rate on this day',
                  'The band recorded no heart rate, so there is nothing to score.',
                  fix: '', icon: LucideIcons.heartOff)
            else
              _chart(p, d, last),
            // Total day, then the two parts of it (the reference's order), and
            // the 30-day average last.
            if (d != null && d.baseline != null && last != null) ...[
              const SizedBox(height: S.x8),
              _levelCard(p, d, date, l, StressPart.total),
              const SizedBox(height: S.x4),
              _levelCard(p, d, date, l, StressPart.nonActivity),
              const SizedBox(height: S.x4),
              _levelCard(p, d, date, l, StressPart.sleep),
            ],
            if (_source != null) ...[
              // The same gap as between the cards above it.
              const SizedBox(height: S.x4),
              StressTrendCard(
                key: ValueKey(_day),
                source: _source!,
                day: _day,
                today: _today,
              ),
            ],
          ],
        ]),
        ),
      ),
    );
  }

  Widget _pager(P p, DateTime date, AppLocalizations? l) {
    final label =
        '${weekdayShortName(date.weekday, l)}, ${monthShortName(date.month, l)} ${date.day}'
            .toUpperCase();
    Widget arrow(IconData i, String name, VoidCallback? tap) => Pressable(
          onTap: tap,
          semanticLabel: name,
          child: SizedBox(
            width: S.x12,
            height: S.tap,
            child: Icon(i, size: I.md, color: tap == null ? p.track : p.ink),
          ),
        );
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      arrow(LucideIcons.chevronLeft, 'Earlier day', () => _page(-1)),
      SizedBox(
        width: S.x16 * 2.5,
        child: Text(label,
            textAlign: TextAlign.center,
            style: F.caps.copyWith(color: p.ink)),
      ),
      arrow(LucideIcons.chevronRight, 'Later day',
          _day == _today ? null : () => _page(1)),
    ]);
  }

  /// Two fingers zoom about where they are and pan, from the whole day down to
  /// twenty minutes.
  void _pinch(PinchPhase phase, double scale, double focal, double pan, int last) {
    switch (phase) {
      case PinchPhase.start:
        _pinched = _view ?? (0, last);
      case PinchPhase.update:
        final (from, span) = _pinched;
        final now = (span / math.max(scale, .01)).round().clamp(math.min(20, last), last).toInt();
        final at = from + focal * span;
        setState(() {
          _at = null;
          _view = now >= last
              ? null
              : ((at - (focal + pan) * now).round().clamp(0, last - now).toInt(), now);
        });
      case PinchPhase.end:
        break;
    }
  }

  // ── the chart ────────────────────────────────────────────────────────────
  Widget _chart(P p, StressMonitorData d, int last) {
    final view = _view;
    final from = view?.$1 ?? 0;
    final to = view == null ? last : math.min(last, from + view.$2);
    final n = to - from + 1;
    final values = d.scores.sublist(from, to + 1);
    final labelMinutes = <int>{
      if (view == null)
        ...[0, 360, 720, 1080].where((m) => last - m > 100)
      else
        // At most four between the ends, none crowding one.
        for (final step in [
          const [5, 10, 15, 30, 60, 120, 240, 360].firstWhere((s) => view.$2 / s <= 4)
        ])
          for (var m = (from ~/ step + 1) * step; m < to; m += step)
            if (m - from > view.$2 * .14 && to - m > view.$2 * .14) m,
    };
    final xLabels = [
      for (var i = 0; i < n; i++)
        i == n - 1
            ? _clock(to)
            : i == 0
                ? _clock(from)
                : labelMinutes.contains(from + i)
                    ? _clock(from + i)
                    : '',
    ];
    const gutter = S.x10;
    final line = ScrubLine(
      values: values,
      xLabels: xLabels,
      lo: -.08,
      hi: 3,
      ticks: const [0, 1, 2, 3],
      tickText: (t) => t.toStringAsFixed(1),
      color: C.stressMedium,
      colorAt: stressColor,
      fill: false,
      markers: false,
      slots: false,
      gap: 12,
      highlight: to == last ? n - 1 : null,
      height: S.x16 * 3 + S.x10,
      gutter: gutter,
      label: 'Stress through the day',
      onPinch: (phase, scale, focal, pan) => _pinch(phase, scale, focal, pan, last),
      describe: (i) => '${formatClockMinute(from + i)}: '
          '${values[i] == null ? 'no reading' : values[i]!.toStringAsFixed(1)}',
      onScrub: (i) => setState(() => _at = i == null ? null : from + i),
      paintUnder: (canvas, plot, xOf, yOf) {
        paintStressBands(canvas, plot, xOf, d, from, to);
      },
      paintOver: (canvas, plot, xOf, yOf) {
        // Where the day is now: a dashed line down to a dot on the reading if visible.
        if (last < from || last > to) return;
        final x = xOf(last - from);
        final dash = Paint()
          ..color = p.ink
          ..strokeWidth = 1.5;
        for (var y = plot.top; y < plot.bottom; y += S.x2) {
          canvas.drawLine(Offset(x, y), Offset(x, math.min(y + S.x1, plot.bottom)), dash);
        }
        final v = values[last - from];
        if (v != null) canvas.drawCircle(Offset(x, yOf(v)), S.x1, Paint()..color = p.ink);
      },
    );

    return Stack(children: [
        line,
        Positioned.fill(
          child: StressMarks(d, from: from, to: to, gutter: gutter),
        ),
        Positioned(
          right: S.x3,
          bottom: S.x10,
          child: Pressable(
            onTap: () => setState(() {
              _view = view == null && last > 180 ? (last - 180, 180) : null;
              _at = null;
            }),
            semanticLabel: view != null ? 'Show the whole day' : 'Zoom to the last three hours',
            child: Container(
              width: S.x10,
              height: S.x10,
              decoration: BoxDecoration(color: C.char, borderRadius: R.rMd),
              child: Icon(view != null ? LucideIcons.zoomOut : LucideIcons.zoomIn,
                  size: I.md, color: C.white),
            ),
          ),
        ),
      ]);
  }

  // ── the day by level, against a typical one ──────────────────────────────

  /// One of the three cards (Total day, Non activity, Sleep), laid out as the
  /// reference's: the title with its icon, the day's date over "vs. typical
  /// day", two bars (today's, the typical day's under it), the time at each
  /// level with its change, a line on what it covers, and SEE TRENDS.
  Widget _levelCard(P p, StressMonitorData d, DateTime date,
      AppLocalizations? l, StressPart part) {
    final (title, icon, covers, trend, m, t) = switch (part) {
      StressPart.total => (
          'TOTAL DAY',
          LucideIcons.gauge,
          'Stress experienced throughout the day including sleep and '
              'activities.',
          'day_stress',
          d.minutes,
          d.typical,
        ),
      StressPart.nonActivity => (
          'NON ACTIVITY',
          LucideIcons.personStanding,
          'Stress experienced outside of Strain activities and sleep.',
          'non_activity_stress',
          d.nonActivity,
          d.typicalNonActivity,
        ),
      StressPart.sleep => (
          'SLEEP',
          LucideIcons.moon,
          'Stress experienced during sleep.',
          'sleep_stress',
          d.asleep,
          d.typicalSleep,
        ),
    };
    final bands = [
      (StressLevel.low, m.low, t?.low),
      (StressLevel.medium, m.medium, t?.medium),
      (StressLevel.high, m.high, t?.high),
    ];
    Widget bar(List<double> parts, {required double alpha}) {
      final total = parts.fold<double>(0, (a, b) => a + b);
      return SizedBox(
        height: S.x3,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < 3; i++)
            if (parts[i] > 0) ...[
              Expanded(
                flex: math.max(1, (parts[i] / total * 1000).round()),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: stressLevelColor(StressLevel.values[i])
                        .withValues(alpha: alpha),
                    borderRadius: BorderRadius.circular(R.sm / 3),
                  ),
                ),
              ),
              if (i < 2) const SizedBox(width: S.half),
            ],
        ]),
      );
    }

    // The reference writes a time as hours:minutes, "14:09".
    String hm(int min) => '${min ~/ 60}:${(min % 60).toString().padLeft(2, '0')}';
    final any = m.low + m.medium + m.high > 0;

    return Container(
      padding: const EdgeInsets.all(S.x5),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: I.md, color: p.ink2),
          const SizedBox(width: S.x3),
          Text(title,
              style: F.caps.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: S.x5),
        Text.rich(TextSpan(children: [
          TextSpan(
              text: '${weekdayShortName(date.weekday, l)}, ${monthShortName(date.month, l)} ${date.day} STRESS '
                  .toUpperCase(),
              style: F.over.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          TextSpan(
              text: t == null ? '' : 'VS. TYPICAL DAY',
              style: F.over.copyWith(color: p.ink3, fontWeight: FontWeight.w700)),
        ])),
        const SizedBox(height: S.x3),
        if (any)
          bar([m.low.toDouble(), m.medium.toDouble(), m.high.toDouble()], alpha: 1),
        if (t != null) ...[
          const SizedBox(height: S.x2),
          bar([t.low, t.medium, t.high], alpha: .4),
        ],
        const SizedBox(height: S.x5),
        Row(children: [
          for (final (lvl, mins, typ) in bands)
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hm(mins),
                    style: F.n24.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
                const SizedBox(height: S.x1),
                // The change's slot is kept when there is none, so the three
                // levels' labels sit on one line.
                SizedBox(
                  height: S.x6 + S.half,
                  child: typ != null && typ > 0
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: _VsTypical(
                              today: mins.toDouble(),
                              typical: typ,
                              moreIsBetter: switch (lvl) {
                                StressLevel.low => true,
                                StressLevel.high => false,
                                _ => null,
                              }))
                      : null,
                ),
                const SizedBox(height: S.x2),
                // A coloured square and the level in grey, as the reference.
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: S.x2 + S.half,
                    height: S.x2 + S.half,
                    decoration: BoxDecoration(
                        color: stressLevelColor(lvl), borderRadius: R.rSm / 3),
                  ),
                  const SizedBox(width: S.x1 + S.half),
                  Text(_levelName(lvl),
                      style: F.over.copyWith(
                          color: p.ink3, fontWeight: FontWeight.w700)),
                ]),
              ]),
            ),
        ]),
        const SizedBox(height: S.x5),
        Text(covers, style: F.body.copyWith(color: p.ink2, height: 1.4)),
        const SizedBox(height: S.x5),
        // Its trend: the share of each day at each level, week by week.
        Pressable(
          semanticLabel: 'See ${title.toLowerCase()} stress trends',
          onTap: () => go(context, TrendViewScreen(initial: trend)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('SEE TRENDS',
                style: F.caps.copyWith(color: p.ink, fontWeight: FontWeight.w800)),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.arrowRight, size: I.md, color: p.ink),
          ]),
        ),
      ]),
    );
  }

  void _info(BuildContext c, StressMonitorData? d) {
    final b = d?.baseline;
    showInfoSheet(
      c,
      'How stress is measured',
      'A reading from 0 (calm) to 3 (your highest) for every minute. It '
      'compares your heart rate and your HRV, in that minute, with what is '
      'usual for you: the last 14 days of quiet, awake minutes. Movement '
      'is taken into account so exercise is not read as stress. Under 1 is '
      'low, 1 to 2 medium, 2 and over high.',
      note: b == null
          ? ''
          : 'Your baseline: heart rate ${b.hr.round()} bpm, from '
              '${b.days} days.'
              '${b.motionKnown ? '' : ' This strap gave no motion reading, '
                  'so a hard workout can raise the score.'}',
    );
  }
}

/// Today's minutes at a level against a typical day's, as a percentage.
class _VsTypical extends StatelessWidget {
  final double today, typical;

  /// More minutes at this level is good (low), bad (high) or neither.
  final bool? moreIsBetter;
  const _VsTypical(
      {required this.today, required this.typical, this.moreIsBetter});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final pct = ((today - typical) / typical * 100).round();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x1),
      decoration: BoxDecoration(color: p.card2, borderRadius: R.rSm),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (pct != 0) ...[
          DeltaTriangle(
              up: pct > 0,
              color: deltaTone(
                  moreIsBetter == null ? null : (pct > 0) == moreIsBetter),
              size: S.x3),
          const SizedBox(width: S.x1),
        ],
        Text('${pct.abs()}%',
            style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// The arc, its needle, and the reading in the middle.
class _Gauge extends StatelessWidget {
  final double? score;
  final String? time;
  final VoidCallback onInfo;
  const _Gauge({required this.score, required this.time, required this.onInfo});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final level = score == null ? null : stressLevel(score!);
    return LayoutBuilder(builder: (c, box) {
      // Smaller than the width it could take, so the chart under it has the
      // room. The height is the arc's own: its top, and its two ends.
      final w = math.min(box.maxWidth, S.x16 * 5.6) * .78;
      final h = w * _GaugePainter.heightFor;
      return Center(
        child: SizedBox(
          width: w,
          // Room under the arc's two ends for 0.0 and 3.0.
          height: h + S.x6,
          child: Stack(alignment: Alignment.center, children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: h,
              child: CustomPaint(
                painter: _GaugePainter(
                  value: score,
                  track: p.track,
                  needle: p.ink,
                ),
              ),
            ),
            Positioned(
              top: w * .2,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(score == null ? '--' : score!.toStringAsFixed(1),
                    style: F.n64.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
                if (level != null)
                  Text(_levelName(level),
                      style: F.caps.copyWith(
                          color: stressLevelColor(level), fontWeight: FontWeight.w700)),
                if (time != null) ...[
                  const SizedBox(height: S.x2),
                  Text(time!, style: F.cap.copyWith(color: p.ink2)),
                ],
              ]),
            ),
            Positioned(
              left: w * .02,
              bottom: 0,
              child: Text('0.0', style: F.n24.copyWith(color: p.ink3, fontWeight: FontWeight.w600)),
            ),
            Positioned(
              right: w * .02,
              bottom: 0,
              child: Text('3.0', style: F.n24.copyWith(color: p.ink3, fontWeight: FontWeight.w600)),
            ),
            // Under the middle, between the two ends of the arc: out of its way.
            Positioned(
              bottom: -S.x1,
              child: Pressable(
                onTap: onInfo,
                semanticLabel: 'How stress is measured',
                child: SizedBox(
                  width: S.tap,
                  height: S.tap,
                  child: Icon(LucideIcons.info, size: I.lg, color: p.ink2),
                ),
              ),
            ),
          ]),
        ),
      );
    });
  }
}

class _GaugePainter extends CustomPainter {
  final double? value;
  final Color track, needle;
  _GaugePainter({required this.value, required this.track, required this.needle});

  // The arc runs from the lower left, over the top, to the lower right.
  static const _start = 146 * math.pi / 180;
  static const _sweep = 248 * math.pi / 180;

  static const _r = .44, _stroke = .035;

  /// Height over width that holds the whole arc: the top of the ring and its
  /// caps, down to the two ends (sin 146° of the radius under the centre).
  static final heightFor = _r + _stroke + _r * math.sin(_start) + _stroke;

  /// The gradient begins this far before the arc, so the round cap at its
  /// start reads the first colour. Begun exactly at the arc, the cap fell
  /// before the gradient and took the LAST colour: orange at the lower left.
  static const _lead = .2;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * _stroke;
    final r = size.width * _r;
    final c = Offset(size.width / 2, r + stroke);
    final rect = Rect.fromCircle(center: c, radius: r);

    // Blue → green → warm → orange, dimmer at both ends where the arc runs out.
    // Drawn from angle 0 and turned into place: the arc ends past a full turn
    // (146 + 248 degrees), and a sweep gradient does not run on through 360,
    // which left the lower right end without its colour.
    final shader = SweepGradient(
      startAngle: _lead,
      endAngle: _lead + _sweep,
      colors: [
        C.stressLow.withValues(alpha: .35),
        C.stressLow,
        C.stressMedium,
        C.stressMedium,
        C.stressWarm.withValues(alpha: .55),
        C.stressHigh.withValues(alpha: .55),
        C.stressHigh.withValues(alpha: .3),
      ],
      stops: const [0, .08, .3, .5, .72, .9, 1],
      transform: const GradientRotation(_start - _lead),
    ).createShader(rect);
    canvas.drawArc(
        rect,
        _start,
        _sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..shader = shader);

    final v = value;
    if (v == null) return;
    // The needle: a white tick across the arc, and a soft wedge trailing in
    // toward the middle.
    final a = _start + _sweep * (v / 3).clamp(0.0, 1.0);
    Offset at(double radius) => c + Offset(math.cos(a), math.sin(a)) * radius;
    final wedge = Path()
      ..moveTo(at(r - stroke * 1.2).dx, at(r - stroke * 1.2).dy)
      ..lineTo(at(r * .62).dx + math.cos(a + math.pi / 2) * stroke * .5,
          at(r * .62).dy + math.sin(a + math.pi / 2) * stroke * .5)
      ..lineTo(at(r * .62).dx - math.cos(a + math.pi / 2) * stroke * .5,
          at(r * .62).dy - math.sin(a + math.pi / 2) * stroke * .5)
      ..close();
    canvas.drawPath(
      wedge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [needle.withValues(alpha: .4), needle.withValues(alpha: 0)],
        ).createShader(Rect.fromPoints(at(r - stroke), at(r * .62))),
    );
    canvas.drawLine(
        at(r - stroke * 1.1),
        at(r + stroke * 1.1),
        Paint()
          ..color = needle
          ..strokeWidth = stroke * .9
          ..strokeCap = StrokeCap.butt);
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.value != value || old.track != track || old.needle != needle;
}

/// The days up to the day shown, 7 or 30 by a toggle: each day's mean score as
/// a column in its level's colour (low, medium, high), their average dashed
/// behind them. A day with too little scored is a gap. Today, still running,
/// stays out of the average. The axis follows the data (see [stressTrendAxis]).
class StressTrendCard extends StatefulWidget {
  final StressSource? source;
  final String day, today;

  /// Each day's mean score, handed in by a test in place of [source].
  final Map<String, double>? data;

  /// The window it opens on, 7 or 30 days: a week unless asked.
  final int initialDays;
  const StressTrendCard({
    super.key,
    this.source,
    required this.day,
    required this.today,
    this.data,
    this.initialDays = 7,
  });

  static const days = 30;
  static const windows = [7, 30];

  /// Each day's mean score as last read, so a card opened again draws its
  /// columns on its first frame and then refreshes them.
  static final Map<String, double> _known = {};
  static final _inflight = Expando<Map<String, Future<Map<String, double>>>>(
      'stressTrend');

  static List<String> daysTo(String day) =>
      [for (var i = days - 1; i >= 0; i--) shiftDay(day, -i)];

  /// Starts reading the window ending on [day], so the card finds it ready.
  static Future<Map<String, double>> preload(StressSource source, String day) {
    final byDay = _inflight[source] ??= {};
    return byDay[day] ??= source.avgByDay(daysTo(day)).then((got) {
      _known.addAll(got);
      return got;
    }).catchError((Object _) => <String, double>{});
  }

  @override
  State<StressTrendCard> createState() => _StressTrendCardState();
}

class _StressTrendCardState extends State<StressTrendCard> {
  late final List<String> _all = StressTrendCard.daysTo(widget.day);
  late int _window = widget.initialDays;
  Map<String, double> _byDay = const {};
  bool _loaded = false;
  int? _at;

  @override
  void initState() {
    super.initState();
    if (widget.data != null) {
      _byDay = widget.data!;
      _loaded = true;
    } else {
      // What was read last time is on the first frame; the read refreshes it.
      _byDay = {
        for (final d in _all)
          if (StressTrendCard._known[d] != null) d: StressTrendCard._known[d]!,
      };
      final s = widget.source;
      if (s == null) {
        _loaded = true;
      } else {
        _loaded = _byDay.isNotEmpty;
        StressTrendCard.preload(s, widget.day).then((got) {
          if (!mounted) return;
          setState(() {
            _byDay = got;
            _loaded = true;
          });
        });
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    // Read and empty: nothing to draw. Still reading: the empty chart holds
    // the card's height.
    if (_loaded && _byDay.isEmpty) return const SizedBox.shrink();
    final days = _all.sublist(_all.length - _window);
    final week = _window <= 7;
    final values = [for (final d in days) _byDay[d]];
    final running = widget.day == widget.today && _byDay[widget.today] != null;
    final counted = [
      for (final d in days)
        if (!(running && d == widget.today)) ?_byDay[d],
    ];
    final avg = counted.isEmpty
        ? null
        : counted.reduce((a, b) => a + b) / counted.length;
    final at = _at != null && _at! < days.length ? _at : null;
    final date = DateTime.parse(days[at ?? 0]);
    final shown = at == null ? avg : values[at];
    final last = days.length - 1;
    final today = DateTime.parse(widget.today);
    final axis = stressTrendAxis([for (final v in values) ?v]);
    return Surface(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('$_window-DAY TREND',
                style: F.caps.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          ),
          RangeSegments(
            [for (final w in StressTrendCard.windows) '${w}D'],
            StressTrendCard.windows.indexOf(_window),
            (i) => setState(() {
              _window = StressTrendCard.windows[i];
              _at = null;
            }),
            width: S.x16 * 1.7,
          ),
          Pressable(
            onTap: () => _info(c),
            semanticLabel: 'About the $_window-day trend',
            child: SizedBox(
              width: S.tap,
              height: S.tap,
              child: Align(
                alignment: Alignment.centerRight,
                child: Icon(LucideIcons.info, size: I.lg, color: p.ink2),
              ),
            ),
          ),
        ]),
        const SizedBox(height: S.x1),
        ScrubReadout(
          caption: at == null
              ? 'Average'
              : '${weekdayShortName(date.weekday, l)}, '
                  '${monthShortName(date.month, l)} ${date.day}',
          value: shown == null ? '--' : shown.toStringAsFixed(1),
        ),
        const SizedBox(height: S.x3),
        ScrubColumns(
          // Re-keyed so a change of window does not scrub the old columns.
          key: ValueKey(_window),
          values: values,
          // Trend View's labels: a week names its days, a month marks every
          // seventh day back from the last.
          xLabels: [
            for (var i = 0; i <= last; i++)
              () {
                final d = DateTime.parse(days[i]);
                if (week) return '${weekdayShortName(d.weekday, l)}\n${d.day}';
                return (last - i) % 7 == 0
                    ? '${monthShortName(d.month, l)}\n${d.day}'
                    : '';
              }(),
          ],
          // A week's figures sit over its bars; a month is too many to label.
          valueLabels: week
              ? [for (final v in values) v == null ? '' : v.toStringAsFixed(1)]
              : const [],
          lo: axis.lo,
          hi: axis.hi,
          ticks: axis.ticks,
          tickText: (t) => t.toStringAsFixed(1),
          avg: avg,
          color: C.stressMedium,
          // One colour per level, as the gauge's legend has them: a
          // blend between stops made a calm day and a medium one two
          // shades of the same teal.
          colorOf: (_, v) => stressLevelColor(stressLevel(v)),
          barFill: week ? null : .84,
          labelColor: week ? null : p.ink,
          height: S.x16 * 4 + S.x8,
          label: 'Average stress, last $_window days',
          describe: (i) {
            final d = DateTime.parse(days[i]);
            return '${monthShortName(d.month, l)} ${d.day}: '
                '${values[i] == null ? 'no reading' : values[i]!.toStringAsFixed(1)}';
          },
          onScrub: (i) => setState(() => _at = i),
        ),
        if (running) ...[
          const SizedBox(height: S.x2),
          Text(
            'Average does not include today '
            '(${monthShortName(today.month, l)} ${today.day})',
            style: F.cap.copyWith(color: p.ink3),
          ),
        ],
      ]),
    );
  }

  void _info(BuildContext c) {
    showInfoSheet(
      c,
      '$_window-day trend',
      'Each column is one day\'s average stress, 0 to 3, across the minutes '
      'it could be scored, in its level’s colour: blue low, green medium, '
      'orange high. A day needs six hours '
      'scored to be shown. The dashed line is the average of the days shown.',
      accent: infoAccent('stress'),
    );
  }
}

/// The trend chart's stress axis from the data: from 0 up to a round value
/// just above the tallest column (steps of 0.5 up to 2, then whole levels),
/// never past the scale's own 3.
({double lo, double hi, List<double> ticks}) stressTrendAxis(
    Iterable<double> values) {
  final top = values.fold<double>(0, math.max);
  if (top <= 0) return (lo: 0, hi: 1.5, ticks: const [0, .5, 1, 1.5]);
  final step = top <= 2 ? .5 : 1.0;
  final hi = math.min(3.0, (top / step - 1e-9).ceil() * step);
  return (
    lo: 0,
    hi: hi,
    ticks: [for (var t = 0.0; t <= hi + 1e-9; t += step) t],
  );
}

/// The 30-day chart's stress axis, 0–3, with the levels no day reaches
/// squeezed: each whole level (0–1, 1–2, 2–3) the data never gets into
/// takes [squeezed] of a full one, so a calm month is a short chart.
class StressAxis {
  /// Per level, its share of a full level's height.
  final List<double> weights;
  const StressAxis(this.weights);

  static const double squeezed = .3;

  /// The axis for [values]: a level counts as used once a value is above its
  /// floor. The bottom level is always full.
  factory StressAxis.of(Iterable<double> values) {
    final top = values.fold<double>(0, math.max);
    return StressAxis(
        [for (var k = 0; k < 3; k++) k == 0 || top > k ? 1.0 : squeezed]);
  }

  /// The plot's height as a share of an even 0–3 axis.
  double get share => weights.fold<double>(0, (a, b) => a + b) / 3;

  /// Where [v] sits up the plot, 0 to 1.
  double fraction(double v) {
    var up = 0.0;
    for (var k = 0; k < weights.length; k++) {
      up += (v - k).clamp(0.0, 1.0) * weights[k];
    }
    return up / (share * 3);
  }
}
