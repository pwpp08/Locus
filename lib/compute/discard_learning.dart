// discard_learning.dart — what the person keeps saying no to.
//
// A discarded proposal used to teach nothing beyond its own window: the same
// evening shower, the same bike to work, came back as "Activity?" every day.
// Here a new proposal is held back when the person has discarded at least
// [kDiscardRepeats] like it: the same time of day (within
// [kDiscardMinuteSlack] minutes, weekday and weekend apart), a similar length
// (within [kDiscardLengthRatio]×), and for workouts a similar average heart
// rate (within [kDiscardBpmSlack] bpm, when both carry one).
//
// Pure and isolate-safe.
// ponytail: counts lookalikes over time, length and mean HR; upgrade to the
// classifier's full feature vector once bouts store their wrist features.

const int kDiscardRepeats = 3;
const int kDiscardMinuteSlack = 45;
const double kDiscardLengthRatio = 1.6;
const int kDiscardBpmSlack = 12;

/// One proposal, as the comparison needs it.
typedef ProposalShape = ({int startSec, int endSec, int? avgBpm});

int _minuteOfDay(int sec) {
  final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
  return d.hour * 60 + d.minute;
}

bool _weekend(int sec) =>
    DateTime.fromMillisecondsSinceEpoch(sec * 1000).weekday >= DateTime.saturday;

/// Whether [p] looks like something discarded [kDiscardRepeats] times or
/// more in [discarded].
bool looksLikeDiscarded(ProposalShape p, Iterable<ProposalShape> discarded) {
  final len = p.endSec - p.startSec;
  if (len <= 0) return false;
  final at = _minuteOfDay(p.startSec);
  final weekend = _weekend(p.startSec);
  var alike = 0;
  for (final d in discarded) {
    final dl = d.endSec - d.startSec;
    if (dl <= 0 || _weekend(d.startSec) != weekend) continue;
    final gap = (_minuteOfDay(d.startSec) - at).abs() % 1440;
    if ((gap < 720 ? gap : 1440 - gap) > kDiscardMinuteSlack) continue;
    final ratio = len > dl ? len / dl : dl / len;
    if (ratio > kDiscardLengthRatio) continue;
    if (p.avgBpm != null &&
        d.avgBpm != null &&
        (p.avgBpm! - d.avgBpm!).abs() > kDiscardBpmSlack) {
      continue;
    }
    if (++alike >= kDiscardRepeats) return true;
  }
  return false;
}
