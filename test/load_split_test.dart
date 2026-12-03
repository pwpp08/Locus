// CARDIO / MUSCULAR on a lift: the share is worked out from the strain the
// session already has, and the bar shows both ends.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/compute/whoop_scores.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/load_split.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  test('weight training, powerlifting and weightlifting are one activity', () {
    final a = activityByName('weightlifting')!;
    expect(a.name, 'Weightlifting');
    expect(activityByName('weight_training')!.typeKey, a.typeKey);
    expect(activityByName('Weight training')!.typeKey, a.typeKey);
    expect(activityByName('powerlifting')!.typeKey, a.typeKey);
    expect(
        allActivities.where((x) => x.typeKey == 'powerlifting'), isEmpty);
    expect(kWhoopMuscularTypes.contains(a.typeKey), isTrue);
  });

  test('the muscular share comes from the minutes worked', () {
    // 40 minutes worked: 0.0773 x 40^2 = 124 of muscular load.
    final strain =
        whoopStrainFromLoad(whoopLoadForStrain(8) + whoopMuscularLoad(40));
    final s = muscularShare(
        type: 'weightlifting', strain: strain, activeMinutes: 40)!;
    final total = whoopLoadForStrain(strain);
    expect(s, closeTo(whoopMuscularLoad(40) / total, 1e-9));
    expect(s, inExclusiveRange(.4, .7));
    // Longer under the same strain: more of it was lifting.
    expect(
        muscularShare(type: 'weightlifting', strain: strain, activeMinutes: 60)!,
        greaterThan(s));
  });

  test('a session that is not a lift, or has nothing to split, has no split',
      () {
    expect(muscularShare(type: 'running', strain: 12, activeMinutes: 40),
        isNull);
    expect(muscularShare(type: 'weightlifting', strain: null, activeMinutes: 40),
        isNull);
    expect(muscularShare(type: 'weightlifting', strain: 10, activeMinutes: 0),
        isNull);
  });

  test('the muscular load never passes the whole of the strain', () {
    final s = muscularShare(
        type: 'weightlifting', strain: 2, activeMinutes: 75)!;
    expect(s, lessThanOrEqualTo(1));
  });

  testWidgets('the bar names both ends and shows the percentages', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: const Scaffold(
        body: Padding(
          padding: EdgeInsets.all(16),
          child: LoadSplitBar(muscular: .65),
        ),
      ),
    ));
    expect(find.text('CARDIO'), findsOneWidget);
    expect(find.text('MUSCULAR'), findsOneWidget);
    expect(find.text('35%'), findsOneWidget);
    expect(find.text('65%'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
