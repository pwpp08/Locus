// ongoing_bout.dart — is a detected workout still going, or over?
//
// The detector ends a bout where the heart rate falls and the wrist goes
// quiet. That is also what the rest between two sets of weightlifting looks
// like, so a bout whose end sits at the edge of the data may be half done: the
// 2026-12-09 report was "Workout Detected: volleyball" for a lifting session
// that was only half through. A bout is called finished only after a stretch
// of calm data has followed its end, and until then it is ongoing (or, when
// the data is too old to say, unknown).
//
// Pure: both clocks are passed in, nothing is read.

/// How much data after a bout's last active second must exist, and be calm,
/// before the bout is called finished. Longer than a rest between sets.
const int kBoutQuietSec = 10 * 60;

/// The newest the data may lag the phone's clock for a bout to count as
/// happening now. A band that last synced an hour ago says nothing about
/// this minute.
const int kBoutFreshEdgeSec = 5 * 60;

/// A bout whose last second is further back than this is over, whatever the
/// data edge says (the edge can be stuck behind a band that is not in range).
const int kBoutStaleSec = 45 * 60;

enum BoutState {
  /// The data stops right after the bout and is fresh: it may still be going.
  ongoing,

  /// Enough calm data follows the bout: it is over.
  settled,

  /// The data edge is old and has not run far enough past the bout to tell.
  /// Nothing is said yet; a later derive decides.
  unknown,
}

BoutState boutState({
  required int endSec,
  required int dataEdgeSec,
  required int nowSec,
}) {
  if (dataEdgeSec - endSec >= kBoutQuietSec) return BoutState.settled;
  if (nowSec - endSec >= kBoutStaleSec) return BoutState.settled;
  if (nowSec - dataEdgeSec <= kBoutFreshEdgeSec) return BoutState.ongoing;
  return BoutState.unknown;
}
