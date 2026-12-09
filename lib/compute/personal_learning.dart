// personal_learning.dart — what the app learns from the person's own answers.
//
// Two small models, both on-device, both silent until they have enough of the
// person's own examples and both shrinking back to the generic rules when
// they do not:
//
//  * [PersonalBoutModel] — what a detected bout was. Every session the person
//    kept (named a detected bout, or logged one by hand) is a labelled
//    example of what that sport looks like on THEIR wrist: heart rate against
//    reserve and its spread, how still the wrist is, cadence, length, and when
//    in the week. A new bout is typed after its nearest labelled examples, and
//    only when they agree and sit close. The rules in activity_classifier.dart
//    are the fallback, and their answer stands wherever this one abstains.
//
//  * [SleepShift] — where the person puts the edges of their night. Each time
//    they edit a detected night (or confirm one untouched) the detected and
//    the answered window are kept; when the same shift shows up night after
//    night, later detections are moved by it. Nights the person set are never
//    touched: their word outranks any model.
//
// Pure and isolate-safe: plain values in, plain values out. The ledgers that
// hold the examples live in data/personal_ledger.dart.

import 'dart:math' as math;

import 'activity_classifier.dart' show BoutFeatures, sportKey, kUnknownSport;

// ── activities ───────────────────────────────────────────────────────────────

/// One labelled bout: [label] is the sport the person gave it, [v] its
/// feature vector ([boutVector]), [id] the session it came from (so one
/// session is one example however many times its day is derived).
class BoutExample {
  const BoutExample(this.id, this.label, this.v, this.at);
  final String id, label;
  final List<double?> v;

  /// Epoch second the bout began, for keeping the newest when the ledger is
  /// full.
  final int at;

  Map<String, dynamic> toJson() => {'i': id, 'l': label, 'v': v, 't': at};

  static BoutExample? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['i'], label = j['l'], v = j['v'], at = j['t'];
    if (id is! String || label is! String || v is! List || at is! num) {
      return null;
    }
    if (v.length != kBoutDims) return null;
    return BoutExample(
      id,
      label,
      [for (final x in v) x is num ? x.toDouble() : null],
      at.toInt(),
    );
  }
}

/// The number of dimensions of a [boutVector].
const int kBoutDims = 10;

/// How each dimension is weighted in a distance, so that no one scale
/// dominates: the heart's three, the wrist's two, steps, length, and the
/// time of the week (a clock as sine and cosine, so 23:50 sits next to
/// 00:10, and weekday against weekend).
const List<double> _w = [1.6, 1.0, 1.4, 1.4, 1.0, 1.0, 0.8, 0.45, 0.45, 0.3];

/// [f] as a point: nulls where the bout has no reading (a bout without a
/// wrist trace is not "very still").
List<double?> boutVector(BoutFeatures f) {
  final d = DateTime.fromMillisecondsSinceEpoch(f.startSec * 1000);
  final tod = (d.hour * 60 + d.minute) / 1440 * 2 * math.pi;
  final c = f.cadence;
  return [
    f.hrrMean.clamp(0.0, 1.2),
    f.hrrPeak.clamp(0.0, 1.2),
    // The spread of an interval session is ~4x a steady one's: scaled up so
    // it carries as much as the level does.
    (f.hrrSd * 3).clamp(0.0, 1.2),
    f.stillShare,
    f.motionMedian == null ? null : (f.motionMedian! * 2.5).clamp(0.0, 1.2),
    c == null ? null : (c / 150).clamp(0.0, 1.3),
    // 5 minutes → 0, 4 hours → 1, on a log scale: a 45-minute and a
    // 60-minute session are close, a 10-minute and a 2-hour one are not.
    (math.log(math.max(f.minutes, 5) / 5) / math.log(48)).clamp(0.0, 1.0),
    math.cos(tod),
    math.sin(tod),
    d.weekday >= DateTime.saturday ? 1.0 : 0.0,
  ];
}

/// Distance between two vectors over the dimensions both have, or null when
/// they share fewer than [minShared] (too little in common to compare).
double? boutDistance(List<double?> a, List<double?> b, {int minShared = 5}) {
  var sum = 0.0, wsum = 0.0, shared = 0;
  for (var i = 0; i < kBoutDims; i++) {
    final x = a[i], y = b[i];
    if (x == null || y == null) continue;
    shared++;
    sum += _w[i] * (x - y) * (x - y);
    wsum += _w[i];
  }
  if (shared < minShared || wsum == 0) return null;
  return math.sqrt(sum / wsum);
}

/// The person's own sports, as nearest neighbours of what they have labelled.
class PersonalBoutModel {
  PersonalBoutModel(Iterable<BoutExample> examples)
      : examples = [
          for (final e in examples)
            if (e.label.isNotEmpty && sportKey(e.label) != kUnknownSport) e,
        ];

  final List<BoutExample> examples;

  /// Labelled bouts needed in all, and of one sport, before it names anything.
  static const int minTotal = 6, minPerLabel = 3;

  /// The neighbours looked at, and how far (in [boutDistance]) one may sit.
  static const int k = 5;
  static const double maxDistance = .30;

  /// The share of the neighbours' (nearness-weighted) vote the winner needs.
  static const double minShare = .7;

  /// The sport for [f], or null when the person's examples cannot say: too
  /// few, none close, or close ones that disagree.
  String? predict(BoutFeatures f) {
    if (examples.length < minTotal) return null;
    final per = <String, int>{};
    for (final e in examples) {
      per[sportKey(e.label)] = (per[sportKey(e.label)] ?? 0) + 1;
    }
    final v = boutVector(f);
    final near = <(double, String)>[];
    for (final e in examples) {
      final d = boutDistance(v, e.v);
      if (d != null && d <= maxDistance) near.add((d, sportKey(e.label)));
    }
    if (near.isEmpty) return null;
    near.sort((a, b) => a.$1.compareTo(b.$1));
    final votes = <String, double>{};
    var total = 0.0;
    for (final (d, label) in near.take(k)) {
      final w = 1 / (d + .05);
      votes[label] = (votes[label] ?? 0) + w;
      total += w;
    }
    String? best;
    var bestVote = 0.0;
    for (final e in votes.entries) {
      if (e.value > bestVote) {
        best = e.key;
        bestVote = e.value;
      }
    }
    if (best == null || (per[best] ?? 0) < minPerLabel) return null;
    return bestVote / total >= minShare ? best : null;
  }
}

/// The ledger's rows after adding [added]: one example per id (a re-derived
/// day replaces its own), the newest [cap] kept.
List<BoutExample> mergeBoutExamples(
  Iterable<BoutExample> existing,
  Iterable<BoutExample> added, {
  int cap = 400,
}) {
  final byId = {for (final e in existing) e.id: e};
  for (final e in added) {
    byId[e.id] = e;
  }
  final all = byId.values.toList()..sort((a, b) => b.at.compareTo(a.at));
  return all.length > cap ? all.sublist(0, cap) : all;
}

// ── sleep ────────────────────────────────────────────────────────────────────

/// One night the person answered: the window the detector had (without any
/// shift this model had added) and the window they gave. A night they
/// confirmed as it was is the same window twice, and counts as evidence that
/// the detection was right.
class SleepCorrection {
  const SleepCorrection({
    required this.day,
    required this.autoOn,
    required this.autoOff,
    required this.userOn,
    required this.userOff,
    required this.edited,
  });
  final String day;
  final int autoOn, autoOff, userOn, userOff;

  /// False for a night confirmed untouched.
  final bool edited;

  int get onsetDiff => userOn - autoOn;
  int get wakeDiff => userOff - autoOff;

  Map<String, dynamic> toJson() => {
        'd': day,
        'a': autoOn,
        'b': autoOff,
        'u': userOn,
        'w': userOff,
        'e': edited,
      };

  static SleepCorrection? fromJson(Object? j) {
    if (j is! Map) return null;
    final d = j['d'], a = j['a'], b = j['b'], u = j['u'], w = j['w'];
    if (d is! String || a is! num || b is! num || u is! num || w is! num) {
      return null;
    }
    return SleepCorrection(
      day: d,
      autoOn: a.toInt(),
      autoOff: b.toInt(),
      userOn: u.toInt(),
      userOff: w.toInt(),
      edited: j['e'] == true,
    );
  }
}

/// The ledger after recording [c]: one row a day (the first detection is kept
/// as the detector's window, the latest answer as the person's), newest
/// [cap] days.
List<SleepCorrection> recordCorrection(
  Iterable<SleepCorrection> existing,
  SleepCorrection c, {
  int cap = 120,
}) {
  final byDay = {for (final e in existing) e.day: e};
  final prior = byDay[c.day];
  byDay[c.day] = prior == null
      ? c
      : SleepCorrection(
          day: c.day,
          autoOn: prior.autoOn,
          autoOff: prior.autoOff,
          userOn: c.userOn,
          userOff: c.userOff,
          edited: prior.edited || c.edited,
        );
  final all = byDay.values.toList()..sort((a, b) => b.day.compareTo(a.day));
  return all.length > cap ? all.sublist(0, cap) : all;
}

/// How far detections are moved for this person, in seconds (positive =
/// later), at the start and at the end of the night.
class SleepShift {
  const SleepShift(this.onsetSec, this.wakeSec, this.nights);
  final int onsetSec, wakeSec, nights;

  /// Corrections needed (and of them, edited ones) before anything moves.
  static const int minNights = 5, minEdited = 3;

  /// The most a night is ever moved by this model, at either edge.
  static const int maxSec = 45 * 60;

  /// A shift under this is noise, not a habit.
  static const int minSec = 5 * 60;

  /// The window [onset, wake] moved, or null when this changes nothing or
  /// would leave an implausible night (under three hours, over sixteen).
  ({int onsetSec, int offsetSec})? apply(int onset, int wake) {
    if (onsetSec == 0 && wakeSec == 0) return null;
    final on = onset + onsetSec, off = wake + wakeSec;
    final len = off - on;
    if (len < 3 * 3600 || len > 16 * 3600) return null;
    return (onsetSec: on, offsetSec: off);
  }
}

/// The shift the person's corrections of the last [days] days support, or
/// null while they do not. Each edge is judged on its own: its median
/// correction, shrunk toward zero while there are few nights, and only when
/// at least 70 % of the nights that moved it moved it the same way.
SleepShift? learnSleepShift(
  Iterable<SleepCorrection> corrections, {
  required int nowSec,
  int days = 90,
}) {
  final since = nowSec - days * 86400;
  final recent = [
    for (final c in corrections)
      if (c.userOff >= since) c,
  ];
  if (recent.length < SleepShift.minNights) return null;
  if (recent.where((c) => c.edited).length < SleepShift.minEdited) return null;
  final on = _edge([for (final c in recent) c.onsetDiff]);
  final off = _edge([for (final c in recent) c.wakeDiff]);
  if (on == 0 && off == 0) return null;
  return SleepShift(on, off, recent.length);
}

int _edge(List<int> diffs) {
  final sorted = [...diffs]..sort();
  final median = sorted.length.isOdd
      ? sorted[sorted.length ~/ 2].toDouble()
      : (sorted[sorted.length ~/ 2 - 1] + sorted[sorted.length ~/ 2]) / 2;
  if (median.abs() < SleepShift.minSec) return 0;
  // Of the nights that moved this edge at all, how many moved it the way the
  // median does.
  final moved = diffs.where((d) => d.abs() >= SleepShift.minSec).toList();
  if (moved.isEmpty) return 0;
  final agree = moved.where((d) => d.sign == median.sign).length;
  if (agree / moved.length < .7) return 0;
  final shrink = diffs.length / (diffs.length + 3);
  final v = (median * shrink).round();
  if (v.abs() < SleepShift.minSec) return 0;
  return v.clamp(-SleepShift.maxSec, SleepShift.maxSec);
}
