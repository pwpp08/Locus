// The coach button on a reviewed screen: off with the AI switch and without a
// model, and the facts it hands the model are only numbers the screen has.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/state/ai_master.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart';
import 'package:openstrap_edge/ui2/screens/coach_here.dart';
import 'package:openstrap_edge/ui2/screens/dial_parts.dart';
import 'package:openstrap_edge/ui2/screens/metric_detail.dart' show detailScaffold;
import 'package:openstrap_edge/ui2/screens/nap_detail.dart';
import 'package:openstrap_edge/ui2/screens/review_topics.dart';
import 'package:openstrap_edge/ui2/screens/sleep_detail.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
  });

  test('the AI switch is on until it is turned off, and takes the reviews '
      'with it', () {
    expect(AiMaster.on, isTrue);
    expect(AiMaster.autoReviews, isTrue);
    AiMaster.setAutoReviews(false);
    expect(AiMaster.autoReviews, isFalse);
    AiMaster.setAutoReviews(true);
    AiMaster.setOn(false);
    expect(AiMaster.on, isFalse);
    expect(AiMaster.autoReviews, isFalse);
  });

  testWidgets('with no model behind it the screen is just the screen',
      (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: CoachHere(
          auto: true,
          topic: () => const ReviewTopic(
              key: 'k', title: 't', question: 'q', facts: 'f'),
          child: const Text('the screen'),
        ),
      ),
    ));
    await t.pump();
    expect(find.text('the screen'), findsOneWidget);
    expect(find.bySemanticsLabel('Ask the AI coach'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('every detail page carries the coach button, reviewed or not',
      (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(
          builder: (c) => detailScaffold(c, 'Steps', const [Text('body')])),
    ));
    await t.pump();
    final here = t.widget<CoachHere>(find.byType(CoachHere));
    expect(here.screen, 'Steps');
    expect(here.topic(), isNull, reason: 'no review of its own: plain coach');

    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: const DialScaffold(title: 'Recovery', children: [Text('body')]),
    ));
    await t.pump();
    expect(t.widget<CoachHere>(find.byType(CoachHere)).screen, 'Recovery');
  });

  test('a sleep review states only the numbers the night has', () {
    const d = SleepData(
      day: '2026-12-02',
      night: {'duration_min': 445, 'efficiency': .91, 'deep_min': 80},
      performance: 88,
    );
    final t = sleepReviewTopic(d, '2026-12-02')!;
    expect(t.facts, contains('Time asleep: 7 h 25 min'));
    expect(t.facts, contains('Sleep performance: 88 of 100'));
    expect(t.facts, contains('Sleep efficiency: 91%'));
    expect(t.facts, contains('Deep sleep: 1 h 20 min'));
    expect(t.facts, isNot(contains('REM')));
    expect(t.facts, isNot(contains('consistency')));
    expect(t.key, 'sleep:2026-12-02');
    expect(sleepReviewTopic(const SleepData(), null), isNull);
  });

  test('a nap review leaves out what the nap did not record', () {
    const d = NapDetailData(
      day: '2026-12-02',
      start: 1796214000,
      end: 1796217600,
      from: 1796214000,
      to: 1796217600,
      asleepMin: 52,
    );
    final t = napReviewTopic(d)!;
    expect(t.facts, contains('Time in bed: 1 h'));
    expect(t.facts, contains('Time asleep: 52 min'));
    expect(t.facts, isNot(contains('heart rate')));
  });

  test('a lift review carries the cardio and muscular split', () {
    final a = activityByName('weightlifting')!;
    final r = ActivityResult(
      a,
      start: DateTime(2026, 12, 2, 18, 30),
      duration: const Duration(minutes: 45),
      strain: 12.3,
      avgHr: 119,
      zoneMinutes: const [4, 9, 17, 11, 4],
      sessionId: 's1',
    );
    final t = activityReviewTopic(r, a)!;
    expect(t.facts, contains('Activity: Weightlifting'));
    expect(t.facts, contains('Strain: 12.3 of 21'));
    expect(t.facts, contains('% cardio'));
    expect(t.facts, isNot(contains('Calories')));
    expect(t.key, 'activity:s1');
  });

  test('the same facts keep one cached review, changed facts get a new one',
      () {
    const t = ReviewTopic(key: 'k', title: 't', question: 'q', facts: 'a');
    const u = ReviewTopic(key: 'k', title: 't', question: 'q', facts: 'b');
    expect(ReviewCache.read(t), isNull);
    ReviewCache.write(t, 'Nice night.');
    expect(ReviewCache.read(t), 'Nice night.');
    expect(ReviewCache.read(u), isNull);
  });
}
