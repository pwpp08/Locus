import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/hc_data_source.dart';
import 'package:openstrap_edge/ui2/screens/plus_menu.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

Widget _app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: home,
    );

void main() {
  setUpAll(loadAppFonts);

  testWidgets('HcDataSourceView shows syncing progress and expands data types',
      (t) async {
    t.view.physicalSize = const Size(412 * 2, 892 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);

    var requested = false;
    await t.pumpWidget(_app(HcDataSourceView(
      sourceName: 'Health Connect',
      statusText: 'Syncing...',
      syncing: true,
      progressLabel: 'Reading Health Connect...',
      progress: 0.48,
      permissions: const [
        HcTypePermission(label: 'Sleep', allowed: true),
        HcTypePermission(label: 'Heart rate', allowed: false),
      ],
      onRequestPermissions: () => requested = true,
    )));
    await t.pump();

    expect(find.text('DATA SOURCE'), findsNWidgets(2));
    expect(find.text('Health Connect'), findsOneWidget);
    expect(find.text('Reading Health Connect...'), findsOneWidget);
    expect(find.text('48%'), findsOneWidget);
    expect(find.text('SYNCING...'), findsOneWidget);
    expect(find.text('1/2 allowed'), findsOneWidget);
    expect(find.text('Sleep'), findsNothing);

    await t.tap(find.text('Data types'));
    await t.pump();

    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('Allowed'), findsOneWidget);
    expect(find.text('Heart rate'), findsOneWidget);
    expect(find.text('Not allowed'), findsOneWidget);

    await t.tap(find.text('Heart rate'));
    await t.pump();
    expect(requested, isTrue);
  });

  testWidgets('HcDataSourceView reports All allowed only when every row allows',
      (t) async {
    t.view.physicalSize = const Size(412 * 2, 892 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);

    await t.pumpWidget(_app(const HcDataSourceView(
      sourceName: 'Health Connect',
      statusText: 'Connected',
      permissions: [
        HcTypePermission(label: 'Sleep', allowed: true),
        HcTypePermission(label: 'Steps', allowed: true),
      ],
    )));
    await t.pump();

    expect(find.text('SYNC NOW'), findsOneWidget);
    expect(find.text('All allowed'), findsOneWidget);
  });

  testWidgets('PlusMenu with centerOnAnchor centers horizontally above button',
      (t) async {
    t.view.physicalSize = const Size(412 * 2, 892 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);

    const anchor = Rect.fromLTWH(186, 800, 40, 40);
    await t.pumpWidget(_app(const PlusMenu<PlusChoice>(
      anchor: anchor,
      rows: PlusMenu.homeRows,
      centerOnAnchor: true,
    )));
    await t.pump();

    final panel = find
        .ancestor(
          of: find.text('Start activity'),
          matching: find.byType(DecoratedBox),
        )
        .first;
    final rect = t.getRect(panel);
    expect(rect.center.dx, closeTo(anchor.center.dx, 0.5));
    expect(rect.bottom, lessThan(anchor.top));
  });
}
