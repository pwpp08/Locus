// Home's calibration card can be swiped away until tomorrow, and the Add
// activity sheet will not save until an activity has been chosen.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/add_activity.dart';
import 'package:openstrap_edge/ui2/screens/calibration.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  testWidgets('swiping the calibration card away keeps it away for the day',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    const title = 'CALIBRATION TIMELINE';
    Widget app() => MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CalibrationCard(Calibration.of(days: 3)),
          ),
        );
    await t.pumpWidget(app());
    expect(find.text(title), findsOneWidget);
    await t.drag(find.text(title), const Offset(500, 0));
    await t.pumpAndSettle();
    expect(find.text(title), findsNothing);
    expect(Prefs.getString(Prefs.firstWeeksDismissedOn, ''), todayLabel());
    // Back on the screen later the same day, it is still gone.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app());
    expect(find.text(title), findsNothing);
    // Another day, it is back.
    Prefs.setString(Prefs.firstWeeksDismissedOn, '2000-01-01');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app());
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('the add-activity sheet names an activity before it saves',
      (t) async {
    t.view.physicalSize = const Size(411 * 3, 890 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Builder(
            builder: (c) => TextButton(
                onPressed: () => openAddActivity(c), child: const Text('open'))),
      ),
    ));
    await t.tap(find.text('open'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    expect(find.text('ADD ACTIVITY'), findsOneWidget);
    expect(find.text('SELECT ACTIVITY'), findsOneWidget);
    expect(find.text('SAVE'), findsOneWidget);
    // Choose one: the list opens, a row is tapped, the form says which.
    await t.tap(find.text('SELECT ACTIVITY'));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('SELECT YOUR ACTIVITY'), findsOneWidget);
    await t.tap(find.text('RECOVERY'));
    await t.pump();
    // A long list, built as it scrolls: go down to the row.
    await t.scrollUntilVisible(find.text('MEDITATION'), 400,
        scrollable: find.byType(Scrollable).last);
    await t.pump();
    expect(find.text('MEDITATION'), findsOneWidget);
    expect(find.text('RUNNING'), findsNothing);
    await t.tap(find.text('MEDITATION'));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ADD ACTIVITY'), findsOneWidget);
    expect(find.text('MEDITATION'), findsOneWidget);
    expect(find.text('SELECT ACTIVITY'), findsNothing);
  });

  test('a new day with nothing scored yet is not a sync problem', () {
    final now = DateTime(2026, 10, 26, 0, 8);
    bool quiet({
      bool bare = true,
      bool isToday = true,
      bool history = true,
      DateTime? last,
    }) =>
        newDayNothingYet(
            bare: bare,
            isToday: isToday,
            hasHistory: history,
            lastData: last ?? DateTime(2026, 10, 26, 0, 6),
            now: now);
    expect(quiet(), isTrue);
    // The band went quiet long ago: that one does want a sync.
    expect(quiet(last: DateTime(2026, 10, 25, 12)), isFalse);
    // A first run, a past day and a day with its own numbers are different.
    expect(quiet(history: false), isFalse);
    expect(quiet(isToday: false), isFalse);
    expect(quiet(bare: false), isFalse);
    expect(
        newDayNothingYet(
            bare: true, isToday: true, hasHistory: true, lastData: null, now: now),
        isFalse);
  });
}
