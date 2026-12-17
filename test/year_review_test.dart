// Year in review: the rolling 365 days in figures, and the story renders.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/year_review.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/ui2/screens/year_review.dart';
import 'package:openstrap_edge/ui2/ui2.dart' show BigButton;

import 'support/fonts.dart';
import 'support/strength_shots.dart';

const _today = '2026-12-17';
String _d(int n) {
  final d = DateTime.parse(_today);
  return dayLabelOf(DateTime(d.year, d.month, d.day + n, 12));
}

Map<String, Map<String, double>> _series() => {
      'recovery': {
        for (var i = 0; i < 300; i++) _d(-i): i % 10 < 6 ? 75.0 : (i % 10 < 9 ? 50 : 20),
        _d(-400): 99, // outside the year
      },
      'tst_min': {for (var i = 0; i < 300; i++) _d(-i): 420.0 + (i == 40 ? 200 : 0)},
      'resting_hr': {for (var i = 0; i < 300; i++) _d(-i): 50.0 + i / 30},
      'hrv': {for (var i = 0; i < 300; i++) _d(-i): 60.0 + (i % 60) / 6},
      'strain': {for (var i = 0; i < 300; i++) _d(-i): i == 12 ? 19.4 : 10.0},
      'steps': {for (var i = 0; i < 300; i++) _d(-i): 8000.0},
    };

void main() {
  setUpAll(loadAppFonts);

  test('figures over the rolling year', () {
    final r = yearReview(_today, _series());
    expect(r.from, _d(-364));
    expect(r.daysTracked, 300);
    expect(r.sleepHoursTotal, closeTo((300 * 420 + 200) / 60, .01));
    expect(r.longestNight!.day, _d(-40));
    expect(r.green, 180);
    expect(r.red, 30);
    expect(r.greenStreak, 6);
    expect(r.rhrLast! < r.rhrFirst!, isTrue);
    expect(r.hardestDay!.strain, 19.4);
    expect(r.stepsTotal, 300 * 8000);
    expect(r.enough, isTrue);
  });

  test('too little is not a year', () {
    expect(yearReview(_today, {'recovery': {_today: 70}}).enough, isFalse);
  });

  testWidgets('every page renders', (t) async {
    final r = yearReview(_today, _series());
    for (var page = 0; page < 6; page++) {
      await t.pumpWidget(MaterialApp(
          home: YearReviewScreen(
              key: ValueKey(page),
              review: r,
              initialPage: page,
              autoAdvance: false)));
      await t.pumpAndSettle();
      expect(_noException(t), isTrue);
      await shot(t, 'year_$page',
          YearReviewScreen(review: r, initialPage: page, autoAdvance: false),
          height: 1040);
    }
    // The last page ends on the share button.
    expect(find.byType(BigButton), findsOneWidget);
  });
}

bool _noException(WidgetTester t) => t.takeException() == null;
