// DAY STRAIN — when the day's effort actually happened.
//
// `getDayStrain` was fully implemented and called by nothing. Everything drawn
// here was already computed and persisted: `series.strain_curve` (one point per
// WAKE MINUTE), the zone minutes, and `max_hr_used` — the ceiling the pipeline
// actually integrated against, printed rather than laundered into the score.
//
// The CURVE leads. The 0–21 is a summary of the curve, not the other way round:
// two days can land on the same number with completely different shapes, and
// the shape is the thing you can act on.
//
// What this screen deliberately does NOT draw:
//   * CTL/ATL/TSB. That is a fortnight of history and it already has a card one
//     tap away on the Workout tab. A day screen repeating it is noise.
//   * the resting heart rate TRIMP was anchored on. `getDayHeart`'s
//     `resting_hr` is now that same nocturnal number (`scalars.rhr` no longer
//     falls back to daytime HR), so it COULD be printed — it just does not earn
//     a line on a day screen whose subject is the curve. Naming the input in a
//     sentence is enough.

import '../../state/duration_format.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/strain_projection.dart';
import '../../compute/whoop_scores.dart' show whoopStrainTarget;
import '../../data/coverage_resolver.dart'
    show coverageFromJson, minuteSources, sourceAtMinute;
import '../../data/day_label.dart';
import '../../data/db.dart' show LocalDb;
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/date_text.dart';
import '../../models/metric.dart' show whyFromNote;
import '../screens/home_screen.dart'
    show monthShortName, repoOf, weekdayShortName;
import '../screens/home/home_my_day.dart' show HomeSpanPainter;
import '../screens/metric_detail.dart' show detailScaffold;
import '../screens/review_topics.dart' show strainReviewTopic;
import '../screens/trend_view.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../screens/training_readiness_card.dart' show TrainingReadinessCard;
import '../screens/training_status_card.dart' show TrainingStatusCard;
import '../screens/workout_detail.dart' show WorkoutDetailScreen;
import '../../state/clock_format.dart';
import '../ui2.dart';
import 'catalogue.dart' show activityByName, kUnknownActivityIcon;

/// Below this the day is not comparable to a full one and the screen says so.
/// Wear coverage is a percentage of the whole day, so a normal night off the
/// wrist already costs ~30 points — this is "most of the waking day", not
/// "nearly all of it".
const _lowCoveragePct = 60;

/// The trace, the score, and everything needed to say what the score is made
/// of. Every field is nullable: a day the band never saw renders its absence.
class DayStrainData {
  /// The local day the curve actually came from. `getDayStrain` falls back to
  /// the last settled bundle while today is still deriving, so this is read off
  /// the curve's own timestamps rather than off the label we asked for.
  final DateTime? day;

  /// One slot per minute of [day], null where nothing was recorded. A compacted
  /// curve under a 00:00–24:00 axis draws a sync gap as though it were measured.
  final List<double?> curve;

  final double? strain;

  /// Five zone minutes, or null when the day banked no split.
  final List<int>? zoneMin;

  /// The HR ceiling the pipeline integrated against — `max_hr_used`, the same
  /// number the maths saw.
  final num? maxHrUsed;

  /// TS-04 — which anchors THIS day's zone bars were binned on: 'karvonen'
  /// (observed ceiling + measured resting HR), 'observed' (measured ceiling
  /// only) or 'tanaka' (the age estimate). The bar's footnote states what the
  /// bar IS, rather than what it usually is.
  final String? zoneSource;
  final num? zoneMaxHr;

  /// The five lower zone edges, in bpm, of the set this day was binned with.
  final List<num>? zoneLowerBpm;

  final int? peakHr, wornMin, coveragePct;

  /// WHY the day has no strain, as the bundle said it — never a sentence
  /// written on this screen. Null means nothing came back with the absence, and
  /// the screen then says exactly that.
  final String? note;

  /// Which device each stretch of the day came from, as (from minute, to
  /// minute, device name): what the scrub readout names. Empty on a day only
  /// the band recorded.
  final List<(int, int, String)> sources;

  /// The device minute [m] came from, or null.
  String? sourceAt(int m) => sourceAtMinute(sources, m);

  const DayStrainData({
    this.day,
    this.curve = const [],
    this.strain,
    this.zoneMin,
    this.maxHrUsed,
    this.zoneSource,
    this.zoneMaxHr,
    this.zoneLowerBpm,
    this.peakHr,
    this.wornMin,
    this.coveragePct,
    this.note,
    this.sources = const [],
  });

  bool get hasCurve => curve.any((v) => v != null);

  static Future<DayStrainData> load(LocalRepository repo, {String? forDay}) async {
    final asked = forDay ?? todayLabel();
    final s = await repo.getDayStrain(asked);
    if (s.isEmpty) return const DayStrainData();

    final pts = <(int, double)>[
      for (final e in (s['curve'] as List? ?? const []))
        if (e is Map && e['t'] is num && e['v'] is num)
          ((e['t'] as num).toInt(), (e['v'] as num).toDouble()),
    ];

    DateTime? day;
    var grid = const <double?>[];
    if (pts.isNotEmpty) {
      final first =
          DateTime.fromMillisecondsSinceEpoch(pts.first.$1 * 1000);
      day = DateTime(first.year, first.month, first.day);
      final dayStart = day.millisecondsSinceEpoch ~/ 1000;
      final out = List<double?>.filled(1440, null);

      final ptMap = <int, double>{};
      for (final p in pts) {
        final i = (p.$1 - dayStart) ~/ 60;
        if (i >= 0 && i < 1440) {
          ptMap[i] = math.max(ptMap[i] ?? 0.0, p.$2);
        }
      }

      final now = DateTime.now();
      final isToday =
          day.year == now.year && day.month == now.month && day.day == now.day;
      final currentMinute =
          isToday ? (now.hour * 60 + now.minute).clamp(0, 1439) : 1439;
      final lastRecordedMinute =
          ptMap.isNotEmpty ? ptMap.keys.reduce(math.max) : 0;
      final endMinute = math.min(
          1439, math.max(lastRecordedMinute, isToday ? currentMinute : 1439));

      double current = 0.0;
      for (var i = 0; i <= endMinute; i++) {
        if (ptMap.containsKey(i)) {
          current = math.max(current, ptMap[i]!);
        }
        out[i] = current;
      }
      grid = out;
    }

    // Wear for THE DAY THE CURVE CAME FROM, not the day we asked for — both
    // reads fall back the same way, so asking for the resolved label is what
    // keeps the coverage figure and the trace describing one day.
    //
    // Read even when there is NO curve, which it did not used to be. Whether
    // the band saw the day is what decides if "wear the band through the day"
    // is an instruction or an insult, and a day with no strain is exactly the
    // day that question gets asked on.
    Map<String, dynamic> wear = const {};
    try {
      wear = await repo.getDayWear(day == null ? asked : dayLabelOf(day));
    } catch (_) {
      wear = const {};
    }

    final z = s['zones'];
    final zoneMin = z is Map &&
            [for (var i = 1; i <= 5; i++) z['z$i']].every((v) => v is num)
        ? [for (var i = 1; i <= 5; i++) (z['z$i'] as num).toInt()]
        : null;

    // Which device each minute came from (Data sources): its owner spans on a
    // day two devices measured, or the whole day a wearable's.
    var sources = const <(int, int, String)>[];
    if (day != null) {
      try {
        final rows = await LocalDb.deviceRows();
        final family = s['device_family'] as String?;
        final wearableDay = family != null && family != 'gen4' && family != 'gen5'
            ? rows.where((r) => r['adapter_id'] == family).firstOrNull
            : null;
        final ids = minuteSources(
          coverageFromJson(s['hr_owner']),
          dayStartSec: day.millisecondsSinceEpoch ~/ 1000,
          dayDeviceId: wearableDay?['id'] as String?,
        );
        String name(String id) => switch (
            rows.where((r) => r['id'] == id).firstOrNull) {
          final r? => (r['label'] as String?) ??
              (id == LocalDb.kPrimaryDeviceId ? 'WHOOP' : 'Device'),
          null => id == LocalDb.kPrimaryDeviceId ? 'WHOOP' : 'Device',
        };
        sources = [for (final (a, b, id) in ids) (a, b, name(id))];
      } catch (_) {
        // No device rows to read (a test's fake repository): no names.
      }
    }

    final hr = s['hr'];
    return DayStrainData(
      sources: sources,
      day: day,
      curve: grid,
      strain: (s['strain'] as num?)?.toDouble(),
      zoneMin: zoneMin,
      maxHrUsed: s['max_hr_used'] as num?,
      zoneSource: s['zone_source'] as String?,
      zoneMaxHr: s['zone_max_hr'] as num?,
      zoneLowerBpm: switch (s['zone_lower_bpm']) {
        final List e when e.length == 5 && e.every((v) => v is num) =>
          e.cast<num>(),
        _ => null,
      },
      peakHr: hr is Map ? (hr['max'] as num?)?.toInt() : null,
      wornMin: (wear['worn_min'] as num?)?.toInt(),
      coveragePct: (wear['coverage_pct'] as num?)?.toInt(),
      // The headline absence's reason, at the top level of the payload — the
      // same string as `absent.strain`.
      note: s['note'] as String?,
    );
  }
}



class DayStrainDetail extends StatefulWidget {
  /// Preloaded, for goldens. Null means read the repo on open.
  final DayStrainData? data;

  /// Injected by tests; production reads the repo.
  final TrendLoader? loader;

  /// The day to open; null is today.
  final String? day;

  const DayStrainDetail({super.key, this.data, this.loader, this.day});

  @override
  State<DayStrainDetail> createState() => _DayStrainDetailState();
}

/// The metrics this screen compares, the zone minutes behind its stacked
/// cards, and the day's saved sessions. Read once per open.
class _StrainTrends {
  /// Metric id → that metric's value per day.
  final Map<String, Map<String, double>> daily;

  /// Zone minutes per day: zones 1-3 and zones 4-5, one entry per zone.
  final Map<String, List<double>> zones13, zones45;
  final List<Map<String, dynamic>> sessions;
  final String? firstDay;

  /// The curves of the 14 days before today, for today's projection. Empty
  /// on any other day.
  final List<List<double?>> earlier;

  const _StrainTrends({
    this.daily = const {},
    this.zones13 = const {},
    this.zones45 = const {},
    this.sessions = const [],
    this.firstDay,
    this.earlier = const [],
  });

  static const ids = [
    'strain',
    'steps',
    'calories',
    'zones_13',
    'zones_45',
    'recovery',
  ];

  static Future<_StrainTrends> load(
      TrendLoader loader, LocalRepository? repo, String today) async {
    final daily = <String, Map<String, double>>{
      for (final id in ids) id: await loader.daily(trendMetricOf(id)!),
    };
    return _StrainTrends(
      daily: daily,
      zones13: await loader.zoneStack(const [1, 2, 3]),
      zones45: await loader.zoneStack(const [4, 5]),
      sessions: repo == null ? const [] : await _sessionsOn(repo, today),
      firstDay: await loader.firstDay(),
      earlier: repo == null || today != todayLabel()
          ? const []
          : await _curvesBefore(repo, today),
    );
  }

  /// The whole-day curves of the 14 days before [today] that have one. A day
  /// with no bundle falls back to another day's, so each is kept only when
  /// its curve is from the day asked for.
  static Future<List<List<double?>>> _curvesBefore(
      LocalRepository repo, String today) async {
    final asked = [for (var i = 1; i <= 14; i++) shiftDay(today, -i)];
    final got = await Future.wait([
      for (final d in asked)
        DayStrainData.load(repo, forDay: d)
            .catchError((Object _) => const DayStrainData()),
    ]);
    return [
      for (var i = 0; i < asked.length; i++)
        if (got[i].day != null &&
            dayLabelOf(got[i].day!) == asked[i] &&
            got[i].curve.length == 1440)
          got[i].curve,
    ];
  }

  static Future<List<Map<String, dynamic>>> _sessionsOn(
      LocalRepository repo, String day) async {
    final t = DateTime.parse(day);
    final from = DateTime(t.year, t.month, t.day).millisecondsSinceEpoch ~/ 1000;
    final to = DateTime(t.year, t.month, t.day + 1).millisecondsSinceEpoch ~/
        1000 -
        1;
    try {
      final rows = await repo.getSessions(
          from: from, to: to, includeDetected: false);
      return [
        for (final r in rows)
          if (r['start_ts'] is num) r,
      ]..sort((a, b) =>
          (a['start_ts'] as num).compareTo(b['start_ts'] as num));
    } catch (_) {
      return const [];
    }
  }
}

class _DayStrainDetailState extends State<DayStrainDetail> {
  DayStrainData? _d;
  bool _loading = true;
  _StrainTrends _t = const _StrainTrends();
  late final String? _day = widget.day;

  @override
  void initState() {
    super.initState();
    _d = widget.data;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final repo = _repoOrNull();
    if (repo == null && widget.loader == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final want = _day;
    try {
      final d = widget.data ??
          (repo == null
              ? const DayStrainData()
              : await DayStrainData.load(repo, forDay: want));
      final today = dayLabelOf(d.day ?? DateTime.tryParse(want ?? '') ?? DateTime.now());
      final t = await _StrainTrends.load(
          widget.loader ?? TrendLoader(repo), repo, today);
      if (mounted && want == _day) {
        setState(() {
          _d = d;
          _t = t;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The repo, or null in a test that never provided one.
  LocalRepository? _repoOrNull() {
    try {
      return repoOf(context);
    } catch (_) {
      return null;
    }
  }

  // ── the numbers the screen compares ──────────────────────────────────────
  /// The day's value for [id], zero-filled where the metric says so.
  double? _valueOn(String id, String today) {
    final m = trendMetricOf(id)!;
    return trendBars(m, _t.daily[id] ?? const {}, TrendRange.week, today,
            firstDay: _t.firstDay)
        .last
        .v;
  }

  /// The mean of the 30 days before [today]. Today is left out, as on Trend
  /// View: a day still in progress is not part of a baseline.
  double? _avg30(String id, String today) => trendAverage(trendBars(
        trendMetricOf(id)!,
        _t.daily[id] ?? const {},
        TrendRange.month,
        shiftDay(today, -1),
        firstDay: _t.firstDay,
      ));

  // ── the day ──────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = _d ?? const DayStrainData();
    final shown = d.day ?? DateTime.now();
    final today = dayLabelOf(shown);
    // The bar dates the screen; there is no pager above the ring.
    final title =
        localizedDate(shown, l?.localeName ?? 'en', pattern: 'EEE, MMM d');

    return detailScaffold(
      c,
      title,
      [
        if (_loading && _d == null) ...[
          const SizedBox(height: S.x8),
          const Center(child: CircularProgressIndicator()),
        ] else ...[
          _ring(p, d),
          const SizedBox(height: S.x4),
          _statsPanel(p, today),
          const SizedBox(height: S.x4),
          _comparisonLegend(p, shown, l),
          const SizedBox(height: S.x6),
          ..._absence(p, l, d),
          _band(d.strain),
          // Readiness is a morning's question: only today has it.
          if (today == todayLabel()) ...[
            const SizedBox(height: S.x8),
            TrainingReadinessCard(key: ValueKey(today), day: today),
            TrainingStatusCard(key: ValueKey('status $today'), day: today),
          ],
          const SizedBox(height: S.x8),
          _todaysActivities(p, l),
          const SizedBox(height: S.x8 - S.x1 + S.hair),
          _weeklyTrends(p, l, today),
          // The curve card follows the week's cards at their own spacing.
          const SizedBox(height: S.x3),
          ..._throughTheDay(p, l, d),
        ],
      ],
      review: () => strainReviewTopic(d),
    );
  }

  // ── the ring: the day's strain against the 0–21 scale ───────────────────
  /// The strain target that morning's recovery set, or null without one.
  ({double lo, double hi, double optimal})? _target(String day) =>
      whoopStrainTarget(_t.daily['recovery']?[day]);

  Widget _ring(P p, DayStrainData d) {
    final s = d.strain;
    final t = _target(dayLabelOf(d.day ?? DateTime.now()));
    return LayoutBuilder(builder: (c, box) {
      final side = math.min(box.maxWidth * .84, S.x16 * 5.4);
      final stroke = side * .067;
      return Center(
        child: SizedBox(
          width: side,
          height: side,
          child: Stack(alignment: Alignment.center, children: [
            // The target's range is a lighter stretch of the track, its
            // optimal a white tick across it, both under the day's arc.
            CustomPaint(
              size: Size.square(side),
              painter: Ring(
                s == null ? 0 : s / 21,
                C.dialStrain,
                C.homeRingTrack,
                stroke: stroke,
                solid: true,
                softEnds: true,
                band: t == null ? null : (t.lo / 21, t.hi / 21),
                bandColor: Color.alphaBlend(
                    p.ink.withValues(alpha: .24), C.homeRingTrack),
                tick: t == null ? null : t.optimal / 21,
                tickColor: p.ink,
                tickWidth: .26,
              ),
            ),
            // The whole block scales to fit the circle, so a large text size
            // shrinks it rather than spilling out of the ring.
            Padding(
              padding: const EdgeInsets.all(S.x8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Wordmark(color: p.ink3),
                  const SizedBox(height: S.x1),
                  Text(s == null ? '--' : s.toStringAsFixed(1),
                      style: F.n80.copyWith(
                          color: p.ink, fontWeight: FontWeight.w700)),
                  const SizedBox(height: S.x1),
                  Text('STRAIN',
                      style: F.caps.copyWith(color: p.ink, letterSpacing: 2.2)),
                ]),
              ),
            ),
          ]),
        ),
      );
    });
  }

  // ── the four comparisons, each against its own 30-day average ───────────
  Widget _statsPanel(P p, String today) {
    Widget row(String id, StatMark mark, String label) {
      final m = trendMetricOf(id)!;
      final v = _valueOn(id, today);
      final avg = _avg30(id, today);
      final dir = v == null || avg == null
          ? null
          : v > avg
              ? 1
              : v < avg
                  ? -1
                  : null;
      return _StatRow(
          mark: mark,
          label: m.title.toUpperCase(),
          value: trendFormat(m, v),
          average: avg == null ? null : trendFormat(m, avg),
          direction: dir);
    }

    final rows = [
      row('zones_13', StatMark.zonesLow, 'Heart rate zones 1-3'),
      row('zones_45', StatMark.zonesHigh, 'Heart rate zones 4-5'),
      row('steps', StatMark.steps, 'Steps (beta)'),
    ];
    return Column(children: [
      // The caret points up at the ring it belongs to.
      CustomPaint(
        size: const Size(S.x5, S.x2),
        painter: _CaretPainter(
            color: Color.alphaBlend(p.ink.withValues(alpha: .05), p.bg),
            edge: p.ink.withValues(alpha: .09)),
      ),
      Container(
        decoration: panelDecoration(context, tone: PanelTone.rich),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1)
              Divider(
                  height: 1,
                  thickness: 1,
                  color: p.ink.withValues(alpha: .08),
                  indent: S.x5,
                  endIndent: S.x5),
          ],
        ]),
      ),
    ]);
  }

  /// The key to the triangles: green is above your usual, orange below it.
  Widget _comparisonLegend(P p, DateTime shown, AppLocalizations? l) {
    return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
        decoration: BoxDecoration(
          color: Color.alphaBlend(C.char.withValues(alpha: .55), p.bg),
          borderRadius: R.rMd,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const DeltaTriangle(up: true, color: C.optimal, size: S.x3),
          const SizedBox(width: S.x2),
          const DeltaTriangle(up: false, color: C.strainDown, size: S.x3),
          const SizedBox(width: S.x3),
          Flexible(
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: '${weekdayShortName(shown.weekday, l)}, '
                      '${monthShortName(shown.month, l)} ${shown.day}',
                  style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
              TextSpan(
                  text: ' vs. last 30 days',
                  style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w500)),
            ])),
          ),
        ]),
      );
  }

  /// What the strain figure means, in words. The bands are the ones Trend View
  /// counts days into.
  Widget _band(double? s) {
    final p = P.of(context);
    final text = s == null
        ? 'No strain was recorded for this day.'
        : s >= 18
            ? 'Strain of 18 or more is considered all out. Your cardiovascular system has been pushed to its limit.'
            : s >= 14
                ? 'Strain between 14 and 17.9 is considered strenuous. Your cardiovascular system has been working hard.'
                : s >= 10
                    ? 'Strain between 10 and 13.9 is considered moderate. Your cardiovascular system has been working at a steady pace.'
                    : 'Strain below 10 is considered light. Your cardiovascular system has had an easy day.';
    return Padding(
      padding: const EdgeInsets.only(top: S.x6),
      child: Text(text,
          style: F.body.copyWith(
              color: p.ink, fontWeight: FontWeight.w500, height: 1.4)),
    );
  }

  /// Why there is no number, or what limits it. Shown only when it applies.
  List<Widget> _absence(P p, AppLocalizations? l, DayStrainData d) {
    final out = <Widget>[];
    if (!d.hasCurve) {
      // THE BUNDLE'S REASON, or none. A cause the screen did not receive is a
      // guess, so it is only printed when it came with the absence.
      final why = whyFromNote(d.note, unit: 'days');
      // "Wear the band" is only an instruction on a day the band did not see.
      final saw = (d.wornMin ?? 0) > 0 || (d.coveragePct ?? 0) > 0;
      // A strain with no minute trace behind it is a real day; the card may
      // say the trace is missing, and nothing about the score.
      final s = d.strain;
      out.add(StatusCard(
        s == null
            ? (l?.dayStrainNoTraceTitle ?? 'No strain trace for this day')
            : (l?.dayStrainNoMinuteTraceTitle ??
                'No minute-by-minute trace for this day'),
        s == null
            ? why ??
                (l?.dayStrainNoReasonBody ??
                    'Nothing recorded says why this day produced no strain.')
            : (l?.dayStrainScoredNoTraceBody(s.toStringAsFixed(1)) ??
                'The day strain is ${s.toStringAsFixed(1)}. The waking minutes '
                    'it was built from are not stored for this day.'),
        fix: (s == null && !saw)
            ? (l?.dayStrainWearBandFix ?? 'Wear the band through the day')
            : '',
        icon: LucideIcons.trendingUp,
      ));
    }
    if (d.coveragePct != null && d.coveragePct! < _lowCoveragePct) {
      out.add(Padding(
        padding: const EdgeInsets.only(top: S.x4),
        child: StatusCard(
          l?.dayStrainLowCoverageTitle(d.coveragePct!) ??
              'The band saw ${d.coveragePct}% of this day',
          l?.dayStrainLowCoverageBody ??
              'Strain is a total over the minutes that were recorded, so a '
                  'partly-worn day reads lower than a full one and the two are '
                  'not comparable.',
          icon: DeviceGlyph.band,
        ),
      ));
    }
    return out;
  }

  // ── today's activities: each saved session, its strain and its times ────
  Widget _todaysActivities(P p, AppLocalizations? l) {
    final sessions = _t.sessions;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: S.x1),
        child: Text("Today's Activities", style: F.homeHead.copyWith(color: p.ink)),
      ),
      const SizedBox(height: S.x6),
      if (sessions.isEmpty)
        Text('No activities were recorded for this day.',
            style: F.cap.copyWith(color: p.ink3))
      else
        for (final s in sessions) ActivityCard(session: s),
    ]);
  }

  // ── weekly trends: the seven days ending on the day shown ───────────────
  Widget _weeklyTrends(P p, AppLocalizations? l, String today) {
    List<TrendBar> bars(String id) => trendBars(
        trendMetricOf(id)!, _t.daily[id] ?? const {}, TrendRange.week, today,
        firstDay: _t.firstDay);

    // Zone stacks: a day's bar is the sum of its zones, drawn in order.
    List<List<double>?> stacks(Map<String, List<double>> z, List<TrendBar> b) =>
        [for (final x in b) z[x.to]];
    List<double?> sums(List<List<double>?> s) => [
          for (final x in s) x?.fold<double>(0, (a, v) => a + v),
        ];

    final strain = bars('strain');
    final z13 = bars('zones_13');
    final z45 = bars('zones_45');
    final steps = bars('steps');
    final cals = bars('calories');
    final s13 = stacks(_t.zones13, z13);
    final s45 = stacks(_t.zones45, z45);
    final sum13 = sums(s13);
    final sum45 = sums(s45);

    String hmm(double? v) => trendFormat(trendMetricOf('zones_13')!, v);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: S.x1),
        child: Text('Weekly Trends', style: F.homeHead.copyWith(color: p.ink)),
      ),
      const SizedBox(height: S.x6),
      _WeekCard(
        title: 'Strain',
        metricId: 'strain',
        bars: strain,
        format: (v) => trendFormat(trendMetricOf('strain')!, v),
        color: C.dialStrain,
      ),
      const SizedBox(height: S.x3),
      _WeekCard(
        title: 'Heart rate zones 1-3',
        metricId: 'zones_13',
        bars: [
          for (var i = 0; i < z13.length; i++)
            (from: z13[i].from, to: z13[i].to, v: sum13[i]),
        ],
        stacks: s13,
        segments: _zoneColours.sublist(0, 3),
        segmentNames: const ['Zone 1', 'Zone 2', 'Zone 3'],
        format: hmm,
        color: C.dialStrain,
      ),
      const SizedBox(height: S.x3),
      _WeekCard(
        title: 'Heart rate zones 4-5',
        metricId: 'zones_45',
        bars: [
          for (var i = 0; i < z45.length; i++)
            (from: z45[i].from, to: z45[i].to, v: sum45[i]),
        ],
        stacks: s45,
        segments: _zoneColours.sublist(3, 5),
        segmentNames: const ['Zone 4', 'Zone 5'],
        format: hmm,
        color: C.dialStrain,
      ),
      const SizedBox(height: S.x3),
      _WeekCard(
        title: 'Steps (beta)',
        metricId: 'steps',
        bars: steps,
        format: (v) => trendFormat(trendMetricOf('steps')!, v),
        color: C.dialStrain,
      ),
      const SizedBox(height: S.x3),
      _WeekCard(
        title: 'Calories',
        metricId: 'calories',
        bars: cals,
        format: (v) => trendFormat(trendMetricOf('calories')!, v),
        color: C.dialStrain,
      ),
    ]);
  }

  // ── the curve, scrubbed, and only then the number ───────────────────────
  List<Widget> _throughTheDay(P p, AppLocalizations? l, DayStrainData d) {
    if (!d.hasCurve) return const [];
    final drawn = d.curve.where((v) => v != null).length;
    return [
      _CurveCard(
        curve: d.curve,
        strain: d.strain,
        day: d.day,
        sessions: _t.sessions,
        sourceAt: d.sources.isEmpty ? null : d.sourceAt,
        projection: _projection(d),
        title: l?.dayStrainChartTitle ?? 'Strain through the day',
        footnote: [
          l?.dayStrainChartFootnote(drawn) ??
              'Effort above your usual waking pace. Once earned it stays for the day. From $drawn recorded waking minutes.',
          // The assumed ceiling is printed, never hidden in the score.
          if (d.maxHrUsed != null)
            'Max heart rate assumed ${d.maxHrUsed!.round()} bpm, '
                'from your age, not measured.',
        ].join(' '),
      ),
      if (d.peakHr != null || d.wornMin != null) ...[
        const SizedBox(height: S.x4),
        // Two equal halves of the page: each block centred on a third.
        _CentredPair([
          if (d.peakHr != null)
            (l?.dayStrainPeakHr ?? 'Peak HR', '${d.peakHr} bpm'),
          if (d.wornMin != null)
            (l?.dayStrainWorn ?? 'Worn', durationText(d.wornMin!)),
        ]),
      ],
    ];
  }

  /// Today's curve from now to midnight, off the days before; null on any
  /// other day, or without three earlier days to go on.
  ({int from, List<double> values, int days})? _projection(DayStrainData d) {
    final day = d.day;
    if (day == null || dayLabelOf(day) != todayLabel()) return null;
    final now = DateTime.now();
    final minute = now.hour * 60 + now.minute;
    final v = projectStrain(d.curve, minute, _t.earlier);
    return v == null
        ? null
        : (from: minute, values: v, days: _t.earlier.length);
  }
}

/// Label-and-value blocks centred on 1/3 and 2/3 of the page's width (a lone
/// block on the middle), each block's label and value centred on each other.
class _CentredPair extends StatelessWidget {
  final List<(String, String)> items;
  const _CentredPair(this.items);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final page = MediaQuery.sizeOf(c).width;
    return LayoutBuilder(builder: (c, box) {
      // The page's thirds, measured inside this box; a box wider than the
      // reported page (tests, split screen) falls back to its own thirds.
      final w = box.maxWidth;
      final pad = ((page - w) / 2).clamp(0.0, w / 6);
      final cw = w / 3 - S.x2;
      Widget block((String, String) e) => SizedBox(
            width: cw,
            child: Column(children: [
              Text(e.$1.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: F.over.copyWith(
                      color: p.ink3,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4)),
              const SizedBox(height: S.x1),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(e.$2,
                    maxLines: 1, style: F.n24.copyWith(color: p.ink)),
              ),
            ]),
          );
      if (items.length < 2) {
        return Center(child: block(items.first));
      }
      final full = w + 2 * pad;
      final c1 = full / 3 - pad, c2 = full * 2 / 3 - pad;
      return Row(children: [
        SizedBox(width: math.max(0.0, c1 - cw / 2)),
        block(items[0]),
        SizedBox(width: math.max(0.0, c2 - c1 - cw)),
        block(items[1]),
      ]);
    });
  }
}

/// The five zone colours, in zone order (zone 1 is the grey at the bottom).
const _zoneColours = <Color>[
  C.refZone1,
  C.refZone2,
  C.refZone3,
  C.refZone4,
  C.refZone5,
];

/// One row of the stats panel: its icon and label, the value, the 30-day
/// average under it, and the triangle that says which side of it the value is.
class _StatRow extends StatelessWidget {
  final StatMark mark;
  final String label;
  final String value;

  /// The 30-day average the triangle compares against, written as the value is.
  final String? average;

  /// 1 above the average, -1 below it, null when there is nothing to compare.
  final int? direction;

  const _StatRow({
    required this.mark,
    required this.label,
    required this.value,
    required this.average,
    required this.direction,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x5, vertical: S.x4),
      child: Row(children: [
        StatIcon(mark, color: p.ink2, size: I.lg + S.x1),
        const SizedBox(width: S.x4),
        Expanded(
          child: Text(label,
              style: F.caps.copyWith(
                  color: p.ink, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: S.x2),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(value, style: F.n17.copyWith(color: p.ink)),
          if (average != null)
            Padding(
              padding: const EdgeInsets.only(top: S.half),
              child: Text(average!,
                  style: F.num(F.cap).copyWith(color: p.ink3, fontWeight: FontWeight.w600)),
            ),
        ]),
        SizedBox(
          width: S.x6,
          child: direction == null
              ? null
              : Align(
                  alignment: Alignment.centerRight,
                  child: DeltaTriangle(
                      up: direction! > 0,
                      color: direction! > 0 ? C.optimal : C.strainDown,
                      size: S.x3),
                ),
        ),
      ]),
    );
  }
}

/// A session as a card: its strain in a blue block, its name, and its start
/// and end.
class ActivityCard extends StatelessWidget {
  final Map<String, dynamic> session;

  /// Also say how long it lasted, under the name (Activity history).
  final bool showDuration;
  const ActivityCard(
      {super.key, required this.session, this.showDuration = false});

  /// Minutes the session held: its own figure when positive, else its span;
  /// null when neither is known.
  String _length(int start, int? end) {
    final own = (session['duration_min'] as num?)?.toDouble();
    if (own != null && own > 0) return durationText(own);
    if (end != null && end > start) return durationText((end - start) / 60);
    return '--';
  }

  String _clock(int ts) =>
      formatClockOf(DateTime.fromMillisecondsSinceEpoch(ts * 1000));

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final type = (session['type'] ?? session['sport'] ?? 'Workout').toString();
    final act = activityByName(type);
    final strain = (session['strain'] as num?)?.toDouble();
    final start = (session['start_ts'] as num).toInt();
    final end = (session['end_ts'] as num?)?.toInt();
    return Pressable(
      onTap: () => Navigator.of(c).push(themedRoute(
          (_) => WorkoutDetailScreen(session: session),
          name: 'WorkoutDetailScreen')),
      semanticLabel: '${act?.name ?? type}, open the activity',
      // The same row as Home's Activities card, measured off the reference.
      child: Container(
        margin: const EdgeInsets.only(bottom: S.x4),
        padding: const EdgeInsets.all(S.x2),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rXl),
        child: Row(children: [
          Container(
            width: 100.0,
            height: S.x10,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: C.dialStrain,
                borderRadius: BorderRadius.circular(R.md + S.half)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(act?.icon ?? kUnknownActivityIcon,
                  size: I.lg, color: C.white),
              const SizedBox(width: S.x2),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(strain == null ? '--' : strain.toStringAsFixed(1),
                      style: F.n17
                          .copyWith(color: C.white, fontWeight: FontWeight.w700)),
                ),
              ),
            ]),
          ),
          const SizedBox(width: S.x4),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text((act?.name ?? type).toUpperCase(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: F.caps.copyWith(color: p.ink, letterSpacing: .6)),
                  if (showDuration)
                    Text(_length(start, end),
                        style: F.num(F.cap).copyWith(color: p.ink2)),
                ]),
          ),
          const SizedBox(width: S.x2),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_clock(start), style: F.homeStamp.copyWith(color: p.ink3)),
            Text(end == null ? '--' : _clock(end),
                style: F.homeStamp.copyWith(color: p.ink3)),
          ]),
          const SizedBox(width: S.x1 + S.hair),
          SizedBox(
            width: S.x2,
            height: S.x5 + S.half,
            child: CustomPaint(painter: HomeSpanPainter(C.dialStrain)),
          ),
        ]),
      ),
    );
  }
}

/// A weekly card: the title, the day under the finger in big, and a column
/// chart of the week. Each card scrubs on its own.
class _WeekCard extends StatefulWidget {
  final String title;
  final String metricId;
  final List<TrendBar> bars;
  final List<List<double>?>? stacks;
  final List<Color>? segments;
  final List<String>? segmentNames;
  final String Function(double?) format;
  final Color color;

  const _WeekCard({
    required this.title,
    required this.metricId,
    required this.bars,
    required this.format,
    required this.color,
    this.stacks,
    this.segments,
    this.segmentNames,
  });

  @override
  State<_WeekCard> createState() => _WeekCardState();
}

class _WeekCardState extends State<_WeekCard> {
  int? _at;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final bars = widget.bars;
    if (bars.isEmpty) return const SizedBox.shrink();
    final last = bars.length - 1;
    final bar = bars[_at ?? last];
    final values = [for (final b in bars) b.v];
    final top = values.fold<double>(0, (a, v) => math.max(a, v ?? 0));
    final hi = top <= 0 ? 1.0 : top * 1.12;
    final day = _dateOf(bar.to);
    return Container(
      padding: const EdgeInsets.all(S.x4),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(widget.title.toUpperCase(),
                style: F.caps.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          ),
          Pressable(
            onTap: () => Navigator.of(c).push(MaterialPageRoute(
                builder: (_) => TrendViewScreen(initial: widget.metricId))),
            semanticLabel: '${widget.title}: open trend view',
            child: SizedBox(
              width: S.x8,
              height: S.tap,
              child: Align(
                alignment: Alignment.centerRight,
                child: Icon(LucideIcons.chevronRight, size: I.lg, color: p.ink2),
              ),
            ),
          ),
        ]),
        const SizedBox(height: S.x1),
        ScrubReadout(
          caption: '${weekdayShortName(day.weekday, l)}, '
              '${monthShortName(day.month, l)} ${day.day}',
          value: widget.format(bar.v),
          big: false,
        ),
        if (widget.segments != null && widget.segmentNames != null) ...[
          const SizedBox(height: S.x2),
          Wrap(spacing: S.x4, runSpacing: S.x1, children: [
            for (var i = 0; i < widget.segments!.length; i++)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: S.x2 + S.half,
                  height: S.x2 + S.half,
                  decoration: BoxDecoration(
                      color: widget.segments![i], borderRadius: R.rSm),
                ),
                const SizedBox(width: S.x2),
                Text(widget.segmentNames![i].toUpperCase(),
                    style: F.over.copyWith(color: p.ink2, fontWeight: FontWeight.w700)),
              ]),
          ]),
        ],
        const SizedBox(height: S.x3),
        ScrubColumns(
          values: values,
          stacks: widget.stacks,
          segmentColors: widget.segments,
          xLabels: [
            for (final b in bars) weekdayShortName(_dateOf(b.to).weekday, l),
          ],
          valueLabels: [
            for (final b in bars) b.v == null ? '' : widget.format(b.v),
          ],
          lo: 0,
          hi: hi,
          ticks: [for (var k = 0; k <= 3; k++) hi * k / 3],
          tickText: (_) => '',
          color: widget.color,
          labelColor: p.ink,
          // The newest day carries the column at rest; a touch moves it.
          highlight: _at == null ? last : null,
          height: S.x16 * 3,
          gutter: 0,
          onScrub: (i) => setState(() => _at = i),
        ),
      ]),
    );
  }
}

DateTime _dateOf(String day) => DateTime.parse(day);

/// The day's curve through the minutes, scrubbed: the minute under the finger,
/// and its strain, in big.
class _CurveCard extends StatefulWidget {
  final List<double?> curve;
  final double? strain;
  final String title, footnote;

  /// The day the curve's minute 0 is local midnight of, and the sessions
  /// drawn on it: a tinted span each, its icon above.
  final DateTime? day;
  final List<Map<String, dynamic>> sessions;

  /// The device a minute came from, named in the scrub readout; null on a
  /// one-device day.
  final String? Function(int minute)? sourceAt;

  /// Where today usually goes from here: one value per minute from [from] to
  /// midnight, off [days] earlier days. Drawn dotted.
  final ({int from, List<double> values, int days})? projection;

  const _CurveCard({
    required this.curve,
    required this.strain,
    this.day,
    this.sessions = const [],
    this.sourceAt,
    this.projection,
    required this.title,
    required this.footnote,
  });

  @override
  State<_CurveCard> createState() => _CurveCardState();
}

class _CurveCardState extends State<_CurveCard> {
  int? _at;

  String _clock(int minute) => formatClockMinute(minute);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final at = _at;
    final pr = widget.projection;
    // Past now, the finger reads the projection.
    final ahead = at != null && pr != null && at > pr.from;
    final v = at == null || at >= widget.curve.length
        ? null
        : ahead
            ? pr.values[at - pr.from]
            : widget.curve[at];
    final xs = List<String>.generate(widget.curve.length, (m) {
      if (m == 0 || m == 360 || m == 720 || m == 1080) {
        return formatAxisClock(m);
      }
      if (m == widget.curve.length - 1) return formatAxisClock(1440);
      return '';
    });

    return Surface(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ScrubReadout(
          caption: at == null
              ? widget.title
              : ahead
                  ? '${_clock(at)} · projected'
                  : [_clock(at), ?widget.sourceAt?.call(at)].join(' · '),
          value: at == null
              ? (widget.strain == null ? '--' : widget.strain!.toStringAsFixed(1))
              : (v == null ? '--' : v.toStringAsFixed(1)),
          big: false,
        ),
        const SizedBox(height: S.x3),
        ScrubLine(
          values: widget.curve,
          xLabels: xs,
          lo: 0,
          hi: 21,
          ticks: const [0, 7, 14, 21],
          tickText: (t) => t.toInt().toString(),
          color: C.dialStrain,
          markers: false,
          slots: false,
          smooth: true,
          fill: true,
          // The HRV chart's weight: a minute trace at 1.5 read as a hairline.
          stroke: 2.5,
          height: 180,
          paintUnder: _spans,
          paintOver: (cv, plot, xOf, yOf) {
            _projected(cv, plot, xOf, yOf);
            _icons(cv, plot, xOf, yOf);
          },
          onScrub: (i) => setState(() => _at = i),
        ),
        if (widget.footnote.isNotEmpty) ...[
          const SizedBox(height: S.x2),
          Text(
              [
                widget.footnote,
                if (pr != null)
                  'The dotted line is where your last ${pr.days} days went '
                      'from this time on.',
              ].join(' '),
              style: F.over.copyWith(color: p.ink3)),
        ],
      ]),
    );
  }
}

/// The day's sessions as (start minute, end minute, colour, icon).
extension on _CurveCardState {
  List<(int, int, Color, IconData)> get _acts {
    final d = widget.day;
    if (d == null) return const [];
    final midnight = DateTime(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 1000;
    final n = widget.curve.length;
    return [
      for (final s in widget.sessions)
        if (s['start_ts'] is num)
          () {
            final type = (s['type'] ?? s['sport'] ?? '').toString();
            final a = activityByName(type);
            final st = ((s['start_ts'] as num).toInt() - midnight) ~/ 60;
            final en = s['end_ts'] is num
                ? ((s['end_ts'] as num).toInt() - midnight) ~/ 60
                : st + 1;
            return (
              st.clamp(0, n - 1),
              en.clamp(0, n - 1),
              a?.color ?? C.dialStrain,
              a?.icon ?? kUnknownActivityIcon,
            );
          }(),
    ];
  }

  void _spans(Canvas canvas, Rect plot, double Function(int) xOf,
      double Function(double) yOf) {
    for (final (a, b, color, _) in _acts) {
      final x0 = xOf(a), x1 = math.max(xOf(b), x0 + 2);
      canvas.drawRect(Rect.fromLTRB(x0, plot.top, x1, plot.bottom),
          Paint()..color = color.withValues(alpha: .16));
    }
  }

  /// The projection, dotted: round dots one stroke wide, two strokes apart
  /// along the line, in the strain blue.
  void _projected(Canvas canvas, Rect plot, double Function(int) xOf,
      double Function(double) yOf) {
    final pr = widget.projection;
    if (pr == null) return;
    final path = Path();
    for (var i = 0; i < pr.values.length; i++) {
      final o = Offset(xOf(pr.from + i), yOf(pr.values[i]));
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    const w = 2.5, gap = w * 2;
    final dot = Paint()..color = C.dialStrain;
    for (final m in path.computeMetrics()) {
      // The first dot sits a gap past now, clear of the line's own end.
      for (var d = gap; d <= m.length; d += gap) {
        final t = m.getTangentForOffset(d);
        if (t != null) canvas.drawCircle(t.position, w / 2, dot);
      }
    }
  }

  /// A small disc with the activity's glyph, over the top of its span.
  void _icons(Canvas canvas, Rect plot, double Function(int) xOf,
      double Function(double) yOf) {
    const r = I.sm / 2 + S.x1;
    for (final (a, b, color, icon) in _acts) {
      final cx = (xOf(a) + xOf(b)) / 2;
      final c = Offset(cx.clamp(plot.left + r, plot.right - r), plot.top + r);
      canvas.drawCircle(c, r, Paint()..color = color);
      final tp = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          // F.over's 11 pt is the glyph size; the family is the icon font's.
          style: F.over.copyWith(
              fontFamily: icon.fontPackage == null
                  ? icon.fontFamily
                  : 'packages/${icon.fontPackage}/${icon.fontFamily}',
              letterSpacing: 0,
              height: 1,
              color: C.white),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }
}

/// The caret above the stats panel: a small triangle in the panel's colour.
class _CaretPainter extends CustomPainter {
  final Color color, edge;
  _CaretPainter({required this.color, required this.edge});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
        Path()
          ..moveTo(0, size.height)
          ..lineTo(size.width / 2, 0)
          ..lineTo(size.width, size.height),
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_CaretPainter old) => old.color != color || old.edge != edge;
}
