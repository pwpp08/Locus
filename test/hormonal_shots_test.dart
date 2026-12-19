// Hormonal insights and labs: every screen photographed on a 390 × 844 phone
// so it can be laid next to the reference it copies.
//
// A camera, not a golden test: nothing is compared, and it is off by default.
//
//   SHOTS=1 flutter test test/hormonal_shots_test.dart
//
// PNGs land in build/hormonal_shots/<name>.png (480 px wide).
@Tags(['snapshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/hormonal/health_cards.dart';
import 'package:openstrap_edge/data/lab_status.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/hormonal_store.dart';
import 'package:openstrap_edge/hormonal/cycle_model.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/hormonal/cycle_insights.dart';
import 'package:openstrap_edge/ui2/hormonal/cycle_log.dart';
import 'package:openstrap_edge/ui2/hormonal/hormonal_settings.dart';
import 'package:openstrap_edge/ui2/hormonal/hormonal_setup.dart';
import 'package:openstrap_edge/ui2/hormonal/labs.dart';
import 'package:openstrap_edge/ui2/hormonal/pregnancy.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _phone = Size(390, 844);
const _ratio = 480 / 390;
final _on = Platform.environment['SHOTS'] == '1';
final _only = Platform.environment['SHOTS_ONLY'];
final _shot = GlobalKey();

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final family = entry['family'] as String;
    for (final name in [family, if (family == 'Manrope') '.SF Pro Text']) {
      final loader = FontLoader(name);
      for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(f['asset'] as String));
      }
      await loader.load();
    }
  }
}

String _k(DateTime d) => dayKey(d);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppState app;

  setUpAll(() async {
    if (!_on) return;
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_hormonal_shots.db';
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    await _loadFonts();
    // Three cycles of 28 days, the last starting 25 days ago.
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final period = <String>{};
    for (final back in [25, 53, 81]) {
      for (var i = 0; i < 5; i++) {
        period.add(_k(today.subtract(Duration(days: back - i))));
      }
    }
    await CycleStore.setPeriodDays(period);
    await HormonalStore.savePregnancy(HormonalStore.newPregnancy(_k(today)));
    // One blood test, most of it in range.
    const panel = <(String, double, String)>[
      ('hemoglobin', 14.8, 'g/dL'), ('hematocrit', 44, '%'),
      ('ferritin', 24, 'ng/mL'), ('hba1c', 5.2, '%'),
      ('glucose_fasting', 88, 'mg/dL'), ('cholesterol_total', 182, 'mg/dL'),
      ('ldl', 104, 'mg/dL'), ('hdl', 61, 'mg/dL'),
      ('triglycerides', 78, 'mg/dL'), ('tsh', 1.8, 'mIU/L'),
      ('vitamin_d', 26, 'ng/mL'), ('vitamin_b12', 540, 'pg/mL'),
      ('crp_hs', .6, 'mg/L'), ('creatinine', .95, 'mg/dL'),
    ];
    for (final (marker, value, unit) in panel) {
      await LocalDb.putLabResult(
          marker: marker, takenOn: _k(today), value: value, unit: unit);
    }
    HormonalPrefs.save(HormonalPrefs.settings.copyWith(
        on: true, setUp: true, mode: 'menstruating', goal: 'understand'));
  });

  Future<void> shoot(WidgetTester t, String name, Widget screen,
      {Future<void> Function(WidgetTester t)? act}) async {
    if (_only != null && !RegExp(_only!).hasMatch(name)) return;
    t.view.physicalSize =
        (name.endsWith('_tall') ? Size(_phone.width, 1500) : _phone) * _ratio;
    t.view.devicePixelRatio = _ratio;
    addTearDown(t.view.reset);
    app = AppState.forTesting();
    addTearDown(app.dispose);
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: RepaintBoundary(
        key: _shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(
                padding: const EdgeInsets.only(top: 59, bottom: 34)),
            child: child!,
          ),
          home: screen,
        ),
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)));
      await t.pump(const Duration(milliseconds: 400));
    }
    if (act != null) await act(t);
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(() async {
      final b = _shot.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: _ratio);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('build/hormonal_shots/$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  final screens = <String, Widget Function()>{
    'setup_1_privacy': () => const HormonalSetupScreen(start: 1),
    'setup_2_pregnant': () => const HormonalSetupScreen(start: 2),
    'setup_3_goal': () => const HormonalSetupScreen(start: 3),
    'setup_4_story': () => const HormonalSetupScreen(start: 4),
    'setup_5_contraception': () => const HormonalSetupScreen(start: 5),
    'setup_6_connect': () => const HormonalSetupScreen(start: 6),
    'setup_7_period': () => const HormonalSetupScreen(start: 7),
    'setup_8_length': () => const HormonalSetupScreen(start: 8),
    'setup_9_symptoms': () => const HormonalSetupScreen(start: 9),
    'preg_1_due': () => const PregnancySetupScreen(start: 1),
    'preg_4_trim1': () => const PregnancySetupScreen(start: 4),
    'preg_7_trim4': () => const PregnancySetupScreen(start: 7),
    'settings': () => const HormonalSettingsScreen(),
    'cycle_insights': () => const CycleInsightsScreen(),
    'cycle_symptoms': () => const CycleSymptomsScreen(),
    'your_cycles': () => const YourCyclesScreen(),
    'edit_cycle': () {
      final n = DateTime.now();
      return EditCycleScreen(month: DateTime(n.year, n.month));
    },
    'symptom_patterns': () => const SymptomPatternsScreen(),
    'cycle_info': () => const CycleInfoScreen(),
    'phase_guidance': () =>
        const PhaseGuidanceScreen(phase: CyclePhase.luteal),
    'preg_insights': () => const PregnancyInsightsScreen(),
    'previous_pregnancies': () => const PreviousPregnanciesScreen(),
    'labs_agreement': () => const LabAgreementScreen(),
    'labs_details': () => const LabDetailsScreen(),
    'labs_choose': () => LabChooseScreen(
        test: HormonalStore.newLabTest(name: 'Annual panel', takenOn: '2026-11-02')),
    'labs_edit': () => LabEditBiomarkersScreen(
        test: HormonalStore.newLabTest(name: 'Annual panel', takenOn: '2026-11-02')
            .copyWith(status: 'review', pending: {'ferritin': 42, 'vitamin_d': 31})),
    'labs_hormonal': () => LabHormonalScreen(
        test: HormonalStore.newLabTest(name: 'Annual panel', takenOn: '2026-11-02')),
    'labs_summary': () => const LabsSummaryScreen(),
    'health_labs': () => Scaffold(
          backgroundColor: const Color(0xFF16191D),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 70, 16, 16), children: [
            HormonalCard(
              title: 'LABS',
              semantic: 'Labs',
              child: const LabsCardBody(
                  counts: {LabStatus.optimal: 20, LabStatus.sufficient: 3, LabStatus.outOfRange: 2},
                  tested: 25,
                  total: 25,
                  updated: 'Sep 15, 2025'),
            ),
            const SizedBox(height: 16),
            const LabsEmptyCard(),
          ]),
        ),
    'labs_tall': () => const LabsSummaryScreen(),
    'labs_history': () => const LabHistoryScreen(),
    'biomarker': () => const BiomarkerDetailsScreen(markerKey: 'ferritin'),
  };

  for (final e in screens.entries) {
    testWidgets('shot ${e.key}', (t) => shoot(t, e.key, e.value()),
        skip: !_on);
  }
  // The FILTER & SORT sheet over the summary (filteringlabdata-03).
  testWidgets(
      'shot labs_filter',
      (t) => shoot(t, 'labs_filter', const LabsSummaryScreen(),
              act: (t) async {
            await t.ensureVisible(find.textContaining('FILTER').first);
            await t.tap(find.textContaining('FILTER').first);
            await t.pump(const Duration(milliseconds: 700));
          }),
      skip: !_on);
}
