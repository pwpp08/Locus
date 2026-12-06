// My Dashboard's tiles (dash_tile.dart): a vital sits on a bar between your
// own usual low and high, steps, recovery, VO₂ max and calories draw their
// own picture, and nothing is drawn for a figure that is not there.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/dash_tile.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

const _today = '2026-08-16';

/// [nights] days before today around [base], and today's [last].
Map<String, double> _series(int nights, double base, double? last,
    {double spread = 4}) =>
    {
      for (var i = 1; i <= nights; i++)
        shiftDay(_today, -i): base + spread * ((i * 7 % 5) - 2) / 2,
      ?(last == null ? null : _today): ?last,
    };

Future<void> _pump(WidgetTester t, Widget w, {double scale = 1}) async {
  await t.pumpWidget(MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(padding: const EdgeInsets.all(S.x4), child: w),
        ),
      ),
    ),
  ));
}

DashboardRows _rows(
  List<String> ids,
  Map<String, Map<String, double>> daily, {
  Set<String>? wide,
  int? stepGoal,
  double? vo2Target,
}) =>
    DashboardRows(
      ids: ids,
      small: {...ids}.difference(wide ?? {}),
      wide: wide ?? const {},
      today: _today,
      daily: daily,
      stepGoal: stepGoal,
      vo2Target: vo2Target,
      onOpen: (_) {},
    );

void main() {
  setUpAll(loadAppFonts);

  group('dashNormalOf', () {
    test('a figure above, within and below the middle half of its nights', () {
      final above = dashNormalOf('hrv', _series(30, 60, 90), _today)!;
      expect(above.side, DashSide.above);
      expect(above.lo, lessThan(above.hi));
      expect(dashNormalOf('hrv', _series(30, 60, 60), _today)!.side,
          DashSide.within);
      expect(dashNormalOf('hrv', _series(30, 60, 30), _today)!.side,
          DashSide.below);
    });

    test('no range under 14 nights, none for a metric without one', () {
      expect(dashNormalOf('hrv', _series(13, 60, 60), _today), isNull);
      expect(dashNormalOf('hrv', _series(14, 60, 60), _today), isNotNull);
      expect(dashNormalOf('steps', _series(30, 6000, 6000, spread: 900), _today),
          isNull);
      expect(dashNormalOf('hrv', _series(30, 60, null, spread: 4)
        ..remove(shiftDay(_today, -1)), _today) , isNotNull);
    });

    test('the range is read from the nights before the figure, not with it',
        () {
      final r = dashNormalOf('resting_hr', _series(30, 54, 120, spread: 2), _today)!;
      expect(r.hi, lessThan(60));
      expect(r.value, 120);
    });
  });

  test('the words under a figure', () {
    expect(dashSideWords(DashSide.above), 'Above your normal');
    expect(dashSideWords(DashSide.within), 'Within your normal');
    expect(dashSideWords(DashSide.below), 'Below your normal');
    expect(dashUsualWords(60, 60.5, weekly: false), 'Same as usual');
    expect(dashUsualWords(70, 60, weekly: false), 'Above your usual');
    expect(dashUsualWords(50, 60, weekly: true), 'Down on last week');
    expect(dashUsualWords(50, null, weekly: false), isNull);
    expect(dashVo2Band(42, 42).words, 'On target');
    expect(dashVo2Band(30, 42).step, 0);
    expect(dashVo2Band(60, 42).step, 4);
  });

  group('the tiles', () {
    testWidgets('a vital above its range: figure, words, ends and a knob',
        (t) async {
      await _pump(t, _rows(['hrv', 'resting_hr'], {
        'hrv': _series(30, 60, 90),
        'resting_hr': _series(30, 54, 54, spread: 2),
      }));
      expect(find.text('Above your normal'), findsOneWidget);
      expect(find.text('Within your normal'), findsOneWidget);
      expect(find.text('90'), findsOneWidget);
      expect(find.text('ms'), findsOneWidget);
      expect(find.byType(DashRangeBar), findsNWidgets(2));
      expect(t.takeException(), isNull);
    });

    testWidgets('a vital below its range', (t) async {
      await _pump(t, _rows(['hrv'], {'hrv': _series(30, 60, 30)}));
      expect(find.text('Below your normal'), findsOneWidget);
      expect(find.byType(DashRangeBar), findsOneWidget);
    });

    testWidgets('no baseline yet: no bar, a neutral line, the week instead',
        (t) async {
      await _pump(t, _rows(['hrv'], {'hrv': _series(5, 60, 62)}));
      expect(find.text('Building your normal'), findsOneWidget);
      expect(find.byType(DashRangeBar), findsNothing);
      expect(find.text('62'), findsOneWidget);
    });

    testWidgets('no figure: dashes, no words, no picture', (t) async {
      await _pump(t, _rows(['hrv', 'steps'], const {}));
      expect(find.text('--'), findsNWidgets(2));
      expect(find.byType(DashRangeBar), findsNothing);
      expect(find.byType(DashArcMeter), findsNothing);
      expect(find.textContaining('your normal'), findsNothing);
    });

    testWidgets('steps fill an arc toward the goal; VO2 max reads its target',
        (t) async {
      await _pump(
        t,
        _rows(['steps', 'vo2max', 'calories'], {
          'steps': _series(10, 6000, 7500, spread: 900),
          'vo2max': _series(10, 45, 50, spread: .5),
          'calories': _series(10, 2300, 2400, spread: 200),
        }, stepGoal: 10000, vo2Target: 42),
      );
      expect(find.text('75% of your goal'), findsOneWidget);
      expect(find.byType(DashArcMeter), findsOneWidget);
      expect(find.text('Above target'), findsOneWidget);
      expect(find.byType(DashSegments), findsOneWidget);
      expect(find.byType(DashPairBars), findsOneWidget);
    });

    testWidgets('a 2×1 range tile keeps the bar beside the figure', (t) async {
      await _pump(
        t,
        _rows(['hrv'], {'hrv': _series(30, 60, 62)}, wide: {'hrv'}),
      );
      expect(find.byType(DashRangeBar), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('the ⓘ opens what the metric is', (t) async {
      await _pump(t, _rows(['hrv'], {'hrv': _series(30, 60, 62)}));
      await t.tap(find.bySemanticsLabel('About Heart rate variability'));
      await t.pumpAndSettle();
      expect(find.textContaining('variability', findRichText: true),
          findsWidgets);
    });

    for (final scale in [1.0, 2.0, 3.1]) {
      testWidgets('no overflow at ${scale}x text', (t) async {
        await _pump(
          t,
          _rows(['hrv', 'resting_hr', 'steps', 'vo2max', 'calories', 'recovery'], {
            'hrv': _series(30, 60, 90),
            'resting_hr': _series(30, 54, 54, spread: 2),
            'steps': _series(10, 6000, 12480, spread: 900),
            'vo2max': _series(10, 45, 50, spread: .5),
            'calories': _series(10, 2300, 2400, spread: 200),
            'recovery': _series(10, 60, 64, spread: 9),
          }, stepGoal: 10000, vo2Target: 42),
          scale: scale,
        );
        expect(t.takeException(), isNull);
      });
    }
  });
}
