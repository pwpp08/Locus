// Tablets, foldables and phones on their side (lib/ui2/wide.dart): a page is a
// centred column, Home stands in two, nothing crosses a hinge, and folding the
// device in the middle of something keeps it.
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/theme/theme_switcher.dart';
import 'package:openstrap_edge/ui2/screens/coach_panel.dart';
import 'package:openstrap_edge/ui2/screens/day_heart.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';
import 'support/root_fixtures.dart';

const _phone = Size(390, 844);
const _fold = Size(690, 829);
const _pixelFold = Size(852, 883);
const _tablet = Size(1280, 800);

void _window(WidgetTester t, Size s) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

DisplayFeature _hinge(double from, double to, double h,
        {DisplayFeatureState state = DisplayFeatureState.postureHalfOpened}) =>
    DisplayFeature(
        bounds: Rect.fromLTRB(from, 0, to, h),
        type: DisplayFeatureType.fold,
        state: state);

/// Pushes [page] the way the app does, over an empty root.
Future<void> _push(WidgetTester t, Widget page, {bool wide = false}) async {
  final nav = GlobalKey<NavigatorState>();
  await t.pumpWidget(MaterialApp(
      navigatorKey: nav, theme: buildTheme(), home: const SizedBox()));
  nav.currentState!.push(themedRoute<void>((_) => page, wide: wide));
  await t.pumpAndSettle();
}

class _Probe extends StatelessWidget {
  const _Probe();
  @override
  Widget build(BuildContext c) => Scaffold(
        body: PageGround(
          key: const ValueKey('ground'),
          decoration: const BoxDecoration(color: Color(0xFF112233)),
          child: Center(
              child: Text('${MediaQuery.sizeOf(c).width}',
                  key: const ValueKey('page'))),
        ),
      );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    await loadAppFonts();
  });

  group('columnMargins', () {
    test('a phone has none', () {
      final m = columnMargins(const MediaQueryData(size: _phone));
      expect((m.left, m.right), (0.0, 0.0));
    });

    test('a tablet centres the column', () {
      final m = columnMargins(const MediaQueryData(size: _tablet));
      expect((m.left, m.right), (340.0, 340.0));
    });

    test('half open like a book, the column takes one side', () {
      final m = columnMargins(MediaQueryData(
          size: _pixelFold, displayFeatures: [_hinge(426, 426, 883)]));
      expect((m.left, m.right), (0.0, 426.0));
    });

    test('the larger side when a gap is off centre', () {
      final m = columnMargins(MediaQueryData(
          size: const Size(1000, 800),
          displayFeatures: [_hinge(300, 330, 800)]));
      expect((m.left, m.right), (365.0, 35.0));
    });

    test('a fold lying flat, or across the window, divides nothing', () {
      for (final f in [
        _hinge(426, 426, 883, state: DisplayFeatureState.postureFlat),
        const DisplayFeature(
            bounds: Rect.fromLTRB(0, 440, 852, 440),
            type: DisplayFeatureType.fold,
            state: DisplayFeatureState.postureHalfOpened),
      ]) {
        final m = columnMargins(
            MediaQueryData(size: _pixelFold, displayFeatures: [f]));
        expect((m.left, m.right), (126.0, 126.0));
      }
    });
  });

  testWidgets('a pushed page is a column that reads its own width; its ground '
      'fills the window', (t) async {
    _window(t, _tablet);
    await _push(t, const _Probe());
    expect(find.text('600.0'), findsOneWidget);
    expect(t.getCenter(find.byKey(const ValueKey('page'))).dx, 640);
    final ground = find.descendant(
        of: find.byKey(const ValueKey('ground')),
        matching: find.byType(DecoratedBox));
    expect(t.getRect(ground.first), Offset.zero & _tablet);
  });

  testWidgets('on a phone a page is untouched', (t) async {
    _window(t, _phone);
    await _push(t, const _Probe());
    expect(find.text('390.0'), findsOneWidget);
  });

  testWidgets('unfolding mid-page keeps what is typed', (t) async {
    _window(t, _phone);
    await _push(t, const Scaffold(body: Center(child: TextField())));
    await t.enterText(find.byType(TextField), 'half a note');
    final field = t.state(find.byType(EditableText));
    for (final s in [_pixelFold, _tablet, _phone]) {
      t.view.physicalSize = s;
      await t.pump();
      expect(find.text('half a note'), findsOneWidget);
      expect(t.state(find.byType(EditableText)), same(field));
    }
  });

  Widget shell({bool ai = false}) => MaterialApp(
        theme: buildTheme(),
        home: AppShell(
          onAi: ai ? (_) {} : null,
          builder: (_, d) => d == ShellDomain.today
              ? rootCases['today']!()
              : const SizedBox(),
        ),
      );

  for (final (name, size, two) in [
    ('a phone', _phone, false),
    ('a small foldable', _fold, false),
    ('a large foldable', _pixelFold, true),
    ('a tablet', _tablet, true),
  ]) {
    testWidgets('Home on $name: ${two ? 'two columns' : 'one'}', (t) async {
      _window(t, Size(size.width, 4000));
      await t.pumpWidget(shell());
      await t.pump(const Duration(seconds: 1));
      final day = t.getTopLeft(find.text('My Day'));
      final board = t.getTopLeft(find.text('My Dashboard'));
      if (two) {
        expect(board.dx, greaterThan(size.width / 2));
        expect(board.dy, lessThan(day.dy));
      } else {
        expect((board.dx - day.dx).abs(), lessThan(S.x4));
        expect(board.dy, greaterThan(day.dy));
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a book-folded Home puts a column on each side of the hinge',
      (t) async {
    _window(t, _pixelFold);
    t.view.displayFeatures = [_hinge(410, 442, 883)];
    await t.pumpWidget(shell());
    await t.pump(const Duration(seconds: 1));
    expect(t.getTopLeft(find.text('My Dashboard')).dx,
        greaterThanOrEqualTo(442));
    expect(t.getRect(find.text('My Day')).right, lessThanOrEqualTo(410));
    // The bar keeps to one side too.
    expect(t.getRect(find.text('More')).right, lessThanOrEqualTo(410));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the tab bar stays a phone\'s width; the coach button stands '
      'beside it', (t) async {
    _window(t, _tablet);
    await t.pumpWidget(shell(ai: true));
    await t.pump(const Duration(seconds: 1));
    final home = t.getCenter(find.text('Home').last);
    final more = t.getCenter(find.text('More').last);
    expect(more.dx - home.dx, lessThan(S.navBarMax));
    final orb = t.getRect(find.byKey(kCoachOrbKey));
    expect(orb.right, _tablet.width - S.x4);
    expect(orb.bottom, greaterThan(more.dy));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('sheets and the coach panel are a column on a tablet',
      (t) async {
    _window(t, _tablet);
    late BuildContext at;
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Builder(builder: (c) {
          at = c;
          return const SizedBox.expand();
        }))));
    AppSheet.open<void>(at, builder: (_) => const Text('sheet'));
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(SheetGround)).width, kPageWidth);
    Navigator.of(at).pop();
    await t.pumpAndSettle();
    openCoachPanel<void>(at,
        builder: (c) => SizedBox.expand(
            key: const ValueKey('coach'),
            child: Text('${MediaQuery.sizeOf(c).width}')));
    await t.pumpAndSettle();
    final panel = t.getRect(find.byKey(const ValueKey('coach')));
    expect((panel.left, panel.width), (340.0, kPageWidth));
    expect(find.text('600.0'), findsOneWidget);
  });

  testWidgets('the day chart turns a phone on its side, never a tablet',
      (t) async {
    final asked = <List<Object?>>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (m) async {
      if (m.method == 'SystemChrome.setPreferredOrientations') {
        asked.add(m.arguments as List<Object?>);
      }
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    DayHeartScreen chart() => DayHeartScreen(
        day: '2026-08-16',
        night: const {},
        sessions: const [],
        naps: const [],
        now: DateTime(2026, 8, 16, 20),
        hr: (_, _) async => const [],
        movement: (_, _) async => const []);
    _window(t, _phone);
    await _push(t, chart(), wide: true);
    expect(asked.single, hasLength(2));
    await t.pumpWidget(const SizedBox());
    asked.clear();
    t.view.physicalSize = const Size(800, 1280);
    await _push(t, chart(), wide: true);
    expect(asked, isEmpty);
    expect(t.getSize(find.byType(DayHeartScreen)).width, 800);
    await t.pumpWidget(const SizedBox());
  });
}
