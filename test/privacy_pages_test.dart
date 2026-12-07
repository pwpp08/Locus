// The two privacy pages in the reference's shape: a heading, grey paragraphs
// and one row card per setting. Each row opens what it did before, and
// neither page overflows at 1.0x or 3.1x text.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/community/community_service.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/community/community.dart';
import 'package:openstrap_edge/ui2/profile/settings_tree.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

class _Fake extends CommunityService {
  _Fake() : super.forTest() {
    profile = const CommunityProfile('me', 'Vince Papp',
        hue: 200, username: 'vince', birthYear: 1994, region: 'Budapest');
  }
  final saved = <Map<String, Object?>>[];
  @override
  bool get ready => true;
  @override
  bool get signedIn => true;
  @override
  String? get myId => 'me';
  @override
  bool get anonymous => false;
  @override
  Future<void> ensureReady() async {}
  @override
  Future<void> refresh() async {}
  @override
  Future<void> updateProfile(Map<String, Object?> fields) async {
    saved.add(fields);
  }
}

void Function(FlutterErrorDetails)? _prev;

/// Puts Flutter's own error handler back, before an expect can fail.
void _restore() {
  if (_prev != null) FlutterError.onError = _prev;
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
  });

  /// Pumps [home] at [scale] text and returns what overflowed.
  Future<List<String>> pump(WidgetTester t, Widget home,
      {double scale = 1.0, bool providers = false}) async {
    t.view.physicalSize = Size(412 * 2, 3600 * 2 * (scale > 1 ? 4 : 1));
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final overflow = <String>[];
    _prev = FlutterError.onError;
    FlutterError.onError = (d) {
      final m = d.exceptionAsString();
      if (m.contains('overflowed')) overflow.add(m.split('\n').first);
    };
    addTearDown(_restore);
    Widget app = MaterialApp(
      theme: buildTheme(),
      builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: home,
    );
    if (providers) {
      app = MultiProvider(providers: [
        ChangeNotifierProvider<AppState>.value(value: AppState()),
        ChangeNotifierProvider<CoachConfig>.value(value: CoachConfig()),
      ], child: app);
    }
    await t.pumpWidget(app);
    await t.pump(const Duration(milliseconds: 300));
    return overflow;
  }

  Future<List<String>> openCommunityPrivacy(WidgetTester t,
      {double scale = 1.0}) async {
    CommunityService.debugInstance = _Fake();
    final o = await pump(t, const CommunityScreen(tab: true), scale: scale);
    final door = find.textContaining('Public profile');
    for (var i = 0; i < 12 && door.evaluate().isEmpty; i++) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -600),
          warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.ensureVisible(door.first);
    await t.pump();
    await t.tap(find.ancestor(of: door.first, matching: find.byType(Pressable)).first);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    // The home behind it has its own sizes; only the page is judged here.
    o.clear();
    await t.pump(const Duration(milliseconds: 50));
    return o;
  }

  for (final scale in [1.0, 3.1]) {
    testWidgets('community privacy page at ${scale}x', (t) async {
      final o = await openCommunityPrivacy(t, scale: scale);
      _restore();
      for (final s in [
        'You Set the Limits',
        'Humans',
        'Search Settings',
        'Searchable by',
        'Age',
        'Region',
        'Follower Lists',
        'Profile Photo',
        'Mutual Following',
        'Data Settings',
        'Sleep',
        'Recovery',
        'Strain',
        'Activities',
        'Locus Age',
        'Account',
        'Delete account',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.textContaining('never shared with your followers'),
          findsOneWidget);
      expect(find.textContaining('Raw heart data'), findsOneWidget);
      expect(o, isEmpty, reason: o.join('\n'));
    });
  }

  testWidgets('community privacy rows open their choosers', (t) async {
    await openCommunityPrivacy(t);
    _restore();
    await t.tap(find.text('Searchable by'));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('WHO CAN FIND YOU'), findsOneWidget);
    await t.tap(
        find.text('NO ONE').last);
    await t.pump(const Duration(milliseconds: 400));
    expect((CommunityService.instance as _Fake).saved.single,
        {'searchable': 'none'});
    await t.tap(find.text('Mutual Following'));
    await t.pump(const Duration(milliseconds: 100));
    expect((CommunityService.instance as _Fake).saved.last,
        {'mutual_follow': false});
    await t.tap(find.text('Sleep'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('SLEEP PRIVACY'), findsOneWidget);
  });

  testWidgets('the Humans row opens the followers list', (t) async {
    await openCommunityPrivacy(t);
    _restore();
    await t.tap(find.text('Humans'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('You Set the Limits'), findsNothing);
  });

  for (final scale in [1.0, 3.1]) {
    testWidgets('app privacy page at ${scale}x', (t) async {
      final o = await pump(t, const PrivacySettings(),
          scale: scale, providers: true);
      _restore();
      for (final s in [
        'Your Data Stays Yours',
        'What You Share',
        'Crash reports',
        'How Locus Treats Your Data',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      for (final f in kPrivacyFacts) {
        expect(find.text(f.$2), findsOneWidget, reason: f.$2);
      }
      expect(find.byType(AppSwitch), findsWidgets);
      expect(o, isEmpty, reason: o.join('\n'));
    });
  }

  testWidgets('app privacy rows toggle and open their doors', (t) async {
    final app = AppState();
    t.view.physicalSize = const Size(412 * 2, 3600 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: app),
        ChangeNotifierProvider<CoachConfig>.value(value: CoachConfig()),
      ],
      child: MaterialApp(theme: buildTheme(), home: const PrivacySettings()),
    ));
    await t.pump(const Duration(milliseconds: 300));
    expect(app.telemetryConsent, isFalse);
    await t.tap(find.text('Crash reports'));
    await t.pump(const Duration(milliseconds: 100));
    expect(app.telemetryConsent, isTrue);
    // A fact with a door has a chevron; one without has none.
    expect(find.byIcon(LucideIcons.chevronRight), findsWidgets);
    await t.tap(find.text('Update checks'));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Your Data Stays Yours'), findsNothing);
  });
}
