// The Healthspan Update card in Home's deck: shown when a new Locus Age week
// is ready and the person has not opened it yet. Its picture is a fixed
// gauge (a fading arc of bars, one lit violet-to-blue with a marker under
// it), read off the reference.

import 'package:flutter/widgets.dart';

import '../../../state/prefs.dart';
import '../../theme.dart';
import '../locus_age.dart' show finishedSaturdays;
import '../trend_view.dart' show TrendLoader;
import 'card_pictures.dart' show cardArtImage;
import 'home_daily_cards.dart';

/// The last finished Locus Age week the person has opened (its Saturday).
const String kLocusAgeSeenWeekPref = 'locus_age.seen_week';

/// Called when the Locus Age screen opens: this week's update is seen.
void markLocusAgeWeekSeen(String today) =>
    Prefs.setString(kLocusAgeSeenWeekPref, finishedSaturdays(today, 1).first);

/// The card, or null when there is no finished week with a Locus Age yet or
/// the person already opened this one.
Future<DailyCard?> healthspanCard(TrendLoader loader, String today) async {
  final week = finishedSaturdays(today, 1).first;
  if (Prefs.getString(kLocusAgeSeenWeekPref, '') == week) return null;
  final r = await loader.whoopAge(asOf: week);
  if (r.whoopAge == null) return null;
  return DailyCard(
    DailyCardKind.healthspan,
    'Healthspan Update',
    'Your Locus Age is ready to view. See how you’re progressing '
        'towards a healthier you.',
  );
}

/// The card's picture: bars on a shallow arc, one lit blue with a marker
/// under it. A picture, not a reading: the Locus Age screen carries the pace.
class HealthspanGauge extends StatelessWidget {
  const HealthspanGauge({super.key});

  @override
  Widget build(BuildContext c) => SizedBox(
        width: S.x16 + S.x10,
        height: S.x12 + S.x2,
        child: cardArtImage('healthspan'),
      );
}
