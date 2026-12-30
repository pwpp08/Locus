// TREND VIEW — My Dashboard's metrics: one row each on Home (the latest value
// against your last-7-days average), and behind each row a week, a month or
// six months of days as bars, with the average drawn across them.
//
// Every number is read, never modelled here:
//   * most metrics are a `metric_series` key, through `getChart`;
//   * heart-rate zones, mean heart rate and time in bed are day-bundle fields
//     (`LocalDb.dayTrendFigures`);
//   * strength time and volume load come off saved sessions and their sets;
//   * sleep consistency is the regularity index's own per-night pairs;
//   * sleep performance, hours vs. needed and the restorative pair are exact
//     arithmetic on two stored series of the same night.
// A metric this app does not produce (VO₂ max) says so instead of drawing.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show BoxParentData, RenderShiftedBox;
import 'package:provider/provider.dart';

import '../../data/day_label.dart';
import '../../data/db.dart';
import '../../data/journal_fields.dart' show weightTrendEwma;
import '../../data/local_repository.dart';
import '../../data/nutrition_goals.dart' show NutritionGoals;
import '../../l10n/app_localizations.dart';
import '../../compute/onehz_pipeline.dart'
    show kSkinTempMaxCenti, kSkinTempMinCenti;
import '../../compute/profile.dart' show Profile, exactAgeOn;
import '../../compute/vo2_norms.dart';
import '../../compute/vo2max_estimate.dart';
import '../../compute/whoop_age.dart' as wa;
import '../../compute/whoop_age.dart' show WhoopAgeResult;
import '../../state/app_state.dart';
import '../../state/prefs.dart';
import '../activity/catalogue.dart' show Track, activityByName;
import 'compare_metrics.dart';
import 'dial_parts.dart' show kDialGround;
import 'home/home_dashboard_edit.dart' show DashItem, DashSize, DashboardGrid;
import '../../state/clock_format.dart';
import '../ui2.dart';
import '../hormonal/cycle_overlay.dart' show CyclePhaseStrip, cycleOverlayOn;
import 'coach_here.dart' show CoachHere, ReviewTopic;
import 'dash_tile.dart';
import 'day_steps.dart' show BandMotionStepsRow;
import 'tile_art.dart';
import 'home_screen.dart'
    show
        monthShortName,
        pad,
        pointsOf,
        repoOf,
        thousands,
        weekdayShortName;
import 'sleep_planner.dart' show hMm;
import 'stress_monitor.dart' show StressPart, StressSource;

enum TrendGroup { strain, recovery, sleep }

enum TrendFmt { decimal1, integer, grouped, percent, hmm }

/// What a metric can show for a single day, below the daily figure.
enum TrendIntraday {
  /// Only a daily figure: the Day view is not offered.
  none,

  /// A value per minute, drawn as a line.
  line,

  /// A value per hour: bars, or a line through the hours for a metric that
  /// is a line ([TrendMetric.line]).
  hourly,
}

/// How a metric is drawn over a week or a month.
enum TrendKind {
  /// A column per day (or a line, when [TrendMetric.line] is set).
  columns,

  /// A floating bar per night from bed to wake, on a clock.
  floating,

  /// Columns stacked from layers (the zones, deep and REM).
  stacked,

  /// Two lines on one scale (sleep need against sleep achieved).
  dual,
}

/// One metric Trend View can chart.
class TrendMetric {
  final String id;
  final String title;
  final TrendGroup group;
  final IconData icon;
  final TrendFmt fmt;

  /// What the number is measured in, written after it. Null when it has none
  /// (a strain, a step count) or already carries it (a percentage).
  final String? unit;

  /// Which way is good: true up, false down, null neither (the arrow is then
  /// drawn in plain ink, a direction without a verdict).
  final bool? higherBetter;

  /// Summed over a week rather than averaged — Home shows the 7-day TOTAL.
  final bool weekly;

  /// A day with nothing logged is a real zero (strength), not a missing day.
  final bool zeroFill;

  /// Values can be negative (a shortfall), so the chart has a zero line.
  final bool signed;

  /// The scale's own ceiling, when it has one (strain 21, percentages 100).
  final double? axisMax;

  /// Drawn as a line through the days rather than a column per day.
  final bool line;

  /// The shape of the chart over a week or a month.
  final TrendKind kind;

  /// What the Day view shows, if anything.
  final TrendIntraday intraday;

  /// The Day view's value is the last point of a running total (strain), not
  /// an average or a sum of the points.
  final bool cumulative;

  /// Non-null: this app does not produce the metric, and this is why.
  final String? absent;

  /// A stacked chart whose layers are shares of a whole: drawn on a 0–100 %
  /// scale while the headline figure keeps the metric's own unit (total-day
  /// stress: hours of high stress over columns of low, medium and high).
  final bool stackPercent;

  /// Logged on some days only (a weight): every reading is a point, and the
  /// line is drawn across the days between.
  final bool sparse;

  const TrendMetric(
    this.id,
    this.title,
    this.group,
    this.icon,
    this.fmt, {
    this.unit,
    this.higherBetter,
    this.weekly = false,
    this.zeroFill = false,
    this.signed = false,
    this.axisMax,
    this.line = false,
    this.kind = TrendKind.columns,
    this.intraday = TrendIntraday.none,
    this.cumulative = false,
    this.absent,
    this.stackPercent = false,
    this.sparse = false,
  });
}

/// Every metric, in the order the picker lists them.
const kTrendCatalogue = <TrendMetric>[
  TrendMetric(
    'strain',
    'Day strain',
    TrendGroup.strain,
    ActIcons.mStrain,
    TrendFmt.decimal1,
    axisMax: 21,
    intraday: TrendIntraday.line,
    cumulative: true,
  ),
  TrendMetric(
    'steps',
    'Steps (beta)',
    TrendGroup.strain,
    ActIcons.mSteps,
    TrendFmt.grouped,
    higherBetter: true,
    intraday: TrendIntraday.hourly,
  ),
  TrendMetric(
    'zones_13',
    'Heart rate zones 1-3',
    TrendGroup.strain,
    ActIcons.mZones13,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: true,
    weekly: true,
    kind: TrendKind.stacked,
  ),
  TrendMetric(
    'zones_45',
    'Heart rate zones 4-5',
    TrendGroup.strain,
    ActIcons.mZones45,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: true,
    weekly: true,
    kind: TrendKind.stacked,
  ),
  TrendMetric(
    'zones_all',
    'Heart rate zones all',
    TrendGroup.strain,
    ActIcons.mZonesAll,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: true,
    weekly: true,
    kind: TrendKind.stacked,
  ),
  // The headline is the time in high stress; the columns split each day
  // into its low, medium and high shares.
  TrendMetric(
    'day_stress',
    'Total day stress',
    TrendGroup.recovery,
    ActIcons.mStress,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: false,
    kind: TrendKind.stacked,
    stackPercent: true,
  ),
  // The same split over the awake minutes outside workouts and over sleep
  // (Stress Monitor's Non activity and Sleep cards).
  TrendMetric(
    'non_activity_stress',
    'Non activity stress',
    TrendGroup.recovery,
    ActIcons.mNonActivityStress,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: false,
    kind: TrendKind.stacked,
    stackPercent: true,
  ),
  TrendMetric(
    'sleep_stress',
    'Sleep stress',
    TrendGroup.recovery,
    ActIcons.mSleepStress,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: false,
    kind: TrendKind.stacked,
    stackPercent: true,
  ),
  TrendMetric(
    'strength_time',
    'Strength activity time',
    TrendGroup.strain,
    ActIcons.mStrengthTime,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: true,
    weekly: true,
    zeroFill: true,
  ),
  TrendMetric(
    'volume_load',
    'Total volume load',
    TrendGroup.strain,
    ActIcons.mVolume,
    TrendFmt.grouped,
    unit: 'kg',
    higherBetter: true,
    weekly: true,
    zeroFill: true,
  ),
  TrendMetric(
    'avg_hr',
    'Average heart rate',
    TrendGroup.strain,
    ActIcons.mAvgHr,
    TrendFmt.integer,
    unit: 'bpm',
    line: true,
    intraday: TrendIntraday.line,
  ),
  TrendMetric(
    'calories',
    'Calories',
    TrendGroup.strain,
    ActIcons.mCalories,
    TrendFmt.grouped,
    unit: 'cal',
    intraday: TrendIntraday.hourly,
  ),
  TrendMetric(
    'vo2max',
    'VO₂ max',
    TrendGroup.strain,
    ActIcons.mVo2max,
    TrendFmt.decimal1,
    unit: 'mL/kg/min',
    higherBetter: true,
    line: true,
  ),
  TrendMetric(
    'pace_of_aging',
    'Pace of Aging',
    TrendGroup.recovery,
    ActIcons.mAging,
    TrendFmt.decimal1,
    unit: 'x',
    higherBetter: false,
    signed: true,
    line: true,
  ),
  TrendMetric(
    'recovery',
    'Recovery',
    TrendGroup.recovery,
    ActIcons.mRecovery,
    TrendFmt.percent,
    higherBetter: true,
    axisMax: 100,
  ),
  TrendMetric(
    'hrv',
    'Heart rate variability',
    TrendGroup.recovery,
    ActIcons.mHrv,
    TrendFmt.integer,
    unit: 'ms',
    higherBetter: true,
    line: true,
    intraday: TrendIntraday.hourly,
  ),
  TrendMetric(
    'resting_hr',
    'Resting heart rate',
    TrendGroup.recovery,
    ActIcons.mRestingHr,
    TrendFmt.integer,
    unit: 'bpm',
    higherBetter: false,
    line: true,
  ),
  TrendMetric(
    'resp_rate',
    'Respiratory rate',
    TrendGroup.recovery,
    ActIcons.mRespRate,
    TrendFmt.decimal1,
    unit: 'rpm',
    line: true,
  ),
  TrendMetric(
    'sleep_perf',
    'Sleep performance',
    TrendGroup.sleep,
    ActIcons.mSleepPerf,
    TrendFmt.percent,
    higherBetter: true,
    axisMax: 100,
  ),
  TrendMetric(
    'time_in_bed',
    'Time in bed',
    TrendGroup.sleep,
    ActIcons.mTimeInBed,
    TrendFmt.hmm,
    unit: 'hr',
    kind: TrendKind.floating,
  ),
  TrendMetric(
    'hvn_hours',
    'Hours vs. needed (hours)',
    TrendGroup.sleep,
    ActIcons.mHoursSlept,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: true,
    signed: true,
    kind: TrendKind.dual,
  ),
  TrendMetric(
    'hvn_pct',
    'Hours vs. needed (%)',
    TrendGroup.sleep,
    ActIcons.mHoursPct,
    TrendFmt.percent,
    higherBetter: true,
  ),
  TrendMetric(
    'consistency',
    'Sleep consistency',
    TrendGroup.sleep,
    ActIcons.mConsistency,
    TrendFmt.percent,
    higherBetter: true,
    axisMax: 100,
    kind: TrendKind.floating,
  ),
  TrendMetric(
    'restorative_pct',
    'Restorative sleep (%)',
    TrendGroup.sleep,
    ActIcons.mRestorativePct,
    TrendFmt.percent,
    higherBetter: true,
    kind: TrendKind.stacked,
  ),
  TrendMetric(
    'restorative_hours',
    'Restorative sleep (hours)',
    TrendGroup.sleep,
    ActIcons.mRestorativeHours,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: true,
    kind: TrendKind.stacked,
  ),
  TrendMetric(
    'efficiency',
    'Sleep efficiency',
    TrendGroup.sleep,
    ActIcons.mEfficiency,
    TrendFmt.percent,
    higherBetter: true,
    axisMax: 100,
  ),
  TrendMetric(
    'sleep_debt',
    'Sleep debt',
    TrendGroup.sleep,
    ActIcons.mSleepDebt,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: false,
    signed: true,
  ),
];

/// Skin temperature's nights, in SD from your own baseline, until there are
/// enough nights in °C ([skinTempNights]). Opened from Health Monitor alone,
/// so it is in no picker, dashboard or comparison.
const kSkinTempTrend = TrendMetric(
  'skin_temp',
  'Skin temp (from baseline)',
  TrendGroup.recovery,
  ActIcons.mSkinTemp,
  TrendFmt.decimal1,
  unit: 'SD',
  higherBetter: false,
  signed: true,
  line: true,
);

/// The same nights in °C away from your usual one, as Health Monitor shows.
const kSkinTempTrendC = TrendMetric(
  'skin_temp',
  'Skin temp (from baseline)',
  TrendGroup.recovery,
  ActIcons.mSkinTemp,
  TrendFmt.decimal1,
  unit: '°C',
  higherBetter: false,
  signed: true,
  line: true,
);

/// °C nights the skin temperature chart waits for before it leaves SD: the
/// same week [trendTypical] asks for before it calls anything typical.
const kSkinTempChartMinNights = 7;

/// What the skin temperature chart draws, and in which unit. °C once there are
/// [kSkinTempChartMinNights] such nights and the newest night is one of them
/// (a device with no °C figure must not lose its recent nights), else the
/// real SD nights ([realSkinTempNights]).
({TrendMetric metric, Map<String, double> daily}) skinTempNights({
  required Map<String, double> sd,
  required Map<String, double> meanCenti,
  required Map<String, double> devC,
}) {
  final real = realSkinTempNights(sd, meanCenti);
  final newest = [...real.keys, ...devC.keys]
      .fold('', (a, b) => a.compareTo(b) > 0 ? a : b);
  return devC.length >= kSkinTempChartMinNights && devC.containsKey(newest)
      ? (metric: kSkinTempTrendC, daily: devC)
      : (metric: kSkinTempTrend, daily: real);
}

/// The [sd] nights whose own mean ([meanCenti], `skin_temp_adc`) is a skin
/// temperature: before algo v126 a WHOOP 4 night stored a count that is not
/// one, and its SD says nothing about the wearer. Stored rows stay.
Map<String, double> realSkinTempNights(
  Map<String, double> sd,
  Map<String, double> meanCenti,
) => {
  for (final e in sd.entries)
    if (meanCenti[e.key] case final c?
        when c >= kSkinTempMinCenti && c <= kSkinTempMaxCenti)
      e.key: e.value,
};

/// Body weight, its smoothed trend (`weightTrendEwma`) in the user's unit.
/// Opened from Edit profile's "Weight over time" alone, like skin temp.
const kWeightTrend = TrendMetric(
  'weight',
  'Weight',
  TrendGroup.recovery,
  ActIcons.mWeight,
  TrendFmt.decimal1,
  unit: 'kg',
  line: true,
  sparse: true,
);
const kWeightTrendLb = TrendMetric(
  'weight',
  'Weight',
  TrendGroup.recovery,
  ActIcons.mWeight,
  TrendFmt.decimal1,
  unit: 'lb',
  line: true,
  sparse: true,
);

TrendMetric? trendMetricOf(String id) {
  for (final m in kTrendCatalogue) {
    if (m.id == id) return m;
  }
  return null;
}

/// My Dashboard's tiles that are not a metric: the week's strain and
/// recovery on one chart, and two metrics' weeks set side by side.
const kStrainRecoveryTile = 'strain_recovery';
const kCompareTile = 'compare_metrics';

/// The day's Stress Monitor line, as a tile of My Dashboard.
const kStressTile = 'stress_monitor';

/// The Trend View metrics that split a day's stress by level: all of it, the
/// awake minutes outside workouts, and sleep.
const kStressTrendIds = ['day_stress', 'non_activity_stress', 'sleep_stress'];

/// Which minutes of the day a stress trend metric reads, or null.
StressPart? stressPartOf(String id) => switch (id) {
      'day_stress' => StressPart.total,
      'non_activity_stress' => StressPart.nonActivity,
      'sleep_stress' => StressPart.sleep,
      _ => null,
    };

/// A recovery column's colour in Trend View: the same bands as the dials
/// (67 and 34), in the recovery ring's own colours.
Color trendRecoveryColor(double v) =>
    v >= 67 ? C.recGreen : (v >= 34 ? C.recYellow : C.recRed);

/// The colour [m]'s Trend View chart is drawn in.
Color trendColorOf(TrendMetric m) => _TrendViewScreenState._colorOf(m);

/// What My Dashboard shows until the user customizes it.
const kDashboardDefault = [
  'hrv',
  'resting_hr',
  'steps',
  'zones_13',
  'zones_45',
  'sleep_perf',
  kStressTile,
  kStrainRecoveryTile,
];

/// The saved tile order, unknown keys dropped. Unset is the default set.
List<String> dashboardTilesOf() {
  final raw = Prefs.getString(Prefs.dashboardTiles, '');
  if (raw.isEmpty) return kDashboardDefault;
  final saved = [
    for (final k in raw.split(','))
      if (k == kStrainRecoveryTile ||
          k == kCompareTile ||
          k == kStressTile ||
          trendMetricOf(k) != null)
        k,
  ];
  // The chart used to sit above the dashboard whatever was chosen: a list saved
  // before it was a tile keeps it, first, until the user decides.
  final withChart = !saved.contains(kStrainRecoveryTile) &&
          !Prefs.getBool(Prefs.dashboardChartChosen, false)
      ? [kStrainRecoveryTile, ...saved]
      : saved;
  // The Stress Monitor tile came later: a list saved before it gets it, just
  // above the Strain & Recovery chart, until the user saves with it off.
  if (withChart.contains(kStressTile) ||
      Prefs.getBool(Prefs.dashboardStressChosen, false)) {
    return withChart;
  }
  final at = withChart.indexOf(kStrainRecoveryTile);
  return [...withChart]..insert(at < 0 ? withChart.length : at, kStressTile);
}

/// The dashboard metrics the user chose to see as a week chart (2×2).
Set<String> dashboardExpandedOf() => _metricSet(Prefs.dashboardExpanded);

/// The dashboard metrics drawn as a half-width tile (1×1).
Set<String> dashboardSmallOf() => _metricSet(Prefs.dashboardSmall);

/// The dashboard metrics drawn as a full-width tile with its week (2×1).
Set<String> dashboardWideOf() => _metricSet(Prefs.dashboardWide);

Set<String> _metricSet(String key) {
  final raw = Prefs.getString(key, '');
  return raw.isEmpty
      ? const {}
      : {
          for (final k in raw.split(','))
            if (trendMetricOf(k) != null) k,
        };
}

/// The metrics Trend View lists: the ones switched on in My Dashboard. Null
/// while the dashboard has never been customized, which lists them all.
Set<String>? dashboardMetricsOf() =>
    Prefs.getString(Prefs.dashboardTiles, '').isEmpty
    ? null
    : {
        ...dashboardTilesOf(),
        // The Stress Monitor tile is the day's line; its days, split by
        // level, are Total day stress.
        if (dashboardTilesOf().contains(kStressTile)) ...kStressTrendIds,
      };

String trendGroupName(TrendGroup g) => switch (g) {
  TrendGroup.strain => 'Strain',
  TrendGroup.recovery => 'Recovery',
  TrendGroup.sleep => 'Sleep',
};

/// A value as the metric writes it. `--` for none.
String trendFormat(TrendMetric m, double? v, {bool sign = false}) {
  if (v == null || !v.isFinite) return '--';
  final s = sign && v > 0 ? '+' : '';
  return switch (m.fmt) {
    TrendFmt.decimal1 => '$s${v.toStringAsFixed(1)}',
    TrendFmt.integer => '$s${v.round()}',
    TrendFmt.grouped => '$s${thousands(v)}',
    TrendFmt.percent => '$s${v.round()}%',
    TrendFmt.hmm => hMm(v.round(), sign: sign),
  };
}

double? _mean(Iterable<double> xs) {
  var n = 0;
  var sum = 0.0;
  for (final x in xs) {
    n++;
    sum += x;
  }
  return n == 0 ? null : sum / n;
}

/// How far back the Pace of Aging trend is read, day by day.
const int kPaceTrendDays = 182;

String _dayOfEpoch(int t) =>
    dayLabelOf(DateTime.fromMillisecondsSinceEpoch(t * 1000));

DateTime _dateOf(String day) => DateTime.parse(day);

/// The days from [first] to [today], at most the latest [cap], oldest first.
/// Counted back from today: counted forward from the first day, a long
/// history stopped [cap] days in and never reached the weeks being looked at.
List<String> latestDays(String first, String today, int cap) {
  final days = <String>[];
  for (var d = today;
      d.compareTo(first) >= 0 && days.length < cap;
      d = shiftDay(d, -1)) {
    days.add(d);
  }
  return days.reversed.toList();
}

/// [day] moved by [n] calendar days — by calendar, so a DST day is one day.
String shiftDay(String day, int n) {
  final d = _dateOf(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day + n));
}

/// Reads each metric's daily values. One loader per screen load: the shared
/// reads (the day figures, sessions, the series behind several metrics) are
/// made once however many metrics ask.
class TrendLoader {
  final LocalRepository? repo;
  TrendLoader(this.repo);

  final _series = <String, Future<Map<String, double>>>{};
  Future<List<Map<String, Object?>>>? _figures;
  Future<List<Map<String, Object?>>>? _strength;
  Future<Vo2Result>? _vo2;

  /// VO₂ max, as far as the data goes (see `compute/vo2max_estimate.dart`).
  /// Read once however many charts ask.
  Future<Vo2Result> vo2max() => _vo2 ??= () async {
    final r = repo;
    final today = todayLabel();
    if (r == null) return const Vo2Result(why: 'No data to read yet.');
    try {
      final p = Profile.fromMap(await r.getProfile());
      final first = await firstDay() ?? today;
      final t = DateTime.parse(today);
      final since =
          DateTime(
            t.year,
            t.month,
            t.day - (kVo2RunWindow + 30),
          ).millisecondsSinceEpoch ~/
          1000;
      final runs = <Vo2Run>[];
      for (final s in await LocalDb.sessionVo2maxEstimates(since)) {
        // The figure behind it is a walking and running equation, and the
        // reading wants a real outing: a run of a quarter of an hour.
        final type = (s['type'] as String?)?.toLowerCase();
        final a = (s['start_ts'] as num?)?.toInt();
        final b = (s['end_ts'] as num?)?.toInt();
        final v = (s['vo2max_estimate'] as num?)?.toDouble();
        if ((type != 'running' && type != 'trail running') ||
            a == null ||
            b == null ||
            v == null ||
            b - a < 15 * 60) {
          continue;
        }
        runs.add((
          day: dayLabelOf(DateTime.fromMillisecondsSinceEpoch(a * 1000)),
          v: v,
        ));
      }
      return estimateVo2max(
        today: today,
        firstDay: first,
        profile: (
          age: p.ageYears,
          sex: p.sex,
          weightKg: p.weightKg,
          heightCm: p.heightCm,
        ),
        recovery: await _chart('recovery'),
        moderate: await _zones(const [2, 3]),
        vigorous: await _zones(const [4, 5]),
        runs: runs,
        lab: readVo2Lab(),
      );
    } catch (_) {
      return const Vo2Result(why: 'The estimate could not be read.');
    }
  }();

  /// Where the latest VO₂ max sits among people of the same age and sex
  /// (`compute/vo2_norms.dart`). Null without a figure, an age or a sex.
  Future<Vo2Level?> cardioLevel() async {
    final r = repo;
    if (r == null) return null;
    try {
      final p = Profile.fromMap(await r.getProfile());
      final sex = switch ((p.sex ?? '').toLowerCase()) {
        'm' || 'male' => NormSex.male,
        'f' || 'female' => NormSex.female,
        _ => null,
      };
      return vo2Level(
        age: p.ageYears,
        sex: sex,
        vo2: (await vo2max()).latest,
      );
    } catch (_) {
      return null;
    }
  }

  /// Locus Age and Pace of Aging as of [asOf] (see `compute/whoop_age.dart`).
  Future<WhoopAgeResult> whoopAge({String? asOf}) async {
    final r = repo;
    if (r == null) return const WhoopAgeResult(why: 'no_data');
    try {
      final map = await r.getProfile();
      final p = Profile.fromMap(map);
      final day = asOf ?? todayLabel();
      return wa.whoopAge(
        today: day,
        // The age on that day, so a week six months back starts from the age
        // the user was then.
        age: exactAgeOn(map, DateTime.parse(day)),
        sex: p.sex,
        recovery: await _chart('recovery'),
        sleepMin: await _chart('tst_min'),
        consistency: await _chart('sleep_consistency'),
        // Today's steps are still counting; as a finished day they read as a
        // lazy one and age the wearer until evening.
        steps: {...await _chart('steps')}..remove(todayLabel()),
        zones13Min: await _zones(const [1, 2, 3]),
        zones45Min: await _zones(const [4, 5]),
        strengthMin: await _strengthBy(false),
        restingHr: await _chart('resting_hr'),
        vo2max: (await vo2max()).byDay,
      );
    } catch (_) {
      return const WhoopAgeResult(why: 'read_failed');
    }
  }

  /// Pace of Aging for each of the last [kPaceTrendDays] days: each day's
  /// reading over the 30 days before it, the same figure the Locus Age page
  /// shows for that day. Days it cannot read are left out. Read once.
  Future<Map<String, double>> paceOfAging() => _pace ??= () async {
    final today = todayLabel();
    final out = <String, double>{};
    for (var i = kPaceTrendDays - 1; i >= 0; i--) {
      final day = shiftDay(today, -i);
      final v = (await whoopAge(asOf: day)).pace;
      if (v != null) out[day] = v;
    }
    return out;
  }();
  Future<Map<String, double>>? _pace;

  /// One stored series ([LocalRepository.getChart]'s key) per local day, read
  /// once however many cards ask.
  Future<Map<String, double>> series(String key) => _chart(key);

  Future<Map<String, double>> _chart(String key) => _series[key] ??= () async {
    final r = repo;
    if (r == null) return <String, double>{};
    try {
      return {
        for (final p in pointsOf(await r.getChart(key))) _dayOfEpoch(p.t): p.v,
      };
    } catch (_) {
      return <String, double>{};
    }
  }();

  Future<List<Map<String, Object?>>> _figuresRows() => _figures ??= () async {
    try {
      return await LocalDb.dayTrendFigures();
    } catch (_) {
      return const <Map<String, Object?>>[];
    }
  }();

  Future<List<Map<String, Object?>>> _strengthRows() => _strength ??= () async {
    try {
      return await LocalDb.sessionStrengthTotals();
    } catch (_) {
      return const <Map<String, Object?>>[];
    }
  }();

  /// The first day this install has any derived result for: where a
  /// zero-filled metric's zeros start. Before it there is no "nothing logged",
  /// only "not using the app yet".
  Future<String?> firstDay() async {
    final rows = await _figuresRows();
    return rows.isEmpty ? null : rows.first['day'] as String?;
  }

  Future<Map<String, double>> _zones(List<int> which) async {
    final out = <String, double>{};
    for (final r in await _figuresRows()) {
      final raw = r['zones'];
      if (raw is! String) continue;
      Object? z;
      try {
        z = jsonDecode(raw);
      } catch (_) {
        continue;
      }
      if (z is! Map || z.isEmpty) continue;
      var sum = 0.0;
      var any = false;
      for (final i in which) {
        final v = z['z$i'];
        if (v is num) {
          sum += v;
          any = true;
        }
      }
      if (any) out[r['day'] as String] = sum;
    }
    return out;
  }

  /// The minutes in each of [which] zones, per day, one entry per zone in the
  /// order given. A day with any of them missing is left out rather than
  /// zero-filled: a stack with a silent gap would read as a short day.
  Future<Map<String, List<double>>> zoneStack(List<int> which) async {
    final out = <String, List<double>>{};
    for (final r in await _figuresRows()) {
      final raw = r['zones'];
      if (raw is! String) continue;
      Object? z;
      try {
        z = jsonDecode(raw);
      } catch (_) {
        continue;
      }
      if (z is! Map || z.isEmpty) continue;
      final vals = [for (final i in which) z['z$i']];
      if (vals.every((v) => v is num)) {
        out[r['day'] as String] = [for (final v in vals) (v as num).toDouble()];
      }
    }
    return out;
  }

  Future<Map<String, double>> _figure(String col, {double scale = 1}) async => {
    for (final r in await _figuresRows())
      if (r[col] is num) r['day'] as String: (r[col] as num) * scale,
  };

  Future<Map<String, double>> _strengthBy(bool volume) async {
    final out = <String, double>{};
    for (final r in await _strengthRows()) {
      final start = r['start_ts'];
      if (start is! num) continue;
      final sets = (r['sets'] as num?) ?? 0;
      final strength =
          sets > 0 ||
          activityByName(r['type']?.toString())?.track == Track.sets;
      if (!strength) continue;
      final double? v;
      if (volume) {
        v = (r['volume_kg'] as num?)?.toDouble();
      } else {
        final mins =
            (r['duration_min'] as num?) ??
            (r['end_ts'] is num ? ((r['end_ts'] as num) - start) / 60 : null);
        v = mins?.toDouble();
      }
      if (v == null) continue;
      final day = _dayOfEpoch(start.toInt());
      out[day] = (out[day] ?? 0) + v;
    }
    return out;
  }


  /// Two series of the same night, combined day by day where both exist.
  Future<Map<String, double>> _pair(
    String a,
    String b,
    double? Function(double a, double b) f,
  ) async {
    final x = await _chart(a);
    final y = await _chart(b);
    return {
      for (final e in x.entries)
        if (y[e.key] != null) e.key: ?f(e.value, y[e.key]!),
    };
  }

  /// One day's own shape: a value per minute (a line, 1440 slots) or per hour
  /// (bars, 24 slots), null where nothing was recorded. Null when this metric
  /// has no Day view or the day holds nothing for it.
  ///
  /// Each series is read from the day's stored bundle, so a past day shows the
  /// same figures today did. A bundle served in place of the day asked for
  /// (the latest settled one, while today is still deriving) is never drawn
  /// under the wrong date: points are bucketed by their OWN local day.
  Future<TrendIntra?> intraday(TrendMetric m, String day) async {
    final r = repo;
    if (r == null || m.intraday == TrendIntraday.none) return null;
    try {
      final List<double?> values;
      final bool hourly;
      switch (m.id) {
        case 'strain':
          hourly = false;
          values = keptStrain(
            _perMinute((await r.getDayStrain(day))['curve'], day),
            through: day == todayLabel() ? null : 1440,
          );
        case 'avg_hr':
          hourly = false;
          values = _perMinute((await _timeline(r, day))['hr'], day);
        case 'hrv':
          // Minute readings are noisy: an hour's value is the mean of its own.
          hourly = true;
          values = _meanPerHour(
            _perMinute((await _timeline(r, day))['hrv'], day),
          );
        case 'calories':
          hourly = true;
          values = _caloriesPerHour(await r.getDayStrain(day), day);
        case 'steps':
          hourly = true;
          values = _stepsPerHour((await r.getDaySteps(day))['spans'], day);
        default:
          return null;
      }
      if (!values.any((v) => v != null)) return null;
      return (values: values, hourly: hourly, day: day);
    } catch (_) {
      return null;
    }
  }

  final _timelines = <String, Future<Map<String, dynamic>>>{};

  /// A day's timeline, read once however many charts ask.
  Future<Map<String, dynamic>> _timeline(LocalRepository r, String day) =>
      _timelines[day] ??= r.getDayTimeline(day);

  /// The night that ended on [day], as minutes of that day, with the mean of
  /// the HRV readings taken inside it. The day's own readings (walking about,
  /// working, training) are noisier and say little about recovery, so they are
  /// drawn but never counted. Null with no night on record for the day.
  Future<TrendSleep?> sleepHrv(String day) async {
    final r = repo;
    if (r == null) return null;
    try {
      final tl = await _timeline(r, day);
      final w = (tl['sleep'] as List?)?.whereType<Map>().firstOrNull;
      final on = w?['onset_ts'], off = w?['wake_ts'];
      if (on is! num || off is! num || off <= on) return null;
      int minuteOf(num ts) {
        final t = DateTime.fromMillisecondsSinceEpoch(ts.toInt() * 1000);
        final d = dayLabelOf(t);
        if (d.compareTo(day) < 0) return 0;
        if (d.compareTo(day) > 0) return 1440;
        return t.hour * 60 + t.minute;
      }

      final from = minuteOf(on), to = minuteOf(off);
      if (to <= from) return null;
      final minutes = _perMinute(tl['hrv'], day);
      return (
        from: from,
        to: to,
        mean: _mean([for (var m = from; m < to; m++) ?minutes[m]]),
      );
    } catch (_) {
      return null;
    }
  }

  /// `[{t: epoch s, v}]` onto the 1440 minutes of [day]; points from any other
  /// local day are left out.
  /// The day's strain as a line that only climbs or holds, minute by minute,
  /// ending on the headline.
  ///
  /// The score itself nets quiet waking time against light activity banked
  /// earlier (`strainCurveFromSeries` in analytics), so the stored curve can
  /// dip. What is drawn is the part of each minute's figure the rest of the
  /// day never took back: the lowest value from that minute on. It never
  /// shows more than was measured, and its last point is the headline.
  ///
  /// Minutes with no reading hold the figure before them (nothing was added),
  /// from midnight at 0 to the last reading — or to [through] (the whole of a
  /// past day).
  static List<double?> keptStrain(List<double?> curve, {int? through}) {
    final last = curve.lastIndexWhere((v) => v != null);
    if (last < 0) return curve;
    final out = List<double?>.filled(curve.length, null);
    var floor = curve[last]!;
    for (var i = last; i >= 0; i--) {
      final v = curve[i];
      if (v != null && v < floor) floor = v;
      out[i] = v == null ? null : floor;
    }
    var held = 0.0;
    final end = math.max(last, (through ?? 0) - 1).clamp(0, curve.length - 1);
    for (var i = 0; i <= end; i++) {
      held = out[i] ??= held;
    }
    return out;
  }

  static List<double?> _perMinute(Object? raw, String day) {
    final out = List<double?>.filled(1440, null);
    if (raw is! List) return out;
    for (final e in raw) {
      if (e is! Map || e['t'] is! num || e['v'] is! num) continue;
      final t = DateTime.fromMillisecondsSinceEpoch(
        (e['t'] as num).toInt() * 1000,
      );
      if (dayLabelOf(t) != day) continue;
      out[t.hour * 60 + t.minute] = (e['v'] as num).toDouble();
    }
    return out;
  }

  /// Step spans (`start_ts`, `end_ts`, `steps`) spread over the hours they
  /// cover, in proportion to the time in each.
  static List<double?> _stepsPerHour(Object? raw, String day) {
    final out = List<double?>.filled(24, null);
    if (raw is! List) return out;
    for (final e in raw) {
      if (e is! Map || e['start_ts'] is! num || e['steps'] is! num) continue;
      final steps = (e['steps'] as num).toDouble();
      final a = DateTime.fromMillisecondsSinceEpoch(
        (e['start_ts'] as num).toInt() * 1000,
      );
      final bTs = e['end_ts'] is num
          ? (e['end_ts'] as num).toInt()
          : (e['start_ts'] as num).toInt();
      final b = DateTime.fromMillisecondsSinceEpoch(bTs * 1000);
      if (dayLabelOf(a) != day) continue;
      final total = b.difference(a).inSeconds;
      if (total <= 0) {
        out[a.hour] = (out[a.hour] ?? 0) + steps;
        continue;
      }
      var cursor = a;
      while (cursor.isBefore(b)) {
        final next = DateTime(
          cursor.year,
          cursor.month,
          cursor.day,
          cursor.hour + 1,
        );
        final end = next.isBefore(b) ? next : b;
        if (dayLabelOf(cursor) == day) {
          out[cursor.hour] =
              (out[cursor.hour] ?? 0) +
              steps * end.difference(cursor).inSeconds / total;
        }
        cursor = end;
      }
    }
    return out;
  }

  /// The mean of each hour's minutes that have a reading; an hour with none
  /// stays null.
  static List<double?> _meanPerHour(List<double?> minutes) => [
    for (var h = 0; h < 24; h++)
      _mean([for (var m = h * 60; m < h * 60 + 60; m++) ?minutes[m]]),
  ];

  /// The day's calories shared out over its hours in proportion to the strain
  /// each hour added: both come from the same heart-rate trace, so the hours add
  /// back up to the day's own total. Null when the day has no total, or no
  /// strain was gained to share it by.
  static List<double?> _caloriesPerHour(
    Map<String, dynamic> strain,
    String day,
  ) {
    final out = List<double?>.filled(24, null);
    final total = strain['calories'];
    if (total is! num || total <= 0) return out;
    final curve = _perMinute(strain['curve'], day);
    // The curve is a running total: an hour's gain is how far it rose in it.
    double? last = 0;
    final gain = List<double>.filled(24, 0);
    for (var m = 0; m < 1440; m++) {
      final v = curve[m];
      if (v == null) continue;
      gain[m ~/ 60] += math.max(0, v - (last ?? 0));
      last = v;
    }
    final sum = gain.fold<double>(0, (a, b) => a + b);
    if (sum <= 0) return out;
    for (var h = 0; h < 24; h++) {
      if (gain[h] > 0) out[h] = total * gain[h] / sum;
    }
    return out;
  }

  /// Each night as bed and wake, in minutes after noon (so a night runs
  /// without breaking at midnight), under the local day it ended on. Waking can
  /// pass 1440: that is the next morning.
  Future<Map<String, ({double bed, double wake})>> sleepSpans() async {
    final r = repo;
    if (r == null) return const {};
    try {
      final out = <String, ({double bed, double wake})>{};
      for (final w in await r.sleepWindows(days: 400)) {
        final on = w['onset_ts'], off = w['wake_ts'];
        if (on is! num || off is! num || off <= on) continue;
        final a = DateTime.fromMillisecondsSinceEpoch(on.toInt() * 1000);
        final b = DateTime.fromMillisecondsSinceEpoch(off.toInt() * 1000);
        final bed = ((a.hour * 60 + a.minute) - 720) % 1440;
        out[dayLabelOf(b)] = (
          bed: bed.toDouble(),
          // Where the clock said, on a night the clocks changed too.
          wake:
              bed +
              (off - on) / 60 +
              (b.timeZoneOffset - a.timeZoneOffset).inMinutes,
        );
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  /// The series a stacked or paired chart is made of, bottom layer first: the
  /// zones in order, REM under deep, sleep need then sleep achieved.
  Future<List<Map<String, double>>> layers(TrendMetric m) async {
    switch (m.id) {
      case 'zones_13':
        return _zoneLayers(const [1, 2, 3]);
      case 'zones_45':
        return _zoneLayers(const [4, 5]);
      case 'zones_all':
        return _zoneLayers(const [1, 2, 3, 4, 5]);
      case 'restorative_hours':
        final deep = await _chart('deep_min');
        final rem = await _chart('rem_min');
        final both = [
          for (final d in deep.keys)
            if (rem.containsKey(d)) d,
        ];
        return [
          {for (final d in both) d: rem[d]!},
          {for (final d in both) d: deep[d]!},
        ];
      case 'restorative_pct':
        final deep = await _chart('deep_min');
        final rem = await _chart('rem_min');
        final tst = await _chart('tst_min');
        final all = [
          for (final d in tst.keys)
            if (deep.containsKey(d) && rem.containsKey(d) && (tst[d] ?? 0) > 0)
              d,
        ];
        return [
          {for (final d in all) d: (rem[d]! / tst[d]!) * 100.0},
          {for (final d in all) d: (deep[d]! / tst[d]!) * 100.0},
        ];
      case 'hvn_hours':
        return [await _chart('sleep_need_min'), await _chart('tst_min')];
      case 'day_stress' || 'non_activity_stress' || 'sleep_stress':
        // A day with no minutes scored has no shares: 0/0 is not a column.
        final days = {
          for (final e in (await _stressMinutes(stressPartOf(m.id)!)).entries)
            if (e.value.low + e.value.medium + e.value.high > 0) e.key: e.value,
        };
        double pct(int part, ({int low, int medium, int high}) x) =>
            part / (x.low + x.medium + x.high) * 100;
        return [
          {for (final e in days.entries) e.key: pct(e.value.low, e.value)},
          {for (final e in days.entries) e.key: pct(e.value.medium, e.value)},
          {for (final e in days.entries) e.key: pct(e.value.high, e.value)},
        ];
      default:
        return const [];
    }
  }

  final _stress = <StressPart, Future<Map<String, ({int low, int medium, int high})>>>{};

  /// Every day's minutes at each stress level, for total-day stress (or its
  /// non-activity and sleep parts): scored once, from the first day with
  /// data to today.
  // ponytail: scores every day since the first, ~15 timelines per day of
  // lookback on first open; cache per day in the database if it gets slow.
  Future<Map<String, ({int low, int medium, int high})>> _stressMinutes(
          [StressPart part = StressPart.total]) =>
      _stress[part] ??= () async {
        final r = repo;
        if (r == null) return const <String, ({int low, int medium, int high})>{};
        final today = todayLabel();
        final first = await firstDay() ?? today;
        final days = latestDays(first, today, 400);
        final clock = Stopwatch()..start();
        try {
          final out = await StressSource(r).minutesByDay(days, part: part);
          debugPrint('[OpenStrap] [trend] day stress: ${out.length} of '
              '${days.length} days in ${clock.elapsedMilliseconds} ms');
          // An empty answer is not kept: the next ask reads again, rather than
          // showing "not enough" for as long as the screen lives.
          if (out.isEmpty) _stress.remove(part);
          return out;
        } catch (e, st) {
          debugPrint('[OpenStrap] [trend] day stress failed: $e $st');
          _stress.remove(part);
          return const <String, ({int low, int medium, int high})>{};
        }
      }();

  Future<List<Map<String, double>>> _zoneLayers(List<int> which) async {
    final stack = await zoneStack(which);
    return [
      for (var k = 0; k < which.length; k++)
        {for (final e in stack.entries) e.key: e.value[k]},
    ];
  }

  /// The skin temperature chart's nights and their unit ([skinTempNights]).
  Future<({TrendMetric metric, Map<String, double> daily})> skinTemp() async =>
      skinTempNights(
        sd: await _chart('skin_temp'),
        meanCenti: await _chart('skin_temp_adc'),
        devC: await _figure('skin_dev_c'),
      );

  /// [m]'s value per local day.
  Future<Map<String, double>> daily(TrendMetric m) async {
    switch (m.id) {
      case 'strain' ||
          'steps' ||
          'calories' ||
          'recovery' ||
          'hrv' ||
          'resting_hr' ||
          'resp_rate' ||
          'efficiency':
        return _chart(m.id);
      case 'skin_temp':
        return (await skinTemp()).daily;
      case 'sleep_debt':
        // A surplus is no debt: never below nothing.
        return {
          for (final e in (await _chart('sleep_debt_min')).entries)
            e.key: e.value < 0 ? 0.0 : e.value,
        };
      case 'vo2max':
        // The held weekly figure on every day of its week, so a level that
        // has not moved for a month still draws as a line (the user,
        // 2026-12-03: 51.1 for three weeks showed nothing).
        return (await vo2max()).byDay;
      case 'pace_of_aging':
        return paceOfAging();
      case 'weight':
        // The smoothed trend, never the raw scale readings (journal_fields'
        // weight note): a day's water swing is not a change in weight.
        final now = DateTime.now();
        final rows = await LocalDb.journalMetricsByDay(
            sinceDaysEpoch: dayLabelOf(DateTime(now.year, now.month, now.day - 400)));
        final raw = <String, double>{
          for (final e in rows.entries)
            // ignore: use_null_aware_elements
            if (e.value['weight_kg']?.value case final v? when v.isFinite && v > 0)
              e.key: v,
        };
        final k = m.unit == 'lb' ? 2.20462262185 : 1.0;
        return {
          for (final e in weightTrendEwma(raw).entries)
            if (raw.containsKey(e.key)) e.key: e.value * k,
        };
      case 'zones_13':
        return _zones(const [1, 2, 3]);
      case 'zones_45':
        return _zones(const [4, 5]);
      case 'zones_all':
        return _zones(const [1, 2, 3, 4, 5]);
      case 'day_stress' || 'non_activity_stress' || 'sleep_stress':
        // Time in high stress, in minutes as every hmm metric is kept.
        return {
          for (final e in (await _stressMinutes(stressPartOf(m.id)!)).entries)
            e.key: e.value.high.toDouble(),
        };
      case 'strength_time':
        return _strengthBy(false);
      case 'volume_load':
        return _strengthBy(true);
      case 'avg_hr':
        return _figure('hr_avg');
      case 'time_in_bed':
        return _figure('spt_sec', scale: 1 / 60);
      // WHOOP's 4-night Sleep Consistency and WHOOP-fit Sleep Performance, as
      // the cross-day pass stored them for each day (forward-only history).
      // Hours vs. needed is each night against ITS OWN need.
      case 'consistency':
        return _chart('sleep_consistency');
      case 'sleep_perf':
        return _chart('sleep_performance');
      case 'hvn_pct':
        return _pair(
          'tst_min',
          'sleep_last_need_min',
          (t, n) => n <= 0 ? null : t / n * 100,
        );
      case 'hvn_hours':
        return _pair('tst_min', 'sleep_last_need_min', (t, n) => t - n);
      case 'restorative_hours':
        return _pair('deep_min', 'rem_min', (d, r) => d + r);
      case 'restorative_pct':
        final restorative = await _pair('deep_min', 'rem_min', (d, r) => d + r);
        final tst = await _chart('tst_min');
        return {
          for (final e in restorative.entries)
            if ((tst[e.key] ?? 0) > 0) e.key: e.value / tst[e.key]! * 100,
        };
      default:
        return const {};
    }
  }
}

/// What a Home row shows: the latest value, and what it is held against.
({double? value, double? against}) trendHeadline(
  TrendMetric m,
  Map<String, double> daily, {
  required String today,
  String? firstDay,
}) {
  double? valueOn(String d) =>
      daily[d] ??
      (m.zeroFill && firstDay != null && d.compareTo(firstDay) >= 0 ? 0 : null);
  if (m.weekly) {
    // This week's total against last week's.
    double? total(int from) {
      var any = false;
      var sum = 0.0;
      for (var i = from; i < from + 7; i++) {
        final v = valueOn(shiftDay(today, -i));
        if (v != null) {
          any = true;
          sum += v;
        }
      }
      return any ? sum : null;
    }

    return (value: total(0), against: total(7));
  }
  // The newest value within the week, against the seven days before it.
  for (var i = 0; i < 7; i++) {
    final d = shiftDay(today, -i);
    final v = daily[d];
    if (v == null) continue;
    return (
      value: v,
      against: _mean([for (var j = 1; j <= 7; j++) ?daily[shiftDay(d, -j)]]),
    );
  }
  return (
    value: null,
    against: _mean([for (var j = 0; j < 7; j++) ?daily[shiftDay(today, -j)]]),
  );
}

Color? _directionColor(TrendMetric m, double? value, double? against) {
  if (value == null || against == null || value == against) return null;
  final up = value > against;
  if (m.id == 'weight') return deltaTone(NutritionGoals.weightImproved(up));
  return deltaTone(m.higherBetter == null ? null : up == m.higherBetter);
}

/// A metric's name on a dashboard tile: a word or two.
String dashShortName(TrendMetric m) => switch (m.id) {
      'strain' => 'Strain',
      'steps' => 'Steps',
      'zones_13' => 'Zones 1\u20133',
      'zones_45' => 'Zones 4\u20135',
      'zones_all' => 'HR zones',
      'day_stress' => 'Stress',
      'non_activity_stress' => 'Rest stress',
      'sleep_stress' => 'Sleep stress',
      'strength_time' => 'Strength',
      'volume_load' => 'Volume',
      'avg_hr' => 'Avg HR',
      'calories' => 'Calories',
      'vo2max' => 'VO\u2082 max',
      'pace_of_aging' => 'Aging pace',
      'recovery' => 'Recovery',
      'hrv' => 'HRV',
      'resting_hr' => 'RHR',
      'resp_rate' => 'Resp. rate',
      'sleep_perf' => 'Sleep',
      'time_in_bed' => 'In bed',
      'hvn_hours' => 'Sleep need',
      'hvn_pct' => 'Vs. need',
      'consistency' => 'Consistency',
      'restorative_pct' => 'Restorative',
      'restorative_hours' => 'Restorative',
      'efficiency' => 'Efficiency',
      'sleep_debt' => 'Sleep debt',
      'skin_temp' => 'Skin temp',
      _ => m.title,
    };

/// MY DASHBOARD on Home: one wide row per chosen metric — the value, a small
/// arrow against the comparison, and the comparison under it. No chart: the
/// chart is one tap away.
class DashboardRows extends StatelessWidget {
  final List<String> ids;
  final Map<String, Map<String, double>> daily;
  final String today;
  final String? firstDay;
  final ValueChanged<String> onOpen;

  /// Tiles that are not a metric's row, by id: drawn in their place in [ids].
  final Map<String, Widget> tiles;

  /// Metrics drawn as their week chart ([ExpandedTrendCard]), not a row: the
  /// 2×2 tile.
  final Set<String> expanded;

  /// Metrics drawn as a half-width tile (1×1), paired two to a line, and as a
  /// full-width tile with the week's columns (2×1).
  final Set<String> small, wide;

  /// The daily step goal and the VO₂ max target for the person's age and sex
  /// (`whoopVo2Target`): what a steps tile fills toward and a VO₂ max tile is
  /// read against. Null: the tile draws its week instead.
  final int? stepGoal;
  final double? vo2Target;

  /// Per metric, the layers its expanded chart is built from.
  final Map<String, List<Map<String, double>>> layers;

  /// Bed and wake per night, for the expanded charts drawn on a clock.
  final Map<String, ({double bed, double wake})>? spans;

  /// Edit mode ([DashboardGrid]): a long press starts it; cards are then
  /// dragged, resized and taken off through these.
  final bool editing;
  final VoidCallback? onStartEdit;
  final ValueChanged<List<String>>? onReorder;
  final ValueChanged<String>? onRemove;
  final void Function(String id, DashSize size)? onResize;

  const DashboardRows({
    super.key,
    required this.ids,
    required this.daily,
    required this.today,
    this.firstDay,
    required this.onOpen,
    this.tiles = const {},
    this.expanded = const {},
    this.small = const {},
    this.wide = const {},
    this.stepGoal,
    this.vo2Target,
    this.layers = const {},
    this.spans,
    this.editing = false,
    this.onStartEdit,
    this.onReorder,
    this.onRemove,
    this.onResize,
  });

  /// A 1×1 and a 2×1 tile's height: two 64 pt rows and the gap between, and a
  /// little over for the picture under the figure (the reference's card is
  /// 139 dp on a 172 dp width).
  static const tileHeight = S.x16 * 2 + S.x5;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    // Each card, its size, and whether it is a half-width tile. Half-width
    // tiles pair up in order, as phone widgets do; one with no partner keeps
    // its half and leaves the other empty.
    final items = <DashItem>[
      for (final id in ids)
        if (tiles[id] != null)
          DashItem(id, tiles[id]!)
        else if (trendMetricOf(id) case final m?)
          if (expanded.contains(id) && m.absent == null)
            DashItem(
              id,
              ExpandedTrendCard(
                m: m,
                daily: daily[m.id] ?? const {},
                today: today,
                firstDay: firstDay,
                layers: layers[m.id],
                spans: spans,
                onOpen: () => onOpen(m.id),
              ),
              size: DashSize.large,
            )
          else if (small.contains(id))
            DashItem(id, _tile(c, p, m, wide: false),
                half: true, size: DashSize.small)
          else if (wide.contains(id))
            DashItem(id, _tile(c, p, m, wide: true), size: DashSize.wide)
          else
            DashItem(id, _row(c, p, m), size: DashSize.row),
    ];
    if (items.isEmpty) {
      return Surface(
        child: Text(
          'No metrics on your dashboard. Tap Customize to add some.',
          style: F.body.copyWith(color: p.ink3),
        ),
      );
    }
    // The reference's rhythm, measured off its screenshot: 64 pt rows 12 pt
    // apart.
    return DashboardGrid(
      items: items,
      editing: editing,
      onStartEdit: onStartEdit,
      onReorder: onReorder,
      onRemove: onRemove,
      onResize: onResize,
    );
  }

  static const _triangle = S.x2;

  /// From a figure to its arrow.
  static const _toArrow = S.x1;

  /// Hours vs. needed's row on Home: the night's sleep need, as the
  /// reference's dashboard shows it. A rising need is the worse way.
  static const _sleepNeeded = TrendMetric(
    'hvn_hours',
    'Sleep needed',
    TrendGroup.sleep,
    ActIcons.mHoursSlept,
    TrendFmt.hmm,
    unit: 'hr',
    higherBetter: false,
  );

  /// A 1×1 or 2×1 tile, in the reference's order: the name with its ⓘ, the
  /// figure with its unit, one neutral line saying where it stands, and under
  /// that the metric's own picture (dash_tile.dart): a range bar between your
  /// usual low and high for a vital, an arc toward a goal, segments against a
  /// target, two bars, or its week (tile_art.dart). The 2×1 sets the picture
  /// beside the figure, larger.
  Widget _tile(BuildContext c, P p, TrendMetric shown, {required bool wide}) {
    final need = shown.id == 'hvn_hours' ? layers[shown.id]?.first : null;
    final m = need == null ? shown : _sleepNeeded;
    final series = need ?? daily[m.id] ?? const <String, double>{};
    final h = trendHeadline(m, series, today: today, firstDay: firstDay);
    final value = m.absent != null ? null : h.value;
    final week = [for (var i = 6; i >= 0; i--) series[shiftDay(today, -i)]];
    final hasWeek = m.absent == null && week.any((v) => v != null);

    final tint = switch (m.id) {
      'hrv' => C.optimal,
      'recovery' => C.optimal,
      'resp_rate' => C.dialSleep,
      _ => switch (m.group) {
          TrendGroup.sleep => C.dialSleep,
          _ => C.dialStrain,
        },
    };
    Widget art() => DashTileArt(
          id: m.id,
          week: week,
          color: tint,
          colorOf: m.id == 'recovery' ? trendRecoveryColor : null,
          max: m.axisMax,
        );

    // What goes under the figure: the line, and the picture if it has one.
    String? status;
    Widget? fixed;
    var showArt = hasWeek;
    final normal = dashNormalOf(m.id, series, today);
    final newest = dashNewestDay(series, today);
    final yesterday =
        newest == null ? null : series[shiftDay(newest, -1)];
    if (value == null) {
      showArt = false;
    } else if (normal != null) {
      status = dashSideWords(normal.side);
      String end(double v) =>
          m.fmt == TrendFmt.decimal1 ? v.toStringAsFixed(1) : '${v.round()}';
      fixed = DashRangeBar(
        lo: normal.lo,
        hi: normal.hi,
        value: normal.value,
        loText: end(normal.lo),
        hiText: end(normal.hi),
        color: tint,
      );
    } else if (kDashNormalIds.contains(m.id)) {
      status = 'Building your normal';
    } else if (m.id == 'steps' && stepGoal != null && stepGoal! > 0) {
      status = '${(value / stepGoal! * 100).round()}% of your goal';
      fixed = DashArcMeter(fraction: value / stepGoal!, color: tint);
    } else if (m.id == 'recovery' || m.id == 'sleep_perf') {
      status = dashUsualWords(value, h.against, weekly: false);
      fixed = DashArcMeter(
        fraction: value / 100,
        color: m.id == 'recovery' ? trendRecoveryColor(value) : tint,
      );
    } else if (m.id == 'vo2max' && vo2Target != null) {
      final band = dashVo2Band(value, vo2Target!);
      status = band.words;
      fixed = DashSegments(step: band.step, color: tint);
    } else if (m.id == 'calories' && yesterday != null) {
      status = dashUsualWords(value, h.against, weekly: false);
      fixed = DashPairBars(value: value, other: yesterday, color: tint);
    } else {
      status = dashUsualWords(value, h.against, weekly: m.weekly);
    }
    if (fixed != null) showArt = false;

    final unit = m.unit != null && m.unit!.length <= 5 ? m.unit : null;
    final head = Padding(
      padding: const EdgeInsets.only(right: S.x6),
      child: Text(dashShortName(m),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
    );
    final figure = value == null
        ? Text('--', style: DW.figure.copyWith(color: p.ink3))
        : FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(trendFormat(m, value),
                      style: DW.figure.copyWith(color: p.ink)),
                  if (unit != null) ...[
                    const SizedBox(width: S.x1),
                    Text(unit,
                        style: F.body.copyWith(
                            color: p.ink2, fontWeight: FontWeight.w700)),
                  ],
                ]),
          );
    final line = status == null
        ? null
        : Text(status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: F.cap.copyWith(color: p.ink2));
    final info = trendAbout(m.id);
    final label = '${m.title}. ${trendFormat(m, value)}'
        '${status == null ? '' : ', $status'}';
    final picture = fixed ?? (showArt ? art() : null);

    final body = wide
        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    head,
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [figure, ?line]),
                  ]),
            ),
            if (picture != null) ...[
              const SizedBox(width: S.x4),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                      top: S.x5, bottom: fixed != null ? S.x1 : S.x2),
                  child: fixed != null
                      ? Align(alignment: Alignment.bottomCenter, child: fixed)
                      : picture,
                ),
              ),
            ],
          ])
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            head,
            const SizedBox(height: S.x1),
            figure,
            if (line != null) ...[const SizedBox(height: S.half), line],
            Expanded(
              child: picture == null
                  ? const SizedBox()
                  : Padding(
                      padding: const EdgeInsets.only(top: S.x2),
                      child: fixed != null
                          ? Align(alignment: Alignment.bottomCenter, child: fixed)
                          : picture),
            ),
          ]);

    return SizedBox(
      // Grown with the text: a tile at 2× type is a taller tile, not a
      // clipped one.
      height: math.max(tileHeight,
          MediaQuery.textScalerOf(c).scale(tileHeight - S.x6) + S.x6),
      child: Pressable(
        onTap: () => onOpen(m.id),
        semanticLabel: label,
        child: Container(
          padding: const EdgeInsets.all(S.x3),
          decoration: BoxDecoration(
            borderRadius: R.rXxl,
            border: Border.all(color: DV.edge, width: .8),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(tint.withValues(alpha: .13), p.card),
                Color.alphaBlend(tint.withValues(alpha: .03), p.card),
              ],
            ),
          ),
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(child: ExcludeSemantics(child: body)),
            // The ⓘ: what the metric is. A 44 pt target whose icon sits where
            // the reference's does, in the card's corner.
            if (info != null)
              Positioned(
                top: -S.x3,
                right: -S.x3,
                child: Pressable(
                  onTap: () => showInfoSheet(c, m.title, info),
                  semanticLabel: 'About ${m.title}',
                  child: SizedBox.square(
                    dimension: S.tap,
                    child: Icon(LucideIcons.info, size: I.md, color: p.ink3),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _row(BuildContext c, P p, TrendMetric shown) {
    final need = shown.id == 'hvn_hours' ? layers[shown.id]?.first : null;
    final m = need == null ? shown : _sleepNeeded;
    final h = trendHeadline(
      m,
      need ?? daily[m.id] ?? const {},
      today: today,
      firstDay: firstDay,
    );
    final dir = _directionColor(m, h.value, h.against);
    final title = m.title;
    return Surface(
      onTap: () => onOpen(m.id),
      semanticLabel:
          '$title. ${trendFormat(m, h.value)}'
          '${h.against == null ? '' : ', against ${trendFormat(m, h.against)}'}',
      pad: const EdgeInsets.fromLTRB(S.x3, S.x3, S.x4 + S.half, S.x2 + S.half),
      child: Row(
        children: [
          Icon(m.icon, size: PH.metricIcon, color: PH.metricInk),
          const SizedBox(width: S.x2),
          Expanded(
            child: Text(
              title.toUpperCase(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PH.metricLabel.copyWith(color: p.ink),
            ),
          ),
          const SizedBox(width: S.x2),
          // Nothing to show yet: `--`, as every absent number reads
          // (DESIGN §3.3), so the row does not look broken.
          if (m.absent != null || h.value == null)
            Padding(
              padding: const EdgeInsets.only(right: _triangle / 2),
              child: Text('--',
                  style: F.n24.copyWith(
                      color: p.ink3, fontWeight: FontWeight.w700)),
            )
          else
          Padding(
            // The figure sits a touch low in the reference's row.
            padding: const EdgeInsets.only(top: S.x1),
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    trendFormat(m, h.value),
                    style: F.n24.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  // A number with no arrow beside it ends at the middle of where the
                  // arrows sit, so the figures of every card line up on one edge.
                  if (dir != null) ...[
                    const SizedBox(width: _toArrow),
                    DeltaTriangle(
                      up: h.value! > h.against!,
                      color: dir,
                      size: _triangle,
                    ),
                  ] else
                    const SizedBox(width: _triangle / 2),
                ],
              ),
              if (h.against != null && m.absent == null)
                Padding(
                  padding: EdgeInsets.only(
                    right: dir == null ? _triangle / 2 : _triangle + _toArrow,
                  ),
                  child: Text(
                    trendFormat(m, h.against),
                    style: F.num(
                      F.cap,
                    ).copyWith(color: p.ink3, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          ),
        ],
      ),
    );
  }
}

/// A chart that runs out past the page's side padding, as the reference's
/// does: its axis figures start a few points from the screen's edge. Touches in
/// that strip are not the chart's.
class _Bleed extends SingleChildRenderObjectWidget {
  static const left = S.x3, right = 0.0;
  const _Bleed({required Widget child}) : super(child: child);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBleed();
}

class _RenderBleed extends RenderShiftedBox {
  _RenderBleed() : super(null);

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    final w = constraints.maxWidth + _Bleed.left + _Bleed.right;
    c.layout(
      BoxConstraints(minWidth: w, maxWidth: w, maxHeight: constraints.maxHeight),
      parentUsesSize: true,
    );
    (c.parentData! as BoxParentData).offset = const Offset(-_Bleed.left, 0);
    size = Size(constraints.maxWidth, c.size.height);
  }
}

/// A chart's height, plot and labels: the reference's plot runs about 213
/// pt from its top line to zero.
const _chartHeight = S.x16 * 4 + S.x3 + S.x1;

/// Trend View's own pieces, for a chart drawn outside it (Compare metrics):
/// a layered metric's colours, its axis labels, and the clock axis nights
/// are drawn on (minutes after noon, earliest at the top).
List<Color> trendLayerColours(TrendMetric m) =>
    _TrendViewScreenState._layerColours(m);
String trendTickText(TrendMetric m, double t) =>
    _TrendViewScreenState._tickText(m, t);
({double lo, double hi, List<double> ticks}) trendClockAxis(
        Iterable<({double from, double to})?> ranges) =>
    _TrendViewScreenState._clockAxis(ranges);
String trendClockText(double t) => _TrendViewScreenState._clockAfterNoon(t);

/// [m]'s week ending [end] as Trend View's W range draws it: nights on a
/// clock, need against achieved, layers stacked in their colours, otherwise a
/// line or columns with each day's value over it. Shared by Home's expanded
/// card and Compare metrics. [highlight] marks a day touched elsewhere (the
/// other chart of a comparison).
Widget trendWeekChart(
  BuildContext c, {
  required TrendMetric m,
  required Map<String, double> daily,
  required String end,
  String? firstDay,
  List<Map<String, double>>? layers,
  Map<String, ({double bed, double wake})>? spans,
  double? avg,
  int? highlight,
  required ValueChanged<int?> onScrub,
  double height = S.x16 * 3 + S.x4,
}) {
  final p = P.of(c);
  final l = AppLocalizations.of(c);
  final bars = trendBars(m, daily, TrendRange.week, end, firstDay: firstDay);
  final vs = [for (final b in bars) ?b.v];
  if (vs.isEmpty) {
    return SizedBox(
      height: S.x16 * 2,
      child: Center(
        child: Text('Nothing recorded this week.',
            style: F.num(F.cap).copyWith(color: p.ink3)),
      ),
    );
  }
  final axis = trendAxis(m, vs, line: m.line);
  final color = _TrendViewScreenState._colorOf(m);
  final xs = [
    for (final b in bars)
      '${weekdayShortName(_dateOf(b.to).weekday, l)}\n${_dateOf(b.to).day}',
  ];
  final values = [for (final b in bars) b.v];
  final labels = [for (final b in bars) b.v == null ? '' : trendFormat(m, b.v)];
  final layerBars = layers == null
      ? null
      : [
          for (final lm in layers)
            trendBars(m, lm, TrendRange.week, end, firstDay: firstDay),
        ];
  switch (m.kind) {
    case TrendKind.floating when spans != null:
      return _TrendViewScreenState.floatingChart(m, bars, spans,
          xs: xs, week: true, onScrub: onScrub, height: S.x16 * 4);
    case TrendKind.dual when layerBars?.length == 2:
      return _TrendViewScreenState.dualChart(m, layerBars!,
          xs: xs, week: true, onScrub: onScrub, height: height);
    case TrendKind.stacked when layerBars != null && layerBars.isNotEmpty:
      return _TrendViewScreenState.stackedChart(m, layerBars,
          xs: xs,
          week: true,
          avg: m.weekly ? null : avg,
          ink: p.ink,
          highlight: highlight,
          onScrub: onScrub,
          height: height);
    default:
      break;
  }
  return m.line
      ? ScrubLine(
          values: values,
          xLabels: xs,
          valueLabels: labels,
          lo: axis.lo,
          hi: axis.hi,
          ticks: axis.ticks,
          tickText: (t) => _TrendViewScreenState._tickText(m, t),
          avg: m.weekly ? null : avg,
          color: color,
          markers: true,
          gap: 1,
          highlight: highlight,
          height: height,
          onScrub: onScrub,
        )
      : ScrubColumns(
          values: values,
          xLabels: xs,
          valueLabels: labels,
          lo: axis.lo,
          hi: axis.hi,
          ticks: axis.ticks,
          tickText: (t) => _TrendViewScreenState._tickText(m, t),
          avg: m.weekly ? null : avg,
          color: color,
          colorOf: m.id == 'recovery' ? (i, v) => trendRecoveryColor(v) : null,
          highlight: highlight,
          height: height,
          onScrub: onScrub,
        );
}

/// A dashboard metric drawn in full: its week, as Trend View draws it with the
/// W range — the figure and its caption, the change against the week before
/// with the dates beside it, and the week's chart under them, scrubbable. No
/// range switch: on Home it is always this week. The header opens Trend View.
class ExpandedTrendCard extends StatefulWidget {
  final TrendMetric m;
  final Map<String, double> daily;
  final String today;
  final String? firstDay;
  final VoidCallback onOpen;

  /// The layers behind a stacked or paired metric ([TrendLoader.layers]):
  /// drawn as Trend View draws them, in their own colours.
  final List<Map<String, double>>? layers;

  /// Bed and wake per night, for a metric drawn as nights on a clock.
  final Map<String, ({double bed, double wake})>? spans;

  const ExpandedTrendCard({
    super.key,
    required this.m,
    required this.daily,
    required this.today,
    this.firstDay,
    required this.onOpen,
    this.layers,
    this.spans,
  });

  @override
  State<ExpandedTrendCard> createState() => _ExpandedTrendCardState();
}

class _ExpandedTrendCardState extends State<ExpandedTrendCard> {
  int? _at;

  /// The week's figure, the way Trend View states it: a weekly metric's
  /// total, anything else's average with the day still in progress left out.
  double? _figure(String end, {String? skip}) {
    final m = widget.m;
    final bars = trendBars(m, widget.daily, TrendRange.week, end,
        firstDay: widget.firstDay, skip: m.weekly ? null : skip);
    if (!m.weekly) return trendAverage(bars);
    final vs = [for (final b in bars) ?b.v];
    return vs.isEmpty ? null : vs.fold<double>(0, (a, b) => a + b);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final m = widget.m;
    final end = widget.today;
    final bars = trendBars(m, widget.daily, TrendRange.week, end,
        firstDay: widget.firstDay);
    final avg = _figure(end, skip: end);
    final prev = _figure(shiftDay(end, -7));
    final at = _at;
    final sel = at != null && at < bars.length ? bars[at] : null;
    final first = _dateOf(bars.first.from), last = _dateOf(end);
    final range = '${monthShortName(first.month, l)} ${first.day} - '
        '${monthShortName(last.month, l)} ${last.day}';
    final chart = trendWeekChart(
      c,
      m: m,
      daily: widget.daily,
      end: end,
      firstDay: widget.firstDay,
      layers: widget.layers,
      spans: widget.spans,
      avg: avg,
      onScrub: (i) => setState(() => _at = i),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rXl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pressable(
            onTap: widget.onOpen,
            semanticLabel: 'Open ${m.title} in Trend View',
            child: SizedBox(
              height: S.tap,
              child: Row(
                children: [
                  Icon(m.icon, size: PH.metricIcon, color: PH.metricInk),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Text(
                      m.title.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.caps.copyWith(color: p.ink),
                    ),
                  ),
                  BoldChevron(left: false, color: p.ink3, height: S.x3 + S.half),
                ],
              ),
            ),
          ),
          const SizedBox(height: S.x1),
          ScrubReadout(
            caption: sel != null
                ? '${weekdayShortName(_dateOf(sel.to).weekday, l)}, '
                    '${monthShortName(_dateOf(sel.to).month, l)} ${_dateOf(sel.to).day}'
                : (m.weekly ? 'Weekly total' : 'Average'),
            value: trendFormat(m, sel != null ? sel.v : avg),
            unit: (sel != null ? sel.v : avg) == null ? null : m.unit,
          ),
          const SizedBox(height: S.x2),
          Row(
            children: [
              // Flexible, so at a large text size its "vs." words give way.
              if (sel == null && avg != null && prev != null)
                Flexible(
                  child: _DeltaChip(
                      m: m, avg: avg, prev: prev, range: TrendRange.week),
                ),
              const SizedBox(width: S.x2),
              Expanded(
                child: Text(range.toUpperCase(),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.trendCaption.copyWith(
                        color: p.ink2,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1)),
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          chart,
        ],
      ),
    );
  }
}

enum TrendRange { day, week, month, sixMonths }

/// How many days one step back moves the window. A weekly metric's month is
/// four whole weeks (a bar per week); anything else's is thirty days.
int trendWindowDays(TrendMetric m, TrendRange r) => m.weekly
    ? switch (r) {
        TrendRange.month => 28,
        TrendRange.sixMonths => 175,
        _ => r.days,
      }
    : r.days;

extension on TrendRange {
  int get days => switch (this) {
    TrendRange.day => 1,
    TrendRange.week => 7,
    TrendRange.month => 30,
    TrendRange.sixMonths => 180,
  };
  String get word => switch (this) {
    TrendRange.day => 'day',
    TrendRange.week => 'week',
    TrendRange.month => 'month',
    TrendRange.sixMonths => '6 months',
  };
}

/// One bar: the days it covers and its value.
typedef TrendBar = ({String from, String to, double? v});

/// The bars for a window ending [end] — a bar per day, or for a weekly metric a
/// bar per week (four for a month, twenty-five for six months) summed.
///
/// [skip] leaves one day out entirely (today, for an average).
List<TrendBar> trendBars(
  TrendMetric m,
  Map<String, double> daily,
  TrendRange range,
  String end, {
  String? firstDay,
  String? skip,
}) {
  double? on(String d) => d == skip
      ? null
      : daily[d] ??
            (m.zeroFill &&
                    firstDay != null &&
                    d.compareTo(firstDay) >= 0 &&
                    d.compareTo(end) <= 0
                ? 0
                : null);
  // A daily figure is a bar per day on every range (a month, six months of
  // them); only a weekly total is a bar per week.
  if (!m.weekly || range == TrendRange.week || range == TrendRange.day) {
    return [
      for (var i = range.days - 1; i >= 0; i--)
        (
          from: shiftDay(end, -i),
          to: shiftDay(end, -i),
          v: on(shiftDay(end, -i)),
        ),
    ];
  }
  // A bar per week: four of them for a month, twenty-five for six months.
  return [
    for (var w = range == TrendRange.month ? 3 : 24; w >= 0; w--)
      () {
        final last = shiftDay(end, -w * 7);
        final vs = [for (var i = 6; i >= 0; i--) ?on(shiftDay(last, -i))];
        final double? v = vs.isEmpty
            ? null
            : m.weekly
            ? vs.fold<double>(0, (a, b) => a + b)
            : _mean(vs);
        return (from: shiftDay(last, -6), to: last, v: v);
      }(),
  ];
}

/// The mean of the bars that have a value. Build them with `skip: today` —
/// a day still in progress is not part of an average.
double? trendAverage(List<TrendBar> bars) =>
    _mean([for (final b in bars) ?b.v]);

/// A day's own shape: [values] per minute (1440) or per hour (24), for [day].
typedef TrendIntra = ({List<double?> values, bool hourly, String day});

/// A night inside a day, in minutes of it, and what the HRV read across it.
typedef TrendSleep = ({int from, int to, double? mean});

/// What a Day view is summarised by: the last point of a running total, the sum
/// of an hourly count, or the mean of a series. Null when nothing was recorded.
double? trendDayValue(TrendMetric m, TrendIntra i) {
  final vs = [for (final v in i.values) ?v];
  if (vs.isEmpty) return null;
  if (m.cumulative) return vs.last;
  if (i.hourly && !m.line) return vs.fold<double>(0, (a, b) => a + b);
  return vs.fold<double>(0, (a, b) => a + b) / vs.length;
}

/// The range [daily] sat in over the 28 days before [windowStart]: its mean
/// give or take one standard deviation. Null with fewer than 7 days to go on,
/// because a band drawn from three days says nothing about what is typical.
({double lo, double hi})? trendTypical(
  Map<String, double> daily,
  String windowStart,
) {
  final vs = [for (var i = 1; i <= 28; i++) ?daily[shiftDay(windowStart, -i)]];
  if (vs.length < 7) return null;
  final mean = vs.fold<double>(0, (a, b) => a + b) / vs.length;
  final varc =
      vs.fold<double>(0, (a, b) => a + (b - mean) * (b - mean)) / vs.length;
  final sd = math.sqrt(varc);
  return (lo: mean - sd, hi: mean + sd);
}

class TrendViewScreen extends StatefulWidget {
  final String initial;

  /// Injected by tests; production builds its own.
  final TrendLoader? loader;
  final String? today;

  /// The day the Day view opens on, when it is not today. Opening on a past
  /// day starts on the week instead: a past day keeps its shape, but the week
  /// is what is usually wanted from one.
  final String? day;

  /// Opens with the metric list down, for the design snapshots.
  @visibleForTesting
  final bool debugPicking;

  const TrendViewScreen({
    super.key,
    required this.initial,
    this.loader,
    this.today,
    this.day,
    this.debugPicking = false,
  });

  @override
  State<TrendViewScreen> createState() => _TrendViewScreenState();
}

class _TrendViewScreenState extends State<TrendViewScreen> {
  late TrendMetric _m = trendMetricOf(widget.initial) ??
      (widget.initial == kSkinTempTrend.id ? kSkinTempTrend : null) ??
      (widget.initial == kWeightTrend.id
          ? (Prefs.getString('units_system', 'metric') == 'imperial'
              ? kWeightTrendLb
              : kWeightTrend)
          : null) ??
      kTrendCatalogue.first;

  /// Compare metrics is on screen in place of one metric.
  late bool _compare = widget.initial == kCompareTile;
  late TrendRange _range;

  /// True until the user picks a range. Only then may the screen fall back to
  /// the week by itself, when the Day view has nothing to draw.
  bool _auto = true;

  /// Days behind the opening day (Day view), or windows behind today.
  int _back = 0;

  /// The point under a finger. Null at rest, so the readout shows the average.
  int? _selected;
  late bool _picking = widget.debugPicking;
  final _pickedRow = GlobalKey();
  final _page = ScrollController();

  /// The part of the day a minute chart shows, in minutes, after pinching.
  double _zoomFrom = 0, _zoomTo = 1440;
  double _zoom0From = 0, _zoom0To = 1440;
  bool get _zoomed => _zoomTo - _zoomFrom < 1439;

  int get _win => trendWindowDays(_m, _range);

  TrendLoader? _loader;
  Map<String, double>? _daily;
  String? _firstDay;
  TrendIntra? _intra;
  String? _intraKey;

  /// The night shaded on the HRV day chart, and what its readings average.
  TrendSleep? _sleep;

  /// The layers behind a stacked or paired chart, and the nights behind a
  /// floating one.
  List<Map<String, double>>? _layers;
  Map<String, ({double bed, double wake})>? _spans;

  String get _today => widget.today ?? todayLabel();
  String get _openDay => widget.day ?? _today;
  String get _dayShown => shiftDay(_openDay, -_back);
  String get _intraWant => '${_m.id}|$_dayShown';
  bool get _hasDay => _m.intraday != TrendIntraday.none;

  /// VO₂ max moves weekly, so it has no week chart: it opens on the month.
  List<TrendRange> get _ranges => [
    if (_hasDay) TrendRange.day,
    if (_m.id != 'vo2max') TrendRange.week,
    TrendRange.month,
    TrendRange.sixMonths,
  ];

  /// The range a chart opens on, and falls back to.
  TrendRange get _homeRange =>
      _ranges.contains(TrendRange.week) ? TrendRange.week : TrendRange.month;

  @override
  void initState() {
    super.initState();
    // Every chart opens on the week, the day view included one tap away.
    _range = _homeRange;
    // Weight's triangle follows the macro tab's goal.
    if (NutritionGoals.lastGoal == null) {
      NutritionGoals.load().then((_) {
        if (mounted) setState(() {});
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      if (_picking) _centrePicked();
    });
  }

  /// Scrolls the open list so the metric being read sits mid-screen.
  void _centrePicked() {
    final ctx = _pickedRow.currentContext;
    if (ctx == null || !ctx.mounted) return;
    Scrollable.ensureVisible(ctx,
        alignment: .5, duration: motion(ctx, Motion.base));
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final loader = _loader ??= widget.loader ?? TrendLoader(repoOf(context));
    final m = _m;
    final daily = await loader.daily(m);
    final first = await loader.firstDay();
    final layers = m.kind == TrendKind.stacked || m.kind == TrendKind.dual
        ? await loader.layers(m)
        : null;
    final spans = m.kind == TrendKind.floating
        ? await loader.sleepSpans()
        : null;
    // Skin temperature's unit follows its nights: SD, then °C.
    final shown = m.id == kSkinTempTrend.id
        ? (await loader.skinTemp()).metric
        : m;
    if (!mounted || m != _m) return;
    setState(() {
      _m = shown;
      _daily = daily;
      _firstDay = first;
      _layers = layers;
      _spans = spans;
    });
    if (_range == TrendRange.day) await _loadIntra();
  }

  Future<void> _loadIntra() async {
    final loader = _loader;
    if (loader == null) return;
    final m = _m;
    final want = _intraWant;
    final day = _dayShown;
    final r = await loader.intraday(m, day);
    final sleep = m.id == 'hrv' && r != null
        ? await loader.sleepHrv(day)
        : null;
    if (!mounted || want != _intraWant) return;
    setState(() {
      _intra = r;
      _sleep = sleep;
      _intraKey = want;
      // Nothing to draw for today and the user has not chosen: the week is
      // the useful default, not an empty chart.
      if (_auto && r == null) {
        _range = _homeRange;
        _back = 0;
      }
    });
  }

  void _resetZoom() {
    _zoomFrom = 0;
    _zoomTo = 1440;
  }

  void _pinch(PinchPhase phase, double scale, double focal, double pan) {
    if (phase == PinchPhase.start) {
      _zoom0From = _zoomFrom;
      _zoom0To = _zoomTo;
      return;
    }
    if (phase == PinchPhase.end) return;
    final span0 = _zoom0To - _zoom0From;
    final span = (span0 / scale.clamp(.05, 60)).clamp(30.0, 1440.0).toDouble();
    // The minute under the fingers stays under them, and follows them sideways.
    final under = _zoom0From + focal * span0;
    final from = (under - (focal + pan) * span)
        .clamp(0.0, 1440 - span)
        .toDouble();
    setState(() {
      _zoomFrom = from;
      _zoomTo = from + span;
      _selected = null;
    });
  }

  /// A lab result was entered or cleared: read the estimate again from scratch.
  int _vo2Key = 0;

  void _vo2Changed() {
    setState(() => _vo2Key++);
    if (widget.loader == null) _loader = TrendLoader(repoOf(context));
    _loader?._vo2 = null;
    _load();
  }

  void _pick(TrendMetric m) {
    // The new chart opens at its top, not where the list was left: the page is
    // keyed by its metric, so a new metric is a new page.
    setState(() {
      _m = m;
      _picking = false;
      _compare = false;
      _resetZoom();
      _daily = null;
      _selected = null;
      _intra = null;
      _intraKey = null;
      _layers = null;
      _spans = null;
      if (!_ranges.contains(_range)) _range = _homeRange;
    });
    _load();
  }

  void _setRange(TrendRange r) {
    setState(() {
      _range = r;
      _back = 0;
      _resetZoom();
      _selected = null;
      _auto = false;
    });
    if (r == TrendRange.day) _loadIntra();
  }

  void _stepBack(int by) {
    setState(() {
      _back += by;
      _resetZoom();
      _selected = null;
      _auto = false;
    });
    if (_range == TrendRange.day) _loadIntra();
  }

  String _shortDate(String day, AppLocalizations? l) {
    final t = _dateOf(day);
    return '${monthShortName(t.month, l)} ${t.day}';
  }

  String _longDate(String day, AppLocalizations? l) {
    final t = _dateOf(day);
    return '${weekdayShortName(t.weekday, l)}, ${monthShortName(t.month, l)} '
        '${t.day}, ${t.year}';
  }

  String _dayName(String day, AppLocalizations? l) {
    final t = _dateOf(day);
    return '${weekdayShortName(t.weekday, l)}, ${monthShortName(t.month, l)} ${t.day}';
  }

  /// The readout's caption for a bar: its date, or its week's dates.
  String _caption(TrendBar b, AppLocalizations? l) => b.from == b.to
      ? _longDate(b.from, l)
      : '${_shortDate(b.from, l)} – ${_longDate(b.to, l)}';

  static String _clock(int minuteOfDay) => formatClockMinute(minuteOfDay);

  /// Minutes after noon as the clock reads them.
  static String _clockAfterNoon(double t) {
    final m = (t.round() + 720) % 1440;
    return formatAxisClock(m);
  }

  ({double lo, double hi, List<double> ticks}) _axisFor(
    TrendMetric m,
    List<double> vs, {
    required bool line,
  }) => trendAxis(m, vs, line: line);

  static String _tickText(TrendMetric m, double t) {
    if (m.fmt == TrendFmt.hmm) return hMm(t.round());
    if (m.fmt == TrendFmt.decimal1 && t % 1 != 0) return t.toStringAsFixed(1);
    // Whole figures with their thousands marked, as the reference's axis.
    return thousands(t.round());
  }

  /// The label under each bar. A week names its days, a month marks every
  /// seventh day counting back from today, six months names each new month.
  String _xLabel(int i, List<TrendBar> bars, AppLocalizations? l) {
    final d = _dateOf(bars[i].to);
    return switch (_range) {
      TrendRange.day => '',
      TrendRange.week => '${weekdayShortName(d.weekday, l)}\n${d.day}',
      TrendRange.month when _m.weekly => () {
        final a = _dateOf(bars[i].from);
        return a.month == d.month
            ? '${monthShortName(a.month, l)} ${a.day} - ${d.day}'
            : '${monthShortName(a.month, l)} ${a.day} - ${monthShortName(d.month, l)} ${d.day}';
      }(),
      TrendRange.month =>
        (bars.length - 1 - i) % 7 == 0
            ? '${monthShortName(d.month, l)}\n${d.day}'
            : '',
      TrendRange.sixMonths =>
        i == 0 || _dateOf(bars[i].from).month != _dateOf(bars[i - 1].from).month
            ? monthShortName(_dateOf(bars[i].from).month, l)
            : '',
    };
  }

  /// A weekly metric reads as a total: this week's over its seven days, a
  /// month's as the average week in it, six months as the average of its weeks.
  double? _weeklyTotal(TrendMetric m, Map<String, double> daily, String end) {
    final vs = [
      for (final b in trendBars(m, daily, _range, end, firstDay: _firstDay))
        ?b.v,
    ];
    if (vs.isEmpty) return null;
    final sum = vs.fold<double>(0, (a, b) => a + b);
    // A week is one total; a month or six months are the average week in them.
    return _range == TrendRange.week ? sum : sum / vs.length;
  }

  static const _zoneColours = [
    C.refZone1,
    C.refZone2,
    C.refZone3,
    C.refZone4,
    C.refZone5,
  ];

  List<String> _layerNames(TrendMetric m) => switch (m.id) {
    'zones_13' => const ['Zone 1', 'Zone 2', 'Zone 3'],
    'zones_45' => const ['Zone 4', 'Zone 5'],
    'zones_all' => const ['Zone 1', 'Zone 2', 'Zone 3', 'Zone 4', 'Zone 5'],
    'day_stress' ||
    'non_activity_stress' ||
    'sleep_stress' => const ['Low', 'Medium', 'High'],
    _ => const ['REM', 'SWS (Deep)'],
  };

  /// The rows a stacked metric's readout shows, bottom first: every layer on
  /// its own, except all five zones, which read as Zones 1-3 and Zones 4-5
  /// (three stacked figures at most, so the date pager is never pushed down).
  static List<({List<int> layers, String? name})> _layerGroups(TrendMetric m) {
    if (m.id == 'zones_all') {
      return const [
        (layers: [0, 1, 2], name: 'Zones 1-3'),
        (layers: [3, 4], name: 'Zones 4-5'),
      ];
    }
    final n = _layerColours(m).length;
    return [for (var k = 0; k < n; k++) (layers: [k], name: null)];
  }

  static List<Color> _layerColours(TrendMetric m) => switch (m.id) {
    'zones_13' => _zoneColours.sublist(0, 3),
    'zones_45' => _zoneColours.sublist(3, 5),
    'zones_all' => _zoneColours,
    'day_stress' ||
    'non_activity_stress' ||
    'sleep_stress' => const [C.stressLow, C.stressMedium, C.stressHigh],
    // REM under deep, as the layers come.
    _ => const [C.trendRem, C.trendSws],
  };

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final m = _m;
    final isDay = _range == TrendRange.day;
    final daily = _daily ?? const <String, double>{};
    final end = shiftDay(_today, -_back * _win);
    final monthly = _monthlyStyle(m);
    final bars = isDay
        ? const <TrendBar>[]
        : trendBars(m, daily, _range, end, firstDay: _firstDay);

    // The headline: an average, or a total for a weekly metric.
    double? avg, prev, lineAvg;
    var leavesOutToday = false;
    // Under a week's total: how much of the week it stands on.
    String? totalNote;
    if (!isDay) {
      final skipped = trendAverage(
        trendBars(m, daily, _range, end, firstDay: _firstDay, skip: _today),
      );
      lineAvg = skipped ?? trendAverage(bars);
      if (m.weekly) {
        avg = _weeklyTotal(m, daily, end);
        prev = _weeklyTotal(m, daily, shiftDay(end, -_win));
        if (_range == TrendRange.week && avg != null) {
          int days(String last) =>
              trendBars(m, daily, _range, last, firstDay: _firstDay)
                  .where((b) => b.v != null)
                  .length;
          final now = days(end), before = days(shiftDay(end, -_win));
          final today = _back == 0 ? 'Today is still counting.' : null;
          // Two totals only compare when both weeks are whole; a week with
          // days missing reads lower for no other reason.
          if (now < 7 || (prev != null && before < 7)) {
            totalNote = [
              'Data on $now of 7 days'
                  '${prev != null && before < 7 ? ', and $before of 7 the week before' : ''}'
                  ', so the weeks are not compared.',
              ?today,
            ].join(' ');
            prev = null;
          } else {
            totalNote = today;
          }
        }
      } else {
        prev = trendAverage(
          trendBars(
            m,
            daily,
            _range,
            shiftDay(end, -_win),
            firstDay: _firstDay,
          ),
        );
        // Today is left out while it is still being lived; with nothing else
        // to average, today is the average.
        avg = lineAvg;
        leavesOutToday = skipped != null && _back == 0;
      }
    }
    final band =
        isDay || !m.line || _range == TrendRange.sixMonths || bars.isEmpty
        ? null
        : trendTypical(daily, bars.first.from);

    final intra = _intraKey == _intraWant ? _intra : null;
    final intraLoading = isDay && _intraKey != _intraWant;
    // HRV counts only the night's readings; every other metric its whole day.
    final dayValue = intra == null
        ? null
        : m.id == 'hrv'
        ? _sleep?.mean
        : trendDayValue(m, intra);

    final monthBars = monthly ? _monthBars(m, daily, end) : null;
    final sel = isDay || _selected == null
        ? null
        : monthly
        ? monthBars!.barAt(_selected!)
        : _selected! < bars.length
        ? bars[_selected!]
        : null;
    final dayTouched = isDay && intra != null && _selected != null;
    final dayPoint = dayTouched && _selected! < intra.values.length
        ? intra.values[_selected!]
        : null;

    // The layers behind a stacked or paired chart, as bars over the window.
    final layerBars = _layers == null
        ? null
        : [
            for (final lm in _layers!)
              trendBars(m, lm, _range, end, firstDay: _firstDay),
          ];

    String caption;
    String value;
    if (isDay) {
      if (dayTouched) {
        final i = _selected!;
        caption = intra.hourly
            ? '${_clock(i * 60)} – ${_clock((i + 1) * 60 % 1440 == 0 ? 1439 : (i + 1) * 60)}'
            : _clock(i);
        value = trendFormat(m, dayPoint);
      } else {
        caption = m.cumulative || ((intra?.hourly ?? false) && !m.line)
            ? 'Total'
            : 'Average';
        value = trendFormat(m, dayValue);
      }
    } else if (sel != null) {
      caption = _caption(sel, l);
      value = trendFormat(m, sel.v);
    } else {
      caption = m.weekly
          ? (_range == TrendRange.week ? 'Weekly total' : 'Avg. weekly total')
          : stressPartOf(m.id) != null
          ? 'Avg. high stress'
          : 'Average';
      value = m.id == 'vo2max' && avg != null
          ? avg.round().toString()
          : trendFormat(m, avg);
    }

    // Hours vs. needed carries a chip on each of its two figures instead.
    final chip =
        !isDay &&
            m.id != 'vo2max' &&
            m.kind != TrendKind.dual &&
            avg != null &&
            prev != null &&
            !(monthly && _range == TrendRange.sixMonths)
        // Just the change and its triangle ("2%" with ▼): the range pager
        // beside it already names the window, so no "vs. prior week" words.
        ? _DeltaChip(m: m, avg: avg, prev: prev, range: _range)
        : null;

    final labels = [
      for (final r in _ranges)
        switch (r) {
          TrendRange.day => 'D',
          TrendRange.week => 'W',
          TrendRange.month => 'M',
          TrendRange.sixMonths => '6M',
        },
    ];

    final Widget readout;
    // The date (or "Average") over the figure. It takes the page's width:
    // beside the range switch a date was shrunk to fit, down to half size.
    String? head = caption;
    if (!isDay && m.kind == TrendKind.dual && layerBars != null) {
      // Sleep need and sleep achieved, each with its own change.
      double? la(int k, String e) => trendAverage(
        trendBars(m, _layers![k], _range, e, firstDay: _firstDay),
      );
      final i = _selected;
      // Six months reads out the whole month under the finger.
      double? monthOf(int k, int day) {
        final sp = monthBars!.spanOf(day);
        return sp == null
            ? null
            : _mean([
                for (var d = sp.from; d <= sp.to; d++) ?layerBars[k][d].v,
              ]);
      }

      String at(int k) => trendFormat(
        m,
        i != null && i < bars.length
            ? (monthly ? monthOf(k, i) : layerBars[k][i].v)
            : la(k, end),
      );
      Widget? chipFor(int k) {
        if (i != null) return null;
        final a = la(k, end), b = la(k, shiftDay(end, -_win));
        return a == null || b == null
            ? null
            : _DeltaChip(
                m: m,
                avg: a,
                prev: b,
                range: _range,
                higherBetter: true,
              );
      }

      head = i != null && i < bars.length
          ? _caption(monthly ? sel ?? bars[i] : bars[i], l)
          : null;
      readout = _MultiReadout(
        rows: [
          (
            value: at(0),
            unit: '',
            name: 'Avg. need',
            color: C.optimal,
            chip: chipFor(0),
          ),
          (
            value: at(1),
            unit: '',
            name: 'Avg. hours',
            color: C.dialSleep,
            chip: chipFor(1),
          ),
        ],
        asAverage: i == null,
      );
    } else if (!isDay &&
        m.kind == TrendKind.stacked &&
        layerBars != null &&
        layerBars.isNotEmpty &&
        layerBars.first.isNotEmpty &&
        sel != null &&
        _selected! < layerBars.first.length) {
      // The parts a column (or the window) is made of, the top of the stack
      // first, at most three rows: Zone 3 over Zone 2 over Zone 1, or for all
      // five zones the reference's grouping, Zones 4-5 over Zones 1-3.
      final i = _selected!;
      final names = _layerNames(m);
      final colours = _layerColours(m);
      final groups = _layerGroups(m);
      double? valueOf(List<int> ks) {
        double? sum;
        for (final k in ks) {
          final lb = layerBars[k];
          final v = lb[i].v;
          if (v != null) sum = (sum ?? 0) + v;
        }
        return sum;
      }

      head = _caption(sel, l);
      readout = _MultiReadout(
        rows: [
          for (final g in groups.reversed)
            (
              value: m.stackPercent
                  ? (valueOf(g.layers) == null
                      ? '--'
                      : '${valueOf(g.layers)!.round()}')
                  : trendFormat(m, valueOf(g.layers)),
              unit: m.stackPercent ? '%' : m.unit ?? '',
              name: g.name ?? names[g.layers.first],
              color: colours[g.layers[(g.layers.length - 1) ~/ 2]],
              chip: null,
            ),
        ],
        asAverage: false,
      );
    } else {
      readout = ScrubReadout(
        caption: null,
        value: value,
        unit: value == '--' ? null : m.unit,
        unitStyle: F.trendUnit,
        // The chip rides the pager's row, not under the figure: under it the
        // chip wrapped and pushed the pager onto a row of its own.
        under: null,
      );
    }

    // The dial screens' ground: slate at the top falling to near black.
    return Scaffold(
      backgroundColor: DC.bgFoot,
      body: CoachHere(
        topic: _reviewTopic,
        child: PageGround(
        decoration: kDialGround,
        child: SafeArea(
        child: ListView(
          key: ValueKey(m.id),
          controller: _page,
          padding: pad,
          children: [
            const NavBar('Trend View'),
            const SizedBox(height: S.x5 + S.half),
            _MetricPill(
              m: m,
              compare: _compare,
              open: _picking,
              onTap: () {
                setState(() => _picking = !_picking);
                if (!_picking) return;
                // Open on the metric being read, in the middle of the screen.
                WidgetsBinding.instance
                    .addPostFrameCallback((_) => _centrePicked());
              },
            ),
            if (_picking) ...[
              const SizedBox(height: S.x2),
              _Picker(
                currentKey: _pickedRow,
                current: _compare ? null : m,
                onPick: _pick,
                onCompare: () => setState(() {
                  _compare = true;
                  _picking = false;
                }),
                allowed: dashboardMetricsOf(),
              ),
            ] else if (_compare) ...[
              const SizedBox(height: S.x6),
              if (_loader != null)
                CompareMetricsCard(
                  loader: _loader!,
                  today: _today,
                  firstDay: _firstDay,
                  bare: true,
                ),
              const SizedBox(height: S.x8),
              _AboutCard(
                title: 'What is Compare metrics?',
                body: 'Two of your metrics, week by week, each drawn the way '
                    'its own chart draws it. Touch a day on either to read it '
                    'on both, step back through earlier weeks, and tap '
                    'either name to compare another metric.',
              ),
              const SizedBox(height: S.x6),
            ] else ...[
              const SizedBox(height: S.x6 + S.x1 + S.half),
              if (m.absent != null)
                StatusCard(
                  'Not available',
                  m.absent!,
                  fix: '',
                  icon: LucideIcons.circleSlash,
                )
              else ...[
                // The figures on the left, the range switch on the right. The
                // pager sits under the switch, level with the change chip
                // that rides under the figure; with two figures (hours vs.
                // needed) it stays beside them instead.
                ..._header(
                  caption: head,
                  readout: readout,
                  labels: labels,
                  pager: isDay
                      ? _dayName(_dayShown, l)
                      : '${_shortDate(shiftDay(end, -(_win - 1)), l)} - '
                          '${_shortDate(end, l)}, '
                          '${(_dateOf(end).year % 100).toString().padLeft(2, '0')}',
                  chip: chip,
                  chipHidden: sel != null,
                ),
                const SizedBox(height: S.x4),
                Text(
                  _sentence(m, avg, prev, band, dayValue, layerBars, l),
                  style: F.body.copyWith(
                      color: p.ink, height: 1.4, fontWeight: FontWeight.w500),
                ),
                if (band != null)
                  _legend(p, [
                    (
                      label: 'TYPICAL RANGE',
                      color: p.ink.withValues(alpha: .12),
                    ),
                  ], small: true),
                if (isDay && m.id == 'hrv' && _sleep != null)
                  _legend(p, [
                    (label: 'SLEEP', color: C.dialSleep.withValues(alpha: .4)),
                  ], small: true),
                if (!isDay && stressPartOf(m.id) != null)
                  _legend(p, const [
                    (label: 'HIGH', color: C.stressHigh),
                    (label: 'MEDIUM', color: C.stressMedium),
                    (label: 'LOW', color: C.stressLow),
                  ], small: true),
                if (!isDay &&
                    (m.id == 'restorative_hours' || m.id == 'restorative_pct'))
                  _legend(p, const [
                    (label: 'SWS (DEEP)', color: C.trendSws),
                    (label: 'REM', color: C.trendRem),
                  ]),
                if (!isDay &&
                    m.id == 'consistency' &&
                    _range != TrendRange.sixMonths)
                  Padding(
                    padding: const EdgeInsets.only(top: S.x4),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: S.x6,
                            child: CustomPaint(
                              painter: _DashPainter(
                                p.ink.withValues(alpha: .5),
                              ),
                            ),
                          ),
                          const SizedBox(width: S.x3),
                          Text(
                            'Usual bed/waketime',
                            style: F.cap.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: S.x4),
                if (isDay)
                  intraLoading
                      ? const SizedBox(
                          height: S.x16 * 4,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : intra == null
                      ? SizedBox(
                          height: S.x16 * 3,
                          child: Center(
                            child: Text(
                              'Nothing recorded for this day.',
                              style: F.cap.copyWith(color: p.ink3),
                            ),
                          ),
                        )
                      : _Bleed(child: _dayChart(m, intra))
                else if (_daily == null)
                  const SizedBox(
                    height: S.x16 * 4,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  _Bleed(child: _chartFor(m, bars, layerBars, lineAvg, band, l)),
                if (leavesOutToday || totalNote != null) ...[
                  const SizedBox(height: S.x4),
                  Row(
                    children: [
                      Icon(LucideIcons.info, size: I.sm, color: p.ink3),
                      const SizedBox(width: S.x3),
                      Expanded(
                        child: Text(
                          totalNote ??
                              'Average does not include today (${_shortDate(_today, l)})',
                          style: F.trendNote.copyWith(color: p.ink3),
                        ),
                      ),
                    ],
                  ),
                ],
                if (m.id == 'strain' && !isDay && _daily != null) ...[
                  const SizedBox(height: S.x8),
                  _StrainBreakdown(bars: bars),
                ],
                if (!isDay &&
                    layerBars != null &&
                    m.kind == TrendKind.stacked &&
                    m.id != 'restorative_hours' &&
                    m.id != 'restorative_pct' &&
                    stressPartOf(m.id) == null) ...[
                  const SizedBox(height: S.x4),
                  Row(
                    children: [
                      Icon(LucideIcons.info, size: I.sm, color: p.ink3),
                      const SizedBox(width: S.x3),
                      Expanded(
                        child: Text(
                          'Zone time is derived from your heart rate.',
                          style: F.trendNote.copyWith(color: p.ink3),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.x6),
                  _ZoneBreakdown(
                    title: _range == TrendRange.week
                        ? 'WEEKLY TOTAL'
                        : 'AVG. WEEKLY TOTAL',
                    names: _layerNames(m),
                    colours: _layerColours(m),
                    minutes: [
                      for (final lb in layerBars)
                        _range == TrendRange.week
                            ? lb.fold<double>(0, (a, b) => a + (b.v ?? 0))
                            : _mean([for (final b in lb) ?b.v]) ?? 0,
                    ],
                  ),
                ],
                // Where the VO₂ max figure came from, and a lab result to anchor it.
                if (m.id == 'vo2max' && _loader != null) ...[
                  const SizedBox(height: S.x6),
                  _CardioLevel(loader: _loader!, refresh: _vo2Key),
                  const SizedBox(height: S.x3),
                  _Vo2Panel(loader: _loader!, onLab: _vo2Changed),
                ],
                // The band's own motion estimate, behind a small button: a
                // second opinion on the count, never mixed into it. Not on a
                // WHOOP 4, whose wrist motion it read far too high.
                if (m.id == 'steps' && !_whoop4(context)) ...[
                  const SizedBox(height: S.x5),
                  BandMotionSteps(
                    day: _dayShown,
                    dayName: _dayName(_dayShown, l),
                  ),
                ],
                // What the figure is, in a few plain sentences.
                if (trendAbout(m.id) != null) ...[
                  const SizedBox(height: S.x8),
                  _AboutCard(
                    title: 'What is ${_aboutName(m)}?',
                    body: trendAbout(m.id)!,
                  ),
                  const SizedBox(height: S.x6),
                ],
              ],
            ],
          ],
        ),
      ),
      ),
      ),
    );
  }

  static bool _whoop4(BuildContext c) {
    try {
      final app = c.read<AppState>();
      return (app.device.generation ?? app.paired?.generation) == 'gen4';
    } catch (_) {
      return false; // a test with no band
    }
  }

  /// The readout row and the window pager under it. Rows of figures, each with
  /// its own chip, keep the pager in the right column; otherwise the chip and
  /// the pager share a row of their own.
  List<Widget> _header({
    required String? caption,
    required Widget readout,
    required List<String> labels,
    required String pager,
    required Widget? chip,
    required bool chipHidden,
  }) {
    final segments = RangeSegments(
      labels,
      _ranges.indexOf(_range),
      (i) => _setRange(_ranges[i]),
      // Its own width: the column is wider than the switch, for the pager.
      width: S.x16 * 3.4 - S.x2,
      height: S.x10 + S.half / 2,
      labelStyle: F.trendSwitch,
    );
    final pagerRow = WindowPager(
      pager,
      tracking: 1.1,
      onEarlier: () => _stepBack(1),
      onLater: _back == 0 ? null : () => _stepBack(-1),
    );
    // Wide enough for "JUN 27 - DEC 23, 26" on a 393 pt phone.
    const side = S.x16 * 3.6;
    final p = P.of(context);
    // The line is held even with no date (hours vs. needed at rest), so the
    // chart never moves under the finger.
    final date = Padding(
      padding: const EdgeInsets.only(bottom: S.x2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(caption?.toUpperCase() ?? ' ',
            style: F.num(F.trendCaption).copyWith(color: p.ink2)),
      ),
    );
    // One child, whichever layout: the page's children keep their places, so
    // the chart under it is not rebuilt (and its touch lost) when a column's
    // split replaces the total.
    if (readout is _MultiReadout || chip == null) {
      return [
        Column(children: [
          date,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: readout),
              const SizedBox(width: S.x3),
              SizedBox(
                width: side,
                child: Padding(
                  padding: const EdgeInsets.only(right: S.x2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      segments,
                      const SizedBox(height: S.x2),
                      pagerRow,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ]),
      ];
    }
    return [
      Column(children: [
      date,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: readout),
          const SizedBox(width: S.x3),
          SizedBox(
            width: side,
            child: Padding(
              padding: const EdgeInsets.only(right: S.x2),
              child: Align(alignment: Alignment.centerRight, child: segments),
            ),
          ),
        ],
      ),
      Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              // Kept in place (only hidden) while a night is touched, so the
              // chart never moves under the finger.
              child: Visibility(
                visible: !chipHidden,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: FittedBox(fit: BoxFit.scaleDown, child: chip),
              ),
            ),
          ),
          const SizedBox(width: S.x3),
          SizedBox(
            width: side,
            child: Padding(
              padding: const EdgeInsets.only(right: S.x2),
              child: Align(alignment: Alignment.centerRight, child: pagerRow),
            ),
          ),
        ],
      ),
      ]),
    ];
  }

  /// What the coach is told about the chart on screen: the metric, the window
  /// and the days' values in it. Null while there is nothing to read.
  ReviewTopic? _reviewTopic() {
    final daily = _daily;
    if (_compare || daily == null) return null;
    final end = shiftDay(_today, -_back * _win);
    final values = <(String, double)>[
      for (var i = _win - 1; i >= 0; i--)
        if (daily[shiftDay(end, -i)] case final v?) (shiftDay(end, -i), v),
    ];
    if (values.isEmpty) return null;
    final nums = [for (final (_, v) in values) v];
    final mean = nums.reduce((a, b) => a + b) / nums.length;
    String f(double v) => v.toStringAsFixed(v.abs() >= 100 ? 0 : 1);
    final unit = _m.unit == null ? '' : ' ${_m.unit}';
    final window = switch (_range) {
      TrendRange.day => 'one day',
      TrendRange.week => 'the last 7 days',
      TrendRange.month => 'the last 30 days',
      TrendRange.sixMonths => 'the last 6 months',
    };
    final lines = <String>[
      'Chart: ${_m.title}, over $window ending $end',
      'Days with a value: ${values.length} of $_win',
      'Average: ${f(mean)}$unit',
      'Lowest: ${f(nums.reduce(math.min))}$unit',
      'Highest: ${f(nums.reduce(math.max))}$unit',
      // The days themselves, up to a month of them.
      if (values.length <= 31)
        'By day: ${[for (final (d, v) in values) '$d ${f(v)}'].join(', ')}',
    ];
    return ReviewTopic(
      key: 'trend:${_m.id}:${_range.name}:$end',
      title: '${_m.title} review',
      question: 'What do you make of my ${_m.title.toLowerCase()}?',
      facts: lines.join('\n'),
    );
  }

  /// [small]: left-aligned small squares and tracked caps, as the stress
  /// trend's reference draws its key.
  Widget _legend(P p, List<({String label, Color color})> items,
          {bool small = false}) =>
      Padding(
    padding: const EdgeInsets.only(top: S.x5),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, it) in items.indexed) ...[
            if (i > 0) SizedBox(width: small ? S.x4 : S.x5),
            Container(
              width: small ? S.x2 + S.half / 2 : S.x4,
              height: small ? S.x2 + S.half / 2 : S.x4,
              decoration: BoxDecoration(
                  color: it.color,
                  borderRadius: small ? null : R.rSm),
            ),
            SizedBox(width: small ? S.x2 : S.x3),
            Text(it.label,
                style: small
                    ? F.over.copyWith(color: p.ink, letterSpacing: 1.5)
                    : F.caps.copyWith(color: p.ink)),
          ],
        ],
      ),
    ),
  );

  static const _lineBlue = C.dialStrain;

  static Color _colorOf(TrendMetric m) => m.line
      ? _lineBlue
      : switch (m.group) {
          TrendGroup.strain => C.dialStrain,
          TrendGroup.recovery => C.optimal,
          TrendGroup.sleep => C.dialSleep,
        };

  /// Where the labels go along the minutes of a zoomed day: the finest round
  /// step that leaves about five of them.
  static int _clockStep(int span) {
    for (final step in const [360, 240, 180, 120, 60, 30, 15, 10, 5, 2]) {
      if (span / step >= 3.2) return step;
    }
    return 1;
  }

  /// A day's own shape: a line per minute (which two fingers zoom), a line
  /// through the hours, or bars per hour.
  Widget _dayChart(TrendMetric m, TrendIntra intra) {
    if (intra.hourly) {
      final vs = [for (final v in intra.values) ?v];
      final axis = _axisFor(m, vs, line: m.line);
      final xs = [for (var h = 0; h < 24; h++) h % 6 == 0 ? '$h' : ''];
      if (m.line) {
        return ScrubLine(
          values: intra.values,
          xLabels: xs,
          lo: axis.lo,
          hi: axis.hi,
          ticks: axis.ticks,
          tickText: (t) => _tickText(m, t),
          avg: m.id == 'hrv' ? _sleep?.mean : trendDayValue(m, intra),
          color: _colorOf(m),
          markers: false,
          smooth: true,
          gap: 3,
          height: _chartHeight,
          // The night, shaded: the part of the day that is counted.
          paintUnder: m.id == 'hrv' && _sleep != null
              ? (canvas, plot, xOf, yOf) {
                  final s = _sleep!;
                  canvas.drawRRect(
                    RRect.fromRectAndRadius(
                      Rect.fromLTRB(
                        plot.left + plot.width * s.from / 1440,
                        plot.top,
                        plot.left + plot.width * s.to / 1440,
                        plot.bottom,
                      ),
                      const Radius.circular(R.sm),
                    ),
                    Paint()..color = C.dialSleep.withValues(alpha: .16),
                  );
                }
              : null,
          // A small dot on each hour that has a value, so the hours read as
          // readings and not as one continuous trace.
          paintOver: (canvas, plot, xOf, yOf) {
            for (var h = 0; h < 24; h++) {
              final v = intra.values[h];
              if (v == null) continue;
              canvas.drawCircle(
                Offset(xOf(h), yOf(v)),
                3,
                Paint()..color = _colorOf(m),
              );
            }
          },
          onScrub: (i) => setState(() => _selected = i),
        );
      }
      return ScrubColumns(
        values: intra.values,
        xLabels: xs,
        lo: axis.lo,
        hi: axis.hi,
        ticks: axis.ticks,
        tickText: (t) => _tickText(m, t),
        color: _colorOf(m),
        height: _chartHeight,
        onScrub: (i) => setState(() => _selected = i),
      );
    }
    final from = _zoomFrom.floor().clamp(0, 1439),
        to = _zoomTo.ceil().clamp(from + 2, 1440);
    final window = intra.values.sublist(from, to);
    final seen = [for (final v in window) ?v];
    // The axis follows what is on screen, so zooming in re-scales it.
    final axis = _axisFor(
      m,
      seen.isEmpty ? [for (final v in intra.values) ?v] : seen,
      line: true,
    );
    final step = _clockStep(to - from);
    final marks = {
      for (final m in const [0, 360, 720, 1080]) m: formatAxisClock(m),
      1439: formatAxisClock(1440),
    };
    final mean = m.cumulative ? null : trendDayValue(m, intra);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Always as tall as the button, so the chart does not jump when it
        // appears under a pinch.
        SizedBox(
          height: S.tap,
          child: Align(
            alignment: Alignment.centerRight,
            child: _zoomed
                ? TextAction(
                    'Reset zoom',
                    () => setState(_resetZoom),
                    icon: LucideIcons.zoomOut,
                  )
                : null,
          ),
        ),
        ScrubLine(
          values: window,
          xLabels: [
            for (var i = 0; i < window.length; i++)
              _zoomed
                  ? ((from + i) % step == 0 ? formatAxisClock(from + i) : '')
                  : marks[i] ?? '',
          ],
          lo: axis.lo,
          hi: axis.hi,
          ticks: axis.ticks,
          tickText: (t) => _tickText(m, t),
          avg: mean,
          color: _colorOf(m),
          markers: false,
          slots: false,
          gap: 25,
          // Strain is the day's running total: a heavier trace than a reading.
          stroke: m.cumulative ? 2.5 : null,
          height: _chartHeight,
          onScrub: (i) =>
              setState(() => _selected = i == null ? null : from + i),
          onPinch: _pinch,
        ),
      ],
    );
  }

  /// The chart, with the cycle overlay's phase strip under a daily range.
  Widget _chartFor(
    TrendMetric m,
    List<TrendBar> bars,
    List<List<TrendBar>>? layerBars,
    double? avg,
    ({double lo, double hi})? band,
    AppLocalizations? l,
  ) {
    final chart = _chartOnly(m, bars, layerBars, avg, band, l);
    final daily = _range == TrendRange.week || _range == TrendRange.month;
    if (!daily || _monthlyStyle(m) || !cycleOverlayOn()) return chart;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      chart,
      CyclePhaseStrip(days: [for (final b in bars) b.to]),
    ]);
  }

  Widget _chartOnly(
    TrendMetric m,
    List<TrendBar> bars,
    List<List<TrendBar>>? layerBars,
    double? avg,
    ({double lo, double hi})? band,
    AppLocalizations? l,
  ) {
    if (_monthlyStyle(m)) return _monthsChart(m, l);
    switch (m.kind) {
      case TrendKind.floating:
        return _floatingChart(m, bars, l);
      case TrendKind.dual:
        if (layerBars != null && layerBars.length == 2) {
          return _dualChart(m, bars, layerBars, l);
        }
        return _chart(m, bars, avg, band, l);
      case TrendKind.stacked:
        if (layerBars != null) return _stackedChart(m, bars, layerBars, avg, l);
        return _chart(m, bars, avg, band, l);
      case TrendKind.columns:
        return _chart(m, bars, avg, band, l);
    }
  }

  Widget _chart(
    TrendMetric m,
    List<TrendBar> bars,
    double? avg,
    ({double lo, double hi})? band,
    AppLocalizations? l,
  ) {
    final vs = [for (final b in bars) ?b.v];
    final axis = _axisFor(m, [
      ...vs,
      if (band != null) ...[band.lo, band.hi],
    ], line: m.line);
    final color = _colorOf(m);
    final week = _range == TrendRange.week;
    final xs = [for (var i = 0; i < bars.length; i++) _xLabel(i, bars, l)];
    if (m.id == 'vo2max' && _range == TrendRange.month && bars.isNotEmpty) {
      return _vo2Weekly(m, bars, xs, band);
    }
    if (m.line) {
      return ScrubLine(
        values: [for (final b in bars) b.v],
        xLabels: xs,
        valueLabels: week
            ? [for (final b in bars) b.v == null ? '' : trendFormat(m, b.v)]
            : const [],
        lo: axis.lo,
        hi: axis.hi,
        ticks: axis.ticks,
        tickText: (t) => _tickText(m, t),
        // A single line carries no average line (its figure is above it).
        band: band,
        color: color,
        markers: week,
        sparse: m.sparse,
        // Every line view ends on a ring and its figure, the latest day.
        lastLabel: () {
          final real = [for (final b in bars) ?b.v];
          return real.isEmpty ? null : trendFormat(m, real.last);
        }(),
        gap: 1,
        height: _chartHeight,
        onScrub: (i) => setState(() => _selected = i),
      );
    }
    return ScrubColumns(
      values: [for (final b in bars) b.v],
      xLabels: xs,
      // A week's values sit over its bars; a month is too many to label.
      valueLabels: week
          ? [for (final b in bars) b.v == null ? '' : trendFormat(m, b.v)]
          : const [],
      lo: axis.lo,
      hi: axis.hi,
      ticks: axis.ticks,
      tickText: (t) => _tickText(m, t),
      // The dashed average is the month's: a week and six months have none.
      avg: _range == TrendRange.month ? avg : null,
      marks: _monthMarks(m, bars, [for (final b in bars) b.v]),
      ghost: _range == TrendRange.sixMonths,
      color: color,
      colorOf: m.id == 'recovery' ? (i, v) => trendRecoveryColor(v) : null,
      height: _chartHeight,
      onScrub: (i) => setState(() => _selected = i),
    );
  }

  /// VO₂ max on a month: its estimate moves weekly, so the line is the weekly
  /// readings, a ring and a figure on each, not a flat run of days. The day
  /// still being lived is left out, as the average leaves it out.
  Widget _vo2Weekly(
    TrendMetric m,
    List<TrendBar> bars,
    List<String> xs,
    ({double lo, double hi})? band,
  ) {
    final n = bars.length;
    bool keep(int i) => (n - 1 - i) % 7 == 0 && !(i == n - 1 && _back == 0);
    final values = [for (var i = 0; i < n; i++) keep(i) ? bars[i].v : null];
    final vs = [for (final v in values) ?v];
    // Round numbers four apart with the readings in the middle of them.
    var lo = 0.0, hi = 4.0;
    if (vs.isNotEmpty) {
      final mid = ((vs.reduce(math.min) + vs.reduce(math.max)) / 2).round();
      final half = math.max(
        8.0,
        ((vs.reduce(math.max) - vs.reduce(math.min)) / 2 / 4).ceil() * 4 + 4.0,
      );
      lo = mid - half;
      hi = mid + half;
    }
    return ScrubLine(
      values: values,
      xLabels: xs,
      valueLabels: [
        for (final v in values) v == null ? '' : v.round().toString(),
      ],
      lo: lo,
      hi: hi,
      ticks: [for (var t = lo; t <= hi; t += 4) t],
      tickText: (t) => t.round().toString(),
      color: _colorOf(m),
      markers: true,
      height: _chartHeight,
      onScrub: (i) => setState(() => _selected = i),
    );
  }

  /// On six months, a white line at each month's average over the weekly
  /// columns it spans, the figure on it. Empty on any other range.
  List<ColumnMark> _monthMarks(
    TrendMetric m,
    List<TrendBar> bars,
    List<double?> totals,
  ) {
    if (_range != TrendRange.sixMonths) return const [];
    final spans = <({int from, int to, double v})>[];
    var from = 0;
    for (var i = 1; i <= bars.length; i++) {
      if (i < bars.length &&
          _dateOf(bars[i].to).month == _dateOf(bars[i - 1].to).month) {
        continue;
      }
      final avg = _mean([for (var k = from; k < i; k++) ?totals[k]]);
      // A sliver of a month (the window's first or last days) is not a month's
      // average: it gets no line.
      final sliver = (i - from) * 4 < bars.length / 6;
      if (avg != null && !sliver) spans.add((from: from, to: i - 1, v: avg));
      from = i;
    }
    // The newest month wears its change on the one before it.
    String? note;
    Color? tone;
    if (spans.length >= 2 && spans[spans.length - 2].v != 0) {
      final pct =
          ((spans.last.v - spans[spans.length - 2].v) /
                  spans[spans.length - 2].v.abs() *
                  100)
              .round();
      if (pct != 0) {
        note = '${pct > 0 ? '+' : '-'}${pct.abs()}%';
        final good = m.higherBetter;
        tone = good == null
            ? null
            : ((pct > 0) == good ? C.optimal : C.strainDown);
      }
    }
    return [
      for (final (k, sp) in spans.indexed)
        (
          from: sp.from,
          to: sp.to,
          v: sp.v,
          text: trendFormat(m, sp.v),
          note: k == spans.length - 1 ? note : null,
          tone: k == spans.length - 1 ? tone : null,
        ),
    ];
  }

  Widget _stackedChart(
    TrendMetric m,
    List<TrendBar> bars,
    List<List<TrendBar>> layerBars,
    double? avg,
    AppLocalizations? l,
  ) => stackedChart(
    m,
    layerBars,
    xs: [for (var i = 0; i < bars.length; i++) _xLabel(i, bars, l)],
    week: _range == TrendRange.week,
    avg: _range == TrendRange.month ? avg : null,
    ink: P.of(context).ink,
    marks: (totals) => _monthMarks(m, bars, totals),
    onScrub: (i) => setState(() => _selected = i),
  );

  /// Columns stacked from the layers, each in its own colour. Shared with
  /// Home's expanded card ([ExpandedTrendCard]).
  static Widget stackedChart(
    TrendMetric m,
    List<List<TrendBar>> layerBars, {
    required List<String> xs,
    required bool week,
    required double? avg,
    required Color ink,
    required ValueChanged<int?> onScrub,
    List<ColumnMark> Function(List<double?> totals)? marks,
    int? highlight,
    double height = _chartHeight,
  }) {
    final n = xs.length;
    final stacks = <List<double>?>[];
    final totals = <double?>[];
    for (var i = 0; i < n; i++) {
      final parts = [for (final lb in layerBars) lb[i].v];
      var ps = [for (final v in parts) v != null && v.isFinite ? v : 0.0];
      final sum = ps.fold<double>(0, (a, b) => a + b);
      if (parts.every((v) => v == null) || sum <= 0) {
        stacks.add(null);
        totals.add(null);
      } else {
        // Shares are a whole: each column is exactly 100 %, never over the
        // top line, whatever rounding or a layer missing a day left behind.
        if (m.stackPercent) ps = [for (final v in ps) v / sum * 100];
        stacks.add(ps);
        totals.add(ps.fold<double>(0, (a, b) => a + b));
      }
    }
    // Shares of a whole sit on a fixed 0–100 % scale, in quarters, with no
    // figure over the columns (each is 100 %) and no average line (the
    // average is the headline's hours, not a share).
    final pct = m.stackPercent;
    final axis = pct
        ? (lo: 0.0, hi: 100.0, ticks: const [0.0, 25.0, 50.0, 75.0, 100.0])
        : trendAxis(m, [for (final t in totals) ?t], line: false);
    return ScrubColumns(
      values: totals,
      stacks: stacks,
      segmentColors: _layerColours(m),
      xLabels: xs,
      valueLabels: week && !pct
          ? [for (final t in totals) t == null ? '' : trendFormat(m, t)]
          : const [],
      lo: axis.lo,
      hi: axis.hi,
      ticks: axis.ticks,
      tickText: pct ? (t) => '${t.round()}%' : (t) => _tickText(m, t),
      avg: pct ? null : avg,
      marks: pct ? const [] : marks?.call(totals) ?? const [],
      ghost: !pct && (marks?.call(totals).isNotEmpty ?? false),
      barFill: pct && n > 8 ? .84 : null,
      highlight: highlight,
      labelColor: ink,
      color: _colorOf(m),
      height: height,
      onScrub: onScrub,
    );
  }

  Widget _dualChart(
    TrendMetric m,
    List<TrendBar> bars,
    List<List<TrendBar>> layerBars,
    AppLocalizations? l,
  ) => dualChart(
    m,
    layerBars,
    xs: [for (var i = 0; i < bars.length; i++) _xLabel(i, bars, l)],
    week: _range == TrendRange.week,
    onScrub: (i) => setState(() => _selected = i),
    avgs: _range == TrendRange.month
        ? [for (final lb in layerBars) trendAverage(lb)]
        : null,
    selected: _selected,
  );

  /// Sleep need and sleep achieved, two lines on one scale from zero.
  static Widget dualChart(
    TrendMetric m,
    List<List<TrendBar>> layerBars, {
    required List<String> xs,
    required bool week,
    required ValueChanged<int?> onScrub,
    double height = _chartHeight,
    List<double?>? avgs,
    int? selected,
  }) {
    final a = [for (final b in layerBars[0]) b.v];
    final b2 = [for (final b in layerBars[1]) b.v];
    // Hours on a scale of their own: 0 3 6 9 12, as plain numbers.
    final top = [...a, ...b2].fold<double>(0, (x, v) => math.max(x, v ?? 0));
    final hiMin = math.max(720.0, (top / 180).ceil() * 180.0);
    final axis = (
      lo: 0.0,
      hi: hiMin,
      ticks: [for (var t = 0.0; t <= hiMin; t += 180) t],
    );
    String lab(double? v) => v == null ? '' : trendFormat(m, v);
    final pair = ScrubPair(
      a: a,
      b: b2,
      aLabels: week ? [for (final v in a) lab(v)] : const [],
      bLabels: week ? [for (final v in b2) lab(v)] : const [],
      xLabels: xs,
      lo: axis.lo,
      hi: axis.hi,
      ticks: axis.ticks,
      tickText: (t) => '${(t / 60).round()}',
      colorA: C.optimal,
      colorB: C.dialSleep,
      markers: week,
      height: height,
      onScrub: onScrub,
    );
    // Each line's average on a tag of its own colour, and the touched night's
    // two points picked out in full (the lines themselves are drawn by the
    // pair).
    return Stack(
      children: [
        pair,
        Positioned.fill(
          child: IgnorePointer(
            child: Builder(
              builder: (c) => CustomPaint(
                painter: _PairOverlay(
                  p: P.of(c),
                  a: a,
                  b: b2,
                  avgA: avgs?[0],
                  avgB: avgs?[1],
                  colorA: C.optimal,
                  colorB: C.dialSleep,
                  lo: axis.lo,
                  hi: axis.hi,
                  selected: selected,
                  inset: EdgeInsets.fromLTRB(
                      pair.gutter, S.x8, 0, S.x8),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }


  /// Six months of a daily figure, shown a month at a time: the days faint in
  /// the background, and a white line at each month's average.
  bool _monthlyStyle(TrendMetric m) =>
      _range == TrendRange.sixMonths &&
      m.absent == null &&
      (m.kind == TrendKind.floating ||
          m.kind == TrendKind.dual ||
          (m.kind == TrendKind.columns && !m.weekly));

  _MonthBars _monthBars(TrendMetric m, Map<String, double> daily, String end) {
    final days = [for (var i = 179; i >= 0; i--) shiftDay(end, -i)];
    final spans = <({int from, int to})>[];
    var start = 0;
    for (var i = 1; i <= days.length; i++) {
      if (i == days.length ||
          _dateOf(days[i]).month != _dateOf(days[i - 1]).month) {
        spans.add((from: start, to: i - 1));
        start = i;
      }
    }
    // Today is still being lived: it is left out of an average.
    final avgs = [
      for (final sp in spans)
        _mean([
          for (var i = sp.from; i <= sp.to; i++)
            if (days[i] != _today) ?daily[days[i]],
        ]),
    ];
    return _MonthBars(days, spans, avgs);
  }

  /// Sleep need and hours slept over six months: both daily lines faint, and a
  /// short line at each month's average of each, the need in its green, the
  /// hours in the sleep colour.
  Widget _dualMonths(TrendMetric m, _MonthBars md, AppLocalizations? l) {
    final need = [for (final d in md.days) _layers![0][d]];
    final got = [for (final d in md.days) _layers![1][d]];
    final marks = <MonthMark>[];
    for (final sp in md.spans) {
      double? avg(List<double?> vs) =>
          _mean([for (var i = sp.from; i <= sp.to; i++) ?vs[i]]);
      final a = avg(need), b = avg(got);
      marks.add(
        MonthMark(
          from: sp.from,
          to: sp.to,
          label: monthShortName(_dateOf(md.days[sp.from]).month, l),
          value: a,
          text: a == null ? '' : trendFormat(m, a),
          value2: b,
          text2: b == null ? '' : trendFormat(m, b),
          lineColor: C.optimal,
          lineColor2: C.dialSleep,
        ),
      );
    }
    final top = [...need, ...got].fold<double>(0, (x, v) => math.max(x, v ?? 0));
    final hiMin = math.max(720.0, (top / 180).ceil() * 180.0);
    return ScrubMonths(
      days: need,
      days2: got,
      color: C.optimal,
      color2: C.dialSleep,
      months: marks,
      lo: 0,
      hi: hiMin,
      ticks: [for (var t = 0.0; t <= hiMin; t += 180) t],
      tickText: (t) => '${(t / 60).round()}',
      height: _chartHeight,
      describe: (i) => _longDate(md.days[i], l),
      onScrub: (i) => setState(() => _selected = i),
    );
  }

  Widget _monthsChart(TrendMetric m, AppLocalizations? l) {
    final daily = _daily ?? const <String, double>{};
    final end = shiftDay(_today, -_back * _win);
    final md = _monthBars(m, daily, end);
    final floating = m.kind == TrendKind.floating;
    final nights = _spans ?? const <String, ({double bed, double wake})>{};
    if (m.kind == TrendKind.dual && _layers != null && _layers!.length == 2) {
      return _dualMonths(m, md, l);
    }

    // The newest month with a figure wears the change on the one before it.
    int? last, before;
    for (var k = md.avgs.length - 1; k >= 0; k--) {
      if (md.avgs[k] == null) continue;
      if (last == null) {
        last = k;
      } else {
        before = k;
        break;
      }
    }
    String? note;
    Color? tone;
    if (last != null && before != null && md.avgs[before]! != 0) {
      final pct =
          ((md.avgs[last]! - md.avgs[before]!) / md.avgs[before]!.abs() * 100)
              .round();
      if (pct != 0) {
        note = '${pct > 0 ? '+' : '-'}${pct.abs()}%';
        final good = m.higherBetter;
        tone = good == null
            ? null
            : ((pct > 0) == good ? C.optimal : C.strainDown);
      }
    }

    String name(int from) => monthShortName(_dateOf(md.days[from]).month, l);
    final marks = <MonthMark>[];
    for (var k = 0; k < md.spans.length; k++) {
      final sp = md.spans[k];
      final isLast = k == last;
      if (floating) {
        final ns = [for (var i = sp.from; i <= sp.to; i++) ?nights[md.days[i]]];
        if (ns.isEmpty) {
          marks.add(MonthMark(from: sp.from, to: sp.to, label: name(sp.from)));
          continue;
        }
        final bed = ns.fold<double>(0, (a, n) => a + n.bed) / ns.length;
        final wake = ns.fold<double>(0, (a, n) => a + n.wake) / ns.length;
        marks.add(
          MonthMark(
            from: sp.from,
            to: sp.to,
            label: name(sp.from),
            value: bed,
            text: _clockAfterNoon(bed),
            value2: wake,
            text2: _clockAfterNoon(wake),
          ),
        );
      } else {
        final v = md.avgs[k];
        marks.add(
          MonthMark(
            from: sp.from,
            to: sp.to,
            label: name(sp.from),
            value: v,
            text: v == null ? '' : trendFormat(m, v),
            note: isLast ? note : null,
            tone: isLast ? tone : null,
          ),
        );
      }
    }

    final color = _colorOf(m);
    final dayVals = [for (final d in md.days) daily[d]];
    String describe(int i) => _longDate(md.days[i], l);
    if (floating) {
      final ranges = [
        for (final d in md.days)
          nights[d] == null
              ? null
              : (from: nights[d]!.bed, to: nights[d]!.wake),
      ];
      final axis = _clockAxis(ranges);
      return ScrubMonths(
        days: dayVals,
        spans: ranges,
        months: marks,
        lo: axis.lo,
        hi: axis.hi,
        ticks: axis.ticks,
        tickText: _clockAfterNoon,
        down: true,
        color: color,
        height: S.x16 * 4 + S.x16,
        describe: describe,
        onScrub: (i) => setState(() => _selected = i),
      );
    }
    final axis = _axisFor(m, [
      for (final v in dayVals) ?v,
      for (final v in md.avgs) ?v,
    ], line: m.line);
    return ScrubMonths(
      days: dayVals,
      months: marks,
      sparse: m.sparse,
      lo: axis.lo,
      hi: axis.hi,
      ticks: axis.ticks,
      tickText: (t) => _tickText(m, t),
      color: color,
      height: _chartHeight,
      describe: describe,
      onScrub: (i) => setState(() => _selected = i),
    );
  }

  /// A clock on a four-hour grid from 19:00, grown to hold every night with
  /// room for the times written over and under its bar: 19:00 at the top,
  /// 11:00 at the bottom as a week usually sits, and further out when it
  /// does not.
  static ({double lo, double hi, List<double> ticks}) _clockAxis(
    Iterable<({double from, double to})?> ranges,
  ) {
    const grid = 420.0, step = 240.0, room = 90.0;
    var lo = grid, hi = grid + step * 4;
    for (final r in ranges) {
      if (r == null) continue;
      while (r.from < lo + room) {
        lo -= step;
      }
      while (r.to > hi - room) {
        hi += step;
      }
    }
    return (
      lo: lo,
      hi: hi,
      ticks: [for (var t = lo; t <= hi + 1; t += step) t],
    );
  }

  Widget _floatingChart(
    TrendMetric m,
    List<TrendBar> bars,
    AppLocalizations? l,
  ) => floatingChart(
    m,
    bars,
    _spans ?? const {},
    xs: [for (var i = 0; i < bars.length; i++) _xLabel(i, bars, l)],
    week: _range == TrendRange.week,
    onScrub: (i) => setState(() => _selected = i),
  );

  /// Each night as a bar floating from bed to wake, on a clock.
  static Widget floatingChart(
    TrendMetric m,
    List<TrendBar> bars,
    Map<String, ({double bed, double wake})> spans, {
    required List<String> xs,
    required bool week,
    required ValueChanged<int?> onScrub,
    double height = S.x16 * 4 + S.x16,
  }) {
    final n = bars.length;
    ({double from, double to})? rangeOf(TrendBar b) {
      final days = <({double bed, double wake})>[];
      var d = b.from;
      while (d.compareTo(b.to) <= 0) {
        final s = spans[d];
        if (s != null) days.add(s);
        d = shiftDay(d, 1);
      }
      if (days.isEmpty) return null;
      final bed = days.fold<double>(0, (a, s) => a + s.bed) / days.length;
      final wake = days.fold<double>(0, (a, s) => a + s.wake) / days.length;
      return (from: bed, to: wake);
    }

    final ranges = [for (final b in bars) rangeOf(b)];
    // Usual: the mean of the seven nights before each, when there are three.
    List<({double bed, double wake})?>? usual;
    if (m.id == 'consistency') {
      usual = [
        for (final b in bars)
          () {
            final prior = <({double bed, double wake})>[
              for (var k = 1; k <= 7; k++) ?spans[shiftDay(b.to, -k)],
            ];
            if (prior.length < 3) return null;
            return (
              bed: prior.fold<double>(0, (a, s) => a + s.bed) / prior.length,
              wake: prior.fold<double>(0, (a, s) => a + s.wake) / prior.length,
            );
          }(),
      ];
    }
    final axis = _clockAxis(ranges);
    final consistency = m.id == 'consistency';
    // A month names its average bed and wake times on the axis.
    final seen = [for (final r in ranges) ?r];
    final tags = week || seen.isEmpty
        ? const <({double at, String text})>[]
        : [
            for (final t in [
              seen.fold<double>(0, (a, r) => a + r.from) / seen.length,
              seen.fold<double>(0, (a, r) => a + r.to) / seen.length,
            ])
              (at: t, text: _clockAfterNoon(t)),
          ];
    return ScrubRanges(
      ranges: ranges,
      xLabels: xs,
      lo: axis.lo,
      hi: axis.hi,
      ticks: axis.ticks,
      tickText: _clockAfterNoon,
      timeText: _clockAfterNoon,
      color: C.dialSleep,
      emphasis: consistency ? n - 1 : null,
      labelAll: !consistency && week,
      usual: usual,
      tags: tags,
      height: height,
      onScrub: onScrub,
    );
  }

  static String _short(TrendMetric m) => switch (m.id) {
    'hrv' => 'HRV',
    'resting_hr' => 'resting heart rate',
    'resp_rate' => 'respiratory rate',
    'steps' => 'steps',
    'avg_hr' => 'heart rate',
    'vo2max' => 'VO₂ max',
    _ => m.title.toLowerCase(),
  };

  /// What the figure is, in a clause: "your total time in HR zones 1-3".
  static String _total(TrendMetric m) => switch (m.id) {
    'zones_13' => 'time in HR zones 1-3',
    'zones_45' => 'time in HR zones 4-5',
    'zones_all' => 'time in HR zones',
    'strength_time' => 'strength activity time',
    'volume_load' => 'volume load',
    _ => m.title.toLowerCase(),
  };

  String _sentence(
    TrendMetric m,
    double? avg,
    double? prev,
    ({double lo, double hi})? band,
    double? dayValue,
    List<List<TrendBar>>? layerBars,
    AppLocalizations? l,
  ) {
    if (_range == TrendRange.day) {
      if (dayValue == null) {
        return m.id == 'hrv'
            ? 'No heart rate variability from a night\'s sleep for this day.'
            : 'No ${m.title.toLowerCase()} recorded for this day.';
      }
      final when = _dayShown == _today
          ? 'today'
          : 'on ${_dayName(_dayShown, l)}';
      if (m.id == 'hrv') {
        return 'Your average heart rate variability asleep $when '
            '${_dayShown == _today ? 'is' : 'was'} ${trendFormat(m, dayValue)} ms.';
      }
      final title = m.title.toLowerCase();
      final agg = m.cumulative || title.startsWith('average')
          ? ''
          : ((_intra?.hourly ?? false) && !m.line)
          ? 'total '
          : 'average ';
      return 'Your $agg$title $when '
          '${_dayShown == _today ? 'is' : 'was'} ${trendFormat(m, dayValue)}'
          '${m.unit == null ? '' : ' ${m.unit}'}.';
    }
    final word = _range.word;
    if (stressPartOf(m.id) case final part?) {
      if (avg == null) return 'Not enough of a day scored for stress this $word.';
      final span = switch (_range) {
        TrendRange.week => 'this week',
        TrendRange.month => 'this month',
        _ => 'over these 6 months',
      };
      final days = switch (_range) {
        TrendRange.week => '7-day',
        TrendRange.month => '30-day',
        _ => '6-month',
      };
      final was = prev == null
          ? ''
          : ', ${trendFormat(m, avg) == trendFormat(m, prev) ? 'the same as' : avg > prev ? 'above' : 'below'} '
              'your previous $days average (${trendFormat(m, prev)})';
      final counts = switch (part) {
        StressPart.total => 'Sleep and activities count towards it.',
        StressPart.nonActivity =>
          'Time asleep and in activities is left out.',
        StressPart.sleep => 'Only the time you were asleep counts.',
      };
      return 'You spent ${trendFormat(m, avg)} hours a day on average in high '
          'stress $span$was. $counts';
    }
    if (m.kind == TrendKind.dual &&
        layerBars != null &&
        layerBars.length == 2) {
      final need = trendAverage(layerBars[0]), got = trendAverage(layerBars[1]);
      if (need != null && got != null) {
        return 'This $word you averaged ${trendFormat(m, got)} of sleep against '
            'a need of ${trendFormat(m, need)}.';
      }
    }
    if (avg == null) return 'No ${m.title} recorded this $word.';
    final shown = trendFormat(m, avg);
    if (band != null && _range == TrendRange.week) {
      final rel = avg < band.lo
          ? 'below'
          : avg > band.hi
          ? 'above'
          : 'within';
      return 'Your average ${_short(m)} during this 7-day period was $rel its '
          'typical range (${trendFormat(m, band.lo)} – ${trendFormat(m, band.hi)}) '
          'at the time.';
    }
    String rel(double a, double b) => trendFormat(m, a) == trendFormat(m, b)
        ? 'the same as'
        : a > b
        ? 'above'
        : 'below';
    if (_range == TrendRange.week && prev != null) {
      if (m.weekly) {
        return 'During this 7-day period, your total ${_total(m)} ($shown) was '
            '${rel(avg, prev)} your previous 7-day total of ${trendFormat(m, prev)}.';
      }
      if (m.group == TrendGroup.sleep) {
        return 'Your average ${_short(m)} ($shown) this week was '
            '${rel(avg, prev)} your previous 7-day average of ${trendFormat(m, prev)}.';
      }
      return 'During this 7-day period, your average ${_short(m)} ($shown) was '
          '${rel(avg, prev)} your average at the time (${trendFormat(m, prev)}).';
    }
    if (_range == TrendRange.month && prev != null) {
      final vs = rel(avg, prev);
      if (m.weekly) {
        return 'This month\'s weekly average ${_total(m)} is $shown. This is '
            '$vs your weekly average over the previous four weeks '
            '(${trendFormat(m, prev)}).';
      }
      return 'Your average ${_short(m)} this month ($shown) was $vs your '
          'previous 30-day average of ${trendFormat(m, prev)}.';
    }
    if (m.weekly) {
      return _range == TrendRange.week
          ? 'Your total ${_total(m)} this week is $shown. Keep wearing your '
                'band to see how this changes over time.'
          : 'Your average weekly total of ${_total(m)} over this '
                '${_range == TrendRange.month ? 'month' : '6-month period'} is $shown. '
                'Keep wearing your band to see how this changes over time.';
    }
    if (_range == TrendRange.sixMonths) {
      return 'During this 6-month period, your average ${_short(m)} has been '
          '$shown. Keep wearing your band to see how this changes over time.';
    }
    return 'Your average ${_short(m)} this $word is $shown. Keep wearing your '
        'band to see how this changes over time.';
  }
}

/// The round steps an axis may use, finest first: 1, 2, 2.5 and 5 at every
/// magnitude from a tenth to a hundred thousand.
final List<double> _niceSteps = [
  for (final mag in const [.1, 1, 10, 100, 1000, 10000, 100000])
    for (final f in const [1.0, 2.0, 2.5, 5.0]) f * mag,
];

/// The same, in minutes, for a duration: quarter-hours, hours, then multiples.
const List<double> _minuteSteps = [15, 30, 45, 60, 120, 180, 240, 360, 480, 720, 1440];

/// The axis, from the data: bounds that follow the values instead of a fixed
/// range, on the finest round step that needs no more than a handful of lines.
/// Columns start at zero; a line follows its own values, with a little room
/// either side. A scale with a ceiling of its own (strain 21, a percentage)
/// never goes past it, and at that ceiling is cut evenly (0 7 14 21).
({double lo, double hi, List<double> ticks}) trendAxis(
  TrendMetric m,
  List<double> vs, {
  required bool line,
}) {
  final cap = m.axisMax;
  if (vs.isEmpty) {
    final hi = cap ?? 1.0;
    return (lo: 0, hi: hi, ticks: [0, hi]);
  }
  final mn = vs.reduce(math.min), mx = vs.reduce(math.max);
  double lo, hi;
  if (!line) {
    lo = math.min(0.0, mn);
    hi = mx <= 0 ? 1.0 : mx;
  } else {
    final room = math.max((mx - mn) * .12, mx.abs() * .02 + .5);
    lo = mn - room;
    hi = mx + room;
    if (lo < 0 && !m.signed) lo = 0;
  }
  // The reference's axes read in four or five spans, never more.
  final maxIntervals = line ? 7 : 5;
  // Only steps the label can say (_tickText): a 2.5 step on a whole figure
  // labels 47.5 as 48, and 0.25 on one decimal labels it 0.3.
  final unit = m.fmt == TrendFmt.decimal1 ? .1 : 1.0;
  final steps = m.fmt == TrendFmt.hmm
      ? _minuteSteps
      : [
          for (final s in _niceSteps)
            if ((s / unit - (s / unit).round()).abs() < 1e-9) s,
        ];
  var step = steps.last;
  for (final c in steps) {
    final n = (hi / c - 1e-9).ceil() - (lo / c + 1e-9).floor();
    if (n <= maxIntervals) {
      step = c;
      break;
    }
  }
  hi = (hi / step - 1e-9).ceil() * step;
  lo = (lo / step + 1e-9).floor() * step;
  if (hi <= lo) hi = lo + step;
  if (cap != null && hi >= cap - 1e-9) {
    final n = cap == 100 ? 4 : (cap % 3 == 0 ? 3 : 4);
    final s = cap / n;
    return (lo: 0, hi: cap, ticks: [for (var k = 0; k <= n; k++) s * k]);
  }
  return (
    lo: lo,
    hi: hi,
    ticks: [for (var t = lo; t <= hi + step / 1000; t += step) t],
  );
}

class _MultiReadout extends StatelessWidget {
  final List<
    ({String value, String unit, String name, Color color, Widget? chip})
  >
  rows;

  /// The names read as small captions of an average; false puts them as the
  /// kind of sleep a figure is.
  final bool asAverage;
  const _MultiReadout({
    required this.rows,
    required this.asAverage,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in rows) ...[
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  r.value,
                  style: (rows.length > 2 ? F.n24 : F.n34).copyWith(
                    color: r.color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (r.value != '--' && r.unit.isNotEmpty) ...[
                  const SizedBox(width: S.x1),
                  Text(
                    r.unit,
                    style: F.head.copyWith(
                      color: r.color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (r.chip != null) ...[const SizedBox(width: S.x3), r.chip!],
              ],
            ),
          ),
          const SizedBox(height: S.half),
          Text(r.name.toUpperCase(), style: F.over.copyWith(color: p.ink2)),
          const SizedBox(height: S.x2),
        ],
      ],
    );
  }
}

/// Over a [ScrubPair]: a dashed average line and a coloured AVG. tag per
/// series, and a filled dot on each line at the touched night.
class _PairOverlay extends CustomPainter {
  final P p;
  final List<double?> a, b;
  final double? avgA, avgB;
  final Color colorA, colorB;
  final double lo, hi;
  final int? selected;
  final EdgeInsets inset;
  _PairOverlay({
    required this.p,
    required this.a,
    required this.b,
    required this.avgA,
    required this.avgB,
    required this.colorA,
    required this.colorB,
    required this.lo,
    required this.hi,
    required this.selected,
    required this.inset,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final span = hi - lo;
    final n = a.length;
    if (n == 0 || span <= 0) return;
    final r = plotRect(size, inset);
    double yOf(double v) => r.bottom - (v - lo) / span * r.height;

    void avgLine(double? v, Color color) {
      if (v == null || v < lo || v > hi) return;
      final y = yOf(v);
      final dash = Paint()
        ..color = color.withValues(alpha: .6)
        ..strokeWidth = 1.2;
      for (var x = r.left; x < r.right; x += S.x2) {
        canvas.drawLine(
            Offset(x, y), Offset(math.min(x + S.x1, r.right), y), dash);
      }
      final tp = TextPainter(
        text: TextSpan(
          text: 'AVG.',
          style: F.over.copyWith(
              color: TV.tagInk, fontWeight: FontWeight.w800, letterSpacing: .6),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final tag = Rect.fromLTWH(r.left - tp.width - S.x2 - S.x1,
          y - tp.height / 2 - S.half, tp.width + S.x2, tp.height + S.x1);
      canvas.drawRRect(
          RRect.fromRectAndRadius(tag, const Radius.circular(R.sm / 2)),
          Paint()..color = color);
      tp.paint(canvas, Offset(tag.left + S.x1, tag.top + S.half));
    }

    avgLine(avgA, colorA);
    avgLine(avgB, colorB);

    final i = selected;
    if (i == null || i < 0 || i >= n) return;
    final x = scrubXOf(i, r, n, slots: true);
    for (final (v, c) in [(a[i], colorA), (b[i], colorB)]) {
      if (v == null) continue;
      canvas.drawCircle(Offset(x, yOf(v)), S.x1 + S.half, Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(_PairOverlay old) => true;
}

/// A short dashed stroke, for the legend of a dashed line.
class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (var x = 0.0; x < size.width; x += S.x2 + S.half) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + S.x1, size.width), size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// The window's time in each heart-rate zone: a stacked bar and a line per
/// zone with its time.
class _ZoneBreakdown extends StatelessWidget {
  final String title;
  final List<String> names;
  final List<Color> colours;
  final List<double> minutes;
  const _ZoneBreakdown({
    required this.title,
    required this.names,
    required this.colours,
    required this.minutes,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final total = minutes.fold<double>(0, (a, b) => a + b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'HR ZONES BREAKDOWN ',
                style: F.caps.copyWith(color: p.ink),
              ),
              TextSpan(
                text: '($title)',
                style: F.caps.copyWith(color: p.ink3),
              ),
            ],
          ),
        ),
        const SizedBox(height: S.x4),
        if (total <= 0)
          Text(
            'No zone time recorded in this window.',
            style: F.cap.copyWith(color: p.ink3),
          )
        else ...[
          SizedBox(
            height: S.x3,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var k = 0; k < minutes.length; k++)
                  if (minutes[k] > 0) ...[
                    Expanded(
                      flex: math.max(1, (minutes[k] / total * 1000).round()),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colours[k],
                        ),
                      ),
                    ),
                    const SizedBox(width: S.half),
                  ],
              ],
            ),
          ),
          const SizedBox(height: S.x3),
          for (var k = 0; k < minutes.length; k++)
            Padding(
              padding: const EdgeInsets.only(bottom: S.x2),
              child: Row(
                children: [
                  Container(width: S.x2, height: S.x2, color: colours[k]),
                  const SizedBox(width: S.x3),
                  SizedBox(
                    width: S.x10,
                    child: Text(
                      hMm(minutes[k].round()),
                      style: F.n17.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      names[k],
                      style: F.head.copyWith(color: p.ink2, height: 1.1),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// The metric the screen is about, as a full-width pill. Tapping it opens the
/// list of every metric.
class _MetricPill extends StatelessWidget {
  final TrendMetric m;
  final bool open;
  final VoidCallback onTap;

  /// Compare metrics is shown, not [m].
  final bool compare;
  const _MetricPill(
      {required this.m,
      required this.open,
      required this.onTap,
      this.compare = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Metric: ${compare ? 'Compare metrics' : m.title}. Change',
      child: Container(
        height: S.x12 + S.x2,
        padding: const EdgeInsets.symmetric(horizontal: S.x5),
        decoration: BoxDecoration(
          color: p.card2,
          borderRadius: R.rLg,
        ),
        child: Row(
          children: [
            Icon(compare ? LucideIcons.gitCompareArrows : m.icon,
                size: I.xl, color: p.ink),
            const SizedBox(width: S.x5),
            Expanded(
              child: Text(
                compare ? 'COMPARE METRICS' : m.title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.caps.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Icon(
              open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
              size: I.lg,
              color: p.ink,
            ),
          ],
        ),
      ),
    );
  }
}

/// How many days of the period fell in each strain band, as a stacked bar and
/// a count per band. Days with no strain are not in any band.
class _StrainBreakdown extends StatelessWidget {
  final List<TrendBar> bars;
  const _StrainBreakdown({required this.bars});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final vs = [for (final b in bars) ?b.v];
    var allOut = 0, strenuous = 0, moderate = 0, light = 0;
    for (final v in vs) {
      if (v > 18) {
        allOut++;
      } else if (v > 14) {
        strenuous++;
      } else if (v > 10) {
        moderate++;
      } else {
        light++;
      }
    }
    final bands = [
      (allOut, 'All Out (>18.0)', C.dialStrain),
      (strenuous, 'Strenuous (14.1-18.0)', C.strainStrenuous),
      (moderate, 'Moderate (10.1-14.0)', C.strainModerate),
      (light, 'Light (0.0-10.0)', C.strainLight),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'STRAIN BREAKDOWN ',
                style: F.caps.copyWith(color: p.ink),
              ),
              TextSpan(
                text: '(DAYS)',
                style: F.caps.copyWith(color: p.ink3),
              ),
            ],
          ),
        ),
        const SizedBox(height: S.x4),
        if (vs.isEmpty)
          Text(
            'No strain recorded this period.',
            style: F.cap.copyWith(color: p.ink3),
          )
        else ...[
          SizedBox(
            height: S.x3,
            child: Row(
              children: [
                for (final b in bands)
                  if (b.$1 > 0) ...[
                    Expanded(
                      flex: b.$1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: b.$3,
                          borderRadius: R.rSm,
                        ),
                      ),
                    ),
                    const SizedBox(width: S.half),
                  ],
              ],
            ),
          ),
          const SizedBox(height: S.x4),
          for (final b in bands)
            Padding(
              padding: const EdgeInsets.only(bottom: S.x3),
              child: Row(
                children: [
                  Container(
                    width: S.x3,
                    height: S.x3,
                    decoration: BoxDecoration(color: b.$3, borderRadius: R.rSm),
                  ),
                  const SizedBox(width: S.x3),
                  SizedBox(
                    width: S.x12,
                    child: Text(
                      '${b.$1}x',
                      style: F.n24.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(b.$2, style: F.body.copyWith(color: p.ink2)),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// The change against the window before, as a percentage: green when it is the
/// way this metric wants to go, orange when it is not, plain when neither way
/// is better. Only drawn when both windows have an average.
class _DeltaChip extends StatelessWidget {
  final TrendMetric m;
  final double avg, prev;
  final TrendRange range;

  /// Overrides the metric's own idea of which way is good, for a figure that
  /// is one of two on a screen (sleep need rises, and it is shown in green).
  final bool? higherBetter;

  const _DeltaChip({
    required this.m,
    required this.avg,
    required this.prev,
    required this.range,
    this.higherBetter,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final diff = avg - prev;
    // A signed measure (a shortfall in hours) has no meaningful percentage:
    // its change is stated in its own units.
    // Hours vs. needed's two lines are need and hours, never below zero: a
    // percentage reads as the reference's chip does.
    final String text;
    if ((m.signed && m.kind != TrendKind.dual) || prev == 0) {
      text = trendFormat(m, diff.abs());
    } else {
      text = '${(diff / prev.abs() * 100).abs().round()}%';
    }
    final flat =
        text == '0%' ||
        (m.signed && trendFormat(m, diff.abs()) == trendFormat(m, 0));
    final up = diff > 0;
    final good = higherBetter ?? m.higherBetter;
    final better = flat || good == null ? null : up == good;
    // Worse is amber, as the reference's chip; better keeps a mint arrow on
    // white words (never green text).
    final tone = better == null ? p.ink2 : (better ? C.optimal : TV.worseInk);
    final past = switch (range) {
      TrendRange.day => 'prior day',
      TrendRange.week => 'prior week',
      TrendRange.month => 'prior month',
      TrendRange.sixMonths => 'prior 6 months',
    };
    final ink = F.num(F.over).copyWith(
        color: better == false ? TV.worseInk : p.ink,
        fontWeight: FontWeight.w700);
    // How much, and against what, as the reference's chip.
    return Semantics(
      label: '$text ${up ? 'up' : 'down'} vs. $past',
      excludeSemantics: true,
      child: Container(
      padding: const EdgeInsets.symmetric(
          horizontal: S.x1 + S.half, vertical: S.half),
      decoration: BoxDecoration(
        color: better == false ? TV.worse : p.card2,
        borderRadius: R.rSm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!flat) ...[
            CustomPaint(
              size: const Size(S.x2 + S.half, S.x2),
              painter: _TrianglePainter(color: tone, up: up),
            ),
            const SizedBox(width: S.x1),
          ],
          Text(text, maxLines: 1, style: ink),
        ],
      ),
    ),
    );
  }
}

/// The solid triangle in a delta chip.
class _TrianglePainter extends CustomPainter {
  final Color color;
  final bool up;
  _TrianglePainter({required this.color, required this.up});

  @override
  void paint(Canvas canvas, Size size) {
    final path = up
        ? (Path()
            ..moveTo(0, size.height)
            ..lineTo(size.width / 2, 0)
            ..lineTo(size.width, size.height)
            ..close())
        : (Path()
            ..moveTo(0, 0)
            ..lineTo(size.width, 0)
            ..lineTo(size.width / 2, size.height)
            ..close());
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TrianglePainter old) =>
      old.color != color || old.up != up;
}

/// The dropdown: every metric, under its group's heading.
class _Picker extends StatelessWidget {
  /// The metric on screen; null while Compare metrics is.
  final TrendMetric? current;

  /// Put on the row of [current], so the screen can scroll it to the middle.
  final GlobalKey? currentKey;
  final ValueChanged<TrendMetric> onPick;
  final VoidCallback onCompare;

  /// The metrics switched on in My Dashboard (null: all of them). The one on
  /// screen is always listed, so the picker never loses its own place.
  final Set<String>? allowed;
  const _Picker(
      {required this.current,
      this.currentKey,
      required this.onPick,
      required this.onCompare,
      this.allowed});

  bool _listed(TrendMetric m) =>
      allowed == null || allowed!.contains(m.id) || m == current;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    // Darker than a card and tighter than a menu: a long list read quickly.
    final ground = Color.lerp(p.card, p.bg, .55)!;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: S.x1),
      decoration: BoxDecoration(color: ground, borderRadius: R.rXl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Not a metric of its own: two of them, side by side.
          Pressable(
            onTap: onCompare,
            semanticLabel: 'Compare metrics',
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: S.x2),
              padding: const EdgeInsets.symmetric(
                horizontal: S.x3,
                vertical: S.x3,
              ),
              decoration: BoxDecoration(
                color: current == null ? p.card : null,
                borderRadius: R.rLg,
              ),
              child: Row(children: [
                Icon(LucideIcons.gitCompareArrows, size: I.md, color: p.ink2),
                const SizedBox(width: S.x4),
                Expanded(
                  child: Text('COMPARE METRICS',
                      style: F.caps.copyWith(color: p.ink)),
                ),
              ]),
            ),
          ),
          for (final g in TrendGroup.values)
            if (kTrendCatalogue.any((m) => m.group == g && _listed(m))) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x1),
                child: Row(
                  children: [
                    Text(
                      trendGroupName(g).toUpperCase(),
                      style: F.over.copyWith(
                        color: p.ink2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: S.x3),
                    Expanded(
                      child: Container(height: S.half / 2, color: p.line),
                    ),
                  ],
                ),
              ),
              for (final m in kTrendCatalogue)
                if (m.group == g && _listed(m))
                  Pressable(
                    key: m == current ? currentKey : null,
                    onTap: () => onPick(m),
                    semanticLabel: m.title,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: S.x2),
                      constraints: const BoxConstraints(minHeight: S.tap),
                      padding: const EdgeInsets.symmetric(
                        horizontal: S.x3,
                        vertical: S.x2 + S.half,
                      ),
                      decoration: BoxDecoration(
                        color: m == current ? p.card : null,
                        borderRadius: R.rLg,
                      ),
                      child: Row(
                        children: [
                          Icon(m.icon, size: PH.metricIcon, color: p.ink2),
                          const SizedBox(width: S.x4),
                          Expanded(
                            child: Text(
                              m.title.toUpperCase(),
                              style: F.caps.copyWith(color: p.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
        ],
      ),
    );
  }
}

/// The months of a six-month window, for [TrendViewScreen]: their day spans and
/// the average of each.
class _MonthBars {
  /// The window's days, oldest first.
  final List<String> days;
  final List<({int from, int to})> spans;
  final List<double?> avgs;
  const _MonthBars(this.days, this.spans, this.avgs);

  ({int from, int to})? spanOf(int i) {
    for (final sp in spans) {
      if (i >= sp.from && i <= sp.to) return sp;
    }
    return null;
  }

  /// The month holding day [i], as a bar over its days.
  TrendBar? barAt(int i) {
    for (var k = 0; k < spans.length; k++) {
      if (i >= spans[k].from && i <= spans[k].to) {
        return (from: days[spans[k].from], to: days[spans[k].to], v: avgs[k]);
      }
    }
    return null;
  }
}

String _aboutName(TrendMetric m) => switch (m.id) {
  'hrv' => 'Heart Rate Variability',
  'avg_hr' => 'Average Heart Rate',
  _ => m.title.replaceAll(RegExp(r' \(.*\)'), ''),
};

/// A short explanation of what a metric is and how to read it, written for this
/// app's own measure of it. Null for a metric with nothing to explain.
String? trendAbout(String id) => _about[id];

const _about = <String, String>{
  'pace_of_aging':
      'Pace of Aging is how fast your Locus Age would move if the last 30 '
      'days were your normal: 1.0x is a year per year, under it slower, over '
      'it faster. It runs from −1.0x to 3.0x, and each day is read over the '
      '30 days before it.',
  'vo2max':
      'VO₂ max is the most oxygen your body can use in hard, sustained effort, '
      'in millilitres per kilo of body weight a minute. It is the size of '
      'your aerobic engine, and one of the strongest single predictors of '
      'how well you perform and how long you stay healthy.\n\n'
      'Locus '
      'estimates it in three steps, as sharp as your data allows: from your '
      'profile and weekly heart-rate zones; from the pace and heart rate '
      'of your outdoor runs; or anchored to a lab test you enter. It moves '
      'weekly. A rising line means your fitness is building, a falling one '
      'detraining or illness; the level is an estimate, the direction is '
      'what to watch.',
  'strain':
      'Day strain scores how much cardiovascular load the day put on your body, '
      'from 0 to 21. It builds from the time your heart rate spends above its '
      'resting level, with harder minutes counting for more. Under 10 is '
      'light, 10 to 13.9 moderate, 14 to 17.9 strenuous, and 18 or more is '
      'all out.\n\nThe scale is logarithmic: the last few points cost far '
      'more effort than the first.',
  'steps':
      'Steps counts the steps your band detected through the day. It is a beta '
      'estimate read from wrist movement, so carrying a bag, pushing a '
      'stroller or a rough car ride can nudge it. A guided walk in settings '
      'calibrates it to your stride.',
  'zones_13':
      'Heart rate zones 1 to 3 are the easy to steady efforts: a gentle pulse, '
      'an aerobic pace you could hold a conversation at, and a hard but '
      'sustainable effort. This adds up the time you spend in them each day. '
      'Most of your endurance is built here.\n\nZones are set from your '
      'resting and maximum heart rate.',
  'zones_45':
      'Heart rate zones 4 and 5 are the hard efforts: threshold work and '
      'near-maximal effort. Time here is costly, so it is usually counted in '
      'minutes and needs recovery afterwards.\n\nZones are set from your '
      'resting and maximum heart rate.',
  'zones_all':
      'All five heart rate zones together, from a gentle pulse in zone 1 to '
      'near-maximal effort in zone 5, added up for each day. The breakdown '
      'shows how that time was split.',
  'strength_time':
      'Strength activity time is the time you logged in strength sessions: '
      'workouts where you recorded sets. A day with none counts as zero '
      'once you have been using the app.',
  'volume_load':
      'Total volume load is the weight you moved: reps times load, added up over '
      'every set that has a load. Sets without a weight, such as bodyweight '
      'work, are left out, so it can read lower than the session felt.',
  'avg_hr':
      'Average heart rate is the mean of your heart rate over the day. It moves '
      'with activity, caffeine, stress, heat and hydration, and a lower '
      'average for the same routine generally goes with better fitness.\n\n'
      'Pinch the day chart to zoom into a stretch of it.',
  'calories':
      'Calories is the energy your body used, estimated from your heart rate '
      'through the day together with your age, weight, height and sex. '
      'Heart-rate estimates are best in steady activity and rougher at rest.'
      '\n\nThe hourly view shares the day\'s total across its hours in '
      'proportion to how hard your heart worked in each.',
  'recovery':
      'Recovery says how ready your body is to take on strain today. It is built '
      'each morning from your overnight heart rate variability, resting heart '
      'rate and respiratory rate, each held against your own recent '
      'baseline; a watch or ring that records no heart rate variability uses '
      'skin temperature instead of it. Green is 67% and above, yellow 34 to 66%, red below that.',
  'hrv':
      'Heart rate variability is how much the time between heartbeats varies. A '
      'higher number generally means your nervous system is well recovered '
      'and adaptable, but what is normal differs a lot between people, so '
      'compare it with your own baseline.\n\nIt is read overnight, when it is '
      'steadiest. Stress, alcohol, illness and hard training push it down. '
      'The day view draws each hour, and shades your sleep: only the '
      'readings taken asleep count towards the average.',
  'resting_hr':
      'Resting heart rate is the lowest level your heart settles at, measured '
      'while you sleep. It tends to fall as fitness improves and rise with '
      'illness, dehydration, alcohol, stress or too little recovery. A '
      'change of a few beats from your own baseline is worth noticing.',
  'skin_temp':
      'Skin temperature is shown as how far each night sat from your own '
      'recent nights: in standard deviations (SD) at first, then in °C once '
      'there are enough nights. A run of warm nights can come before illness; '
      'a warm room does it too.',
  'resp_rate':
      'Respiratory rate is how many breaths you take a minute while asleep. For '
      'most healthy adults it is steady, around 12 to 20. A sustained rise '
      'above your own baseline can be an early sign of illness or heavy '
      'fatigue.',
  'sleep_perf':
      'Sleep performance compares the sleep you got with the sleep your body '
      'needed that night, capped at 100%. Your need comes from your baseline, '
      'the strain you took on, any sleep debt carried and naps.',
  'time_in_bed':
      'Time in bed is the span from when you settled to sleep to when you woke. '
      'It includes short wakeful moments, so it runs longer than the hours '
      'you actually slept.\n\nEach bar floats between your bedtime (top) and '
      'wake time (bottom), on a clock that runs from evening to morning.',
  'hvn_hours':
      'Hours vs. needed compares the hours you slept with the hours your body '
      'asked for. The green line is what you needed, the blue what you got. '
      'While the blue sits under the green you are adding to your sleep '
      'debt.',
  'hvn_pct':
      'Hours vs. needed as a percentage is the sleep you got divided by the '
      'sleep you needed. 100% means you met your need; above it you got more '
      'than you asked for, below it you fell short.',
  'consistency':
      'Sleep consistency measures how regular your bed and wake times are from '
      'night to night: 100% would be the same times every day. The dashed '
      'lines mark your usual bed and wake times.\n\nRegular timing steadies '
      'your body clock and is linked with better sleep.',
  'restorative_pct':
      'Restorative sleep is time in deep (slow-wave) sleep and REM sleep, the '
      'stages in which the body repairs itself and the brain consolidates '
      'memory and mood. This is that time as a share of the night\'s sleep.',
  'restorative_hours':
      'Restorative sleep is time in deep (slow-wave) sleep and REM sleep, the '
      'stages in which the body repairs itself and the brain consolidates '
      'memory and mood. Each column stacks deep sleep and REM; touch one to '
      'see them apart.',
  'efficiency':
      'Sleep efficiency is the share of the time you spent in bed that you were '
      'actually asleep. A few restless minutes are normal; 85% or more is '
      'generally considered good.',
  'sleep_debt':
      'Sleep debt is the accumulated gap between the sleep you needed and the '
      'sleep you got over recent nights. Under 30 to 45 minutes is optimal. '
      'Higher levels can cost energy, mood, concentration and immune '
      'strength.\n\nExtra sleep and short naps of 20 to 30 minutes help repay '
      'it, though it can take several nights.',
};

/// The card of plain explanation under a chart.
class _AboutCard extends StatelessWidget {
  final String title, body;
  const _AboutCard({required this.title, required this.body});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(S.x5),
      decoration: BoxDecoration(
        color: Color.alphaBlend(p.ink.withValues(alpha: .035), p.card),
        borderRadius: R.rXl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: S.x4),
          Text(
            body,
            style: F.body.copyWith(
              color: p.ink2,
              fontWeight: FontWeight.w500,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Your cardio fitness level": the five bands of the age-and-sex table as one
/// bar, a marker with the figure over it, the band's name and range, and the
/// share of people of the same age and sex it beats. With no age, sex or
/// figure there is no band: it says what is missing instead.
class _CardioLevel extends StatelessWidget {
  final TrendLoader loader;
  final Object refresh;
  const _CardioLevel({required this.loader, required this.refresh});

  static const _info =
      'Your cardio fitness level places your VO₂ max among people of your age '
      'and sex. The scale is split in five bands, each a fifth of them: Poor, '
      'Fair, Good, Excellent and Superior. '
      'The reference is the FRIEND registry (Kaminsky et al., 2022), treadmill '
      'tests of about 20,000 adults. '
      'The percentile is read between its published points, so treat it as '
      'approximate. '
      'It uses your age and sex from your profile; without both there is no band.';

  static const _unit = 'mL/kg/min';

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return FutureBuilder<Vo2Level?>(
      key: ValueKey(refresh),
      future: loader.cardioLevel(),
      builder: (c, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final lv = snap.data;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(S.x5, S.x5, S.x5, S.x4),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rXl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The title's row is as tall as the title; the info button's
              // touch area spills out of it.
              SizedBox(
                height: S.x4,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'YOUR CARDIO FITNESS LEVEL',
                        style: F.caps.copyWith(
                            color: p.ink, fontWeight: FontWeight.w700),
                      ),
                    ),
                    SizedBox(
                      width: S.x5,
                      child: OverflowBox(
                        maxWidth: S.tap,
                        maxHeight: S.tap,
                        child: Pressable(
                          onTap: () =>
                              showInfoSheet(c, 'Cardio fitness level', _info),
                          semanticLabel: 'About the cardio fitness level',
                          child:
                              Icon(LucideIcons.info, size: I.md, color: p.ink2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: S.x3),
              if (lv == null)
                Text(
                  'Add your age and sex in your profile, and a VO₂ max, to see '
                  'where you stand among people like you.',
                  style: F.cap.copyWith(color: p.ink2, height: 1.4),
                )
              else ...[
                _bar(p, lv),
                const SizedBox(height: S.x3),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: vo2BandName(lv.band),
                      style: F.trendBand.copyWith(
                          color: p.ink, fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: ' (${_range(lv)} $_unit)',
                      style: F.trendBand.copyWith(
                          color: p.ink, fontWeight: FontWeight.w500),
                    ),
                  ]),
                ),
                const SizedBox(height: S.x1),
                Text(
                  'Your latest VO₂ max is higher than about ${lv.percentile}% '
                  'of people your age and sex.',
                  style: F.trendBandNote.copyWith(
                      color: p.ink2, height: 1.4, fontWeight: FontWeight.w500),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// "28-31", "Under 28" or "47+" for the band the figure is in.
  static String _range(Vo2Level lv) {
    final lo = lv.lo?.round(), hi = lv.hi?.round();
    if (lo == null) return 'Under $hi';
    if (hi == null) return '$lo+';
    return '$lo-${hi - 1}';
  }

  Widget _bar(P p, Vo2Level lv) {
    final e = lv.edges;
    final span = e.last - e.first;
    double at(double v) => ((v - e.first) / span).clamp(0.0, 1.0).toDouble();
    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth;
        final x = at(lv.vo2) * w;
        const tri = S.x3;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: S.x6,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: (x - S.x8).clamp(0.0, math.max(0.0, w - S.x16)),
                    width: S.x16,
                    top: 0,
                    child: Center(
                      child: Text(
                        lv.vo2.round().toString(),
                        style: F.head.copyWith(
                            color: p.ink, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: tri,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: x - tri / 2 - (x > w ? x - w : 0),
                    child: CustomPaint(
                      size: const Size(tri, tri * .7),
                      painter: _TrianglePainter(color: p.ink, up: false),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: S.x5 + S.half,
              child: Row(
                children: [
                  for (var k = 0; k < 5; k++)
                    Expanded(
                      flex: ((e[k + 1] - e[k]) * 100).round().clamp(1, 100000),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: C.fitBands[k].withValues(alpha: .22),
                          border: Border(
                            top: BorderSide(color: C.fitBands[k], width: 3),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(left: S.x2),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              k == 4
                                  ? '${e[4].round()}+'
                                  : '${e[k].round()}',
                              maxLines: 1,
                              style: F.over.copyWith(
                                color: C.fitBands[k],
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The lab result the person entered, or null.
Vo2Lab? readVo2Lab() {
  final raw = Prefs.getString(Prefs.vo2maxLab, '');
  final i = raw.indexOf('|');
  if (i < 0) return null;
  final v = double.tryParse(raw.substring(i + 1));
  final day = raw.substring(0, i);
  if (v == null || DateTime.tryParse(day) == null) return null;
  return (day: day, value: v);
}

void saveVo2Lab(String day, double value) =>
    Prefs.setString(Prefs.vo2maxLab, '$day|$value');

void clearVo2Lab() => Prefs.setString(Prefs.vo2maxLab, '');

/// Under the VO₂ max chart: which of the three estimates the figure is, why
/// there is none when there is none, and the way to anchor it to a lab test.
class _Vo2Panel extends StatelessWidget {
  final TrendLoader loader;
  final VoidCallback onLab;
  const _Vo2Panel({required this.loader, required this.onLab});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final lab = readVo2Lab();
    return FutureBuilder<Vo2Result>(
      future: loader.vo2max(),
      builder: (c, snap) {
        final r = snap.data;
        if (r == null) return const SizedBox.shrink();
        final (title, body) = switch (r.source) {
          Vo2Source.lab => (
            'Anchored to your lab test',
            'Your result of ${lab?.value.toStringAsFixed(1)} sets the level. '
                'The trend follows what the strap sees: your activity, your '
                'runs and your profile.',
          ),
          Vo2Source.gps => (
            'From your outdoor runs',
            'The middle of your last few runs of 15 minutes or more: the '
                'pace you held and what it cost your heart. It updates '
                'weekly, and each run is good to roughly 10-15 %.',
          ),
          Vo2Source.passive => (
            'Passive estimate',
            'From your age, sex, height and weight and how much hard and '
                'moderate heart-rate time you log each week. It is good to '
                'about 5 mL/kg/min: follow the direction, not the decimal. '
                'A run outdoors, or a lab test, sharpens it.',
          ),
          null => ('Not enough yet', r.why ?? 'Nothing to estimate from yet.'),
        };
        return Container(
          padding: const EdgeInsets.all(S.x5),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.toUpperCase(),
                style: F.caps.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: S.x2),
              Text(body, style: F.cap.copyWith(color: p.ink2, height: 1.4)),
              if (r.source != null && r.why != null) ...[
                const SizedBox(height: S.x2),
                Text(r.why!, style: F.cap.copyWith(color: p.ink3, height: 1.4)),
              ],
              const SizedBox(height: S.x4),
              Wrap(
                spacing: S.x5,
                children: [
                  TextAction(
                    lab == null
                        ? 'Enter a lab result'
                        : 'Change the lab result',
                    () async {
                      final done = await _askLab(c, lab);
                      if (done) onLab();
                    },
                  ),
                  if (lab != null)
                    TextAction('Remove it', () {
                      clearVo2Lab();
                      onLab();
                    }),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Asks for a gas-exchange VO₂ max and the day it was taken. True when saved.
Future<bool> _askLab(BuildContext c, Vo2Lab? current) async {
  final r = await AppSheet.show<bool>(
    c,
    title: 'Lab VO₂ max',
    child: _LabForm(current: current),
  );
  return r == true;
}

class _LabForm extends StatefulWidget {
  final Vo2Lab? current;
  const _LabForm({this.current});

  @override
  State<_LabForm> createState() => _LabFormState();
}

class _LabFormState extends State<_LabForm> {
  late String _day = widget.current?.day ?? todayLabel();
  late String _text = widget.current?.value.toStringAsFixed(1) ?? '';

  double? get _value {
    final v = double.tryParse(_text.replaceAll(',', '.'));
    // A person's VO₂ max in mL/kg/min: nothing outside 10-90 is one.
    return v != null && v >= 10 && v <= 90 ? v : null;
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'The result of a test with a gas-exchange mask, in mL/kg/min. It '
          'becomes the anchor: the estimate keeps its trend and takes your '
          'level.',
          style: F.body.copyWith(color: p.ink2, height: 1.4),
        ),
        const SizedBox(height: S.x4),
        AppField(
          label: 'VO₂ max (mL/kg/min)',
          initialValue: _text,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (v) => setState(() => _text = v),
          autofocus: true,
        ),
        const SizedBox(height: S.x3),
        TextAction('Taken on $_day', () async {
          final d = await pickDate(c,
            initial: DateTime.parse(_day),
            first: DateTime(2000),
            last: DateTime.now(),
          );
          if (d != null && mounted) setState(() => _day = dayLabelOf(d));
        }),
        const SizedBox(height: S.x5),
        BigButton(
          'Save',
          onTap: _value == null
              ? null
              : () {
                  saveVo2Lab(_day, _value!);
                  Navigator.of(c).pop(true);
                },
        ),
      ],
    );
  }
}


/// Steps from the band's own motion, behind a small BAND MOTION button under
/// the Steps chart. Open, it reads the day's estimate (`steps.band_motion`)
/// and shows the figure, or why there is none; the ⓘ says how it is made.
class BandMotionSteps extends StatefulWidget {
  final String day, dayName;
  const BandMotionSteps({super.key, required this.day, required this.dayName});

  @override
  State<BandMotionSteps> createState() => _BandMotionStepsState();
}

class _BandMotionStepsState extends State<BandMotionSteps> {
  bool _open = false;
  bool _loading = false;
  Map<String, dynamic>? _est;
  String? _read;

  @override
  void didUpdateWidget(BandMotionSteps old) {
    super.didUpdateWidget(old);
    if (_open && old.day != widget.day) _load();
  }

  Future<void> _load() async {
    final day = widget.day;
    setState(() => _loading = true);
    Map<String, dynamic>? est;
    try {
      final repo = repoOf(context);
      final d = repo == null ? null : await repo.getDaySteps(day);
      if (d?['band_motion'] case final Map m) est = m.cast<String, dynamic>();
    } catch (_) {}
    if (!mounted || day != widget.day) return;
    setState(() {
      _est = est;
      _read = day;
      _loading = false;
    });
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (_open && _read != widget.day) _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Pressable(
          semanticLabel: _open
              ? 'Hide steps from band motion'
              : 'Show steps from band motion',
          onTap: _toggle,
          child: Container(
            height: S.x8,
            padding: const EdgeInsets.symmetric(horizontal: S.x3),
            decoration: BoxDecoration(
              color: _open ? p.ink.withValues(alpha: .1) : null,
              border: Border.all(color: p.ink.withValues(alpha: .22)),
              borderRadius: R.rSm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.watch, size: I.sm, color: p.ink2),
                const SizedBox(width: S.x2),
                Text(
                  'BAND MOTION',
                  style: F.trendChip.copyWith(color: p.ink),
                ),
                const SizedBox(width: S.x1),
                Icon(
                  _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: I.sm,
                  color: p.ink3,
                ),
              ],
            ),
          ),
        ),
        if (_open) ...[
          const SizedBox(height: S.x3),
          _card(c, p),
        ],
      ],
    );
  }

  Widget _card(BuildContext c, P p) {
    final est = _est;
    final value = (est?['value'] as num?)?.toInt();
    final Widget body;
    if (_loading && _read != widget.day) {
      body = const SizedBox(
        height: S.x12,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else if (value != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('≈ ${_thousands(value)}',
                  style: F.t1.copyWith(color: p.ink)),
              const SizedBox(width: S.x1),
              Text('steps', style: F.trendUnit.copyWith(color: p.ink2)),
            ],
          ),
          const SizedBox(height: S.x1),
          Text(
            'Estimated from your band’s wrist motion $_when. '
            'Your step count above stays as counted.',
            style: F.cap.copyWith(color: p.ink2, height: 1.4),
          ),
        ],
      );
    } else {
      body = Text(
        est == null
            ? 'No band motion estimate $_when.'
            : BandMotionStepsRow.reasonText(est['reason'] as String?),
        style: F.cap.copyWith(color: p.ink2, height: 1.4),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x2, S.x3),
      decoration: BoxDecoration(
        color: Color.alphaBlend(p.ink.withValues(alpha: .035), p.card),
        borderRadius: R.rLg,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: body),
          if (est != null)
            Pressable(
              semanticLabel: 'How steps from band motion are made',
              onTap: () => BandMotionStepsRow.explain(c, est),
              child: Padding(
                padding: const EdgeInsets.all(S.x2),
                child: Icon(LucideIcons.info, size: I.sm, color: p.ink3),
              ),
            ),
        ],
      ),
    );
  }

  String get _when => widget.dayName.toLowerCase() == 'today'
      ? 'today'
      : 'on ${widget.dayName}';

  static String _thousands(int v) {
    final s = '$v';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }
}
