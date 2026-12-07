// Where a VO2 max sits among people of the same age and sex.
//
// SOURCE: Kaminsky LA, Arena R, Myers J, Peterman JE, Bonikowske AR, Harber
// MP, Medina Inojosa JR, Lavie CJ, Squires RW. "Updated Reference Standards for
// Cardiorespiratory Fitness Measured with Cardiopulmonary Exercise Testing:
// Data from the Fitness Registry and the Importance of Exercise National
// Database (FRIEND)". Mayo Clin Proc 2022;97(2):285-293.
// doi:10.1016/j.mayocp.2021.08.020 — treadmill percentiles, mL/(kg·min).
// Treadmill, not cycle: a running or walking estimate is the same exercise.
//
// Nothing here estimates a VO2 max. It places one you already have, and it
// abstains (null) without an age, a sex or a value (AGENTS.md §3.3).

/// The sex the table is read for. The registry reports men and women only.
enum NormSex { male, female }

/// The five bands, lowest first. Each covers a fifth of the people of that age
/// and sex: under the 20th percentile, 20th to 40th, and so on.
enum Vo2Band { poor, fair, good, excellent, superior }

String vo2BandName(Vo2Band b) => switch (b) {
      Vo2Band.poor => 'Poor',
      Vo2Band.fair => 'Fair',
      Vo2Band.good => 'Good',
      Vo2Band.excellent => 'Excellent',
      Vo2Band.superior => 'Superior',
    };

/// Percentiles the table gives, 90 down to 10.
const _pcts = [90, 80, 70, 60, 50, 40, 30, 20, 10];

/// Age groups 20-29 ... 80-89; one row per group, values for [_pcts].
const _men = [
  [58.6, 54.5, 51.9, 49.0, 46.5, 43.6, 40.0, 35.2, 28.6],
  [55.5, 50.0, 46.4, 43.4, 39.7, 37.0, 33.5, 29.8, 24.9],
  [50.8, 45.2, 40.9, 37.9, 35.3, 32.4, 29.7, 26.7, 22.1],
  [43.4, 38.3, 34.3, 31.8, 29.2, 26.9, 24.5, 22.2, 18.6],
  [37.1, 32.0, 28.7, 26.5, 24.6, 22.8, 20.7, 18.5, 15.8],
  [29.4, 25.9, 23.8, 22.2, 20.6, 19.1, 17.3, 15.9, 13.6],
  [22.8, 21.4, 20.0, 18.4, 17.6, 16.6, 16.1, 14.8, 12.9],
];
const _women = [
  [49.0, 44.8, 41.8, 39.0, 36.6, 34.0, 30.8, 27.2, 22.5],
  [42.1, 37.0, 33.6, 31.0, 28.3, 26.4, 24.2, 21.9, 18.6],
  [37.8, 33.0, 30.0, 27.7, 25.7, 23.9, 21.8, 19.7, 17.2],
  [32.4, 28.4, 26.3, 24.6, 22.9, 21.5, 20.1, 18.5, 16.5],
  [27.3, 24.3, 22.4, 20.9, 19.6, 18.3, 17.0, 15.4, 13.4],
  [22.8, 20.8, 19.6, 18.3, 17.2, 16.2, 15.2, 14.0, 12.3],
  [20.8, 18.4, 17.3, 16.0, 15.4, 14.7, 13.7, 12.6, 11.4],
];

/// Where one VO2 max sits: its band, the band's own range, the approximate
/// percentile and the scale for drawing the bar.
class Vo2Level {
  const Vo2Level({
    required this.band,
    required this.lo,
    required this.hi,
    required this.percentile,
    required this.edges,
    required this.vo2,
  });

  final Vo2Band band;

  /// The band's range, mL/(kg·min). [lo] is null for the lowest band and [hi]
  /// for the highest (open-ended).
  final double? lo, hi;

  /// Approximate percentile among people of the same age and sex, 1-99.
  final int percentile;

  /// Where the four band boundaries fall (20th, 40th, 60th, 80th percentile),
  /// then the scale's ends: `[scaleLo, p20, p40, p60, p80, scaleHi]`.
  final List<double> edges;

  final double vo2;

  /// Share of people at the same age and sex with a higher figure.
  int get topPercent => (100 - percentile).clamp(1, 99);
}

/// The table row for [age] (clamped to 20-89) and [sex].
List<double> _row(int age, NormSex sex) {
  final i = ((age.clamp(20, 89)) - 20) ~/ 10;
  return (sex == NormSex.male ? _men : _women)[i];
}

/// Linear percentile for [v] within the table row (values fall as the
/// percentile falls). Below the 10th or above the 90th it extends by the width
/// of the last interval and stays inside 1-99.
double _percentileOf(List<double> row, double v) {
  // row[0] = P90 ... row[8] = P10.
  if (v >= row[0]) {
    final w = row[0] - row[1];
    return (90 + 10 * ((v - row[0]) / (w * 2)).clamp(0, .9)).toDouble();
  }
  if (v <= row[8]) {
    final w = row[7] - row[8];
    return (10 - 10 * ((row[8] - v) / (w * 2)).clamp(0, .9)).toDouble();
  }
  for (var k = 0; k < 8; k++) {
    if (v <= row[k] && v >= row[k + 1]) {
      final t = (v - row[k + 1]) / (row[k] - row[k + 1]);
      return _pcts[k + 1] + t * 10;
    }
  }
  return 50;
}

/// The level of [vo2] for a person of [age] and [sex]; null without all three.
Vo2Level? vo2Level({int? age, NormSex? sex, double? vo2}) {
  if (age == null || sex == null || vo2 == null || !vo2.isFinite || vo2 <= 0) {
    return null;
  }
  if (age < 18) return null;
  final row = _row(age, sex);
  final p20 = row[7], p40 = row[5], p60 = row[3], p80 = row[1];
  final pct = _percentileOf(row, vo2).round().clamp(1, 99);
  final band = vo2 < p20
      ? Vo2Band.poor
      : vo2 < p40
          ? Vo2Band.fair
          : vo2 < p60
              ? Vo2Band.good
              : vo2 < p80
                  ? Vo2Band.excellent
                  : Vo2Band.superior;
  // The bar runs from the 10th percentile to a step past the 90th.
  final scaleLo = row[8], scaleHi = row[0] + (row[0] - row[1]);
  return Vo2Level(
    band: band,
    lo: switch (band) {
      Vo2Band.poor => null,
      Vo2Band.fair => p20,
      Vo2Band.good => p40,
      Vo2Band.excellent => p60,
      Vo2Band.superior => p80,
    },
    hi: switch (band) {
      Vo2Band.poor => p20,
      Vo2Band.fair => p40,
      Vo2Band.good => p60,
      Vo2Band.excellent => p80,
      Vo2Band.superior => null,
    },
    percentile: pct,
    edges: [scaleLo, p20, p40, p60, p80, scaleHi],
    vo2: vo2,
  );
}
