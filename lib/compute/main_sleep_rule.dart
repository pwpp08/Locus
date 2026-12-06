// Which of a day's sleeps is the main one.
//
// The rule is the person's: the LONGEST sleep of the day is the main sleep
// (scored, drives recovery and sleep performance), every other sleep that day
// is a nap, and nothing is deleted. A manual sleep only REPLACES the detected
// window where the two overlap (they are the same sleep, the person's word on
// when it was wins).
//
// Pure, so the rule is testable without a database.

/// What saving a manual sleep does to the day's existing main sleep.
enum ManualSleepPlan {
  /// No main sleep yet, or the two overlap: the manual window is the main
  /// sleep and the old window is gone (it was the same sleep).
  replace,

  /// A separate, longer sleep: the manual window becomes the main sleep and
  /// the old main sleep is kept as a nap.
  becomeMain,

  /// A separate, shorter sleep: the old main sleep stays and the manual
  /// window is kept as a nap.
  becomeNap,
}

/// Decide what a manual sleep [onsetSec]..[offsetSec] does to a day whose
/// current main sleep is [existingOnsetSec]..[existingOffsetSec] (both null
/// when the day has none).
///
/// Length is the window's span, the one number both sides always have (a
/// manual entry carries no measured asleep time). A tie goes to the manual
/// entry: the person who was there outranks the detector.
ManualSleepPlan planManualSleep({
  required int onsetSec,
  required int offsetSec,
  int? existingOnsetSec,
  int? existingOffsetSec,
}) {
  if (existingOnsetSec == null ||
      existingOffsetSec == null ||
      existingOffsetSec <= existingOnsetSec) {
    return ManualSleepPlan.replace;
  }
  final overlaps = onsetSec < existingOffsetSec && existingOnsetSec < offsetSec;
  if (overlaps) return ManualSleepPlan.replace;
  final manualLen = offsetSec - onsetSec;
  final existingLen = existingOffsetSec - existingOnsetSec;
  return manualLen >= existingLen
      ? ManualSleepPlan.becomeMain
      : ManualSleepPlan.becomeNap;
}
