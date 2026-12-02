// Activity history, from More: how much active time each week held, and the
// activities behind it, newest first.
//
// One week at a time. The card says the week's active time, sessions,
// calories and average heart rate; the columns under it are the last eight
// weeks, and touching one makes it the week shown (the card and the list
// follow). The pill filters everything to one kind of activity.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../state/duration_format.dart';
import '../activity/catalogue.dart' show activityByName;
import '../activity/day_strain.dart' show ActivityCard;
import '../ui2.dart';
import 'home/home_data.dart' show monthShortName, weekdayShortName;
import 'metric_detail.dart' show detailScaffold;

/// Weeks the chart reaches back, this one included.
const int kActivityHistoryWeeks = 8;

/// The Monday that starts [d]'s week, at midnight.
DateTime weekStartOf(DateTime d) =>
    DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));

/// A session's length in minutes: its own figure, or its span.
double sessionMinutes(Map<String, dynamic> s) {
  final m = (s['duration_min'] as num?)?.toDouble();
  if (m != null) return m;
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

  Future<void> _read() async {
    final from = _first.millisecondsSinceEpoch ~/ 1000;
    final to = _now.millisecondsSinceEpoch ~/ 1000;
    List<Map<String, dynamic>> got;
    try {
      got = widget.load != null
          ? await widget.load!(from, to)
          : await context
              .read<LocalRepository>()
              .getSessions(from: from, to: to, includeDetected: false);
    } catch (_) {
      got = const [];
    }
    if (mounted) setState(() => _sessions = got);
  }

  int _weekOf(Map<String, dynamic> s) {
    final ts = (s['start_ts'] as num?)?.toInt() ?? 0;
    final d = weekStartOf(DateTime.fromMillisecondsSinceEpoch(ts * 1000));
    // Rounded hours: a DST week is an hour short or long, never a day.
    return (d.difference(_first).inHours / (24 * 7)).round();
  }

  Future<void> _pickKind(BuildContext anchor, List<String> kinds) async {
    final options = ['All activities', ...kinds];
    final got = await showChoiceMenu(
        anchor, options, _kind == null ? 0 : kinds.indexOf(_kind!) + 1);
    if (got == null || !mounted) return;
    setState(() => _kind = got == 0 ? null : kinds[got - 1]);
  }

  String _range(int week, AppLocalizations? l) {
    if (week == kActivityHistoryWeeks - 1) return 'This week';
    final a = _mondayOf(week);
    final b = DateTime(a.year, a.month, a.day + 6);
    return a.month == b.month
        ? '${a.day} – ${b.day} ${monthShortName(b.month, l)}'
        : '${a.day} ${monthShortName(a.month, l)} – '
            '${b.day} ${monthShortName(b.month, l)}';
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

    // The shown week's sessions by day, newest first.
    final list = [...byWeek[week]]
      ..sort((a, b) => ((b['start_ts'] as num?) ?? 0)
          .compareTo((a['start_ts'] as num?) ?? 0));
    final days = <String, List<Map<String, dynamic>>>{};
    for (final s in list) {
      final ts = (s['start_ts'] as num?)?.toInt() ?? 0;
      days
          .putIfAbsent(
              dayLabelOf(DateTime.fromMillisecondsSinceEpoch(ts * 1000)),
              () => [])
          .add(s);
    }

    return detailScaffold(c, 'Activity history', [
      const SizedBox(height: S.x2),
      card,
      const SizedBox(height: S.x5),
      if (days.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x8),
          child: Center(
            child: NoData(
                message: _kind == null
                    ? 'No activities this week'
                    : 'No ${_kind!.toLowerCase()} this week'),
          ),
        ),
      for (final MapEntry(key: day, value: items) in days.entries) ...[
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
        for (final s in items) ActivityCard(session: s),
        const SizedBox(height: S.x2),
      ],
    ]);
  }
}
