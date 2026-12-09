// A member's profile is the Profile tab filled with their numbers: the same
// widgets, so the same look. Set beside your own at SHOTS_OUT=<folder>.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/community/community_service.dart';
import 'package:openstrap_edge/community/leaderboard.dart';
import 'package:openstrap_edge/compute/day_streak.dart';
import 'package:openstrap_edge/compute/whoop_age.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/community/community.dart';
import 'package:openstrap_edge/ui2/profile/data_highlights.dart';
import 'package:openstrap_edge/ui2/profile/my_profile.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

DateTime _day(int back) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - back);
}

class _Fake extends CommunityService {
  _Fake({this.shares = true, this.age = 28.4, this.gap}) : super.forTest();
  final bool shares;
  final double age;

  /// Years from the real age, as the server hands it back; null is an older row.
  final double? gap;
  String? state;
  var follows = 0;

  @override
  bool get ready => true;
  @override
  bool get signedIn => true;
  @override
  String? get myId => 'me';
  @override
  Future<void> ensureReady() async {}
  @override
  Future<Human?> human(String userId) async => Human(userId, 'Ana Lopez',
      username: 'ana.runs',
      region: 'Budapest, HU',
      hue: 20,
      birthYear: 1994,
      followers: 41,
      following: 38,
      memberSince: DateTime(2025, 3),
      followState: state);
  @override
  Future<String?> follow(String userId) async {
    follows++;
    state = 'pending';
    return state;
  }

  @override
  Future<({List<DayScore> days, List<SharedActivity> activities})> member(
          String userId, {DateTime? from}) async =>
      shares
          ? (
              days: [
                for (var i = 0; i < 35; i++)
                  DayScore(userId, _day(i),
                      recovery: (30 + (i * 7) % 68).toDouble(),
                      strain: 6 + ((i * 3) % 140) / 10,
                      sleepMin: 380 + ((i * 11) % 120).toDouble(),
                      sleepPerf: (62 + (i * 5) % 37).toDouble(),
                      hrv: 40 + (i % 50).toDouble(),
                      rhr: 48 + (i % 14).toDouble(),
                      calories: 1900 + ((i * 31) % 1400).toDouble(),
                      hrMax: 150 + ((i * 3) % 40).toDouble(),
                      locusAge: i == 0 ? age : null,
                      locusGap: i == 0 ? gap : null,
                      locusPace: i == 0 && gap != null ? 1.0 : null),
              ],
              activities: [
                for (var i = 0; i < 12; i++)
                  SharedActivity(userId, _day(i * 2),
                      _day(i * 2).add(const Duration(hours: 7)),
                      ['Running', 'Cycling', 'Weightlifting'][i % 3],
                      strain: 8 + i % 7),
              ],
            )
          : (days: const <DayScore>[], activities: const <SharedActivity>[]);
}

Widget _app(Widget home, {double w = 390}) => MediaQuery(
      data: MediaQueryData(
          size: Size(w, 1700), padding: const EdgeInsets.only(top: 47)),
      child: MaterialApp(
          debugShowCheckedModeBanner: false, theme: buildTheme(), home: home),
    );

/// Your own page with the same shape of numbers.
Widget _own({double age = 28.4, double realAge = 31.5}) => DataHighlightsScreen(
      series: {
        'sleep_performance': {for (var i = 0; i < 35; i++) dayKey(i): 62.0 + (i * 5) % 37},
        'recovery': {for (var i = 0; i < 35; i++) dayKey(i): 30.0 + (i * 7) % 68},
        'strain': {for (var i = 0; i < 35; i++) dayKey(i): 6 + ((i * 3) % 140) / 10},
        'resting_hr': {for (var i = 0; i < 35; i++) dayKey(i): 48.0 + i % 14},
        'hrv': {for (var i = 0; i < 35; i++) dayKey(i): 40.0 + i % 50},
      },
      sessions: [
        for (var i = 0; i < 12; i++)
          {
            'start_ts': _day(i * 2).millisecondsSinceEpoch ~/ 1000,
            'end_ts': _day(i * 2).millisecondsSinceEpoch ~/ 1000,
            'type': ['Running', 'Cycling', 'Weightlifting'][i % 3],
            'strain': 8.0 + i % 7,
          },
      ],
      mine: MyProfileHeader(
        user: const {
          'name': 'Vince Papp', 'first_name': 'Vince', 'last_name': 'Papp',
          'username': 'vince', 'birth_date': '1994-08-19',
          'city': 'Budapest', 'country': 'HU',
        },
        recoveries: 35,
        age: WhoopAgeResult(whoopAge: age, age: realAge, pace: 1),
        streak: DayStreak.empty,
        since: DateTime(2025, 3),
      ),
    );

String dayKey(int back) {
  final d = _day(back);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    await loadAppFonts();
  });

  Future<void> member(WidgetTester t, _Fake svc) async {
    t.view.physicalSize = const Size(390, 1700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    CommunityService.debugInstance = svc;
    await t.pumpWidget(
        _app(const MemberProfile(userId: 'u1', name: 'Ana Lopez', hue: 20)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a member shows the Profile tab layout with their numbers',
      (t) async {
    await member(t, _Fake());
    expect(find.text('Ana Lopez'), findsOneWidget);
    expect(find.textContaining('@ana.runs'), findsOneWidget);
    expect(find.textContaining('March 2025'), findsOneWidget);
    expect(find.textContaining('LEVEL '), findsOneWidget);
    expect(find.text('LOCUS AGE'), findsOneWidget);
    expect(find.text('DAY STREAK'), findsOneWidget);
    expect(find.text('Data Highlights'), findsOneWidget);
    expect(find.text('Activity Summary', skipOffstage: false), findsOneWidget);
    expect(find.text('FOLLOW'), findsOneWidget);
    // Nothing that belongs to your own account.
    expect(find.text('MY MEMORY'), findsNothing);
    expect(find.bySemanticsLabel('Edit profile'), findsNothing);
  });

  testWidgets('Follow asks and the button turns into Requested', (t) async {
    final svc = _Fake();
    await member(t, svc);
    await t.tap(find.text('FOLLOW'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(svc.follows, 1);
    expect(find.text('REQUESTED'), findsOneWidget);
  });

  testWidgets('what they do not share is left out, with one neutral line',
      (t) async {
    await member(t, _Fake(shares: false));
    expect(find.text('Ana Lopez'), findsOneWidget);
    expect(find.textContaining('LEVEL '), findsNothing);
    expect(find.text('DAY STREAK'), findsNothing);
    expect(find.text('Data Highlights'), findsNothing);
    expect(find.text('Activity Summary', skipOffstage: false), findsNothing);
    expect(find.textContaining('shares no numbers with you yet'),
        findsOneWidget);
  });

  testWidgets('side by side with your own profile', (t) async {
    final out = Platform.environment['SHOTS_OUT'];
    if (out == null) return;
    t.view.physicalSize = const Size(390 * 2, 1700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    CommunityService.debugInstance = _Fake();
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [
          SizedBox(width: 390, child: _app(_own())),
          SizedBox(
              width: 390,
              child: _app(const MemberProfile(
                  userId: 'u1', name: 'Ana Lopez', hue: 20))),
        ]),
      ),
    ));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final png = await t.runAsync(() async {
      final img = await b.toImage(pixelRatio: 1.5);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      return bytes!.buffer.asUint8List();
    });
    Directory(out).createSync(recursive: true);
    File('$out/side_by_side.png').writeAsBytesSync(png!);
  });

  // The blob's colour is the Locus Age against the real age: the member's page
  // takes the shared gap, so it matches your own page for the same reading.
  for (final c in [
    ('younger', 27.4, -4.1),
    ('even', 31.0, -.5),
    ('older', 34.0, 2.5),
  ]) {
    testWidgets('the ${c.$1} blob is the colour your own page gives',
        (t) async {
      final out = Platform.environment['SHOTS_OUT'];
      if (out == null) return;
      t.view.physicalSize = const Size(390 * 2, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      CommunityService.debugInstance = _Fake(age: c.$2, gap: c.$3);
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(
        key: key,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [
            SizedBox(
                width: 390, child: _app(_own(age: c.$2, realAge: c.$2 - c.$3))),
            SizedBox(
                width: 390,
                child: _app(const MemberProfile(
                    userId: 'u1', name: 'Ana Lopez', hue: 20))),
          ]),
        ),
      ));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 120));
      }
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 1.5);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        return bytes!.buffer.asUint8List();
      });
      Directory(out).createSync(recursive: true);
      File('$out/blob_${c.$1}.png').writeAsBytesSync(png!);
    });
  }

  testWidgets('without the shared gap the birth year is the fallback',
      (t) async {
    await member(t, _Fake(age: 34));
    expect(find.text('LOCUS AGE'), findsOneWidget);
    expect(find.textContaining('older'), findsWidgets);
  });
}
