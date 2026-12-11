import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home/home_skeleton.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  Widget app({required bool reduce, double scale = 1}) => MaterialApp(
        theme: buildTheme(),
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(
            disableAnimations: reduce,
            textScaler: TextScaler.linear(scale),
          ),
          child: w!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(child: HomeSkeleton()),
        ),
      );

  testWidgets('reads as loading and stands still with reduced motion',
      (t) async {
    await t.pumpWidget(app(reduce: true));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading your day'), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('the light crosses, and stops with the page', (t) async {
    await t.pumpWidget(app(reduce: false));
    await t.pump(Motion.skeleton * .5);
    expect(find.byType(ShaderMask), findsOneWidget);
    // Past one sweep it starts the next rather than ending.
    await t.pump(Motion.skeleton);
    expect(t.binding.hasScheduledFrame, isTrue);
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });

  testWidgets('no overflow at 3.1x text', (t) async {
    t.view.physicalSize = const Size(360 * 3, 800 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(reduce: true, scale: 3.1));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
