// The update bar on the More tab and the dot on its icon: drawn at the
// largest text size, and its two actions.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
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
              version: 'v0.11.4 · build 87',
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
}
