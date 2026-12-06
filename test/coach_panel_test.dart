// The coach panel grows out of the coach button, and its handle pulls it
// shut: a short pull springs back, a long one folds it away.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/coach_panel.dart';

void main() {
  Widget inside(BuildContext c) => Column(children: [
        CoachPanelScope.maybeOf(c)!.handle(
            const SizedBox(height: 40, width: double.infinity, child: Text('handle'))),
        const Expanded(child: Center(child: Text('panel body'))),
      ]);

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => Center(
            child: TextButton(
              onPressed: () => openCoachPanel<void>(c, builder: inside),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets('opens to half the screen when empty', (t) async {
    await open(t);
    expect(find.text('panel body'), findsOneWidget);
    final top = t.getTopLeft(find.text('handle')).dy;
    final h = t.view.physicalSize.height / t.view.devicePixelRatio;
    expect(top, closeTo(h * (1 - kCoachPanelShort), 1));
  });

  testWidgets('a short pull springs back', (t) async {
    await open(t);
    final before = t.getTopLeft(find.text('handle'));
    await t.drag(find.text('handle'), const Offset(0, 20));
    await t.pumpAndSettle();
    expect(find.text('panel body'), findsOneWidget);
    expect(t.getTopLeft(find.text('handle')), before);
  });

  testWidgets('a long pull folds it away', (t) async {
    await open(t);
    await t.drag(find.text('handle'), const Offset(0, 200));
    await t.pumpAndSettle();
    expect(find.text('panel body'), findsNothing);
  });

  testWidgets('back folds it away', (t) async {
    await open(t);
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    await nav.maybePop();
    await t.pumpAndSettle();
    expect(find.text('panel body'), findsNothing);
  });

  testWidgets('with the keyboard up a pull only lowers it', (t) async {
    await open(t);
    // The keyboard is up: the panel rides on it.
    t.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    await t.drag(find.text('handle'), const Offset(0, 300));
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(find.text('panel body'), findsOneWidget);
  });
}
