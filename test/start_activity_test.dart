// Start Activity: the disc or the map, the quick picks, the targets (the strain
// one set by dragging round a dial), and a sleep or a nap started by hand. And the dial and the handle
// they are built from.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/screens/add_activity.dart'
    show saveRestWindow;
import 'package:openstrap_edge/ui2/screens/start_activity.dart';
import 'package:openstrap_edge/ui2/screens/window_editor.dart' show WindowKind;
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

Widget _app(Widget home) => MaterialApp(theme: buildTheme(), home: home);

void main() {
  setUpAll(loadAppFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
  });

  test('a strain reads as the band it sits in', () {
    expect(strainLevelOf(8.5), 'light');
    expect(strainLevelOf(10.0), 'light');
    expect(strainLevelOf(12), 'moderate');
    expect(strainLevelOf(16), 'strenuous');
    expect(strainLevelOf(19), 'all-out');
  });

  testWidgets(
    'a dial reads the angle of the finger, from twelve o\'clock, clockwise',
    (t) async {
      final seen = <double>[];
      await t.pumpWidget(
        _app(
          Scaffold(
            body: Center(
              child: DialScrubber(
                value: null,
                onChanged: seen.add,
                label: 'Dial',
                describe: (f) => '$f',
                child: const SizedBox(width: 200, height: 200),
              ),
            ),
          ),
        ),
      );
      final c = t.getCenter(find.byType(DialScrubber));
      // Three o'clock is a quarter turn.
      final g = await t.startGesture(c + const Offset(90, 0));
      expect(seen.last, closeTo(.25, .01));
      // Round to six, then nine.
      await g.moveTo(c + const Offset(0, 90));
      expect(seen.last, closeTo(.5, .01));
      await g.moveTo(c + const Offset(-90, 0));
      expect(seen.last, closeTo(.75, .01));
      // Carried past twelve it stays at the end: no jump back to nothing.
      await g.moveTo(c + const Offset(10, -90));
      expect(seen.last, 1.0);
      await g.up();
    },
  );

  testWidgets('a touch in the middle of the dial is not a drag', (t) async {
    final seen = <double>[];
    await t.pumpWidget(
      _app(
        Scaffold(
          body: Center(
            child: DialScrubber(
              value: null,
              onChanged: seen.add,
              label: 'Dial',
              describe: (f) => '$f',
              child: const SizedBox(width: 200, height: 200),
            ),
          ),
        ),
      ),
    );
    final g = await t.startGesture(t.getCenter(find.byType(DialScrubber)));
    await g.moveBy(const Offset(40, 0));
    await g.up();
    expect(seen, isEmpty);
  });

  testWidgets('the handle opens on a swipe up and on a tap', (t) async {
    final log = <String>[];
    await t.pumpWidget(
      _app(
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SwipeHandle(
              onSwipe: (up) => log.add(up ? 'up' : 'down'),
              onTap: () => log.add('tap'),
              semanticLabel: 'Handle',
              child: const SizedBox(width: 200, height: 80),
            ),
          ),
        ),
      ),
    );
    await t.drag(find.byType(SwipeHandle), const Offset(0, -60));
    await t.drag(find.byType(SwipeHandle), const Offset(0, 60));
    await t.tap(find.byType(SwipeHandle));
    expect(log, ['up', 'down', 'tap']);
  });

  testWidgets('opened from the plus menu it starts on Sleep', (t) async {
    t.view.physicalSize = const Size(411 * 2, 890 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const StartActivityScreen()));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('START SLEEP'), findsOneWidget);
    expect(find.text('GPS'), findsNothing);
  });

  testWidgets('a lift: the disc, the quick picks and the targets, no GPS', (
    t,
  ) async {
    t.view.physicalSize = const Size(411 * 2, 890 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      _app(StartActivityScreen(initial: activityByName('Weightlifting'))),
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('START ACTIVITY'), findsOneWidget);
    expect(find.text('SELECTED ACTIVITY'), findsOneWidget);
    expect(find.text('Weightlifting'), findsOneWidget);
    expect(find.text('BPM'), findsOneWidget);
    expect(find.text('GPS'), findsNothing);
    expect(find.text('Weightlifting Target'), findsOneWidget);
    expect(find.textContaining('Duration'), findsOneWidget);
    expect(find.textContaining('Distance'), findsNothing);
    expect(find.text('Strain'), findsOneWidget);
    expect(find.textContaining('Time in HR Zones'), findsOneWidget);
    expect(find.text('START'), findsOneWidget);

    // Ticking Strain sets the target the live session reads.
    await t.tap(find.text('Strain'));
    await t.pump();
    expect(Prefs.getString(Prefs.activityStrainTarget, ''), '10.0');
    expect(find.text('10.0'), findsOneWidget);

    // The card's switch turns every target off at once.
    await t.tap(find.bySemanticsLabel('Weightlifting target'));
    await t.pump();
    expect(Prefs.getString(Prefs.activityStrainTarget, ''), '');

    // A quick pick changes the activity.
    await t.tap(find.bySemanticsLabel('Running'));
    await t.pump();
    expect(find.text('Running'), findsOneWidget);
    expect(find.text('GPS'), findsOneWidget);
  });

  testWidgets('a run: the map header, the GPS switch and a distance target', (
    t,
  ) async {
    t.view.physicalSize = const Size(411 * 2, 890 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      _app(StartActivityScreen(initial: activityByName('Walking'))),
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('GPS'), findsOneWidget);
    expect(find.text('Walking Target'), findsOneWidget);
    expect(find.textContaining('Distance'), findsOneWidget);
    await t.tap(find.textContaining('Distance'));
    await t.pump();
    expect(Prefs.getString(Prefs.activityDistanceTarget, ''), '5.0');

    // Without GPS there is no route to measure, so no distance either.
    await t.tap(find.bySemanticsLabel('Record the route with GPS'));
    await t.pump();
    expect(find.textContaining('Distance'), findsNothing);
    expect(find.text('BPM'), findsOneWidget);
    expect(Prefs.getString(Prefs.activityDistanceTarget, ''), '');
  });

  testWidgets('distance and duration are set on wheels, with a buzz halfway', (
    t,
  ) async {
    t.view.physicalSize = const Size(411 * 2, 890 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      _app(StartActivityScreen(initial: activityByName('Running'))),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 120));
      }
    }

    void turn(int wheel, int item) =>
        (t
                    .widget<ListWheelScrollView>(
                      find.byType(ListWheelScrollView).at(wheel),
                    )
                    .controller
                as FixedExtentScrollController)
            .jumpToItem(item);

    await settle();
    await t.tap(find.bySemanticsLabel(RegExp('^Set Distance')));
    await settle();
    turn(0, 7);
    turn(1, 5);
    await settle();
    expect(find.text('At 3.75 km'), findsOneWidget);
    await t.tap(find.byType(AppSwitch));
    await settle();
    await t.tap(find.text('SET DISTANCE'));
    await settle();
    expect(Prefs.getString(Prefs.activityDistanceTarget, ''), '7.5');
    expect(Prefs.getBool(Prefs.activityDistanceHalf, false), isTrue);
    expect(Prefs.getBool(Prefs.activityTimerHalf, false), isFalse);

    await t.tap(find.bySemanticsLabel(RegExp('^Set Duration')));
    await settle();
    turn(0, 0);
    turn(1, 0);
    await settle();
    // Nothing at all is not a goal.
    await t.tap(find.text('SET DURATION'));
    await settle();
    expect(find.byType(ListWheelScrollView), findsNWidgets(2));
    turn(1, 25);
    await settle();
    expect(find.text('At 0:12:30'), findsOneWidget);
    await t.tap(find.text('SET DURATION'));
    await settle();
    expect(Prefs.getString(Prefs.activityTimer, ''), 'running|25');
  });

  testWidgets('the strain dial sets the target', (t) async {
    t.view.physicalSize = const Size(411 * 2, 890 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      _app(StartActivityScreen(initial: activityByName('Weightlifting'))),
    );
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.bySemanticsLabel(RegExp('^Set Strain')));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('ACTIVITY STRAIN'), findsOneWidget);
    // A finger on the ring at three o'clock is a quarter of the scale.
    final dial = find.byType(DialScrubber);
    final c = t.getCenter(dial);
    final r = t.getSize(dial).width / 2;
    final g = await t.startGesture(c + Offset(r - 8, 0));
    await g.up();
    await t.pump();
    final set = Prefs.getString(Prefs.activityStrainTarget, '');
    expect(['5.2', '5.3'], contains(set));
    expect(find.text('LIGHT'), findsOneWidget);
    expect(
      find.textContaining('light cardiovascular exertion'),
      findsOneWidget,
    );
  });

  testWidgets('a nap is started by hand and the screen reopens on it', (
    t,
  ) async {
    t.view.physicalSize = const Size(411 * 2, 890 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final since = DateTime.now().subtract(const Duration(minutes: 12));
    Prefs.setString(Prefs.restPending, 'nap|${since.millisecondsSinceEpoch}');
    await t.pumpWidget(_app(const StartActivityScreen()));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Nap'), findsOneWidget);
    expect(find.text('END NAP'), findsOneWidget);
    expect(find.text('DISCARD'), findsOneWidget);
    expect(find.textContaining('0:12:'), findsOneWidget);
    // No workout controls on a rest.
    expect(find.text('Nap Target'), findsNothing);
    expect(find.text('GPS'), findsNothing);
    await t.tap(find.text('DISCARD'));
    await t.pump();
    expect(Prefs.getString(Prefs.restPending, ''), '');
    expect(find.text('START NAP'), findsOneWidget);
  });

  test(
    'ending a hand-started sleep leaves nothing asking to end it again',
    () async {
      final end = DateTime.now();
      final since = end.subtract(const Duration(hours: 7));
      Prefs.setString(
        Prefs.restPending,
        'sleep|${since.millisecondsSinceEpoch}',
      );
      expect(Prefs.restRecording?.sleep, isTrue);
      await saveRestWindow(null, WindowKind.sleep, since, end);
      expect(Prefs.restRecording, isNull);
      expect(Prefs.getString(Prefs.awakeMarkedDay, ''), todayLabel());
    },
  );
}
