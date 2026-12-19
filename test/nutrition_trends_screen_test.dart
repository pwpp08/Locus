import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/expenditure.dart';
import 'package:openstrap_edge/compute/nutrition_trends.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/nutrition_goals.dart';
import 'package:openstrap_edge/data/nutrition_store.dart';
import 'package:openstrap_edge/ui2/nutrition/nutrition_trends_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

final _now = DateTime(2026, 12, 6, 12);
const _today = '2026-12-06';
final _key = GlobalKey();

String _day(int back) =>
    dayLabelOf(DateTime(_now.year, _now.month, _now.day - back));

int _ts(int back, int hour) =>
    DateTime(_now.year, _now.month, _now.day - back, hour).millisecondsSinceEpoch ~/
    1000;

FoodEntry _e(String id, int back, int hour, double kcal,
        {double? p, double? c, double? f, String meal = 'lunch'}) =>
    FoodEntry(
      id: id,
      date: _day(back),
      meal: meal,
      label: 'Food $id',
      atTs: _ts(back, hour),
      kcal: kcal,
      proteinG: p,
      carbsG: c,
      fatG: f,
    );

/// 30 days: the last 9 past days complete (breakfast and a 19:00 dinner), two
/// partial days (no evening entry), one day nothing, an older run complete,
/// and today in progress.
TrendsData fixture({bool empty = false, NutritionGoals? goals}) {
  final days = <NutritionDay>[];
  for (var back = 29; back >= 0; back--) {
    final label = _day(back);
    final entries = <FoodEntry>[];
    if (!empty && back != 4) {
      if (back == 0) {
        entries.add(_e('t$back', back, 8, 640, p: 30, c: 70, f: 25, meal: 'breakfast'));
      } else if (back == 2 || back == 7) {
        // partial: nothing in the evening
        entries.add(_e('a$back', back, 9, 900, p: 50, c: 90, f: 30, meal: 'breakfast'));
      } else {
        final k = 1800.0 + (back % 5) * 150;
        entries.add(_e('b$back', back, 8, k * .35, p: 25, c: 60, f: 20, meal: 'breakfast'));
        entries.add(_e('d$back', back, 19, k * .65, p: 80, c: 150, f: 45, meal: 'dinner'));
      }
    }
    days.add(rollupDay(label, entries, today: _today));
  }
  final weights = <String, double>{
    for (var back = 70; back >= 0; back -= 3) _day(back): 82.0 - (70 - back) * .05,
  };
  return TrendsData(
    window: NutritionWindow(days),
    today: _today,
    strap: {
      for (var back = 1; back < 30; back++) _day(back): 2500.0 + (back % 4) * 90,
    },
    weightRaw: empty ? const {} : weights,
    expenditure: empty ? null : const ExpenditureEstimate(2620, ExpenditureSource.strap, 12),
    goals: goals ??
        (empty
            ? const NutritionGoals()
            : NutritionGoals.compute(
                expenditureKcal: 2620, weightKg: 80, goal: GoalKind.lose)),
  );
}

Future<void> _loadIcons() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final family = entry['family'] as String;
    if (!family.contains('packages/')) continue;
    final loader = FontLoader(family);
    for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
}

Widget _app(Widget screen, {double scale = 1}) => MediaQuery(
      data: MediaQueryData(
          size: const Size(390, 844), textScaler: TextScaler.linear(scale)),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: RepaintBoundary(key: _key, child: screen),
      ),
    );

Future<void> _shoot(WidgetTester t, String name) async {
  final dir = Platform.environment['NUTRI_SHOTS'];
  if (dir == null) return;
  final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return bytes!.buffer.asUint8List();
  });
  File('$dir/$name.png').writeAsBytesSync(png!);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await _loadIcons();
  });

  group('trends data', () {
    test('averages count complete days only and skip partial ones', () {
      final d = fixture();
      final w = d.last(7); // back 6..0: 2 partial (back 2), nothing (4), today
      expect(w.span, 7);
      // logged: back 6,5,3,2,1,0 (back 4 empty) = 6
      expect(w.daysLogged, 6);
      // complete: back 6,5,3,1 ; partial: back 2 ; today in progress
      expect(w.counted.length, 4);
      final ks = [for (final b in [6, 5, 3, 1]) 1800.0 + (b % 5) * 150];
      expect(w.meanKcal.value, closeTo(ks.reduce((a, b) => a + b) / ks.length, .01));
      expect(w.meanKcal.days, 4);
      expect(w.daysExcluded, 2); // the partial day and today
    });

    test('a range with nothing complete has no average, not zero', () {
      final d = fixture(empty: true);
      expect(d.last(7).meanKcal.value, isNull);
      expect(d.last(7).daysLogged, 0);
    });

    test('weight changes are null when the data does not reach back', () {
      final fresh = {
        _day(0): 80.0,
        _day(8): 80.4,
        _day(15): 80.9,
        _day(31): 81.5,
      };
      final ch = buildWeightChanges(fresh, _today);
      expect(ch[0].kg, closeTo(-.4, 1e-9));
      expect(ch[1].kg, closeTo(-.9, 1e-9));
      expect(ch[2].kg, closeTo(-1.5, 1e-9));
      expect(ch[3].kg, isNull, reason: 'nothing within reach of 90 days back');

      final stale = buildWeightChanges({_day(20): 80.0, _day(40): 81.0}, _today);
      expect(stale.every((c) => c.kg == null), isTrue,
          reason: 'the newest reading is not now');
    });

    test('burn averages past days only and says how many', () {
      final b = fixture().burn(7);
      expect(b.days, 6, reason: 'today is still running');
      expect(b.kcal, isNotNull);
    });
  });

  group('trends screen', () {
    testWidgets('shows the data, the logged-day count and the source',
        (t) async {
      t.view.physicalSize = const Size(780, 4400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(NutritionTrendsScreen(data: fixture())));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.text('6 of 7'), findsOneWidget);
      expect(find.text('Measured by your band'.toUpperCase()), findsOneWidget);
      expect(find.text('Averages from 4 full days.'), findsOneWidget);
      await _shoot(t, 'nutri_d2_trends_7');
      await t.tap(find.text('30 days').first);
      await t.pump();
      expect(find.textContaining('of 30'), findsOneWidget);
      await _shoot(t, 'nutri_d2_trends_30');
    });

    testWidgets('empty data draws honest empty states, no exception',
        (t) async {
      t.view.physicalSize = const Size(780, 3000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(NutritionTrendsScreen(data: fixture(empty: true))));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.text('No meals logged in this range'), findsOneWidget);
      expect(find.text('0 of 7'), findsOneWidget);
      await _shoot(t, 'nutri_d2_trends_empty');
    });

    testWidgets('one day so far shows that day, not a dash', (t) async {
      t.view.physicalSize = const Size(780, 3000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final full = fixture();
      final days = [
        for (final d in full.window.days)
          d.date == _today ? d : rollupDay(d.date, const [], today: _today),
      ];
      await t.pumpWidget(_app(NutritionTrendsScreen(
          data: TrendsData(
              window: NutritionWindow(days),
              today: _today,
              strap: full.strap,
              weightRaw: const {},
              expenditure: full.expenditure,
              goals: full.goals))));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.text('TODAY SO FAR'), findsOneWidget);
      expect(find.text('640'), findsOneWidget);
      await _shoot(t, 'nutri_d2_trends_first');
    });

    for (final scale in [3.0, 3.1]) {
      testWidgets('no overflow at ${scale}x text', (t) async {
        t.view.physicalSize = const Size(780, 9000);
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(
            _app(NutritionTrendsScreen(data: fixture()), scale: scale));
        await t.pump();
        expect(t.takeException(), isNull);
        await t.tap(find.text('30 days').first);
        await t.pump();
        expect(t.takeException(), isNull);
        if (scale == 3.0) await _shoot(t, 'nutri_d2_trends_3x');
      });
    }
  });
}
