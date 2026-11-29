// A plan for moving the body clock to another time zone, rebuilt from the
// real nights every time it is read.
//
// The clock is the published macroscopic model ([runClock], Hannay et al.
// 2019), run on the user's own nights: dark while asleep, ordinary indoor
// light awake, bright light or dimness where the plan's tasks were ticked.
// From it each day gets:
//   * a sleep window: the usual one moved an hour a day before the flight
//     (two days at most), then the destination's usual one from landing on;
//   * the light to seek and the light to avoid, placed on the model's CBTmin
//     for that night: light after the low moves the clock earlier (flying
//     east), light before it moves it later (flying west);
//   * caffeine stopped 6 h before bed, the last meal 3 h before it.
// The plan runs until the model puts the clock within an hour of its place
// at the destination.
//
// "Adapted" is measured, not modelled: two nights in a row, after landing,
// whose mid-sleep is within 60 min of the destination's usual, no more than
// an hour shorter than usual, at the usual efficiency or better (the mean
// less one standard deviation of the 14 nights before the plan).
//
// Adherence for a day is 75 points for sleeping when the plan said (full
// within 15 min, nothing past two hours) and 25 for the light tasks ticked.
//
// Times are epoch seconds; the two zones are fixed UTC offsets in minutes.
// ponytail: a daylight-saving change during the trip moves a zone by an hour
// the plan does not see; the offsets are re-read when a trip is created.

import 'dart:math' as math;

import 'body_clock.dart';

/// A night that happened.
class TravelNight {
  final int onsetSec, wakeSec;

  /// Sleep efficiency in percent; null when the night has none.
  final double? efficiency;
  const TravelNight(this.onsetSec, this.wakeSec, {this.efficiency});

  int get midSec => (onsetSec + wakeSec) ~/ 2;
  int get minutes => (wakeSec - onsetSec) ~/ 60;
}

/// A stretch of a day.
class TimeWindow {
  final int fromSec, toSec;
  const TimeWindow(this.fromSec, this.toSec);
  int get minutes => (toSec - fromSec) ~/ 60;
  bool contains(int sec) => sec >= fromSec && sec < toSec;
}

/// What the user ticked for a day.
class TravelTicks {
  final bool sought, avoided;
  const TravelTicks({this.sought = false, this.avoided = false});
}

/// Which way the clock has to go.
enum ShiftWay { earlier, later }

/// One day of the plan: the night ending this morning, the day, and tonight.
class TravelDay {
  /// The day's date at the destination, `yyyy-MM-dd`.
  final String label;
  final int wakeSec, bedSec;

  /// When the clock's low falls, by the model, around this morning.
  final int? cbtMinSec;
  final TimeWindow? seek, avoid;
  final int caffeineCutSec, lastMealSec;

  /// The day the flight leaves or lands.
  final bool flying;

  /// Before the flight: the sleep window is still being moved at home.
  final bool beforeFlight;
  const TravelDay({
    required this.label,
    required this.wakeSec,
    required this.bedSec,
    required this.cbtMinSec,
    required this.seek,
    required this.avoid,
    required this.caffeineCutSec,
    required this.lastMealSec,
    required this.flying,
    required this.beforeFlight,
  });
}

class TravelPlan {
  final ShiftWay way;

  /// How far the clock moves, minutes (positive).
  final int shiftMin;
  final List<TravelDay> days;

  /// The usual night: clock minutes after midnight in the home zone.
  final int usualBedMin, usualWakeMin;
  final int usualMinutes;
  final double? usualEffLow;
  const TravelPlan({
    required this.way,
    required this.shiftMin,
    required this.days,
    required this.usualBedMin,
    required this.usualWakeMin,
    required this.usualMinutes,
    required this.usualEffLow,
  });
}

/// Nights the plan needs before the trip, and the least it can work from.
const int kTravelUsualNights = 14, kTravelMinNights = 7;

/// How far a day's sleep moves before the flight, and for how many days.
const int kPreShiftMin = 60, kPreShiftDays = 2;

/// Light the model is given: asleep, dimmed, indoors, sought.
const double kLuxDark = 0, kLuxDim = 30, kLuxIndoor = 250, kLuxBright = 3000;

/// How long a light window runs, and the shortest worth giving.
const int kLightWindowMin = 180, kLightWindowLeastMin = 30;

/// Flying west, morning light after the low is kept off this long: it would
/// move the clock the wrong way.
const int kDelayAvoidMin = 300;

/// When caffeine and food stop, before bed.
const int kCaffeineBeforeBedMin = 360, kMealBeforeBedMin = 180;

/// The longest plan.
const int kTravelMaxDays = 14;

int _clockMin(int sec, int offsetMin) =>
    (((sec ~/ 60) + offsetMin) % 1440 + 1440) % 1440;

/// The `yyyy-MM-dd` of [sec] at [offsetMin].
String travelLabel(int sec, int offsetMin) {
  final d = DateTime.fromMillisecondsSinceEpoch((sec + offsetMin * 60) * 1000,
      isUtc: true);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// The circular mean of clock minutes.
int _meanClock(Iterable<int> mins) {
  var x = 0.0, y = 0.0;
  for (final m in mins) {
    final a = m / 1440 * 2 * math.pi;
    x += math.cos(a);
    y += math.sin(a);
  }
  final a = math.atan2(y, x);
  return ((a / (2 * math.pi) * 1440).round() % 1440 + 1440) % 1440;
}

/// The epoch second of [clockMin] at [offsetMin] on the day of [nearSec],
/// moved by whole days to fall nearest [nearSec].
int _at(int clockMin, int offsetMin, int nearSec) {
  final dayStart = ((nearSec + offsetMin * 60) ~/ 86400) * 86400 - offsetMin * 60;
  var t = dayStart + clockMin * 60;
  while (t - nearSec > 43200) {
    t -= 86400;
  }
  while (nearSec - t > 43200) {
    t += 86400;
  }
  return t;
}

/// Which way, and how far, a trip moves the clock: earlier for up to 8 h
/// east, later otherwise (beyond 8 h east, going round the other way is the
/// gentler road).
(ShiftWay, int) travelShift(int homeOffsetMin, int destOffsetMin) {
  var d = destOffsetMin - homeOffsetMin; // east positive
  while (d > 720) {
    d -= 1440;
  }
  while (d < -720) {
    d += 1440;
  }
  if (d > 0 && d <= 480) return (ShiftWay.earlier, d);
  if (d > 480) return (ShiftWay.later, 1440 - d);
  return (ShiftWay.later, -d);
}

/// The plan, from [usual] (the nights before it began, oldest first), the
/// nights since [since] (oldest first) and the ticks by day label. Null with
/// fewer than [kTravelMinNights] usual nights.
TravelPlan? buildTravelPlan({
  required List<TravelNight> usual,
  required List<TravelNight> since,
  required Map<String, TravelTicks> ticks,
  required int homeOffsetMin,
  required int destOffsetMin,
  required int departSec,
  required int arriveSec,
}) {
  if (usual.length < kTravelMinNights) return null;
  final (way, shiftMin) = travelShift(homeOffsetMin, destOffsetMin);
  final bedMin = _meanClock(usual.map((n) => _clockMin(n.onsetSec, homeOffsetMin)));
  final wakeMin = _meanClock(usual.map((n) => _clockMin(n.wakeSec, homeOffsetMin)));
  final usualMinutes =
      usual.map((n) => n.minutes).reduce((a, b) => a + b) ~/ usual.length;
  final effs = [
    for (final n in usual)
      if (n.efficiency != null) n.efficiency!,
  ];
  double? effLow;
  if (effs.length >= kTravelMinNights) {
    final mean = effs.reduce((a, b) => a + b) / effs.length;
    final sd = math.sqrt(
        effs.map((e) => (e - mean) * (e - mean)).reduce((a, b) => a + b) /
            effs.length);
    effLow = mean - sd;
  }
  final sign = way == ShiftWay.earlier ? -1 : 1;

  // The days: from the morning [kPreShiftDays] before the flight's day.
  final firstWake = _at(wakeMin, homeOffsetMin,
      departSec - kPreShiftDays * 86400 - 6 * 3600);
  final days = <({int wake, int bed, bool before, bool flying})>[];
  var wake = firstWake;
  for (var i = 0; i < kTravelMaxDays; i++) {
    final before = wake < departSec;
    int bed;
    int nextWake;
    // At home the night moves an hour a day, [kPreShiftDays] at most; from
    // the flight's day on it is the destination's (asleep on the plane if
    // that falls in the flight).
    final int moved = sign *
        math.min<int>(shiftMin, kPreShiftMin * math.min<int>(i + 1, kPreShiftDays));
    final homeBed =
        _at((bedMin + moved) % 1440, homeOffsetMin, wake + 16 * 3600);
    final atHome = homeBed + 4 * 3600 < departSec;
    bed = atHome ? homeBed : _at(bedMin, destOffsetMin, wake + 16 * 3600);
    if (bed <= wake + 8 * 3600) bed += 86400;
    // Tomorrow's wake ends the same night, moved like its bed.
    if (atHome) {
      nextWake =
          _at((wakeMin + moved) % 1440, homeOffsetMin, bed + usualMinutes * 60);
    } else {
      nextWake = _at(wakeMin, destOffsetMin, bed + usualMinutes * 60);
    }
    if (nextWake < bed + 4 * 3600) bed = nextWake - 4 * 3600;
    final flying = departSec < nextWake && arriveSec > wake;
    days.add((wake: wake, bed: bed, before: before, flying: flying));
    wake = nextWake;
  }

  // The clock: settled on the usual schedule a week, run on the real nights
  // before and since the plan began, then on the plan.
  final sleeps = <TimeWindow>[
    for (final n in [...usual, ...since]) TimeWindow(n.onsetSec, n.wakeSec),
  ];
  final nowSec = since.isEmpty ? firstWake : since.last.wakeSec;
  // Light the plan placed (future days) or the user ticked (past ones); the
  // plan's own nights join [sleeps] as the days are walked.
  final lit = <(TimeWindow, double)>[];
  double luxAt(int sec) {
    for (final (w, lux) in lit) {
      if (w.contains(sec)) return lux;
    }
    for (final w in sleeps) {
      if (w.contains(sec)) return kLuxDark;
    }
    return kLuxIndoor;
  }

  var s = ClockState.midnight16L8D;
  // A week on the usual schedule first, so the start state does not matter.
  final settleStart = _at(0, homeOffsetMin, usual.first.onsetSec - 7 * 86400);
  double usualLux(int sec) {
    final m = _clockMin(sec, homeOffsetMin);
    final asleep = bedMin < wakeMin
        ? (m >= bedMin && m < wakeMin)
        : (m >= bedMin || m < wakeMin);
    return asleep ? kLuxDark : kLuxIndoor;
  }

  s = runClock(s, settleStart, usual.first.onsetSec, usualLux);
  final usualCbt = <int>[];
  s = runClock(s, usual.first.onsetSec, days.first.wake - 12 * 3600, luxAt,
      cbtMins: usualCbt);
  // Where the low sits on a usual night, as a clock minute at home.
  final usualLows = [
    for (final t in usualCbt)
      if (t < usual.last.wakeSec) _clockMin(t, homeOffsetMin),
  ];
  // Without one, the low sits about 2.5 h before the usual wake.
  final usualCbtMin =
      usualLows.isEmpty ? (wakeMin - 150) % 1440 : _meanClock(usualLows);
  final targetCbtMin = (usualCbtMin + sign * shiftMin + 1440 * 2) % 1440;

  // Day by day: the night's low as things stand, then the day's windows,
  // then the day run on them.
  var at = days.first.wake - 12 * 3600;
  final out = <TravelDay>[];
  for (var i = 0; i < days.length; i++) {
    final d = days[i];
    final prevBed = i == 0 ? d.wake - usualMinutes * 60 : days[i - 1].bed;
    // Up to last night's bed; the low is then where the dark puts it.
    if (prevBed > at) {
      s = runClock(s, at, prevBed, luxAt);
      at = prevBed;
    }
    final low = nextCbtMin(s, at);
    final offset = d.before ? homeOffsetMin : destOffsetMin;
    TimeWindow? clip(int from, int to) {
      final a = math.max(from, d.wake), b = math.min(to, d.bed - 3600);
      return b - a >= kLightWindowLeastMin * 60 ? TimeWindow(a, b) : null;
    }

    TimeWindow? seek, avoid;
    if (low != null) {
      if (way == ShiftWay.earlier) {
        final from = math.max(low, d.wake);
        seek = clip(from, from + kLightWindowMin * 60);
        avoid = clip(low - kLightWindowMin * 60, low);
      } else {
        // Later: the evening's light, ending at tonight's low or an hour
        // before bed, and dim mornings for longer after this one's.
        // ponytail: tonight's low is taken as this morning's a day on;
        // today's light moves it a little.
        final end = math.min(low + 86400, d.bed - 3600);
        seek = clip(end - kLightWindowMin * 60, end);
        avoid = clip(low, low + kDelayAvoidMin * 60);
      }
    }
    // The day as lived: ticks where ticked, the plan's otherwise.
    final label = travelLabel(d.wake, offset);
    final t = ticks[label];
    final future = d.wake >= nowSec;
    if (seek != null && (future || (t?.sought ?? false))) {
      lit.add((seek, kLuxBright));
    }
    if (avoid != null && (future || (t?.avoided ?? false))) {
      lit.add((avoid, kLuxDim));
    }
    if (future) {
      final next =
          i + 1 < days.length ? days[i + 1].wake : d.bed + usualMinutes * 60;
      sleeps.add(TimeWindow(d.bed, next));
    }
    final end = d.bed;
    if (end > at) {
      s = runClock(s, at, end, luxAt);
      at = end;
    }
    out.add(TravelDay(
      label: label,
      wakeSec: d.wake,
      bedSec: d.bed,
      cbtMinSec: low,
      seek: seek,
      avoid: avoid,
      caffeineCutSec: d.bed - kCaffeineBeforeBedMin * 60,
      lastMealSec: d.bed - kMealBeforeBedMin * 60,
      flying: d.flying,
      beforeFlight: d.before,
    ));
    // Done once the low sits within an hour of its place at the destination,
    // after landing.
    if (low != null && d.wake > arriveSec) {
      final lowAtHome = _clockMin(low, homeOffsetMin);
      var gap = (lowAtHome - targetCbtMin).abs();
      if (gap > 720) gap = 1440 - gap;
      if (gap <= 60) break;
    }
  }
  return TravelPlan(
    way: way,
    shiftMin: shiftMin,
    days: out,
    usualBedMin: bedMin,
    usualWakeMin: wakeMin,
    usualMinutes: usualMinutes,
    usualEffLow: effLow,
  );
}

/// A day's adherence, 0–100: [night] against the plan's sleep window (75)
/// and the light tasks ticked (25). Null without a night to score.
int? travelAdherence(TravelDay day, TravelDay? previous, TravelNight? night,
    TravelTicks ticks) {
  if (night == null) return null;
  final plannedBed = previous?.bedSec ?? night.onsetSec;
  final bedGap = (night.onsetSec - plannedBed).abs() / 60;
  final wakeGap = (night.wakeSec - day.wakeSec).abs() / 60;
  final gap = previous == null ? wakeGap : (bedGap + wakeGap) / 2;
  final timing = (1 - (gap - 15) / 105).clamp(0.0, 1.0);
  final tasks = [
    if (day.seek != null) ticks.sought,
    if (day.avoid != null) ticks.avoided,
  ];
  if (tasks.isEmpty) return (timing * 100).round();
  final done = tasks.where((t) => t).length / tasks.length;
  return (timing * 75 + done * 25).round();
}

/// The night that ended on [day]'s morning, if one did.
TravelNight? nightOf(TravelDay day, List<TravelNight> nights) {
  for (final n in nights) {
    if ((n.wakeSec - day.wakeSec).abs() <= 6 * 3600) return n;
  }
  return null;
}

/// The day the user adapted: the second of two nights in a row, after
/// landing, that pass all three checks. Null until then.
String? adaptedOn(TravelPlan plan, List<TravelNight> nights, int arriveSec,
    int destOffsetMin) {
  var run = 0;
  final effLow = plan.usualEffLow;
  final destMid = (plan.usualBedMin +
          ((plan.usualWakeMin - plan.usualBedMin + 1440) % 1440) ~/ 2) %
      1440;
  for (final n in nights) {
    if (n.wakeSec <= arriveSec) continue;
    var gap = (_clockMin(n.midSec, destOffsetMin) - destMid).abs();
    if (gap > 720) gap = 1440 - gap;
    final ok = gap <= 60 &&
        n.minutes >= plan.usualMinutes - 60 &&
        effLow != null &&
        n.efficiency != null &&
        n.efficiency! >= effLow;
    run = ok ? run + 1 : 0;
    if (run >= 2) return travelLabel(n.wakeSec, destOffsetMin);
  }
  return null;
}
