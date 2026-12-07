// Your Day In Review: while the recap is written in the background the strip
// says "Analyzing…" and ignores taps; nothing is posted to a chat.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/home/home_my_day.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the strip shows Analyzing… and ignores taps meanwhile',
      (t) async {
    var opened = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: DayReviewRow(onOpen: () => opened++))));
    expect(find.text('Your Day In Review'), findsOneWidget);
    await t.tap(find.text('Your Day In Review'));
    expect(opened, 1);

    DayReviewRow.analyzing.value = true;
    await t.pump();
    expect(find.text('Analyzing…'), findsOneWidget);
    await t.tap(find.text('Analyzing…'));
    expect(opened, 1);
    DayReviewRow.analyzing.value = false;
    await t.pump();
    expect(find.text('Your Day In Review'), findsOneWidget);
  });

  test('once opened, the day stays seen and the strip gives way', () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    expect(DayReviewRow.seenToday('2026-12-07'), isFalse);
    final before = DayReviewRow.seen.value;
    DayReviewRow.markSeen('2026-12-07');
    expect(DayReviewRow.seenToday('2026-12-07'), isTrue);
    expect(DayReviewRow.seen.value, before + 1);
    // Another day's review is its own.
    expect(DayReviewRow.seenToday('2026-12-08'), isFalse);
  });
}
