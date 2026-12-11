// The menstrual cycle, read from logged period days.
//
// A CYCLE runs from the first day of one run of period days to the day before
// the next run starts. Its length, the period's length and the spread between
// cycles are the person's own arithmetic. Phases are ESTIMATES: menstrual
// while the period lasts; ovulatory on the estimated ovulation day ±1, which
// is a logged ovulation when there is one and otherwise cycle length − 14
// (the luteal phase is the steadier half); follicular between; luteal after.
// This is never a fertile window and never contraception: the screens say
// "estimated", and under hormonal contraception there is no ovulation to
// estimate, so no phase at all.

enum CyclePhase { menstrual, follicular, ovulatory, luteal }

extension CyclePhaseLabel on CyclePhase {
  String get label => switch (this) {
        CyclePhase.menstrual => 'Menstrual',
        CyclePhase.follicular => 'Follicular',
        CyclePhase.ovulatory => 'Ovulatory',
        CyclePhase.luteal => 'Luteal',
      };

  String get letter => label[0];
}

DateTime dayOf(String s) {
  final d = DateTime.parse(s);
  return DateTime(d.year, d.month, d.day);
}

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}'
    '-${d.day.toString().padLeft(2, '0')}';

DateTime plusDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;

/// One cycle: its start, its period's length and (for a finished one) its
/// length.
class Cycle {
  final DateTime start;
  final int periodDays;

  /// Null for the current cycle.
  final int? length;

  /// The logged ovulation in it, if any.
  final DateTime? ovulation;
  const Cycle(this.start, this.periodDays, {this.length, this.ovulation});

  bool get current => length == null;
  DateTime? get end => length == null ? null : plusDays(start, length! - 1);
}

int _median(List<int> xs) {
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : ((s[m - 1] + s[m]) / 2).round();
}

class CycleModel {
  /// Every cycle, oldest first; the last is the current one.
  final List<Cycle> cycles;

  /// The typical cycle length: the median of finished cycles, or the setup's
  /// answer while fewer than two are logged.
  final int cycleLength;

  /// The typical period length (median), or 5 before any is logged.
  final int periodLength;

  /// How far finished cycle lengths spread (max − min), or null below two.
  final int? variation;

  /// Whether phases are estimated at all (no hormonal contraception).
  final bool phases;

  final Set<String> periodDays, ovulationDays;

  CycleModel._(this.cycles, this.cycleLength, this.periodLength,
      this.variation, this.phases, this.periodDays, this.ovulationDays);

  factory CycleModel.from({
    required Set<String> period,
    Set<String> ovulation = const {},
    Set<String> hidden = const {},
    int settingLength = 28,
    bool phases = true,
  }) {
    final days = [for (final d in period) dayOf(d)]..sort();
    final runs = <(DateTime, int)>[];
    for (final d in days) {
      if (runs.isNotEmpty &&
          daysBetween(plusDays(runs.last.$1, runs.last.$2 - 1), d) == 1) {
        runs[runs.length - 1] = (runs.last.$1, runs.last.$2 + 1);
      } else {
        runs.add((d, 1));
      }
    }
    final ovs = [for (final o in ovulation) dayOf(o)]..sort();
    final cycles = <Cycle>[];
    for (var i = 0; i < runs.length; i++) {
      final start = runs[i].$1;
      final next = i + 1 < runs.length ? runs[i + 1].$1 : null;
      final length = next == null ? null : daysBetween(start, next);
      final ov = ovs
          .where((o) =>
              !o.isBefore(start) && (next == null || o.isBefore(next)))
          .firstOrNull;
      if (hidden.contains(dayKey(start))) continue;
      cycles.add(Cycle(start, runs[i].$2, length: length, ovulation: ov));
    }
    final lengths = [
      for (final c in cycles)
        if (c.length != null && c.length! >= 15 && c.length! <= 60) c.length!,
    ];
    final cl = lengths.length >= 2 ? _median(lengths) : settingLength;
    final pl = cycles.isEmpty
        ? 5
        : _median([for (final c in cycles) c.periodDays]);
    final variation = lengths.length >= 2
        ? (lengths.reduce((a, b) => a > b ? a : b) -
            lengths.reduce((a, b) => a < b ? a : b))
        : null;
    return CycleModel._(cycles, cl, pl, variation, phases, period, ovulation);
  }

  Cycle? get currentCycle => cycles.isEmpty ? null : cycles.last;

  /// The cycle [d] falls in, or null before the first logged period.
  Cycle? cycleOn(DateTime d) {
    for (var i = cycles.length - 1; i >= 0; i--) {
      if (!d.isBefore(cycles[i].start)) {
        final c = cycles[i];
        if (c.length != null && daysBetween(c.start, d) >= c.length!) {
          return null;
        }
        return c;
      }
    }
    return null;
  }

  /// Day of the cycle (1 = first period day), or null.
  int? cycleDay(DateTime d) {
    final c = cycleOn(d);
    return c == null ? null : daysBetween(c.start, d) + 1;
  }

  /// The estimated ovulation day of [c], counted from 1.
  int ovulationDay(Cycle c) {
    if (c.ovulation != null) return daysBetween(c.start, c.ovulation!) + 1;
    final len = c.length ?? cycleLength;
    final lo = c.periodDays + 2;
    return (len - 14).clamp(lo, len < lo ? lo : len);
  }

  /// The estimated phase of [d]; null before the first period or when phases
  /// are off. Days past the current cycle's predicted end stay luteal.
  CyclePhase? phaseOn(DateTime d) {
    final c = cycleOn(d);
    if (c == null) return null;
    final n = daysBetween(c.start, d) + 1;
    if (n <= c.periodDays) return CyclePhase.menstrual;
    if (!phases) return null;
    final ov = ovulationDay(c);
    if ((n - ov).abs() <= 1) return CyclePhase.ovulatory;
    return n < ov ? CyclePhase.follicular : CyclePhase.luteal;
  }

  /// The predicted next period, as (first possible day, last possible day).
  (DateTime, DateTime)? nextPeriod() {
    final c = currentCycle;
    if (c == null) return null;
    final spread = ((variation ?? 4) / 2).ceil().clamp(1, 7);
    return (
      plusDays(c.start, cycleLength - spread),
      plusDays(c.start, cycleLength + spread),
    );
  }

  /// Whether [d] is a possible period start (the dashed circles).
  bool possibleStart(DateTime d) {
    final n = nextPeriod();
    if (n == null) return false;
    return !d.isBefore(n.$1) && !d.isAfter(n.$2);
  }

  /// A cycle length, period length or variation reads regular in the usual
  /// adult span (21–35 days; 2–7; up to 7 between cycles).
  bool get lengthRegular => cycleLength >= 21 && cycleLength <= 35;
  bool get periodRegular => periodLength >= 2 && periodLength <= 7;
  bool get variationRegular => (variation ?? 0) <= 7;
}
