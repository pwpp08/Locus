// Your Day In Review: while the recap is written in the background the strip
// says "Analyzing…" and ignores taps; nothing is posted to a chat.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home/home_my_day.dart';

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
}
