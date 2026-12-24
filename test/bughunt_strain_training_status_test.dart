// "Recovering" could never show: the training-status card read the loads "seven
// days ago" through getDayStrain, which serves the CURRENT cross-day rollup for
// every date. So the ratio a week ago always equalled today's, and an easy week
// after a heavy block read "Detraining".

import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/compute/crossday_pipeline.dart';
import 'package:openstrap_edge/compute/training_status.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/ui2/screens/training_status_card.dart';

/// Answers the two reads the card makes, the way the real repository does:
/// one cross-day `load` block whatever the date asked for.
class _Repo implements LocalRepository {
  _Repo(this.load, this.days);
  final Object? load;
  final List<String> days;

  @override
  Future<Map<String, dynamic>> getDayStrain(String date) async =>
      {'load': load};

  @override
  Future<Map<String, dynamic>> getChart(
    String metric, {
    int? from,
    int? to,
    Set<String> signals = const {},
  }) async =>
      {
        'points': [
          if (metric == 'strain')
            for (final d in days)
              {
                't': DateTime.parse(d).millisecondsSinceEpoch ~/ 1000 + 43200,
                'v': 8.0,
              },
        ],
      };

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('an easy week after a heavy block reads Recovering', () async {
    // 35 ordinary days, a heavy week, then an easy week. The ratio a week ago
    // is well over 1.0, today's is under 0.8.
    final trimps = [
      for (var i = 0; i < 35; i++) 60.0,
      for (var i = 0; i < 7; i++) 160.0,
      for (var i = 0; i < 7; i++) 5.0,
    ];
    final first = DateTime(2026, 1, 1);
    final days = [
      for (var i = 0; i < trimps.length; i++)
        dayLabelOf(DateTime(first.year, first.month, first.day + i, 12)),
    ];
    final bundle = buildCrossDayBundle([
      for (var i = 0; i < trimps.length; i++)
        {'date': days[i], 'trimp': trimps[i]},
    ], const {});

    final r = await loadTrainingStatus(_Repo(bundle['load'], days), days.last);

    expect(r.ratio, lessThan(0.8));
    expect(r.status, TrainingStatus.recovering);
  });
}
