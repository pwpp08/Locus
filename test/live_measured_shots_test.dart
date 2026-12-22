// The live screen: its three pages, the paused header and the End Workout
// dialog. The behaviour runs always; the pictures only when SHOTS_OUT names a
// folder.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/strength_shots.dart';

LiveFeed _feed() => LiveFeed(
      hr: 154,
      maxHr: 165,
      calories: 37,
      strain: 5.4,
      distanceKm: .55,
      hrCurve: const [118, 122, 128, 130, 131, 133, 134, 128],
      hrTrace: [
        for (var i = 0; i < 160; i++)
          (i < 70 ? 118.0 + i * .12 : 118.0 + 34 * (1 - 1 / (1 + (i - 70) / 6))) +
              (i * 37 % 7) * .7,
      ],
      zoneLowerBpm: const [98, 117, 137, 156, 176],
      zoneMaxHr: 195,
      gpsActive: true,
      bandConnected: true,
      routeGeo: const [
        (47.4970, 19.0400), (47.4978, 19.0407), (47.4986, 19.0411),
        (47.4990, 19.0425), (47.4983, 19.0436), (47.4972, 19.0430),
      ],
    );

Widget _live(int tab) =>
    LiveMeasured(activityByName('walking')!, feed: _feed, tab: tab);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(const {});
    await Prefs.ensureLoaded();
    LiveDraft.clear();
  });

  testWidgets('the pages swipe, and the flag pauses into End & Save',
      (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: _live(0)));
    await t.pumpAndSettle();
    expect(find.text('ACTIVITY STRAIN'), findsOneWidget);
    expect(find.text('5.4'), findsOneWidget);

    await t.tap(find.text('Heart Rate'));
    await t.pumpAndSettle();
    expect(find.text('Zone 3'), findsOneWidget);
    await t.drag(find.byType(PageView), const Offset(-350, 0));
    await t.pumpAndSettle();
    await t.tap(find.text('Map'));
    await t.pumpAndSettle();
    expect(find.text('DISTANCE'), findsOneWidget);

    expect(find.text('End & Save'), findsNothing);
    await t.tap(find.bySemanticsLabel('Pause'));
    await t.pumpAndSettle();
    await t.tap(find.text('End & Save'));
    await t.pumpAndSettle();
    expect(find.text('END WORKOUT'), findsOneWidget);
    await t.tap(find.text('CANCEL'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Resume'));
    await t.pumpAndSettle();
    expect(find.text('End & Save'), findsNothing);
    expect(t.takeException(), isNull);
  });

  for (final (name, size, scale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('large text', const Size(393, 852), 1.6),
  ]) {
    testWidgets('nothing overflows on $name', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      for (final tab in [0, 1, 2]) {
        await t.pumpWidget(MaterialApp(
            key: ValueKey(tab),
            theme: buildTheme(),
            builder: (c, w) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: w!),
            home: _live(tab)));
        await t.pumpAndSettle();
        await t.tap(find.bySemanticsLabel('Pause'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'page $tab');
      }
    });
  }

  testWidgets('renders (SHOTS_OUT only)', (t) async {
    if (shotsOut == null) return;
    await shot(t, 'live_strain', _live(0));
    await shot(t, 'live_heart', KeyedSubtree(key: UniqueKey(), child: _live(1)));
    await shot(t, 'live_map', KeyedSubtree(key: UniqueKey(), child: _live(2)));
    LiveDraft.begin(activityByName('walking')!).setPaused(true);
    await shot(t, 'live_paused', KeyedSubtree(key: UniqueKey(), child: _live(1)));
    LiveDraft.clear();
  });
}
