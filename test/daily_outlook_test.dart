// Under the My Day title: a coach button and a Daily Outlook card. And the
// coach screen's own header, which is no longer the shared nav bar.

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/ui2/screens/coach.dart';
import 'package:openstrap_edge/ui2/screens/home/home_my_day.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: w),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('the outlook strip is one full-width strip that opens the '
      'outlook', (t) async {
    final taps = <String>[];
    await pump(
      t,
      DailyOutlookRow(evening: false, onOutlook: () => taps.add('outlook')),
    );
    expect(find.text('DAILY OUTLOOK'), findsOneWidget);
    expect(find.byType(AiOrb), findsNothing, reason: 'no coloured circle');
    final strip = t.getSize(find.byType(DailyOutlookRow));
    expect(strip.width, closeTo(390, 1), reason: 'as wide as the row');
    expect(strip.height, 48 + 12, reason: 'the strip and its gap under it');
    await t.tap(find.text('DAILY OUTLOOK'));
    expect(taps, ['outlook']);
  });

  testWidgets('once the outlook is read the strip says Locus Coach',
      (t) async {
    await pump(
      t,
      DailyOutlookRow(evening: false, read: true, onOutlook: () {}),
    );
    expect(find.text('LOCUS COACH'), findsOneWidget);
    expect(find.textContaining('DAILY OUTLOOK'), findsNothing);
  });

  testWidgets('Your Day In Review is the same strip, in sentence case',
      (t) async {
    var opened = 0;
    await pump(t, DayReviewRow(onOpen: () => opened++));
    expect(find.text('Your Day In Review'), findsOneWidget);
    expect(t.getSize(find.byType(DayReviewRow)).width, closeTo(390, 1));
    await t.tap(find.text('Your Day In Review'));
    expect(opened, 1);
  });

  test('the review shows from 90 minutes before the usual bedtime', () {
    const bed = 23 * 60; // 23:00
    expect(DayReviewRow.due(21 * 60 + 29, bed), isFalse);
    expect(DayReviewRow.due(21 * 60 + 30, bed), isTrue);
    expect(DayReviewRow.due(23 * 60 + 40, bed), isTrue);
    expect(DayReviewRow.due(3 * 60, bed), isTrue, reason: 'still tonight');
    expect(DayReviewRow.due(5 * 60, bed), isFalse, reason: 'a new day');
    expect(DayReviewRow.due(15 * 60, bed), isFalse);
    // A bedtime after midnight still counts from the evening.
    expect(DayReviewRow.due(22 * 60 + 30, 60), isFalse);
    expect(DayReviewRow.due(23 * 60 + 45, 60), isTrue);
    // No usual bedtime known: nothing is guessed.
    expect(DayReviewRow.due(23 * 60, null), isFalse);
  });

  testWidgets('the coach screen header: the name, the model tag (here: not set up) and History',
      (t) async {
    final config = CoachConfig();
    addTearDown(config.dispose);
    await pump(
      t,
      ChangeNotifierProvider<CoachConfig>.value(
        value: config,
        child: const CoachScreen(),
      ),
    );
    expect(find.text('Not set up'), findsOneWidget);
    expect(find.bySemanticsLabel('Chats and AI settings'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
