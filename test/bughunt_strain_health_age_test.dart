// Pace of Aging read today's running step count as a finished day, so it was
// higher in the morning than at night.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart';

class _Repo implements LocalRepository {
  _Repo(this.todaySteps);
  final double? todaySteps;

  @override
  Future<Map<String, dynamic>> getProfile() async => {'age': 30, 'sex': 'm'};

  @override
  Future<Map<String, dynamic>> getChart(
    String metric, {
    int? from,
    int? to,
    Set<String> signals = const {},
  }) async {
    final today = DateTime.parse(todayLabel());
    num? at(int back) => switch (metric) {
          'recovery' => 60,
          'steps' => back == 0 ? todaySteps : 8000,
          _ => null,
        };
    return {
      'points': [
        for (var i = 0; i < 182; i++)
          if (at(i) case final v?)
            {
              't': DateTime(today.year, today.month, today.day - i, 12)
                      .millisecondsSinceEpoch ~/
                  1000,
              'v': v,
            },
      ],
    };
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test("today's unfinished steps do not age anyone", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final morning = await TrendLoader(_Repo(300)).whoopAge();
    final none = await TrendLoader(_Repo(null)).whoopAge();
    expect(morning.pace, isNotNull, reason: '${morning.why}');
    expect(morning.pace, closeTo(none.pace!, 1e-9));
    expect(morning.whoopAge, closeTo(none.whoopAge!, 1e-9));
  });
}
