// "What stood out": the metrics furthest from their own usual, ranked, three
// at most; nothing with too short a history; and the Home card.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/stood_out.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/ui2/screens/home/home_card_deck.dart';
import 'package:openstrap_edge/ui2/screens/home/home_daily_cards.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import 'support/fonts.dart';
import 'support/strength_shots.dart';

const _today = '2026-12-17';
String _d(int n) {
  final d = DateTime.parse(_today);
  return dayLabelOf(DateTime(d.year, d.month, d.day + n, 12));
}

/// 30 days swinging ±[swing] around [mean], then [today] (on [at]).
Map<String, double> _s(double mean, double swing, double today,
        {int at = 0, int days = 30}) =>
    {
      for (var i = 1; i <= days; i++) _d(at - i): mean + (i.isEven ? swing : -swing),
      _d(at): today,
    };

Map<String, Map<String, double>> _series() => {
      'hrv': _s(60, 6, 84), // +4 swings, better
      'resting_hr': _s(52, 2, 58), // +3 swings, worse
      'resp_rate': _s(14, .5, 14.2), // inside the usual
      'tst_min': _s(420, 30, 330), // −3 swings
      'steps': _s(8000, 1000, 15000, at: -1), // yesterday, +7 swings
      'recovery': _s(70, 10, 80, days: 5), // too short a history
    };

void main() {
  setUpAll(loadAppFonts);

  test('ranked by distance, three at most', () {
    final o = stoodOut(_today, _series());
    expect([for (final x in o) x.metric.key], ['steps', 'hrv', 'resting_hr']);
    expect(o[1].better, isTrue);
    expect(o[2].better, isFalse);
    expect(o[0].better, isNull);
  });

  test('figures and lines', () {
    final o = stoodOut(_today, _series());
    expect(stoodOutFigure(o[0].metric, o[0].value), '15,000');
    expect(stoodOutFigure(o[1].metric, o[1].value), '84 ms');
    expect(stoodOutLine(o[1]), '40% above your usual');
    final sleep = stoodOut(_today, {'tst_min': _series()['tst_min']!});
    expect(stoodOutFigure(sleep.single.metric, 330), '5h 30m');
    expect(stoodOutLine(sleep.single), '1h 30m below your usual');
  });

  test('meanings', () {
    final o = stoodOut(_today, _series());
    for (final x in o) {
      expect(stoodOutMeaning(x), isNotEmpty);
    }
    expect(stoodOutDailyCard(const []), isNull);
  });

  testWidgets('Home card is a daily card, rows and meanings', (t) async {
    final items = stoodOut(_today, _series());
    final card = stoodOutDailyCard(items)!;
    expect(card.kind, DailyCardKind.stoodOut);
    Widget face() => Scaffold(
        body: Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x16, S.x4, 0),
            // Home's deck sits in a scroll view: its height is the card's.
            child: SingleChildScrollView(child: DailyCardDeck(cards: [card]))));
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: face()));
    await t.pumpAndSettle();
    // The deck also lays out an unseen copy of each card for its height.
    expect(find.text('What stood out').hitTestable(), findsOneWidget);
    expect(find.text("YESTERDAY'S STEPS").hitTestable(), findsOneWidget);
    expect(find.text('40% above your usual').hitTestable(), findsOneWidget);
    expect(find.text(stoodOutMeaning(items[1])).hitTestable(), findsOneWidget);
    await shot(t, 'stood_out', face(), height: 700);
  });
}
