// The Heart Screener screens: hub, details, capture, all reports and the
// Health card, over a fake source. Renders are written only when SHOTS_OUT
// names a folder (local review).

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ecg/ecg_controller.dart';
import 'package:openstrap_edge/ecg/ecg_guard_store.dart';
import 'package:openstrap_edge/ecg/ecg_models.dart';
import 'package:openstrap_edge/ecg/ecg_transport.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/profile/devices.dart';
import 'package:openstrap_edge/ui2/screens/ecg/ecg_capture.dart';
import 'package:openstrap_edge/ui2/screens/ecg/ecg_details.dart';
import 'package:openstrap_edge/ui2/screens/ecg/ecg_hub.dart';
import 'package:openstrap_edge/ui2/screens/ecg/ecg_kit.dart';
import 'package:openstrap_edge/ui2/screens/ecg/ecg_reports.dart';
import 'package:openstrap_edge/ui2/screens/ecg/heart_screener_card.dart';
import 'package:openstrap_edge/ui2/screens/health_tab.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/fonts.dart';

final _now = DateTime(2026, 12, 8, 18, 40);

/// 30 s at 100 Hz: a beat every [period] samples, with a little noise.
Int16List _wave({int period = 80, int seconds = 30, bool irregular = false}) {
  final rnd = math.Random(4);
  final out = Int16List(seconds * 100);
  var next = 20;
  while (next < out.length) {
    for (var k = -6; k <= 6; k++) {
      final i = next + k;
      if (i < 0 || i >= out.length) continue;
      final peak = k == 0 ? 900 : k.abs() == 1 ? -300 : 0;
      out[i] += peak;
    }
    for (var k = 14; k < 30; k++) {
      final i = next + k;
      if (i < out.length) out[i] += (160 * math.sin((k - 14) / 16 * math.pi)).round();
    }
    next += irregular ? period - 25 + rnd.nextInt(60) : period;
  }
  for (var i = 0; i < out.length; i++) {
    out[i] += rnd.nextInt(41) - 20;
  }
  return out;
}

EcgReading _reading(
  String id,
  EcgCategory c, {
  Duration ago = const Duration(minutes: 3),
  int hr = 72,
}) {
  final t = _now.subtract(ago).millisecondsSinceEpoch ~/ 1000;
  return EcgReading(
    id: id,
    deviceId: '',
    wrist: EcgWrist.left,
    startTs: t,
    endTs: t + 30,
    strapTerminalTs: 1,
    strapTerminalSubsec: 0,
    resultCode: 1,
    category: c,
    avgHr: hr,
    quality: 3,
    unreadableMask: 0,
    interruptions: 0,
    sampleCount: 3000,
    minUv: -300,
    maxUv: 900,
    rmsUv: 100,
    missingSegments: 0,
    status: EcgReadingStatus.completed,
    notes: null,
    createdAt: t * 1000,
  );
}

class _Source extends EcgSource {
  final List<EcgReading> rs;
  final List<String> deleted = [];
  _Source(this.rs);

  @override
  Future<List<EcgReading>> readings({int limit = 200}) async =>
      rs.take(limit).toList();

  @override
  Future<Int16List> waveform(String id) async =>
      _wave(irregular: id.contains('afib'));

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    rs.removeWhere((r) => r.id == id);
  }
}

class _Transport implements EcgTransport {
  @override
  bool get isReady => false;

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Guard implements EcgGuardStore {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

EcgController _controller() => EcgController(
  transport: _Transport(),
  guard: _Guard(),
  save: (_, _) async {},
  busyReason: () => null,
  holdScreen: (_) async {},
  releaseScreen: (_) async {},
);

Widget _app(Widget home) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: buildTheme(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    if (Platform.environment['SHOTS_OUT'] == null) return;
    // The icon font, so the renders show glyphs and not boxes.
    for (final root in [Platform.environment['PUB_CACHE'], 'C:/pc']) {
      if (root == null) continue;
      final dir = Directory('$root/hosted/pub.dev');
      if (!dir.existsSync()) continue;
      for (final d in dir.listSync().whereType<Directory>()) {
        final f = File('${d.path}/assets/build_font/LucideVariable-w300.ttf');
        if (d.path.contains('lucide_icons_flutter') && f.existsSync()) {
          final loader = FontLoader('packages/lucide_icons_flutter/Lucide300')
            ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
          await loader.load();
        }
      }
    }
  });

  Future<void> phone(WidgetTester t, Widget page) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(page));
    await t.pumpAndSettle();
  }

  final full = _Source([
    _reading('a', EcgCategory.sinusRhythm),
    _reading('b', EcgCategory.sinusRhythm, ago: const Duration(days: 169)),
    _reading('c_afib', EcgCategory.possibleAfib, ago: const Duration(days: 200)),
  ]);

  testWidgets('the hub shows the last report, the one before and all reports',
      (t) async {
    await phone(t, HeartScreenerScreen(source: full, now: _now));
    expect(find.text('HEART SCREENER'), findsOneWidget);
    expect(find.text('Electrocardiogram (ECG)'), findsOneWidget);
    expect(find.text('TAKE A NEW ECG READING'), findsOneWidget);
    expect(find.text('Your last ECG report'), findsOneWidget);
    expect(find.text('3 minutes ago'), findsOneWidget);
    expect(find.text('AFib not detected'), findsOneWidget);
    expect(find.text('Normal sinus rhythm detected'), findsOneWidget);
    expect(find.text('169 days ago'), findsOneWidget);
    await t.tap(find.text('ALL ECG REPORTS'));
    await t.pumpAndSettle();
    expect(find.text('ALL ECG REPORTS'), findsOneWidget);
    expect(find.text('200 days ago'), findsOneWidget);
  });

  testWidgets('the hub with no readings says so', (t) async {
    await phone(t, HeartScreenerScreen(source: _Source([]), now: _now));
    expect(find.text('No ECG reports yet'), findsOneWidget);
    expect(find.text('ALL ECG REPORTS'), findsNothing);
  });

  testWidgets('a possible AFib report shows a finding, not a green tick',
      (t) async {
    await phone(
      t,
      EcgDetailsScreen(
        reading: _reading('c_afib', EcgCategory.possibleAfib),
        source: full,
      ),
    );
    expect(find.text('Possible AFib'), findsOneWidget);
    expect(find.text('Possible AFib detected'), findsOneWidget);
    expect(find.text('Normal sinus rhythm detected'), findsNothing);
    expect(find.textContaining('talk to your doctor'), findsNothing);
    expect(find.textContaining('Show this result to your doctor'),
        findsOneWidget);
    expect(find.textContaining('not intended for medical diagnosis'),
        findsOneWidget);
    // Seconds are written under the paper.
    expect(find.text('1s'), findsOneWidget);
  });

  testWidgets('deleting a report asks first and removes it', (t) async {
    final src = _Source([_reading('z', EcgCategory.sinusRhythm)]);
    await phone(
      t,
      EcgDetailsScreen(reading: src.rs.first, source: src),
    );
    await t.scrollUntilVisible(find.text('DELETE READING'), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('DELETE READING'));
    await t.pumpAndSettle();
    expect(find.text('Delete this reading?'), findsOneWidget);
    await t.tap(find.text('DELETE'));
    await t.pumpAndSettle();
    expect(src.deleted, ['z']);
  });

  testWidgets('the capture screen shows the steps, then why it cannot start',
      (t) async {
    await phone(t, EcgCaptureScreen(controller: _controller()));
    expect(find.text('Start reading'.toUpperCase()), findsOneWidget);
    expect(find.textContaining('Touch both metal sides'), findsOneWidget);
    await t.tap(find.text('START READING'));
    await t.pumpAndSettle();
    expect(find.text('Connect your MG band to take a reading.'),
        findsOneWidget);
  });

  testWidgets('the live view counts down from the band progress', (t) async {
    await phone(
      t,
      EcgCaptureView(
        state: const EcgCaptureState(
          phase: EcgCapturePhase.active,
          progress: 66,
          liveHr: 86,
        ),
        trace: _wave(seconds: 8),
        onWrist: (_) {},
        onStart: () {},
        onClose: () {},
        onView: (_) {},
      ),
    );
    expect(find.text('86'), findsOneWidget);
    expect(find.text('11'), findsOneWidget);
    expect(find.text('ECG reading in progress…'), findsOneWidget);
  });

  testWidgets('the Health card: headline, pill, and no background half',
      (t) async {
    var opened = 0, taken = 0;
    await phone(
      t,
      Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: HeartScreenerCard(
            reading: _reading('a', EcgCategory.sinusRhythm),
            now: _now,
            onOpen: () => opened++,
            onTake: () => taken++,
          ),
        ),
      ),
    );
    expect(find.text('AFib not detected'), findsOneWidget);
    expect(find.text('In the last 24 hours'), findsOneWidget);
    expect(find.text('ECG REPORT'), findsOneWidget);
    expect(find.text('BACKGROUND SCREENING'), findsNothing);
    await t.tap(find.text('TAKE AN ECG'));
    expect(taken, 1);
    await t.tap(find.text('AFib not detected'));
    expect(opened, 1);
  });

  testWidgets('the Heart Screener row only shows when the band passes it',
      (t) async {
    const band = HealthSource(
      name: 'Band',
      kind: 'band',
      tier: SourceTier.wristOptical,
      icon: LucideIcons.watch,
      isBand: true,
      family: 'gen5',
    );
    await phone(t, const DeviceDetailView(band));
    expect(find.text('HEART SCREENER'), findsNothing);
    await phone(t, DeviceDetailView(band, onHeartScreener: () {}));
    expect(find.text('HEART SCREENER'), findsOneWidget);
  });

  testWidgets('renders (SHOTS_OUT only)', (t) async {
    final out = Platform.environment['SHOTS_OUT'];
    if (out == null) return;
    Directory(out).createSync(recursive: true);

    Future<void> shot(String name, Widget w, {double h = 852}) async {
      final key = GlobalKey();
      t.view.physicalSize = Size(393, h);
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MediaQuery(
            data: MediaQueryData(
              size: Size(393, h),
              padding: EdgeInsets.only(top: 28),
            ),
            child: _app(w),
          ),
        ),
      );
      if (name.startsWith('health_tab')) {
        await t.pump(const Duration(milliseconds: 400));
      } else {
        await t.pumpAndSettle();
      }
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 2.7);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        return bytes!.buffer.asUint8List();
      });
      File('$out/$name.png').writeAsBytesSync(png!);
    }

    void noop() {}
    Widget view(EcgCaptureState s, {bool started = true, int seconds = 8}) =>
        EcgCaptureView(
          state: s,
          started: started,
          trace: _wave(seconds: seconds),
          pulse: .3,
          onWrist: (_) {},
          onStart: noop,
          onClose: noop,
          onView: (_) {},
        );

    await shot('hub_full', HeartScreenerScreen(source: full, now: _now));
    await shot('hub_empty',
        HeartScreenerScreen(source: _Source([]), now: _now));
    await shot('hub_warn',
        HeartScreenerScreen(
            source: _Source([
              _reading('c_afib', EcgCategory.possibleAfib, hr: 88),
              _reading('b', EcgCategory.sinusRhythm, ago: const Duration(days: 4)),
            ]),
            now: _now));
    await shot('details_normal',
        EcgDetailsScreen(reading: _reading('a', EcgCategory.sinusRhythm), source: full));
    await shot('details_afib',
        EcgDetailsScreen(reading: _reading('c_afib', EcgCategory.possibleAfib), source: full));
    await shot('details_inconclusive',
        EcgDetailsScreen(reading: _reading('i', EcgCategory.inconclusive), source: full));
    await shot('reports_all', EcgReportsScreen(source: full, now: _now));
    await shot('capture_steps',
        view(const EcgCaptureState(), started: false));
    await shot('capture_waiting',
        view(const EcgCaptureState(phase: EcgCapturePhase.waiting)));
    await shot('capture_live',
        view(const EcgCaptureState(
            phase: EcgCapturePhase.active, progress: 66, liveHr: 86)));
    await shot('capture_finger_lost',
        view(const EcgCaptureState(
            phase: EcgCapturePhase.contactLost, progress: 40, liveHr: 80)));
    await shot('capture_done',
        view(const EcgCaptureState(
            phase: EcgCapturePhase.completed, readingId: 'a')));
    await shot('capture_unreadable',
        view(const EcgCaptureState(
            phase: EcgCapturePhase.unreadable, unreadableMask: 0x03)));
    await shot('capture_inconclusive',
        view(const EcgCaptureState(phase: EcgCapturePhase.inconclusiveRetry)));
    await shot('card_normal',
        _cardPage(HeartScreenerCard(reading: _reading('a', EcgCategory.sinusRhythm), now: _now)));
    await shot('card_warn',
        _cardPage(HeartScreenerCard(reading: _reading('c', EcgCategory.possibleAfib, ago: const Duration(days: 3)), now: _now)));
    await shot('card_empty', _cardPage(const HeartScreenerCard()));
    await shot('health_tab_mg',
        Scaffold(
          body: HealthTabView(
            heart: const SizedBox(height: 60),
            data: const HealthTabData(),
            heartScreener: HeartScreenerCard(
                reading: _reading('a', EcgCategory.sinusRhythm), now: _now),
          ),
        ));
    await shot('health_tab_mg_tall',
        Scaffold(
          body: HealthTabView(
            heart: const SizedBox(height: 60),
            data: const HealthTabData(),
            heartScreener: HeartScreenerCard(
                reading: _reading('c', EcgCategory.possibleAfib, ago: const Duration(days: 3)), now: _now),
          ),
        ),
        h: 1500);
    final gen5 = HealthSource(
      name: 'WHOOP 5.0',
      kind: 'wrist optical',
      tier: SourceTier.wristOptical,
      icon: LucideIcons.watch,
      connected: true,
      batteryPct: 74,
      batteryPackPct: 62,
      lastData: DateTime(2026, 12, 8, 18, 12),
      family: 'gen5',
      isBand: true,
    );
    await shot('device_gen5', DeviceDetailView(gen5, wornOn: 0, onWearing: noop, onFind: noop, onRename: noop, onForget: noop));
    await shot('device_mg',
        DeviceDetailView(gen5, wornOn: 0, onWearing: noop, onFind: noop, onRename: noop, onForget: noop, onHeartScreener: noop));
    t.view.reset();
  });
}

Widget _cardPage(Widget card) => Scaffold(
  backgroundColor: HT.foot,
  body: Padding(
    padding: const EdgeInsets.fromLTRB(16, 90, 16, 0),
    child: Align(alignment: Alignment.topCenter, child: card),
  ),
);
