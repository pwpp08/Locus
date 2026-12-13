// Fixture data for the design snapshots of whole screens (tab roots and the
// screens Phase 5 re-heroes). Every value is a plausible real reading, never a
// round placeholder: a layout that holds "52" can still break on "7h 45m".
//
// Each entry is a screen handed its data, so nothing here touches a database.

import 'package:flutter/material.dart';
import 'package:openstrap_edge/compute/whoop_age.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/locale_controller.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/onboarding/pairing.dart';
import 'package:openstrap_edge/ui2/onboarding/profile_setup.dart';
import 'package:openstrap_edge/ui2/onboarding/welcome.dart';
import 'package:openstrap_edge/ui2/pairing/device_picker.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/profile/settings.dart' show EditProfileView;
import 'package:openstrap_edge/ui2/screens/heart_rate_settings.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:openstrap_edge/ui2/screens/locus_age.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:provider/provider.dart';

/// One app state for every screen that reads it, with no repository: each
/// such screen renders its own honest "nothing yet" path.
final _app = AppState.forTesting();

const _m = MetricTier.high;
const _e = MetricTier.estimate;

/// An ordinary morning: every ring measured, every tile present, a plan.
const homeMeasured = HomeData(
  name: 'Alex',
  dayId: '2026-08-16',
  readiness: Metric(value: 72, confidence: .8, tier: _m),
  drivers: [
    {'label': 'hrv'},
    {'label': 'rhr'},
    {'label': 'resp'},
  ],
  strain: Metric(value: 14.2, confidence: .6, tier: _e),
  sleepMin: Metric(value: 465, unit: 'min', confidence: .8, tier: _e),
  sleepNeedMin: Metric(value: 462, unit: 'min', confidence: .7, tier: _e),
  sleepPerformance: Metric(value: 94, confidence: .8, tier: _e),
  rhr: Metric(value: 52, unit: 'bpm', confidence: .8, tier: _m),
  steps: Metric(value: 8412, confidence: .8, tier: _e),
  calories: Metric(value: 1174, unit: 'kcal', confidence: .6, tier: _e),
  caloriesTotal: Metric(value: 2890, unit: 'kcal', confidence: .6, tier: _e),
  strainTarget: {'value': 11.4, 'low': 10.2, 'high': 12.6},
);

/// Three nights in: recovery still learning, a real night, a real day.
const homeFirstWeek = HomeData(
  name: 'Alex',
  dayId: '2026-08-16',
  readiness: Metric(note: 'need_baseline:have=3,need=14'),
  strain: Metric(value: 9.8, confidence: .6, tier: _e),
  sleepMin: Metric(value: 401, unit: 'min', confidence: .8, tier: _e),
  rhr: Metric(value: 58, unit: 'bpm', confidence: .8, tier: _m),
  steps: Metric(value: 3120, confidence: .8, tier: _e),
);

/// Onset as a LOCAL wall-clock instant, so the rendered clock times are the
/// same in every timezone.
final _onsetTs = DateTime(2026, 8, 15, 23, 7).millisecondsSinceEpoch ~/ 1000;

/// One night, as the repo emits it: stage segments, then the summary.
Map<String, dynamic> _night() {
  const plan = [
    ('light', 40), ('deep', 55), ('light', 30), ('rem', 25), ('awake', 8),
    ('light', 45), ('deep', 30), ('rem', 40), ('light', 35), ('rem', 30),
    ('awake', 12), ('light', 20),
  ];
  final hyp = <Map<String, dynamic>>[];
  var t = _onsetTs;
  for (final (stage, mins) in plan) {
    hyp.add({'t': t, 'stage': stage});
    t += mins * 60;
  }
  hyp.add({'t': t, 'stage': 'awake'});
  return {
    'duration_min': 443,
    'in_bed_min': 486,
    'awake_min': 20,
    'efficiency': .91,
    'onset_ts': _onsetTs,
    'wake_ts': _onsetTs + 486 * 60,
    'light_min': 170,
    'deep_min': 85,
    'rem_min': 95,
    'hypnogram': hyp,
    'cycle_count': 5,
    'cycles_mean_min': 92,
    'nocturnal': {
      'sleeping_hr_avg': 52,
      'sleeping_hr_min': 46,
      'day_hr_avg': 68,
      'vs_baseline_bpm': 0.4,
      'dip_pct': .24,
      'elevated': false,
    },
    'resp': const {'value': 14.2, 'confidence': .6},
  };
}

Map<String, dynamic> _timeline() => {
      'hr': [
        for (var i = 0; i < 120; i++)
          {'t': _onsetTs + i * 240, 'v': 52 + (i % 11) - 5},
      ],
      'hrv': [
        for (var i = 0; i < 120; i++)
          {'t': _onsetTs + i * 240, 'v': 62 + (i % 17) - 8},
      ],
    };

/// [n] daily points ending today at local noon — the shape `getChart` returns.
List<ChartPoint> _days(int n, double base, double amp) {
  final now = DateTime.now();
  return [
    for (var i = 0; i < n; i++)
      (
        t: DateTime(now.year, now.month, now.day - (n - 1 - i), 12)
                .millisecondsSinceEpoch ~/
            1000,
        v: base + ((i * 37) % 17) / 17 * amp - amp / 2,
      ),
  ];
}

/// A month of history and every overview row present.
/// The screens, by name. A builder rather than a widget so every pump gets a
/// fresh State.
final Map<String, Widget Function()> rootCases = {
  'today': () => HomeScreen(
        data: homeMeasured,
        hour: 9,
        night: _night(),
        sessions: [
          for (final (type, start, mins, strain) in const [
            ('weightlifting', 15 * 60 + 49, 65, 6.0),
            ('walking', 17 * 60 + 14, 31, 8.1),
            ('sauna', 17 * 60 + 52, 12, null),
          ])
            {
              'type': type,
              'start_ts': DateTime(2026, 8, 16, start ~/ 60, start % 60)
                      .millisecondsSinceEpoch ~/
                  1000,
              'end_ts': DateTime(2026, 8, 16, start ~/ 60, start % 60 + mins)
                      .millisecondsSinceEpoch ~/
                  1000,
              'duration_min': mins,
              'strain': strain,
            },
        ],
        charts: {
          'resting_hr': _days(24, 53, 6),
          'hrv': _days(24, 62, 18),
          'sleep': _days(24, 440, 60),
          'stress': _days(24, 32, 20),
          'resp_rate': _days(24, 14.2, 1.2),
          'steps': _days(24, 8400, 3000),
          'calories': _days(24, 1100, 400),
        },
      ),
  'health_monitor': () => const HealthMonitorScreen(),
  'trend_picker': () => TrendViewScreen(
      initial: 'resting_hr', loader: TrendLoader(null), debugPicking: true),
  'locus_age': () => LocusAgeScreen(loader: _AgeLoader(), today: '2026-08-16'),
  'today_first_week': () => const HomeScreen(data: homeFirstWeek, hour: 9),
  'readiness': () => const ReadinessDetail(
        data: ReadinessData(
          day: '2026-08-16',
          readiness: Metric(value: 72, confidence: .8, tier: _m),
          vitals: RecoveryVitals(
            week: [
              '2026-08-10', '2026-08-11', '2026-08-12', '2026-08-13',
              '2026-08-14', '2026-08-15', '2026-08-16',
            ],
            recovery: {
              '2026-08-10': 64, '2026-08-11': 81, '2026-08-12': 58,
              '2026-08-13': 69, '2026-08-14': 77, '2026-08-15': 66,
              '2026-08-16': 72,
            },
            hrv: {
              '2026-08-10': 58, '2026-08-11': 66, '2026-08-12': 54,
              '2026-08-13': 61, '2026-08-14': 65, '2026-08-15': 59,
              '2026-08-16': 63,
            },
            restingHr: {
              '2026-08-10': 54, '2026-08-11': 51, '2026-08-12': 55,
              '2026-08-13': 53, '2026-08-14': 52, '2026-08-15': 53,
              '2026-08-16': 52,
            },
            resp: {
              '2026-08-10': 14.4, '2026-08-11': 14.1, '2026-08-12': 14.6,
              '2026-08-13': 14.3, '2026-08-14': 14.2, '2026-08-15': 14.3,
              '2026-08-16': 14.2,
            },
            sleepPerf: {
              '2026-08-10': 88, '2026-08-11': 96, '2026-08-12': 81,
              '2026-08-13': 90, '2026-08-14': 93, '2026-08-15': 87,
              '2026-08-16': 94,
            },
          ),
        ),
      ),
  'sleep': () => SleepDetail(
        data: SleepData(
          day: '2026-08-16',
          days: const ['2026-08-16', '2026-08-15', '2026-08-14'],
          night: _night(),
          timeline: _timeline(),
          tstHistory: const [430, 465, 410, 452, 401, 470, 438],
          lastNeedMin: 443,
          consistency: 89,
          performance: 94,
          // The night's own heart rate, so Last Night's Sleep draws a curve.
          vitals: SleepVitals(heart: [
            for (final p in _timeline()['hr'] as List)
              (t: p['t'] as int, v: (p['v'] as num).toDouble()),
          ]),
        ),
      ),
  'breathing': () => const Center(
      child: BreathCircle(t: .7, label: 'Inhale')),
  // The live workout is a Scaffold of its own and Char in both themes.
  'live': () => LiveShell(
        quickStart.first,
        subtitle: 'Zone 4',
        result: (_) => throw StateError('a snapshot never finishes'),
        body: (c, e) => Column(children: [
          bigNum(P.of(c), '24:18', ''),
          const SizedBox(height: S.x5),
          const LiveHeart(LiveFeed(
            hr: 148,
            zone: 4,
            zoneMinutes: [6, 14, 22, 16, 4],
            hrCurve: [96, 112, 124, 131, 138, null, null, 141, 146, 149,
                144, 151, 148],
            bandConnected: true,
          )),
        ]),
      ),
  'live_strain': () => LiveMeasured(activityByName('Running')!,
      tab: 0,
      feed: () => LiveFeed(
          hr: 148,
          maxHr: 166,
          zone: 4,
          strain: 9.4,
          calories: 412,
          distanceKm: 4.82,
          zoneLowerBpm: [95, 114, 133, 152, 171],
          zoneMaxHr: 190,
          zoneMinutes: [6, 14, 22, 16, 4],
          hrCurve: [96, 112, 124, 131, 138, null, null, 141, 146, 149, 144, 151, 148],
          routeGeo: [(47.497, 19.040), (47.499, 19.043), (47.501, 19.042), (47.503, 19.046)],
          gpsActive: true,
          bandConnected: true,
        )),
  'live_heart': () => LiveMeasured(activityByName('Running')!,
      tab: 1,
      feed: () => LiveFeed(
          hr: 148,
          maxHr: 166,
          zone: 4,
          strain: 9.4,
          calories: 412,
          distanceKm: 4.82,
          zoneLowerBpm: [95, 114, 133, 152, 171],
          zoneMaxHr: 190,
          zoneMinutes: [6, 14, 22, 16, 4],
          hrCurve: [96, 112, 124, 131, 138, null, null, 141, 146, 149, 144, 151, 148],
          routeGeo: [(47.497, 19.040), (47.499, 19.043), (47.501, 19.042), (47.503, 19.046)],
          gpsActive: true,
          bandConnected: true,
        )),
  'live_map': () => LiveMeasured(activityByName('Running')!,
      tab: 2,
      feed: () => LiveFeed(
          hr: 148,
          maxHr: 166,
          zone: 4,
          strain: 9.4,
          calories: 412,
          distanceKm: 4.82,
          zoneLowerBpm: [95, 114, 133, 152, 171],
          zoneMaxHr: 190,
          zoneMinutes: [6, 14, 22, 16, 4],
          hrCurve: [96, 112, 124, 131, 138, null, null, 141, 146, 149, 144, 151, 148],
          routeGeo: [(47.497, 19.040), (47.499, 19.043), (47.501, 19.042), (47.503, 19.046)],
          gpsActive: true,
          bandConnected: true,
        )),
  // Onboarding: Char in both themes.
  'welcome': () => WelcomeView(onNew: () {}, onImport: () {}),
  'pick_band': () => DevicePickerView(
        query: TextEditingController(),
        title: 'Pick your band',
        subtitle: 'Wake it and hold it close to this phone.',
        scanning: true,
        onSkip: () {},
      ),
  'pairing': () => PairingView(phase: PairPhase.idle, onPair: () {}),
  'about_you': () => ProfileSetupView(onSave: (_) async {}),
  'heart_rate_settings': () => ChangeNotifierProvider<AppState>.value(
      value: _app, child: const HeartRateSettingsScreen()),
  'edit_profile': () => EditProfileView(
        initial: const {
          'name': 'Vince',
          'sex': 'm',
          'birth_date': '2008-08-19',
          'height_cm': 185.0,
          'weight_kg': 69.4,
        },
        onSave: (_) async {},
      ),
  'profile': () => MultiProvider(providers: [
        ChangeNotifierProvider<AppState>.value(value: _app),
        ChangeNotifierProvider<LocaleController>.value(
            value: LocaleController.seed(null)),
      ], child: const ProfileHome()),
};

/// A Locus Age that is unlocked, with every contributor present.
class _AgeLoader extends TrendLoader {
  _AgeLoader() : super(null);

  static const _parts = <String, WhoopAgePart>{
    'sleep_hours': (value: 7.88, target: 8, years: -.2),
    'consistency': (value: 85, target: 70, years: -2.4),
    'steps': (value: 9400, target: 8000, years: -.6),
    'zones_13': (value: 365, target: 150, years: -2.2),
    'zones_45': (value: 42, target: 30, years: -.9),
    'strength': (value: 64, target: 60, years: -.3),
    'resting_hr': (value: 52, target: 60, years: -1.1),
    'vo2max': (value: 51, target: 45, years: -1.5),
    'lean_mass': (value: 84, target: 82, years: -.2),
  };

  @override
  Future<WhoopAgeResult> whoopAge({String? asOf}) async => const WhoopAgeResult(
      whoopAge: 20.8, pace: 1.1, age: 30.2, parts: _parts, recent: _parts);
}
