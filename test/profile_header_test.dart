import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/day_streak.dart';
import 'package:openstrap_edge/compute/whoop_age.dart';
import 'package:openstrap_edge/ui2/profile/data_highlights.dart';
import 'package:openstrap_edge/ui2/profile/my_profile.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import 'support/fonts.dart';

const _user = {
  'name': 'Vince Papp', 'first_name': 'Vince', 'last_name': 'Papp',
  'username': 'PappVince', 'birth_date': '2008-08-19',
  'city': 'Mosonmagyarovar', 'country': 'HU',
};

Widget _page({
  double scale = 1,
  Map<String, dynamic> user = _user,
  WhoopAgeResult age = const WhoopAgeResult(why: 'no_data'),
  DayStreak streak = DayStreak.empty,
}) =>
    MediaQuery(
      data: MediaQueryData(
          size: const Size(412, 892),
          padding: const EdgeInsets.only(top: 54),
          textScaler: TextScaler.linear(scale)),
      child: MaterialApp(
        theme: buildTheme(),
        home: DataHighlightsScreen(
          series: const {},
          sessions: const [],
          mine: MyProfileHeader(
            user: user,
            recoveries: 43,
            age: age,
            streak: streak,
            since: DateTime(2025, 4, 1),
          ),
        ),
      ),
    );

void main() {
  setUpAll(loadAppFonts);

  testWidgets('own profile shows the header figures', (t) async {
    t.view.physicalSize = const Size(412, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_page());
    await t.pump();
    expect(find.text('Vince Papp'), findsOneWidget);
    expect(find.textContaining('@PappVince'), findsOneWidget);
    expect(find.textContaining('Mosonmagyarovar, HU'), findsOneWidget);
    expect(find.text('EDIT'), findsNothing);
    expect(find.textContaining('April 2025'), findsOneWidget);
    expect(find.text('LEVEL 7'), findsOneWidget);
    expect(find.text('43 Recoveries'), findsOneWidget);
    expect(find.text('LOCUS AGE'), findsOneWidget);
    expect(find.text('no data'), findsOneWidget);
    expect(find.text('DAY STREAK'), findsOneWidget);
    expect(find.text('0 Days'), findsOneWidget);
    expect(find.text('MY MEMORY'), findsOneWidget);
    expect(find.text('Data Highlights'), findsOneWidget);
  });

  testWidgets('Locus Age: the figure in the blob, the gap under the title',
      (t) async {
    t.view.physicalSize = const Size(412, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
        _page(age: const WhoopAgeResult(whoopAge: 30.1, age: 31.5, pace: 1)));
    await t.pump();
    expect(find.text('30.1'), findsOneWidget);
    expect(find.text('1.4 years younger'), findsOneWidget);
    expect(find.text('LOCUS AGE'), findsOneWidget);
  });

  testWidgets('Locus Age under the floor reads <18.0 in the blob',
      (t) async {
    t.view.physicalSize = const Size(412, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
        _page(age: const WhoopAgeResult(whoopAge: 17.2, age: 19, pace: 1)));
    await t.pump();
    expect(find.text('<18.0'), findsOneWidget);
    expect(find.text('younger than 18'), findsOneWidget);
  });

  testWidgets('no name: initials fall back and missing parts are skipped',
      (t) async {
    t.view.physicalSize = const Size(412, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_page(user: const {'first_name': 'Max', 'last_name': 'Smyth'}));
    await t.pump();
    expect(find.text('MS'), findsOneWidget);
    expect(find.textContaining('@'), findsNothing);
  });

  for (final scale in [1.0, 3.1]) {
    testWidgets('no overflow at ${scale}x', (t) async {
      t.view.physicalSize = const Size(412, 4000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(_page(scale: scale));
      await t.pump();
      expect(t.takeException(), isNull);
    });
  }

  test('profileLine joins what there is', () {
    expect(profileLine(const {'username': 'a', 'age': 30}, DateTime(2026)),
        '@a • 30');
    expect(profileLine(const {}, DateTime(2026)), '');
  });

  testWidgets('a frozen streak shows its held count on the profile card',
      (t) async {
    t.view.physicalSize = const Size(412, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_page(
      streak: const DayStreak(
        current: 122,
        max: 122,
        started: null,
        week: [],
        frozen: true,
      ),
    ));
    await t.pump();
    expect(find.text('122 Days'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
