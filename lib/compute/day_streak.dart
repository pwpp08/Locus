// The day streak: how many days in a row the band was worn enough for the day
// to be scored.
//
// A missed day does not end the streak: it freezes it (see [dayStreakFrom]).
//
// A day counts when its `worn_min` reaches [kStreakWornMinutes]: half a day on
// the wrist is what it takes for sleep, strain and recovery to have something
// to stand on. Today counts as soon as it has that much; until then the streak
// runs through yesterday, so a morning before the band has logged anything does
// not break it.
//
// [dayStreakFrom] is pure; [loadDayStreak] only reads the repository and hands
// the figures to it.

import '../data/day_label.dart';
import '../data/local_repository.dart';

/// Minutes of wear that make a day count: half a day.
const kStreakWornMinutes = 720.0;

/// Worn days in a row after a miss that restore a frozen streak.
const kStreakRestoreDays = 7;

/// The days a milestone is awarded at, then every hundred up to a thousand
/// and every thousand after that.
const kStreakMilestones = [5, 10, 25, 50, 100, 150, 200, 250, 365];

/// One day of the week row.
enum StreakDay {
  /// Worn enough: a flame.
  worn,

  /// A day gone by without enough wear: a cross.
  missed,

  /// Today, with not enough wear yet: still open, drawn like a coming day.
  pending,

  /// A day still to come.
  future,
}

/// Where the streak is in its life; picks the message under the figures.
enum StreakStage { none, started, fewDays, week, habit, fifty, hundred, thousand }

/// A streak's title and body line.
typedef StreakMessage = ({String title, String body});

StreakStage streakStageOf(int days) {
  if (days <= 0) return StreakStage.none;
  if (days < 5) return StreakStage.started;
  if (days < 7) return StreakStage.fewDays;
  if (days < 25) return StreakStage.week;
  if (days < 50) return StreakStage.habit;
  if (days < 100) return StreakStage.fifty;
  if (days < 1000) return StreakStage.hundred;
  return StreakStage.thousand;
}

/// The words for a stage, in this app's own voice.
StreakMessage streakMessageOf(StreakStage s) => switch (s) {
  StreakStage.none => (
    title: 'Light the first flame',
    body: 'Wear your band for most of today and the count begins. It only '
        'asks that the band stays on.',
  ),
  StreakStage.started => (
    title: 'First flame',
    body: 'A streak is under way. Keep the band on through the day and the '
        'night and your numbers get easier to trust.',
  ),
  StreakStage.fewDays => (
    title: 'Warming up',
    body: 'Several days in a row now. Patterns in your sleep and recovery '
        'start to show once the data runs unbroken.',
  ),
  StreakStage.week => (
    title: 'A steady rhythm',
    body: 'More than a week of unbroken wear. Your baselines are getting '
        'sharper with every day you add.',
  ),
  StreakStage.habit => (
    title: 'This is a habit',
    body: 'Weeks of continuous data make trends in your health visible and '
        'make each new reading mean more.',
  ),
  StreakStage.fifty => (
    title: 'Hard to break',
    body: 'Fifty days and counting. Few people keep this up, and it gives '
        'you a long, honest record to learn from.',
  ),
  StreakStage.hundred => (
    title: 'Part of your routine',
    body: 'Over a hundred days of wear. Your own history is now the best '
        'guide to what changes your body.',
  ),
  StreakStage.thousand => (
    title: 'Years of data',
    body: 'A thousand days and more of unbroken wear. Very few records of a '
        'body run this deep, and every new day makes it more your own.',
  ),
};

/// The last milestone at or below [days]; 0 before the first.
int milestoneReached(int days) {
  var m = 0;
  for (final k in _milestonesTo(days + 1)) {
    if (k <= days) m = k;
  }
  return m;
}

/// The first milestone above [days].
int milestoneAfter(int days) {
  for (final k in _milestonesTo(days + 101)) {
    if (k > days) return k;
  }
  return (days ~/ 1000 + 1) * 1000;
}

Iterable<int> _milestonesTo(int limit) sync* {
  yield* kStreakMilestones;
  // Every hundred up to a thousand, every thousand after it.
  for (var k = 400; k <= 1000 && k <= limit + 100; k += 100) {
    yield k;
  }
  for (var k = 2000; k <= limit + 1000; k += 1000) {
    yield k;
  }
}

class DayStreak {
  const DayStreak({
    required this.current,
    required this.max,
    required this.started,
    required this.week,
    this.frozen = false,
    this.restoreDays = 0,
    this.totalWorn = 0,
  });

  /// No wear on record at all.
  static const empty = DayStreak(
    current: 0,
    max: 0,
    started: null,
    week: [
      StreakDay.pending,
      StreakDay.pending,
      StreakDay.pending,
      StreakDay.pending,
      StreakDay.pending,
      StreakDay.pending,
      StreakDay.pending,
    ],
  );

  /// Days in the run that ends today, or yesterday while today is still open.
  /// While [frozen] it is the count the freeze is holding.
  final int current;

  /// The longest run there has been, this one included.
  final int max;

  /// The first day of the current (or frozen) run; null when there is none.
  final DateTime? started;

  /// Monday to Sunday of the week that holds today.
  final List<StreakDay> week;

  /// A day was missed and the count is held until the band has been worn
  /// [kStreakRestoreDays] days in a row. Missing a day again ends it.
  final bool frozen;

  /// While [frozen]: worn days in a row since the miss, 0 to
  /// [kStreakRestoreDays] - 1.
  final int restoreDays;

  /// Days with enough wear since the first day on record.
  final int totalWorn;

  /// The milestone last reached (0 before the first) and the one after.
  int get milestone => milestoneReached(current);
  int get nextMilestone => milestoneAfter(current);
  int get daysToNext => nextMilestone - current;

  /// How far along the way from [milestone] to [nextMilestone].
  double get progress =>
      ((current - milestone) / (nextMilestone - milestone)).clamp(0.0, 1.0);

  StreakStage get stage => streakStageOf(current);
}

int _ordinal(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;

int? _ordinalOfLabel(String label) {
  final p = label.split('-');
  if (p.length != 3) return null;
  final y = int.tryParse(p[0]), m = int.tryParse(p[1]), d = int.tryParse(p[2]);
  if (y == null || m == null || d == null) return null;
  return _ordinal(DateTime(y, m, d));
}

DateTime _dayOf(int ordinal) {
  final u = DateTime.fromMillisecondsSinceEpoch(ordinal * 86400000, isUtc: true);
  return DateTime(u.year, u.month, u.day);
}

/// The streak from worn minutes by day label ('YYYY-MM-DD'), as of [today].
///
/// Days are walked from the first one on record. A worn day extends a run. A
/// missed day freezes it: the count is held, and the band has to be worn
/// [kStreakRestoreDays] days in a row after it to restore the run (the held
/// count plus those days). A miss during that stretch ends the run for good
/// and the count is 0. A day gone by with no entry is a missed day. Today
/// counts as soon as it is worn enough; until then it is open and changes
/// nothing, so a morning before the band has logged anything never freezes or
/// breaks a streak.
DayStreak dayStreakFrom(
  Map<String, double> wornByDay,
  DateTime today, {
  double minWorn = kStreakWornMinutes,
}) {
  final worn = <int>{};
  for (final e in wornByDay.entries) {
    final o = _ordinalOfLabel(e.key);
    if (o != null && e.value >= minWorn) worn.add(o);
  }
  final t = _ordinal(today);
  var run = 0; // the active run, or the count a freeze holds
  var frozen = false;
  var restore = 0; // worn days in a row since the freeze
  var best = 0;
  int? runStart;
  if (worn.isNotEmpty) {
    final first = worn.reduce((a, b) => a < b ? a : b);
    for (var d = first; d <= t; d++) {
      final isWorn = worn.contains(d);
      if (!isWorn && d == t) break; // today is still open
      if (isWorn) {
        if (frozen) {
          restore++;
          if (restore >= kStreakRestoreDays) {
            run += restore;
            frozen = false;
            restore = 0;
          }
        } else {
          if (run == 0) runStart = d;
          run++;
        }
      } else if (frozen) {
        // Missed again while restoring: gone.
        run = 0;
        frozen = false;
        restore = 0;
        runStart = null;
      } else if (run > 0) {
        frozen = true;
        restore = 0;
      }
      if (run > best) best = run;
    }
  }
  // Monday of this week.
  final monday = t - (_dayOf(t).weekday - DateTime.monday);
  final week = <StreakDay>[
    for (var i = 0; i < 7; i++)
      worn.contains(monday + i)
          ? StreakDay.worn
          : monday + i > t
              ? StreakDay.future
              : monday + i == t
                  ? StreakDay.pending
                  : StreakDay.missed,
  ];
  return DayStreak(
    current: run,
    max: best,
    started: run == 0 || runStart == null ? null : _dayOf(runStart),
    week: week,
    frozen: frozen,
    restoreDays: frozen ? restore : 0,
    totalWorn: worn.length,
  );
}

/// Reads the worn-minutes series and works the streak out as of [now].
Future<DayStreak> loadDayStreak(LocalRepository repo, {DateTime? now}) async {
  final today = now ?? DateTime.now();
  final worn = <String, double>{};
  try {
    final chart = await repo.getChart('worn_min');
    for (final p in (chart['points'] as List?) ?? const []) {
      if (p is! Map) continue;
      final t = p['t'], v = p['v'];
      if (t is! num || v is! num) continue;
      worn[dayLabelOf(DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000))] =
          v.toDouble();
    }
  } catch (_) {
    // No series yet: an empty streak, not an error.
  }
  return dayStreakFrom(worn, today);
}
