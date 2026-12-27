// What the achievements are and how many times each has been earned, read
// from the stored day figures and the finished sessions. Nothing here guesses:
// a day without the figure an achievement needs is a day that does not count,
// and a Healthspan badge without a Locus Age reading stays locked.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../compute/whoop_age.dart' show WhoopAgeResult;
import '../../data/day_label.dart';
import '../activity/catalogue.dart' show activityByName;
import '../activity_icons.dart';
import 'achievement_badge.dart' show BadgeShape;

enum AchCategory {
  sleep('Sleep', BadgeShape.hexagon),
  recovery('Recovery', BadgeShape.shield),
  strain('Strain', BadgeShape.diamond),
  healthspan('Healthspan', BadgeShape.pebble),
  other('Other', BadgeShape.octagon),
  activities('Activities', BadgeShape.rosette);

  const AchCategory(this.label, this.shape);
  final String label;
  final BadgeShape shape;
}

/// How hard an achievement is to earn, set by its rule (Locus has no crowd to
/// rank you against, so this is the rule's difficulty, never a percentile).
enum Rarity {
  common(''),
  rare('Rare'),
  epic('Very rare'),
  legendary('Legendary');

  const Rarity(this.label);
  final String label;
}

class AchievementDef {
  final String id, name, line;
  final AchCategory category;
  final IconData icon;
  final Rarity rarity;

  /// The count that first unlocks it ("1 of 5" until then).
  final int unlockAt;

  /// A badge you would rather not earn: drawn in red.
  final bool bad;

  /// A Healthspan badge: its figure is years off your Locus Age, not a count.
  final bool years;

  /// A Healthspan contributor whose model caps at neutral (0 years) when at or
  /// above target (`lean_mass`), so hitting target unlocks it instead of
  /// requiring negative years.
  final bool atTarget;

  const AchievementDef({
    required this.id,
    required this.name,
    required this.line,
    required this.category,
    required this.icon,
    this.rarity = Rarity.common,
    this.unlockAt = 1,
    this.bad = false,
    this.years = false,
    this.atTarget = false,
  });
}

/// One achievement as it stands.
class Achievement {
  final AchievementDef def;

  /// The day of each time it was earned, oldest first.
  final List<String> days;

  /// For [AchievementDef.years]: years taken off (negative is younger).
  final double? years;

  /// For [AchievementDef.atTarget]: the measured value (e.g. lean mass %).
  final double? value;

  const Achievement(this.def, this.days, {this.years, this.value});

  int get count => days.length;

  bool get unlocked => def.years
      ? (def.atTarget
          ? (years != null && years! <= 1e-9)
          : (years != null && years! <= -yearsToUnlock))
      : count >= def.unlockAt;

  /// The milestone counts, from the first unlock up.
  List<int> get ladder => milestoneLadder(def.unlockAt);

  /// The milestones reached, each with the day it was reached.
  List<({int at, String day})> get reached => [
    for (final m in ladder)
      if (m <= count) (at: m, day: days[m - 1]),
  ];

  /// The next milestone above the count.
  int get next => ladder.firstWhere((m) => m > count, orElse: () => count + 1);

  /// The last milestone at or under the count; 0 before the first.
  int get last => ladder.lastWhere((m) => m <= count, orElse: () => 0);

  /// The day it was last earned.
  String? get lastDay => days.isEmpty ? null : days.last;
}

/// A Healthspan badge needs at least this many years off.
const yearsToUnlock = .2;

/// 1, 5, 10, 25, 50, 100, then every 50 (or the same from [from] up).
List<int> milestoneLadder(int from) {
  const base = [1, 5, 10, 25, 50, 100];
  final out = [from, for (final m in base) if (m > from) m];
  for (var m = 150; m <= 20000; m += 50) {
    out.add(m);
  }
  return out;
}

/// The metal a count has reached: stars and tone tier, 0 below 100.
int starsFor(int count) => count >= 1000
    ? 5
    : count >= 500
    ? 4
    : count >= 250
    ? 3
    : count >= 100
    ? 2
    : 0;

const kAchievements = <AchievementDef>[
  // ── sleep ──
  AchievementDef(
    id: 'sleep_well',
    name: 'Well Slept',
    line: 'Total nights at 85%+ Sleep Performance',
    category: AchCategory.sleep,
    icon: ActIcons.mSleepPerf,
  ),
  AchievementDef(
    id: 'sleep_full',
    name: 'Full Tank',
    line: 'Total nights at 100% Sleep Performance',
    category: AchCategory.sleep,
    icon: ActIcons.mRestorativeHours,
    rarity: Rarity.rare,
    unlockAt: 5,
  ),
  AchievementDef(
    id: 'sleep_long',
    name: 'Marathon Sleeper',
    line: 'Slept 11 hours or more in one night',
    category: AchCategory.sleep,
    icon: ActIcons.mHoursSlept,
    rarity: Rarity.epic,
  ),
  AchievementDef(
    id: 'sleep_week',
    name: 'Dream Week',
    line: '7 nights in a row at 90%+ Sleep Performance',
    category: AchCategory.sleep,
    icon: ActIcons.mTimeInBed,
    rarity: Rarity.epic,
  ),
  AchievementDef(
    id: 'sleep_clock',
    name: 'Clockwork',
    line: '7 nights in a row at 90%+ Sleep Consistency',
    category: AchCategory.sleep,
    icon: ActIcons.mConsistency,
    rarity: Rarity.legendary,
  ),
  // ── recovery ──
  AchievementDef(
    id: 'rec_charged',
    name: 'Fully Charged',
    line: 'Total recoveries at 67% or higher',
    category: AchCategory.recovery,
    icon: ActIcons.mRecovery,
  ),
  AchievementDef(
    id: 'rec_week',
    name: 'Charged Week',
    line: '7 recoveries in a row at 67% or higher',
    category: AchCategory.recovery,
    icon: ActIcons.mStrainRecovery,
    rarity: Rarity.rare,
  ),
  AchievementDef(
    id: 'rec_top',
    name: 'Top Form',
    line: '90%+ recovery after a night at 95%+ Sleep Performance',
    category: AchCategory.recovery,
    icon: ActIcons.mHrv,
    rarity: Rarity.epic,
  ),
  AchievementDef(
    id: 'rec_99',
    name: 'Ninety-Nine',
    line: 'A recovery of 99% or higher',
    category: AchCategory.recovery,
    icon: ActIcons.mHoursPct,
    rarity: Rarity.epic,
  ),
  AchievementDef(
    id: 'rec_empty',
    name: 'Running on Empty',
    line: 'A recovery under 5%',
    category: AchCategory.recovery,
    icon: ActIcons.mRestingHr,
    rarity: Rarity.rare,
    bad: true,
  ),
  // ── strain ──
  AchievementDef(
    id: 'str_steps',
    name: 'Ten Thousand',
    line: 'Total days with 10,000+ steps',
    category: AchCategory.strain,
    icon: ActIcons.mSteps,
  ),
  AchievementDef(
    id: 'str_big',
    name: 'Big Effort',
    line: 'Total days with a Strain of 15 or more',
    category: AchCategory.strain,
    icon: ActIcons.mStrain,
    rarity: Rarity.rare,
  ),
  AchievementDef(
    id: 'str_all',
    name: 'All In',
    line: 'A Day Strain of 20 or more',
    category: AchCategory.strain,
    icon: ActIcons.mZones45,
    rarity: Rarity.epic,
  ),
  AchievementDef(
    id: 'str_million',
    name: 'Million Stepper',
    line: 'Every million steps you have walked',
    category: AchCategory.strain,
    icon: ActIcons.mCalories,
    rarity: Rarity.rare,
  ),
  // ── healthspan ──
  AchievementDef(
    id: 'hs_age',
    name: 'Turning Back Time',
    line: 'Your Locus Age is younger than your real age',
    category: AchCategory.healthspan,
    icon: ActIcons.mAging,
    rarity: Rarity.rare,
    years: true,
  ),
  AchievementDef(
    id: 'hs_sleep_hours',
    name: 'Dream Keeper',
    line: 'Your sleep hours take years off your Locus Age',
    category: AchCategory.healthspan,
    icon: ActIcons.mHoursSlept,
    years: true,
  ),
  AchievementDef(
    id: 'hs_consistency',
    name: 'Steady Sleeper',
    line: 'Your steady bedtimes take years off your Locus Age',
    category: AchCategory.healthspan,
    icon: ActIcons.mConsistency,
    years: true,
  ),
  AchievementDef(
    id: 'hs_steps',
    name: 'Walking Younger',
    line: 'Your daily steps take years off your Locus Age',
    category: AchCategory.healthspan,
    icon: ActIcons.mSteps,
    years: true,
  ),
  AchievementDef(
    id: 'hs_zones_13',
    name: 'Easy Miles',
    line: 'Your time in zones 1 to 3 takes years off your Locus Age',
    category: AchCategory.healthspan,
    icon: ActIcons.mZones13,
    years: true,
  ),
  AchievementDef(
    id: 'hs_zones_45',
    name: 'High Gear',
    line: 'Your time in zones 4 and 5 takes years off your Locus Age',
    category: AchCategory.healthspan,
    icon: ActIcons.mZones45,
    years: true,
  ),
  AchievementDef(
    id: 'hs_strength',
    name: 'Strong Years',
    line: 'Your strength training takes years off your Locus Age',
    category: AchCategory.healthspan,
    icon: ActIcons.mStrengthTime,
    years: true,
  ),
  AchievementDef(
    id: 'hs_resting_hr',
    name: 'Calm Heart',
    line: 'Your resting heart rate takes years off your Locus Age',
    category: AchCategory.healthspan,
    icon: ActIcons.mRestingHr,
    years: true,
  ),
  AchievementDef(
    id: 'hs_vo2max',
    name: 'Big Engine',
    line: 'Your VO₂ max takes years off your Locus Age',
    category: AchCategory.healthspan,
    icon: ActIcons.mVo2max,
    years: true,
  ),
  AchievementDef(
    id: 'hs_lean_mass',
    name: 'Lean Machine',
    line: 'Your lean body mass is at or above your Locus Age target',
    category: AchCategory.healthspan,
    icon: ActIcons.mLeanMass,
    years: true,
    atTarget: true,
  ),
  // ── other ──
  AchievementDef(
    id: 'oth_worn',
    name: 'Always On',
    line: 'Total days wearing your band 20 hours or more',
    category: AchCategory.other,
    icon: ActIcons.boltIcon,
  ),
  AchievementDef(
    id: 'oth_variety',
    name: 'All-Rounder',
    line: 'Different kinds of activity you have logged',
    category: AchCategory.other,
    icon: ActIcons.mZonesAll,
    rarity: Rarity.rare,
    unlockAt: 5,
  ),
  AchievementDef(
    id: 'oth_newyear',
    name: 'Fresh Start',
    line: 'A recovery of 67% or higher on January 1',
    category: AchCategory.other,
    icon: ActIcons.mRecovery,
    rarity: Rarity.rare,
  ),
  AchievementDef(
    id: 'oth_halloween',
    name: 'Fright Night',
    line: 'An activity with a Strain of 10 or more on Halloween',
    category: AchCategory.other,
    icon: ActIcons.mStress,
    rarity: Rarity.epic,
  ),
  AchievementDef(
    id: 'oth_birthday',
    name: 'Birthday Burn',
    line: 'An activity logged on your birthday',
    category: AchCategory.other,
    icon: ActIcons.mCalories,
    rarity: Rarity.rare,
  ),
];

/// An activity kind's own badge name, for the common ones; the rest go by
/// the activity's name and "Regular".
const _activityNames = {
  'running': 'Mile Muncher',
  'walking': 'Wanderer',
  'hiking': 'Trail Tamer',
  'cycling': 'Pedal Pusher',
  'indoor_bike': 'Spin Cycle',
  'mountain_biking': 'Dirt Devil',
  'rowing': 'Oar Master',
  'swimming': 'Lap Counter',
  'elliptical': 'Glide Guide',
  'treadmill': 'Belt Burner',
  'weightlifting': 'Iron Mover',
  'bodybuilding': 'Pump Chaser',
  'kettlebell': 'Bell Ringer',
  'crossfit': 'Box Jumper',
  'hiit': 'Interval Ace',
  'functional': 'Full Range',
  'football': 'Pitch Regular',
  'basketball': 'Hoop Dreamer',
  'tennis': 'Rally Keeper',
  'padel': 'Wall Player',
  'boxing': 'Glove Up',
  'climbing': 'Wall Crawler',
  'bouldering': 'Problem Solver',
  'yoga': 'Bend Master',
  'pilates': 'Core Keeper',
  'meditation': 'Still Mind',
  'dancing': 'Floor Filler',
  'golf': 'Fairway Finder',
  'skiing': 'Slope Rider',
  'dog_walking': 'Leash Leader',
  'sauna': 'Heat Seeker',
  'cold_plunge': 'Ice Breaker',
  'gardening': 'Green Thumb',
  'stairs': 'Step Climber',
};

/// The inputs, read once: each stored series by day, the finished sessions
/// (`getSessions` rows), the Locus Age reading and the birthday.
class AchievementInputs {
  final Map<String, Map<String, double>> series;
  final List<Map<String, dynamic>> sessions;
  final WhoopAgeResult? age;
  final DateTime? birthday;
  const AchievementInputs({
    this.series = const {},
    this.sessions = const [],
    this.age,
    this.birthday,
  });
}

/// The series [achievementsOf] reads.
const kAchievementSeries = [
  'sleep_performance',
  'sleep_consistency',
  'tst_min',
  'recovery',
  'strain',
  'steps',
  'worn_min',
];

/// Every achievement as it stands, in catalogue order, the activity badges
/// last (the most logged first). [activityName] names an activity kind for
/// its badge when it has no name of its own.
List<Achievement> achievementsOf(
  AchievementInputs input, {
  String Function(String typeKey)? activityName,
}) {
  Map<String, double> of(String k) => input.series[k] ?? const {};
  List<String> days(String k, bool Function(double) pass) =>
      [for (final e in _sorted(of(k))) if (pass(e.value)) e.key];

  final sleep = of('sleep_performance'), recovery = of('recovery');
  final sessions = _finished(input.sessions);
  final out = <Achievement>[];
  for (final d in kAchievements) {
    List<String> earned = const [];
    double? years;
    double? value;
    switch (d.id) {
      case 'sleep_well':
        earned = days('sleep_performance', (v) => v >= 85);
      case 'sleep_full':
        earned = days('sleep_performance', (v) => v >= 99.5);
      case 'sleep_long':
        earned = days('tst_min', (v) => v >= 660);
      case 'sleep_week':
        earned = runsOf(sleep, (v) => v >= 90, 7);
      case 'sleep_clock':
        earned = runsOf(of('sleep_consistency'), (v) => v >= 90, 7);
      case 'rec_charged':
        earned = days('recovery', (v) => v >= 67);
      case 'rec_week':
        earned = runsOf(recovery, (v) => v >= 67, 7);
      case 'rec_top':
        earned = [
          for (final e in _sorted(recovery))
            if (e.value >= 90 && (sleep[e.key] ?? 0) >= 95) e.key,
        ];
      case 'rec_99':
        earned = days('recovery', (v) => v >= 99);
      case 'rec_empty':
        earned = days('recovery', (v) => v > 0 && v < 5);
      case 'str_steps':
        earned = days('steps', (v) => v >= 10000);
      case 'str_big':
        earned = days('strain', (v) => v >= 15);
      case 'str_all':
        earned = days('strain', (v) => v >= 20);
      case 'str_million':
        earned = _everyMillion(of('steps'));
      case 'oth_worn':
        earned = days('worn_min', (v) => v >= 1200);
      case 'oth_variety':
        earned = _newKinds(sessions);
      case 'oth_newyear':
        earned = [
          for (final e in _sorted(recovery))
            if (e.value >= 67 && e.key.endsWith('-01-01')) e.key,
        ];
      case 'oth_halloween':
        earned = _uniqueDays([
          for (final s in sessions)
            if ((s.strain ?? 0) >= 10 && s.day.endsWith('-10-31')) s.day,
        ]);
      case 'oth_birthday':
        final b = input.birthday;
        final md = b == null
            ? null
            : '-${b.month.toString().padLeft(2, '0')}-'
                  '${b.day.toString().padLeft(2, '0')}';
        earned = md == null
            ? const []
            : _uniqueDays([
                for (final s in sessions)
                  if (s.day.endsWith(md)) s.day,
              ]);
      case 'hs_age':
        final a = input.age;
        if (a?.whoopAge != null && a?.age != null) {
          years = a!.whoopAge! - a.age!;
        }
      default:
        if (d.years) {
          final part = input.age?.parts[d.id.substring(3)];
          years = part?.years;
          value = part?.value;
        }
    }
    out.add(Achievement(d, earned, years: years, value: value));
  }

  // One badge per kind of activity logged, five sessions to unlock.
  final byKind = <String, List<String>>{};
  for (final s in sessions) {
    (byKind[s.kind] ??= []).add(s.day);
  }
  final kinds = byKind.entries.toList()
    ..sort((a, b) {
      final n = b.value.length.compareTo(a.value.length);
      return n != 0 ? n : a.key.compareTo(b.key);
    });
  for (final e in kinds) {
    final a = activityByName(e.key);
    final shown = activityName?.call(e.key) ?? a?.name ?? e.key;
    out.add(Achievement(
      AchievementDef(
        id: 'act_${e.key}',
        name: _activityNames[e.key] ?? '$shown Regular',
        line: 'Total $shown activities logged',
        category: AchCategory.activities,
        icon: a?.icon ?? ActIcons.mZonesAll,
        unlockAt: 5,
      ),
      e.value..sort(),
    ));
  }
  return out;
}

/// The day of each completed run of [len] passing days in a row; a longer
/// run earns one more for each further [len] days.
List<String> runsOf(
    Map<String, double> byDay, bool Function(double) pass, int len) {
  final out = <String>[];
  var run = 0;
  String? prev;
  for (final e in _sorted(byDay)) {
    if (!pass(e.value)) {
      run = 0;
    } else {
      run = prev != null && run > 0 && shiftDayLabel(prev, 1) == e.key
          ? run + 1
          : 1;
      if (run % len == 0) out.add(e.key);
    }
    prev = e.key;
  }
  return out;
}

String shiftDayLabel(String day, int by) {
  final d = DateTime.parse(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day + by));
}

List<MapEntry<String, double>> _sorted(Map<String, double> m) =>
    m.entries.toList()..sort((a, b) => a.key.compareTo(b.key));

List<String> _uniqueDays(List<String> d) => (d.toSet().toList())..sort();

/// The day the running total of steps passed each million.
List<String> _everyMillion(Map<String, double> steps) {
  final out = <String>[];
  var sum = 0.0;
  for (final e in _sorted(steps)) {
    if (e.value <= 0) continue;
    final before = (sum / 1e6).floor();
    sum += e.value;
    for (var i = before; i < (sum / 1e6).floor(); i++) {
      out.add(e.key);
    }
  }
  return out;
}

/// The day each kind of activity was first logged.
List<String> _newKinds(List<_Session> sessions) {
  final first = <String, String>{};
  for (final s in sessions) {
    final had = first[s.kind];
    if (had == null || s.day.compareTo(had) < 0) first[s.kind] = s.day;
  }
  return first.values.toList()..sort();
}

class _Session {
  final String kind, day;
  final double? strain;
  const _Session(this.kind, this.day, this.strain);
}

List<_Session> _finished(List<Map<String, dynamic>> rows) {
  final out = <_Session>[];
  for (final s in rows) {
    final start = s['start_ts'] as num?;
    final type = s['type']?.toString();
    if (start == null || s['end_ts'] == null || type == null) continue;
    final day =
        dayLabelOf(DateTime.fromMillisecondsSinceEpoch(start.toInt() * 1000));
    final kind = activityByName(type)?.typeKey ?? type;
    final strain = s['strain'] is num ? (s['strain'] as num).toDouble() : null;
    out.add(_Session(kind, day, strain));
  }
  out.sort((a, b) => a.day.compareTo(b.day));
  return out;
}

/// The header's three figures: every time earned, how many achievements are
/// unlocked, and how many of those are rare or harder.
({int total, int unique, int rare}) achievementTotals(List<Achievement> all) {
  var total = 0, unique = 0, rare = 0;
  for (final a in all) {
    if (!a.unlocked) continue;
    unique++;
    total += a.def.years ? 1 : a.count;
    if (a.def.rarity.index >= Rarity.rare.index) rare++;
  }
  return (total: total, unique: unique, rare: rare);
}

/// "−0.6" years, one decimal, with a true minus sign.
String yearsText(double y, {bool signed = true}) {
  final r = (y * 10).round() / 10;
  final s = r.abs().toStringAsFixed(r.abs() >= 10 ? 0 : 1);
  if (!signed) return s;
  return r < 0 ? '−$s' : (r > 0 ? '+$s' : s);
}

/// A shorter count for tight places: 12.4k.
String shortCount(int n) => n >= 10000
    ? '${(n / 1000).toStringAsFixed(n >= 100000 ? 0 : 1)}k'
    : '$n';

/// Clamps a progress share.
double share(num a, num b) => b <= 0 ? 0 : math.min(1, math.max(0, a / b));
