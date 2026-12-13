// The Nutrition day page: empty, with data (a photo entry, a grouped meal, a
// food with no calories, an analyzing job, a ready job and a failed one), and
// at 3.0x text without an overflow. Also writes PNGs of it when NUTRI_SHOTS is
// set to a folder, so the page can be looked at.

import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:openstrap_edge/ai/food_ai.dart';
import 'package:openstrap_edge/ai/food_jobs.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/data/nutrition_goals.dart';
import 'package:openstrap_edge/data/nutrition_store.dart';
import 'package:openstrap_edge/ui2/nutrition/nutrition_cards.dart';
import 'package:openstrap_edge/ui2/nutrition/nutrition_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

final _now = DateTime(2026, 12, 2, 14, 30); // a Wednesday
const _day = '2026-12-02';

int _ts(int h, int m) =>
    DateTime(2026, 12, 2, h, m).millisecondsSinceEpoch ~/ 1000;

Uint8List _jpeg(int r, int g, int b) {
  final im = img.Image(width: 96, height: 96);
  for (var y = 0; y < 96; y++) {
    for (var x = 0; x < 96; x++) {
      im.setPixelRgb(
          x, y, (r + x).clamp(0, 255), (g + y).clamp(0, 255), b);
    }
  }
  return Uint8List.fromList(img.encodeJpg(im));
}

const _goals = NutritionGoals(
  kcal: 2400,
  proteinG: 150,
  carbsG: 260,
  fatG: 80,
  fibreG: 30,
  sodiumMg: 2300,
);

List<FoodEntry> _entries(String photo) => [
      FoodEntry(
        id: 'a',
        date: _day,
        meal: 'breakfast',
        label: 'Oats with berries',
        atTs: _ts(8, 5),
        kcal: 380,
        proteinG: 14,
        carbsG: 62,
        fatG: 8,
        fibreG: 9,
        sugarG: 14,
        sodiumMg: 120,
        photoPath: photo,
        groupId: 'g1',
        confirmed: true,
        source: FoodSource.photo,
      ),
      FoodEntry(
        id: 'b1',
        date: _day,
        meal: 'lunch',
        label: 'Chicken breast',
        atTs: _ts(12, 40),
        kcal: 248,
        proteinG: 46,
        carbsG: 0,
        fatG: 5,
        groupId: 'g2',
      ),
      FoodEntry(
        id: 'b2',
        date: _day,
        meal: 'lunch',
        label: 'Rice',
        atTs: _ts(12, 40),
        kcal: 206,
        proteinG: 4,
        carbsG: 45,
        fatG: 0,
        groupId: 'g2',
      ),
      FoodEntry(
        id: 'b3',
        date: _day,
        meal: 'lunch',
        label: 'Side salad',
        atTs: _ts(12, 40),
        kcal: 60,
        proteinG: 2,
        carbsG: 6,
        fatG: 3,
        groupId: 'g2',
      ),
      FoodEntry(
        id: 'c',
        date: _day,
        meal: 'snack',
        label: 'Something from the bakery',
        atTs: _ts(14, 10),
      ),
    ];

NutritionDayView _view(List<FoodEntry> es,
        {NutritionGoals goals = const NutritionGoals(), double? burned}) =>
    NutritionDayView(
      day: _day,
      entries: es,
      goals: goals,
      burned: burned,
      weekKcal: es.isEmpty
          ? const {}
          : const {
              '2026-11-30': 2200,
              '2026-12-01': 2650,
              _day: 894,
            },
    );

final _shot = GlobalKey();

Widget _app(Widget screen, double scale) => MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 1900),
        textScaler: TextScaler.linear(scale),
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: RepaintBoundary(key: _shot, child: screen),
      ),
    );

Future<void> _write(WidgetTester tester, String name) async {
  final dir = Platform.environment['NUTRI_SHOTS'];
  if (dir == null || dir.isEmpty) return;
  final b = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await tester.runAsync(() async {
    final image = await b.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  File('$dir/$name.png').writeAsBytesSync(png!);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The bundled icon fonts (Lucide), so icons are drawn and not tofu boxes.
Future<void> _loadIconFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final family = entry['family'] as String;
    if (family == 'Figtree' || family == 'DDINNums') continue;
    final loader = FontLoader(family);
    for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
}

void main() {
  late Directory tmp;
  late String photo;
  late FoodJobs jobs;

  setUpAll(() async {
    await loadAppFonts();
    await _loadIconFonts();
    tmp = Directory.systemTemp.createTempSync('nutri_day');
    final f = File('${tmp.path}/meal.jpg')..writeAsBytesSync(_jpeg(150, 60, 40));
    photo = f.path;
  });

  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    jobs = FoodJobs(
      downscale: false,
      photoSaver: (id, jpeg) async => null,
      analyzer: (config, {String text = '', List<Uint8List> photos = const []}) {
        if (text == 'ready') {
          return Future.value(const FoodEstimate(title: 'Chicken and rice', items: [
            FoodGuess(name: 'Chicken', grams: 150, kcal: 248),
            FoodGuess(name: 'Rice', grams: 180, kcal: 230),
          ]));
        }
        if (text == 'fail') {
          return Future.error(const FormatException('x'));
        }
        return Completer<FoodEstimate>().future;
      },
    );
  });

  tearDown(() => jobs.dispose());

  void bigPhone(WidgetTester t, {double w = 390, double h = 1900}) {
    t.view.physicalSize = Size(w * 2, h * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  Future<void> pumpScreen(WidgetTester t, NutritionLoader load,
      {double scale = 1}) async {
    await t.pumpWidget(_app(
        NutritionScreen(load: load, jobs: jobs, now: _now, initialDay: _day),
        scale));
    await _settle(t);
  }

  testWidgets('empty day: dashed card, set-targets card, nothing invented',
      (t) async {
    bigPhone(t, h: 900);
    await pumpScreen(t, (d) async => _view(const []));
    expect(find.text('Tap + to log your first meal'), findsOneWidget);
    expect(find.text('Set your targets'), findsOneWidget);
    // Nothing logged is 0 eaten; the ring numbers are real zeros, not blanks.
    expect(find.text('kcal eaten'), findsOneWidget);
    expect(find.text('NO TARGET'), findsOneWidget);
    expect(find.textContaining('burned'), findsNothing);
    await _write(t, 'nutri_day_empty');
    expect(t.takeException(), isNull);
  });

  testWidgets('with data: groups, subtotals, photo, jobs', (t) async {
    bigPhone(t, h: 1500);
    jobs
      ..start(
          config: CoachConfig(),
          date: _day,
          photo: _jpeg(30, 120, 200),
          text: 'slow')
      ..start(config: CoachConfig(), date: _day, text: 'ready')
      ..start(config: CoachConfig(), date: _day, text: 'fail');
    await pumpScreen(t, (d) async => _view(_entries(photo), goals: _goals, burned: 2310));
    // Let the photo decode (real async), then paint it.
    await t.runAsync(() async {
      final ctx = t.element(find.byType(NutritionScreen));
      await precacheImage(
              ResizeImage(FileImage(File(photo)), width: 160), ctx)
          .timeout(const Duration(seconds: 5), onTimeout: () {});
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await _settle(t);

    expect(find.text('of 2,400 eaten'), findsOneWidget);
    expect(find.text('2,310 burned'), findsOneWidget);
    // 380 + 248 + 206 + 60 = 894 kcal, no "+" for the food without a figure;
    // the gauge says what is left of the target.
    expect(find.textContaining('894'), findsWidgets);
    expect(find.text('1,506'), findsOneWidget); // 2400 - 894
    expect(find.text('LEFT'), findsOneWidget);
    expect(find.text('Today’s food'), findsOneWidget);
    // Protein: 14 + 46 + 4 + 2 = 66 of 150, 84 left.
    expect(find.text('PROTEIN'), findsOneWidget);
    // The three lunch foods are ONE card.
    expect(find.text('Chicken breast, Rice, Side salad'), findsOneWidget);
    // The food with no figures says so; no dash, never a 0.
    expect(find.text('Tap to add numbers'), findsOneWidget);
    expect(find.text('Analyzing your photo…'), findsOneWidget);
    expect(find.textContaining('no calories'), findsNothing);
    expect(find.textContaining('894+'), findsNothing);
    expect(find.text('Chicken and rice'), findsOneWidget);
    expect(find.text('Couldn’t analyze'), findsOneWidget);
    expect(find.text('Set your targets'), findsNothing);
    await _write(t, 'nutri_day_data');
    expect(t.takeException(), isNull);
  });

  testWidgets('the cross asks before removing a food', (t) async {
    bigPhone(t, h: 1500);
    await pumpScreen(t, (d) async => _view(_entries(photo), goals: _goals));
    await t.tap(find.byWidgetPredicate((w) =>
        w is Pressable && w.semanticLabel == 'Remove Oats with berries'));
    await _settle(t);
    expect(find.text('Delete this entry?'), findsOneWidget);
    await t.tap(find.byWidgetPredicate(
        (w) => w is Text && w.data?.toLowerCase() == 'cancel'));
    await _settle(t);
    expect(find.text('Oats with berries'), findsOneWidget);
  });

  testWidgets('3.0x text scale does not overflow', (t) async {
    bigPhone(t, h: 4200);
    jobs.start(config: CoachConfig(), date: _day, text: 'slow');
    await pumpScreen(
        t, (d) async => _view(_entries(photo), goals: _goals, burned: 2310),
        scale: 3.0);
    expect(t.takeException(), isNull);
    await _write(t, 'nutri_day_3x');
  });

  testWidgets('3.0x text scale, empty day, no overflow', (t) async {
    bigPhone(t, h: 4200);
    await pumpScreen(t, (d) async => _view(const []), scale: 3.0);
    expect(t.takeException(), isNull);
  });

  group('pure helpers', () {
    test('groupLog collapses a shared group id into one card', () {
      final items = groupLog(_entries('x'));
      expect(items.length, 3);
      expect(items[1].entries.length, 3);
      expect(items[1].title, 'Chicken breast, Rice, Side salad');
    });

    test('NutrientTally: null is not zero, a gap is a floor', () {
      final es = _entries('x');
      final kcal = NutrientTally.of(es, (e) => e.kcal);
      expect(kcal.value, 894);
      expect(kcal.floor, isTrue);
      expect(NutrientTally.of(const [], (e) => e.kcal).value, 0);
      expect(NutrientTally.of([es.last], (e) => e.kcal).value, isNull);
      // Sugar was reported once only.
      expect(NutrientTally.of(es, (e) => e.sugarG).floor, isTrue);
    });

    test('nutriInt', () {
      expect(nutriInt(1676.4), '1,676');
      expect(nutriInt(null), '—');
      expect(nutriInt(0), '0');
      expect(nutriInt(1234567), '1,234,567');
    });

    test('week starts on Monday', () {
      expect(nutritionWeekStart(DateTime(2026, 12, 6)), DateTime(2026, 11, 30));
      expect(nutritionWeekStart(DateTime(2026, 11, 30)), DateTime(2026, 11, 30));
    });
  });
}
