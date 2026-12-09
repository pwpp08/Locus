// Home's deck of daily cards: a throw or the badge puts the top card away for
// the rest of the day, a short drag springs back, and the deck folds away
// when the last card goes.

import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart' show TrendViewScreen;
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

const _cards = [
  DailyCard(
    DailyCardKind.firstRed,
    'First red in a while',
    'Recovery is 28%, your first red in 24 scored mornings. One low '
        'morning is a cue to go easy, not a trend.',
    bars: [72, 64, 58, 81, 77, 69, 28],
    lit: C.recRed,
  ),
  DailyCard(
    DailyCardKind.hrvHigh,
    'HRV above your usual',
    'Last night\'s HRV of 68 ms was 19% above your 30-day average of 57 ms. '
        'Your body is handling its load well.',
  ),
  DailyCard(
    DailyCardKind.stepGoal,
    'Step goal reached',
    'You walked 11,240 steps yesterday, past your goal of 10,000.',
  ),
];

final _key = GlobalKey();

Widget _app({List<DailyCard> cards = _cards, String? day}) => MaterialApp(
  theme: buildTheme(),
  home: Scaffold(
    backgroundColor: const P().bg,
    body: RepaintBoundary(
      key: _key,
      child: ColoredBox(
        color: const P().bg,
        child: ListView(
          padding: const EdgeInsets.all(S.x4),
          children: [
            DailyCardDeck(cards: cards, day: day ?? todayLabel()),
            const SizedBox(height: S.x3, key: ValueKey('below')),
          ],
        ),
      ),
    ),
  ),
);

Finder _shown(String title) => find.text(title).hitTestable();

void main() {
  setUpAll(loadAppFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    // Prefs keeps its first instance across tests; start each one clean.
    Prefs.setString(Prefs.dailyCardsDismissed, '');
    DailyCardDeck.resetAllSet();
  });

  testWidgets('a throw puts the top card away for the rest of the day', (
    t,
  ) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    expect(_shown('First red in a while'), findsOneWidget);
    expect(_shown('3'), findsOneWidget, reason: 'the badge counts the deck');

    await t.fling(_shown('First red in a while'), const Offset(160, 0), 1500);
    await t.pumpAndSettle();
    expect(find.text('First red in a while'), findsNothing);
    expect(_shown('HRV above your usual'), findsOneWidget);
    expect(_shown('2'), findsOneWidget);
    expect(
      Prefs.getString(Prefs.dailyCardsDismissed, ''),
      '${todayLabel()}|firstRed',
    );

    // Back on Home later the same day, it stays away.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app());
    expect(find.text('First red in a while'), findsNothing);
    expect(_shown('HRV above your usual'), findsOneWidget);

    // Another day, the stale list is cleared and nothing is put away.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(day: '2099-01-01'));
    expect(_shown('First red in a while'), findsOneWidget);
    expect(Prefs.getString(Prefs.dailyCardsDismissed, ''), '');
  });

  testWidgets('a short, slow drag springs back', (t) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    final at = t.getTopLeft(_shown('First red in a while'));
    final g = await t.startGesture(t.getCenter(_shown('First red in a while')));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(8, 0));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(
      t.getTopLeft(find.text('First red in a while').last).dx,
      greaterThan(at.dx + 40),
      reason: 'the card follows the finger',
    );
    await t.pump(const Duration(milliseconds: 400));
    await g.up();
    await t.pumpAndSettle();
    expect(
      t.getTopLeft(_shown('First red in a while')).dx,
      moreOrLessEquals(at.dx, epsilon: .5),
    );
    expect(Prefs.getString(Prefs.dailyCardsDismissed, ''), '');
  });

  testWidgets(
    'the badge puts the top card away; the deck folds after the last',
    (t) async {
      t.view.physicalSize = const Size(393 * 3, 852 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(cards: [_cards[2]]));
      final below = t.getTopLeft(find.byKey(const ValueKey('below'))).dy;
      expect(below, greaterThan(S.x16));
      await t.tap(find.byIcon(LucideIcons.check).hitTestable());
      await t.pumpAndSettle();
      expect(find.text('Step goal reached'), findsNothing);
      expect(find.text('You’re all set.'), findsOneWidget,
          reason: 'the last card goes: the all-set mark stands in its place');
      await t.pump(Motion.tick + Motion.base);
      await t.pumpAndSettle();
      expect(find.text('You’re all set.'), findsNothing,
          reason: 'about a second later it fades out and its space folds');
      expect(t.getTopLeft(find.byKey(const ValueKey('below'))).dy, S.x4);
    },
  );

  group('the all-set mark', () {
    const last = [
      DailyCard(DailyCardKind.stepGoal, 'Step goal reached',
          'You walked 11,240 steps yesterday, past your goal of 10,000.'),
    ];
    const mark = 'You’re all set.';

    Future<double> below(WidgetTester t) async =>
        t.getTopLeft(find.byKey(const ValueKey('below'))).dy;

    Future<void> putLastAway(WidgetTester t) async {
      t.view.physicalSize = const Size(393 * 3, 852 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(cards: last));
      await t.tap(find.byIcon(LucideIcons.check).hitTestable());
      await t.pumpAndSettle();
    }

    testWidgets('swiping the last card shows it, a second later it is gone',
        (t) async {
      await putLastAway(t);
      expect(find.text(mark), findsOneWidget);
      final open = await below(t);
      expect(open, greaterThan(S.x16), reason: 'the mark takes its room');

      await t.pump(Motion.tick - const Duration(milliseconds: 100));
      expect(find.text(mark), findsOneWidget, reason: 'still held');
      await t.pump(const Duration(milliseconds: 200));
      await t.pump(Motion.slow + const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(find.text(mark), findsNothing);
      expect(await below(t), S.x4, reason: 'the space folds');
    });

    testWidgets('a deck mounted with every card already away shows nothing',
        (t) async {
      Prefs.setString(Prefs.dailyCardsDismissed,
          '${todayLabel()}|stepGoal');
      await t.pumpWidget(_app(cards: last));
      expect(find.text(mark), findsNothing);
      await t.pump(Motion.tick + Motion.slow);
      await t.pumpAndSettle();
      expect(find.text(mark), findsNothing);
      expect(await below(t), S.x4);
    });

    testWidgets('a rebuild in the window still ends hidden', (t) async {
      await putLastAway(t);
      expect(find.text(mark), findsOneWidget);
      await t.pump(const Duration(milliseconds: 300));
      // A sync rebuilds Home with a new list of the same cards.
      await t.pumpWidget(_app(cards: [...last]));
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpWidget(_app(cards: [...last]));
      expect(find.text(mark), findsOneWidget, reason: 'the window is not reset');
      await t.pump(Motion.tick);
      await t.pump(Motion.slow + const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(find.text(mark), findsNothing);
      expect(await below(t), S.x4);
    });

    testWidgets('a remount, in the window or after it, never brings it back',
        (t) async {
      await putLastAway(t);
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(_app(cards: last));
      await t.pumpAndSettle();
      expect(find.text(mark), findsNothing, reason: 'mounted into the window');
      await t.pump(Motion.tick + Motion.slow);
      await t.pumpAndSettle();
      expect(find.text(mark), findsNothing);

      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(_app(cards: last));
      await t.pump(Motion.tick + Motion.slow);
      await t.pumpAndSettle();
      expect(find.text(mark), findsNothing, reason: 'scrolled away and back');
      expect(await below(t), S.x4);
    });

    testWidgets('switching the day drops it and it does not return',
        (t) async {
      await putLastAway(t);
      expect(find.text(mark), findsOneWidget);
      await t.pumpWidget(_app(cards: const [], day: '2099-01-01'));
      await t.pumpAndSettle();
      expect(find.text(mark), findsNothing);

      // Another day's list clears today's put-away cards, so the card is
      // back; whatever the deck shows, it is not the mark.
      await t.pumpWidget(_app(cards: last));
      await t.pump(Motion.tick + Motion.slow);
      await t.pumpAndSettle();
      expect(find.text(mark), findsNothing);
    });
  });

  testWidgets('no cards today: no deck, no all-set mark', (t) async {
    await t.pumpWidget(_app(cards: const []));
    await t.pumpAndSettle();
    expect(find.text('You’re all set.'), findsNothing);
    expect(
      t.getTopLeft(find.byKey(const ValueKey('below'))).dy,
      S.x4,
      reason: 'never any cards, not even the deck gap',
    );
  });

  testWidgets('cards all put away earlier today: nothing on arrival', (t) async {
    Prefs.setString(Prefs.dailyCardsDismissed,
        '${todayLabel()}|${[for (final c in _cards) c.kind.name].join(',')}');
    await t.pumpWidget(_app());
    await t.pumpAndSettle();
    expect(find.text('You’re all set.'), findsNothing);
  });

  testWidgets('every card is solid: nothing shows through the top one', (
    t,
  ) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    await t.pump();
    // A card is the Container that carries the card radius; each one is fully
    // opaque, or the card beneath shows through as a second outline.
    final cards = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration! as BoxDecoration).borderRadius == R.rCard,
    );
    expect(cards, findsWidgets);
    for (final c in t.widgetList<Container>(cards)) {
      expect((c.decoration! as BoxDecoration).color!.a, 1.0);
    }
  });

  testWidgets('the badge fills pink with the swipe and drains on release', (
    t,
  ) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    double? pink() {
      final f = find.byWidgetPredicate(
        (w) => w is FractionallySizedBox && w.child is DecoratedBox,
      );
      if (f.evaluate().isEmpty) return null;
      final box = t.widget<FractionallySizedBox>(f.first);
      final g = ((box.child! as DecoratedBox).decoration as BoxDecoration)
          .gradient! as LinearGradient;
      expect(g.colors, const [DC.swipeA, DC.swipeB]);
      return box.heightFactor;
    }

    expect(pink(), isNull, reason: 'no pink at rest');
    final g = await t.startGesture(t.getCenter(_shown('First red in a while')));
    for (var i = 0; i < 4; i++) {
      await g.moveBy(const Offset(8, 0));
      await t.pump(const Duration(milliseconds: 50));
    }
    final half = pink()!;
    expect(half, inExclusiveRange(0, 1), reason: 'part of the way');
    await g.moveBy(const Offset(12, 0));
    await t.pump(const Duration(milliseconds: 50));
    final peak = pink()!;
    expect(peak, greaterThan(half), reason: 'it follows the finger');
    await t.pump(const Duration(milliseconds: 400));
    await g.up();
    await t.pump(const Duration(milliseconds: 16));
    await t.pump(const Duration(milliseconds: 120));
    final draining = pink();
    expect(draining == null || draining < peak, isTrue, reason: 'draining');
    await t.pumpAndSettle();
    expect(pink(), isNull, reason: 'back at rest, the pink has drained');
  });

  testWidgets('reduced motion still puts a card away', (t) async {
    t.view.physicalSize = const Size(393 * 3, 852 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: _app(),
      ),
    );
    await t.fling(_shown('First red in a while'), const Offset(-200, 0), 1500);
    await t.pumpAndSettle();
    expect(find.text('First red in a while'), findsNothing);
  });

  testWidgets('a tap on a card opens the chart it is about', (t) async {
    t.view.physicalSize = const Size(393 * 3, 300 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    expect(DailyCardKind.firstRed.trendId, 'recovery');
    expect(DailyCardKind.hrvHigh.trendId, 'hrv');
    await t.pumpWidget(_app());
    await t.tap(_shown('First red in a while'));
    await t.pump(const Duration(milliseconds: 400));
    final screen = t.widget<TrendViewScreen>(
        find.byType(TrendViewScreen, skipOffstage: false));
    expect(screen.initial, 'recovery');
  });

  testWidgets('render the deck at phone width', (t) async {
    t.view.physicalSize = const Size(393 * 3, 300 * 3);
    // The icon font, so the badge's check is drawn and not a box.
    await t.runAsync(() async {
      final icons = FontLoader('packages/lucide_icons_flutter/Lucide300')
        ..addFont(
          rootBundle.load(
            'packages/lucide_icons_flutter/assets/'
            'build_font/LucideVariable-w300.ttf',
          ),
        );
      await icons.load();
    });
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    Future<void> shoot(String name) async {
      final png = await t.runAsync(() async {
        final boundary =
            _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 3);
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        return bytes!.buffer.asUint8List();
      });
      File('build/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!);
    }

    await shoot('daily_card_deck');
    // Mid-throw: the top card tilted off to the right, the next one rising.
    final g = await t.startGesture(t.getCenter(_shown('First red in a while')));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(12, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await shoot('daily_card_deck_swipe');
    await g.up();
    await t.pumpAndSettle();
  });
}
