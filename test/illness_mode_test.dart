// "I feel ill": three days from today, "Still ill" adds three, "I feel well
// again" ends it; the coach is told while it runs; the strain target is the
// recover band whatever the night scored.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/crossday_pipeline.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/state/illness_mode.dart';
import 'package:openstrap_edge/ui2/screens/home/illness_card.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';
import 'support/strength_shots.dart';

String _plus(int n) {
  final d = DateTime.parse(todayLabel());
  return dayLabelOf(DateTime(d.year, d.month, d.day + n, 12));
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('start, extend, end', () async {
    final m = IllnessMode.instance;
    await m.end();
    expect(m.active, isFalse);
    expect(m.coachNote, isNull);
    await m.start();
    expect(m.active, isTrue);
    expect(m.until, _plus(kIllDays - 1));
    expect(m.progress, (day: 1, of: kIllDays));
    expect(m.coachNote, contains('feel ill'));
    expect(await IllnessMode.untilForDerive(), m.until);
    await m.extend();
    expect(m.until, _plus(kIllDays * 2 - 1));
    expect(m.progress!.of, kIllDays * 2);
    await m.end();
    expect(m.active, isFalse);
    expect(await IllnessMode.untilForDerive(), isNull);
  });

  test('while ill the strain target is the recover band', () {
    final t = todayLabel();
    final days = [
      for (var i = 6; i >= 0; i--)
        {
          'date': _plus(-i),
          'rhr': 52.0,
          'rmssd': 70.0,
          'readiness': 88.0,
          if (i == 0) 'is_today': true,
        },
    ];
    Map<String, dynamic> target(Map<String, dynamic> profile) =>
        (buildCrossDayBundle(days, profile)['strain_coach'] as Map)['value']
            as Map<String, dynamic>;
    expect(target(const {})['band'], 'push');
    final ill = target({'ill_until': t});
    expect(ill['band'], 'recover');
    expect(ill['rationale'], contains('ill'));
    // Past the last ill day the night's score sizes it again.
    expect(target({'ill_until': _plus(-1)})['band'], 'push');
  });

  testWidgets('Home card', (t) async {
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: IllnessCardView(day: 2, of: 3))));
    await t.pumpAndSettle();
    expect(find.text('Taking it easy'), findsOneWidget);
    expect(find.textContaining('Day 2 of 3'), findsOneWidget);
    await shot(
        t,
        'illness_card',
        const Scaffold(
            body: Padding(
                padding: EdgeInsets.fromLTRB(S.x4, S.x16, S.x4, 0),
                child: IllnessCardView(day: 2, of: 3))),
        height: 600);
  });
}
