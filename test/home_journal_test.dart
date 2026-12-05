import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home/home_journal.dart';
import 'package:openstrap_edge/ui2/theme.dart';

void main() {
  test('the week starts on Sunday and has seven days', () {
    // 2026-12-05 is a Saturday.
    final w = homeJournalWeek(DateTime(2026, 12, 5));
    expect(w.first, '2026-11-29');
    expect(w.last, '2026-12-05');
    expect(w.length, 7);
  });

  for (final scale in [1.0, 3.1]) {
    testWidgets('card draws and taps at ${scale}x', (t) async {
      String? tapped;
      var opened = 0, insights = 0;
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: HomeJournalCard(
              week: homeJournalWeek(DateTime(2026, 12, 5)),
              today: '2026-12-05',
              logged: const {'2026-12-02', '2026-12-05'},
              onOpen: () => opened++,
              onDay: (d) => tapped = d,
              onInsights: () => insights++,
            ),
          ),
        ),
      ));
      expect(tester(t), isNull);
      expect(find.text('MY JOURNAL'), findsOneWidget);
      expect(find.text('SUN'), findsOneWidget);
      await t.tap(find.text('MY JOURNAL'));
      await t.tap(find.text('WED'));
      await t.tap(find.text('BEHAVIOR INSIGHTS'));
      expect([opened, tapped, insights], [1, '2026-12-02', 1]);
    });
  }
  // Keeps the theme import honest for a token check.
  test('tokens', () => expect(HJ.circle, 23.0));
}

Object? tester(WidgetTester t) => t.takeException();
