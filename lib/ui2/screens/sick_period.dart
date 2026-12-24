// SICK PERIOD — what "Sick period" behind My Day's + opens: the year so far
// in sick days, "Feeling ill?" with what starting one does, the past periods
// and pacing mode (a daily strain budget that starts low for easing back).
// A past period opens on its own page: its mornings, its signals against the
// healthy normal before it, the weeks around it, how the person bounced back,
// their sleep, and its dates to fix or delete.
//
// The periods are the user's own word (IllnessMode); nothing here infers an
// illness from the data. Every figure is read off stored series
// (health_recap.dart), and pacing's budget off the person's own usual strain.

import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../blocker/app_blocker.dart';
import '../../compute/health_recap.dart';
import '../../data/day_label.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../state/illness_mode.dart';
import '../../state/prefs.dart';
import '../ui2.dart';
import 'dial_parts.dart';
import 'home/home_data.dart' show monthShortName, recoveryColor, weekdayShortName;
import 'home_screen.dart' show go, repoOf;
import 'recap_parts.dart';
import 'reports.dart' show loadReportSeries, loadSickDays;

/// After a period starts, ends or moves: today's strain target is worked
/// out again and the app blocker is told.
void _apply(BuildContext c) {
  AppState? app;
  try {
    app = c.read<AppState>();
  } catch (_) {}
  if (app != null) unawaited(app.rederiveDays({todayLabel()}));
  unawaited(AppBlocker.instance.refresh());
}

String _longDay(String d, AppLocalizations? l) {
  final at = DateTime.parse(d);
  return '${weekdayShortName(at.weekday, l)} ${at.day} ${monthShortName(at.month, l)}';
}

// ══════════════════ PACING MODE ══════════════════

/// Pacing mode: a daily strain budget that starts at 60 % of the person's
/// usual day and steps up to it, one step at a time, after two green
/// mornings on the current step. The person takes each step; it is never
/// taken for them.
class Pacing {
  Pacing._();
  static const _kOn = 'pacing.on', _kStep = 'pacing.step', _kSince = 'pacing.since';
  static const fractions = [.6, .7, .85, 1.0];

  static bool get on => Prefs.getBool(_kOn, false);
  static int get step => Prefs.getInt(_kStep, 0).clamp(0, fractions.length - 1);
  static String get since => Prefs.getString(_kSince, todayLabel());

  static void start() {
    Prefs.setBool(_kOn, true);
    Prefs.setInt(_kStep, 0);
    Prefs.setString(_kSince, todayLabel());
  }

  static void stop() => Prefs.setBool(_kOn, false);

  static void next() {
    Prefs.setInt(_kStep, math.min(step + 1, fractions.length - 1));
    Prefs.setString(_kSince, todayLabel());
  }

  /// The budgets from the person's usual strain (the mean of their last 28
  /// healthy days); null under a week of strain.
  static List<double>? budgets(Map<String, double> strain, Set<String> sick,
      String today) {
    final v = [
      for (var i = 1; i <= 28; i++)
        if (shiftLabel(today, -i) case final d when !sick.contains(d)) ?strain[d],
    ];
    if (v.length < 7) return null;
    final usual = v.reduce((a, b) => a + b) / v.length;
    return [for (final f in fractions) (usual * f * 10).round() / 10];
  }

  /// Whether the next step is on offer: the last two mornings since this
  /// step began were green.
  static bool offered(Map<String, double> recovery, String today) {
    if (!on || step >= fractions.length - 1) return false;
    final days = [today, shiftLabel(today, -1)];
    return days.every((d) => d.compareTo(since) > 0 && (recovery[d] ?? 0) >= 67);
  }
}

// ══════════════════ THE SCREEN ══════════════════

class SickPeriodScreen extends StatefulWidget {
  /// Series and sick days, given rather than read (tests).
  final Map<String, Map<String, double>>? series;
  final String? today;
  const SickPeriodScreen({super.key, this.series, this.today});

  @override
  State<SickPeriodScreen> createState() => _SickPeriodScreenState();
}

class _SickPeriodScreenState extends State<SickPeriodScreen> {
  final _m = IllnessMode.instance;
  Map<String, Map<String, double>>? _series;
  Set<String> _sick = const {};

  @override
  void initState() {
    super.initState();
    _series = widget.series;
    unawaited(_m.load().then((_) {
      if (mounted) setState(() => _sick = _m.sickDays(_today));
    }));
    if (_series == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
    }
  }

  String get _today => widget.today ?? todayLabel();

  Future<void> _load() async {
    final repo = repoOf(context);
    Map<String, Map<String, double>> s = const {};
    Set<String> sick = _m.sickDays(_today);
    if (repo != null) {
      try {
        s = await loadReportSeries(repo);
        sick = await loadSickDays(repo);
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _series = s;
        _sick = sick;
      });
    }
  }

  Future<void> _start({String? from}) async {
    await _m.start(from: from);
    if (!mounted) return;
    setState(() => _sick = {..._sick, ..._m.sickDays(_today)});
    _apply(context);
  }

  Future<void> _end() async {
    await _m.end();
    if (!mounted) return;
    _apply(context);
    setState(() {});
  }

  Future<void> _startEarlier() async {
    final t = DateTime.parse(_today);
    final picked = await pickDate(context,
        initial: DateTime(t.year, t.month, t.day - 1),
        first: DateTime(t.year - 1, t.month, t.day),
        last: t,
        title: 'When did it start?');
    if (picked == null || !mounted) return;
    await _start(from: dayLabelOf(picked));
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
        listenable: _m,
        builder: (c, _) => DialScaffold(
          title: 'Sick period',
          children: [
            const SizedBox(height: S.x2),
            _yearCard(c),
            _feelingCard(c),
            _pastCard(c),
            _PacingCard(
              series: _series ?? const {},
              sick: _sick,
              today: _today,
            ),
            const SizedBox(height: S.x8),
          ],
        ),
      );

  Widget _yearCard(BuildContext c) {
    final year = DateTime.parse(_today).year;
    final jan = '$year-01-01';
    final ps = [
      for (final p in _m.periods)
        if ((p.to ?? _today).compareTo(jan) >= 0) p,
    ];
    final days = {
      for (final d in _m.sickDays(_today))
        if (d.startsWith('$year-')) d
    };
    final longest = ps.fold<int>(0, (a, p) => math.max(a, p.days(_today)));
    Widget box(String n, String label) => Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x2, S.x4),
            decoration: const BoxDecoration(color: DC.weekCard, borderRadius: R.rLg),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n, style: F.n24.copyWith(color: DC.ink)),
              const SizedBox(height: S.x1),
              Text(label.toUpperCase(),
                  maxLines: 2,
                  style: F.dTiny.copyWith(
                      color: DC.ink2, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
            ]),
          ),
        );
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RecapTitle('$year so far'),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            box('${ps.length}', ps.length == 1 ? 'Sick period' : 'Sick periods'),
            const SizedBox(width: S.x2),
            box('${days.length}', 'Sick days'),
            const SizedBox(width: S.x2),
            box('$longest', 'Longest'),
          ]),
        ),
        const SizedBox(height: S.x5),
        SizedBox(
          height: S.x4,
          child: CustomPaint(
            size: Size.infinite,
            painter: _YearPaint(year, days, _today),
          ),
        ),
        const SizedBox(height: S.x2),
        Row(children: [
          for (final m in const ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'])
            Expanded(
              child: Text(m,
                  textAlign: TextAlign.center,
                  style: F.dTiny.copyWith(color: DC.ink3)),
            ),
        ]),
      ]),
    );
  }

  Widget _feelingCard(BuildContext c) {
    final open = _m.openPeriod;
    Widget fact(IconData icon, String text) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x4),
            decoration: const BoxDecoration(color: DC.weekCard, borderRadius: R.rLg),
            child: Column(children: [
              Icon(icon, size: I.md, color: DC.ink),
              const SizedBox(height: S.x3),
              Text(text.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: F.dTiny.copyWith(
                      color: DC.ink2, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
            ]),
          ),
        );
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(LucideIcons.thermometer, size: I.lg, color: DC.ink),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(
                open == null
                    ? 'Feeling ill?'
                    : 'Sick since ${_longDay(open.from, AppLocalizations.of(c))}',
                style: F.dTitle.copyWith(color: DC.ink)),
          ),
        ]),
        if (open != null) ...[
          const SizedBox(height: S.x1),
          Padding(
            padding: const EdgeInsets.only(left: S.x8 + S.x1),
            child: Text('Day ${open.days(_today)}. It runs until you end it.',
                style: F.dBody.copyWith(color: DC.ink2)),
          ),
        ],
        const SizedBox(height: S.x4),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            fact(LucideIcons.repeat2, 'Call: easy strain'),
            const SizedBox(width: S.x2),
            fact(LucideIcons.chartLine, 'Left out of your normal'),
            const SizedBox(width: S.x2),
            fact(LucideIcons.check, 'You end it'),
          ]),
        ),
        const SizedBox(height: S.x4),
        _WhiteButton(
          open == null ? "I'm sick, start today" : "I'm recovered",
          open == null ? () => _start() : _end,
        ),
        const SizedBox(height: S.x3),
        Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (open == null) ...[
            Pressable(
              onTap: _startEarlier,
              semanticLabel: 'Started earlier? Pick the first sick day',
              child: Padding(
                padding: const EdgeInsets.all(S.x2),
                child: Text('Started earlier?',
                    style: F.dBody.copyWith(
                        color: DC.ink2,
                        decoration: TextDecoration.underline,
                        decorationColor: DC.ink2)),
              ),
            ),
            const SizedBox(width: S.x4),
          ],
          _HowItWorks(
            'Sick period',
            'Tap "I\'m sick, start today" on a day you feel ill, or "Started '
                'earlier?" to pick the first sick day.\n\nWhile a sick period '
                'runs, your strain target stays easy, the coach keeps its advice '
                'gentle and blocked apps open. Your sick days are left out of '
                'your normal, so a week of low numbers does not drag down the '
                'baselines your scores are read against, and your recaps compare '
                'the illness with the four healthy weeks before it.\n\nIt runs '
                'until you end it with "I\'m recovered". You can fix its dates or '
                'delete it from its own page.',
          ),
        ]),
      ]),
    );
  }

  Widget _pastCard(BuildContext c) {
    final l = AppLocalizations.of(c);
    final past = [for (final p in _m.periods.reversed) if (p.to != null) p];
    final rec = _series?['recovery'] ?? const <String, double>{};
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RecapTitle('Past sick periods'),
        if (past.isEmpty)
          _quiet('Sick periods you end show here, each with its own page.')
        else
          for (final (i, p) in past.indexed) ...[
            if (i > 0)
              const Divider(height: S.x6, thickness: S.hair, color: DC.line),
            Pressable(
              onTap: () => go(
                  c,
                  SickPeriodDetail(
                      period: p, series: _series, today: widget.today)),
              semanticLabel:
                  '${dayMonth(p.from, l)} to ${dayMonth(p.to!, l)}, ${p.days(_today)} days',
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${dayMonth(p.from, l)} - ${dayMonth(p.to!, l)}',
                        style: F.dBody.copyWith(color: DC.ink)),
                    const SizedBox(height: S.x2),
                    SizedBox(
                      height: S.x3 + S.half,
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _StripPaint(
                            [for (var d = p.from; d.compareTo(p.to!) <= 0; d = shiftLabel(d, 1)) rec[d]]),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(width: S.x4),
                Column(children: [
                  Text('${p.days(_today)}', style: F.nRow.copyWith(color: DC.ink)),
                  Text('days', style: F.dText.copyWith(color: DC.ink2)),
                ]),
                const SizedBox(width: S.x2),
                const Icon(LucideIcons.chevronRight, size: I.md, color: DC.ink2),
              ]),
            ),
          ],
      ]),
    );
  }
}

Widget _quiet(String text) =>
    Text(text, style: F.dBody.copyWith(color: DC.ink3, height: 1.45));

/// The page's one white action.
class _WhiteButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool soft;
  final Color? ink;
  const _WhiteButton(this.label, this.onTap, {this.soft = false, this.ink});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          height: S.x12 + S.x2,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: soft ? DC.weekCard : DC.pure, borderRadius: R.rLg),
          child: Text(label.toUpperCase(),
              style: F.dNav.copyWith(
                  color: ink ?? (soft ? DC.ink : DC.scrim), letterSpacing: 2)),
        ),
      );
}

class _HowItWorks extends StatelessWidget {
  final String title, body;
  const _HowItWorks(this.title, this.body);

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: () => showInfoSheet(c, title, body),
        semanticLabel: 'How $title works',
        child: Padding(
          padding: const EdgeInsets.all(S.x2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
                child: Text('How it works',
                    style: F.dBody.copyWith(color: DC.ink2))),
            const SizedBox(width: S.x1),
            const Icon(LucideIcons.arrowUpRight, size: I.sm, color: DC.ink2),
          ]),
        ),
      );
}

/// The year as one track, its sick days striped and today a white tick.
class _YearPaint extends CustomPainter {
  final int year;
  final Set<String> sick;
  final String today;
  _YearPaint(this.year, this.sick, this.today);

  @override
  void paint(Canvas canvas, Size s) {
    final box = Offset.zero & s;
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(R.sm)),
        Paint()..color = DC.weekCard);
    final jan = '$year-01-01';
    final total = daysBetween(jan, '$year-12-31') + 1;
    final w = s.width / total;
    // One stripe run per sick run.
    final days = sick.toList()..sort();
    for (var i = 0; i < days.length;) {
      var j = i;
      while (j + 1 < days.length && daysBetween(days[j], days[j + 1]) == 1) {
        j++;
      }
      final a = daysBetween(jan, days[i]), b = daysBetween(jan, days[j]) + 1;
      paintHatch(canvas, Rect.fromLTRB(a * w, 0, math.max(b * w, a * w + S.x1), s.height),
          radius: S.half, step: S.x1 + S.half, color: DC.ink2);
      i = j + 1;
    }
    if (today.startsWith('$year-')) {
      final x = (daysBetween(jan, today) + .5) * w;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x - S.half / 2, -S.half, S.half, s.height + S.x1),
              const Radius.circular(S.hair)),
          Paint()..color = DC.pure);
    }
  }

  @override
  bool shouldRepaint(_YearPaint o) => o.sick != sick || o.today != today;
}

/// A period's mornings as a strip of striped squares in their colours.
class _StripPaint extends CustomPainter {
  final List<double?> v;
  _StripPaint(this.v);

  @override
  void paint(Canvas canvas, Size s) {
    if (v.isEmpty) return;
    final cell = math.min(s.height, s.width / v.length);
    final gap = cell * .18;
    for (var i = 0; i < v.length; i++) {
      final r = Rect.fromLTWH(i * cell, (s.height - cell) / 2, cell - gap, cell);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(S.half)),
          Paint()..color = v[i] == null ? DC.track : recoveryColor(v[i]!));
      paintHatch(canvas, r,
          radius: S.half, step: S.x1, color: DC.scrim.withValues(alpha: .35));
    }
  }

  @override
  bool shouldRepaint(_StripPaint o) => o.v != v;
}

class _PacingCard extends StatefulWidget {
  final Map<String, Map<String, double>> series;
  final Set<String> sick;
  final String today;
  const _PacingCard(
      {required this.series, required this.sick, required this.today});

  @override
  State<_PacingCard> createState() => _PacingCardState();
}

class _PacingCardState extends State<_PacingCard> {
  @override
  Widget build(BuildContext c) {
    final budgets =
        Pacing.budgets(widget.series['strain'] ?? const {}, widget.sick, widget.today);
    final on = Pacing.on;
    final step = Pacing.step;
    final offered =
        Pacing.offered(widget.series['recovery'] ?? const {}, widget.today);
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RecapTitle('Pacing mode',
            trailing: Text(on ? 'On' : 'Off',
                style: F.dBody.copyWith(color: on ? C.optimal : DC.ink2))),
        if (budgets == null)
          _quiet('Needs a week of your strain to size the budget from your '
              'usual day.')
        else ...[
          SizedBox(
            height: S.x16 + S.x4,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < budgets.length; i++) ...[
                if (i > 0) const SizedBox(width: S.x5),
                Expanded(
                  child: FractionallySizedBox(
                    heightFactor: .55 + .45 * i / (budgets.length - 1),
                    child: Container(
                      decoration: BoxDecoration(
                        color: (on ? i == step : i == 0)
                            ? DC.tierMid
                            : (on && i < step ? DC.ink3 : DC.weekCard),
                        borderRadius: R.rMd,
                      ),
                    ),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: S.x2),
          Row(children: [
            for (var i = 0; i < budgets.length; i++) ...[
              if (i > 0) const SizedBox(width: S.x5),
              Expanded(
                child: Text(budgets[i].toStringAsFixed(1),
                    textAlign: TextAlign.center,
                    style: F.nSmall.copyWith(
                        color: (on ? i == step : i == 0) ? DC.ink : DC.ink3)),
              ),
            ],
          ]),
          const SizedBox(height: S.x3),
          Text(
              on
                  ? "Today's strain budget is ${budgets[step].toStringAsFixed(1)}"
                  : 'A daily strain budget that starts low',
              style: F.dBody.copyWith(color: DC.ink2)),
          const SizedBox(height: S.x4),
          if (on && offered) ...[
            _WhiteButton('Take the next step', () {
              Pacing.next();
              setState(() {});
            }),
            const SizedBox(height: S.x2),
          ],
          _WhiteButton(on ? 'Turn off pacing mode' : 'Turn on pacing mode', () {
            on ? Pacing.stop() : Pacing.start();
            setState(() {});
          }, soft: true),
        ],
        const SizedBox(height: S.x3),
        const Center(
          child: _HowItWorks(
            'Pacing mode',
            'Pacing mode gives you a daily strain budget that starts low, for '
                'easing back after being sick or run down. It starts at 60% of '
                'your usual day and steps up to 70%, 85% and your full usual '
                'day.\n\nStay inside the budget each day. After two green '
                'mornings on a step, the next one is offered here; you choose '
                'whether to take it, and it is never taken for you. Turn it off '
                'whenever you are back to normal.',
          ),
        ),
        const SizedBox(height: S.x2),
        Text(
          "A guide for easing back, not medical advice. Rest more if you need "
          "to. If you're not getting better, talk to a doctor.",
          textAlign: TextAlign.center,
          style: F.dText.copyWith(color: DC.ink3, height: 1.45),
        ),
      ]),
    );
  }
}

// ══════════════════ ONE SICK PERIOD ══════════════════

class SickPeriodDetail extends StatefulWidget {
  final SickPeriod period;
  final Map<String, Map<String, double>>? series;
  final String? today;
  const SickPeriodDetail(
      {super.key, required this.period, this.series, this.today});

  @override
  State<SickPeriodDetail> createState() => _SickPeriodDetailState();
}

class _SickPeriodDetailState extends State<SickPeriodDetail> {
  late SickPeriod _p = widget.period;
  Map<String, Map<String, double>>? _series;
  Set<String> _sick = const {};
  bool _more = false;

  String get _today => widget.today ?? todayLabel();

  @override
  void initState() {
    super.initState();
    _series = widget.series;
    _sick = IllnessMode.instance.sickDays(_today);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) {
      if (mounted) setState(() => _series ??= const {});
      return;
    }
    try {
      _series ??= await loadReportSeries(repo);
      _sick = await loadSickDays(repo);
    } catch (_) {
      _series ??= const {};
    }
    if (mounted) setState(() {});
  }

  Future<void> _editDate(bool start) async {
    final t = DateTime.parse(_today);
    final cur = DateTime.parse(start ? _p.from : (_p.to ?? _today));
    final picked = await pickDate(context,
        initial: cur,
        first: start ? DateTime(t.year - 2) : DateTime.parse(_p.from),
        last: start ? DateTime.parse(_p.to ?? _today) : t,
        title: start ? 'First sick day' : 'Last sick day');
    if (picked == null || !mounted) return;
    final d = dayLabelOf(picked);
    final next = SickPeriod(start ? d : _p.from, start ? _p.to : d);
    await IllnessMode.instance.editPeriod(_p, next.from, next.to);
    if (!mounted) return;
    _apply(context);
    setState(() {
      _p = next;
      _sick = {...IllnessMode.instance.sickDays(_today)};
    });
  }

  Future<void> _delete() async {
    final ok = await showCardDialog<bool>(
      context,
      builder: (d) => CardDialog(
        title: 'Delete this sick period?',
        body: 'Its days count as healthy again in your normal and your recaps.',
        actions: [
          CardButton('Delete', onTap: () => Navigator.of(d).pop(true)),
          CardButton('Cancel',
              outline: true, onTap: () => Navigator.of(d).pop(false)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await IllnessMode.instance.deletePeriod(_p);
    if (!mounted) return;
    _apply(context);
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext c) {
    final series = _series;
    if (series == null) {
      return const DialScaffold(title: 'Sick period', children: [
        Padding(
          padding: EdgeInsets.all(S.x8),
          child: Center(child: CircularProgressIndicator()),
        ),
      ]);
    }
    final l = AppLocalizations.of(c);
    final st = sickStats(
      from: _p.from,
      to: _p.to ?? _today,
      today: _today,
      series: series,
      sick: _sick,
    );
    final n = _p.days(_today);
    final at = DateTime.parse(_p.from);
    final end = DateTime.parse(st.to);
    String full(DateTime d) =>
        '${weekdayShortName(d.weekday, l)} ${d.day} ${monthShortName(d.month, l)}';
    return DialScaffold(
      title: 'Sick period',
      children: [
        const SizedBox(height: S.x2),
        RecapCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(
                padding: EdgeInsets.only(top: S.x1),
                child: Icon(LucideIcons.thermometer, size: I.lg, color: DC.ink),
              ),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$n ${n == 1 ? 'day' : 'days'} sick',
                      style: F.dTitle.copyWith(color: DC.ink)),
                  Text(
                      _p.to == null
                          ? '${full(at)} - still sick'
                          : '${full(at)} - ${full(end)} ${end.year}',
                      style: F.dBody.copyWith(color: DC.ink2)),
                ]),
              ),
            ]),
            const SizedBox(height: S.x5),
            MorningGrid(
              days: st.window,
              recovery: series['recovery'] ?? const {},
              sick: {for (final d in st.window) if (st.sick.contains(d) && d.compareTo(_p.from) >= 0 && d.compareTo(st.to) <= 0) d},
              sickGrey: false,
              lowest: st.lowest?.day,
            ),
            const SizedBox(height: S.x3),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox.square(
                dimension: S.x3 + S.half,
                child: CustomPaint(painter: _KeyHatch()),
              ),
              const SizedBox(width: S.x2),
              Text('Sick', style: F.dText.copyWith(color: DC.ink2)),
              const SizedBox(width: S.x5),
              Container(
                width: S.x3 + S.half,
                height: S.x3 + S.half,
                decoration: BoxDecoration(
                    border: Border.all(color: DC.pure, width: S.half / 2 + S.hair),
                    borderRadius: R.rSm),
              ),
              const SizedBox(width: S.x2),
              Text('Lowest', style: F.dText.copyWith(color: DC.ink2)),
            ]),
          ]),
        ),
        _tiles(st),
        _whatHappened(st, l),
        _around(st, series, l),
        if (st.bounce != null) _bouncing(st),
        _sleep(st, series),
        _dates(l),
      ],
    );
  }

  Widget _tiles(SickStats st) {
    Widget tile(String label, String key, String unit, int better) {
      final v = st.during[key], b = st.normals[key]?.mean;
      return RecapTile(
        label: label,
        value: v == null ? '--' : v.round().toString(),
        unit: v == null ? '' : unit,
        delta: RecapDelta(
          now: v,
          before: b,
          better: better,
          against: 'vs your normal ${b == null ? '--' : b.round()}',
          same: 'same as your normal',
        ),
      );
    }

    final skin = st.during['skin_temp_dev_c'];
    return recapTiles([
      tile('Recovery', 'recovery', '%', 1),
      tile('HRV', 'hrv', 'ms', 1),
      tile('Resting HR', 'resting_hr', 'bpm', -1),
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
        tile('Resp. rate', 'resp_rate', '/min', -1),
    ]);
  }

  Widget _whatHappened(SickStats st, AppLocalizations? l) {
    Widget box(String value, String unit, String label, String sub,
            {Color color = DC.ink}) =>
        Container(
          padding: const EdgeInsets.all(S.x4),
          decoration: const BoxDecoration(color: DC.weekCard, borderRadius: R.rLg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: recapFigure(value, unit, color: color, big: F.n24),
            ),
            const SizedBox(height: S.x2),
            Text(label.toUpperCase(),
                style: F.dTiny.copyWith(
                    color: DC.ink2, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
            const SizedBox(height: S.x1),
            Text(sub, style: F.dText.copyWith(color: DC.ink2)),
          ]),
        );
    final boxes = <Widget>[];
    if (st.worst['recovery'] case final w?) {
      boxes.add(box('${w.value.round()}', '%', 'Lowest recovery',
          'Day ${dayOfRun(_p.from, w.day)}',
          color: const P().on(recoveryColor(w.value))));
    }
    if (st.worst['hrv'] case final w?) {
      final m = w.normal?.mean;
      boxes.add(box('${w.value.round()}', 'ms', 'Lowest HRV',
          m == null || m <= 0 ? 'Day ${dayOfRun(_p.from, w.day)}' : '${_signed(((w.value / m - 1) * 100).round())}%'));
    }
    if (st.worst['resting_hr'] case final w?) {
      final m = w.normal?.mean;
      boxes.add(box('${w.value.round()}', 'bpm', 'Highest RHR',
          m == null ? 'Day ${dayOfRun(_p.from, w.day)}' : _signed((w.value - m).round())));
    }
    if (st.worst['skin_temp_dev_c'] case final w?) {
      boxes.add(box(
          '${w.value >= 0 ? '+' : '−'}${w.value.abs().toStringAsFixed(1)}',
          '°C',
          'Skin temp peak',
          'Day ${dayOfRun(_p.from, w.day)}'));
    } else if (st.worst['resp_rate'] case final w?) {
      boxes.add(box(w.value.toStringAsFixed(1), '/min', 'Resp. rate peak',
          'Day ${dayOfRun(_p.from, w.day)}'));
    }
    if (boxes.isEmpty) return const SizedBox();
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RecapTitle('What happened'),
        for (var i = 0; i < boxes.length; i += 2) ...[
          if (i > 0) const SizedBox(height: S.x2),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: boxes[i]),
              const SizedBox(width: S.x2),
              Expanded(child: i + 1 < boxes.length ? boxes[i + 1] : const SizedBox()),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _around(SickStats st, Map<String, Map<String, double>> series,
      AppLocalizations? l) {
    final rec = series['recovery'] ?? const <String, double>{};
    final sick = {
      for (final d in st.window)
        if (d.compareTo(_p.from) >= 0 && d.compareTo(st.to) <= 0) d
    };
    var g = 0, y = 0, r = 0;
    for (final d in st.window) {
      final v = rec[d];
      if (v == null) continue;
      v >= 67 ? g++ : (v >= 34 ? y++ : r++);
    }
    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(top: S.x5, bottom: S.x2),
          child: Text(t.toUpperCase(),
              style: F.dLabel.copyWith(color: DC.ink2, letterSpacing: 1.6)),
        );
    Widget chart(String t, String key, Color color) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          label(t),
          SignalChart(
            days: st.window,
            values: key == 'tst_min'
                ? {for (final e in (series[key] ?? const <String, double>{}).entries) e.key: e.value / 60}
                : series[key] ?? const {},
            sick: sick,
            normal: key == 'tst_min'
                ? (st.normals[key] == null
                    ? null
                    : (mean: st.normals[key]!.mean / 60, sd: st.normals[key]!.sd / 60, n: st.normals[key]!.n))
                : st.normals[key],
            color: color,
            // Milliseconds and beats are whole numbers everywhere else.
            decimals: key == 'hrv' || key == 'resting_hr' ? 0 : 1,
            l: l,
          ),
        ]);
    final hasSkin = (series['skin_temp_dev_c'] ?? const {}).keys.any(st.window.contains);
    final hasResp = (series['resp_rate'] ?? const {}).keys.any(st.window.contains);
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RecapTitle('Around your sick days'),
        Row(children: [
          Expanded(
            child: Text('RECOVERY',
                style: F.dLabel.copyWith(color: DC.ink2, letterSpacing: 1.6)),
          ),
          Flexible(child: Text.rich(TextSpan(children: [
            TextSpan(text: '$g', style: const TextStyle(color: C.recGreen)),
            const TextSpan(text: ' · '),
            TextSpan(text: '$y', style: const TextStyle(color: C.recYellow)),
            const TextSpan(text: ' · '),
            TextSpan(text: '$r', style: const TextStyle(color: C.recRed)),
            const TextSpan(text: ' days'),
          ]), style: F.nSmall.copyWith(color: DC.ink2))),
        ]),
        const SizedBox(height: S.x3),
        RecoveryBars(days: st.window, values: rec, sick: sick),
        chart('HRV (ms)', 'hrv', CMK.blue),
        chart('Resting HR (bpm)', 'resting_hr', CMK.blue),
        const SizedBox(height: S.x4),
        const Divider(height: S.hair, thickness: S.hair, color: DC.line),
        Pressable(
          onTap: () => setState(() => _more = !_more),
          semanticLabel: 'More signals, ${_more ? 'open' : 'closed'}',
          child: SizedBox(
            height: S.x12 + S.x1,
            child: Row(children: [
              Expanded(
                child: Text('MORE SIGNALS',
                    style: F.dLabel.copyWith(color: DC.ink, letterSpacing: 1.8)),
              ),
              Icon(_more ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: I.md, color: DC.ink2),
            ]),
          ),
        ),
        if (_more) ...[
          chart('Sleep (hours)', 'tst_min', DC.ink2),
          chart('Day strain', 'strain', CMK.blue),
          if (hasSkin) chart('Skin temp (°C vs normal)', 'skin_temp_dev_c', C.strainDown),
          if (hasResp) chart('Respiratory rate (/min)', 'resp_rate', CMK.blue),
          const SizedBox(height: S.x3),
        ],
        Wrap(spacing: S.x4, runSpacing: S.x1, children: [
          Text('• daily', style: F.dText.copyWith(color: DC.ink2)),
          Text('— 7-day average', style: F.dText.copyWith(color: DC.ink2)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: S.x4,
                height: S.x2 + S.half,
                color: CMK.blue.withValues(alpha: .18)),
            const SizedBox(width: S.x1 + S.half),
            Flexible(
                child: Text('typical range',
                    style: F.dText.copyWith(color: DC.ink2))),
          ]),
        ]),
      ]),
    );
  }

  Widget _bouncing(SickStats st) {
    final b = st.bounce!;
    Widget dot(bool? ok) => Container(
          width: S.x3 + S.half,
          height: S.x3 + S.half,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ok == null ? DC.track : (ok ? C.optimal : C.amber)),
        );
    Widget row(String label, bool? Function(BounceDay) pick) => Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x1),
          child: Row(children: [
            SizedBox(
              width: S.x16 + S.x6,
              child: Text(label,
                  style: F.dTiny.copyWith(
                      color: DC.ink2, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
            ),
            for (final d in b.days) Expanded(child: Center(child: dot(pick(d)))),
          ]),
        );
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RecapTitle('Bouncing back'),
        if (b.back == null)
          Text('Not back to your normal yet.',
              style: F.dBody.copyWith(color: DC.ink2))
        else
          recapFigure('${b.back}', b.back == 1 ? 'day' : 'days'),
        const SizedBox(height: S.x4),
        if (b.days.isNotEmpty) ...[
          row('RECOVERY', (d) => d.recovery),
          row('HRV', (d) => d.hrv),
          row('RHR', (d) => d.rhr),
          Row(children: [
            const SizedBox(width: S.x16 + S.x6),
            for (var i = 0; i < b.days.length; i++)
              Expanded(
                child: Text('${i + 1}',
                    textAlign: TextAlign.center,
                    style: F.dTiny.copyWith(color: DC.ink3)),
              ),
          ]),
          const SizedBox(height: S.x3),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            dot(false),
            const SizedBox(width: S.x2),
            Text('Off', style: F.dText.copyWith(color: DC.ink2)),
            const SizedBox(width: S.x4),
            dot(true),
            const SizedBox(width: S.x2),
            Text('In range', style: F.dText.copyWith(color: DC.ink2)),
          ]),
        ],
        const SizedBox(height: S.x3),
        Text(
            'Back means 3 mornings in a row with recovery and HRV inside your '
            'usual range.',
            style: F.dText.copyWith(color: DC.ink3, height: 1.45)),
      ]),
    );
  }

  Widget _sleep(SickStats st, Map<String, Map<String, double>> series) {
    final during = st.during['tst_min'], normal = st.normals['tst_min'];
    if (during == null) return const SizedBox();
    final tst = series['tst_min'] ?? const <String, double>{};
    final d = normal == null ? null : (during - normal.mean).round();
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RecapTitle('Sleep'),
        if (d != null)
          Row(crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
            Text('${d > 0 ? '+' : (d < 0 ? '−' : '')}${d.abs()}',
                style: F.n34.copyWith(color: DC.ink)),
            const SizedBox(width: S.x3),
            Expanded(
              child: Text('min a night while sick',
                  style: F.dBody.copyWith(color: DC.ink2)),
            ),
          ])
        else
          Text('${hoursClock(during)} a night while sick',
              style: F.dBody.copyWith(color: DC.ink2)),
        const SizedBox(height: S.x4),
        SizedBox(
          height: S.x16 + S.x4,
          child: CustomPaint(
            size: Size.infinite,
            painter: _SleepBarsPaint(
                st.window, tst, _p.from, st.to, normal?.mean),
          ),
        ),
        const SizedBox(height: S.x2),
        Row(children: [
          for (final t in const ['BEFORE', 'SICK', 'AFTER'])
            Expanded(
              child: Text(t,
                  textAlign: t == 'BEFORE'
                      ? TextAlign.left
                      : (t == 'SICK' ? TextAlign.center : TextAlign.right),
                  style: F.dTiny.copyWith(
                      color: DC.ink3, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
            ),
        ]),
        if (normal != null) ...[
          const SizedBox(height: S.x3),
          Row(children: [
            Container(
                width: S.x4,
                height: S.x2,
                decoration: const BoxDecoration(color: DC.weekCard, borderRadius: R.rSm)),
            const SizedBox(width: S.x2),
            Flexible(
              child: Text('Your normal ${hoursClock(normal.mean)}',
                  style: F.dText.copyWith(color: DC.ink2)),
            ),
          ]),
        ],
      ]),
    );
  }

  Widget _dates(AppLocalizations? l) {
    Widget field(String label, String? day, VoidCallback onTap) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: F.dBody.copyWith(color: DC.ink)),
          const SizedBox(height: S.x1),
          Pressable(
            onTap: onTap,
            semanticLabel: 'Change $label',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
              decoration: BoxDecoration(
                  border: Border.all(color: DC.edge), borderRadius: R.rSm),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Text(day == null ? 'Still sick' : _longDay(day, l),
                      style: F.dBody.copyWith(color: DC.ink)),
                ),
                const SizedBox(width: S.x3),
                const Icon(LucideIcons.calendar, size: I.sm, color: DC.ink2),
              ]),
            ),
          ),
        ]);
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const RecapTitle('Dates'),
        field('Start', _p.from, () => _editDate(true)),
        const SizedBox(height: S.x3),
        field('End', _p.to, () => _editDate(false)),
        const SizedBox(height: S.x1),
        Text('No end while still sick', style: F.dText.copyWith(color: DC.ink3)),
        const SizedBox(height: S.x5),
        _WhiteButton('Delete this sick period', _delete, ink: C.danger),
      ]),
    );
  }
}

class _KeyHatch extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) => paintHatch(canvas, Offset.zero & s,
      radius: S.half, step: S.x1, color: DC.ink2);

  @override
  bool shouldRepaint(_KeyHatch o) => false;
}

/// Each night of the weeks around an illness as a bar, the sick nights
/// striped, the normal night a band behind.
class _SleepBarsPaint extends CustomPainter {
  final List<String> days;
  final Map<String, double> tst;
  final String from, to;
  final double? normal;
  _SleepBarsPaint(this.days, this.tst, this.from, this.to, this.normal);

  @override
  void paint(Canvas canvas, Size s) {
    if (days.isEmpty) return;
    final vs = [for (final d in days) ?tst[d]];
    final top = math.max(vs.isEmpty ? 1.0 : vs.reduce(math.max), normal ?? 0) * 1.1;
    final step = s.width / days.length;
    if (normal case final n?) {
      final y = s.height * (1 - n / top);
      canvas.drawRect(Rect.fromLTWH(0, y - S.x1, s.width, S.x2),
          Paint()..color = DC.weekCard);
    }
    for (var i = 0; i < days.length; i++) {
      final v = tst[days[i]];
      if (v == null) continue;
      final h = s.height * v / top;
      final r = Rect.fromLTWH(i * step + step * .15, s.height - h, step * .7, h);
      final sick = days[i].compareTo(from) >= 0 && days[i].compareTo(to) <= 0;
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(S.hair)),
          Paint()..color = sick ? DC.dim : DC.pastBar);
      if (sick) {
        paintHatch(canvas, r,
            radius: S.hair, step: S.x1, color: CMK.blue.withValues(alpha: .6));
      }
    }
  }

  @override
  bool shouldRepaint(_SleepBarsPaint o) => o.days != days || o.tst != tst;
}

/// "+4", "−2", "0".
String _signed(int n) => n > 0 ? '+$n' : (n < 0 ? '−${-n}' : '0');
