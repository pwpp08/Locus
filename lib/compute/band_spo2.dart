// The strap's OWN blood-oxygen result, read off the byte the firmware writes
// into every 1 Hz history record. Not a ratio we compute: the band runs its
// own AC/DC ratio-of-ratios on its LED channels on a scheduled overnight
// cadence and serialises the result, and this file only decides which of
// those bytes are percentages.
//
//   gen4 v24 inner[82] (`decoded_onehz.g4_u8_82`) — traced through WHOOP 4
//     firmware 41.17.4.0 (alex-holovach/life, docs/RESPIRATION-OXYGEN.md):
//     `SIGPROC:SPO2` returns 70-100 for a result, 0 for "no reading", 1-3 for
//     out-of-range results, and error bits 4/8/16/32/128 otherwise.
//   gen5/MG v18 inner[74] (`decoded_onehz.g5_u8_74`) — protocol's
//     `spo2CandidateRaw`: zero outside band-declared sleep, 95-99 on the
//     seconds it fires, and values above 128 are `128 + a value from that set`
//     — bit 7 is the same error flag gen4 sets, so those are refused too.
//
// 98 IS WITHHELD on both. The gen4 routine returns 98 as its fallback when an
// optical DC denominator is missing, and the record does not carry the ratio
// that would tell that apart from a real 98. Dropping it loses genuine 98s;
// keeping it would pull every night toward a constant. The nightly value is a
// MEDIAN of what remains, which a missing 98 moves by at most a point.
//
// This is the band's measurement, not a medical one: nothing here has been
// checked against a reference oximeter.

/// The percentage [raw] carries, or 0 when it is no reading, a status code,
/// an error-flagged value or the ambiguous 98. 0 is the substrate's absent
/// sentinel, never 0 % saturation.
int bandSpo2Percent(int? raw) {
  if (raw == null || raw < 70 || raw > 100 || raw == 98) return 0;
  return raw;
}

/// One per-second value for a decoded row that may carry either generation's
/// byte. gen4 and gen5 never both populate a row; gen5 wins if somehow both do.
int bandSpo2PercentOfRow({int? g4Byte82, int? g5Byte74}) {
  final g5 = bandSpo2Percent(g5Byte74);
  return g5 > 0 ? g5 : bandSpo2Percent(g4Byte82);
}

/// The fewest band readings a night needs before it gets a value. The strap
/// samples a handful of times a night, so one reading is a night.
const int kMinBandSpo2Readings = 1;

/// The night's blood oxygen: the median of the band's own readings in
/// [perSecond] (0 = no reading that second). A run of identical seconds is
/// counted once, so a value the firmware latches across several records does
/// not outvote the others. Null when there are fewer than
/// [kMinBandSpo2Readings] readings.
double? nightlyBandSpo2(List<int> perSecond) {
  final xs = <int>[];
  var prev = 0;
  for (final v in perSecond) {
    if (v > 0 && v != prev) xs.add(v);
    prev = v;
  }
  if (xs.length < kMinBandSpo2Readings) return null;
  xs.sort();
  final m = xs.length ~/ 2;
  return xs.length.isOdd ? xs[m].toDouble() : (xs[m - 1] + xs[m]) / 2;
}
