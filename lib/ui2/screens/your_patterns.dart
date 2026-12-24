// YOUR PATTERNS — from the Health tab: what tomorrow's recovery is likely to
// be with today's strain and tonight's sleep, what moves the person's HRV and
// resting heart rate the next morning, and where their training hours went
// week by week. Every figure is read off their own days (health_recap.dart);
// sick days they logged are left out, and a card without enough days says
// what it is waiting for.

import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/health_recap.dart';
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../ui2.dart';
import 'activity_history.dart' show ActivityHistoryScreen;
import 'dial_parts.dart';
import 'home_screen.dart' show go, repoOf;
import 'home/home_data.dart' show recoveryColor, weekdayShortName;
import 'recap_parts.dart';
import 'reports.dart' show ScoreRing, loadRecapSessions, loadSickDays;
import 'trend_view.dart' show TrendViewScreen, kCompareTile;

/// Everything the screen shows, loaded once.
class PatternsData {
  final String today;
  final Map<String, Map<String, double>> series;
  final List<RecapSession> sessions;
  final Set<String> sick;

  /// The usual wake time, minutes after midnight; null without nights.
  final double? usualWake;

  const PatternsData({
    required this.today,
    this.series = const {},
    this.sessions = const [],
    this.sick = const {},
    this.usualWake,
  });

  static Future<PatternsData> load(LocalRepository repo, String today) async {
    final series = {
      for (final k in const [
        'recovery',
        'strain',
        'tst_min',
        'hrv',
        'resting_hr',
        'nap_min',
      ])
        k: await dialSeries(repo, k),
    };
    double? wake;
    try {
      final nights = await bedAndWake(repo, day: today, nights: 14);
      if (nights.isNotEmpty) {
        // Minutes after noon, past midnight into the morning.
        final m = nights.values.map((n) => n.wake).reduce((a, b) => a + b) /
            nights.length;
        wake = (m + 720) % 1440;
      }
    } catch (_) {}
    return PatternsData(
      today: today,
      series: series,
      sessions: await loadRecapSessions(repo, days: 400),
      sick: await loadSickDays(repo),
      usualWake: wake,
    );
  }
}

class YourPatternsScreen extends StatefulWidget {
  final PatternsData? data;
  const YourPatternsScreen({super.key, this.data});

  @override
  State<YourPatternsScreen> createState() => _YourPatternsScreenState();
}

class _YourPatternsScreenState extends State<YourPatternsScreen> {
  PatternsData? _d;

  @override
  void initState() {
    super.initState();
    _d = widget.data;
    if (_d == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
    }
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    final today = todayLabel();
    PatternsData d;
    try {
      d = repo == null
          ? PatternsData(today: today)
          : await PatternsData.load(repo, today);
    } catch (_) {
      d = PatternsData(today: today);
    }
    if (mounted) setState(() => _d = d);
  }

  @override
  Widget build(BuildContext c) {
    final d = _d;
    return DialScaffold(
      title: 'Your Patterns',
      children: [
        const SizedBox(height: S.x4),
        if (d == null)
          const Padding(
            padding: EdgeInsets.all(S.x8),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          _ForecastCard(d),
          _MovesCard(d),
          _WeeklyHoursCard(d),
          const SizedBox(height: S.x8),
        ],
      ],
    );
  }
}

Widget _waiting(String why) =>
    Text(why, style: F.dBody.copyWith(color: DC.ink3, height: 1.45));

String _bandWord(double v) => v >= 67 ? 'Green' : (v >= 34 ? 'Yellow' : 'Red');

// ══════════════════ TOMORROW'S RECOVERY ══════════════════

class _ForecastCard extends StatefulWidget {
  final PatternsData d;
  const _ForecastCard(this.d);

  @override
  State<_ForecastCard> createState() => _ForecastCardState();
}

class _ForecastCardState extends State<_ForecastCard> {
  late final ForecastModel? _m = fitForecast(
      series: widget.d.series,
      sick: widget.d.sick,
      before: shiftLabel(widget.d.today, 1));
  late final ForecastCheck? _check = _m == null
      ? null
      : checkForecast(
          series: widget.d.series, sick: widget.d.sick, today: widget.d.today);

  /// Today's strain so far, and the usual night.
  late final double _soFar =
      widget.d.series['strain']?[widget.d.today] ?? 0;
  late final double _usual = () {
    final t = widget.d.series['tst_min'] ?? const {};
    final v = [
      for (var i = 0; i < 28; i++) ?t[shiftLabel(widget.d.today, -i)],
    ];
    return v.isEmpty ? 450.0 : v.reduce((a, b) => a + b) / v.length;
  }();
  late double _strain = _soFar;
  late double _sleep = (_usual / 15).round() * 15.0;
  bool _plan = false, _doing = false;

  @override
  Widget build(BuildContext c) {
    final m = _m;
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text("TOMORROW'S RECOVERY",
            style: F.dNav.copyWith(color: DC.ink, letterSpacing: 2)),
        const SizedBox(height: S.x2),
        Row(children: [
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x1),
            decoration:
                const BoxDecoration(color: DC.weekCard, borderRadius: R.rSm),
            child: Text('FORECAST',
                style: F.dTiny.copyWith(
                    color: DC.ink2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2)),
          ),
        ]),
        const SizedBox(height: S.x4),
        if (m == null)
          _waiting('Needs $kForecastMinDays healthy mornings with the strain '
              'of the day before and the night\'s sleep.')
        else
          ..._body(c, m),
      ]),
    );
  }

  List<Widget> _body(BuildContext c, ForecastModel m) {
    final mean = m.predict(_strain, _sleep / 60);
    final ch = m.chances(mean);
    final tone = recoveryColor(mean);
    final parts = [
      (ch.red, C.recRed, 'red'),
      (ch.yellow, C.recYellow, 'yellow'),
      (ch.green, C.recGreen, 'green'),
    ];
    return [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        ScoreRing(
          size: S.x16 * 2,
          frac: mean / 100,
          color: tone,
          value: '${mean.round()}',
          unit: '%',
        ),
        const SizedBox(width: S.x8),
        Flexible(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('most likely', style: F.dBody.copyWith(color: DC.ink2)),
            Text(_bandWord(mean),
                style:
                    F.dHead.copyWith(color: tone, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
      const SizedBox(height: S.x4),
      Center(
        child: Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'With '),
            TextSpan(
                text: _strain.toStringAsFixed(1),
                style: const TextStyle(color: DC.ink, fontWeight: FontWeight.w700)),
            const TextSpan(text: ' strain and '),
            TextSpan(
                text: hoursClock(_sleep),
                style: const TextStyle(color: DC.ink, fontWeight: FontWeight.w700)),
            const TextSpan(text: ' sleep'),
          ]),
          style: F.dBody.copyWith(color: DC.ink2),
        ),
      ),
      const SizedBox(height: S.x4),
      SizedBox(
        height: S.x3,
        child: Row(children: [
          for (final (i, (p, color, _)) in parts.indexed)
            if (p >= .01)
              Expanded(
                flex: (p * 1000).round(),
                child: Container(
                  margin: EdgeInsets.only(left: i == 0 ? 0 : S.half),
                  decoration: BoxDecoration(color: color, borderRadius: R.rSm),
                ),
              ),
        ]),
      ),
      const SizedBox(height: S.x2),
      Wrap(spacing: S.x5, runSpacing: S.x1, children: [
        for (final (p, _, name) in parts)
          if (p >= .05)
            Text.rich(
              TextSpan(children: [
                TextSpan(
                    text: '${(p * 100).round()}%',
                    style: F.nSmall.copyWith(color: DC.ink)),
                TextSpan(text: ' $name'),
              ]),
              style: F.dText.copyWith(color: DC.ink2),
            ),
      ]),
      const SizedBox(height: S.x5),
      _sliderRow(
        "Today's strain",
        _strain.toStringAsFixed(1),
        '${_soFar.toStringAsFixed(1)} so far',
        Slider(
          value: _strain.clamp(_soFar, 21.0),
          min: _soFar.clamp(0.0, 20.9),
          max: 21,
          onChanged: (v) => setState(() => _strain = (v * 10).round() / 10),
          semanticFormatterCallback: (v) => 'Strain ${v.toStringAsFixed(1)}',
        ),
      ),
      _sliderRow(
        'Sleep tonight',
        hoursClock(_sleep),
        'usual ${hoursClock(_usual)}',
        Slider(
          value: _sleep.clamp(240.0, 660.0),
          min: 240,
          max: 660,
          divisions: 28,
          onChanged: (v) => setState(() => _sleep = v),
          semanticFormatterCallback: (v) => 'Sleep ${hoursClock(v)}',
        ),
      ),
      const SizedBox(height: S.x2),
      const Divider(height: S.hair, thickness: S.hair, color: DC.line),
      _fold('Your plan for tomorrow', _plan, () => setState(() => _plan = !_plan)),
      if (_plan) _planBody(c, m, mean),
      const Divider(height: S.hair, thickness: S.hair, color: DC.line),
      _fold("How it's been doing", _doing, () => setState(() => _doing = !_doing),
          badge: _check?.inside),
      if (_doing) _doingBody(c),
    ];
  }

  Widget _sliderRow(String label, String value, String note, Widget slider) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
          Expanded(
              child: Text(label, style: F.dBody.copyWith(color: DC.ink2))),
          Flexible(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: value, style: F.nRow.copyWith(color: DC.ink)),
                TextSpan(text: ' · $note'),
              ]),
              textAlign: TextAlign.right,
              style: F.dText.copyWith(color: DC.ink2),
            ),
          ),
        ]),
        // The track runs the card's width; the row keeps a finger's height.
        SizedBox(
          height: S.x10,
          child: SliderTheme(
          data: SliderThemeData(
            trackHeight: S.x1 + S.half / 2,
            activeTrackColor: DC.pure,
            // The plain track is invisible on the card's own ground.
            inactiveTrackColor: DC.dim,
            thumbColor: DC.pure,
            overlayColor: DC.pure.withValues(alpha: .08),
            trackShape: const RoundedRectSliderTrackShape(),
            padding: EdgeInsets.zero,
            showValueIndicator: ShowValueIndicator.never,
            activeTickMarkColor: Colors.transparent,
            inactiveTickMarkColor: Colors.transparent,
          ),
          child: slider,
        ),
        ),
      ]);

  Widget _fold(String title, bool open, VoidCallback onTap, {int? badge}) =>
      Pressable(
        onTap: onTap,
        semanticLabel: '$title, ${open ? 'open' : 'closed'}',
        child: SizedBox(
          height: S.x16,
          child: Row(children: [
            Expanded(
              child: Text(title.toUpperCase(),
                  style: F.dLabel.copyWith(color: DC.ink, letterSpacing: 1.8)),
            ),
            if (badge != null) ...[
              SizedBox.square(
                dimension: S.x8,
                child: CustomPaint(
                  painter: Ring((badge / 14).clamp(0.0, 1.0), C.optimal,
                      DC.track,
                      stroke: S.half + S.hair / 2, solid: true),
                  child: Center(
                    child: Text('$badge',
                        style: F.dTiny.copyWith(
                            color: DC.ink, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
              const SizedBox(width: S.x3),
            ],
            Icon(open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                size: I.md, color: DC.ink2),
          ]),
        ),
      );

  Widget _planBody(BuildContext c, ForecastModel m, double mean) {
    final cap = m.greenStrainCap(_sleep / 60);
    final need = m.greenSleep(_strain);
    final green = mean >= 67;
    final reach = need != null && need * 60 <= 660;
    final goal = green
        ? 'Stay green'
        : reach
            ? 'Get to green'
            : (mean >= 34 ? 'Stay out of the red' : 'Rest up');
    final goalTone = green || reach ? C.recGreen : C.recYellow;
    final chips = <(IconData, String)>[];
    if (cap != null) {
      chips.add(cap <= _soFar + .3
          ? (LucideIcons.zap, 'Stop now')
          : (LucideIcons.zap,
              'Keep strain under ${math.min(cap, 21.0).toStringAsFixed(1)}'));
    }
    if (need != null && reach) {
      final sleepMin = (math.max(need * 60, _sleep) / 15).ceil() * 15;
      final w = widget.d.usualWake;
      String by = '';
      if (w != null) {
        final bed = ((w - sleepMin) % 1440 + 1440) % 1440;
        by = ' · by ${MaterialLocalizations.of(c).formatTimeOfDay(TimeOfDay(hour: bed ~/ 60, minute: (bed % 60).round()), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(c))}';
      }
      chips.add((LucideIcons.moon, 'Sleep ${hoursClock(sleepMin)}$by'));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
              width: S.x2 + S.half,
              height: S.x2 + S.half,
              decoration: BoxDecoration(color: goalTone, shape: BoxShape.circle)),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(goal,
                style: F.dBody.copyWith(color: DC.ink, fontWeight: FontWeight.w600)),
          ),
        ]),
        for (final (icon, text) in chips)
          Padding(
            padding: const EdgeInsets.only(left: S.x5, top: S.x2),
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: S.x3, vertical: S.x2),
              decoration: const BoxDecoration(
                  color: DC.weekCard, borderRadius: R.rPill),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: I.sm, color: DC.ink2),
                const SizedBox(width: S.x2),
                Flexible(child: Text(text, style: F.dText.copyWith(color: DC.ink))),
              ]),
            ),
          ),
        if (chips.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: S.x2),
            child: Text(
                'Your own days do not show strain or sleep moving your '
                'recovery enough to plan around.',
                style: F.dText.copyWith(color: DC.ink2)),
          ),
      ]),
    );
  }

  Widget _doingBody(BuildContext c) {
    final k = _check;
    if (k == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: S.x4),
        child: _waiting('Needs a week of healthy mornings it could have '
            'forecast to show how close it gets.'),
      );
    }
    final l = AppLocalizations.of(c);
    final last = k.points.last;
    final lo = k.points.map((p) => p.lo).reduce(math.min).round();
    final hi = k.points.map((p) => p.hi).reduce(math.max).round();
    final diff = k.offByAverage - k.offBy;
    final compare = diff.abs() < 1.5
        ? 'About as close as guessing your average.'
        : diff > 0
            ? 'Closer than guessing your average.'
            : 'Not yet closer than guessing your average.';
    final at = DateTime.parse(last.day);
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          'Likely range tomorrow: $lo-$hi%. Last ${k.points.length} healthy '
          'mornings: ${k.inside} landed inside the likely range; off by '
          '${k.offBy.round()} points on average.',
          style: F.dBody.copyWith(color: DC.ink2, height: 1.45),
        ),
        const SizedBox(height: S.x1),
        Text('$compare Fitted on your last ${_m!.n} healthy mornings.',
            style: F.dBody.copyWith(color: DC.ink2, height: 1.45)),
        const SizedBox(height: S.x4),
        SizedBox(
          height: S.x16 * 2 + S.x8,
          child: CustomPaint(
              size: Size.infinite, painter: _CheckPaint(k.points)),
        ),
        const SizedBox(height: S.x2),
        Row(children: [
          Expanded(
            child: Text(dayMonth(k.points.first.day, l),
                style: F.dTiny.copyWith(color: DC.ink3)),
          ),
          Expanded(
            child: Text(dayMonth(last.day, l),
                textAlign: TextAlign.right,
                style: F.dTiny.copyWith(color: DC.ink3)),
          ),
        ]),
        const SizedBox(height: S.x3),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: '${weekdayShortName(at.weekday, l)} ${dayMonth(last.day, l)} · actual '),
            TextSpan(
                text: '${last.actual.round()}%',
                style: TextStyle(color: recoveryColor(last.actual), fontWeight: FontWeight.w700)),
            const TextSpan(text: ' · forecast '),
            TextSpan(
                text: '${last.forecast.round()}%',
                style: const TextStyle(color: DC.ink, fontWeight: FontWeight.w700)),
            TextSpan(text: ' · off by ${(last.actual - last.forecast).abs().round()}'),
          ]),
          style: F.dBody.copyWith(color: DC.ink2),
        ),
        Text('your average ${last.average.round()}%',
            style: F.dBody.copyWith(color: DC.ink2)),
        const SizedBox(height: S.x3),
        Wrap(spacing: S.x4, runSpacing: S.x1, children: [
          _legend(const _Dash(dotted: false), 'forecast'),
          _legend(Container(width: S.x3, height: S.x2, color: DC.weekCard), 'likely range'),
          _legend(Container(width: S.x2, height: S.x2, decoration: const BoxDecoration(color: C.recGreen, shape: BoxShape.circle)), 'actual'),
          _legend(const _Dash(dotted: true), 'your average'),
        ]),
      ]),
    );
  }

  Widget _legend(Widget mark, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        mark,
        const SizedBox(width: S.x1 + S.half),
        Flexible(child: Text(text, style: F.dText.copyWith(color: DC.ink2))),
      ]);
}

class _Dash extends StatelessWidget {
  final bool dotted;
  const _Dash({required this.dotted});

  @override
  Widget build(BuildContext c) => CustomPaint(
      size: const Size(S.x4, S.x2), painter: _DashPaint(dotted));
}

class _DashPaint extends CustomPainter {
  final bool dotted;
  _DashPaint(this.dotted);

  @override
  void paint(Canvas canvas, Size s) => _dashLine(canvas, Offset(0, s.height / 2),
      Offset(s.width, s.height / 2), dotted ? CMK.blue : DC.ink2,
      dash: dotted ? S.hair : S.x1, gap: dotted ? S.half : S.half);

  @override
  bool shouldRepaint(_DashPaint o) => false;
}

void _dashLine(Canvas canvas, Offset a, Offset b, Color color,
    {double dash = S.x1, double gap = S.half, double width = S.half}) {
  final p = Paint()
    ..color = color
    ..strokeWidth = width;
  final len = (b - a).distance;
  if (len <= 0) return;
  final dir = (b - a) / len;
  for (var t = 0.0; t < len; t += dash + gap) {
    canvas.drawLine(a + dir * t, a + dir * math.min(t + dash, len), p);
  }
}

/// The last mornings: the likely range as a band, the forecast dashed, the
/// person's average dotted, each actual morning a dot in its colour.
class _CheckPaint extends CustomPainter {
  final List<ForecastPoint> pts;
  _CheckPaint(this.pts);

  @override
  void paint(Canvas canvas, Size s) {
    if (pts.length < 2) return;
    const left = S.x6;
    final w = s.width - left - S.x2;
    final step = w / (pts.length - 1);
    double x(int i) => left + i * step;
    double y(double v) => S.x2 + (1 - v / 100) * (s.height - S.x4);

    // The red floor, under 34.
    canvas.drawRect(Rect.fromLTRB(left, y(33), left + w, y(0)),
        Paint()..color = C.recRed.withValues(alpha: .12));
    final band = Path()..moveTo(x(0), y(pts[0].hi));
    for (var i = 1; i < pts.length; i++) {
      band.lineTo(x(i), y(pts[i].hi));
    }
    for (var i = pts.length - 1; i >= 0; i--) {
      band.lineTo(x(i), y(pts[i].lo));
    }
    band.close();
    canvas.drawPath(band, Paint()..color = DC.weekCard);

    for (var i = 0; i < pts.length - 1; i++) {
      _dashLine(canvas, Offset(x(i), y(pts[i].forecast)),
          Offset(x(i + 1), y(pts[i + 1].forecast)), DC.ink2);
      _dashLine(canvas, Offset(x(i), y(pts[i].average)),
          Offset(x(i + 1), y(pts[i + 1].average)), CMK.blue,
          dash: S.hair, gap: S.half);
    }
    final line = Paint()
      ..color = DC.ink3
      ..strokeWidth = S.hair;
    for (var i = 0; i < pts.length - 1; i++) {
      canvas.drawLine(Offset(x(i), y(pts[i].actual)),
          Offset(x(i + 1), y(pts[i + 1].actual)), line);
    }
    for (var i = 0; i < pts.length; i++) {
      final c = Offset(x(i), y(pts[i].actual));
      canvas.drawCircle(c, S.x1, Paint()..color = DC.bgFoot);
      canvas.drawCircle(
          c,
          S.x1,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = S.half
            ..color = recoveryColor(pts[i].actual));
    }
    // The axis figures.
    for (final v in const [100.0, 67.0, 34.0]) {
      final tp = TextPainter(
        text: TextSpan(
            text: '${v.round()}', style: F.dTiny.copyWith(color: DC.ink3)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y(v) - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_CheckPaint o) => o.pts != pts;
}

// ══════════════════ WHAT MOVES YOUR NUMBERS ══════════════════

class _MovesCard extends StatefulWidget {
  final PatternsData d;
  const _MovesCard(this.d);

  @override
  State<_MovesCard> createState() => _MovesCardState();
}

class _MovesCardState extends State<_MovesCard> {
  int _outcome = 0; // HRV, RHR
  int _tab = 0; // sessions, sleep, recovery

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final d = widget.d;
    final key = _outcome == 0 ? 'hrv' : 'resting_hr';
    final outcome = d.series[key] ?? const <String, double>{};
    final dataDays = {...outcome.keys};
    final rows = switch (_tab) {
      0 => movesAfter(
          outcome: outcome,
          groups: sessionGroups(d.sessions,
              today: d.today, isRecovery: isRecoveryType, dataDays: dataDays),
          sick: d.sick),
      1 => movesAfter(
          outcome: outcome,
          groups: sleepGroups(d.series['tst_min'] ?? const {}, today: d.today),
          sick: d.sick,
          sameDay: true),
      _ => movesAfter(
          outcome: outcome,
          groups: recoveryGroups(d.sessions,
              today: d.today,
              isRecovery: isRecoveryType,
              dataDays: dataDays,
              naps: d.series['nap_min'] ?? const {}),
          sick: d.sick),
    };
    // Sleep reads shortest first, like the clock.
    if (_tab == 1) {
      const order = ['<6', '6-7', '7-8', '8+'];
      rows.sort((a, b) => order.indexOf(a.key).compareTo(order.indexOf(b.key)));
    }
    final shown = rows.take(8).toList();
    // The scale never zooms in past 5 ms of HRV or 3 bpm of resting heart
    // rate, so a difference of a fraction does not fill the bar like a big one.
    final top = shown.fold<double>(
        _outcome == 0 ? 5 : 3, (a, r) => math.max(a, r.delta.abs()));
    String name(String k) => switch (k) {
          '<6' => 'Under 6 h',
          '6-7' => '6-7 h',
          '7-8' => '7-8 h',
          '8+' => '8+ h',
          _ => sessionName(k, l),
        };
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RecapTitle('What moves your numbers'),
        Row(children: [
          RangeSegments(const ['HRV', 'RHR'], _outcome,
              (i) => setState(() => _outcome = i),
              width: S.x16 * 2, height: S.x10),
        ]),
        const SizedBox(height: S.x3),
        Text(
            _outcome == 0
                ? 'Avg. change in next-morning HRV (ms)'
                : 'Avg. change in next-morning RHR (bpm)',
            style: F.dText.copyWith(color: DC.ink2)),
        const SizedBox(height: S.x4),
        RangeSegments(const ['Sessions', 'Sleep', 'Recovery'], _tab,
            (i) => setState(() => _tab = i),
            width: null,
            labelStyle: F.dText.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: S.x5),
        Text(
            switch (_tab) {
              0 => 'AFTER EACH SESSION TYPE',
              1 => "AFTER EACH NIGHT'S SLEEP LENGTH",
              _ => 'AFTER RECOVERY ACTIVITIES',
            },
            style: F.dLabel.copyWith(color: DC.ink2, letterSpacing: 1.6)),
        const SizedBox(height: S.x3),
        if (shown.isEmpty)
          _waiting(_outcome == 0
              ? 'Needs a few weeks of HRV with sessions logged around it.'
              : 'Needs a few weeks of resting heart rate with sessions logged '
                  'around it.')
        else
          for (final r in shown) _row(name(r.key), r, top),
        const SizedBox(height: S.x3),
        const Divider(height: S.hair, thickness: S.hair, color: DC.line),
        Pressable(
          onTap: () => go(c, const TrendViewScreen(initial: kCompareTile)),
          semanticLabel: 'See how things move together',
          child: SizedBox(
            height: S.x12 + S.x1,
            child: Row(children: [
              Expanded(
                child: Text('SEE HOW THINGS MOVE TOGETHER',
                    style: F.dLabel.copyWith(color: DC.ink, letterSpacing: 1.8)),
              ),
              const Icon(LucideIcons.chevronRight, size: I.md, color: DC.ink2),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _row(String label, MoveRow r, double top) {
    final reliable = r.days >= kMoveMinDays;
    // HRV up is good; resting HR down is.
    final good = _outcome == 0 ? r.delta >= 0 : r.delta <= 0;
    final tone = (good ? C.optimal : C.strainDown)
        .withValues(alpha: reliable ? 1 : .55);
    final ink = reliable ? DC.ink : DC.ink3;
    final shownDelta = r.delta.abs() < .05 ? 0.0 : r.delta;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x2),
      child: Row(children: [
        Expanded(
          flex: 5,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                maxLines: 2,
                style: F.dBody.copyWith(color: ink)),
            if (!reliable)
              Text('not reliable yet', style: F.dTiny.copyWith(color: DC.ink3)),
          ]),
        ),
        Expanded(
          flex: 4,
          child: SizedBox(
            height: S.x4,
            child: CustomPaint(
              size: Size.infinite,
              painter: _ZeroBarPaint(shownDelta / top, tone),
            ),
          ),
        ),
        SizedBox(
          width: S.x16 + S.x2,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
                '${shownDelta > 0 ? '+' : (shownDelta < 0 ? '−' : '')}'
                '${shownDelta.abs().toStringAsFixed(1)}',
                style: F.nSmall.copyWith(color: ink)),
            Text('${r.days} days', style: F.dTiny.copyWith(color: DC.ink3)),
          ]),
        ),
      ]),
    );
  }
}

/// A bar out from the middle: right for a rise, left for a fall.
class _ZeroBarPaint extends CustomPainter {
  final double frac;
  final Color color;
  _ZeroBarPaint(this.frac, this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final mid = s.width / 2;
    canvas.drawLine(Offset(mid, 0), Offset(mid, s.height),
        Paint()
          ..color = DC.line
          ..strokeWidth = S.hair);
    // What prints as 0.0 is no move: no bar, and no verdict colour.
    if (frac == 0) return;
    final w = math.max(S.half, (s.width / 2) * frac.abs().clamp(0.0, 1.0));
    final r = frac >= 0
        ? Rect.fromLTWH(mid, 0, w, s.height)
        : Rect.fromLTWH(mid - w, 0, w, s.height);
    canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(S.half)),
        Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ZeroBarPaint o) => o.frac != frac || o.color != color;
}

// ══════════════════ WEEKLY HOURS BY SESSION ══════════════════

class _WeeklyHoursCard extends StatelessWidget {
  final PatternsData d;
  const _WeeklyHoursCard(this.d);

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final weeks = weeklyHours(
        [for (final s in d.sessions) if (!isRecoveryType(s.type)) s],
        today: d.today);
    final types = topTypes(weeks);
    final hasOther = weeks.any((w) => w.$2.keys.any((k) => !types.contains(k)));
    final keys = [...types, if (hasOther) 'other'];
    final stacks = [
      for (final (_, m) in weeks)
        [
          for (final t in types) m[t] ?? 0.0,
          if (hasOther)
            m.entries
                .where((e) => !types.contains(e.key))
                .fold<double>(0, (a, e) => a + e.value),
        ],
    ];
    final top = stacks.map((s) => s.fold<double>(0, (a, b) => a + b)).fold<double>(0, math.max);
    void open() => go(c, const ActivityHistoryScreen());
    return RecapCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Pressable(
          onTap: open,
          semanticLabel: 'Weekly hours by session, see all sessions',
          child: RecapTitle('Weekly hours by session',
              sub: 'Last ${weeks.length} weeks, weeks start Monday.',
              trailing: const Icon(LucideIcons.chevronRight,
                  size: I.lg, color: DC.ink2)),
        ),
        if (top <= 0)
          _waiting('Your saved sessions show here, stacked by type, once you '
              'log some.')
        else ...[
          Wrap(spacing: S.x4, runSpacing: S.x2, children: [
            for (final (i, k) in keys.indexed)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: S.x3,
                    height: S.x3,
                    decoration: BoxDecoration(
                        color: k == 'other' ? DC.ink3 : sessionTone(i),
                        borderRadius: R.rSm)),
                const SizedBox(width: S.x1 + S.half),
                Flexible(
                  child: Text(sessionName(k, l),
                      style: F.dBody.copyWith(color: DC.ink2)),
                ),
              ]),
          ]),
          const SizedBox(height: S.x4),
          _HoursChart(
            stacks: stacks,
            tones: [
              for (final (i, k) in keys.indexed)
                k == 'other' ? DC.ink3 : sessionTone(i)
            ],
            names: [for (final k in keys) sessionName(k, l)],
            weeks: [for (final (from, _) in weeks) dayMonth(from, l)],
          ),
        ],
        const SizedBox(height: S.x4),
        const Divider(height: S.hair, thickness: S.hair, color: DC.line),
        Pressable(
          onTap: open,
          semanticLabel: 'See all sessions',
          child: SizedBox(
            height: S.x12 + S.x1,
            child: Row(children: [
              Expanded(
                child: Text('SEE ALL SESSIONS',
                    style: F.dLabel.copyWith(color: DC.ink, letterSpacing: 1.8)),
              ),
              const Icon(LucideIcons.chevronRight, size: I.md, color: DC.ink2),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Twelve weeks of stacked columns, hours up the side and every third week's
/// Monday along the foot. The line above reads the week under the finger, and
/// the latest week at rest.
class _HoursChart extends StatefulWidget {
  final List<List<double>> stacks;
  final List<Color> tones;
  final List<String> names, weeks;
  const _HoursChart({
    required this.stacks,
    required this.tones,
    required this.names,
    required this.weeks,
  });

  @override
  State<_HoursChart> createState() => _HoursChartState();
}

class _HoursChartState extends State<_HoursChart> {
  int? _at;

  double _sum(int i) => widget.stacks[i].fold<double>(0, (a, b) => a + b);

  /// "Week of 3 Nov, 4.5 h: Running 2.5 h, Cycling 2.0 h".
  String _words(int i) {
    final parts = [
      for (var k = 0; k < widget.stacks[i].length; k++)
        if (widget.stacks[i][k] > 0)
          '${widget.names[k]} ${widget.stacks[i][k].toStringAsFixed(1)}\u00a0h',
    ];
    return 'Week of ${widget.weeks[i]}, ${_sum(i).toStringAsFixed(1)}\u00a0h'
        '${parts.isEmpty ? '' : ': ${parts.join(', ')}'}';
  }

  @override
  Widget build(BuildContext c) {
    final n = widget.stacks.length;
    final total = [for (var i = 0; i < n; i++) _sum(i)].fold<double>(0, math.max);
    final step =
        total <= 5 ? 1.0 : (total <= 10 ? 5.0 : (total / 2 / 5).ceil() * 5.0);
    final top = math.max(step * 2, (total / step).ceil() * step);
    final at = _at != null && _at! < n ? _at! : n - 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_words(at), style: F.dText.copyWith(color: DC.ink2)),
      const SizedBox(height: S.x2),
      ScrubColumns(
        values: [for (var i = 0; i < n; i++) _sum(i)],
        stacks: widget.stacks,
        segmentColors: widget.tones,
        xLabels: [
          for (var i = 0; i < n; i++)
            (n - 1 - i) % 3 == 0 ? widget.weeks[i] : ''
        ],
        lo: 0,
        hi: top,
        ticks: [for (var v = 0.0; v <= top + 1e-6; v += step) v],
        tickText: (v) => '${v.round()}h',
        color: C.dialStrain,
        height: S.x16 * 3 + S.x10,
        gutter: S.x8,
        label: 'Hours by week',
        describe: _words,
        onScrub: (i) => setState(() => _at = i),
      ),
    ]);
  }
}
