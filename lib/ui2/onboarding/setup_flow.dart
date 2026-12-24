// First-run setup, start to finish: welcome and the device first (the band,
// or a watch, ring or strap through the phone's health store), the WHOOP
// history, then the person's own pages, the optional account, the terms and
// notifications, and the last page (the user, 2026-12-03: the device picked
// on the first page is set up right after it, not at the end). One widget holds the order and the work behind each page; the
// pages themselves are the views in flow_pages.dart.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:health/health.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../ble/accessory_setup.dart';
import '../../ble/adapters/_registry.dart';
import '../../ble/band_status_l10n.dart' show localizedBandStatus;
import '../../ble/ble_state.dart' show bandStatusFor;
import '../../ble/hrs_link.dart';
import '../../ble/oura_link.dart' show pairOuraRingWithTypedKey;
import '../../community/community_service.dart';
import '../../compute/inputs/canonical.dart'
    show setActiveWearable, setSourceOrder, sourceOrder;
import '../../compute/inputs/source_order.dart' show SourceUse;
import '../../health/hc_wearable.dart'
    show HcWearable, hcDeviceId, kHcWearableTypes;
import '../../health/hc_background.dart' show HcBackgroundRead;
import '../../health/health_export.dart' show HealthLinkState;
import '../../health/health_history_import.dart';
import '../../health/health_import_state.dart';
import '../../health/health_measurement_import.dart';
import '../../health/health_source.dart'
    show healthSourceKey, healthSourceName;
import '../../health/health_read_access.dart'
    show healthSigned, readEachHealthType, requestAnyHealthRead;
import '../../health/health_workout_import.dart';
import '../../notify/notification_service.dart';
import '../../state/app_state.dart';
import '../../state/prefs.dart';
import '../profile/devices.dart' show kPairableSensors;
import '../profile/pair_sensor.dart' show PairSensorScreen;
import '../ui2.dart';
import 'flow_pages.dart';
import 'flow_parts.dart';
import 'pairing.dart' show OnboardingBypass, pairBlocker;
import 'profile_setup.dart' show ProfileSetupScreen;
import 'story.dart';
import 'welcome.dart' show runImport, askBackupPassphrase, PassphraseCancelled;

enum SetupStep {
  story,
  welcome,
  profile,
  email,
  createPassword,
  logIn,
  terms,
  chooseBand,
  connecting,
  health,
  hcSetup,
  capabilities,
  hrList,
  brand,
  history,
  done,
}

/// Which brands are read through the phone's health store rather than over
/// Bluetooth, and which registry entries each Bluetooth one is found by.
const _hcOnly = {'fitbit'};
List<BandEntry> brandEntries(String id) => switch (id) {
      'helio' => const [kHelio],
      'garmin' => const [kGarmin, kBleHrs],
      'oura' => const [kOura],
      'ultrahuman' => const [kUltrahuman],
      'polar' => const [kPolarPmd, kBleHrs],
      'coros' => const [kCoros],
      'xiaomi' => const [kMiBand234, kBleHrs],
      'colmi' => const [kColmi],
      'amazfit' || 'samsung' => const [kBleHrs],
      _ => kBandRegistry.where((e) => !e.isFramed).toList(),
    };

/// How to get each brand's heart rate out to Locus.
String brandSteps(String id, String store) => switch (id) {
      'fitbit' => 'Turn on Share heart rate in the Google Health app and keep '
          'your Fitbit nearby.',
      'helio' => 'Keep the strap on and close. Locus asks for its key from '
          'Zepp once.',
      'amazfit' => 'On the watch, turn on Heart rate push (Settings → Heart '
          'rate) and keep it close.',
      'garmin' => 'On the watch, start Broadcast heart rate, or wear your HRM '
          'strap.',
      'samsung' => healthSigned
          ? 'Galaxy Watch and Ring sync to $store. For live heart rate, start '
              'a heart rate broadcast on the watch.'
          : 'Start a heart rate broadcast on the watch.',
      'oura' => 'Keep the ring on your finger and the Oura app closed.',
      'ultrahuman' => 'Keep the ring on your finger and its app closed.',
      'polar' => 'Wear your strap, or start a workout on a Polar Verity Sense '
          'or OH1.',
      'coros' => 'On the watch, turn on Heart rate broadcast.',
      'xiaomi' => 'Unpair the band from Mi Fitness or Zepp first, then keep it '
          'close. Tap the band if it buzzes.',
      'colmi' => 'Charge the ring for a moment to wake it, then keep it close.',
      _ => 'Wear your chest strap, or turn on heart rate broadcast on your '
          'watch.',
    };

/// The apps a phone's health store most often hears from, by package.
const _appNames = {
  'com.sec.android.app.shealth': 'Samsung Health',
  'com.fitbit.FitbitMobile': 'Fitbit',
  'com.google.android.apps.fitness': 'Google Fit',
  'com.google.android.apps.healthdata': 'This phone',
  'com.garmin.android.apps.connectmobile': 'Garmin Connect',
  'com.ouraring.oura': 'Oura',
  'com.xiaomi.hm.health': 'Zepp',
  'com.mi.health': 'Mi Fitness',
  'com.huawei.health': 'Huawei Health',
  'fi.polar.polarflow': 'Polar Flow',
  'com.coros.coros': 'Coros',
  'com.whoop.android': 'WHOOP',
  'com.ultrahuman.android': 'Ultrahuman',
};

class SetupFlow extends StatefulWidget {
  const SetupFlow({super.key});

  /// Set while setup is under way, so the gate keeps it on screen when a
  /// band pairs halfway through (pairing alone would send it to Home).
  static const kRunning = 'onboard.flow_running';
  static bool get running => Prefs.getBool(kRunning, false);

  @override
  State<SetupFlow> createState() => _SetupFlowState();
}

class _SetupFlowState extends State<SetupFlow> {
  final _stack = <SetupStep>[SetupStep.story];

  /// Where the story's choice goes once the profile is written.
  _Way _way = _Way.band;
  bool _forward = true;

  /// Bumped on every move, so the page switcher always sees a new page.
  int _nav = 0;

  AccountMode _mode = AccountMode.create;
  String _email = '';
  String _password = '';
  bool _creating = false;
  bool _busy = false;
  String? _error;

  WhoopGen _gen = WhoopGen.four;
  bool _pairFailed = false;
  String _pairStatus = 'Searching for your band…';

  String _phone = 'phone';
  List<FoundDevice> _devices = const [];
  List<String> _others = const [];

  /// Health Connect left for later from its set-up page.
  bool _hcLater = false;

  /// The phone has no Health Connect, or it needs an update.
  bool _hcMissing = false;
  double? _importing;

  HrBrand? _brand;
  bool _searching = false;
  List<BandCandidate> _found = const [];
  String? _pairing;
  String? _problem;

  bool _notifications = false;

  /// iOS 18+: only what the system pairing sheet offers can be paired.
  bool _askOnly = false;

  SetupStep get _step => _stack.last;
  bool get _apple => Platform.isIOS;
  String get _store => _apple ? 'Apple Health' : 'Health Connect';

  @override
  void initState() {
    super.initState();
    Prefs.setBool(SetupFlow.kRunning, true);
    unawaited(_readPhone());
    unawaited(AccessorySetup.isSupported().then((on) {
      if (on && mounted) setState(() => _askOnly = true);
    }));
  }

  @override
  void dispose() {
    unawaited(HrsLink.stopScanIfRunning(this));
    super.dispose();
  }

  Future<void> _readPhone() async {
    try {
      final info = DeviceInfoPlugin();
      final name = Platform.isAndroid
          ? (await info.androidInfo).model
          : (await info.iosInfo).name;
      if (mounted && name.trim().isNotEmpty) setState(() => _phone = name);
    } catch (_) {}
  }

  // ── moving between pages ──────────────────────────────────────────────

  void _go(SetupStep s) => setState(() {
        // No Apple Health in this copy: straight to a Bluetooth device, or to
        // the import the person came for.
        if (s == SetupStep.health && !healthSigned) {
          s = _way == _Way.data ? SetupStep.history : SetupStep.hrList;
        }
        _nav++;
        _forward = true;
        _error = null;
        _busy = false;
        _stack.add(s);
      });

  /// Replace the page on top: a step that should not be walked back into.
  void _swap(SetupStep s) => setState(() {
        _nav++;
        _forward = true;
        _error = null;
        _busy = false;
        _stack
          ..removeLast()
          ..add(s);
      });

  void _back() {
    if (_stack.length < 2) return;
    if (_step == SetupStep.brand) unawaited(HrsLink.stopScanIfRunning(this));
    setState(() {
      _nav++;
      _forward = false;
      _error = null;
      _busy = false;
      _stack.removeLast();
    });
  }

  Future<void> _finish() async {
    final app = context.read<AppState>();
    await app.chooseNewUser();
    if (!app.isPaired) OnboardingBypass.mark(OnboardingBypass.kPairing);
    Prefs.setBool(SetupFlow.kRunning, false);
    OnboardingBypass.mark(OnboardingBypass.kProfile);
  }

  // ── account ───────────────────────────────────────────────────────────

  String _say(Object e) {
    final m = e is AuthException ? e.message.toLowerCase() : '$e'.toLowerCase();
    if (m.contains('already') || m.contains('registered')) {
      return 'That email already has an account. Choose Log in.';
    }
    if (m.contains('invalid login') || m.contains('credentials')) {
      return 'That password doesn’t match this account.';
    }
    if (m.contains('rate') || m.contains('too many')) {
      return 'Too many tries. Wait a minute, then try again.';
    }
    if (m.contains('socket') || m.contains('network') || m.contains('host')) {
      return 'Couldn’t reach the server. Check your connection, or skip for '
          'now.';
    }
    return e is AuthException ? e.message : 'That didn’t work. Try again.';
  }

  Map<String, dynamic> get _me => context.read<AppState>().user ?? const {};

  Future<void> _createAccount() async {
    setState(() => _busy = true);
    try {
      final me = _me;
      final birth = DateTime.tryParse('${me['birth_date'] ?? ''}');
      await CommunityService.instance.signUpWithEmail(_email, _password,
          name: me['name'] as String?,
          username: me['username'] as String?,
          birthYear: birth?.year);
      await _afterTerms();
    } catch (e) {
      if (!mounted) return;
      // Back to the email page, saying why.
      setState(() {
        _busy = false;
        _nav++;
        _forward = false;
        _stack.removeWhere((s) =>
            s == SetupStep.terms || s == SetupStep.createPassword);
        _error = _say(e);
      });
    }
  }

  Future<void> _logIn(String password) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await CommunityService.instance.logInWithEmail(_email, password);
      if (!mounted) return;
      _creating = false;
      _go(SetupStep.terms);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _say(e);
        });
      }
    }
  }

  Future<void> _forgot() async {
    try {
      await CommunityService.instance.sendPasswordReset(_email);
      if (mounted) {
        _sheet('Check your email',
            'We sent a link to $_email. Open it on this phone to set a new '
            'password.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = _say(e));
    }
  }

  void _sheet(String title, String body) => AppSheet.open<void>(context,
        builder: (c) => SafeArea(
          child: Padding(
            padding:
                const EdgeInsets.fromLTRB(OV.margin, S.x6, OV.margin, S.x6),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: OV.title),
                  const SizedBox(height: S.x3),
                  Text(body, style: OV.body),
                  const SizedBox(height: S.x6),
                  FlowPill('Got it', onTap: () => Navigator.of(c).pop()),
                ]),
          ),
        ),
      );

  // ── after the terms: notifications, then the device ────────────────────

  Future<void> _afterTerms() async {
    setState(() => _busy = true);
    bool granted = false;
    try {
      granted = await NotificationService.instance
          .ensurePermission(allowPrompt: true);
    } catch (_) {}
    if (!mounted) return;
    _notifications = granted;
    _go(SetupStep.done);
  }

  // ── the band ──────────────────────────────────────────────────────────

  Future<void> _connect() async {
    final app = context.read<AppState>();
    setState(() {
      _pairFailed = false;
      _pairStatus = 'Searching for your band…';
    });
    try {
      if (await app.accessorySetupSupported()) {
        await app.pairViaAccessorySetup();
      } else {
        final found = await app.scanForBand();
        if (found == null) {
          if (mounted) {
            setState(() {
              _pairFailed = true;
              _pairStatus = 'No band answered. Wake it with a double tap, keep '
                  'it close, and close the WHOOP app.';
            });
          }
          return;
        }
        if (mounted) setState(() => _pairStatus = 'Found it. Pairing…');
        await app.pairWith(found);
      }
      if (!mounted) return;
      setState(() => _pairStatus = 'Connected');
      await Future<void>.delayed(OV.settle);
      if (mounted) _swap(SetupStep.history);
    } catch (e) {
      if (mounted) {
        // Bluetooth off or not allowed is the phone's, not the band's: say so.
        final blocker = pairBlocker(e);
        final blocked = blocker == null
            ? null
            : localizedBandStatus(context,
                bandStatusFor(connection: 'disconnected', blocker: blocker));
        setState(() {
          _pairFailed = true;
          _pairStatus = blocked == null
              ? 'Pairing didn’t finish. Keep the band close and try again.'
              : [blocked.title, ?blocked.fix].join('. ');
        });
      }
    }
  }

  // ── the phone's health store ──────────────────────────────────────────

  Future<void> _askHealth() async {
    setState(() => _busy = true);
    final health = Health();
    if (!_apple) {
      // No Health Connect on the phone (or too old to use): its set-up page,
      // not a permission sheet that never opens.
      await context.read<AppState>().checkHealth();
      if (!mounted) return;
      final s = context.read<AppState>().healthState;
      if (s == HealthLinkState.notInstalled ||
          s == HealthLinkState.needsUpdate) {
        setState(() => _hcMissing = true);
        _go(SetupStep.hcSetup);
        return;
      }
    }
    try {
      // Everything setup reads, in one question: the store shows one sheet
      // for the lot instead of one per importer.
      final types = <HealthDataType>{
        ...HealthWorkoutImporter().readTypes,
        ...HealthHistoryImporter.types,
        ...ImportedMeasurementImporter.types,
        ...kHcWearableTypes,
      }.toList();
      await requestAnyHealthRead(health, types);
      if (!_apple) {
        await health.configure();
        if (await health.isHealthDataHistoryAvailable()) {
          if (await health.requestHealthDataHistoryAuthorization()) {
            Prefs.setBool(kHealthHistoryGranted, true);
          }
        }
      }
    } catch (_) {}
    final (devices, others) = await _readSources(health);
    await _connectWearables(devices);
    if (!mounted) return;
    setState(() {
      _devices = devices;
      _others = others;
      _hcLater = false;
    });
    _go(SetupStep.capabilities);
  }

  /// Makes every app Health Connect holds heart rate from a device of its
  /// own (Data sources lists them), most readings first: the first is main
  /// on every list, the rest fill in when it was off.
  Future<void> _connectWearables(List<FoundDevice> devices) async {
    if (devices.isEmpty) return;
    final w = HcWearable();
    for (final d in devices) {
      try {
        await w.connect(d.pkg);
      } catch (e) {
        debugPrint('[setup] health connect ${d.pkg}: $e');
      }
    }
    await _order(devices);
    // New readings with the app closed: Health Connect's own permission,
    // asked once there is something to read.
    await HcBackgroundRead.ask();
    await HcBackgroundRead.sync();
  }

  /// Puts [devices]' order on all three source lists, the band (if any) kept
  /// where it was.
  Future<void> _order(List<FoundDevice> devices) async {
    try {
      final mine = [for (final d in devices) hcDeviceId(d.pkg)];
      await setActiveWearable(mine.first);
      for (final use in SourceUse.values) {
        final now = await sourceOrder(use);
        final rest = [for (final id in now) if (!mine.contains(id)) id];
        // The band stays first when there is one; these follow it.
        final band = rest.where((id) => id.isEmpty).toList();
        await setSourceOrder(use, [
          ...band,
          ...mine,
          ...rest.where((id) => id.isNotEmpty),
        ]);
      }
    } catch (e) {
      debugPrint('[setup] source order: $e');
    }
  }

  /// "Make main" on a found device.
  void _makeMain(String pkg) {
    final d = _devices.firstWhere((d) => d.pkg == pkg);
    final next = [d, ..._devices.where((x) => x.pkg != pkg)];
    setState(() => _devices = next);
    unawaited(_order(next));
  }

  /// Health Connect left for later: on to what the phone can do.
  void _healthLater() {
    setState(() {
      _hcLater = true;
      _devices = const [];
      _others = const [];
    });
    _go(SetupStep.capabilities);
  }

  /// The apps that wrote heart rate over the last fortnight (devices, most
  /// readings first) and the ones that wrote only steps.
  Future<(List<FoundDevice>, List<String>)> _readSources(Health health) async {
    try {
      String own = '';
      try {
        own = (await PackageInfo.fromPlatform()).packageName;
      } catch (_) {}
      final end = DateTime.now();
      final pts = await readEachHealthType(health,
          types: const [HealthDataType.HEART_RATE, HealthDataType.STEPS],
          start: DateTime(end.year, end.month, end.day - 14),
          end: end);
      final hr = <String, int>{};
      final steps = <String>{};
      for (final p in pts) {
        final pkg = healthSourceKey(p);
        if (pkg.isEmpty || pkg == own) continue;
        if (p.type == HealthDataType.HEART_RATE) {
          hr[pkg] = (hr[pkg] ?? 0) + 1;
        } else {
          steps.add(pkg);
        }
      }
      String name(String pkg) => _appNames[pkg] ?? healthSourceName(pkg);
      final devices = [
        for (final e in hr.entries)
          (pkg: e.key, name: name(e.key), readings: e.value),
      ]..sort((a, b) => b.readings.compareTo(a.readings));
      final others = [
        for (final pkg in steps)
          if (!hr.containsKey(pkg)) name(pkg),
      ]..sort();
      return (devices, others);
    } catch (_) {
      return (const <FoundDevice>[], const <String>[]);
    }
  }

  Future<void> _import() async {
    setState(() => _importing = 0);
    try {
      final w = await HealthWorkoutImporter().sync();
      if (w.workouts > 0) await markImported(HealthImport.workouts);
      await HealthHistoryImporter().run();
      await ImportedMeasurementImporter().sync();
    } catch (_) {}
    if (mounted) setState(() => _importing = 1);
  }

  // ── a heart rate device ───────────────────────────────────────────────

  void _openBrand(HrBrand? b) {
    unawaited(HrsLink.stopScanIfRunning(this));
    setState(() {
      _brand = b;
      _searching = false;
      _found = const [];
      _problem = null;
    });
    _go(SetupStep.brand);
  }

  Future<void> _search() async {
    final held = await HrsLink.scanHeldBackReason();
    if (!mounted) return;
    if (held != null) {
      setState(() => _problem = held);
      return;
    }
    setState(() {
      _searching = true;
      _problem = null;
    });
    try {
      await HrsLink.scanForAny(
        reachableEntries(brandEntries(_brand?.id ?? ''), _askOnly),
        owner: this,
        onResults: (c) {
          if (mounted) setState(() => _found = c);
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _searching = false;
          _problem = 'Locus couldn’t search. Allow '
              '${_apple ? 'Bluetooth for Locus in Settings' : 'Nearby devices for Locus in Android settings'}, turn Bluetooth on, then try again.';
        });
      }
    }
  }

  Future<void> _pick(BandCandidate cand) async {
    final sensor =
        kPairableSensors.where((s) => s.entry.id == cand.entryId).firstOrNull;
    if (sensor == null) return;
    await HrsLink.stopScanIfRunning(this);
    if (!mounted) return;
    final app = context.read<AppState>();
    // A ring or strap that needs a key goes through its own screen.
    if (sensor.entry.id == kOura.id || sensor.entry.id == kHelio.id) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PairSensorScreen(
          entry: sensor.entry,
          onPicked: sensor.pick,
          onPickedWithKey:
              sensor.entry.id == kOura.id ? pairOuraRingWithTypedKey : null,
        ),
      ));
      await app.refreshSensors();
      return;
    }
    setState(() {
      _pairing = cand.device.remoteId.str;
      _problem = null;
    });
    String? failure;
    try {
      failure = sensor.pick != null
          ? await sensor.pick!(cand.device)
          : await HrsLink.pairNotifySensor(sensor.entry, cand.device,
              label: cand.label);
    } catch (e) {
      failure = 'Couldn’t pair that device: $e';
    }
    if (!mounted) return;
    setState(() {
      _pairing = null;
      _problem = failure;
    });
    if (failure == null) {
      await app.refreshSensors();
      if (mounted) _go(SetupStep.history);
    }
  }

  // ── WHOOP's own history ───────────────────────────────────────────────

  Future<void> _chooseExport() async {
    final app = context.read<AppState>();
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.platform
          .pickFiles(allowMultiple: true, withReadStream: false);
      final paths = (picked?.files ?? const [])
          .map((f) => f.path)
          .whereType<String>()
          .toList();
      if (paths.isEmpty || !mounted) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final outcome = await runImport(app, paths,
          askPassphrase: () => askBackupPassphrase(context));
      if (!mounted) return;
      if (outcome.nothingLanded) {
        setState(() => _busy = false);
        _sheet('Nothing came in',
            'That file had nothing Locus could use. Choose the zip WHOOP '
            'emailed you, or the CSV files inside it.');
        return;
      }
      _go(SetupStep.email);
    } on PassphraseCancelled {
      if (mounted) setState(() => _busy = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _sheet('That file couldn’t be read', '$e');
    }
  }

  /// The story's choice: the profile first, whichever way on.
  void _start(_Way way) {
    _way = way;
    _go(SetupStep.profile);
  }

  // ── the pages ─────────────────────────────────────────────────────────

  Widget _page(BuildContext c) {
    final store = _store;
    return switch (_step) {
      SetupStep.story => FlowStoryView(
          onSetUp: () => _start(_Way.band),
          onImport: () => _start(_Way.data),
          onLookAround: () => _start(_Way.none),
        ),
      SetupStep.welcome => FlowWelcomeView(
          onWhoop: () => _go(SetupStep.chooseBand),
          onOther: () => _go(SetupStep.health),
        ),
      SetupStep.profile =>
        ProfileSetupScreen(onDone: () => _go(switch (_way) {
              _Way.band => SetupStep.chooseBand,
              _Way.data => SetupStep.health,
              _Way.none => SetupStep.email,
            })),
      SetupStep.email => FlowEmailView(
          mode: _mode,
          initial: _email,
          error: _error,
          busy: _busy,
          onMode: (m) => setState(() {
            _mode = m;
            _error = null;
          }),
          onBack: _back,
          onHelp: () => AppSheet.open<void>(c,
              scroll: true,
              builder: (_) => const SafeArea(child: FlowAccountHelp())),
          onSkip: () {
            _creating = false;
            _go(SetupStep.terms);
          },
          onNext: (email) {
            _email = email;
            _go(_mode == AccountMode.create
                ? SetupStep.createPassword
                : SetupStep.logIn);
          },
        ),
      SetupStep.createPassword => FlowCreatePasswordView(
          email: _email,
          onBack: _back,
          onNext: (pw) {
            _password = pw;
            _creating = true;
            _go(SetupStep.terms);
          },
        ),
      SetupStep.logIn => FlowLogInView(
          email: _email,
          busy: _busy,
          error: _error,
          onBack: _back,
          onForgot: _forgot,
          onLogIn: _logIn,
        ),
      SetupStep.terms => FlowTermsView(
          creating: _creating,
          busy: _busy,
          onBack: _back,
          onReadAll: () => Navigator.of(c).push(MaterialPageRoute<void>(
              builder: (_) => const FullTermsScreen())),
          onAgree: _creating ? _createAccount : _afterTerms,
        ),
      SetupStep.chooseBand => FlowChooseBandView(
          chosen: _gen,
          onChoose: (g) => setState(() => _gen = g),
          onBack: _back,
          onLater: () => _go(SetupStep.history),
          onOther: () => _go(SetupStep.health),
          onConnect: () {
            _go(SetupStep.connecting);
            unawaited(_connect());
          },
        ),
      SetupStep.connecting => FlowConnectingView(
          status: _pairStatus,
          failed: _pairFailed,
          onBack: _back,
          onSkip: () => _swap(SetupStep.history),
          onRetry: _connect,
          onHelp: () => _sheet(
              'Pairing help',
              'Keep the band on your wrist or on its charger, close to the '
              'phone. Close the WHOOP app, or turn its Bluetooth off, so it '
              'doesn’t hold the band. If it still won’t show, turn Bluetooth '
              'off and on, then retry.'),
        ),
      SetupStep.health => FlowHealthView(
          apple: _apple,
          busy: _busy,
          onBack: _back,
          onContinue: _askHealth,
          onNotSetUp: _apple
              ? null
              : () async {
                  final app = context.read<AppState>();
                  await app.checkHealth();
                  if (!mounted) return;
                  setState(() => _hcMissing =
                      app.healthState == HealthLinkState.notInstalled ||
                          app.healthState == HealthLinkState.needsUpdate);
                  _go(SetupStep.hcSetup);
                },
        ),
      SetupStep.hcSetup => FlowHcSetupView(
          missing: _hcMissing,
          busy: _busy,
          onBack: _back,
          onGet: () async {
            final app = context.read<AppState>();
            await app.installHealthConnect();
            await app.checkHealth();
            if (!mounted) return;
            setState(() => _hcMissing =
                app.healthState == HealthLinkState.notInstalled ||
                    app.healthState == HealthLinkState.needsUpdate);
          },
          onOpen: () => context.read<AppState>().openHealthConnect(),
          onContinue: _askHealth,
          onLater: _healthLater,
        ),
      SetupStep.capabilities => FlowCapabilitiesView(
          phone: _phone,
          apple: _apple,
          devices: _devices,
          others: _others,
          later: _hcLater,
          onMain: _makeMain,
          importing: _importing,
          onBack: _back,
          onImport: _import,
          onContinue: () => _go(SetupStep.history),
          onAddDevice: () => _go(SetupStep.hrList),
        ),
      SetupStep.hrList => FlowHrListView(
          brands: [
            for (final b in kHrBrands)
              if (_hcOnly.contains(b.id)
                  ? healthSigned
                  : reachableEntries(brandEntries(b.id), _askOnly).isNotEmpty)
                b,
          ],
          onBack: _back,
          onBrand: _openBrand,
          onOther: () => _openBrand(null),
        ),
      SetupStep.brand => FlowBrandView(
          brand: _brand?.name ?? 'heart rate device',
          steps: brandSteps(_brand?.id ?? '', store),
          note: _hcOnly.contains(_brand?.id)
              ? 'Locus reads your ${_brand!.name} through $store, so there is '
                  'nothing to pair here.'
              : null,
          searching: _searching,
          problem: _problem,
          foot: 'Continue',
          found: [
            for (final f in _found) ...[
              FlowDeviceCard(
                title: f.label ?? f.entryId,
                sub: _pairing == f.device.remoteId.str
                    ? 'Pairing…'
                    : 'Tap to connect',
                onTap: _pairing == null ? () => _pick(f) : null,
              ),
              const SizedBox(height: S.x3),
            ],
          ],
          onBack: _back,
          onAllow: _search,
          onHome: () => _go(SetupStep.history),
        ),
      SetupStep.history => FlowHistoryView(
          busy: _busy,
          onBack: _back,
          onSkip: () => _go(SetupStep.email),
          onChoose: _chooseExport,
        ),
      SetupStep.done => FlowDoneView(
          notifications: _notifications,
          onHome: _finish,
        ),
    };
  }

  @override
  Widget build(BuildContext c) {
    final d = motion(c, OV.page);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: AnimatedSwitcher(
        duration: d,
        switchInCurve: Ease.standard,
        switchOutCurve: Ease.standard,
        layoutBuilder: (current, previous) =>
            Stack(children: [...previous, ?current]),
        transitionBuilder: (child, a) {
          final incoming = child.key == ValueKey(_nav);
          final dir = _forward == incoming ? 1.0 : -1.0;
          return FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(begin: Offset(.08 * dir, 0), end: Offset.zero)
                  .animate(a),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(key: ValueKey(_nav), child: _page(c)),
      ),
    );
  }
}

/// The full terms and safety notes, opened from the terms page.
class FullTermsScreen extends StatelessWidget {
  const FullTermsScreen({super.key});

  @override
  Widget build(BuildContext c) {
    Widget part(String head, String body) => Padding(
          padding: const EdgeInsets.only(bottom: S.x5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(head, style: OV.row),
            const SizedBox(height: S.x1 + S.half),
            Text(body, style: OV.small),
          ]),
        );
    return FlowPage(
      onBack: () => Navigator.of(c).pop(),
      title: 'Locus terms & safety notes',
      content: [
        const SizedBox(height: S.x5),
        part('What Locus is',
            'Locus is a free, open-source app made by independent '
            'contributors. It isn’t made, endorsed or supported by WHOOP or by '
            'any other device maker, and it uses their names only to say '
            'which devices it works with.'),
        part('Your devices and accounts',
            'You use Locus only with devices you own, to read your own data. '
            'Connecting a device to Locus may go against its maker’s terms, '
            'and could affect its warranty, its subscription or your account '
            'with that maker. That choice and its risk are yours.'),
        part('Not medical advice',
            'Locus is experimental. Its scores, alerts and coach are estimates '
            'for general wellbeing, not a diagnosis. It is not a medical '
            'device. Don’t use it to make medical decisions; ask a doctor. In '
            'an emergency, call your local emergency number.'),
        part('No warranty',
            'Locus is provided as is, without warranty of any kind. Numbers can '
            'be wrong, data can be lost, and features can change or stop '
            'working. Keep a backup of anything you can’t afford to lose.'),
        part('Liability',
            'As far as the law where you live allows, the Locus project and '
            'its contributors aren’t liable for any loss or damage from using '
            'it. Some places don’t allow these limits; there, they apply as '
            'far as the law permits.'),
        part('Your data',
            'Your health data is computed and kept on this phone. Nothing '
            'leaves it unless you choose to: an export, a backup, a health '
            'store you connect, an AI provider you set up, or what you share '
            'with a community account. The optional account stores your name, '
            'username and what you share with teams and followers.'),
        part('Changes',
            'These notes can change with an update. When they change in a way '
            'that matters, Locus asks you to accept them again.'),
      ],
    );
  }
}

/// The new password a reset link opened the app for.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key});

  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _save(String pw) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await CommunityService.instance.setNewPassword(pw);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              e is AuthException ? e.message : 'That didn’t work. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext c) => FlowCreatePasswordView(
        email: '',
        resetting: true,
        busy: _busy,
        error: _error,
        onBack: () {
          CommunityService.instance.passwordRecovery.value = false;
          Navigator.of(c).pop();
        },
        onNext: _save,
      );
}

/// An account added after setup, from More → My account: the same pages,
/// then back to where it was opened.
class AccountLaterScreen extends StatefulWidget {
  const AccountLaterScreen({super.key});

  @override
  State<AccountLaterScreen> createState() => _AccountLaterScreenState();
}

class _AccountLaterScreenState extends State<AccountLaterScreen> {
  SetupStep _step = SetupStep.email;
  AccountMode _mode = AccountMode.create;
  String _email = '', _password = '';
  bool _busy = false;
  String? _error;

  void _to(SetupStep s) => setState(() {
        _step = s;
        _error = null;
        _busy = false;
      });

  void _back() => _step == SetupStep.email
      ? Navigator.of(context).pop()
      : _to(_step == SetupStep.terms
          ? SetupStep.createPassword
          : SetupStep.email);

  Future<void> _run(Future<void> Function() work, SetupStep onFail) async {
    setState(() => _busy = true);
    try {
      await work();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _step = onFail;
        _busy = false;
        _error =
            e is AuthException ? e.message : 'That didn’t work. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext c) {
    final me = c.read<AppState>().user ?? const <String, dynamic>{};
    final Widget page = switch (_step) {
      SetupStep.createPassword => FlowCreatePasswordView(
          email: _email,
          onBack: _back,
          onNext: (pw) {
            _password = pw;
            _to(SetupStep.terms);
          }),
      SetupStep.logIn => FlowLogInView(
          email: _email,
          busy: _busy,
          error: _error,
          onBack: _back,
          onForgot: () => _run(
              () => CommunityService.instance.sendPasswordReset(_email),
              SetupStep.logIn),
          onLogIn: (pw) => _run(
              () => CommunityService.instance.logInWithEmail(_email, pw),
              SetupStep.logIn)),
      SetupStep.terms => FlowTermsView(
          creating: true,
          busy: _busy,
          onBack: _back,
          onReadAll: () => Navigator.of(c).push(MaterialPageRoute<void>(
              builder: (_) => const FullTermsScreen())),
          onAgree: () => _run(
              () => CommunityService.instance.signUpWithEmail(
                  _email, _password,
                  name: me['name'] as String?,
                  username: me['username'] as String?),
              SetupStep.email)),
      _ => FlowEmailView(
          mode: _mode,
          initial: _email,
          error: _error,
          busy: _busy,
          onBack: _back,
          onMode: (m) => setState(() => _mode = m),
          onHelp: () => AppSheet.open<void>(c,
              scroll: true,
              builder: (_) => const SafeArea(child: FlowAccountHelp())),
          onNext: (e) {
            _email = e;
            _to(_mode == AccountMode.create
                ? SetupStep.createPassword
                : SetupStep.logIn);
          }),
    };
    return AnimatedSwitcher(
      duration: motion(c, OV.page),
      child: KeyedSubtree(key: ValueKey(_step), child: page),
    );
  }
}

/// The three ways on from the story's last page: pair a band, bring data
/// already kept elsewhere, or look around with neither.
enum _Way { band, data, none }
