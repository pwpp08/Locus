// The update bar on the More tab and the dot on its icon: drawn at the
// largest text size, and its two actions.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/profile/settings_search.dart';
import 'package:openstrap_edge/ui2/theme.dart' show buildTheme;

void main() {
  for (final scale in [1.0, 3.1]) {
    testWidgets('the update bar draws and taps at ${scale}x', (t) async {
      var opened = 0, hidden = 0;
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: UpdateNoticeCard(
              version: 'v0.11.2460',
              onOpen: () => opened++,
              onHide: () => hidden++,
            ),
          ),
        ),
      ));
      expect(t.takeException(), isNull);
      expect(find.text('APP UPDATE'), findsOneWidget);
      expect(find.textContaining('is available'), findsOneWidget);
      await t.tap(find.text('Open'));
      await t.tap(find.bySemanticsLabel('Hide the update notice'));
      expect([opened, hidden], [1, 1]);
    });
  }

  testWidgets('the update bar sits over the search, apart from it', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SettingsSearch(
          padding: EdgeInsets.zero,
          header: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: UpdateNoticeCard(
                version: 'v0.11.2499', onOpen: () {}, onHide: () {}),
          ),
          children: const [Text('Reports')],
        ),
      ),
    ));
    expect(t.takeException(), isNull);
    final card = t.getRect(find.byType(UpdateNoticeCard));
    final field = t.getRect(find.text('Search settings').first);
    expect(card.bottom, lessThan(field.top - 12));
  });
}
