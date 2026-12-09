// The plus menu and the strength trainer: the four doors, the two tabs, the
// volume chart and its switch, the records list, the workouts list, and the
// workout editor's table of sets.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/strength_stats.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/strength_store.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/screens/plus_menu.dart';
import 'package:openstrap_edge/ui2/screens/strength_info.dart';
import 'package:openstrap_edge/ui2/screens/strength_intro.dart';
import 'package:openstrap_edge/ui2/screens/strength_ai.dart';
import 'package:openstrap_edge/ui2/screens/strength_library.dart';
import 'package:openstrap_edge/ui2/screens/strength_start.dart';
import 'package:openstrap_edge/ui2/screens/strength_record.dart';
import 'package:openstrap_edge/ui2/screens/strength_trainer.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

Widget _app(Widget home) =>
    MaterialApp(theme: buildTheme(), home: home);

int _daysAgo(int n) {
  final d = DateTime.now();
  return DateTime(d.year, d.month, d.day - n, 10).millisecondsSinceEpoch ~/ 1000;
}

LoggedRow _set(String s, String k, int reps, double? kg, int ts) =>
    (session: s, key: k, reps: reps, kg: kg, ts: ts);

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the plus menu offers four doors and hands one back', (t) async {
    t.view.physicalSize = const Size(411 * 2, 890 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    PlusChoice? got;
    await t.pumpWidget(_app(Scaffold(
      body: Builder(
        builder: (c) => Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 400, right: 20),
            child: PlusButton(
              onTap: () async => got = await showPlusMenu(
                  c, const Rect.fromLTWH(347, 400, 44, 44)),
            ),
          ),
        ),
      ),
    )));
    await t.tap(find.byType(PlusButton));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Start activity'), findsOneWidget);
    expect(find.text('Add activity'), findsOneWidget);
    expect(find.text('Strength trainer'), findsOneWidget);
    expect(find.text('Add to my journal'), findsOneWidget);
    // The button is a cross while it is open.
    expect(find.bySemanticsLabel('Close the menu'), findsWidgets);
    await t.tap(find.text('Strength trainer'));
    await t.pumpAndSettle();
    expect(got, PlusChoice.strength);
  });

  testWidgets('progress: volume, its switch, and the records', (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final rows = [
      _set('a', 'bench_press', 10, 100, _daysAgo(0)), // 1,000 this week
      _set('a', 'bench_press', 8, 80, _daysAgo(0)), //     640
      _set('b', 'bench_press', 5, 90, _daysAgo(40)),
      _set('a', 'fx:Pullups', 6, null, _daysAgo(0)),
    ];
    await t.pumpWidget(_app(StrengthTrainerScreen(
      data: (rows: rows, typed: const [], workouts: const []),
    )));
    await t.pump();
    expect(find.text('STRENGTH TRAINER'), findsOneWidget);
    expect(find.text('PROGRESS'), findsOneWidget);
    expect(find.text('MY WORKOUTS'), findsOneWidget);
    // The third tab is the library.
    expect(find.text('LIBRARY'), findsOneWidget);
    expect(find.text('Total Volume Load'), findsOneWidget);
    expect(find.text('AVG VOLUME LOAD'), findsOneWidget);
    // Month and six months; no week.
    expect(find.text('W'), findsNothing);
    expect(find.text('M'), findsOneWidget);
    expect(find.text('6M'), findsOneWidget);
    // The month shows weeks; one has 1,640 kg, so the mean is over the ones
    // that have a figure: just that one.
    expect(find.text('1,640'), findsOneWidget);
    await t.tap(find.text('6M'));
    await t.pump();
    expect(find.text('AVG VOLUME LOAD'), findsOneWidget);
    // Two months have sets in the six: 1,640 and 450 kg, so the mean is the
    // two of them.
    expect(find.text('1,045'), findsOneWidget);
    await t.tap(find.text('M'));
    await t.pump();

    // Records, from the logged sets: a load, and reps for the bodyweight lift.
    await t.scrollUntilVisible(find.text('Personal Records'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Personal Records'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('kg'), findsWidgets);
    expect(find.text('6'), findsOneWidget);
    expect(find.text('reps'), findsOneWidget);
  });

  testWidgets('my workouts: start, build, and the list', (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final w = StrengthWorkout.fresh('Push', const [
      PlannedExercise('bench_press', [PlannedSet(8, 60)]),
    ]);
    await t.pumpWidget(_app(StrengthTrainerScreen(
      tab: 1,
      data: (rows: const [], typed: const [], workouts: [w]),
    )));
    await t.pump();
    expect(find.text('QUICK START'), findsOneWidget);
    // The tab, and the label over the saved list.
    expect(find.text('MY WORKOUTS'), findsNWidgets(2));
    expect(find.text('PUSH'), findsOneWidget);
    expect(find.text('BUILD MANUALLY'), findsOneWidget);
    expect(find.text('GET STARTED'), findsOneWidget);
    // The AI card opens the chat.
    await t.tap(find.text('GET STARTED'));
    await t.pumpAndSettle();
    expect(find.byType(StrengthAiScreen), findsOneWidget);
  });

  testWidgets('my workouts with none saved invites the first one', (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const StrengthTrainerScreen(
      tab: 1,
      data: (rows: [], typed: [], workouts: []),
    )));
    await t.pump();
    expect(find.text('Create Your First Workout'), findsOneWidget);
    expect(find.text('GENERATE WITH AI'), findsOneWidget);
    expect(find.text('BUILD MANUALLY'), findsOneWidget);
    expect(find.text('MY WORKOUTS'), findsOneWidget, reason: 'the tab only');
  });

  testWidgets('progress with nothing logged shows the empty card and dashes',
      (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const StrengthTrainerScreen(
      data: (rows: [], typed: [], workouts: []),
    )));
    await t.pump();
    expect(find.text('Start Tracking Your Progress'), findsOneWidget);
    expect(find.text('--'), findsNWidgets(4));
    expect(find.text('Deadlift'), findsOneWidget);
    expect(find.text('Total Volume Load'), findsNothing);
  });

  testWidgets('the library: six routines that open in the editor', (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const StrengthTrainerScreen(
      tab: 2,
      data: (rows: [], typed: [], workouts: []),
    )));
    await t.pump();
    for (final r in strengthLibrary) {
      expect(find.text(r.name.toUpperCase()), findsOneWidget);
    }
    expect(find.text('60 min'), findsNWidgets(2));
    expect(find.text('ADVANCED'), findsWidgets);
    await t.tap(find.text('UPPER BODY PUSH'));
    await t.pumpAndSettle();
    expect(find.byType(WorkoutDetailsScreen), findsOneWidget);
  });

  test('every library routine is built from catalogue exercises', () {
    for (final r in strengthLibrary) {
      expect(r.exercises, isNotEmpty, reason: r.name);
      for (final e in r.exercises) {
        expect(exerciseByKey(e.key), isNotNull, reason: '${r.name}: ${e.key}');
        expect(e.sets, isNotEmpty);
      }
    }
  });

  testWidgets('the welcome shows on the first open and not again', (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await Prefs.ensureLoaded();
    Prefs.setBool('strength_intro_seen', false);
    Prefs.setBool('strength_coach_mark_seen', true);
    await t.pumpWidget(_app(const StrengthTrainerScreen(
      guides: true,
      data: (rows: [], typed: [], workouts: []),
    )));
    await t.pumpAndSettle();
    expect(find.text('Welcome to Strength Trainer'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Get started'));
    await t.pumpAndSettle();
    expect(find.textContaining('training journey'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Next'));
    await t.pumpAndSettle();
    expect(find.text('Let\u2019s Start Lifting!'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Done'));
    await t.pumpAndSettle();
    expect(find.text('STRENGTH TRAINER'), findsOneWidget);
    expect(strengthIntroSeen(), isTrue);

    // Opened again: straight to the hub.
    await t.pumpWidget(_app(const SizedBox()));
    await t.pumpWidget(_app(const StrengthTrainerScreen(
      guides: true,
      data: (rows: [], typed: [], workouts: []),
    )));
    await t.pumpAndSettle();
    expect(find.text('Welcome to Strength Trainer'), findsNothing);
  });

  testWidgets('the coach mark shows once and GOT IT keeps it away', (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await Prefs.ensureLoaded();
    Prefs.setBool('strength_intro_seen', true);
    Prefs.setBool('strength_coach_mark_seen', false);
    await t.pumpWidget(_app(const StrengthTrainerScreen(
      guides: true,
      data: (rows: [], typed: [], workouts: []),
    )));
    await t.pump();
    expect(find.text('GOT IT'), findsOneWidget);
    await t.tap(find.text('GOT IT'));
    await t.pump();
    expect(find.text('GOT IT'), findsNothing);
    expect(Prefs.getBool('strength_coach_mark_seen', false), isTrue);
    await t.pumpWidget(_app(const SizedBox()));
    await t.pumpWidget(_app(const StrengthTrainerScreen(
      guides: true,
      data: (rows: [], typed: [], workouts: []),
    )));
    await t.pump();
    expect(find.text('GOT IT'), findsNothing);
  });

  testWidgets('the (i) opens the page about Strength Trainer', (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const StrengthTrainerScreen(
      data: (rows: [], typed: [], workouts: []),
    )));
    await t.pump();
    await t.tap(find.text('i'));
    await t.pumpAndSettle();
    expect(find.byType(StrengthInfoScreen), findsOneWidget);
    expect(find.text('What is Strength Trainer and how does it impact Strain?'),
        findsOneWidget);
  });

  testWidgets('a record: the figure, its progress, and the way to change it',
      (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final rows = [
      _set('a', 'bench_press', 8, 70, _daysAgo(30)),
      _set('b', 'bench_press', 8, 75, _daysAgo(20)),
      _set('c', 'bench_press', 5, 82.5, _daysAgo(2)),
    ];
    await t.pumpWidget(_app(StrengthRecordScreen(
      exerciseKey: 'bench_press',
      data: (rows: rows, typed: const []),
    )));
    await t.pump();
    await t.pump();
    expect(find.text('PERSONAL RECORD'), findsOneWidget);
    expect(find.text('82.5'), findsOneWidget);
    expect(find.text('kg'), findsOneWidget);
    expect(find.byType(ScrubLine), findsOneWidget);
    expect(find.text('CHANGE THE RECORD'), findsOneWidget);
    expect(find.text('Remove the number I typed'), findsNothing);
  });

  testWidgets('a lift with one session draws no chart yet', (t) async {
    t.view.physicalSize = const Size(411 * 2, 1800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(StrengthRecordScreen(
      exerciseKey: 'bench_press',
      data: (rows: [_set('a', 'bench_press', 8, 70, _daysAgo(3))], typed: const []),
    )));
    await t.pump();
    await t.pump();
    expect(find.byType(ScrubLine), findsNothing);
    expect(find.textContaining('two sessions'), findsOneWidget);
  });

  test('kilograms are grouped by thousands', () {
    expect(groupedKg(1846), '1,846');
    expect(groupedKg(950), '950');
    expect(groupedKg(1234567), '1,234,567');
    expect(todayLabel(), isNotEmpty);
  });
}
