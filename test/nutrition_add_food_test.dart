// The add-food flow: the sheet, search, the result screen (photo estimate,
// barcode product, edit), the fix page and quick add. Renders PNGs for a look.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:openstrap_edge/ai/food_ai.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/nutrition_goals.dart';
import 'package:openstrap_edge/data/nutrition_store.dart';
import 'package:openstrap_edge/data/off_lookup.dart';
import 'package:openstrap_edge/ui2/nutrition/add_food_sheet.dart';
import 'package:openstrap_edge/ui2/nutrition/food_parts.dart';
import 'package:openstrap_edge/ui2/nutrition/food_result_screen.dart';
import 'package:openstrap_edge/ui2/nutrition/food_search_screen.dart';
import 'package:openstrap_edge/ui2/nutrition/quick_add_sheet.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

// Renders are written only when SHOTS_OUT names a folder (local review).
final _out = Platform.environment['SHOTS_OUT'];
final _shot = GlobalKey();

Future<void> _settle(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _pump(WidgetTester t, Widget home,
    {double scale = 1, Size size = const Size(390, 844)}) async {
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
    key: _shot,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    ),
  ));
  await _settle(t);
}

Future<T> _r<T>(WidgetTester t, Future<T> Function() f) async =>
    (await t.runAsync(f)) as T;

Future<void> _scrollTo(WidgetTester t, Finder f) async {
  await t.dragUntilVisible(f, find.byType(ListView).first, const Offset(0, -150));
  await _settle(t, 3);
}

Future<void> _snap(WidgetTester t, String name) async {
  if (_out == null) return;
  await t.runAsync(() async {
    final b = _shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final im = await b.toImage(pixelRatio: 1);
    final bytes = await im.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/nutri_d1_$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Uint8List _photo() {
  final im = img.Image(width: 320, height: 160);
  for (var y = 0; y < 160; y++) {
    for (var x = 0; x < 320; x++) {
      im.setPixelRgb(x, y, 120 + x ~/ 4, 90 + y ~/ 2, 60);
    }
  }
  return Uint8List.fromList(img.encodeJpg(im));
}

const _est = FoodEstimate(title: 'Chicken and rice', items: [
  FoodGuess(name: 'Grilled chicken breast', grams: 150, portion: '1 fillet',
      kcal: 248, proteinG: 46, carbsG: 0, fatG: 5.4, fibreG: 0, sugarG: 0, sodiumMg: 110),
  FoodGuess(name: 'Steamed rice', grams: 180, kcal: 234, proteinG: 4.4, carbsG: 51, fatG: 0.5),
  FoodGuess(name: 'Broccoli', grams: 80, kcal: 27, proteinG: 2.2, carbsG: 5.6, fatG: 0.3, fibreG: 2.1),
]);

const _prod = OffProduct(
  barcode: '5000112637922',
  label: 'Greek yogurt',
  brand: 'Dairy Farm',
  servingG: 150,
  servingLabel: '1 pot (150 g)',
  kcal: 97,
  proteinG: 9,
  carbsG: 4,
  fatG: 5,
  sugarG: 4,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  final today = '2026-12-06';

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await loadAppFonts();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await const NutritionGoals(
      kcal: 2400, proteinG: 150, carbsG: 260, fatG: 80, fibreG: 30, sodiumMg: 2300,
    ).save();
    await LocalDb.close();
    LocalDb.dbName = 'nutrition_add_food_${DateTime.now().microsecondsSinceEpoch}.db';
    await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
    db = await LocalDb.instance;
    foodAiReadyOverride = true;
  });

  tearDown(() async {
    foodAiReadyOverride = null;
    await LocalDb.close();
  });

  testWidgets('photo estimate: look, then Log writes one grouped meal',
      (t) async {
    await _pump(
        t,
        FoodResultScreen(
          input: FoodResultInput.estimate(_est,
              photo: _photo(), photoPath: '/x/photo.jpg', date: today, meal: 'lunch'),
        ));
    expect(find.text('Chicken and rice'), findsOneWidget);
    await _snap(t, 'result_estimate');
    await _scrollTo(t, find.text('INGREDIENTS'));
    expect(find.text('FIX RESULTS'), findsOneWidget);
    expect(find.text('AI can make mistakes, check the numbers.'), findsOneWidget);
    await _snap(t, 'result_estimate_low');
    await t.tap(find.text('LOG'));
    await _settle(t);
    final rows = await _r(t, () => NutritionDb.entriesForDay(db, today));
    expect(rows, hasLength(3));
    expect(rows.every((e) => e.confirmed && e.groupId == rows.first.groupId), isTrue);
    expect(rows.first.photoPath, '/x/photo.jpg');
    expect(rows.first.meal, 'lunch');
    expect(rows.map((e) => e.groupTitle).toSet(), {'Chicken and rice'});
  });

  testWidgets('tall estimate page shows everything above the Log button',
      (t) async {
    await _pump(
        t,
        FoodResultScreen(
          input: FoodResultInput.estimate(_est,
              photo: _photo(), photoPath: '/x/photo.jpg', date: today, meal: 'lunch'),
        ),
        size: const Size(390, 1400));
    expect(find.text('INGREDIENTS'), findsOneWidget);
    expect(find.text('FIX RESULTS'), findsOneWidget);
    expect(find.text('LOG'), findsOneWidget);
    // The % shows once, under its ring.
    expect(find.text('35%'), findsOneWidget);
    await _snap(t, 'result_tall');
  });

  testWidgets('barcode product: serving unit, log writes the food key',
      (t) async {
    await _pump(
        t,
        FoodResultScreen(
          input: FoodResultInput.product(_prod, date: today, meal: 'breakfast'),
        ));
    expect(find.text('Greek yogurt'), findsOneWidget);
    await _snap(t, 'result_product');
    await _scrollTo(t, find.textContaining('Open Food Facts'));
    expect(find.textContaining('Open Food Facts'), findsOneWidget);
    await t.tap(find.text('LOG'));
    await _settle(t);
    final rows = await _r(t, () => NutritionDb.entriesForDay(db, today));
    expect(rows.single.foodKey, _prod.barcode);
    expect(rows.single.quantity, 150);
    expect(rows.single.kcal, closeTo(145.5, .01));
    expect(rows.single.source, FoodSource.barcode);
  });

  testWidgets('editing a logged meal: Save replaces, delete is offered',
      (t) async {
    final sem = t.ensureSemantics();
    await _r(t, () => NutritionDb.putMeal(db, [
      FoodEntry(id: 'a', date: today, meal: 'dinner', label: 'Pasta',
          quantity: 200, kcal: 300, proteinG: 10, confirmed: true),
      FoodEntry(id: 'b', date: today, meal: 'dinner', label: 'Sauce',
          quantity: 100, kcal: 80, confirmed: true),
    ]));
    final es = await _r(t, () => NutritionDb.entriesForDay(db, today));
    await _pump(t, FoodResultScreen(input: FoodResultInput.entries(es)));
    expect(find.text('SAVE'), findsOneWidget);
    expect(find.bySemanticsLabel('Delete meal'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Remove Sauce'));
    await _settle(t);
    await t.tap(find.text('SAVE'));
    await _settle(t);
    final after = await _r(t, () => NutritionDb.entriesForDay(db, today));
    expect(after.map((e) => e.label), ['Pasta']);
    sem.dispose();
  });

  testWidgets('fix flow keeps going through the fake model', (t) async {
    foodFixImpl = ({required config, required previous, required correction,
        List<Uint8List> photos = const []}) async {
      expect(correction, 'it was 120 g of rice');
      return FoodEstimate(title: previous.title, items: [
        previous.items.first,
        previous.items[1].at(120),
      ]);
    };
    addTearDown(() => foodFixImpl = fixFood);
    await _pump(t, FoodResultScreen(
        input: FoodResultInput.estimate(_est, date: today, meal: 'lunch')));
    await _scrollTo(t, find.text('FIX RESULTS'));
    await t.tap(find.text('FIX RESULTS'));
    await _settle(t);
    expect(find.text('Describe what needs to be fixed'), findsOneWidget);
    await _snap(t, 'fix');
    await t.enterText(find.byType(TextFormField), 'it was 120 g of rice');
    await t.pump();
    await t.tap(find.text('UPDATE'));
    await _settle(t);
    expect(find.text('Broccoli'), findsNothing);
    expect(find.text('Steamed rice'), findsOneWidget);
  });

  testWidgets('add sheet with AI, and without', (t) async {
    await _pump(
        t,
        Scaffold(
          body: Builder(
            builder: (c) => Center(
              child: TextButton(
                onPressed: () => openAddFood(c, date: today, meal: 'lunch'),
                child: const Text('open'),
              ),
            ),
          ),
        ));
    await t.tap(find.text('open'));
    await _settle(t, 20);
    expect(find.text('Scan food'), findsOneWidget);
    expect(find.text('Barcode'), findsOneWidget);
    expect(find.text('Describe'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    await _snap(t, 'add_sheet');
    await t.tapAt(const Offset(20, 40));
    await _settle(t, 20);
    foodAiReadyOverride = false;
    await t.tap(find.text('open'));
    await _settle(t, 20);
    expect(find.text('Scan food'), findsNothing);
    expect(find.textContaining('needs an AI model'), findsOneWidget);
    expect(find.text('Barcode'), findsOneWidget);
    await _snap(t, 'add_sheet_no_ai');
  });

  testWidgets('describe analyzes with the fake model then opens the result',
      (t) async {
    foodAnalyzeImpl = ({required config, String text = '',
        List<Uint8List> photos = const []}) async {
      expect(text, '2 slices of toast');
      return const FoodEstimate(
          title: 'Toast', items: [FoodGuess(name: 'Toast', grams: 60, kcal: 160)]);
    };
    addTearDown(() => foodAnalyzeImpl = analyzeFood);
    await _pump(
        t,
        Scaffold(
          body: Builder(
            builder: (c) => Center(
              child: TextButton(
                onPressed: () => openAddFood(c, date: today, meal: 'lunch'),
                child: const Text('open'),
              ),
            ),
          ),
        ));
    await t.tap(find.text('open'));
    await _settle(t, 20);
    await t.tap(find.text('Describe'));
    await _settle(t);
    await t.enterText(find.byType(TextFormField), '2 slices of toast');
    await t.pump();
    await t.tap(find.text('ANALYZE'));
    await _settle(t, 25);
    expect(find.byType(FoodResultScreen), findsOneWidget);
    expect(find.text('Toast'), findsWidgets);
  });

  testWidgets('search shows recent, saved and rows with a +', (t) async {
    final sem = t.ensureSemantics();
    for (var i = 0; i < 3; i++) {
      await _r(t, () => NutritionDb.put(db, FoodEntry(
          id: 'r$i', date: today, meal: 'lunch', label: 'Oat porridge',
          quantity: 250, kcal: 310, proteinG: 11, carbsG: 52, fatG: 6,
          atTs: DateTime.now().millisecondsSinceEpoch ~/ 1000, confirmed: true)));
    }
    await _r(t, () => NutritionDb.put(db, FoodEntry(
        id: 'z', date: today, meal: 'lunch', label: 'Banana', quantity: 120,
        kcal: 105, carbsG: 27, confirmed: true)));
    await _r(t, () => NutritionDb.putFoodDef(db, _prod.toDefRow()));
    await _r(t, () => NutritionDb.setSaved(db, _prod.barcode, true));
    await _pump(t, const FoodSearchScreen(date: '2026-12-06', meal: 'lunch'));
    await _settle(t, 20);
    await _snap(t, 'search');
    expect(find.text('Oat porridge'), findsWidgets);
    await t.enterText(find.byType(TextFormField), 'greek');
    await _settle(t, 20);
    expect(find.text('Greek yogurt'), findsWidgets);
    expect(find.text('Generate with AI'), findsOneWidget);
    await _snap(t, 'search_query');
    await t.tap(find.bySemanticsLabel('Log Greek yogurt').first);
    await _settle(t);
    final rows = await _r(t, () => NutritionDb.entriesForDay(db, today));
    expect(rows.where((e) => e.label == 'Greek yogurt'), hasLength(1));
    sem.dispose();
  });

  testWidgets('search tabs fit at 360 dp', (t) async {
    await _pump(t, const FoodSearchScreen(date: '2026-12-06', meal: 'lunch'),
        size: const Size(360, 780));
    await _settle(t, 10);
    expect(t.takeException(), isNull);
    for (final l in ['Search', 'Saved', 'Meals', 'Quick']) {
      final r = t.getRect(find.text(l));
      expect(r.left >= 0 && r.right <= 360, isTrue, reason: l);
    }
    await _snap(t, 'search_360');
  });

  testWidgets('quick add logs numbers; macros only keep energy empty',
      (t) async {
    await _pump(
        t,
        Scaffold(
          body: Builder(
            builder: (c) => Center(
              child: TextButton(
                onPressed: () => openQuickAdd(c, date: today, meal: 'snack'),
                child: const Text('open'),
              ),
            ),
          ),
        ));
    await t.tap(find.text('open'));
    await _settle(t, 20);
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(1), '20');
    await t.pump();
    await t.enterText(find.byType(TextFormField).at(3), '10');
    await t.pump();
    await _snap(t, 'quick_add');
    expect(find.textContaining('Macro sum is 170'), findsOneWidget);
    await t.tap(find.text('LOG'));
    await _settle(t);
    final e = (await _r(t, () => NutritionDb.entriesForDay(db, today))).single;
    expect(e.kcal, isNull);
    expect(e.proteinG, 20);
    expect(e.fatG, 10);
    expect(e.label, 'Quick add');
  });

  for (final scale in [3.0]) {
    testWidgets('no overflow at ${scale}x text', (t) async {
      await _pump(
          t,
          FoodResultScreen(
              input: FoodResultInput.estimate(_est,
                  photo: _photo(), date: today, meal: 'lunch')),
          scale: scale);
      expect(t.takeException(), isNull);
      await _pump(
          t, FoodResultScreen(input: FoodResultInput.product(_prod, date: today)),
          scale: scale);
      expect(t.takeException(), isNull);
      await _pump(t, const FoodSearchScreen(date: '2026-12-06'), scale: scale);
      expect(t.takeException(), isNull);
      await _pump(t, const FoodSearchScreen(date: '2026-12-06'),
          scale: scale, size: const Size(360, 780));
      expect(t.takeException(), isNull);
      await _pump(
          t,
          Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => openAddFood(c, date: today),
                child: const Text('open'),
              ),
            ),
          ),
          scale: scale);
      await t.tap(find.text('open'));
      await _settle(t, 20);
      expect(t.takeException(), isNull);
    });
  }
}

