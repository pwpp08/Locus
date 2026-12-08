// The alarm answer reaches the journal on a real phone: the ring is read from
// the log, the question needs no choosing, and a night not derived yet (no
// getDaySleepV2) does not stop it.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/journal_fields.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/notify/alarm_headsup.dart'
    show kAlarmSoundAnswered;
import 'package:openstrap_edge/state/alarm_wake_answer.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/journal_compose.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

class _Repo extends LocalRepository {
  Map<String, JournalMetricValue> metrics = {};
  @override
  Future<List<JournalFieldSpec>> getJournalFields() async => const [];
  @override
  Future<Map<String, JournalMetricValue>> getJournalMetrics(String d) async =>
      {...metrics};
  @override
  Future<void> postJournalMetrics(
          String d, Map<String, JournalMetricValue> v) async =>
      metrics = {...v};
  @override
  Future<List<Map<String, dynamic>>> getJournal({String range = '30d'}) async =>
      const [];
  @override
  Future<void> postJournal(String d, List<String> t, String n) async {}
}

void main() {
  testWidgets('a ring in the log pre-fills Alarm = yes though it is not chosen',
      (t) async {
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final day = todayLabel();
    final ring = localDayStartSec(day)! + 7 * 3600;
    SharedPreferences.setMockInitialValues({
      'journal.asked': true,
      kAlarmFiredLog: jsonEncode([ring]),
    });
    await Prefs.ensureLoaded();

    final app = AppState.forTesting();
    final repo = _Repo();
    app.repo = repo;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: ChangeNotifierProvider<AppState>.value(
        value: app,
        child: Scaffold(body: JournalCompose(date: day)),
      ),
    ));
    await t.pumpAndSettle();

    expect(find.text('Woke up to an alarm?'), findsOneWidget);
    expect(find.textContaining('Your alarm rang at'), findsOneWidget);
  });

  testWidgets('an answered phone-sound ring pre-fills Alarm = yes', (t) async {
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final day = todayLabel();
    final ringMs = (localDayStartSec(day)! + 7 * 3600) * 1000;
    SharedPreferences.setMockInitialValues({
      'journal.asked': true,
      kAlarmSoundAnswered: ringMs,
    });
    await Prefs.ensureLoaded();
    final app = AppState.forTesting();
    app.repo = _Repo();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: ChangeNotifierProvider<AppState>.value(
        value: app,
        child: Scaffold(body: JournalCompose(date: day)),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Woke up to an alarm?'), findsOneWidget);
    expect(find.textContaining('Your alarm rang at'), findsOneWidget);
  });

  testWidgets('with no ring the question is not added', (t) async {
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'journal.asked': true});
    await Prefs.ensureLoaded();
    final app = AppState.forTesting();
    app.repo = _Repo();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: ChangeNotifierProvider<AppState>.value(
        value: app,
        child: Scaffold(body: JournalCompose(date: todayLabel())),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Woke up to an alarm?'), findsNothing);
  });
}
