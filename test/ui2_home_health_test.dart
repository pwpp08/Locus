// Widget tests for Home, Health and the shared drill-down: units, dated
// percentiles, and that an absent value is never a bare em-dash.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

// ── fixtures ──

final _shot = GlobalKey();

/// Full-viewport, because these are pages: a shrink-wrapped page hides the
/// overflow these tests exist to catch.
Widget _frame(Widget child, Brightness b, double scale) => MediaQuery(
  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: Builder(
      builder: (c) => RepaintBoundary(
        key: _shot,
        child: child is Scaffold
            ? child
            : Scaffold(
                backgroundColor: P.of(c).bg,
                body: SafeArea(child: child),
              ),
      ),
    ),
  ),
);

Future<void> _loadType() async {
  final files = Directory(
    'assets/fonts/Manrope',
  ).listSync().whereType<File>().where((f) => f.path.endsWith('.ttf'));
  await loadAppFonts();
  for (final family in const ['Manrope', '.SF Pro Text', 'Menlo']) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        f.readAsBytes().then(
          (b) => ByteData.sublistView(Uint8List.fromList(b)),
        ),
      );
    }
    await loader.load();
  }
}


void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadType();
  });



  // ── MIND-01 / MIND-04 / MT-06 / MT-07 ────────────────────────────────────
  testWidgets(
    'journal findings say nothing when nothing survived, and phrase a dose and '
    'a tick box as the different things they are',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 1800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      // MIND-01's required empty state. 36 simultaneous tests corrected as one
      // family means most people see this, and it has to be shippable copy.
      await tester.pumpWidget(
        _frame(
          const JournalFindings(rows: [], weekday: {}),
          Brightness.light,
          1,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing separated itself yet'), findsOneWidget);

      await tester.pumpWidget(
        _frame(
          const JournalFindings(
            key: ValueKey('rows'),
            rows: [
              // MIND-04: a habit is a group difference, with both day counts.
              {
                'field': 'walk_after_lunch',
                'field_label': 'Walk after lunch',
                'binary': true,
                'outcome_label': 'HRV',
                'unit': 'ms',
                'delta': 4.2,
                'cohens_d': .61,
                'n_with': 9,
                'n_without': 21,
                'n': 30,
              },
              // MT-07: the outcome's own units on the days she logged it, not
              // a rank correlation read out loud.
              {
                'field': 'alcohol_units',
                'field_label': 'Alcohol',
                'field_unit': 'units',
                'binary': false,
                'outcome_label': 'Resting HR',
                'unit': 'bpm',
                'rho': .52,
                'rho_low': .18,
                'rho_high': .74,
                'slope_per_unit': 2.0,
                'n': 11,
              },
              // MT-06: minutes past midnight is unreadable per minute, and a
              // cutoff time is a threshold read off a dozen self-reports.
              {
                'field': 'caffeine_last_min',
                'field_label': 'Last caffeine, clock time',
                'field_unit': 'min past midnight',
                'binary': false,
                'outcome_label': 'Sleep efficiency',
                'unit': '%',
                'rho': -.44,
                'rho_low': -.7,
                'rho_high': -.1,
                'slope_per_unit': -0.05,
                'n': 14,
              },
            ],
            weekday: {},
          ),
          Brightness.light,
          1,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('On the 9 days you logged Walk after lunch'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Against the 21 days you did not'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'On the 11 days you logged Alcohol, Resting HR ran 2.0 bpm '
          'higher per unit',
        ),
        findsOneWidget,
      );
      // Per hour, never a cutoff time.
      expect(
        find.textContaining('Sleep efficiency ran 3.0 % lower per hour later'),
        findsOneWidget,
      );
      expect(
        find.textContaining('only your last caffeine of the day'),
        findsOneWidget,
      );
      // Nothing here may read as a cause or a recommendation.
      expect(find.textContaining('never a cause'), findsOneWidget);
    },
  );
}
