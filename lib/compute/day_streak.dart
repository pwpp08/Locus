// The day streak: how many days in a row the band was worn enough for the day
// to be scored.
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

/// The days a milestone is awarded at, then every hundred after the last.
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
enum StreakStage { none, started, fewDays, week, habit, fifty, hundred }

/// A streak's title and body line.
typedef StreakMessage = ({String title, String body});

StreakStage streakStageOf(int days) {
  if (days <= 0) return StreakStage.none;
  if (days < 5) return StreakStage.started;
  if (days < 7) return StreakStage.fewDays;
  if (days < 25) return StreakStage.week;
  if (days < 50) return StreakStage.habit;
  if (days < 100) return StreakStage.fifty;
  return StreakStage.hundred;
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
  return days + 100;
}

Iterable<int> _milestonesTo(int limit) sync* {
  yield* kStreakMilestones;
  for (var k = 400; k <= limit + 100; k += 100) {
    yield k;
  }
}

class DayStreak {
  const DayStreak({
    required this.current,
    required this.max,
    required this.started,
    required this.week,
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
  final int current;

  /// The longest run there has been, this one included.
  final int max;

  /// The first day of the current run; null when there is none.
  final DateTime? started;

  /// Monday to Sunday of the week that holds today.
  final List<StreakDay> week;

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
  // Longest run.
  final sorted = worn.toList()..sort();
  var max = 0, run = 0;
  int? prev;
  for (final o in sorted) {
    run = prev != null && o == prev + 1 ? run + 1 : 1;
    if (run > max) max = run;
    prev = o;
  }
  // The run that ends today, or yesterday while today is still open.
  var end = worn.contains(t) ? t : t - 1;
  var current = 0;
  while (worn.contains(end - current)) {
    current++;
  }
  final started = current == 0 ? null : _dayOf(end - current + 1);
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
    current: current,
    max: max < current ? current : max,
    started: started,
    week: week,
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
