// Activity history, from More: how much active time each week held, and the
// activities behind it, newest first, all the way back to the first one.
//
// The card says one week's active time, sessions, calories and average heart
// rate; the columns under it are the last eight weeks, and touching one makes
// it the week shown. Under the card the list runs through every recorded
// activity, grouped by week and day; older weeks are read a block at a time
// as the list nears its end. The pill filters everything to one kind.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/day_label.dart';
import '../../l10n/app_localizations.dart';
import '../../state/duration_format.dart';
import '../activity/catalogue.dart' show activityByName;
import '../activity/day_strain.dart' show ActivityCard;
import '../ui2.dart';
import 'home/home_data.dart' show monthShortName, weekdayShortName;
import 'home_screen.dart' show repoOf;
import 'add_activity.dart' show chooseActivityFilter;
import 'metric_detail.dart' show detailScaffold;

/// Weeks the chart reaches back, this one included.
const int kActivityHistoryWeeks = 8;

/// Weeks read at a time when the list is scrolled towards older activities.
const int kActivityHistoryBlockWeeks = 8;

/// Empty blocks in a row after which the history is taken to start (a year).
const int kActivityHistoryGapBlocks = 6;

/// The Monday that starts [d]'s week, at midnight.
DateTime weekStartOf(DateTime d) =>
    DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));

/// A session's length in minutes: its own figure, or its span.
double sessionMinutes(Map<String, dynamic> s) {
  final m = (s['duration_min'] as num?)?.toDouble();
  if (m != null && m > 0) return m;
  final a = (s['start_ts'] as num?)?.toInt(), b = (s['end_ts'] as num?)?.toInt();
  return a == null || b == null || b <= a ? 0 : (b - a) / 60;
}

/// The activity a session is, by its display name.
String sessionKind(Map<String, dynamic> s) {
  final type = (s['type'] ?? s['sport'] ?? 'Workout').toString();
  return activityByName(type)?.name ?? type;
}

/// A week's figures over [sessions].
typedef WeekSum = ({
  double minutes,
  int sessions,
  int? calories,
  int? avgHr,
});

WeekSum weekSum(Iterable<Map<String, dynamic>> sessions) {
  var minutes = 0.0, n = 0, hrMin = 0.0, hrSum = 0.0;
  int? kcal;
  for (final s in sessions) {
    final m = sessionMinutes(s);
    minutes += m;
    n++;
    final c = (s['calories'] as num?)?.round();
    if (c != null) kcal = (kcal ?? 0) + c;
    final hr = (s['avg_hr'] as num?)?.toDouble();
    if (hr != null && m > 0) {
      hrSum += hr * m;
      hrMin += m;
    }
  }
  return (
    minutes: minutes,
    sessions: n,
    calories: kcal,
    // Weighted by length: an hour's ride outweighs a five-minute walk.
    avgHr: hrMin == 0 ? null : (hrSum / hrMin).round(),
  );
}

class ActivityHistoryScreen extends StatefulWidget {
  /// Injected by tests; production reads the repository.
  final Future<List<Map<String, dynamic>>> Function(int from, int to)? load;
  final DateTime? now;

  const ActivityHistoryScreen({super.key, this.load, this.now});

  @override
  State<ActivityHistoryScreen> createState() => _ActivityHistoryScreenState();
}

class _ActivityHistoryScreenState extends State<ActivityHistoryScreen> {
  List<Map<String, dynamic>>? _sessions;

  /// The read failed (no repository, or it threw): said, not shown as empty.
  bool _failed = false;

  /// How far back the list has been read, and whether older blocks remain.
  late DateTime _oldest = _first;
  bool _loadingMore = false, _exhausted = false;

  /// The week shown, as an index into the chart (the last is this week).
  int _week = kActivityHistoryWeeks - 1;

  /// The week under the finger while scrubbing; it becomes [_week].
  int? _at;

  /// The activity filtered to, or null for all.
  String? _kind;

  late final DateTime _now = widget.now ?? DateTime.now();
  late final DateTime _first = _weekAt(-(kActivityHistoryWeeks - 1));

  /// The Monday [n] weeks from this one (calendar days, so DST cannot shift it).
  DateTime _weekAt(int n) {
    final m = weekStartOf(_now);
    return DateTime(m.year, m.month, m.day + 7 * n);
  }

  /// The Monday of chart column [w].
  DateTime _mondayOf(int w) => _weekAt(w - (kActivityHistoryWeeks - 1));

  @override
  void initState() {
    super.initState();
    _read();
  }

  /// The sessions that started in [from]..[to] (epoch seconds). The source is
  /// the one Home and the Strain page read: the repository, which comes from
  /// AppState (it is not a Provider of its own).
  Future<List<Map<String, dynamic>>> _fetch(int from, int to) async {
    if (!mounted) return const [];
    final repo = widget.load == null ? repoOf(context) : null;
    if (widget.load == null && repo == null) throw StateError('no repository');
    final rows = widget.load != null
        ? await widget.load!(from, to)
        : await repo!.getSessions(from: from, to: to, includeDetected: false);
    return [
      for (final s in rows)
        if (s['start_ts'] is num &&
            (s['start_ts'] as num) >= from &&
            (s['start_ts'] as num) <= to)
          s,
    ];
  }

  Future<void> _read() async {
    final from = _first.millisecondsSinceEpoch ~/ 1000;
    final to = _now.millisecondsSinceEpoch ~/ 1000;
    var got = <Map<String, dynamic>>[];
    var failed = false;
    try {
      got = await _fetch(from, to);
    } catch (_) {
      failed = true;
    }
    if (mounted) {
      setState(() {
        _sessions = got;
        _failed = failed;
        _exhausted = failed;
      });
    }
  }

  /// Reads the next block of older weeks. A block with nothing in it is not
  /// the end (a holiday, a broken arm): a year of them in a row is.
  Future<void> _loadMore() async {
    final all = _sessions;
    if (all == null || _loadingMore || _exhausted) return;
    setState(() => _loadingMore = true);
    final added = <Map<String, dynamic>>[];
    var oldest = _oldest, exhausted = false;
    try {
      for (var i = 0; i < kActivityHistoryGapBlocks && added.isEmpty; i++) {
        final a = DateTime(oldest.year, oldest.month,
            oldest.day - 7 * kActivityHistoryBlockWeeks);
        added.addAll(await _fetch(a.millisecondsSinceEpoch ~/ 1000,
            oldest.millisecondsSinceEpoch ~/ 1000 - 1));
        oldest = a;
      }
      // A year with nothing is not the end either: sessions imported from
      // WHOOP can sit years back behind a long gap. Whatever is older comes
      // in one read, and that is the end.
      if (added.isEmpty) {
        added.addAll(await _fetch(0, oldest.millisecondsSinceEpoch ~/ 1000 - 1));
        oldest = DateTime.fromMillisecondsSinceEpoch(0);
      }
      exhausted = true;
      if (added.isNotEmpty && oldest.millisecondsSinceEpoch > 0) {
        exhausted = false;
      }
    } catch (_) {
      // Read again on the next scroll.
    }
    if (!mounted) return;
    setState(() {
      _sessions = [...all, ...added];
      _oldest = oldest;
      _exhausted = exhausted;
      _loadingMore = false;
    });
  }

  bool _nearEnd(Notification n) {
    final m = n is ScrollNotification
        ? n.metrics
        : n is ScrollMetricsNotification
            ? n.metrics
            : null;
    if (m == null || m.axis != Axis.vertical) return false;
    return m.extentAfter < S.x16 * 8;
  }

  int _weekOf(Map<String, dynamic> s) {
    final ts = (s['start_ts'] as num?)?.toInt() ?? 0;
    final d = weekStartOf(DateTime.fromMillisecondsSinceEpoch(ts * 1000));
    // Rounded hours: a DST week is an hour short or long, never a day.
    return (d.difference(_first).inHours / (24 * 7)).round();
  }

  /// Everything older than what is loaded, in one read: a filter has to see
  /// the whole history (a WHOOP import years back included), not the weeks
  /// scrolled to so far.
  Future<List<String>> _loadAll() async {
    final all = _sessions ?? const [];
    if (_exhausted) return _kindsOf(all);
    try {
      final older =
          await _fetch(0, _oldest.millisecondsSinceEpoch ~/ 1000 - 1);
      if (!mounted) return _kindsOf(all);
      final merged = [...all, ...older];
      setState(() {
        _sessions = merged;
        _oldest = DateTime.fromMillisecondsSinceEpoch(0);
        _exhausted = true;
      });
      return _kindsOf(merged);
    } catch (_) {
      return _kindsOf(all);
    }
  }

  List<String> _kindsOf(List<Map<String, dynamic>> all) =>
      {for (final s in all) sessionKind(s)}.toList()..sort();

  Future<void> _pickKind(BuildContext anchor, List<String> loaded) async {
    final kinds = await _loadAll();
    if (!mounted) return;
    // The same sheet and rows as choosing an activity to start.
    final got = await chooseActivityFilter(
      context,
      [
        (LucideIcons.list, 'All activities'),
        for (final k in kinds)
          (activityByName(k)?.icon ?? LucideIcons.activity, k),
      ],
      _kind == null ? 0 : kinds.indexOf(_kind!) + 1,
    );
    if (got == null || !mounted) return;
    setState(() => _kind = got == 0 ? null : kinds[got - 1]);
  }

  String _range(int week, AppLocalizations? l) =>
      _rangeOf(_mondayOf(week), l);

  /// "This week", or the Monday-to-Sunday span (with the year when it is not
  /// this one).
  String _rangeOf(DateTime a, AppLocalizations? l) {
    if (a == weekStartOf(_now)) return 'This week';
    final b = DateTime(a.year, a.month, a.day + 6);
    final y = a.year == _now.year && b.year == _now.year ? '' : ' ${b.year}';
    return a.month == b.month
        ? '${a.day} – ${b.day} ${monthShortName(b.month, l)}$y'
        : '${a.day} ${monthShortName(a.month, l)} – '
            '${b.day} ${monthShortName(b.month, l)}$y';
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final all = _sessions;
    if (all == null) {
      return detailScaffold(c, 'Activity history', const [
        SizedBox(height: S.x16),
        Center(child: CircularProgressIndicator()),
      ]);
    }
    final kinds = {for (final s in all) sessionKind(s)}.toList()..sort();
    final shown = [
      for (final s in all)
        if (_kind == null || sessionKind(s) == _kind) s,
    ];
    final byWeek = List.generate(kActivityHistoryWeeks, (_) => <Map<String, dynamic>>[]);
    for (final s in shown) {
      final w = _weekOf(s);
      if (w >= 0 && w < kActivityHistoryWeeks) byWeek[w].add(s);
    }
    final week = _at ?? _week;
    final sum = weekSum(byWeek[week]);
    final values = [for (final w in byWeek) weekSum(w).minutes];
    final top = values.fold<double>(0, math.max);
    final hi = top <= 0 ? 60.0 : top * 1.15;
    final avg = values.reduce((a, b) => a + b) / values.length;

    Widget fact(String label, String value) => Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(
                text: '$label  ',
                style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600)),
            TextSpan(
                text: value,
                style: F.num(F.cap).copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          ])),
        );

    final card = Container(
      padding: const EdgeInsets.all(S.x4),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(_range(week, l).toUpperCase(),
                style: F.caps.copyWith(color: p.ink2, fontWeight: FontWeight.w700)),
          ),
          Builder(
            builder: (anchor) => Pressable(
              onTap: kinds.isEmpty ? null : () => _pickKind(anchor, kinds),
              semanticLabel: 'Filter by activity, ${_kind ?? 'all activities'}',
              child: Container(
                height: S.x8,
                padding: const EdgeInsets.symmetric(horizontal: S.x3),
                decoration: BoxDecoration(
                  borderRadius: R.rPill,
                  border: Border.all(color: p.ink3, width: S.hair),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: S.x16 * 2),
                    child: Text(_kind ?? 'All',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: S.x1),
                  Icon(LucideIcons.chevronDown, size: I.sm, color: p.ink),
                ]),
              ),
            ),
          ),
        ]),
        const SizedBox(height: S.x2),
        Text(durationText(sum.minutes),
            style: F.n34.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
        Text('ACTIVE TIME',
            style: F.num(F.over).copyWith(color: p.ink2, fontWeight: FontWeight.w600)),
        const SizedBox(height: S.x3),
        Row(children: [
          fact('Sessions', '${sum.sessions}'),
          fact('Calories', sum.calories == null ? '--' : '${sum.calories} kcal'),
        ]),
        const SizedBox(height: S.x1),
        Row(children: [
          fact('Avg HR', sum.avgHr == null ? '--' : '${sum.avgHr} bpm'),
          const Spacer(),
        ]),
        const SizedBox(height: S.x3),
        ScrubColumns(
          values: values,
          xLabels: [
            for (var w = 0; w < kActivityHistoryWeeks; w++)
              () {
                final d = _mondayOf(w);
                // The month under its first week, and under the first column.
                final newMonth = w == 0 || d.day <= 7;
                return newMonth
                    ? '${d.day}\n${monthShortName(d.month, l)}'
                    : '${d.day}';
              }(),
          ],
          valueLabels: const [],
          lo: 0,
          hi: hi,
          ticks: [for (var k = 0; k <= 3; k++) hi * k / 3],
          tickText: (_) => '',
          color: C.dialStrain,
          avg: avg > 0 ? avg : null,
          highlight: _at == null ? _week : null,
          height: S.x16 * 3,
          gutter: 0,
          label: 'Active time by week',
          describe: (i) => '${_range(i, l)}, ${durationText(values[i])}',
          onScrub: (i) => setState(() {
            // The week the finger lifts on stays shown.
            if (i == null && _at != null) _week = _at!;
            _at = i;
          }),
        ),
      ]),
    );

    // Every loaded session, newest first: by week, then by day.
    final list = [...shown]
      ..sort((a, b) => ((b['start_ts'] as num?) ?? 0)
          .compareTo((a['start_ts'] as num?) ?? 0));
    final weeks = <DateTime, Map<String, List<Map<String, dynamic>>>>{};
    for (final s in list) {
      final at = DateTime.fromMillisecondsSinceEpoch(
          ((s['start_ts'] as num?)?.toInt() ?? 0) * 1000);
      weeks
          .putIfAbsent(weekStartOf(at), () => {})
          .putIfAbsent(dayLabelOf(at), () => [])
          .add(s);
    }

    final page = detailScaffold(c, 'Activity history', [
      const SizedBox(height: S.x2),
      card,
      const SizedBox(height: S.x5),
      if (weeks.isEmpty && (_exhausted || _kind != null))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x8),
          child: Center(
            child: NoData(
                message: _failed
                    ? 'Could not read your activities'
                    : _kind == null
                        ? 'No activities yet'
                        : 'No ${_kind!.toLowerCase()} yet'),
          ),
        ),
      for (final MapEntry(key: monday, value: dayMap) in weeks.entries) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: S.x2),
          child: Row(children: [
            Expanded(
              child: Text(_rangeOf(monday, l).toUpperCase(),
                  style: F.caps.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            ),
            Text(durationText(weekSum([for (final d in dayMap.values) ...d]).minutes),
                style: F.num(F.cap).copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          ]),
        ),
        for (final MapEntry(key: day, value: items) in dayMap.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: S.x2),
            child: Row(children: [
              Expanded(
                child: Text(() {
                  final d = DateTime.parse(day);
                  return '${weekdayShortName(d.weekday, l)}, '
                      '${d.day} ${monthShortName(d.month, l)}';
                }(), style: F.caps.copyWith(color: p.ink2, fontWeight: FontWeight.w700)),
              ),
              Text(durationText(weekSum(items).minutes),
                  style: F.num(F.cap).copyWith(color: p.ink2, fontWeight: FontWeight.w600)),
            ]),
          ),
          for (final s in items) ActivityCard(session: s, showDuration: true),
        ],
        const SizedBox(height: S.x2),
      ],
      if (_loadingMore)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: S.x4),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (!_exhausted)
        Pressable(
          onTap: _loadMore,
          semanticLabel: 'Load older activities',
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x4),
            child: Center(
              child: Text('Load older activities',
                  style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600)),
            ),
          ),
        )
      else if (weeks.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x4),
          child: Center(
            child: Text('That is every activity recorded',
                style: F.cap.copyWith(color: p.ink3)),
          ),
        ),
    ]);

    // Nearing the end of the list reads the next older block.
    return NotificationListener<Notification>(
      onNotification: (n) {
        if (_nearEnd(n)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadMore();
          });
        }
        return false;
      },
      child: page,
    );
  }
}
