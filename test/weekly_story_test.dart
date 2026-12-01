import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/behavior_impact.dart';
import 'package:openstrap_edge/compute/personal_patterns.dart';
import 'package:openstrap_edge/compute/weekly_story.dart';

void main() {
  test('the last finished week ends on the Sunday before', () {
    expect(lastFinishedSunday(DateTime(2026, 12, 1)), DateTime(2026, 11, 29));
    // On a Sunday the week is still running.
    expect(lastFinishedSunday(DateTime(2026, 11, 29)), DateTime(2026, 11, 22));
  });

  test('a dip in Recovery names the shorter nights that went with it', () {
    final s = weeklyStory([
      (metric: PatternMetric.recovery, week: 54, usual: 64),
      (metric: PatternMetric.sleep, week: 400, usual: 445),
      (metric: PatternMetric.strain, week: 11, usual: 10.8),
    ], lever: const BehaviorImpact(
        kind: BehaviorKind.journalTag,
        title: 'Alcohol',
        yes: 8,
        no: 30,
        meanYes: 52,
        meanNo: 63,
        se: 2))!;
    expect(s.title, 'Recovery dipped');
    expect(s.body, contains('54% against your usual 64%'));
    expect(s.body, contains('Shorter nights went with it'));
    expect(s.body, contains('less of “Alcohol”'));
    expect(s.body, contains('11 points lower'));
  });

  test('a quiet week is steady, and too little says nothing', () {
    expect(
        weeklyStory([
          (metric: PatternMetric.recovery, week: 63, usual: 64),
          (metric: PatternMetric.sleep, week: 440, usual: 445),
        ])!.title,
        'A steady week');
    expect(weeklyStory([(metric: PatternMetric.recovery, week: 50, usual: 64)]),
        isNull);
  });
}
