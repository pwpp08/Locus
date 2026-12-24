// The quick weight sheet: what is typed or stepped is what gets saved.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/ui2/screens/log_weight_sheet.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.close();
    LocalDb.dbName = 'log_weight_${DateTime.now().microsecondsSinceEpoch}.db';
    await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
  });

  tearDown(LocalDb.close);

  Future<AppState> show(WidgetTester t,
      {UnitSystem units = UnitSystem.metric, double? kg}) async {
    final app = AppState.forTesting();
    if (kg != null) app.user = {'weight_kg': kg};
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: app),
        ChangeNotifierProvider<UnitsController>.value(
            value: UnitsController.seed(units)),
      ],
      child: MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: SingleChildScrollView(child: LogWeightSheet())),
      ),
    ));
    await t.pump();
    return app;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 60; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a comma decimal saves', (t) async {
    final app = await show(t);
    await t.enterText(find.byType(EditableText), '72,5');
    await t.tap(find.text('SAVE WEIGHT'));
    await settle(t);
    expect(app.user?['weight_kg'], 72.5);
  });

  testWidgets('+ steps from a comma decimal, not from the opening value',
      (t) async {
    await show(t);
    await t.enterText(find.byType(EditableText), '80,5');
    await t.tap(find.bySemanticsLabel('Increase weight'));
    await t.pump();
    expect(find.text('80.6'), findsOneWidget);
  });

  testWidgets('+ above 300 lb steps up, not down to 300', (t) async {
    await show(t, units: UnitSystem.imperial, kg: 158.8); // 350.1 lb
    await t.tap(find.bySemanticsLabel('Increase weight'));
    await t.pump();
    expect(find.text('350.2'), findsOneWidget);
  });

  testWidgets('a slipped decimal point is not saved as a weight', (t) async {
    final app = await show(t, kg: 72);
    await t.enterText(find.byType(EditableText), '725');
    await t.tap(find.text('SAVE WEIGHT'));
    await settle(t);
    expect(app.user?['weight_kg'], 72);
    expect(find.textContaining('between 20 and 400 kg'), findsOneWidget);
  });
}
