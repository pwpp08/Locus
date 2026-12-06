import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart' show LocalDb;
import 'package:openstrap_edge/data/journal_fields.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/lucide.dart';
import 'package:openstrap_edge/ui2/screens/home/home_journal.dart';
import 'package:openstrap_edge/ui2/theme.dart';

/// A journal store keyed by day, written the way the journal screen writes it.
class _Repo extends LocalRepository {
  final metrics = <String, Map<String, JournalMetricValue>>{};
  final rows = <String, Map<String, dynamic>>{};

  @override
  Future<List<JournalFieldSpec>> getJournalFields() async => const [];
  @override
  Future<Map<String, JournalMetricValue>> getJournalMetrics(String d) async =>
      {...?metrics[d]};
  @override
  Future<void> postJournalMetrics(
          String d, Map<String, JournalMetricValue> v) async =>
      metrics[d] = {...v};
  @override
  Future<List<Map<String, dynamic>>> getJournal({String range = '30d'}) async =>
      [...rows.values];
  @override
  Future<void> postJournal(String d, List<String> t, String n) async =>
      rows[d] = {'date': d, 'tags': [...t], 'note': n};
}

void main() {
  testWidgets('a day saved in the journal shows its tick on Home',
      (t) async {
    SharedPreferences.setMockInitialValues({'journal.asked': true});
    await Prefs.ensureLoaded();
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    final app = AppState.forTesting();
    final repo = _Repo();
    app.repo = repo;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      builder: (c, child) =>
          ChangeNotifierProvider<AppState>.value(value: app, child: child),
      home: const Scaffold(body: HomeJournal()),
    ));
    await t.pump();
    await t.pump();
    expect(find.byIcon(LucideIcons.checkBold), findsNothing);

    // Open today from the card, answer a question, press DONE.
    await t.tap(find.text(
        DateTime.now().weekday == 7
            ? 'SUN'
            : ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'][DateTime.now().weekday - 1]));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Yes').first);
    await t.pumpAndSettle();
    await t.tap(find.text('DONE').first);
    await t.pumpAndSettle();

    expect(repo.metrics[todayLabel()], isNotEmpty);
    expect(find.byIcon(LucideIcons.checkBold), findsOneWidget);
  });

  testWidgets('a journal written elsewhere, or a repo that arrives late, ticks',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    final app = AppState.forTesting();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      builder: (c, child) =>
          ChangeNotifierProvider<AppState>.value(value: app, child: child),
      home: const Scaffold(body: HomeJournal()),
    ));
    await t.pump();
    expect(find.byIcon(LucideIcons.checkBold), findsNothing);

    // The repository shows up after the first frame, with today answered.
    final repo = _Repo()
      ..metrics[todayLabel()] = {'bhv_late_meal': const JournalMetricValue(0)};
    app.repo = repo;
    app.notifyListeners();
    await t.pump();
    await t.pump();
    expect(find.byIcon(LucideIcons.checkBold), findsOneWidget);

    // A save from another screen (strap tap, coach, tab) moves the counter.
    final yesterday = dayLabelOf(DateTime.now().subtract(const Duration(days: 1)));
    final week = homeJournalWeek(DateTime.now());
    repo.rows[yesterday] = {'date': yesterday, 'tags': ['gym'], 'note': ''};
    LocalDb.journalRevision.value++;
    for (var i = 0; i < 5; i++) {
      await t.pump();
    }
    expect(find.byIcon(LucideIcons.checkBold),
        findsNWidgets(week.contains(yesterday) ? 2 : 1));
  });

  test('the row is the seven days ending today', () {
    // 2026-12-06 is a Sunday: the week behind it, not an empty new one.
    final w = homeJournalWeek(DateTime(2026, 12, 6));
    expect(w.first, '2026-11-30');
    expect(w.last, '2026-12-06');
    expect(w.length, 7);
  });

  for (final scale in [1.0, 3.1]) {
    testWidgets('card draws and taps at ${scale}x', (t) async {
      String? tapped;
      var opened = 0, insights = 0;
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: HomeJournalCard(
              week: homeJournalWeek(DateTime(2026, 12, 5)),
              today: '2026-12-05',
              logged: const {'2026-12-02', '2026-12-05'},
              onOpen: () => opened++,
              onDay: (d) => tapped = d,
              onInsights: () => insights++,
            ),
          ),
        ),
      ));
      expect(tester(t), isNull);
      expect(find.text('MY JOURNAL'), findsOneWidget);
      expect(find.text('SUN'), findsOneWidget);
      await t.tap(find.text('MY JOURNAL'));
      await t.tap(find.text('WED'));
      await t.tap(find.text('BEHAVIOR INSIGHTS'));
      expect([opened, tapped, insights], [1, '2026-12-02', 1]);
    });
  }
  // Keeps the theme import honest for a token check.
  test('tokens', () => expect(HJ.circle, 23.0));
}

Object? tester(WidgetTester t) => t.takeException();
