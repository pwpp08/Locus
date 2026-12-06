// The x on Sleep Detected: a discarded detected stretch is stored once, hides
// only a window that starts inside it, and the Home pieces around it hold.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/sleep_discard.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/home/home_data.dart';
import 'package:openstrap_edge/ui2/screens/home/home_dials.dart';
import 'package:openstrap_edge/ui2/screens/home/home_get_started.dart';
import 'package:openstrap_edge/ui2/screens/home/home_my_day.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
  });

  test('a discard is persisted, idempotent, and hides only its own stretch',
      () {
    const onset = 1800000000, until = onset + 5820;
    expect(SleepDiscard.covers(onset), isFalse);
    SleepDiscard.add(onset, until);
    SleepDiscard.add(onset, until);
    expect(SleepDiscard.all(), [(onset, until)]);
    // Stored in prefs, so a restart reads it back.
    expect(Prefs.getString(Prefs.sleepDiscarded, ''), isNotEmpty);
    // The same night with its onset nudged is the same stretch.
    expect(SleepDiscard.covers(onset), isTrue);
    expect(SleepDiscard.covers(onset - 600), isTrue);
    // A later sleep is a different night.
    expect(SleepDiscard.covers(until + 3 * 3600), isFalse);
    expect(SleepDiscard.covers(null), isFalse);
    // A later tap on the same night only widens it.
    SleepDiscard.add(onset, until + 600);
    expect(SleepDiscard.all(), [(onset, until + 600)]);
  });

  test('with no score, the line under the dials says why; scored: none', () {
    expect(noScoreNote(const HomeData(), null),
        'Recovery scores after your next sleep');
    expect(
        noScoreNote(
            const HomeData(
                strain: Metric(
                    value: 7, unit: 'strain', confidence: 1, tier: MetricTier.high)),
            null),
        isNull);
  });

  testWidgets('the tiny x on the card calls onClose, not onOpen', (t) async {
    var closed = 0, opened = 0;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: PromptCard(
            title: 'Sleep Detected',
            body: 'Ready?',
            cta: 'END SLEEP',
            onOpen: () => opened++,
            onClose: () => closed++),
      ),
    ));
    await t.tap(find.bySemanticsLabel('Dismiss'));
    expect(closed, 1);
    expect(opened, 0);
  });

  for (final scale in [1.0, 3.0]) {
    testWidgets('NO SLEEP and ADD SLEEP never overlap at ${scale}x',
        (t) async {
      t.view.physicalSize = const Size(360 * 3, 800 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (c, w) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!),
        home: Scaffold(body: HomeNoSleepRow(onAdd: () {})),
      ));
      expect(t.takeException(), isNull);
      final a = t.getRect(find.text('NO SLEEP'));
      final b = t.getRect(find.text('ADD SLEEP'));
      expect(a.overlaps(b), isFalse);
      expect(a.right, lessThanOrEqualTo(b.left));
    });
  }
}
