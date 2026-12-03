// CUSTOMIZE DASHBOARD: the cards not on the dashboard, a tap marks one, SAVE
// hands back the marked ids in the order they were marked, the X hands back
// nothing.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/ui2/screens/home/home_dashboard_edit.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  final hidden = [
    ('calories', 'Calories', LucideIcons.flame),
    ('strain', 'Day strain', LucideIcons.activity),
    ('recovery', 'Recovery', LucideIcons.heart),
  ];

  Future<void> pumpHost(WidgetTester t, void Function(List<String>?) got,
      {List<(String, String, IconData)>? cards}) async {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (c) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async => got(await Navigator.of(c)
                  .push<List<String>>(MaterialPageRoute(
                      builder: (_) =>
                          DashboardAddScreen(cards ?? hidden)))),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets('the rows, the section label and the save button', (t) async {
    await pumpHost(t, (_) {});
    expect(find.text('CUSTOMIZE DASHBOARD'), findsOneWidget);
    expect(find.text('ADD TO MY DASHBOARD'), findsOneWidget);
    expect(find.text('CALORIES'), findsOneWidget);
    expect(find.text('DAY STRAIN'), findsOneWidget);
    expect(find.text('SAVE'), findsOneWidget);
    expect(find.byIcon(LucideIcons.plus), findsNWidgets(3));
  });

  testWidgets('SAVE returns what was marked, in order', (t) async {
    List<String>? got;
    var called = false;
    await pumpHost(t, (v) {
      got = v;
      called = true;
    });
    await t.tap(find.text('RECOVERY'));
    await t.tap(find.text('CALORIES'));
    await t.pump();
    expect(find.byIcon(LucideIcons.check), findsNWidgets(2));
    await t.tap(find.text('SAVE'));
    await t.pumpAndSettle();
    expect(called, isTrue);
    expect(got, ['recovery', 'calories']);
  });

  testWidgets('tapping a marked row takes the mark off', (t) async {
    List<String>? got;
    await pumpHost(t, (v) => got = v);
    await t.tap(find.text('CALORIES'));
    await t.tap(find.text('CALORIES'));
    await t.tap(find.text('SAVE'));
    await t.pumpAndSettle();
    expect(got, isEmpty);
  });

  testWidgets('the X closes without returning anything', (t) async {
    List<String>? got = ['x'];
    await pumpHost(t, (v) => got = v);
    await t.tap(find.text('CALORIES'));
    await t.tap(find.bySemanticsLabel('Close'));
    await t.pumpAndSettle();
    expect(got, isNull);
  });

  testWidgets('with everything already on the dashboard it says so',
      (t) async {
    await pumpHost(t, (_) {}, cards: const []);
    expect(find.text('Everything is on your dashboard already.'),
        findsOneWidget);
  });
}
