// band_motion_steps.dart — an ESTIMATE of the day's steps from the band's own
// motion, shown beside the real count and never in place of it.
//
// The band's 24/7 stream is 1 Hz, and gait is 1.4–2.3 Hz, so steps cannot be
// COUNTED off it (see `phone_pedometer.dart`). What 1 Hz can see is WHEN the
// wrist moves the way it moves while walking. So this estimate is:
//
//   minutes the band's motion looks like walking × your own cadence
//
// and both halves are learned from the same day's REAL counts: the minutes the
// phone (or the band's 100 Hz pedometer) counted steps say what walking looks
// like in this band's motion signal (`dynAmp`), and what cadence it runs at.
// With too little walking counted that day to learn from, or a motion signal
// that does not separate walking from sitting, it abstains with a reason.
//
// It answers "what did the band see" — useful on a day the phone sat on a desk
// — and it is labelled as an estimate wherever it shows. It never feeds the
// day's step total, calories or anything else.
//
// Pure and isolate-safe: no I/O, no clock.

import 'step_cadence.dart';

/// Bumped whenever the estimate's arithmetic changes.
const String kBandMotionStepsMethod = 'band_motion_v1';

/// Minutes of counted walking the day needs before it can teach the model.
const int kBandStepsMinCalibrationMin = 10;

/// A minute with at least this many counted steps per minute is walking.
const double kBandStepsWalkingSpm = 60;

/// A minute with fewer than this many valid 1 Hz samples is skipped.
const int kBandStepsMinSamples = 30;

/// Walking's typical motion must sit at least this far (ratio) above the
/// still minutes' for the two to be told apart at all.
const double kBandStepsMinSeparation = 1.25;

/// One minute of the band's motion: its start (epoch seconds), how many valid
/// samples fed it, and its dynamic amplitude in g.
typedef BandMotionMinute = ({int startSec, int samples, double dynAmp});

double _median(List<double> v) {
  final s = [...v]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

/// The estimate for one day, as the `steps.band_motion` map the bundle carries.
///
/// [minutes] is the day's motion series; [spans] the day's resolved, credited
/// step windows (`[startSec, endSec, steps]`, the same shape the energy pass
/// reads). Returns `{'value': null, 'reason': ...}` when it abstains.
Map<String, dynamic> bandMotionStepEstimate(
  List<BandMotionMinute> minutes,
  List<List<int>> spans,
) {
  Map<String, dynamic> abstain(String reason) => {
        'value': null,
        'reason': reason,
        'method': kBandMotionStepsMethod,
      };
  final valid = [
    for (final m in minutes)
      if (m.samples >= kBandStepsMinSamples && m.dynAmp.isFinite) m,
  ];
  if (valid.isEmpty) return abstain('no_band_motion');
  final counted = cadenceSpmForMinutes(
    [for (final m in valid) m.startSec ~/ 60],
    spans,
  );
  final walkAmp = <double>[], walkSpm = <double>[], stillAmp = <double>[];
  for (var i = 0; i < valid.length; i++) {
    final spm = counted[i];
    if (spm != null && spm >= kBandStepsWalkingSpm) {
      walkAmp.add(valid[i].dynAmp);
      walkSpm.add(spm);
    } else if (spm == null || spm < 5) {
      stillAmp.add(valid[i].dynAmp);
    }
  }
  if (walkAmp.length < kBandStepsMinCalibrationMin) {
    return abstain('too_little_counted_walking');
  }
  if (stillAmp.isEmpty) return abstain('no_still_minutes');
  final walk = _median(walkAmp);
  final still = _median(stillAmp);
  if (!(walk > 0) || walk < still * kBandStepsMinSeparation) {
    return abstain('walking_not_separable');
  }
  // Halfway between the two, so a minute counts when it looks more like this
  // day's walking than this day's sitting.
  final threshold = (walk + still) / 2;
  final cadence = _median(walkSpm);
  var walkingMin = 0;
  for (final m in valid) {
    if (m.dynAmp >= threshold) walkingMin++;
  }
  return {
    'value': (walkingMin * cadence).round(),
    'walking_min': walkingMin,
    'cadence_spm': cadence.round(),
    'calibration_min': walkAmp.length,
    'method': kBandMotionStepsMethod,
  };
}
