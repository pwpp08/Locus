// REPORTS — a week or a month at a glance. The list pages every week (or
// month) since the first stored day, each with its mean recovery; a recap
// opens on one sentence about the period, four figures against the period
// before, every morning as a square, recovery by week, where the training
// hours went and what stood out. A period holding an illness the user logged
// is told against their healthy normal instead, with the illness's signals
// and how they bounced back. Every figure is read off the stored daily series,
// saved sessions and logged sick days (health_recap.dart); a period with none
// of a figure shows '--' for it.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../compute/health_recap.dart';
import '../../compute/period_report.dart';
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../state/illness_mode.dart' show IllnessMode;
import '../ui2.dart';
import 'dial_parts.dart';
import '../../l10n/app_localizations.dart';
import 'home/home_data.dart'
    show monthName, monthShortName, recoveryColor, weekdayShortName;
import 'home_screen.dart' show repoOf;
import 'recap_parts.dart';
import 'trend_view.dart' show shiftDay;
import 'health_report_sheet.dart' show openHealthReport;
import 'year_review.dart' show YearReviewScreen;

/// Every series a report reads, per local day.
Future<Map<String, Map<String, double>>> loadReportSeries(
  LocalRepository repo,
) async {
  return {
    for (final key in {...kReportSeries.values, ...kRecapSeries})
      key: await dialSeries(repo, key),
  };
}

String _dayMonth(String day, AppLocalizations? l) {
  final d = DateTime.parse(day);
  return '${d.day} ${monthShortName(d.month, l)}';
}

/// '2 Nov - 8 Nov' for a week, 'November 2026' for a month.
String reportRange(
  ReportSpan span,
  String from,
  String to,
  AppLocalizations? l,
) {
  if (span == ReportSpan.week) {
    return '${_dayMonth(from, l)} – ${_dayMonth(to, l)}';
  }
  final d = DateTime.parse(from);
  return '${monthName(d.month, l)} ${d.year}';
}

// ══════════════════ THE LIST ══════════════════

class ReportsScreen extends StatefulWidget {
  /// Series to show instead of reading the repository (the gallery, tests).
  final Map<String, Map<String, double>>? series;
  final String? today;
  const ReportsScreen({super.key, this.series, this.today});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  Map<String, Map<String, double>>? _series;
  var _span = ReportSpan.week;

  @override
  void initState() {
    super.initState();
    _series = widget.series;
    if (_series == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) return;
    try {
      final s = await loadReportSeries(repo);
      if (mounted) setState(() => _series = s);
    } catch (_) {
      if (mounted) setState(() => _series = const {});
    }
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final today = widget.today ?? todayLabel();
    final series = _series;
    final rec = series?['recovery'] ?? const <String, double>{};
    final first = [
      for (final m in series?.values ?? const <Map<String, double>>[])
        ...m.keys,
    ].fold<String?>(null, (a, d) => a == null || d.compareTo(a) < 0 ? d : a);
    // Only the weeks (or months) something was stored in.
    final dataDays = reportDataDays(series ?? const {});
    final periods = first == null
        ? const <(String, String)>[]
        : [
            for (final (from, to) in reportPeriods(_span, first, today))
              if (periodHasData(dataDays, from, to, today)) (from, to),
          ];

    final rows = <Widget>[];
    String? group;
    for (final (from, to) in periods) {
      final d = DateTime.parse(from);
      final g = _span == ReportSpan.week
          ? '${monthName(d.month, l)} ${d.year}'
          : '${d.year}';
      if (g != group) {
        group = g;
        rows.add(_GroupHeading(g));
      }
      final partial = from.compareTo(today) <= 0 && to.compareTo(today) >= 0;
      rows.add(
        ReportRow(
          label: _span == ReportSpan.week
              ? reportRange(_span, from, to, l)
              : monthName(DateTime.parse(from).month, l),
          partial: partial
              ? (_span == ReportSpan.week ? 'Partial week' : 'Partial month')
              : null,
          recovery: meanOver(rec, from, to.compareTo(today) > 0 ? today : to),
          onTap: () => Navigator.of(c).push(
            MaterialPageRoute(
              builder: (_) => ReportScreen(
                span: _span,
                day: from,
                series: series,
                today: today,
              ),
            ),
          ),
        ),
      );
    }

    return DialScaffold(
      title: 'Reports',
      children: [
        const SizedBox(height: S.half),
        Row(children: [
          Expanded(
            child: ReportDoor(
              icon: LucideIcons.calendarHeart,
              tint: C.lavender,
              title: 'Your year',
              sub: 'The last 365 days',
              onTap: () => Navigator.of(c).push(MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (_) => const YearReviewScreen())),
            ),
          ),
          const SizedBox(width: S.x2),
          Expanded(
            child: ReportDoor(
              icon: LucideIcons.fileText,
              tint: C.dialSleep,
              title: 'Health report',
              sub: 'A PDF for your doctor',
              onTap: () => openHealthReport(c),
            ),
          ),
        ]),
        const SizedBox(height: S.x4),
        RangeSegments(
          const ['WEEKLY', 'MONTHLY'],
          _span.index,
          (i) => setState(() => _span = ReportSpan.values[i]),
          width: null,
        ),
        const SizedBox(height: S.x2 + S.half),
        if (series == null)
          const Padding(
            padding: EdgeInsets.all(S.x8),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: S.x8),
            child: Text(
              'Reports start with your first scored day.',
              textAlign: TextAlign.center,
              style: F.dBody.copyWith(color: DC.ink2),
            ),
          )
        else
          ...rows,
      ],
    );
  }
}

/// One of the two doors over the list: the year in review and the report.
class ReportDoor extends StatelessWidget {
  final IconData icon;
  final Color tint;
  final String title, sub;
  final VoidCallback onTap;
  const ReportDoor({
    super.key,
    required this.icon,
    required this.tint,
    required this.title,
    required this.sub,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: '$title. $sub',
        child: Container(
          padding: const EdgeInsets.all(S.x3),
          decoration: BoxDecoration(
            color: DC.card,
            borderRadius: R.rLg,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.lerp(DC.card, tint, .16)!, DC.card],
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: I.md, color: tint),
            const SizedBox(height: S.x3),
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.body.copyWith(color: DC.ink, fontWeight: FontWeight.w600)),
            Text(sub,
                maxLines: 2,
                style: F.cap.copyWith(color: DC.ink2)),
          ]),
        ),
      );
}

class _GroupHeading extends StatelessWidget {
  final String text;
  const _GroupHeading(this.text);

  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.fromLTRB(
      S.x1 + S.hair,
      S.x4 + S.half,
      0,
      S.x2 + S.half,
    ),
    child: Text(text.toUpperCase(), style: F.dInsight.copyWith(color: DC.ink)),
  );
}

/// One week or month in the list: its range, the small recovery ring and the
/// mean beside it.
class ReportRow extends StatelessWidget {
  final String label;
  final String? partial;
  final double? recovery;
  final VoidCallback? onTap;
  const ReportRow({
    super.key,
    required this.label,
    this.partial,
    this.recovery,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final r = recovery;
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x2 + S.hair),
      child: Pressable(
        onTap: onTap,
        semanticLabel:
            '$label${partial == null ? '' : ', $partial'}: recovery ${r == null ? 'not scored' : '${r.round()}%'}',
        child: Container(
          constraints: const BoxConstraints(minHeight: S.x16 - S.half / 5),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(
            horizontal: kDialPad,
            vertical: S.x2,
          ),
          decoration: dialCard(),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.dInsight.copyWith(color: DC.pure),
                    ),
                    if (partial != null) ...[
                      const SizedBox(height: S.x1 - S.hair),
                      Text(partial!, style: F.dLegend.copyWith(color: DC.ink2)),
                    ],
                  ],
                ),
              ),
              CustomPaint(
                size: const Size.square(S.x6 + S.half / 4),
                painter: Ring(
                  ((r ?? 0) / 100).clamp(0.0, 1.0),
                  r == null ? DC.track : recoveryColor(r),
                  DC.track,
                  stroke: S.x1 - S.hair / 2,
                  solid: true,
                  flatStart: true,
                ),
              ),
              const SizedBox(width: S.x3 - S.hair),
              SizedBox(
                width: S.x10,
                child: _fit(
                  Text(
                    r == null ? '--' : '${r.round()}%',
                    maxLines: 1,
                    style: F.nSmall.copyWith(color: DC.ink),
                  ),
                  Alignment.centerRight,
                ),
              ),
              const SizedBox(width: S.x3 + S.half / 4),
              const Icon(LucideIcons.chevronRight, size: I.lg, color: DC.ink2),
            ],
          ),
        ),
      ),
    );
  }
}

// ══════════════════ ONE RECAP ══════════════════

/// The sick days the user logged: every day of a sick period, and every
/// journal day tagged "sick".
Future<Set<String>> loadSickDays(LocalRepository repo) async {
  final out = <String>{};
  try {
    await IllnessMode.instance.load();
    out.addAll(IllnessMode.instance.sickDays());
  } catch (_) {}
  try {
    for (final r in await repo.getJournal(range: 'all')) {
      final d = r['date'], tags = r['tags'];
      if (d is String && tags is List && tags.contains('sick')) out.add(d);
    }
  } catch (_) {}
  return out;
}

/// Every saved session from [days] ago on, as the recap counts them.
Future<List<RecapSession>> loadRecapSessions(LocalRepository repo,
    {int days = 800}) async {
  final now = DateTime.now();
  final from = DateTime(now.year, now.month, now.day - days);
  try {
    return recapSessions(await repo.getSessions(
        from: from.millisecondsSinceEpoch ~/ 1000,
        to: now.millisecondsSinceEpoch ~/ 1000 + 86400,
        includeDetected: false));
  } catch (_) {
    return const [];
  }
}

class ReportScreen extends StatefulWidget {
  final ReportSpan span;

  /// A day inside the period to open.
  final String day;
  final Map<String, Map<String, double>>? series;
  final String? today;

  /// Sessions and sick days, given rather than read (the gallery, tests).
  final List<RecapSession>? sessions;
  final Set<String>? sick;
  const ReportScreen({
    super.key,
    required this.span,
    required this.day,
    this.series,
    this.today,
    this.sessions,
    this.sick,
  });

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  late ReportSpan _span = widget.span;
  late String _day = widget.day;
  Map<String, Map<String, double>>? _series;
  List<RecapSession>? _sessions;
  Set<String>? _sick;

  @override
  void initState() {
    super.initState();
    _series = widget.series;
    _sessions = widget.sessions;
    _sick = widget.sick;
    if (_series == null || _sessions == null || _sick == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) {
      if (mounted) {
        setState(() {
          _series ??= const {};
          _sessions ??= const [];
          _sick ??= const {};
        });
      }
      return;
    }
    try {
      _series ??= await loadReportSeries(repo);
      _sessions ??= await loadRecapSessions(repo);
      _sick ??= await loadSickDays(repo);
    } catch (_) {
      _series ??= const {};
      _sessions ??= const [];
      _sick ??= const {};
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final today = widget.today ?? todayLabel();
    final series = _series;
    final ready = series != null && _sessions != null && _sick != null;
    final r = !ready
        ? null
        : periodRecap(
            span: _span,
            day: _day,
            today: today,
            series: series,
            // Training only: a sauna or a meditation is not where the
            // training hours went.
            sessions: [
              for (final s in _sessions!)
                if (!isRecoveryType(s.type)) s
            ],
            sick: _sick!,
          );
    final first = [
      for (final m in series?.values ?? const <Map<String, double>>[])
        ...m.keys,
    ].fold<String?>(null, (a, d) => a == null || d.compareTo(a) < 0 ? d : a);
    final (from, to) = periodOf(_span, _day);
    // The pager steps to the nearest period with something stored, as the
    // list offers only those.
    final dataDays = reportDataDays(series ?? const {});
    String? earlier, later;
    if (first != null) {
      var p = periodBefore(_span, from);
      while (p.$2.compareTo(first) >= 0) {
        if (periodHasData(dataDays, p.$1, p.$2, today)) {
          earlier = p.$1;
          break;
        }
        p = periodBefore(_span, p.$1);
      }
      p = periodOf(_span, shiftDay(to, 1));
      while (p.$1.compareTo(today) <= 0) {
        if (periodHasData(dataDays, p.$1, p.$2, today)) {
          later = p.$1;
          break;
        }
        p = periodOf(_span, shiftDay(p.$2, 1));
      }
    }
    final word = _span == ReportSpan.week ? 'week' : 'month';

    return DialScaffold(
      title: _span == ReportSpan.week ? 'Weekly Recap' : 'Monthly Recap',
      trailing: r == null
          ? null
          : Pressable(
              onTap: () => Share.share(
                recapText(r, l),
                subject: reportRange(_span, from, to, l),
              ),
              semanticLabel: 'Share this recap',
              child: const SizedBox.square(
                dimension: S.tap,
                child: Icon(LucideIcons.share2, size: I.lg, color: DC.ink),
              ),
            ),
      children: [
        const SizedBox(height: S.x2),
        Center(
          child: Container(
            width: S.x16 * 4 + S.x12,
            decoration: const BoxDecoration(
              color: DC.chip,
              borderRadius: R.rPill,
            ),
            child: WindowPager(
              reportRange(_span, from, to, l),
              spread: true,
              tracking: 2,
              onEarlier: earlier == null
                  ? null
                  : () => setState(() => _day = earlier!),
              onLater: later == null
                  ? null
                  : () => setState(() => _day = later!),
            ),
          ),
        ),
        const SizedBox(height: S.x3),
        Center(
          child: RangeSegments(
            const ['WEEK', 'MONTH'],
            _span.index,
            (i) => setState(() {
              _span = ReportSpan.values[i];
              // The new span opens on the period holding the old one's end,
              // or today's if that is still to come.
              _day = to.compareTo(today) > 0 ? today : to;
            }),
            width: S.x16 * 2 + S.x6 - S.hair,
          ),
        ),
        const SizedBox(height: S.x4),
        if (r == null)
          const Padding(
            padding: EdgeInsets.all(S.x8),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (r.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: S.x4),
            child: Text(
              'Nothing was scored this $word.',
              textAlign: TextAlign.center,
              style: F.dBody.copyWith(color: DC.ink2),
            ),
          )
        else
          ReportBody(r),
      ],
    );
  }
}

/// 'September' for a month; 'this week' / 'last week' for the running week,
/// 'that week' / 'the week before' for one paged back to.
String _periodName(PeriodRecap r, bool before, AppLocalizations? l) {
  if (r.span == ReportSpan.week) {
    if (!r.partial) return before ? 'the week before' : 'that week';
    return before ? 'last week' : 'this week';
  }
  return monthName(DateTime.parse(before ? r.prevFrom : r.from).month, l);
}

String _capital(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

/// The headline: one sentence, its figure in its recovery colour, and the
/// line under it.
({List<(String, Color?)> spans, String? sub}) recapHeadline(
    PeriodRecap r, AppLocalizations? l) {
  final name = _periodName(r, false, l);
  final prev = _periodName(r, true, l);
  final inName = r.span == ReportSpan.week ? name : 'in $name';
  if (r.sickMode) {
    final n = r.sick.length;
    final runDays = daysBetween(r.sickFrom!, r.sickTo!) + 1;
    return (
      spans: [('$n sick ${n == 1 ? 'day' : 'days'} $inName.', null)],
      // Two illnesses in one period are not one as long as the gap.
      sub: '${r.sickBroken ? 'Sick in spells between ${dayMonth(r.sickFrom!, l)} and ${dayMonth(r.sickTo!, l)}' : 'Sick ${dayMonth(r.sickFrom!, l)} - ${dayMonth(r.sickTo!, l)} ($runDays days)'}. '
          'Every number here is compared with your healthy '
          'normal, the 4 weeks before you got sick.',
    );
  }
  final rec = r.now['recovery'], recB = r.before['recovery'];
  final dh = r.hoursNow - r.hoursBefore;
  // A week still running is not short of hours against a whole one.
  if (rec != null &&
      r.hoursBefore > 0 &&
      dh.abs() >= 3 &&
      !(r.partial && dh < 0)) {
    final more = dh > 0;
    final dRec = recB == null ? 0.0 : rec - recB;
    final steady = dRec.abs() < 3;
    final verb = steady ? 'held steady at' : (dRec > 0 ? 'rose to' : 'fell to');
    return (
      spans: [
        ('You trained ${dh.abs().round()} ${more ? 'more' : 'fewer'} hours '
            'than ${r.span == ReportSpan.week ? prev : prev}, and recovery '
            '$verb ', null),
        ('${rec.round()}%', recoveryColor(rec)),
        ('.', null),
      ],
      sub: more
          ? (dRec <= -3
              ? 'More work and lower recovery: worth easing off if it keeps '
                  'falling.'
              : 'More work without a drop in recovery usually means your body '
                  'is keeping up with the load.')
          : (dRec >= 3
              ? 'A lighter load gave your body room to recover.'
              : 'Recovery did not rise with the lighter load, so look at sleep '
                  'and stress too.'),
    );
  }
  if (rec == null) {
    return (
      spans: [
        ('No recovery was scored $inName.', null),
      ],
      sub: null,
    );
  }
  final tail = recB == null
      ? '.'
      : (rec - recB).abs() < 3
          ? ', about the same as $prev.'
          : ', ${(rec - recB).abs().round()} points '
              '${rec > recB ? 'up on' : 'down on'} $prev.';
  return (
    spans: [
      ('Recovery averaged ', null),
      ('${rec.round()}%', recoveryColor(rec)),
      (' $inName$tail', null),
    ],
    sub: null,
  );
}

/// The recap as plain text, for sharing.
String recapText(PeriodRecap r, AppLocalizations? l) {
  final h = recapHeadline(r, l);
  String f(String k, int dp, String unit) =>
      r.now[k] == null ? '--' : '${r.now[k]!.toStringAsFixed(dp)}$unit';
  final word = r.span == ReportSpan.week ? 'Weekly' : 'Monthly';
  return [
    '$word recap, ${reportRange(r.span, r.from, r.to, l)}'
        '${r.partial ? ' (so far)' : ''}',
    h.spans.map((s) => s.$1).join(),
    ?h.sub,
    'Recovery: ${f('recovery', 0, '%')}',
    'HRV: ${f('hrv', 1, ' ms')}',
    'Sleep performance: ${f('sleep_performance', 0, '%')}',
    'Training: ${r.hoursNow.toStringAsFixed(1)} h',
  ].join('\n');
}

/// Everything under the pager.
class ReportBody extends StatelessWidget {
  final PeriodRecap r;
  const ReportBody(this.r, {super.key});

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final h = recapHeadline(r, l);
    final prev = _periodName(r, true, l);
    String vs(double? b, int dp) =>
        r.sickMode
            ? 'vs your normal ${b == null ? '--' : b.toStringAsFixed(dp)}'
            : 'vs ${b == null ? '--' : b.toStringAsFixed(dp)}';
    String same() => r.sickMode ? 'same as your normal' : 'same as $prev';
    Widget tile(String label, String key, String unit, int dp, int better,
        {String? deltaUnit}) {
      final v = r.now[key], b = r.before[key];
      return RecapTile(
        label: label,
        value: v == null ? '--' : v.toStringAsFixed(dp),
        unit: v == null ? '' : unit,
        delta: RecapDelta(
          now: v,
          before: b,
          better: better,
          decimals: dp,
          unit: deltaUnit ?? '',
          against: vs(b, dp),
          same: same(),
        ),
      );
    }

    final skin = r.now['skin_temp_dev_c'];
    final tiles = r.sickMode
        ? [
            tile('Recovery', 'recovery', '%', 0, 1),
            tile('HRV', 'hrv', 'ms', 0, 1),
            tile('Resting HR', 'resting_hr', 'bpm', 0, -1),
            if (skin != null)
              RecapTile(
                label: 'Skin temp',
                value: '${skin >= 0 ? '+' : '−'}${skin.abs().toStringAsFixed(1)}',
                unit: '°C',
                delta: RecapDelta(
                  now: skin,
                  before: 0,
                  better: -1,
                  decimals: 1,
                  against: skin >= 0 ? 'above your normal' : 'below your normal',
                  same: 'same as your normal',
                ),
              )
            else
              tile('Sleep performance', 'sleep_performance', '%', 0, 1),
          ]
        : [
            tile('Recovery', 'recovery', '%', 0, 1),
            tile('HRV', 'hrv', 'ms', 1, 1),
            tile('Sleep performance', 'sleep_performance', '%', 0, 1),
            RecapTile(
              label: 'Training',
              value: r.hoursNow.toStringAsFixed(1),
              unit: 'h',
              delta: RecapDelta(
                now: r.hoursNow,
                before: r.hoursBefore,
                better: 0,
                decimals: 1,
                unit: 'h',
                against: 'vs ${r.hoursBefore.toStringAsFixed(1)}',
                same: same(),
              ),
            ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RecapCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(
              TextSpan(children: [
                for (final (t, color) in h.spans)
                  TextSpan(text: t, style: color == null ? null : TextStyle(color: color)),
              ]),
              style: F.dHead.copyWith(
                  color: DC.ink, fontWeight: FontWeight.w600, height: 1.3),
            ),
            if (h.sub != null) ...[
              const SizedBox(height: S.x3),
              Text(h.sub!,
                  style: F.dBody.copyWith(color: DC.ink2, height: 1.45)),
            ],
          ]),
        ),
        recapTiles(tiles),
        _EveryMorning(r),
        if (r.sickMode) ...[
          _IllnessSignals(r),
          if (r.bounce != null) _Bouncing(r),
          _SleepLine(r),
        ],
        if (r.weeks.length >= 2) _ByWeek(r),
        if (r.time.isNotEmpty) _WhereTime(r),
        if (!r.sickMode) _StoodOut(r),
      ],
    );
  }
}

class _EveryMorning extends StatelessWidget {
  final PeriodRecap r;
  const _EveryMorning(this.r);

  @override
  Widget build(BuildContext c) {
    final days = [
      for (final d in reportDays(r.from, r.to))
        if (d.compareTo(r.today) <= 0) d,
    ];
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const RecapTitle('Every morning',
            sub: 'Recovery score, one square per day'),
        Wrap(spacing: S.x2, runSpacing: S.x2, children: [
          CountChip(C.recGreen, '${r.green} green'),
          CountChip(C.recYellow, '${r.yellow} yellow'),
          CountChip(C.recRed, '${r.red} red'),
        ]),
        const SizedBox(height: S.x5),
        MorningGrid(days: days, recovery: r.recovery, sick: r.sick),
        if (r.sick.isNotEmpty) ...[
          const SizedBox(height: S.x3),
          Text(
            'Striped days are sick days you marked. Their numbers run low '
            "while you're sick, so they're left out of the averages, weeks "
            'and counts.',
            style: F.dBody.copyWith(color: DC.ink2, height: 1.45),
          ),
        ],
      ]),
    );
  }
}

class _ByWeek extends StatelessWidget {
  final PeriodRecap r;
  const _ByWeek(this.r);

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final best = r.bestWeek;
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const RecapTitle('Recovery by week'),
        for (final w in r.weeks)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x2),
            child: Row(children: [
              Expanded(
                flex: 5,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(dayRange(w.from, w.to, l),
                      style: F.dBody.copyWith(
                          color: w == best ? DC.ink : DC.ink2)),
                  if (w.sick > 0)
                    Text('${w.sick} sick ${w.sick == 1 ? 'day' : 'days'}',
                        style: F.dText.copyWith(color: DC.ink3)),
                ]),
              ),
              Expanded(
                flex: 4,
                child: RecapBar(
                  (w.mean ?? 0) / 100,
                  w.mean == null ? DC.track : recoveryColor(w.mean!),
                  hatched: w.mean == null && w.sick > 0,
                ),
              ),
              SizedBox(
                width: S.x16 + S.x1,
                child: Text(
                  w.mean != null
                      ? '${w.mean!.round()}%'
                      : (w.sick > 0 ? 'Sick' : '--'),
                  textAlign: TextAlign.right,
                  style: w.mean == null
                      ? F.dBody.copyWith(color: DC.ink2)
                      : F.nRow.copyWith(color: DC.ink),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _WhereTime extends StatelessWidget {
  final PeriodRecap r;
  const _WhereTime(this.r);

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final top = r.time
        .map((t) => math.max(t.$2, t.$3))
        .fold<double>(0, math.max);
    final rows = r.time.take(6).toList();
    final word = r.span == ReportSpan.week;
    String h(double v) => '${v.toStringAsFixed(1)} h';
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const RecapTitle('Where your time went'),
        for (final (i, (type, now, before)) in rows.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Row(children: [
              Expanded(
                flex: 5,
                child: Text(sessionName(type, l),
                    maxLines: 2,
                    style: F.dBody.copyWith(color: DC.ink2)),
              ),
              Expanded(
                flex: 6,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _hoursBar(now / (top <= 0 ? 1 : top), sessionTone(i), h(now),
                      DC.ink),
                  const SizedBox(height: S.x2),
                  _hoursBar(before / (top <= 0 ? 1 : top), DC.pastBar,
                      h(before), DC.ink3),
                ]),
              ),
            ]),
          ),
        const SizedBox(height: S.x2),
        Wrap(spacing: S.x5, runSpacing: S.x2, children: [
          // This period's bars take their session's tone, so its key shows
          // the tones rather than one colour none of them may have.
          _key(
              DC.ink,
              word && r.partial ? 'This week' : _capital(_periodName(r, false, l)),
              tones: [
                for (var i = 0; i < math.min(rows.length, 3); i++) sessionTone(i)
              ]),
          _key(DC.pastBar,
              word && r.partial ? 'Last week' : _capital(_periodName(r, true, l))),
        ]),
      ]),
    );
  }

  Widget _hoursBar(double frac, Color color, String label, Color ink) =>
      LayoutBuilder(builder: (c, box) {
        final max = math.max(0.0, box.maxWidth - S.x16);
        final w = frac <= 0
            ? 0.0
            : math.min(max, math.max(S.x1, max * frac.clamp(0.0, 1.0)));
        return Row(children: [
          Container(
            width: w,
            height: S.x2 + S.half,
            decoration: BoxDecoration(color: color, borderRadius: R.rSm),
          ),
          SizedBox(width: w > 0 ? S.x2 : 0),
          Flexible(
            child: Text(label,
                maxLines: 1,
                style: F.dText.copyWith(color: ink)),
          ),
        ]);
      });

  Widget _key(Color color, String text, {List<Color> tones = const []}) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (final t in tones.length > 1 ? tones : [tones.firstOrNull ?? color])
          Container(
              width: tones.length > 1 ? S.x2 : S.x3,
              height: S.x3,
              decoration: BoxDecoration(
                  color: t, borderRadius: tones.length > 1 ? null : R.rSm)),
        const SizedBox(width: S.x2),
        Flexible(child: Text(text, style: F.dBody.copyWith(color: DC.ink2))),
      ]);
}

class _StoodOut extends StatelessWidget {
  final PeriodRecap r;
  const _StoodOut(this.r);

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final parts = <Widget>[];
    final best = r.bestWeek;
    if (best != null && r.mean != null) {
      // The week's own recovery colour, the one "Recovery by week" gives it.
      final tone = recoveryColor(best.mean!);
      parts.add(_section('Best week', '${best.mean!.round()}%', tone, [
        _pair(dayRange(best.from, best.to, l), best.mean! / 100, tone,
            '${best.mean!.round()}%'),
        _pair('${_periodName(r, false, l)} average', r.mean! / 100, DC.pastBar,
            '${r.mean!.round()}%'),
      ]));
    }
    final low = r.lowest;
    if (low != null && r.recovery.length >= 3) {
      final days = [
        for (final d in reportDays(r.from, r.to))
          if (d.compareTo(r.today) <= 0) d,
      ];
      parts.add(_section('Toughest stretch', '${low.$2.round()}%',
          C.strainDown, [
        SizedBox(
          height: S.x12,
          child: CustomPaint(
            size: Size.infinite,
            painter: _SparkPaint(days, {
              for (final e in r.recovery.entries)
                if (!r.sick.contains(e.key)) e.key: e.value
            }, low.$1),
          ),
        ),
        const SizedBox(height: S.x2),
        Row(children: [
          Expanded(
            child: Text(dayMonth(days.first, l),
                style: F.dText.copyWith(color: DC.ink3)),
          ),
          Expanded(
            child: Text(dayMonth(days.last, l),
                textAlign: TextAlign.right,
                style: F.dText.copyWith(color: DC.ink3)),
          ),
        ]),
      ]));
    }
    for (final (key, name, unit, better, min) in const [
      ('resting_hr', 'RHR', 'bpm', -1, 1.0),
      ('hrv', 'HRV', 'ms', 1, 2.0),
    ]) {
      final a = r.now[key], b = r.before[key];
      if (a == null || b == null || (a - b).abs() < min) continue;
      final good = (a > b) == (better > 0);
      final word = good
          ? (key == 'hrv' ? 'rose' : 'improved')
          : (key == 'hrv' ? 'dipped' : 'slipped');
      final tone = good ? C.optimal : C.strainDown;
      final top = math.max(a, b) * 1.05;
      parts.add(_section(
          '$name $word',
          '${a > b ? '+' : '−'}${(a - b).abs().toStringAsFixed(1)} $unit',
          tone, [
        _pair(_periodName(r, false, l), a / top, tone,
            '${a.toStringAsFixed(1)} $unit'),
        _pair(_periodName(r, true, l), b / top, DC.pastBar,
            '${b.toStringAsFixed(1)} $unit'),
      ]));
    }
    if (parts.isEmpty) return const SizedBox();
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RecapTitle('What stood out'),
        for (final (i, p) in parts.indexed) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: S.x5),
              child: Divider(height: S.hair, thickness: S.hair, color: DC.line),
            ),
          p,
        ],
      ]),
    );
  }

  Widget _section(String title, String value, Color tone, List<Widget> body) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
              width: S.x3,
              height: S.x3,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle)),
          const SizedBox(width: S.x4),
          Expanded(
            child: Text(title.toUpperCase(),
                style: F.dNav.copyWith(color: DC.ink, letterSpacing: 2)),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: S.x16 * 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(value, style: F.nRow.copyWith(color: tone)),
            ),
          ),
        ]),
        const SizedBox(height: S.x3),
        ...body,
      ]);

  Widget _pair(String label, double frac, Color color, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x1 + S.half),
        child: Row(children: [
          Expanded(
            flex: 6,
            child: Text(label,
                maxLines: 2,
                style: F.dBody.copyWith(color: DC.ink2)),
          ),
          Expanded(flex: 5, child: RecapBar(frac, color, height: S.x3 + S.half)),
          SizedBox(
            width: S.x16 + S.x6,
            child: Text(value,
                textAlign: TextAlign.right,
                maxLines: 1,
                style: F.nRow.copyWith(color: DC.ink)),
          ),
        ]),
      );
}

/// The period's mornings as one white line on the healthy band, the lowest
/// marked.
class _SparkPaint extends CustomPainter {
  final List<String> days;
  final Map<String, double> v;
  final String low;
  _SparkPaint(this.days, this.v, this.low);

  @override
  void paint(Canvas canvas, Size s) {
    if (days.length < 2) return;
    final step = s.width / (days.length - 1);
    double y(double x) => s.height - (x / 100) * s.height;
    canvas.drawRect(Rect.fromLTRB(0, y(66), s.width, y(50)),
        Paint()..color = DC.column);
    final path = Path();
    var on = false;
    for (var i = 0; i < days.length; i++) {
      final x = v[days[i]];
      if (x == null) {
        on = false;
        continue;
      }
      final p = Offset(i * step, y(x));
      on ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
      on = true;
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = S.half
          ..strokeJoin = StrokeJoin.round
          ..color = DC.pure);
    final i = days.indexOf(low);
    if (i >= 0 && v[low] != null) {
      canvas.drawCircle(
          Offset(i * step, y(v[low]!)), S.x1 + S.hair, Paint()..color = C.strainDown);
    }
  }

  @override
  bool shouldRepaint(_SparkPaint o) => o.days != days || o.v != v;
}

class _IllnessSignals extends StatelessWidget {
  final PeriodRecap r;
  const _IllnessSignals(this.r);

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    String when(String d) {
      final at = DateTime.parse(d);
      return '${weekdayShortName(at.weekday, l)} ${at.day} ${monthShortName(at.month, l)}';
    }

    final rows = <(String, String, String, Color)>[];
    if (r.worst['resting_hr'] case final w?) {
      final n = w.normal;
      rows.add((
        'Highest resting heart rate',
        '${w.value.round()} bpm',
        '${n == null ? '' : '+${(w.value - n.mean).round()} over your normal · '}${when(w.day)}',
        DC.ink,
      ));
    }
    if (r.worst['hrv'] case final w?) {
      final n = w.normal;
      final pct = n == null || n.mean <= 0 ? null : (w.value / n.mean - 1) * 100;
      rows.add((
        'Lowest HRV',
        '${w.value.round()} ms',
        '${pct == null ? '' : '${pct >= 0 ? '+' : '−'}${pct.abs().round()}% vs your normal · '}${when(w.day)}',
        DC.ink,
      ));
    }
    if (r.worst['skin_temp_dev_c'] case final w?) {
      rows.add((
        'Highest skin temperature',
        '${w.value >= 0 ? '+' : '−'}${w.value.abs().toStringAsFixed(1)}°C',
        'vs your normal · ${when(w.day)}',
        DC.ink,
      ));
    }
    if (r.worst['resp_rate'] case final w?) {
      final n = w.normal;
      final d = n == null ? null : w.value - n.mean;
      rows.add((
        'Highest respiratory rate',
        w.value.toStringAsFixed(1),
        '${d == null ? '' : '${d >= 0 ? '+' : '−'}${d.abs().toStringAsFixed(1)} vs your normal · '}${when(w.day)}',
        DC.ink,
      ));
    }
    if (r.worst['recovery'] case final w?) {
      rows.add(('Lowest recovery', '${w.value.round()}%', when(w.day),
          recoveryColor(w.value)));
    }
    if (rows.isEmpty) return const SizedBox();
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RecapTitle('Illness signals',
            sub: 'Each signal at its worst this month.'),
        for (final (i, (title, value, sub, tone)) in rows.indexed) ...[
          if (i > 0)
            const Divider(height: S.x6, thickness: S.hair, color: DC.line),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: F.dBody.copyWith(color: DC.ink)),
                const SizedBox(height: S.x1),
                Text(sub, style: F.dText.copyWith(color: DC.ink2)),
              ]),
            ),
            const SizedBox(width: S.x3),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: S.x16 * 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topRight,
                child: Text(value, style: F.nRow.copyWith(color: tone)),
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}

class _Bouncing extends StatelessWidget {
  final PeriodRecap r;
  const _Bouncing(this.r);

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final b = r.bounce!;
    final back = b.back;
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const RecapTitle('Bouncing back'),
        Text.rich(
          back == null
              ? const TextSpan(text: 'Not back to your normal recovery yet.')
              : TextSpan(children: [
                  const TextSpan(text: 'Back to your normal recovery '),
                  TextSpan(
                      text: '$back ${back == 1 ? 'day' : 'days'}',
                      style: const TextStyle(color: DC.pure, fontWeight: FontWeight.w700)),
                  TextSpan(text: ' after you got better (${dayMonth(b.backDay!, l)}).'),
                ]),
          style: F.dBody.copyWith(color: DC.ink2, height: 1.45),
        ),
        const SizedBox(height: S.x3),
        Text(
          'Back means 3 mornings in a row with recovery and HRV inside your '
          'usual range.',
          style: F.dText.copyWith(color: DC.ink2, height: 1.45),
        ),
      ]),
    );
  }
}

class _SleepLine extends StatelessWidget {
  final PeriodRecap r;
  const _SleepLine(this.r);

  @override
  Widget build(BuildContext c) {
    final a = r.now['tst_min'], b = r.before['tst_min'];
    if (a == null) return const SizedBox();
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const RecapTitle('Sleep'),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'You slept '),
            TextSpan(
                text: hoursClock(a),
                style: const TextStyle(color: DC.pure, fontWeight: FontWeight.w700)),
            TextSpan(
                text: b == null
                    ? ' a night while sick.'
                    : ' a night while sick, vs ${hoursClock(b)} on a normal night.'),
          ]),
          style: F.dBody.copyWith(color: DC.ink2, height: 1.45),
        ),
      ]),
    );
  }
}

// Measured on the reference dials: a ring's stroke is 6.6 % of the ring, the digits stand 22.9 % of it tall (the
// numeral face's capitals are 74.5 % of its size, measured in a render) and
// the unit is about three quarters of the digits.
const _ringStroke = .066;
const _figureBox = .229 / .745;

/// A score on its ring, as the home dials draw one: [frac] of the way round
/// in [color] on the track, the figure and its unit across the middle.
class ScoreRing extends StatelessWidget {
  final double size, frac;
  final Color color;
  final String value, unit;
  const ScoreRing({
    super.key,
    required this.size,
    required this.frac,
    required this.color,
    required this.value,
    this.unit = '',
  });

  @override
  Widget build(BuildContext c) {
    final stroke = size * _ringStroke;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: Ring(
              frac.clamp(0.0, 1.0),
              color,
              DC.track,
              stroke: stroke,
              solid: true,
              flatStart: true,
            ),
          ),
          SizedBox(
            width: size - stroke * 2 - S.x2,
            height: size * _figureBox,
            child: FittedBox(
              fit: BoxFit.contain,
              child: _figure(value, unit, F.n34, F.n24),
            ),
          ),
        ],
      ),
    );
  }
}

/// [w] at its own size, or shrunk to the space it has (large text).
Widget _fit(Widget w, [Alignment alignment = Alignment.center]) =>
    FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: w);

/// A figure and a smaller unit on one baseline.
Widget _figure(
  String value,
  String unit,
  TextStyle big,
  TextStyle small, {
  Color color = DC.ink,
}) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Text(value, style: big.copyWith(color: color)),
      if (unit.isNotEmpty) ...[
        const SizedBox(width: S.hair),
        Text(unit, style: small.copyWith(color: color)),
      ],
    ],
  );
}

