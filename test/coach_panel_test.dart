// The coach panel grows out of the coach button, and its handle pulls it
// shut: a short pull springs back, a long one folds it away.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/app_shell.dart' show AiOrb, kCoachOrbKey;
import 'package:openstrap_edge/ui2/wide.dart' show kPageWidth;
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

  testWidgets('the panel follows the finger while it is pulled', (t) async {
    await open(t);
    final rest = t.getTopLeft(find.text('handle')).dy;
    final g = await t.startGesture(t.getCenter(find.text('handle')));
    await g.moveBy(const Offset(0, 30));
    await t.pump();
    final first = t.getTopLeft(find.text('handle')).dy;
    expect(first, greaterThan(rest));
    await g.moveBy(const Offset(0, 10));
    await t.pump();
    // One to one: another 10 px of finger is another 10 px of panel.
    expect(t.getTopLeft(find.text('handle')).dy - first, closeTo(10, .5));
    // Back up most of the way, and held still so it is not a flick.
    await g.moveBy(const Offset(0, -30));
    await t.pump(const Duration(milliseconds: 300));
    await g.up();
    await t.pumpAndSettle();
    // A short pull is let go: it springs back to rest.
    expect(t.getTopLeft(find.text('handle')).dy, closeTo(rest, .5));
  });

  testWidgets('closing morphs the panel into the button', (t) async {
    const orb = Rect.fromLTWH(300, 500, 56, 56);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Positioned.fromRect(
              rect: orb,
              child: AiOrb(key: kCoachOrbKey, size: orb.width, framed: true)),
          Builder(
            builder: (c) => TextButton(
              onPressed: () => openCoachPanel<void>(c, builder: inside),
              child: const Text('open'),
            ),
          ),
        ]),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    final surface = find.byKey(kCoachPanelSurface);
    final openRect = t.getRect(surface);
    // The test window is a tablet's width: the panel is a column on it.
    expect(openRect.width, closeTo(kPageWidth, 1));

    final nav = t.state<NavigatorState>(find.byType(Navigator));
    nav.maybePop();
    Rect? last;
    var mid = false;
    for (var i = 0; i < 200 && surface.evaluate().isNotEmpty; i++) {
      await t.pump(const Duration(milliseconds: 8));
      if (surface.evaluate().isEmpty) break;
      last = t.getRect(surface);
      // Part-way it is neither the panel nor the button.
      if (last.width < openRect.width - 20 && last.width > orb.width + 20) mid = true;
    }
    await t.pumpAndSettle();
    expect(mid, isTrue);
    expect(last, isNotNull);
    expect(last!.center.dx, closeTo(orb.center.dx, 2));
    expect(last.center.dy, closeTo(orb.center.dy, 2));
    expect(last.width, closeTo(orb.width, 3));
    expect(last.height, closeTo(orb.height, 3));
    expect(find.text('panel body'), findsNothing);
  });
}
