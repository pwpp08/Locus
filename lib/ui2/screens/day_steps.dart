// DAY STEPS — when the day's steps were counted, and by what.
//
// The day total on Home is a sum of SPANS: each stretch of the day goes to the
// sensor that was actually recording it, overlaps are counted once, and the
// rest of the day is not counted at all. That resolution has never been
// visible anywhere — the tile can say "Strap + phone" in two words and stops
// there. This is the screen that shows the stretches.
//
// WHY THE SOURCE IS THE POINT, and not a footnote on it. The two counters are
// not two readings of one quantity. Measured against camera-annotated free
// living (docs/internal/OXWALK_VALIDATION.md), a wrist reads a real walk about
// a quarter low and can read rhythmic hand work as walking — its error runs
// both ways and has no ceiling above. The same class of counter carried at the
// trunk barely over-counts at all. So a strap-counted hour and a phone-counted
// hour are different kinds of number, and the one place a user could ever learn
// that is here, beside the spans themselves.
//
// It is ONE line, in the frame's footnote, phrased for whichever sensors
// actually counted this day — not a warning per span, not a percentage beside
// every number, not a modal. No numbers from that study appear on screen: a
// "33% error" printed against today's count would be read as a correction the
// user could apply, and it is not one (the error changes sign with the
// activity, which is exactly why no gain fixes it).
//
// What this screen deliberately does NOT do: no goal, no target, no comparison
// with yesterday, no streak. It answers one question — where did today's steps
// come from — and the trend lives one screen up.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../models/metric.dart' show whyFromNote;
import '../activity/catalogue.dart' show activityByName;
import '../profile/devices.dart' show bandLabelFor;
import '../../state/clock_format.dart';
import '../ui2.dart';
import 'step_calibration_screen.dart';
import 'home_screen.dart' show clockOfTs, prettyDay, repoOf, thousands;
import 'metric_detail.dart'
    show dayNavLabel, dayNavRow, detailLinkRow, detailScaffold, pickDay;

/// One resolved stretch of the day.
class DayStepSpan {
  const DayStepSpan({
    required this.startTs,
    required this.endTs,
    required this.steps,
    required this.fromBand,
    this.activity,
  });

  final int startTs, endTs, steps;

  /// The band's own 100 Hz pedometer (as opposed to the phone's).
  final bool fromBand;

  /// The session type this span sits inside, when it sits inside one. Null is
  /// the ordinary case: a step count is not an activity, and the phone's hourly
  /// windows are not bouts.
  final String? activity;
}

class DayStepsData {
  const DayStepsData({
    this.day,
    this.days = const [],
    this.spans = const [],
    this.total = 0,
    this.strap = 0,
    this.phone = 0,
    this.dayTotal,
    this.daySource,
    this.note,
    this.bandLabel = _defaultBand,
    this.bandMotion,
  });

  /// The derive's estimate from the band's own motion (`steps.band_motion`,
  /// band_motion_steps.dart): `value` when it could make one, else `reason`.
  /// Null on a day derived before it existed.
  final Map<String, dynamic>? bandMotion;

  /// The fallback name for the strap. Nothing is paired, or the link has not
  /// said which generation it is this process — either way, naming a model we
  /// were not told is a guess.
  static const _defaultBand = 'Your band';

  /// The day these spans belong to, and every derived day this install has —
  /// newest first, which is what [DayNav] steers over.
  final String? day;
  final List<String> days;

  final List<DayStepSpan> spans;

  /// The spans' own totals, from the ladder. Not re-summed here.
  final int total, strap, phone;

  /// What the day actually published, and off which sensor. Usually [total] —
  /// but a day whose only counter was the strap's on-chip one, derived before
  /// its hourly spans were stored, publishes a figure with no spans behind it.
  final int? dayTotal;
  final String? daySource;

  /// The bundle's own reason for an absent count. Never a sentence written
  /// here.
  final String? note;

  /// The paired band's name, in the same words the Devices screen uses —
  /// or [_defaultBand] when nothing has told us which band it is.
  final String bandLabel;

  bool get mixed => strap > 0 && phone > 0;

  static Future<DayStepsData> load(
    LocalRepository repo, {
    String bandLabel = _defaultBand,
    String? want,
  }) async {
    final days = await repo.availableDays();
    final day = pickDay(days, want, todayLabel()) ?? todayLabel();
    final d = await repo.getDaySteps(day);
    return DayStepsData(
      day: day,
      days: days,
      spans: [
        for (final s in (d['spans'] as List? ?? const []))
          if (s is Map &&
              s['start_ts'] is num &&
              s['end_ts'] is num &&
              s['steps'] is num)
            DayStepSpan(
              startTs: (s['start_ts'] as num).toInt(),
              endTs: (s['end_ts'] as num).toInt(),
              steps: (s['steps'] as num).toInt(),
              fromBand: s['source'] != 'phone',
              activity: s['activity'] as String?,
            ),
      ],
      total: (d['total'] as num?)?.toInt() ?? 0,
      strap: (d['strap'] as num?)?.toInt() ?? 0,
      phone: (d['phone'] as num?)?.toInt() ?? 0,
      dayTotal: (d['day_total'] as num?)?.toInt(),
      daySource: d['day_source'] as String?,
      note: d['note'] as String?,
      bandLabel: bandLabel,
      bandMotion: switch (d['band_motion']) {
        final Map m => m.cast<String, dynamic>(),
        _ => null,
      },
    );
  }
}

/// 24 hourly buckets, one list per sensor, apportioned across the hours each
/// span covers.
///
/// Walked a minute at a time rather than by arithmetic on hour offsets, so the
/// two days a year that are 23 or 25 hours long put their steps in the hour
/// they happened in.
///
/// Splitting a span's steps across hours by TIME is the resolver's own model,
/// not a new claim: `resolveDaySteps` already apportions by shared time when it
/// settles an overlap. Nothing is invented — a span's steps stay inside the
/// span's own extent.
(List<double?>, List<double?>) hourlySteps(List<DayStepSpan> spans) {
  final band = List<double>.filled(24, 0);
  final phone = List<double>.filled(24, 0);
  for (final s in spans) {
    final dur = s.endTs - s.startTs;
    if (dur <= 0) continue;
    for (var t = s.startTs; t < s.endTs; t += 60) {
      final secs = (s.endTs - t).clamp(0, 60);
      final h = DateTime.fromMillisecondsSinceEpoch(t * 1000).hour;
      final share = s.steps * secs / dur;
      if (s.fromBand) {
        band[h] += share;
      } else {
        phone[h] += share;
      }
    }
  }
  // ONE BAR PER HOUR, in the colour of the sensor that counted most of it.
  // Two overlaid bars would hide the shorter one behind the taller, which is
  // the one thing a source chart may not do. The hour's height is still every
  // step counted in it, and the rows below carry the exact spans.
  final a = List<double?>.filled(24, null);
  final b = List<double?>.filled(24, null);
  for (var h = 0; h < 24; h++) {
    final sum = band[h] + phone[h];
    if (sum < .5) continue; // never measured — a hole, not a zero
    if (band[h] >= phone[h]) {
      a[h] = sum;
    } else {
      b[h] = sum;
    }
  }
  return (a, b);
}

/// Contiguous stretches from the SAME sensor, read as one.
///
/// The phone banks one row per HOUR, so a measured real day arrives as
/// seventeen phone rows that each say the same thing: seventeen lines of "your
/// phone" is the "too much on one screen" failure, not disclosure. Adjacent
/// hours from one sensor ARE one stretch of coverage.
///
/// Three things stop a merge, and each is information the list would otherwise
/// destroy: a GAP (an hour nothing covered), a stretch the OTHER sensor counted
/// starting inside the joined window (a walk the strap saw must never end up
/// buried inside a phone row that spans it), and a different session name. The
/// chart is drawn from the unmerged spans, so this changes what is listed and
/// never what is plotted.
List<DayStepSpan> mergeAdjacent(List<DayStepSpan> spans) {
  final out = <DayStepSpan>[];
  for (final s in spans) {
    final last = out.isEmpty ? null : out.last;
    final crossed = last != null &&
        spans.any((o) =>
            o.fromBand != s.fromBand &&
            o.startTs >= last.startTs &&
            o.startTs < s.endTs);
    if (last != null &&
        last.fromBand == s.fromBand &&
        last.activity == s.activity &&
        s.startTs <= last.endTs &&
        !crossed) {
      out[out.length - 1] = DayStepSpan(
        startTs: last.startTs,
        endTs: s.endTs > last.endTs ? s.endTs : last.endTs,
        steps: last.steps + s.steps,
        fromBand: s.fromBand,
        activity: s.activity,
      );
    } else {
      out.add(s);
    }
  }
  return out;
}

class DayStepsDetail extends StatefulWidget {
  /// Preloaded, for goldens. Null means read the repo on open.
  final DayStepsData? data;

  /// The day to open. Null means today.
  final String? day;

  const DayStepsDetail({super.key, this.data, this.day});

  @override
  State<DayStepsDetail> createState() => _DayStepsDetailState();
}

class _DayStepsDetailState extends State<DayStepsDetail> {
  DayStepsData? _d;
  bool _loading = true;
  String? _day;
  // A quick second tap on the day stepper starts a second load; the first
  // can finish last and must not paint the old day under the new label.
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _day = widget.day;
    if (widget.data != null) {
      _d = widget.data;
      _loading = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    final repo = repoOf(context);
    if (repo == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final d = await DayStepsData.load(repo,
          bandLabel: bandLabel(context), want: _day);
      if (mounted && token == _loadToken) {
        setState(() => (_d = d, _loading = false));
      }
    } catch (_) {
      if (mounted && token == _loadToken) setState(() => _loading = false);
    }
  }

  void _goDay(String day) {
    setState(() {
      _day = day;
      _loading = true;
    });
    _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = _d ?? const DayStepsData();
    // Same rule as Sleep: the stepper names the day, so the nav bar only does
    // when there is no stepper.
    return detailScaffold(c, l?.dayStepsTitle ?? 'Steps',
        sub: d.days.length < 2 ? dayNavLabel(d.day).toUpperCase() : '', [
      ...dayNavRow(_day ?? d.day, d.days, _goDay),
      if (_loading && _d == null) ...[
        const SizedBox(height: S.x8),
        const Center(child: CircularProgressIndicator()),
      ] else if (d.spans.isEmpty)
        _absent(c, d)
      else ...[
        _chart(c, p, d),
        Section(l?.dayStepsThroughDay ?? 'Through the day', _rows(c, p, d)),
      ],
      if (d.bandMotion != null) ...[
        const SizedBox(height: S.x4),
        BandMotionStepsRow(d.bandMotion!, bandLabel: d.bandLabel),
      ],
      const SizedBox(height: S.x4),
      detailLinkRow(
        c,
        LucideIcons.footprints,
        'Step counter calibration',
        'Calibrate the band against a guided 1000-step walk',
        () => Navigator.of(c).push(
            MaterialPageRoute(builder: (_) => const StepCalibrationScreen())),
      ),
    ]);
  }

  // ── nothing to place on a clock ────────────────────────────────────────────
  Widget _absent(BuildContext c, DayStepsData d) {
    final l = AppLocalizations.of(c);
    // A day CAN carry a step count with no spans behind it: a strap-counter
    // day derived before the counter's hourly spans were stored kept only the
    // total. Saying "no steps" over the tile's 6,000 would be false, so the
    // absence this card names is the one that is real — the times.
    final chip = d.daySource == 'strap_counter' && (d.dayTotal ?? 0) > 0;
    // The day this card is about, named. It used to say "today" on a screen
    // that could only ever be today; now it can be any day on disk.
    final when = dayNavLabel(d.day) == 'Today'
        ? (l?.dayStepsToday ?? 'today')
        : (l?.dayStepsOnDay(prettyDay(d.day, l)) ?? 'on ${prettyDay(d.day, l)}');
    return StatusCard(
      chip
          ? (l?.dayStepsNoTimesTitle(when) ?? 'No times behind the count $when')
          : (l?.dayStepsNoStepsTitle(when) ?? 'No steps counted $when'),
      chip
          ? (l?.dayStepsStrapCounterBody(thousands(d.dayTotal), when) ??
                'The ${thousands(d.dayTotal)} steps $when came from the '
                    'strap’s own counter, which didn’t keep times for this day, '
                    'so they can’t go on a clock.')
          : whyFromNote(d.note, unit: 'days') ??
                (l?.dayStepsNothingCounted(when) ??
                    'Nothing that can count steps recorded $when.'),
      icon: chip ? DeviceGlyph.band : LucideIcons.footprints,
    );
  }

  // ── when they were counted ─────────────────────────────────────────────────
  Widget _chart(BuildContext c, P p, DayStepsData d) {
    final l = AppLocalizations.of(c);
    final (band, phone) = hourlySteps(d.spans);
    final totals = [for (var h = 0; h < 24; h++) band[h] ?? phone[h]];
    final axis = AxisSpec.of(totals.whereType<double>(), floor: 0);
    return Surface(
      child: Column(
        children: [
          ChartFrame(
            title: l?.dayStepsChartTitle ?? 'When they were counted',
            unit: l?.dayStepsUnit ?? 'steps',
            height: 150,
            yAxis: axis,
            xLabels: [for (final m in const [0, 720, 1440]) formatAxisClock(m)],
            series: totals,
            // ONE colour, one key — a day with a single sensor has nothing to
            // tell apart, and a legend of one is noise.
            legend: d.mixed
                ? [
                    (d.bandLabel, p.on(C.optimal)),
                    (l?.dayStepsYourPhone ?? 'Your phone', p.on(C.stressLow)),
                  ]
                : const [],
            footnote: _honesty(c, d),
            empty: axis == null ? const NoData() : null,
            child: Stack(
              children: [
                CustomPaint(
                  size: Size.infinite,
                  painter: Bars(
                    band,
                    p.on(C.optimal),
                    axis: axis,
                    t: animate(c, 1),
                  ),
                ),
                CustomPaint(
                  size: Size.infinite,
                  painter: Bars(
                    phone,
                    p.on(C.stressLow),
                    axis: axis,
                    t: animate(c, 1),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: S.x4),
          InlineMetrics(
            d.mixed
                ? [
                    (l?.dayStepsCounted ?? 'Counted', thousands(d.total), C.optimal),
                    (d.bandLabel, thousands(d.strap), C.optimal),
                    (l?.dayStepsYourPhone ?? 'Your phone', thousands(d.phone), C.stressLow),
                  ]
                : [
                    (
                      d.strap > 0
                          ? d.bandLabel
                          : (l?.dayStepsYourPhone ?? 'Your phone'),
                      thousands(d.total),
                      d.strap > 0 ? C.optimal : C.stressLow,
                    ),
                  ],
          ),
        ],
      ),
    );
  }

  /// THE line. One sentence, once, about why these two counts are not the same
  /// kind of number — and only about the sensors that actually counted today.
  ///
  /// It states each counter's own failure and no figure. Both halves are
  /// measured (OXWALK_VALIDATION §1, §5): at the wrist the error runs both ways
  /// — a real walk under-counts, and rhythmic arm work with still feet can
  /// over-count — while a trunk-carried counter's error is one-sided, so the
  /// phone's honest caveat is the steps it never saw rather than the ones it
  /// invented.
  String _honesty(BuildContext c, DayStepsData d) {
    final l = AppLocalizations.of(c);
    return d.mixed
        ? (l?.dayStepsHonestyMixed ??
              'Counted by your wrist and your phone. A wrist can read a walk low and hand work as walking; a phone only counts steps while you carry it.')
        : d.strap > 0
        ? (l?.dayStepsHonestyStrap ??
              'Counted at your wrist, where a real walk tends to read low and '
                  'rhythmic hand work can read as walking.')
        : (l?.dayStepsHonestyPhone ??
              'Counted by your phone, so only the steps you had it on you for '
                  'are here.');
  }

  // ── the stretches themselves ───────────────────────────────────────────────
  Widget _rows(BuildContext c, P p, DayStepsData d) {
    final l = AppLocalizations.of(c);
    return Surface(
      child: Column(
        children: [
          for (final s in mergeAdjacent(d.spans))
            MetricRow(
              // The device is the icon and the colour, and it is said in words
              // on the line below — the same three channels the chart uses.
              s.fromBand ? DeviceGlyph.band : LucideIcons.smartphone,
              s.fromBand ? C.optimal : C.stressLow,
              '${clockOfTs(s.startTs)} – ${clockOfTs(s.endTs)}',
              // No `steps` unit on the row. A clock range is already a long
              // name, and at 3× text the unit pushed the measurement out of
              // the card — the screen is titled Steps and the chart's own unit
              // says so, which is the one place it has to be said.
              thousands(s.steps),
              sub: [
                s.fromBand ? d.bandLabel : (l?.dayStepsYourPhone ?? 'Your phone'),
                // The session's own name, when the stretch sat inside one.
                // Never invented for a stretch that did not: steps in an hour
                // are steps, not a walk we watched.
                ?activityByName(s.activity)?.displayName(c),
              ].join(' · '),
            ),
        ],
      ),
    );
  }
}

/// The paired band's name, in the Devices screen's own words — or null when
/// nothing is paired or the link has not said which generation it is.
///
/// It names the band that is paired NOW. A day's coverage rows do not record
/// which strap wrote them, so on the (rare) day someone swaps bands mid-day
/// this is the current one's name for both. The alternative is to name none of
/// them, which loses the thing the screen exists to say.
String bandLabel(BuildContext c) {
  final fallback =
      AppLocalizations.of(c)?.dayStepsYourBand ?? DayStepsData._defaultBand;
  try {
    final app = c.read<AppState>();
    if (!app.isPaired) return fallback;
    // The registry's own label for the band that is paired. A family with no
    // entry — an import, a pre-stamp row, an adapter this build does not carry
    // — is NOT a WHOOP 4, which is what the ternary here used to publish.
    return bandLabelFor(app.device.generation) ?? fallback;
  } catch (_) {
    return fallback;
  }
}

/// The band's own estimate, as one row under the count: the number when the
/// derive could make one, the reason when it could not, and a tap for how it
/// is made. Never mixed into the count above it.
class BandMotionStepsRow extends StatelessWidget {
  final Map<String, dynamic> estimate;
  final String bandLabel;
  const BandMotionStepsRow(this.estimate, {super.key, required this.bandLabel});

  static String reasonText(String? reason) => switch (reason) {
        'too_little_counted_walking' =>
          'Not enough walking was counted today to learn your pace from',
        'walking_not_separable' =>
          'Your band’s motion did not tell walking apart from sitting today',
        'no_still_minutes' || 'no_band_motion' =>
          'Not enough band motion recorded today',
        _ => 'No estimate for this day',
      };

  @override
  Widget build(BuildContext c) {
    final value = (estimate['value'] as num?)?.toInt();
    final sub = value == null
        ? reasonText(estimate['reason'] as String?)
        : '≈ ${thousands(value)} steps, estimated from wrist motion';
    return detailLinkRow(
      c,
      LucideIcons.watch,
      'From $bandLabel’s motion',
      sub,
      () => explain(c, estimate),
    );
  }

  /// How the estimate is made, with its figure when there is one.
  static void explain(BuildContext c, Map<String, dynamic> estimate) {
    final p = P.of(c);
    final value = (estimate['value'] as num?)?.toInt();
    final walking = (estimate['walking_min'] as num?)?.toInt();
    final cadence = (estimate['cadence_spm'] as num?)?.toInt();
    final learned = (estimate['calibration_min'] as num?)?.toInt();
    AppSheet.show<void>(
      c,
      title: 'Steps from band motion',
      child: Builder(
        builder: (c) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (value != null) ...[
              Text('≈ ${thousands(value)} steps',
                  style: F.t1.copyWith(color: p.ink)),
              const SizedBox(height: S.x2),
              Text(
                '$walking minutes looked like walking, at your $cadence '
                'steps a minute — learned from $learned minutes your phone '
                'counted today.',
                style: F.body.copyWith(color: p.ink2, height: 1.5),
              ),
              const SizedBox(height: S.x3),
            ],
            Text(
              'Your band records motion once a second, which is too slow to '
              'see single steps. So this is an estimate: the minutes your '
              'wrist moved the way it does while you walk, times your own '
              'pace. It counts walks your phone missed, and can count hand '
              'work as walking. It is shown here only and never changes your '
              'step count.',
              style: F.cap.copyWith(color: p.ink3, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}