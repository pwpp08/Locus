// nap_merge.dart — one nap, not two.
//
// The nap detector bridges only five minutes of waking (analytics'
// `napBridgeSec`), so a doze broken by a ten-minute stir came out as two
// "Nap?" proposals minutes apart. Detected naps whose gap is at most
// [kNapMergeGapSec] are one nap: the first start, the last end, the asleep
// and in-bed minutes summed across the parts (the gap counts as in bed), the
// lower confidence. A nap the user logged (it carries a `source`) is never
// merged.
//
// Pure and isolate-safe.

/// The longest waking (seconds) inside one nap.
const int kNapMergeGapSec = 15 * 60;

List<Map<String, dynamic>> mergeCloseNaps(
  List<Map<String, dynamic>> naps, {
  int gapSec = kNapMergeGapSec,
}) {
  if (naps.length < 2) return naps;
  int at(Map<String, dynamic> n, String k) => (n[k] as num).toInt();
  final sorted = [...naps]..sort((a, b) => at(a, 'start').compareTo(at(b, 'start')));
  final out = <Map<String, dynamic>>[sorted.first];
  for (final n in sorted.skip(1)) {
    final last = out.last;
    if (n['source'] != null ||
        last['source'] != null ||
        at(n, 'start') - at(last, 'end') > gapSec) {
      out.add(n);
      continue;
    }
    final end = at(n, 'end') > at(last, 'end') ? at(n, 'end') : at(last, 'end');
    num? sum(String k) => last[k] is num && n[k] is num
        ? (last[k] as num) + (n[k] as num)
        : null;
    final conf = [last['confidence'], n['confidence']].whereType<num>();
    final asleep = sum('duration_min');
    final inBed = ((end - at(last, 'start')) / 60).round();
    out[out.length - 1] = {
      ...last,
      'end': end,
      'duration_min': ?asleep,
      'in_bed_min': inBed,
      'efficiency': ?(asleep == null || inBed <= 0 ? null : asleep / inBed),
      'confidence': ?(conf.isEmpty ? null : conf.reduce((a, b) => a < b ? a : b)),
    };
  }
  return out;
}
