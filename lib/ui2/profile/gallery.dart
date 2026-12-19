// The component gallery, and the one set of fixtures behind it.
//
// Two things live here, and the second is the reason for the first.
//
//   · [galleryCases] — every reusable component in lib/ui2, built once, with
//     a name. `test/ui2_component_sweep_test.dart` sweeps the same map, so
//     the screen on the phone and the sweep cannot describe two different
//     design systems.
//   · [GalleryScreen] — that map on a real device, at a real text scale.
//     Most layout bugs this project has shipped only show at a large text
//     scale, which a laptop at 1.0× never shows.
//
// The fixtures are deliberately the LONGEST realistic value for every slot,
// never the tidiest. Three shipped bugs — cards overflowing at 2.0×, a status
// row that fitted only the word "Connected", a greeting baked in the evening
// so the morning branch never rendered — were all invisible because the
// example was two characters long and the happy branch.
//
// Nothing here reads the database, the band or the repository: a gallery that
// needs data is a gallery nobody opens on a fresh install.

import '../components/update_dialog.dart' show ReleaseNotesView;
import '../community/community.dart' show CommunityAvatar, TeamBanner, TeamLogo;
import 'dart:convert';
import 'dart:math';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/day_label.dart';
import 'level_badge.dart';
import 'streak_flame.dart';
import '../../data/journal_fields.dart';
import '../../data/med_store.dart';
import '../../ai/nightly_sweep.dart' show SweepFinding;
import '../../compute/findings.dart';
import '../../models/metric.dart';
import '../../models/activity_suggestion.dart';
import '../screens/dash_tile.dart';
import '../screens/detected_activities.dart';
import '../activity/catalogue.dart';
import '../activity/day_strain.dart' show ActivityCard;
import '../activity/exercise_image.dart';
import '../activity/live.dart';
import '../activity/live_map.dart';
import '../screens/plus_menu.dart';
import '../screens/travel_plan_screen.dart' show TravelLink;
import '../screens/coach_a2ui_view.dart';
import '../screens/coach_ask.dart';
import '../../coach/coach_model_router.dart' show ModelPair;
import '../../coach/coach_files.dart' show CoachFileChip, CoachFileKind;
import '../screens/coach_history_sheet.dart';
import '../screens/coach_parts.dart';
import '../../coach/coach_sections.dart' show parseAiReply;
import '../screens/coach_workout.dart';
import '../../coach/coach_engine.dart' show CoachSessionMeta;
import '../../coach/workout_plan.dart';
import '../activity/poster.dart'
    show PosterCard, PosterFormat, PosterStatRow, kPosterMapH, kPosterMapW;
import '../activity/tiles.dart';
import 'alarm.dart' show AlarmCountdown;
import '../activity/share.dart' show ShareSheet, shareOrigin;
import '../activity/summary.dart';
import '../onboarding/welcome.dart'
    show ImportOutcome, ImportReport, OnboardingLink, OnboardingStep;
// Screens are deliberately not re-exported from the ui2 barrel (see the
// barrel test), so their components are imported by path.
import '../screens/screens.dart';
import '../screens/calibration.dart';
import '../screens/home/home_connect.dart' show ConnectDeviceCard;
import '../screens/health_tab.dart'
    show HealthMonitorCard, JournalCard, LocusAgeCard, StressCard;
import '../../compute/whoop_age.dart' show WhoopAgeResult;
import 'device_settings.dart' show BandArt;
import 'hc_connect.dart';
import 'hc_motion.dart';
import '../onboarding/what_to_expect.dart' show NightWheel;
import '../ui2.dart';
import '../../data/hormonal_store.dart' show LabTest;
import '../../data/lab_catalogue.dart' show kLabMarkersByKey;
import '../../data/lab_status.dart' show LabStatus;
import '../../hormonal/cycle_model.dart' show CyclePhase;
import '../hormonal/cycle_insights.dart' show PhaseBoxes, PhaseTolerances;
import '../hormonal/hi_kit.dart';
import '../hormonal/cycle_overlay.dart' show CyclePhaseStrip;
import '../hormonal/health_cards.dart'
    show HormonalCard, LabsArt, LabsCardBody, LabsEmptyCard, LabTickRing;
import 'achievement_badge.dart';
import 'achievement_rules.dart';
import 'achievements.dart'
    show AchievementTile, BadgeWithFigure, ProfileAchievements, RarityPyramid;
import '../hormonal/labs.dart'
    show
        LabMarkerCard,
        LabMarkerList,
        LabRangeBar,
        LabRing,
        LabStatusPill,
        LabSummaryHeader,
        LabTestRow;
import '../hormonal/pregnancy.dart' show HiDateWheel;import 'devices.dart';
import 'profile.dart';
import 'wearable_numbers.dart';
import '../../compute/energy_reserve.dart';
import '../../ai/food_jobs.dart' show FoodJob, FoodJobState;
import '../../coach/coach_config.dart' show CoachConfig;
import '../../data/nutrition_store.dart' show FoodEntry, FoodSource;
import '../nutrition/nutrition_cards.dart';
import '../screens/activity_window_chart.dart';
import '../screens/home/home_calibrating.dart';
import '../screens/home/home_get_started.dart' show PromptCard;
import '../screens/home/home_energy.dart';
import '../../compute/training_readiness.dart';
import '../screens/training_readiness_card.dart' show TrainingReadinessView;
import '../../compute/training_status.dart';
import '../screens/training_status_card.dart' show TrainingStatusView;
import '../screens/reports.dart' show ScoreRing;
import '../screens/home/card_pictures.dart';
import '../onboarding/setup_parts.dart';
import 'setup_guide.dart';
import 'import_hub.dart';
import '../screens/home/home_insights.dart';
import 'data_sources.dart';
import 'privacy_parts.dart' show PrivacyRow;
import '../screens/locus_age.dart' show LocusAgeTrends;
import '../../compute/stress_monitor.dart' show StressBaseline;
import '../../compute/inputs/source_order.dart' show SourceUse;
import 'settings_tree.dart'
    show DashedRule, DetectionPicture, InfoCard, SwitchHead;
import '../screens/home/home_hidden.dart';

/// A deterministic series — a gallery cannot depend on random data.
final _series =
    List<double>.generate(24, (i) => 52 + (i * 37 % 23) - (i % 5) * 2.0);

/// The four answers [trendOf] can give: a move clear of its own noise in
/// either direction, a move inside it, and a series too short to compare at
/// all. [_falling] is [_rising] backwards — without it no fixture in this
/// gallery ever produced `Trend.falling`, so the down arrow was the one glyph
/// in the trailing slot nobody could look at.
const _rising = <double?>[50, 51, 50, 52, 51, 53, 58, 59, 60];
const _falling = <double?>[60, 59, 58, 53, 51, 52, 50, 51, 50];
const _flat = <double?>[50, 51, 50, 51, 50, 51, 50, 51, 50];
const _tooShort = <double?>[50, 51, 50];

// ── the three rings, in the four states a ring has ──
//
// Fed as HomeData through the SAME mapping the screen uses, so a state the
// gallery shows is a state the screen can actually produce. Hand-built ring
// objects would drift from it the first time the mapping changed.

/// All three measured. Sleep has a computed need behind it, so its ring has a
/// denominator that is the user's own rather than the hardcoded 480.
const _ringsMeasured = HomeData(
  dayId: '2026-08-16',
  readiness: Metric(value: 72, confidence: .8, tier: MetricTier.high),
  drivers: [
    {'label': 'hrv'},
    {'label': 'rhr'},
    {'label': 'resp'},
  ],
  strain: Metric(value: 14.2, confidence: .6, tier: MetricTier.estimate),
  sleepMin: Metric(
      value: 465, unit: 'min', confidence: .8, tier: MetricTier.estimate),
  sleepNeedMin: Metric(
      value: 462, unit: 'min', confidence: .7, tier: MetricTier.estimate),
);

/// Recovery three nights into a fourteen-night baseline, and a real night with
/// nothing to measure it against.
const _ringsCalibrating = HomeData(
  dayId: '2026-08-16',
  readiness: Metric(note: 'need_baseline:have=3,need=14'),
  strain: Metric(value: 9.8, confidence: .6, tier: MetricTier.estimate),
  sleepMin: Metric(
      value: 401, unit: 'min', confidence: .8, tier: MetricTier.estimate),
);

/// Nothing measured, three different reasons: one the pipeline named, one it
/// named differently, and one nothing said anything about at all.
const _ringsAbsent = HomeData(
  dayId: '2026-08-16',
  readiness: Metric(note: 'need_input:name=nn_beats,have=0,need=1'),
  strain: Metric(note: 'need_input:name=today_activity'),
  sleepMin: Metric(),
);

/// The overnight block held over from an older night while strain describes
/// today — one sentence under the rings rather than a date under two of them.
const _ringsHeldOver = HomeData(
  dayId: '2026-08-16',
  heldOverNight: '2026-08-14',
  readiness: Metric(value: 41, confidence: .6, tier: MetricTier.estimate),
  strain: Metric(value: 3.1, confidence: .6, tier: MetricTier.estimate),
  sleepMin: Metric(
      value: 322, unit: 'min', confidence: .8, tier: MetricTier.estimate),
);

/// Newest first, the shape `availableDays()` returns. Today leads it so the
/// stepper's "Today" state can be photographed; the rest are FIXED dates,
/// because a case whose label is `DateTime.now()` changes tomorrow morning.
final _navDays = [
  todayLabel(),
  '2026-05-20',
  '2026-05-19',
  '2026-05-18',
  '2026-05-17',
];

const _night = <SleepStage>[
  ...[SleepStage.awake, SleepStage.light, SleepStage.light, SleepStage.deep],
  ...[SleepStage.deep, SleepStage.light, SleepStage.rem, SleepStage.light],
  ...[SleepStage.deep, SleepStage.light, SleepStage.rem, SleepStage.awake],
  ...[SleepStage.light, SleepStage.rem, SleepStage.light, SleepStage.awake],
];

/// Everything, in the order the gallery lists it.
Map<String, Widget> galleryCases() => {...componentCases(), ...extraCases()};

/// The components. Listed separately from [extraCases], the primitives and
/// painters, so the gallery screen can show them as their own scroll.
Map<String, Widget> componentCases() => {
      // ── token swatches — every token, in whichever theme is showing, ──
      // with the contrast each pairing actually measures. First, because
      // every component below is built out of these.
      ..._voltSystemCases(),
      ..._nutritionCases(),
      // The one number the whole app is judged by, and the picture the app
      // leaves someone else's phone. Both are photographed rather than merely
      // swept: they are the two components a regression would be noticed in
      // last and cost the most.
      'rings': const RingTrio(d: _ringsMeasured),
      // The two states that decide whether the trio is honest, in one picture:
      // recovery still filling its baseline (progress, not a bad score), and a
      // real duration with no computed need to draw it against.
      'rings_calibrating': const RingTrio(d: _ringsCalibrating),
      // All three empty. Each one says the absence in words where the number
      // goes and carries the PIPELINE'S reason on the row that opens the
      // screen which can say more — including the one absence nothing
      // explained, which says exactly that.
      'rings_absent': const RingTrio(d: _ringsAbsent),
      // The ONE card, both faces: the map as the background, and a photograph
      // as the background with the route dissolved into its corner.
      'share_card': _shareCard(photo: false),
      'share_card_photo': _shareCard(photo: true),
      // The other destination. Same hero, same stats, a different shape —
      // shot because a 9:16 card is where the column's arithmetic has the
      // most room to go wrong, not because it is a different design.
      'share_card_story': _shareCard(photo: false, format: PosterFormat.story),
      'signal': const SignalCard(
          LucideIcons.heartPulse, C.dialStrain, 'Resting heart rate', '52',
          unit: 'bpm', sub: '4 BELOW YOUR BASELINE'),
      // A REALISTIC value, not two characters. Every card below used to be
      // shot with '52' / '38 min' / '+6', and the 2.0x tier passed because of
      // it: with a duration or a thousands separator in the same slot, six
      // components overflowed at that scale.
      'progress': const ProgressCard(
          'Time asleep', '1h 38m', 'of 2h 00m', .63, C.dialStrain,
          icon: LucideIcons.footprints),
      'trend': TrendCard('Time asleep', '7h 42m', 'last night', '+38m',
          'vs 14-day baseline', _series, C.optimal,
          up: true),
      'insight': const InsightCard(
        'Your sleep debt cleared overnight',
        'Seven hours forty, the longest this week, and your heart rate '
            'settled forty minutes earlier than usual.',
        action: 'See the night',
      ),
      'action': const ActionCard('Charge the strap', '18% remaining',
          'Remind me', LucideIcons.batteryLow, C.strainDown),
      'status': const StatusCard(
        'No respiratory rate last night',
        'The strap was off your wrist between 01:10 and 06:40, so there was '
            'nothing to measure.',
        fix: 'How wear position affects this',
      ),
      'deep_dive': DeepDiveCard('Heart rate variability', '7h 42m', 'ms',
          'Open the full night', C.dialStrain,
          preview: SizedBox(
            height: 48,
            child: CustomPaint(
                size: Size.infinite, painter: LineChart(_series, C.dialStrain)),
          )),
      'metric_row': const Column(children: [
        // The trailing states, in order: good news up, bad news up, bad news
        // DOWN (the arrow that no fixture used to reach), a move inside its
        // own noise, and a series with no basis for a direction (which draws
        // nothing rather than a flat arrow that would read as a measured "no
        // change").
        MetricRow(LucideIcons.activity, C.optimal, 'HRV', '64',
            unit: 'ms', series: _rising, rising: Rising.good),
        MetricRow(LucideIcons.heart, C.dialStrain, 'Resting heart rate', '58',
            unit: 'bpm', series: _rising, rising: Rising.bad),
        MetricRow(LucideIcons.moon, C.dialSleep, 'Sleep efficiency', '84',
            unit: '%', series: _falling, rising: Rising.good),
        MetricRow(LucideIcons.thermometer, C.strainDown, 'Skin temperature', '+0.3',
            sub: 'RELATIVE TO BASELINE', unit: '°', series: _rising),
        MetricRow(LucideIcons.brain, C.dialStrain, 'Stress', '31',
            unit: '/100', series: _flat, rising: Rising.bad),
        MetricRow(LucideIcons.wind, C.stressLow, 'Respiratory rate', '14.2',
            unit: 'br/min', series: _tooShort),
        // A long name, a thousands-separated value and a word in the trailing
        // slot — 'ON TRACK' needs 92 pt at 1.0x and was clipped inside a fixed
        // 52 pt box before any scaling at all.
        MetricRow(LucideIcons.flame, C.strainDown, 'Active energy burned', '2,310',
            unit: 'kcal', status: 'ON TRACK'),
      ]),
      'inline_metrics': const InlineMetrics([
        ('ASLEEP', '7h 40m', C.dialStrain),
        ('EFFICIENCY', '91%', C.optimal),
        ('AWAKE', '22m', C.strainDown),
      ]),
      'recommendation': const Recommendation(
        'Keep it easy today',
        'HRV is six milliseconds below your baseline and resting heart rate '
            'is up three — the same pattern as the day before your last cold.',
        'See what changed',
      ),
      'goal_trajectory': const GoalTrajectory(
          'Weight', '78.4 kg', '75 kg', '0.3 kg per week', .62, C.stressLow),
      'info_sheet': const InfoSheetBody(
        'Sleep efficiency',
        'The share of your time in bed you were asleep. A few restless '
            'minutes are normal. 85% or more is generally good.',
        note: 'From your last 14 nights.',
      ),
      'consistency': const Consistency(
          18, 24, 'Nights with a full sleep record', C.dialStrain),
      'pill_row': const Wrap(spacing: S.x2, runSpacing: S.x2, children: [
        Pill('Estimated', C.recYellow, icon: LucideIcons.circleDashed),
        Pill('Relative', C.dialStrain),
      ]),
      'big_button': const Column(children: [
        BigButton('Start workout', icon: LucideIcons.play, color: C.dialStrain),
        SizedBox(height: S.x3),
        BigButton('Not now', color: C.dialStrain, soft: true),
      ]),
      // ── the signature components (DESIGN.md §10) ──
      // The four button forms and the icon-only circle, each with a real
      // label: the volt primary, the inverse pill, the coral destructive, and
      // the 56 pt round power button.
      'big_button_tones': Column(children: [
        BigButton('Connect your band', icon: LucideIcons.bluetooth,
            onTap: () {}),
        const SizedBox(height: S.x3),
        BigButton('Save the night', tone: ButtonTone.inverse, onTap: () {}),
        const SizedBox(height: S.x3),
        BigButton('Delete this workout', tone: ButtonTone.danger,
            onTap: () {}),
        const SizedBox(height: S.x3),
        BigButton('Sync now', icon: LucideIcons.power, round: true,
            onTap: () {}),
      ]),
      'text_action': Wrap(spacing: S.x4, runSpacing: S.x2, children: [
        TextAction('See the night', () {}, icon: LucideIcons.arrowRight),
        TextAction('Forget this band', () {}, tone: ButtonTone.danger),
      ]),
      'round_icon_buttons': Wrap(spacing: S.x3, children: [
        RoundIconButton(LucideIcons.arrowLeft, () {}, 'Back'),
        RoundIconButton(LucideIcons.share2, () {}, 'Share'),
        RoundIconButton(LucideIcons.settings, () {}, 'Settings',
            tone: ButtonTone.inverse),
        RoundIconButton(LucideIcons.x, () {}, 'Close',
            tone: ButtonTone.glass),
      ]),
      'numeral': const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Numeral('7h 28m', style: F.n64),
          SizedBox(height: S.x3),
          Numeral('84', unit: 'bpm', style: F.n48),
          SizedBox(height: S.x3),
          Numeral('1,174', unit: 'kcal'),
          SizedBox(height: S.x3),
          Numeral('14.8', unit: 'br/min', style: F.n17),
        ],
      ),
      'icon_chip': const Wrap(spacing: S.x2, children: [
        IconChip(LucideIcons.heartPulse, C.dialStrain),
        IconChip(LucideIcons.moon, C.dialSleep),
        IconChip(LucideIcons.circleHelp, C.slate, neutral: true),
      ]),
      'app_switch': Builder(builder: (c) => Column(children: [
            Row(children: [
              Expanded(
                  child: Text('Buzz for a high heart rate',
                      style: F.body.copyWith(color: P.of(c).ink))),
              AppSwitch(true, (_) {},
                  semanticLabel: 'Buzz for a high heart rate'),
            ]),
            Row(children: [
              Expanded(
                  child: Text('Share anonymous crash reports',
                      style: F.body.copyWith(color: P.of(c).ink))),
              AppSwitch(false, (_) {},
                  semanticLabel: 'Share anonymous crash reports'),
            ]),
          ])),
      'app_field': const Column(children: [
        AppField(label: 'Weight', hint: '78.4 kg'),
        SizedBox(height: S.x4),
        AppField(
            label: 'Resting heart rate',
            hint: '52',
            errorText: 'Type a number, like 52'),
      ]),
      // The sheet and the dialog, drawn in place rather than opened: the
      // sweep measures what they hold, at every text scale.
      'app_dropdown': AppDropdown(
          label: 'Where the model runs',
          options: const ['Google Gemini', 'Ollama', 'LM Studio'],
          index: 0,
          onChanged: (_) {}),
      'app_sheet': AppSheet(
        title: 'Log a nap',
        actions: [
          BigButton('Save the nap', onTap: () {}),
          BigButton('Cancel', soft: true, onTap: () {}),
        ],
        child: const AppField(label: 'How long', hint: '25 min'),
      ),
      'app_dialog': Material(
        type: MaterialType.transparency,
        child: AppDialog(
        title: 'Forget this band?',
        body: 'Its history stays on this phone. You can pair it again '
            'at any time.',
        destructive: 'Forget band',
        secondary: 'Cancel',
        onChoice: (_) {},
      )),
      // The parts every popup is built from: SheetFrame (ground, corners,
      // SheetHandle), SheetHeading, SheetTile (the chosen one white),
      // SheetButton and SheetActions (Cancel outlined, Confirm white).
      // SheetGround is the same ground for a sheet that lays out its own body.
      'sheet_parts': Material(
        type: MaterialType.transparency,
        child: SheetFrame(children: [
          const SheetHeading('Set your gender',
              body: 'Your gender sets the ranges your numbers are read against.'),
          const SizedBox(height: SH.toOptions),
          SheetTile('Woman', selected: false, onTap: () {}),
          const SizedBox(height: SH.optionGap),
          SheetTile('Man', selected: true, onTap: () {}),
          const SizedBox(height: SH.toButtons),
          SheetActions(cancel: 'Cancel', go: 'Confirm', onGo: () {}),
        ]),
      ),
      // The session popups: the ••• action sheet and the centred card.
      'icon_action_sheet': Material(
        type: MaterialType.transparency,
        child: IconActionSheet(actions: [
          (LucideIcons.x, 'Cancel set', () {}),
          (LucideIcons.trash2, 'Discard workout', () {}),
        ]),
      ),
      'card_dialog': CardDialog(
        title: 'Discard workout',
        body: 'You will lose all of your data from this session.',
        actions: [
          CardButton('Discard', onTap: () {}),
          CardButton('Cancel', outline: true, onTap: () {}),
        ],
      ),
      'sheet_ground': const Material(
        type: MaterialType.transparency,
        child: SheetGround(child: SizedBox(height: S.x16)),
      ),
      // The window switch and the window pager, as every paged chart
      // wears them.
      'range_segments': RangeSegments(const ['D', 'W', 'M', '6M'], 1, (_) {}),
      'window_pager':
          WindowPager('Oct 24 - Oct 30, 26', onEarlier: () {}, onLater: null),
      // Glass, as the tab bar draws it.
      'glass': Builder(builder: (c) => Glass(
            radius: R.rPill,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: S.x5, vertical: S.x3),
              child: Text('Home · Health · More',
                  style: F.body.copyWith(color: P.of(c).ink)),
            ),
          )),
      // The one aurora: the Total sleep hero's ground.
      'aurora_tile': Builder(builder: (c) => AuroraTile(
            hue: C.lavender,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Total sleep', style: F.cap.copyWith(color: P.of(c).ink)),
                const SizedBox(height: S.x2),
                Text('9h 03m', style: F.n64.copyWith(color: P.of(c).ink)),
              ],
            ),
          )),
      // The onboarding header: the step in capitals, the pips on the right.
      // Char, as every onboarding screen is.
      'onboarding_step': const OnboardingStep(2),
      'sub_tabs': SubTabs(
          const ['Today', 'Sleep', 'Recovery', 'Strain'], 1, (_) {},
          color: C.dialStrain),
      // The three states a metric screen's per-device filter draws: a
      // selectable pill with real coverage, a selectable pill with no data in
      // the visible range, and a non-selectable pill with a physical reason —
      // exercises the 3.1x/tap-floor sweep on the disabled path (M6 §7.2).
      'device_filter': DeviceFilter(
        options: const [
          (deviceId: '', label: 'Band', selectable: true, reason: null),
          (
            deviceId: 'ring-A1B2',
            label: 'Ring',
            selectable: true,
            reason: 'no data in this range',
          ),
          (
            deviceId: 'ble_hrs-0a1b2c',
            label: 'Chest strap',
            selectable: false,
            reason: 'no accelerometer',
          ),
        ],
        selected: null,
        onSelect: (_) {},
      ),
      'nav_bar': const NavBar('Last night', sub: 'MON 14 AUG'),
      // The way into Profile from every tab's header. No AppState here, so
      // it draws the plain glyph rather than an initial.
      'profile_avatar': const ProfileAvatar(),
      // The stepper every single-day screen wears. Shot mid-history, where
      // both arrows are live and the middle opens the calendar — the state a
      // user spends all their time in once there is more than a week on disk.
      'day_nav': DayNav(
          day: _navDays[2], days: _navDays, onDay: (_) {}),
      // The newest day: forward is dead, and the label reads Today rather than
      // a date. Both halves of that are the honesty — there is no day after
      // this one, and saying so beats a live arrow that does nothing.
      'day_nav_today': DayNav(
          day: _navDays.first, days: _navDays, onDay: (_) {}),
      'error_line': const ErrorLine('That did not work. Try again.'),
      'section': const Section('Recovery', StatusCard('Nothing yet today',
          'The first sync of the day has not landed.'),
          action: 'History'),
      ..._chartCases(),
      ..._coachFigureCases(),
      ..._coachPartCases(),
      ..._coachWorkoutCases(),
      ..._nutritionAndWellnessCases(),
    };

/// The coach's chat pieces, on the coach's own ground.
Map<String, Widget> _coachPartCases() => {
  // Setup's parts; the pages themselves are full-screen routes.
  'setup_next': SetupNext(label: 'NEXT', progress: .33, onTap: () {}),
  'setup_next_off': const SetupNext(label: 'NEXT', progress: .11),
  'setup_finish': SetupNext(label: 'FINISH', finish: true, onTap: () {}),
  'setup_label': const SetupLabel('Height'),
  'setup_field':
      SetupField(TextEditingController(text: 'Max'), label: 'First name'),
  'setup_choices': SetupChoices(const ['Female', 'Male'],
      chosen: 0, onChoose: (_) {}),
  'setup_segments': SetupSegments(const ['Imperial', 'Metric'],
      chosen: 0, onChoose: (_) {}),
  'setup_wheel': SetupWheels(
    height: S.x16 * 2,
    bands: const [(0, S.x16 * 2)],
    wheels: [
      SetupWheel(
          count: 12,
          initial: 1,
          width: S.x16 * 2,
          label: (i) => '${i + 1}',
          onChanged: (_) {}),
    ],
  ),
  'clap_picture': const ClapPicture(),
  'globe_picture': const GlobePicture(),
  'magnifier_picture': const MagnifierPicture(),
  'setup_search': SetupSearch(TextEditingController(), hint: 'Search countries'),
  'setup_list': SizedBox(
    height: S.x16 * 3,
    child: SetupList(const [('🇭🇺', 'Hungary'), ('🇦🇹', 'Austria')],
        chosen: 1, onChoose: (_) {}),
  ),
  'clipboard_picture': const ClipboardPicture(),
  'auto_model_row': const Padding(
    padding: EdgeInsets.all(S.x4),
    child: AutoModelRow(
        pair: ModelPair('gemini-3.5-flash-lite', 'gemini-3.5-flash'),
        selected: true,
        onTap: _noop),
  ),
  'coach_ask': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: CoachAskCard(
        question: 'Which stress do you mean: the Stress Monitor score or '
            'your overnight resting tension?',
        options: const ['Stress Monitor, today', 'Stress Monitor, yesterday'],
        onConfirm: (_) {},
        onOther: () {},
      ),
    ),
  ),
  'coach_file_chips': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: Wrap(spacing: S.x2, runSpacing: S.x2, children: [
        CoachFileChipView(
            file: const CoachFileChip(
                'Blood panel December 2026 final.pdf', 2400000, CoachFileKind.pdf),
            onRemove: () {}),
        const CoachFileChipView(
            file: CoachFileChip('training-log.xlsx', 14000, CoachFileKind.sheet)),
        const CoachFileChipView(
            file: CoachFileChip('notes.docx', 812, CoachFileKind.word)),
        const CoachFileChipView(
            file: CoachFileChip('scan.pdf', 90000, CoachFileKind.pdf,
                'no text')),
      ]),
    ),
  ),
  'coach_history': SizedBox(
    height: S.x16 * 7,
    child: CoachHistorySheet(
      now: DateTime(2026, 8, 4, 9),
      load: () async => [
        CoachSessionMeta('1', 'Why was my HRV so low',
            DateTime(2026, 8, 3, 12).millisecondsSinceEpoch, ''),
        CoachSessionMeta('2', 'Plan for a rest day tomorrow',
            DateTime(2026, 8, 2, 12).millisecondsSinceEpoch, ''),
      ],
      delete: (_) async {},
    ),
  ),
  'coach_thread': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CoachTag('Coach'),
        const SizedBox(height: S.x4),
        const CoachUserBubble('Why was my recovery low today?'),
        CoachAnswer(
          'Your HRV was **48 ms**, against your usual **61 ms**, and you '
          'slept **5:52**. Both point the same way.',
          onRegenerate: () {},
        ),
        CoachReplyChips(const ['Plan an easy day', 'Show my HRV'],
            onTap: (_) {}),
        const SizedBox(height: S.x3),
        Center(child: CoachScrollDown(onTap: () {})),
      ]),
    ),
  ),
  'coach_folds': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: CoachFolds(
        parseAiReply(
        '**Recovery is middling and sleep ran short, so keep today easy.**\n'
        'You slept **6h 34m** against a need of **7h 50m**. Strain is '
        'below your usual.\n\n'
        '## Recovery | 66%, HRV 48 ms\n'
        'HRV is **48 ms** against your usual **52 ms**.\n\n'
        '## Sleep | 6h 34m of 7h 50m\n'
        '**6h 34m** against a need of **7h 50m**, efficiency **91%**.\n\n'
        '## Tonight | 3 things to do\n'
        '- In bed by **22:45**\n- No caffeine after **14:00**\n'
        '- A light stretch before bed',
        ),
        style: F.body.copyWith(color: C.white.withValues(alpha: .74), height: 1.6),
      ),
    ),
  ),
  'coach_outlook': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(
          child: Text('DAILY OUTLOOK',
              style: F.caps.copyWith(
                  color: C.white,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.6)),
        ),
        const SizedBox(height: S.x5),
        CoachAnswer(
          'Hi Vince,\n\nHappy Wednesday! You slept **7:12**, close to your '
          'usual **7:20**, and recovery is **58%**, a moderate day.\n\n'
          'Yesterday you ran for **42 minutes**, mostly in zones 2 and 3, '
          'which supports better sleep.\n\n'
          'Key insights\n'
          '- Your HRV is **61 ms**, below your 30-day average of **68 ms**.\n'
          '- Resting heart rate is **52 bpm**, in line with your usual '
          '**51 bpm**.\n'
          '- Deep sleep came to **1:04**, a solid share of the night.\n\n'
          'Today\n'
          '- A 30-minute easy ride keeps you in your **9.0-12.5** target.',
          onRegenerate: () {},
        ),
      ]),
    ),
  ),
  'coach_card': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: CoachCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('A card the coach made',
              style: F.head.copyWith(color: C.white)),
          const SizedBox(height: S.x3),
          CoachGoButton('Commit', onTap: () {}),
          const SizedBox(height: S.x2),
          const CoachGoButton('Committed', done: true),
        ]),
      ),
    ),
  ),
  'coach_message_box': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: CoachMessageBox(
        child: Row(children: [
          Expanded(
              child: Text('Ask Locus anything',
                  style: F.body.copyWith(color: C.aiWordDim))),
          const SizedBox.square(
            dimension: S.tap,
            child: Icon(LucideIcons.arrowUp, size: I.md, color: C.white),
          ),
        ]),
      ),
    ),
  ),
};

const _galleryPlans = [
  WorkoutPlan(
      date: '2026-11-14',
      sport: 'Running',
      durationMin: 17,
      zoneMin: [0, 3, 9, 5, 0],
      strain: 10.1),
  WorkoutPlan(
      date: '2026-11-14',
      sport: 'Cycling',
      durationMin: 45,
      zoneMin: [5, 30, 10, 0, 0],
      strainWhy: 'a few nights of resting heart rate'),
];

Map<String, Widget> _coachWorkoutCases() => {
  'coach_workout_card': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: CoachWorkoutCard(_galleryPlans.first, onCommit: () {}),
    ),
  ),
  'coach_workout_options': CoachGround(
    child: Padding(
      padding: const EdgeInsets.all(S.x4),
      child: CoachWorkoutOptions(
        plans: _galleryPlans,
        committed: _galleryPlans.first,
        onCommit: (_) {},
        onAlternatives: () {},
      ),
    ),
  ),
  'today_plan_card': TodayPlanCard(_galleryPlans.first,
      onStart: () {}, onDrop: () {}),
  'plan_zones': const PlanZones([0, 3, 9, 5, 0], dark: false),
};

/// The AI coach's figures. The model authors these specs, so the cases that
/// matter are the loose ones: a series with a hole in it, a table wider than the
/// screen, and a figure type the app does not draw. All three are things a model
/// will send, and all three used to be a grey JSON block in the transcript.
Map<String, Widget> _coachFigureCases() => {
  'coach_fig_line': const CoachFigure(spec: {
    'type': 'line',
    'title': 'HRV, last two weeks',
    'unit': 'ms',
    'x_labels': ['1 Aug', '7 Aug', '14 Aug'],
    'series': [
      {
        'name': 'RMSSD',
        'values': [62, 58, null, 71, 66, 69, 74],
      },
    ],
    'baseline': {'value': 64, 'label': '30-day average'},
    'normal_range': {'min': 56, 'max': 72, 'label': 'Your usual range'},
    'markers': [
      {'x': '7 Aug', 'label': 'Long run'},
    ],
  }),
  'coach_fig_kpis': const CoachFigure(spec: {
    'type': 'kpi_grid',
    'title': 'Last night',
    'cards': [
      {'label': 'Time asleep', 'value': '7:12', 'unit': 'h'},
      {'label': 'Resting HR', 'value': '54', 'unit': 'bpm', 'baseline': 'usual 52–58'},
    ],
  }),
  'coach_fig_table': const CoachFigure(spec: {
    'type': 'table',
    'title': 'Sessions this week',
    'columns': ['Day', 'Type', 'Minutes', 'Strain', 'Avg HR'],
    'rows': [
      ['Mon', 'Run', '42', '11.4', '148 bpm'],
      ['Wed', 'Cycling', '75', '13.9', '139 bpm'],
      ['Thu', 'Strength', '55', '8.1', '121 bpm'],
      ['Sat', 'Walk', '', '4.6', '102 bpm'],
    ],
  }),
  'coach_a2ui_form': const A2uiSurfaceView(spec: {
    'type': 'a2ui',
    'surfaceId': 'rate',
    'components': [
      {'id': 'root', 'component': 'Column', 'children': ['t', 'feel', 'rpe', 'done', 'go']},
      {'id': 't', 'component': 'Text', 'text': 'How did the run feel?', 'variant': 'h3'},
      {
        'id': 'feel',
        'component': 'ChoicePicker',
        'value': {'@path': '/feel'},
        'options': [
          {'label': 'Easy', 'value': 'easy'},
          {'label': 'Right', 'value': 'right'},
          {'label': 'Too hard', 'value': 'hard'},
        ],
      },
      {'id': 'rpe', 'component': 'Slider', 'label': 'Effort', 'min': 1, 'max': 10, 'value': {'@path': '/rpe'}},
      {'id': 'done', 'component': 'CheckBox', 'label': 'Finished the whole plan', 'value': {'@path': '/done'}},
      {'id': 'go', 'component': 'Button', 'variant': 'primary', 'child': 'go_t', 'action': {'event': {'name': 'rate'}}},
      {'id': 'go_t', 'component': 'Text', 'text': 'Send to coach'},
    ],
    'dataModel': {'feel': 'right', 'rpe': 6, 'done': true},
  }),
  'coach_fig_unsupported': const CoachFigure(spec: {
    'type': 'sankey',
    'title': 'Where my day went',
  }),
};

/// Charts, framed. Every one of these is captured with the thing that was
/// missing before: a unit in the header, numbers on the y axis, labels under
/// the x axis, a key for every colour — and, for the empty case, an honest
/// sentence where the axis would have been.
Map<String, Widget> _chartCases() {
  // 40…80 bpm, deterministic.
  final rhr = List<double>.generate(30, (i) => 52 + (i * 13 % 17) - (i % 4) * 1.0);
  final minutes = List<double>.generate(7, (i) => 380 + (i * 47 % 90).toDouble());
  // A `Builder`, because a painter's palette is now solved against the surface
  // it lands on — the same case has to draw different ink in the two themes,
  // and this map is built once and shot in both.
  return {
    'chart_line': Builder(builder: (c) {
      final p = P.of(c);
      return Surface(
        child: ChartFrame(
          title: 'Resting heart rate',
          unit: 'bpm',
          yAxis: AxisSpec.of(rhr, floor: 40),
          xLabels: const ['30 Jul', '14 Aug', 'Today'],
          footnote: 'Your usual range is 52–64 bpm.',
          series: rhr,
          child: CustomPaint(
            size: Size.infinite,
            painter: LineChart(rhr, p.on(C.dialStrain),
                axis: AxisSpec.of(rhr, floor: 40), dots: true),
          ),
        ),
      );
    }),
    // The same chart with a release boundary on it. `getChart` has carried
    // `algo_breaks` all along and no screen read it, so a trend drew straight
    // through the day the numbers either side stopped being comparable.
    'chart_line_algo_break': Builder(builder: (c) {
      final p = P.of(c);
      return Surface(
        child: ChartFrame(
          title: 'Recovery',
          unit: 'score',
          yAxis: AxisSpec.of(rhr, floor: 40),
          xLabels: const ['30 Jul', '14 Aug', 'Today'],
          xMarks: const [.55],
          footnote: 'The dotted line is a change in how these days were '
              'computed. Readings either side of it came from different '
              'versions.',
          series: rhr,
          child: CustomPaint(
            size: Size.infinite,
            painter: LineChart(rhr, p.on(C.optimal),
                axis: AxisSpec.of(rhr, floor: 40), dots: true),
          ),
        ),
      );
    }),
    'chart_bars': Builder(builder: (c) {
      final p = P.of(c);
      return Surface(
        child: ChartFrame(
          title: 'Time asleep',
          unit: 'per night',
          height: 110,
          yAxis: AxisSpec.of(minutes, floor: 0, format: axisHm, step: 120),
          xLabels: const ['Mon', 'Thu', 'Sun'],
          series: minutes,
          child: CustomPaint(
            size: Size.infinite,
            painter: Bars(minutes, p.on(C.dialStrain),
                axis: AxisSpec.of(minutes, floor: 0, format: axisHm, step: 120)),
          ),
        ),
      );
    }),
    'chart_hypnogram': Builder(builder: (c) {
      final p = P.of(c);
      return Surface(
        child: ChartFrame(
          title: 'Last night',
          unit: 'sleep stages',
          height: 96,
          xLabels: const ['23:10', '03:00', '06:40'],
          legend: Hypnogram.legend(p),
          footnote: 'Deep sleep is inferred from heart-rate flatness.',
          child: CustomPaint(size: Size.infinite, painter: Hypnogram(_night, p)),
        ),
      );
    }),
    'chart_zones': Builder(builder: (c) {
      return const Surface(
        child: ZoneRows([7, 14, 11, 6, 2],
            lowerBpm: [95, 114, 133, 152, 171],
            title: 'Time in heart-rate zones'),
      );
    }),
    'glyphs': const Surface(
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        Glyph.group(size: 32, color: C.white),
        Glyph.groupSearch(size: 32, color: C.white),
        Glyph.fileSearch(size: 32, color: C.white),
      ]),
    ),
    'setup_guide': SetupGuideCard(kSetupGuides['oura']!),
    'route_choice': RouteChoice(
        app: 'Oura', chosen: DeviceRoute.healthConnect, onChoose: (_) {}),
    'hc_connect': const HcConnectCard('com.ouraring.oura'),
    'hc_setup_motion':
        const HcSetupMotion(app: 'Oura', device: DeviceKind.ring),
    'hc_setup_frame': const HcSetupFrame(app: 'Oura', t: .5),
    'release_notes': const ReleaseNotesView(
        'Faster coach, new labs card\n\n'
        '1. Faster answers: the coach thinks less before replying.\n'
        '2. **Labs** card on the Health tab with a ring of every biomarker.'),
    'import_hub': SizedBox(
      height: 560,
      child: ImportHubView(
        now: DateTime(2026, 11, 25, 12),
        sources: [
          ImportSourceState(
            icon: LucideIcons.heartPulse,
            name: 'Health Connect',
            brings: 'Workouts, sleep, steps and heart rate from the last 30 days.',
            stored: 'Stored: 12 workouts · 29 nights · 30 days of steps and heart rate',
            last: DateTime(2026, 11, 25, 9, 40),
            result: 'Brought in 2 workouts, 1 night.',
            actions: [(label: 'Refresh', onTap: () {}, soft: false)],
          ),
          ImportSourceState(
            icon: LucideIcons.activity,
            name: 'Strava',
            brings: 'Your activities from the last 90 days.',
            actions: [
              (label: 'Refresh', onTap: () {}, soft: false),
              (label: 'Sign out', onTap: () {}, soft: true),
            ],
          ),
        ],
      ),
    ),
    'insight_unlocked': InsightUnlockedCard(
      titles: const ['Alcohol', 'Late caffeine', 'Reading in bed', 'Cold shower'],
      onOpen: () {},
      onDismiss: () {},
    ),
    'data_sources': const SizedBox(
      height: 900,
      child: DataSourcesView(lists: {
        SourceUse.sleep: [
          (id: '', label: 'WHOOP', icon: DeviceGlyph.band, on: true),
          (id: 'w1', label: 'Galaxy Watch', icon: DeviceGlyph.watch, on: true),
        ],
        SourceUse.workout: [
          (id: 'h1', label: 'Polar H10', icon: DeviceGlyph.strap, on: true),
          (id: 'w1', label: 'Galaxy Watch', icon: DeviceGlyph.watch, on: true),
          (id: '', label: 'WHOOP', icon: DeviceGlyph.band, on: true),
        ],
        SourceUse.day: [
          (id: '', label: 'WHOOP', icon: DeviceGlyph.band, on: true),
          (id: 'w1', label: 'Galaxy Watch', icon: DeviceGlyph.watch, on: true),
        ],
      }, devices: [
        (id: 'w1', label: 'Galaxy Watch', icon: DeviceGlyph.watch, on: true),
        (id: 'h1', label: 'Polar H10', icon: DeviceGlyph.strap, on: true),
      ]),
    ),
    'zone_knob_bar': const Surface(
      child: ZoneKnobBar(hr: 141, lowerBpm: [95, 114, 133, 152, 171], maxHr: 190),
    ),
    'live_map': const SizedBox(
      height: 180,
      child: LiveMap(route: [(47.497, 19.040), (47.499, 19.043), (47.501, 19.042)]),
    ),
    'chart_empty': const Surface(
      child: ChartFrame(
        title: 'Respiratory rate',
        unit: 'breaths/min',
        yAxis: AxisSpec(min: 10, max: 20, format: axisInt),
        xLabels: ['Mon', 'Sun'],
        empty: NoData(message: 'No nights recorded this week'),
        child: SizedBox.shrink(),
      ),
    ),
  };
}

/// Nutrition and Wellness. Every one of these is a widget the screens compose
/// from, captured with the state that is easiest to get wrong: a day whose
/// energy is a floor rather than a total, an occasion with no numbers, a dose
/// that has not come due yet.
Map<String, Widget> _nutritionAndWellnessCases() {
  return {
    // A month of daily stress with two unscored days and today still running,
    // so the dashed average leaves today out.
    'stress_trend': StressTrendCard(
      day: '2026-11-05',
      today: '2026-11-05',
      data: {
        for (var i = 0; i < 30; i++)
          if (i != 6 && i != 19)
            dayLabelOf(DateTime(2026, 10, 7 + i)): .6 + (i * 37 % 17) / 10,
      },
    ),
    // Home's sync bar in each of its three states.
    'home_sync_bar': const Column(children: [
      HomeSyncBar(state: SyncBarState.catchingUp, syncedTo: '10:18 AM'),
      SizedBox(height: S.x3),
      HomeSyncBar(state: SyncBarState.caughtUp, syncedTo: '5:09 PM'),
      SizedBox(height: S.x3),
      HomeSyncBar(state: SyncBarState.behind, syncedTo: 'Mon 9:40 PM'),
    ]),
    // Home's banner: the bar while catching up (Caught up only shows for a
    // moment after a catch-up, so its resting state is nothing).
    'onboarding_link': OnboardingLink('Skip for now', onTap: () {}),
    'home_sync_banner': const HomeSyncBanner(
        state: SyncBarState.catchingUp, syncedTo: '10:18 AM'),
    // A report's ring at the size it has on a phone, and Best Day's.
    'score_ring': Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      ScoreRing(
          size: S.x16 + S.x8 + S.x1,
          frac: .74,
          color: recoveryColor(74),
          value: '74',
          unit: '%'),
      const ScoreRing(
          size: S.x16, frac: .71, color: C.dialStrain, value: '14.9'),
    ]),
    // One factor low, so the sentence names it.
    'training_readiness': const TrainingReadinessView(TrainingReadiness(
      score: 68,
      recoveryHours: 9.5,
      // 52 of 100 is a ratio of 1.64: (2.0 - 1.64) / .7.
      loadRatio: 1.64,
      factors: {
        ReadinessFactor.recoveryTime: 80,
        ReadinessFactor.sleep: 87,
        ReadinessFactor.recovery: 74,
        ReadinessFactor.hrv: 100,
        ReadinessFactor.load: 52,
        ReadinessFactor.sleepHistory: 85,
        ReadinessFactor.stressHistory: 100,
      },
    )),
    // Home's two monitor tiles with a reading in each: all in range, and a
    // medium stress at 8:21 in the morning. Then one out of range and a high.
    'home_monitors': HomeMonitors(
      health: (inside: 4, total: 4),
      stress: StressMonitorData(
        day: '2026-08-16',
        scores: [for (var i = 0; i <= 501; i++) i < 420 ? null : 1.2],
        baseline: _stressBase,
      ),
      onHealth: () {},
      onStress: () {},
    ),
    'home_monitors_alert': HomeMonitors(
      health: (inside: 3, total: 5),
      stress: StressMonitorData(
        day: '2026-08-16',
        scores: [for (var i = 0; i <= 1094; i++) i < 420 ? null : 2.6],
        baseline: _stressBase,
      ),
      onHealth: () {},
      onStress: () {},
    ),
    // The Health tab's four cards: a younger age slowing down, four vitals
    // in range, a quiet stress day under a typical one, and a week of logs.
    'health_locus_age': const LocusAgeCard(
      now: WhoopAgeResult(whoopAge: 29.7, age: 32.3, pace: .8),
      lastWeek: WhoopAgeResult(whoopAge: 29.9, age: 32.3, pace: 1.0),
    ),
    'health_locus_age_locked': const LocusAgeCard(),
    'health_monitor_card': const HealthMonitorCard(vitals: [
      (key: 'resp_rate', short: 'RESP', present: true, side: Side.inside),
      (key: 'spo2', short: 'SPO₂', present: true, side: Side.inside),
      (key: 'resting_hr', short: 'RHR', present: true, side: Side.above),
      (key: 'hrv', short: 'HRV', present: true, side: Side.inside),
      (key: 'skin_temp', short: 'TEMP', present: false, side: null),
    ]),
    'health_stress_card': StressCard(
      data: StressMonitorData(
        day: '2026-08-16',
        scores: [for (var i = 0; i <= 1094; i++) i < 420 ? null : 1 + (i % 50) / 40],
        baseline: _stressBase,
        minutes: (low: 400, medium: 250, high: 24),
        typical: (low: 380, medium: 260, high: 41),
      ),
    ),
    'health_journal_card': const JournalCard(week: [3, 5, 0, 4, 6, 2, 4]),
    'health_heart_rate': const HealthHeartRate(previewBpm: 81),
    'band_art': const SizedBox(height: S.x16 * 2, child: BandArt()),
    'training_status': const TrainingStatusView(TrainingStatusResult(
        status: TrainingStatus.productive, ratio: 1.18, hrvZ: .4, days: 28)),
    // Load up and HRV under its range: the sentence names both.
    'training_status_strained': const TrainingStatusView(TrainingStatusResult(
        status: TrainingStatus.overreaching, ratio: 1.22, hrvZ: -1.6, days: 26)),
    'energy_reserve': EnergyReserveCard(
      midnight: 1786665600,
      data: EnergyReserve(
        level: 48,
        wokeLevel: 79,
        wokeTs: 1786665600 + 6 * 3600,
        charged: 38,
        drained: 46,
        points: [
          (1786665600, 41),
          (1786665600 + 6 * 3600, 79),
          (1786665600 + 12 * 3600, 60),
          (1786665600 + 17 * 3600, 48),
        ],
        activities: [EnergyEvent(1786665600 + 12 * 3600, -20)],
        restRate: -.045,
      ),
      sleep: [(1786665600, 1786665600 + 6 * 3600)],
    ),
    // `.preview`, because the gallery has no band and no Provider. The numbers
    // are a fixture and are shaped like one — a resting wobble, not a workout.
    'live_hr_card': const LiveHrCard.preview(hr: 68, trace: [
      64, 65, 65, 66, 67, 66, 65, 66, 68, 69, 70, 69, 68, 67, 66, 66, 67, 68,
      69, 68, 67, 67, 68, 69, 70, 71, 70, 69, 68, 68,
    ]),
    // The journal is always char; its rows are veils of white, so they are
    // shown on the page's own foot colour.
    'journal_rows': ColoredBox(
            color: JC.foot,
            child: Padding(
                padding: const EdgeInsets.all(S.x4),
                child: Column(children: [
                  JournalSectionLabel('BEHAVIORS'),
                  const SizedBox(height: S.x3),
                  JournalYesNoRow(
                      question: 'Ate within two hours of bed?',
                      value: true,
                      onChanged: (_) {}),
                  const SizedBox(height: JC.rowGap),
                  JournalYesNoRow(
                      question: 'Spent time outdoors?',
                      value: null,
                      onChanged: (_) {}),
                  const SizedBox(height: JC.rowGap),
                  JournalRatingRow(
                      question: 'How was your mood?',
                      value: 4,
                      onChanged: (_) {}),
                  const SizedBox(height: JC.rowGap),
                  JournalAmountRow(
                      question: 'How much caffeine did you have?',
                      spec: kJournalFieldsByKey['caffeine_mg']!,
                      value: 150,
                      atMin: 14 * 60 + 30,
                      onChanged: (_) {},
                      onTime: () {}),
                  const SizedBox(height: JC.rowGap),
                  JournalAmountRow(
                      question: 'How much water did you drink?',
                      spec: kJournalFieldsByKey['water_ml']!,
                      value: null,
                      onChanged: (_) {}),
                  const SizedBox(height: S.x4),
                  Row(children: [
                    for (final (d, n, on, logged) in [
                      ('Thu', '5', false, true),
                      ('Fri', '6', false, false),
                      ('Sat', '7', true, false),
                    ]) ...[
                      JournalDayPill(
                          weekday: d, date: n, chosen: on, logged: logged),
                      const SizedBox(width: JC.pillGap),
                    ],
                  ]),
                  const SizedBox(height: S.x4),
                  const JournalPillButton(label: 'DONE', onTap: null),
                ]))),
    'behavior_pick_rows': ColoredBox(
            color: JC.foot,
            child: Padding(
                padding: const EdgeInsets.all(S.x4),
                child: Column(children: [
                  BehaviorPickRow(
                      name: 'Write your own',
                      question: 'Add a question of your own',
                      selected: false,
                      adds: true,
                      onTap: () {}),
                  BehaviorPickRow(
                      name: 'Outdoor Time',
                      question: 'Spent time outdoors?',
                      selected: true,
                      onTap: () {}),
                  BehaviorPickRow(
                      name: 'Air Travel',
                      question: 'Traveled on a plane?',
                      selected: false,
                      onTap: () {}),
                ]))),    'text_field': OsTextField(
        controller: TextEditingController(text: 'Slept badly, big lunch.'),
        label: 'Anything else',
        lines: 3),
    'breath_circle': const BreathCircle(t: .7, label: 'Inhale'),
    'driver_row': const Surface(
        pad: EdgeInsets.symmetric(horizontal: S.x4),
        child: Column(children: [
          DriverRow(
              label: 'HRV above your baseline',
              detail: '68 ms against a 14-night mean of 61'),
          DriverRow(
              label: 'Slept 52 minutes short', detail: '7h 08m against 8h 00m'),
        ])),
    'med_row': Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Column(children: [
          for (final s in _medSlots) MedRow(slot: s),
        ])),
  };
}

// ══════════════════ a finished session ══════════════════

/// One completed activity, carrying enough of everything that every share
/// style has something to draw: a route, splits, a heart-rate curve WITH a
/// dropout in it, and elevation.
final _finished = ActivityResult(
  const Activity('Trail running', LucideIcons.mountain, C.optimal,
      Track.distance, 10.5,
      gps: true),
  // Fixed, never `DateTime.now()` — a gallery case must not move.
  start: DateTime(2026, 8, 13, 18, 20),
  // `Motion.tick * seconds` rather than a literal: theme.dart is the only
  // file allowed to spell a Duration, and this is one second times N.
  duration: Motion.tick * 3734,
  avgHr: 148,
  maxHr: 176,
  calories: 812,
  strain: 14.6,
  hr: [
    for (var i = 0; i < 62; i++)
      i > 28 && i < 34 ? null : 132 + (i * 19 % 31) * 1.0,
  ],
  zoneMinutes: const [6, 14, 22, 16, 4],
  route: _route,
  routePace: [for (var i = 0; i < _route.length; i++) (i % 20) / 20],
  distanceKm: 12.42,
  elevationM: _metres,
  gainM: 318,
  lossM: 302,
  splits: const [
    KmSplit(1, 302, avgHr: 141),
    KmSplit(2, 288, avgHr: 149),
    KmSplit(3, 331, avgHr: 152),
  ],
);

/// The card with a photo behind it, and the card without.
///
/// These are the two faces of the ONE card — there are no styles any more.
/// Without a photo the basemap is the background; with one the photograph is,
/// and the route dissolves into the corner. Neither case here has a mosaic
/// (see the note on 'poster'), so what these shoot is the no-basemap face of
/// both, which is also what a user with no signal gets.
Widget _shareCard({required bool photo, PosterFormat format = PosterFormat.post}) =>
    PosterCard(_finished, photo: photo ? _flatPhoto : null, format: format);

/// A four-pixel slab of colour, standing in for the user's photograph.
///
/// Embedded rather than an asset because a fixture must not depend on a file
/// somebody can move, and generated rather than fetched because a gallery
/// that needs the network is a gallery that fails on a plane. What the photo
/// case has to show is the LAYOUT — the scrim over a real background and the
/// route dissolving into the corner — and a flat slab shows both.
final _flatPhoto = MemoryImage(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAEElEQVR4nGNIyGuAIwbiOAAd'
    'EhTheEnmewAAAABJRU5ErkJggg=='));

/// A session that measured nothing but its own length — the grid prints the
/// one stat it has rather than a row of blanks, and the hero falls back to
/// the clock.
final _bare = ActivityResult(
  activityByName('Meditation')!,
  start: DateTime(2026, 8, 13, 22, 5),
  duration: Motion.tick * 900,
);

const _medDef = MedDef(
    key: 'custom_d',
    label: 'Vitamin D',
    doseValue: 2000,
    doseUnit: 'IU',
    schedule: [MedSchedule(480, [1, 2, 3, 4, 5, 6, 7])]);

/// Taken, missed and not-yet-due, side by side — the third is the one that
/// must never read as a failure.
const _medSlots = <MedSlot>[
  MedSlot(def: _medDef, date: '2026-08-14', slotMin: 480, state: DoseState.taken),
  MedSlot(
      def: MedDef(key: 'custom_m', label: 'Magnesium', doseValue: 300, doseUnit: 'mg'),
      date: '2026-08-14',
      slotMin: 780,
      state: DoseState.missed),
  MedSlot(
      def: MedDef(key: 'custom_z', label: 'Zinc'),
      date: '2026-08-14',
      slotMin: 1260,
      state: DoseState.upcoming),
];

// ══════════════════ the rest of the vocabulary ══════════════════
//
// The primitives and the painters. Swept for overflow and for the 44 pt
// minimum at every text tier by `ui2_component_sweep_test.dart`, like the
// components above.

/// An out-and-back loop, normalised 0…1 in both axes — the projection is the
/// caller's job, and here the caller is a fixture.
final _route = [
  for (var i = 0; i < 90; i++)
    Offset(.5 + .38 * cos(i / 90 * 2 * pi),
        .5 + .30 * sin(i / 90 * 2 * pi) * (1 - i / 260)),
];

// A climb and a descent with a rough surface on it, not noise: an elevation
// profile shaped like white noise is a reference picture nobody can tell a
// broken painter from.
final _metres = List<double>.generate(
    120, (i) => 180 + 240 * sin(i / 120 * pi) + (i % 7) * 3.0);

Map<String, Widget> extraCases() => {
      // The edge treatment that tells a horizontal row it continues. Swept
      // rather than photographed because the state worth seeing is the one a
      // still cannot hold: it is ABSENT when the content fits, present when it
      // does not, and gone again at the end of the scroll. Both halves are
      // asserted in ui2_scroll_hint_test.
      'scroll_hint': Builder(
        builder: (c) => SizedBox(
          height: MediaQuery.textScalerOf(c).scale(S.tap),
          child: ScrollHint(
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: const [
                Pill('Mind', C.stressLow),
                SizedBox(width: S.x2),
                Pill('Recovery', C.stressLow),
                SizedBox(width: S.x2),
                Pill('Habits', C.stressLow),
                SizedBox(width: S.x2),
                Pill('Medication', C.stressLow),
                SizedBox(width: S.x2),
                Pill('Cycle', C.stressLow),
              ],
            ),
          ),
        ),
      ),
      // WHAT CHARGED AND DRAINED YOU, taken apart. The interesting cases are
      // the ones a screenshot cannot show: a driver that moved but stayed inside its own spread, and
      // one that could not be used at all. Both have to render as neither
      // helping nor holding you back — a row under "what helped" reading
      // `+0.0` is a small lie, and skin temperature is a raw ADC so its
      // NUMBERS are suppressed as well as its chart.
      'driver_breakdown': DriverBreakdown(driverFacts(
        breakdown: const [
          {
            'label': 'hrv',
            'used': true,
            'weight': 0.40,
            'weighted_contribution': -6.2,
            'past_mdc': true,
          },
          {
            'label': 'rhr',
            'used': true,
            'weight': 0.30,
            'weighted_contribution': 3.1,
            'past_mdc': false,
          },
          {
            'label': 'resp',
            'used': false,
            'weight': 0.15,
            'note': 'need_baseline:have=2,need=7',
          },
          {
            'label': 'temp',
            'used': true,
            'weight': 0.15,
            'weighted_contribution': -1.4,
            'past_mdc': true,
          },
        ],
        baselines: const {
          'hrv': {
            'value': 41.2,
            'baseline': 58.4,
            'spread': 6.1,
            'delta': -17.2,
            'mdc_multiples': -2.3,
          },
          'resting_hr': {
            'value': 54.0,
            'baseline': 56.8,
            'spread': 2.2,
            'delta': -2.8,
            'mdc_multiples': -0.7,
          },
          // Deliberately present and deliberately not printed — see
          // DriverFacts.numeric.
          'skin_temp': {
            'value': 32411.0,
            'baseline': 32380.0,
            'spread': 12.0,
            'delta': 31.0,
            'mdc_multiples': 1.9,
          },
        },
      )),
      // Swept rather than photographed: it is the measured trio plus one
      // sentence. Two of the three rings are last night's and the third is
      // today's, and the morning before the first sync is not a rare case.
      'rings_held_over': const RingTrio(d: _ringsHeldOver),
      // THE ABSENCE THAT KNOWS WHY. `wearGapWhy` reads the day's off-wrist
      // stretches — written on every derive, read by nothing until now — and
      // hands the card the reason as a measurement. Both rankings, because the
      // rule is the whole feature: a sentence the screen made up is REPLACED
      // by the one that was measured, and a reason the pipeline gave keeps its
      // place with the gap added after it.
      'status_wear_gap': StatusCard.forMetric('No sleep', Metric.empty,
          why: 'No sleep period long enough to score was recorded.',
          gap: 'Your band was off your wrist 11:20 PM – 2:14 AM.')!,
      // The three nap states, which are three different answers and must not
      // read as one: a day with naps, a judged day that had none (a MEASURED
      // zero, so it says None rather than a dash), and a day nothing could be
      // said about at all.
      'activity_proposal_nap': ActivityProposalCard(
        suggestion: ActivitySuggestion(id: 'nap-fixture', kind: ActivityKind.nap,
          startTs: 1787157000, endTs: 1787160600, revision: 0,
          status: ActivityReviewStatus.pending, details: const {}),
        hr: _galleryHr,
        highlighted: true, onConfirm: (a, b) {}, onEdit: () {}, onDiscard: () {}),
      // The window editor's chart: a night drawn on its heart rate.
      'window_chart': SizedBox(
        height: S.x16 * 2,
        child: WindowChart(
          hr: [
            for (var t = 1787130000; t < 1787166000; t += 300)
              (t: t, v: 50.0 + 25 * ((t ~/ 300) % 7) / 7),
          ],
          from: 1787130000,
          span: 36000,
          start: 1787140000,
          end: 1787160000,
          kind: WindowKind.sleep,
        ),
      ),
      // Home's day pager, and the same over a detail screen.
      'day_pager': DayPager(
          day: '2026-08-15',
          today: '2026-08-16',
          days: const ['2026-08-16', '2026-08-15', '2026-08-14'],
          onDay: (_) {},
          onCalendar: () {}),
      'detail_day_pager': DetailDayPager(
          day: '2026-08-15',
          days: const ['2026-08-16', '2026-08-15', '2026-08-14'],
          onDay: (_) {}),
      'nap_row': const MetricRow(LucideIcons.sun, C.dialSleep, 'Daytime sleep',
          '1h 12m',
          sub: '2 naps · Sunday, 16 August'),
      'nap_row_none': const MetricRow(
          LucideIcons.sun, C.dialSleep, 'Daytime sleep', 'None',
          sub: 'None detected · Sunday, 16 August'),
      'nap_unjudged': const StatusCard(
        'No nap reading for Sunday, 16 August',
        'Naps come off the same 1 Hz recording the rest of the day does, and '
            'this day does not have enough of it.',
        icon: LucideIcons.sun,
      ),
      // A health watch in the log. Two accents across six detectors, not six:
      // a colour per detector reads as a severity scale nobody calibrated.
      'finding_row': const FindingRow(Finding(FindingKind.illness, '2026-08-16')),
      'finding_row_plain':
          const FindingRow(Finding(FindingKind.rhrShift, '2026-08-16', risen: true)),
      'status_wear_gap_after_pipeline': StatusCard.forMetric(
        'No respiratory rate',
        const Metric(note: 'need_input:name=nn_beats,have=12,need=20'),
        gap: 'Your band was off your wrist 11:20 PM – 2:14 AM.',
      )!,

      'surface': Builder(
        builder: (c) => Surface(
          child: Text(
            'The base card. Elevation, not outline — and the only surface a '
            'component may sit on.',
            style: F.body.copyWith(color: P.of(c).ink),
          ),
        ),
      ),
      'pressable': Builder(
        builder: (c) => Pressable(
          onTap: () {},
          semanticLabel: 'Open the full night',
          child: Text('OPEN THE FULL NIGHT',
              style: F.caps.copyWith(color: P.of(c).ink)),
        ),
      ),
      'screen_title': const ScreenTitle('Sleep and recovery',
          trailing: Pill('Estimated', C.recYellow)),
      // Static on purpose: the gallery shows the control, and its position is
      // a fixture like every other value here.
      'scrubber': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Last night',
            unit: 'sleep stages',
            height: 96,
            xLabels: const ['23:10', '03:00', '06:40'],
            legend: Hypnogram.legend(p),
            child: Scrubber(
              value: .42,
              onChanged: (_) {},
              label: 'Hypnogram',
              describe: (_) => '03:12, light sleep',
              child:
                  CustomPaint(size: Size.infinite, painter: Hypnogram(_night, p)),
            ),
          ),
        );
      }),
      // The dial's drag, round a ring; and a sheet's handle, swiped or tapped.
      'dial_scrubber': Builder(builder: (c) {
        final p = P.of(c);
        return DialScrubber(
          value: .4,
          onChanged: (_) {},
          label: 'Strain target',
          describe: (_) => '8.4 strain',
          child: SizedBox(
            width: 160,
            height: 160,
            child: CustomPaint(painter: Ring(.4, C.dialStrain, p.track, stroke: 12)),
          ),
        );
      }),
      'swipe_handle': Builder(builder: (c) {
        final p = P.of(c);
        return SwipeHandle(
          onSwipe: (_) {},
          onTap: () {},
          semanticLabel: 'Open the sheet',
          child: SizedBox(
            height: S.tap,
            child: Center(
              child: Container(
                width: S.x12,
                height: S.x1,
                decoration: BoxDecoration(
                    color: p.ink.withValues(alpha: .22), borderRadius: R.rPill),
              ),
            ),
          ),
        );
      }),
      // Home's daily cards: a stack the top card is thrown off (SideDrag),
      // each card a DailyCardFace. No day, so nothing put away is remembered.
      // Its lead card here is the Healthspan Update, a HealthspanGauge for a
      // picture.
      'daily_card_deck': const DailyCardDeck(cards: [
        DailyCard(
          DailyCardKind.healthspan,
          'Healthspan Update',
          'Your Locus Age is ready to view. See how you’re progressing '
              'towards a healthier you.',
        ),
        DailyCard(
          DailyCardKind.hrvHigh,
          'HRV above your usual',
          'Last night\'s HRV of 68 ms was 19% above your 30-day average of '
              '57 ms. Your body is handling its load well.',
          lit: C.dialStrain,
        ),
        DailyCard(
          DailyCardKind.stepGoal,
          'Step goal reached',
          'You walked 11,240 steps yesterday, past your goal of 10,000.',
        ),
      ]),
      // Locus Age and Pace of Aging over half a year of finished weeks: older
      // than the calendar at first, then catching up.
      'locus_age_trends': LocusAgeTrends(weeks: [
        for (var i = 0; i < 26; i++)
          (
            end: dayLabelOf(DateTime(2026, 5, 2 + 7 * i)),
            r: WhoopAgeResult(
              whoopAge: 39.4 - (i > 12 ? (i - 12) * .2 : 0) + sin(i * .9) * .25,
              age: 36.3 + i * 7 / 365.25,
              pace: (i < 6 ? .2 * i : 1.0 - (i - 6) * .08) + sin(i * 1.7) * .15,
            ),
          ),
      ]),
      // The daily cards' pictures, every one.
      'card_pictures': Wrap(
        spacing: S.x4,
        runSpacing: S.x4,
        children: [for (final p in CardPicture.values) CardPictureView(p)],
      ),
      // A staged nap, drawn as a night is.
      'nap_stages_card': NapStagesCard(nap: {
        'onset_ts': 1786700000,
        'wake_ts': 1786700000 + 3600,
        'duration_min': 52,
        'awake_min': 8,
        'light_min': 30,
        'deep_min': 14,
        'rem_min': 8,
        'hypnogram': [
          {'t': 1786700000, 'stage': 'wake'},
          {'t': 1786700000 + 480, 'stage': 'light'},
          {'t': 1786700000 + 1500, 'stage': 'deep'},
          {'t': 1786700000 + 2340, 'stage': 'light'},
          {'t': 1786700000 + 3120, 'stage': 'rem'},
          {'t': 1786700000 + 3600, 'stage': 'rem'},
        ],
      }),
      'chart_ring': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Recovery',
            unit: 'out of 100',
            height: 120,
            footnote: 'Against your own 14-day baseline, not a population.',
            child: CustomPaint(
                size: Size.infinite,
                painter: Ring(.72, p.on(C.optimal), p.track)),
          ),
        );
      }),
      'chart_macro_ring': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Protein',
            unit: 'of 140 g',
            height: 44,
            child: CustomPaint(
                size: Size.infinite,
                painter: MacroRing(.48, p.on(C.strainDown), p.track)),
          ),
        );
      }),
      'chart_actogram': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Rest and activity by hour',
            unit: 'last 28 days',
            height: 120,
            xLabels: const ['18 Jul', '1 Aug', 'Today'],
            // A missing day is a null column, not a quiet one.
            child: CustomPaint(
              size: Size.infinite,
              painter: Actogram([
                for (var d = 0; d < 28; d++)
                  d == 9 || d == 10
                      ? null
                      : [for (var h = 0; h < 24; h++) ((h + d) % 24) / 24],
              ], p.on(C.dialStrain)),
            ),
          ),
        );
      }),
      'chart_heatmap': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Nights with a full sleep record',
            unit: 'last 12 weeks',
            height: 96,
            xLabels: const ['24 May', '19 Jul', 'This week'],
            child: CustomPaint(
              size: Size.infinite,
              painter: HeatMap([
                for (var w = 0; w < 12; w++)
                  [
                    for (var d = 0; d < 7; d++)
                      (w * 7 + d) % 11 == 0 ? null : ((w + d) % 5) / 4,
                  ],
              ], p.on(C.dialStrain), p.track),
            ),
          ),
        );
      }),
      'chart_night_stack': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Heart rate, movement and skin temperature',
            unit: 'over one night',
            height: 140,
            xLabels: const ['23:10', '03:00', '06:40'],
            child: CustomPaint(
              size: Size.infinite,
              painter: NightStack([
                [for (var i = 0; i < 96; i++) 52 + (i * 17 % 19) * 1.0],
                [for (var i = 0; i < 96; i++) (i * 29 % 13) * 1.0],
                // A lane with a gap in it — the honest shape of a night the
                // strap spent partly off the wrist.
                [
                  for (var i = 0; i < 96; i++)
                    i > 40 && i < 52 ? null : 33 + (i % 9) * .1,
                ],
              ], [p.on(C.dialStrain), p.on(C.dialStrain), p.on(C.strainDown)]),
            ),
          ),
        );
      }),
      'activity_route': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Thursday evening, along the canal',
            unit: '8.4 km',
            height: 160,
            child: CustomPaint(
              size: Size.infinite,
              painter: RouteMap(_route,
                  pace: [for (var i = 0; i < _route.length; i++) (i % 20) / 20],
                  slow: p.on(C.dialStrain),
                  fast: p.on(C.strainDown),
                  pinStart: p.on(C.optimal),
                  pinEnd: p.on(C.dialStrain),
                  pinInk: p.card),
            ),
          ),
        );
      }),
      'activity_elevation': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Elevation',
            unit: 'm',
            height: 110,
            yAxis: AxisSpec.of(_metres, floor: 0),
            xLabels: const ['Start', '4.2 km', '8.4 km'],
            series: _metres,
            child: CustomPaint(
              size: Size.infinite,
              painter: Elevation(_metres, p.on(C.stressLow),
                  markerInk: p.card, axis: AxisSpec.of(_metres, floor: 0)),
            ),
          ),
        );
      }),
      'activity_lap_bars': Builder(builder: (c) {
        return const Surface(
          child: LapRows([52, 56, 59, 55, 73, 81], C.dialStrain),
        );
      }),
      'activity_breath_ring': Builder(builder: (c) {
        final p = P.of(c);
        return Surface(
          child: ChartFrame(
            title: 'Box breathing',
            unit: 'four counts in',
            height: 140,
            child: CustomPaint(
                size: Size.infinite,
                painter: BreathRing(.55, p.on(C.stressLow))),
          ),
        );
      }),
      'activity_interval_ladder': Builder(builder: (c) {
        final p = P.of(c);
        final painter = IntervalLadder(const [
          (work: .9, rest: .4),
          (work: .85, rest: .45),
          (work: .8, rest: .5),
          (work: .72, rest: .6),
          (work: .64, rest: .7),
        ], p.on(C.strainDown), p.on(C.dialStrain));
        return Surface(
          child: ChartFrame(
            title: 'Work and rest, round by round',
            unit: 'share of the hardest round',
            height: 110,
            legend: painter.legend,
            child: CustomPaint(size: Size.infinite, painter: painter),
          ),
        );
      }),
      'activity_pace_bar': Builder(
        builder: (c) => Surface(
          child: Column(children: [
            PaceBar(.78, P.of(c).on(C.dialStrain)),
            const SizedBox(height: S.x2),
            PaceBar(.21, P.of(c).on(C.dialStrain)),
          ]),
        ),
      ),
      // The finished-session stat block, in the three shapes it takes: a run
      // (pace and the common three), a lift (the longest list any archetype
      // prints, six rows deep), and a session that measured nothing but its
      // own length — which is what a first workout without a band looks like,
      // and is one row, not five rows of dashes.
      'session_stats': SessionStats(_sessions['route']!),
      'session_stats_strength': SessionStats(_sessions['strength']!),
      'session_stats_bare': SessionStats(ActivityResult(
        activityByName('Walking')!,
        start: DateTime(2026, 8, 16, 8, 0),
        duration: Motion.tick * 1500,
      )),
      // The same rows as a past session lists them, where absence is a word
      // rather than a missing line — see `_HistoryRow._stats`.
      'session_stats_history': Builder(
        builder: (c) => Surface(
          child: Column(children: [
            PosterStatRow(
                icon: statIcon('Time'),
                label: 'Time',
                value: '1:02:14',
                accent: P.of(c).on(C.dialStrain)),
            Divider(color: P.of(c).line, height: S.x5),
            PosterStatRow(
                icon: statIcon('Calories'),
                label: 'Calories',
                value: 'Not costed',
                accent: P.of(c).on(C.dialStrain)),
            Divider(color: P.of(c).line, height: S.x5),
            PosterStatRow(
                icon: statIcon('Max HR'),
                label: 'Max HR',
                value: 'No reading',
                accent: P.of(c).on(C.dialStrain)),
          ]),
        ),
      ),
      ..._liveCases(),
      ..._listCases(),
      ..._onboardingCases(),
      ..._stateCases(),
      ..._shareCases(),
      // No `mosaic`: a gallery that needs the network is a gallery that fails
      // on a plane. This is the card's honest no-basemap face, which is also
      // what a user with no signal gets.
      'poster': PosterCard(_finished),
      // A session that measured nothing but its own length: the grid prints
      // the one stat it has rather than a row of blanks.
      'poster_bare': PosterCard(_bare),
      // The poster's stat row on its own, on a normal card — it takes its ink
      // from the page when none is given, which is the whole reason it is not
      // a private widget inside poster.dart.
      'poster_stat_row': Surface(
        child: Column(children: [
          const PosterStatRow(
              icon: LucideIcons.gauge,
              label: 'Pace',
              value: '5:12',
              unit: '/km',
              accent: C.dialStrain),
          const SizedBox(height: S.x3),
          const PosterStatRow(
              icon: LucideIcons.flame,
              label: 'Calories',
              value: '2,310',
              unit: 'kcal',
              accent: C.strainDown),
          const SizedBox(height: S.x3),
          // No unit, and the longest duration anyone will post.
          const PosterStatRow(
              icon: LucideIcons.timer,
              label: 'Time',
              value: '10h 24m 18s',
              accent: C.dialStrain),
        ]),
      ),

      // The rough-night card in all three states it can be in. Swept rather
      // than photographed because what can break here is length: four moved
      // measurements, four knowns and fourteen tag chips is the longest this
      // card ever gets, and it is the 3.1x sweep that catches it.
      //
      // Not photographed for a second reason. A PNG of a card offering
      // "alcohol" is a file in the repo that a reviewer meets out of context,
      // and the whole design of this card is that nobody meets that vocabulary
      // without asking for it.
    };

/// The SECOND state of every card.
///
/// Each card above is shown once, holding a number. Every one of them also has
/// a state where the number is missing, negative, over target, or long — and
/// that is the state a screenshot never catches, because a demo device always
/// has data. A card is not in this design system until both of its faces are
/// in here.
Map<String, Widget> _stateCases() => {
      'signal_absent': const SignalCard(
          LucideIcons.wind, C.stressLow, 'Respiratory rate', '--',
          sub: 'BEAT TIMING WAS TOO NOISY LAST NIGHT'),
      'progress_over': const ProgressCard(
          'Protein', '164 g', 'of 140 g', 1.17, C.strainDown,
          icon: LucideIcons.beef),
      // Down AND bad, which is the pairing the colour logic gets wrong: a
      // falling number is not automatically a win.
      'trend_down_bad': TrendCard('Heart-rate variability', '48', 'ms', '−13',
          'vs 14-day baseline', _series, C.strainDown,
          good: false),
      // The shared trend header: a usual range behind the line, the axis
      // scaled to it, and a verdict with the difference from usual.
      'trend_banded': TrendCard('Resting heart rate', '61', 'bpm', '', '',
          _series, C.dialStrain,
          band: const UsualRange(52, 58),
          latest: 61,
          higherBetter: false,
          format: (v) => v.round().toString()),
      'reading_verdict': const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ReadingVerdict(side: Side.inside, detail: '+1 bpm from your usual 55 bpm'),
          ReadingVerdict(
              side: Side.below,
              detail: '−6 ms from your usual 54 ms'),
          ReadingVerdict(
              side: Side.above,
              detail: '+3.2 from your usual 9.8',
              higherBetter: null),
        ],
      ),
      'band_layer': SizedBox(
        height: 80,
        child: BandLayer(
            const UsualRange(52, 58),
            const AxisSpec(min: 40, max: 70, format: axisInt),
            C.dialStrain.withValues(alpha: .15)),
      ),
      // A gap in the middle of the series — the strap was off the wrist for
      // three days, and the line must BREAK rather than interpolate across it.
      'trend_with_gap': TrendCard(
          'Resting heart rate',
          '58',
          'bpm',
          '+4',
          'vs 14-day baseline',
          [for (var i = 0; i < 24; i++) i > 9 && i < 13 ? null : _series[i]],
          C.dialStrain,
          up: true,
          good: false),
      'insight_no_action': const InsightCard(
        'You went to bed at the same time four nights running',
        'That is the longest stretch since May, and your resting heart rate '
            'fell on three of them.',
      ),
      'status_title_only': const StatusCard('Location is off',
          '', fix: 'Allow location'),
      'deep_dive_no_preview': const DeepDiveCard(
          'Sleep debt', '2h 14m', 'owed', 'See the fortnight', C.dialSleep),
      'goal_trajectory_gaining': const GoalTrajectory(
          'Weight', '71.2 kg', '76 kg', '0.25 kg per week', .34, C.stressLow,
          rateDown: false),
      'consistency_none': const Consistency(
          0, 7, 'Nights with a full sleep record', C.dialStrain),
      'consistency_full': const Consistency(
          7, 7, 'Nights with a full sleep record', C.dialStrain),
      // A non-WHOOP wearable's cells: each presentation, an estimate, an
      // estimate hidden, and an unavailable row with its reason.
      'wearable_one_number': const WearableCell('resting_hr',
          {'class': 'ours', 'value': 52, 'method': 'hr_1min',
              'device_value': 54},
          device: 'Garmin watch'),
      'wearable_estimated': const WearableCell('strain',
          {'class': 'estimated', 'value': 9.4, 'method': 'hr_5min'},
          device: 'Ultrahuman Ring Air'),
      'wearable_estimate_hidden': const WearableCell('strain',
          {'class': 'estimated', 'value': 9.4, 'method': 'hr_5min'},
          device: 'Ultrahuman Ring Air', showEstimates: false),
      'wearable_unavailable': const WearableCell('readiness',
          {'class': 'unavailable', 'reason': 'readinessRhrOnly'},
          device: 'Garmin watch'),
      'wearable_detail': const WearableDetail(row: 'resting_hr',
          cell: {'class': 'ours', 'value': 52, 'method': 'hr_1min',
              'device_value': 54},
          device: 'Garmin watch'),
      'wearable_unlocks': const WearableUnlocks('ultrahuman', always: true),
      // Home's card off the active wearable: a row of each class.
      'wearable_cells_card': const WearableCellsCard(
          device: 'Garmin watch',
          rows: kHomeWearableRows,
          cells: {
            'readiness': {'class': 'estimated', 'value': 61,
                'method': 'rhr_only_partial'},
            'resting_hr': {'class': 'ours', 'value': 52, 'method': 'hr_1min',
                'device_value': 54},
            'steps': {'class': 'device', 'value': 8412, 'method': 'device'},
            'strain': {'class': 'unavailable', 'reason': 'noWakeHr'},
          }),
      // Every accent, so a palette change is one picture rather than a hunt.
      'pill_every_colour': const Wrap(spacing: S.x2, runSpacing: S.x2, children: [
        Pill('Measured', C.optimal),
        Pill('Estimated', C.recYellow, icon: LucideIcons.circleDashed),
        Pill('Relative', C.dialStrain),
        Pill('Private', C.n500, icon: LucideIcons.lock),
        Pill('Beta', C.dialStrain),
        Pill('Needs attention', C.strainDown),
        Pill('Not scored', C.dialStrain),
      ]),
      'big_button_no_icon': const BigButton('Save the night', color: C.dialStrain),
      'sub_tabs_five': SubTabs(
          const ['Today', '7 days', '30 days', '6 months', 'Year'], 0, (_) {},
          color: C.dialStrain),
      'nav_bar_no_sub': const NavBar('Component gallery'),
      'ai_orb': const AiOrb(),
      'ai_button': const AiOrb(size: 56, framed: true),
      'community_avatar': const CommunityAvatar('Ana Lopez', 210),
      'team_logo': const TeamLogo('medal', size: 56),
      'team_banner': const SizedBox(height: 120, child: TeamBanner('banner_1')),
      'coach_mark': const Row(mainAxisSize: MainAxisSize.min, children: [
        CoachMark(size: I.sm, color: C.white),
        SizedBox(width: S.x3),
        CoachMark(size: I.md, color: C.white),
        SizedBox(width: S.x3),
        CoachMark(color: C.white),
        SizedBox(width: S.x3),
        IconChip.coach(C.dialStrain),
      ]),
      // My Dashboard: a daily metric against its week, a weekly total
      // against last week's, and a metric this app does not produce.
      'dashboard_rows': DashboardRows(
        ids: const ['hrv', 'resting_hr', 'zones_13', 'vo2max'],
        today: '2026-08-16',
        onOpen: (_) {},
        daily: _dashDaily,
      ),
      // The same metrics as tiles: two 1×1 side by side, a 2×1 with the week
      // beside it, and a 1×1 with no partner keeping its half.
      'dashboard_tiles': DashboardRows(
        ids: const ['hrv', 'resting_hr', 'zones_13', 'vo2max'],
        small: const {'hrv', 'resting_hr', 'vo2max'},
        wide: const {'zones_13'},
        today: '2026-08-16',
        daily: {
          'hrv': {for (var i = 0; i < 8; i++) shiftDay('2026-08-16', -i): 60.0 + i},
          'resting_hr': {for (var i = 0; i < 8; i++) shiftDay('2026-08-16', -i): 54.0 - i % 3},
          'zones_13': {for (var i = 0; i < 14; i++) shiftDay('2026-08-16', -i): 20.0 + i * 3},
        },
        onOpen: (_) {},
      ),
      // The tiles with their own picture: a vital on its range bar (above,
      // within, below your normal, and still building it), steps toward the
      // goal and recovery on an arc, VO₂ max against its target, calories
      // against yesterday, and a 2×1 range bar.
      'dashboard_tiles_pictures': DashboardRows(
        ids: const [
          'hrv', 'resting_hr', 'resp_rate', 'steps', 'recovery', 'vo2max',
          'calories', 'sleep_perf',
        ],
        small: const {
          'hrv', 'resting_hr', 'resp_rate', 'steps', 'recovery', 'vo2max',
          'calories', 'sleep_perf',
        },
        wide: const {},
        today: '2026-08-16',
        stepGoal: 10000,
        vo2Target: 42,
        daily: {
          // Thirty nights around 60 ms, today above them.
          'hrv': _dashNights(60, 4, last: 78),
          'resting_hr': _dashNights(54, 3, last: 54),
          'resp_rate': _dashNights(15, .6, last: 13.2),
          'steps': _dashNights(7000, 900),
          'recovery': _dashNights(62, 9),
          'vo2max': _dashNights(45, .5),
          'calories': _dashNights(2300, 200),
          'sleep_perf': _dashNights(82, 4),
        },
        onOpen: (_) {},
      ),
      // A vital with too few nights for a range yet, and a 2×1 range bar.
      'dashboard_tiles_range_wide': DashboardRows(
        ids: const ['hrv', 'resting_hr'],
        small: const {'resting_hr'},
        wide: const {'hrv'},
        today: '2026-08-16',
        daily: {
          'hrv': _dashNights(60, 4),
          'resting_hr': {
            for (var i = 0; i < 6; i++) shiftDay('2026-08-16', -i): 54.0 - i % 3,
          },
        },
        onOpen: (_) {},
      ),
      // The pieces on their own.
      'dash_range_bar': const Padding(
        padding: EdgeInsets.all(S.x4),
        child: Column(children: [
          DashRangeBar(
              lo: 52, hi: 72, value: 68, loText: '52', hiText: '72',
              color: C.optimal),
          SizedBox(height: S.x4),
          DashRangeBar(
              lo: 44, hi: 56, value: 40, loText: '44', hiText: '56',
              color: C.dialStrain),
          SizedBox(height: S.x4),
          DashArcMeter(fraction: .62, color: C.dialStrain),
          SizedBox(height: S.x4),
          DashSegments(step: 3, color: C.dialStrain),
          SizedBox(height: S.x4),
          DashPairBars(value: 2400, other: 2900, color: C.dialStrain),
        ]),
      ),
      // A dashboard metric chosen to show in full: its week, the change against
      // the week before, and a line chart (HRV) or columns (a weekly total).
      // A saved figure rolling in from the last one, digit by digit.
      // How long until the next alarm rings, kept to the minute.
      // The Locus mark, still; the boot cover draws it in and Home loops it.
      'locus_mark': const LocusMark(size: S.x16 * 2),
      'date_picker_sheet': DatePickerSheet(
          initial: DateTime(2026, 11, 5),
          first: DateTime(2026, 9, 1),
          last: DateTime(2026, 11, 11)),
      'birthday_picker_sheet':
          BirthdayPickerSheet(initial: DateTime(1996, 3, 24)),
      'birthday_row': Column(children: [
        BirthdayRow(value: DateTime(1996, 3, 24), onChanged: (_) {}),
        BirthdayRow(value: null, onChanged: (_) {}),
      ]),
      'time_picker_sheet': const TimePickerSheet(
          initial: TimeOfDay(hour: 7, minute: 30), title: 'Alarm time'),
      'wordmark': Builder(builder: (c) => Wordmark(color: P.of(c).ink)),
      'wordmark_fill': Builder(
          builder: (c) => WordmarkFill(
              fill: .55, base: P.of(c).ink3.withValues(alpha: .45), ink: P.of(c).ink)),
      // The pull: a sliver, so it needs a scroll view to sit in. It draws
      // nothing; the page answers it.
      'pull_to_refresh': SizedBox(
        height: S.x16 * 2,
        child: CustomScrollView(
          physics: kPullPhysics,
          slivers: [
            PullToRefresh(onRefresh: () async {}),
            const SliverToBoxAdapter(child: Text('Pull down')),
          ],
        ),
      ),
      'confirmed_badge': const Center(child: ConfirmedBadge()),
      'privacy_row': Column(mainAxisSize: MainAxisSize.min, children: [
        PrivacyRow('Searchable by', value: 'All Members', onTap: () {}),
        const SizedBox(height: S.x3),
        PrivacyRow('Update checks',
            below: const Text(
                'Looking for a new version asks GitHub for the latest '
                'release, which sees your IP address.',
                style: PV.rowSub),
            chevron: true,
            onTap: () {}),
        const SizedBox(height: S.x3),
        PrivacyRow('Crash reports',
            trailing: AppSwitch(false, (_) {}), onTap: () {}),
      ]),
      'streak_flame': const Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StreakFlame(size: I.hero),
            SizedBox(width: S.x4),
            StreakFlame(size: I.hero, lit: false),
            SizedBox(width: S.x4),
            StreakFlame(size: I.hero, tier: FlameTier.blue),
            SizedBox(width: S.x4),
            StreakFlame(size: I.hero, tier: FlameTier.gold),
            SizedBox(width: S.x4),
            StreakFlame(size: I.hero, tier: FlameTier.ice),
          ],
        ),
      ),
      'level_badge': const Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LevelBadge(level: 7, unlocked: true, current: true),
            LevelBadge(level: 12, unlocked: false),
          ],
        ),
      ),
      'coach_callout': const CoachCallout(Text('Keep today easy: a 30-min walk, bed by 23:00.')),
      'alarm_countdown': AlarmCountdown(
        DateTime(2026, 10, 31, 7),
        now: DateTime(2026, 10, 30, 23, 28),
        style: F.num(F.head),
      ),
      'rolling_number': RollingNumber(
        from: 71.8,
        value: 72.4,
        style: F.n48.copyWith(fontWeight: FontWeight.w700),
      ),
      // Two metrics' weeks side by side (nothing recorded in the gallery).
      'compare_metrics': CompareMetricsCard(
        loader: TrendLoader(null),
        today: '2026-08-16',
      ),
      'expanded_trend_card': ExpandedTrendCard(
        m: trendMetricOf('hrv')!,
        today: '2026-08-16',
        daily: {for (var i = 0; i < 14; i++) shiftDay('2026-08-16', -i): 60.0 + i % 5 * 4},
        onOpen: () {},
      ),
      'expanded_trend_card_columns': ExpandedTrendCard(
        m: trendMetricOf('zones_13')!,
        today: '2026-08-16',
        daily: {for (var i = 0; i < 14; i++) shiftDay('2026-08-16', -i): 20.0 + i * 3},
        onOpen: () {},
      ),
      // The scrub chart: drag along it and the point under the finger is read
      // out big. A null day is a gap, not a zero.
      'scrub_columns': ScrubColumns(
        values: const [14.2, 9.4, null, 18.5, 14.0, 12.1, 15.0],
        xLabels: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
        valueLabels: const ['14.2', '9.4', '', '18.5', '14.0', '12.1', '15.0'],
        lo: 0,
        hi: 21,
        ticks: const [0, 10, 20],
        tickText: (v) => '${v.round()}',
        avg: 14.2,
        color: C.dialStrain,
        highlight: 6,
        height: S.x16 * 3,
        onScrub: (_) {},
      ),
      'scrub_readout': const ScrubReadout(caption: 'Average', value: '14.2', unit: 'ms'),
      'scrub_line': ScrubLine(
        values: const [98, 97, 96, 76, 92, 88, 114],
        xLabels: const ['Sat\n10', 'Sun\n11', 'Mon\n12', 'Tue\n13', 'Wed\n14', 'Thu\n15', 'Fri\n16'],
        valueLabels: const ['98', '97', '96', '76', '92', '88', '114'],
        lo: 60,
        hi: 148,
        ticks: const [60, 82, 104, 126, 148],
        tickText: (v) => '${v.round()}',
        band: (lo: 94, hi: 121),
        avg: 94,
        color: C.dialStrain,
        gap: 1,
        height: S.x16 * 3,
        onScrub: (_) {},
      ),
      'scrub_ranges': ScrubRanges(
        ranges: const [
          (from: 600, to: 1150),
          (from: 660, to: 1140),
          null,
          (from: 590, to: 1130),
          (from: 650, to: 1120),
        ],
        xLabels: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
        lo: 420,
        hi: 1380,
        ticks: const [420, 660, 900, 1140, 1380],
        tickText: (t) => '${(((t + 720) ~/ 60) % 24).toString().padLeft(2, '0')}:00',
        timeText: (t) => '${(((t + 720) ~/ 60) % 24).toString().padLeft(2, '0')}:'
            '${((t + 720) % 60).toInt().toString().padLeft(2, '0')}',
        color: C.dialSleep,
        height: S.x16 * 3,
        onScrub: (_) {},
      ),
      'scrub_pair': ScrubPair(
        a: const [10.2, 9.7, 10.7, 10.4],
        b: const [7.9, 6.8, 6.1, 7.0],
        aLabels: const ['10:10', '9:40', '10:41', '10:25'],
        bLabels: const ['7:53', '6:47', '6:09', '6:59'],
        xLabels: const ['Fri', 'Sat', 'Sun', 'Mon'],
        lo: 0,
        hi: 12,
        ticks: const [0, 3, 6, 9, 12],
        tickText: (t) => '${t.round()}',
        colorA: C.optimal,
        colorB: C.dialSleep,
        height: S.x16 * 3,
        onScrub: (_) {},
      ),
      'strain_recovery': StrainRecoveryCard(
        days: [for (var i = 6; i >= 0; i--) shiftDay('2026-08-16', -i)],
        strain: {
          for (final (i, v) in const [4.0, 15.5, 7.9, 17.5, 17.1, 18.1, 14.3].indexed)
            shiftDay('2026-08-16', i - 6): v,
        },
        recovery: {
          for (final (i, v) in const [45.0, 46.0, 52.0, 54.0, 28.0, 51.0, 41.0].indexed)
            shiftDay('2026-08-16', i - 6): v,
        },
      ),
      'strain_recovery_empty': StrainRecoveryCard(
        days: [for (var i = 6; i >= 0; i--) shiftDay('2026-08-16', -i)],
        strain: const {},
        recovery: const {},
        comingSoon: true,
      ),
      'home_stress_empty': HomeStressCard(
        data: null,
        now: DateTime(2026, 8, 16, 9, 37),
        calibrating: const Calibration(nights: 0, days: 0).milestones[2],
        onOpen: () {},
      ),
      'personalizing_card': const PersonalizingCard(),
      // Home's prompt card as Sleep Pending shows it: words only.
      'prompt_card': const PromptCard(
        title: 'Sleep Pending',
        body: 'Your sleep is being worked out. We will let you know once it '
            'is ready.',
      ),
      // The settings tree's parts: a page's leading switch, the dotted rule
      // under it, a titled note, and Activity detection's picture.
      'switch_head': const SwitchHead('Memory', true),
      'gear_mark': const GearMark(size: I.lg, color: ST.glyph),
      'dial_number': const DialNumber('72', '%', color: DC.ink),
      'gear_badged': const GearBadged(
          size: I.lg,
          color: ST.glyph,
          gap: ST.face,
          child: Icon(LucideIcons.heartPulse, size: I.lg, color: ST.glyph)),
      'activity_figure': const ActivityFigure(size: I.lg, color: ST.glyph),
      'dashed_rule': const DashedRule(),
      'info_card': InfoCard('Data privacy',
          'Your questions go only to the provider you chose.',
          link: 'Learn more', onLink: () {}),
      'detection_picture':
          const AspectRatio(aspectRatio: 393 / 180, child: DetectionPicture()),
      // Edit Activity's chart over a made-up half hour.
      'activity_window_chart': ActivityWindowChart(
        start: 1755925920,
        end: 1755927060,
        latest: 1755936000,
        onChanged: (_, _) {},
        hr: (from, to) async => [
          for (var t = from; t <= to; t += 60)
            (t: t, v: 96.0 + (t ~/ 60 % 9) * 4),
        ],
        movement: (from, to) async => const [],
      ),
      'strain_recovery_calibrating': StrainRecoveryCard(
        days: [for (var i = 6; i >= 0; i--) shiftDay('2026-08-16', -i)],
        strain: {shiftDay('2026-08-16', 0): 9.4},
        recovery: const {},
        calibrating: const Calibration(nights: 3, days: 3).milestones[3],
      ),
      'segment_bar': const SegmentBar(count: 4, filled: 1),
      'calibration_strip':
          CalibrationStrip(const Calibration(nights: 8, days: 8).milestones[4]),
      'calibration_ring': const CalibrationRing(nights: 1, total: 14),
      'connect_device_card': const ConnectDeviceCard(),
      'travel_link': const TravelLink(),
      'device_icons': Row(mainAxisSize: MainAxisSize.min, children: [
        for (final k in DeviceKind.values)
          Padding(
              padding: const EdgeInsets.all(S.x2),
              child: DeviceIcon(k, color: C.white)),
      ]),
      'calibration_card':
          const CalibrationCard(Calibration(nights: 1, days: 1, slept: true)),
      'night_pips': const NightPips(nights: 1, total: 14),
      'milestone_unlocked': MilestoneCard(
          const Calibration(nights: 1, days: 1, slept: true).milestones[0]),
      'milestone_locked':
          MilestoneCard(const Calibration(nights: 1, days: 1).milestones[3]),
      'night_wheel': const NightWheel(nights: 0),
      'stat_icons': const Row(mainAxisSize: MainAxisSize.min, children: [
        StatIcon(StatMark.zonesLow, color: C.n400),
        SizedBox(width: S.x3),
        StatIcon(StatMark.zonesHigh, color: C.n400),
        SizedBox(width: S.x3),
        StatIcon(StatMark.strength, color: C.n400),
        SizedBox(width: S.x3),
        StatIcon(StatMark.steps, color: C.n400),
      ]),
      // Two activities too close on a chart to draw apart.
      'mark_count': const MarkCount(2, color: C.white),
      'scallop_mark': const Row(mainAxisSize: MainAxisSize.min, children: [
        ScallopMark(StatMark.heartDown, color: PH.gold),
        SizedBox(width: S.x2),
        ScallopMark(StatMark.lotus, color: C.recGreen),
      ]),
      'plus_button': const Row(mainAxisSize: MainAxisSize.min, children: [
        PlusButton(onTap: null),
        SizedBox(width: S.x4),
        PlusButton(onTap: null, open: true),
      ]),
      'exercise_image': const ExerciseImage(def: null),
      'strap_icon': const Row(mainAxisSize: MainAxisSize.min, children: [
        StrapIcon(color: C.white, badge: SyncArrowMark()),
        SizedBox(width: S.x4),
        BoldChevron(left: true, color: C.white),
        SizedBox(width: S.x4),
        BoldChevron(left: false, color: C.white),
      ]),
      'delta_triangles': const Row(mainAxisSize: MainAxisSize.min, children: [
        DeltaTriangle(up: true, color: C.optimal),
        SizedBox(width: S.x3),
        DeltaTriangle(up: false, color: C.strainDown),
      ]),
      'scrub_months': ScrubMonths(
        days: [for (var i = 0; i < 90; i++) 56 + 6 * (i % 7) / 6],
        months: const [
          MonthMark(from: 0, to: 29, label: 'Jul', value: 58, text: '58'),
          MonthMark(from: 30, to: 59, label: 'Aug', value: 59, text: '59'),
          MonthMark(
              from: 60,
              to: 89,
              label: 'Sep',
              value: 57,
              text: '57',
              note: '-3%',
              tone: C.optimal),
        ],
        lo: 50,
        hi: 66,
        ticks: const [50, 54, 58, 62, 66],
        tickText: (v) => '${v.round()}',
        color: C.dialStrain,
        height: S.x16 * 3,
        onScrub: (_) {},
      ),
      'scrub_area': ScrubArea(
        count: 5,
        height: S.x16,
        onScrub: (_) {},
        builder: (c, at) => Center(
          child: Text(at == null ? 'rest' : 'point ${at + 1}'),
        ),
      ),
      'profile_photo_header': const ProfilePhotoHeader(name: 'Alex'),
      // The oldest day on disk — back is dead, forward is live.
      'day_nav_oldest': DayNav(
          day: _navDays.last, days: _navDays, onDay: (_) {}),
      'section_no_action': const Section(
          'Recovery', StatusCard('Nothing yet today', '')),
      'inline_metrics_two': const InlineMetrics([
        ('VOLUME', '1,578 kg', C.dialStrain),
        ('SETS', '4', C.n500),
      ]),
      'metric_row_absent': const MetricRow(
          LucideIcons.wind, C.stressLow, 'Respiratory rate', '--',
          sub: 'NEED 4 MORE NIGHTS'),
    };

/// The share card in every archetype it can be.
///
/// Eight archetypes on the one card. The picture no longer changes with the
/// sport — that was the textured card, and it is gone — but the STATS do, and
/// the grid has to hold all of them: a hike prints six, a lift prints five,
/// and the old four-row ceiling silently dropped whatever came after.
Map<String, Widget> _shareCases() => {
      for (final s in _sessions.entries) 'share_${s.key}': PosterCard(s.value),
    };

/// The fixture sessions, for a test that has to build one screen per
/// archetype. Public for the same reason [galleryCases] is: a test asserting
/// over its own copy of these would assert about a session the gallery does
/// not show.
List<ActivityResult> get gallerySessions => _sessions.values.toList();

/// Every activity the flow tab offers, flattened out of the catalogue groups.
List<Activity> get flowActivities =>
    [for (final g in activityLibrary) ...g.items];

/// One finished session per archetype, so the eight share cards and the eight
/// summaries have something real to draw. Deterministic throughout.
final _sessions = <String, ActivityResult>{
  'journey': _finished,
  'route': ActivityResult(
    activityByName('Running')!,
    start: DateTime(2026, 8, 12, 7, 5),
    duration: Motion.tick * 2712,
    avgHr: 156,
    maxHr: 181,
    // The drop in the minute after. Stored on every scored session and read by
    // nothing until now.
    hrr60: 27,
    vo2max: 47.2,
    calories: 604,
    hr: [for (var i = 0; i < 45; i++) 140 + (i * 23 % 37) * 1.0],
    zoneMinutes: const [2, 8, 19, 13, 3],
    route: _route,
    routePace: [for (var i = 0; i < _route.length; i++) (i % 20) / 20],
    distanceKm: 8.02,
  ),
  'strength': ActivityResult(
    activityByName('Weightlifting')!,
    start: DateTime(2026, 8, 11, 18, 40),
    duration: Motion.tick * 3320,
    avgHr: 112,
    calories: 388,
    strength: StrengthLog([
      for (var i = 0; i < 4; i++)
        LoggedSet('bench_press', 8 - i,
            loadKg: 70 + i * 5, at: DateTime(2026, 8, 11, 18, 45 + i * 4)),
      for (var i = 0; i < 3; i++)
        LoggedSet('barbell_row', 10,
            loadKg: 60, at: DateTime(2026, 8, 11, 19, 5 + i * 4)),
    ]),
  ),
  'laps': ActivityResult(
    activityByName('Swimming')!,
    start: DateTime(2026, 8, 10, 12, 15),
    duration: Motion.tick * 1980,
    avgHr: 134,
    calories: 421,
    distanceKm: 1.5,
    poolLengthM: 25,
    stroke: 'Freestyle',
    lapSecs: const [52, 54, 55, 53, 58, 61, 59, 57],
  ),
  'interval': ActivityResult(
    activityByName('Jump rope')!,
    start: DateTime(2026, 8, 9, 6, 30),
    duration: Motion.tick * 1140,
    avgHr: 158,
    maxHr: 186,
    calories: 302,
    rounds: const [
      IntervalRound(40, 20, avgHr: 148),
      IntervalRound(40, 20, avgHr: 159),
      IntervalRound(40, 25, avgHr: 166),
      IntervalRound(40, 30, avgHr: 171),
      IntervalRound(40, 35, avgHr: 174),
    ],
  ),
  'flow': ActivityResult(
    activityByName('Yoga') ?? activityByName('Stretching')!,
    start: DateTime(2026, 8, 8, 21, 10),
    duration: Motion.tick * 2400,
    avgHr: 72,
    calories: 118,
    breathsPerMin: 6.2,
    poses: const ['Down dog', 'Warrior II', 'Pigeon', 'Savasana'],
  ),
  'match': ActivityResult(
    activityByName('Tennis')!,
    start: DateTime(2026, 8, 7, 17, 0),
    duration: Motion.tick * 4560,
    avgHr: 141,
    maxHr: 179,
    calories: 712,
    hr: [for (var i = 0; i < 76; i++) 120 + (i * 31 % 51) * 1.0],
    zoneMinutes: const [8, 17, 24, 22, 5],
    gameScore: const [(6, 4), (3, 6), (7, 5)],
  ),
  'basic': ActivityResult(
    activityByName('Treadmill')!,
    start: DateTime(2026, 8, 6, 19, 30),
    duration: Motion.tick * 1800,
    avgHr: 147,
    maxHr: 168,
    calories: 356,
    hr: [for (var i = 0; i < 30; i++) 130 + (i * 17 % 33) * 1.0],
    zoneMinutes: const [1, 6, 14, 8, 1],
  ),
};

/// The live-session vocabulary. These are the pieces every `Live*` screen is
/// assembled from; the screens themselves are `Scaffold`s and belong on a
/// device, not in a scroll.
Map<String, Widget> _liveCases() => {
      'live_heart': const LiveHeart(LiveFeed(
          hr: 148,
          zone: 4,
          zoneMinutes: [6, 14, 22, 16, 4],
          // Minute means with a dropout in them: the live line breaks there.
          hrCurve: [96, 112, 124, 131, 138, null, null, 141, 146, 149, 144,
              151, 148],
          bandConnected: true)),
      // The two absences say different things, and one card used to cover
      // both — it told a user whose band had dropped to adjust the fit of a
      // band that was not on their wrist.
      'live_heart_waiting':
          const LiveHeart(LiveFeed(bandConnected: true)),
      'live_heart_dropped': const LiveHeart(LiveFeed()),
      'live_big_num': Builder(
        builder: (c) => Surface(
          child: Column(children: [
            bigNum(P.of(c), '1:02:14', ''),
            const SizedBox(height: S.x4),
            bigNum(P.of(c), '12.42', 'km'),
          ]),
        ),
      ),
      'live_stat_row': Builder(
        builder: (c) => Surface(
          child: statRow(P.of(c), const [
            ('148', 'AVG HEART RATE'),
            ('812', 'CALORIES'),
            ('14.6', 'STRAIN'),
          ]),
        ),
      ),
      'live_counter_buttons': Builder(
        builder: (c) {
          final p = P.of(c);
          return Surface(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              counterButton(p, LucideIcons.minus, p.on(C.dialStrain), 'One less rep',
                  () {}),
              const SizedBox(width: S.x5),
              counterButton(p, LucideIcons.plus, p.on(C.optimal), 'One more rep',
                  () {}),
            ]),
          );
        },
      ),
    };

/// Rows. Everything that lives in a list — settings, sources, activities,
/// workbench tables. Each is captured with the LONGEST value its slot can
/// hold: `SourceRow` shipped an overflow because every fixture said
/// "Connected", and nothing said "Syncing · 4 minutes ago".
/// Thirty-one days ending on 2026-08-16: [base] wobbling by [spread], the last
/// day [last] when given.
Map<String, double> _dashNights(double base, double spread, {double? last}) => {
      for (var i = 0; i < 31; i++)
        shiftDay('2026-08-16', -i): i == 0 && last != null
            ? last
            : base + spread * ((i * 7 % 5) - 2) / 2,
    };

final _dashDaily = {
  'hrv': {for (var i = 0; i < 8; i++) shiftDay('2026-08-16', -i): 60.0 + i},
  'resting_hr': {
    for (var i = 0; i < 8; i++) shiftDay('2026-08-16', -i): 54.0 - i % 3,
  },
  'zones_13': {
    for (var i = 0; i < 14; i++) shiftDay('2026-08-16', -i): 20.0 + i * 3,
  },
};

Map<String, Widget> _listCases() => {
      // One session as Strain and Activity history list it.
      'activity_card': ActivityCard(session: {
        'start_ts': 1786665600 + 18 * 3600,
        'end_ts': 1786665600 + 18 * 3600 + 31 * 60,
        'type': 'running',
        'duration_min': 31,
        'strain': 9.4,
      }),
      'set_row': Builder(
        builder: (c) => settingsGroup(c, 'Settings row', [
          SetRow(LucideIcons.bell, C.dialStrain, 'Manage notifications',
              sub: 'Bedtime, recovery, and the ones the band raises itself',
              onTap: () {}),
          SetRow(LucideIcons.bug, C.dialStrain, 'Crash reports',
              sub: 'Nothing is sent until you say so',
              switchValue: true,
              onTap: () {}),
          SetDropdown(LucideIcons.clock, 'Time format',
              const ['System', '24-hour', '12-hour'], 0, onChanged: (_) {}),
          const SetRow(LucideIcons.clock, C.n500, 'Last backup',
              value: '2026-08-16 04:12'),
          SetRow(LucideIcons.trash2, C.dialStrain, 'Delete everything on this device',
              danger: true, onTap: () {}),
        ]),
      ),
      // Invisible by design: the outline only shows where it claims touches.
      'touch_claim': Container(
        width: S.x16,
        height: S.x16,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: C.optimal),
        ),
        child: const ClipOval(child: TouchClaim()),
      ),
      'more_row': Builder(
        builder: (c) => moreGroup(c, 'More tab rows', [
          MoreRow(LucideIcons.hardDriveDownload, 'Export and backup',
              onTap: () {}),
          MoreRow.brand((tint, size) => StrapIcon(color: tint, height: size),
              'My devices', value: '84%', onTap: () {}),
          MoreRow(LucideIcons.database, 'Storage',
              value: '1.24 GB', onTap: () {}),
        ]),
      ),
      'source_row': Column(children: [
        SourceRow(
          HealthSource(
            name: 'Abdul’s WHOOP band',
            kind: 'WHOOP 4 · wrist optical',
            tier: SourceTier.wristOptical,
            icon: LucideIcons.watch,
            connected: true,
            syncing: true,
            batteryPct: 18,
            lastData: DateTime(2026, 8, 16, 4, 12),
            isBand: true,
          ),
          onTap: () {},
        ),
        const SizedBox(height: S.x3),
        const SourceRow(HealthSource(
          name: 'iPhone',
          kind: 'Motion coprocessor',
          tier: SourceTier.phone,
          icon: LucideIcons.smartphone,
        )),
      ]),
      'band_stats': BandStats(
        HealthSource(
          name: 'Abdul’s WHOOP band',
          kind: 'WHOOP 4 · wrist optical',
          tier: SourceTier.wristOptical,
          icon: LucideIcons.watch,
          connected: true,
          batteryPct: 67,
          lastData: DateTime(2026, 8, 16, 4, 12),
          family: 'gen4',
          isBand: true,
        ),
      ),
      'daily_outlook_row': DailyOutlookRow(evening: false, onOutlook: () {}),
      'day_review_row': DayReviewRow(onOpen: () {}),
      'nav_bar_editor': const NavBarEditor(tabs: kDefaultTabs),
      'tier_row': const Column(children: [
        TierRow(SourceTier.wristOptical, filled: true),
        SizedBox(height: S.x3),
        TierRow(SourceTier.beatToBeat),
      ]),
      'legend': Surface(
        // The hypnogram's own lanes, read off it, so a key and its chart
        // cannot disagree (REM and Light were once the same blue here).
        child: Legend([
          for (final st in SleepStage.values)
            (st.label(), Hypnogram.pigment[st]!),
        ]),
      ),
      'mono_table': const MonoTable('What went into this number', [
        ('rmssd_ms', '61.4'),
        ('baseline_mean_ms', '67.2'),
        ('nights_in_baseline', '14'),
        ('artifact_share', '2.1%'),
      ]),
        'no_data': const Surface(
          child: NoData(message: 'No nights recorded this week')),
      'moment_row': Builder(
        builder: (c) {
          final rows = [
            ...dayMoments(timeline: _tlJoin).take(2),
            Moment(
                at: _tlAt(20, 2),
                title: 'Band off your wrist',
                detail: '8:02 PM – 8:58 PM · 56m',
                icon: LucideIcons.watch),
          ];
          final w = momentTimeWidth(c, rows);
          return Surface(
            // The longest realistic line, and the muted one: a fact about the
            // band rather than about the person takes no domain colour.
            child: Column(
                children: [for (final m in rows) MomentRow(m, timeWidth: w)]),
          );
        },
      ),
      'sweep_finding_row': Surface(
        child: Column(
            children: [for (final f in _wcFindings) SweepFindingRow(f)]),
      ),
      ..._dayTimelineCases(),
      ..._monthGridCases(),
      ..._whatChangedCases(),
    };

// ── the day, in order ─────────────────────────────────────────────────────
//
// Built through the real `dayMoments` join rather than from hand-made rows:
// the ordering, the off-wrist floor and the "this has no clock, so it is not
// on the clock" split are the parts worth having a case for, and a list of
// pre-sorted fixtures would exercise none of them.

/// Local midnight of a fixed day, so the fixture reads the same every run.
final int _tlDay =
    DateTime(2026, 8, 14).millisecondsSinceEpoch ~/ 1000;
int _tlAt(int h, [int m = 0]) => _tlDay + h * 3600 + m * 60;

Map<String, dynamic> get _tlJoin => {
      'day_start': _tlDay,
      'sleep': [
        {'onset_ts': _tlDay - 3600, 'wake_ts': _tlAt(6, 42)},
      ],
      'naps': [
        {'start': _tlAt(14, 10), 'end': _tlAt(14, 48), 'duration_min': 38},
      ],
      'sessions': [
        {
          'start_ts': _tlAt(18, 5),
          'end_ts': _tlAt(19, 20),
          'type': 'football',
          'duration_min': 75,
          'avg_hr': 141,
        },
      ],
      'events': [
        // Delivered twice, which the strap really does — the row must appear
        // once.
        {'event_id': 7, 'ts': _tlAt(20, 5)},
        {'event_id': 7, 'ts': _tlAt(20, 5)},
        {'event_id': 8, 'ts': _tlAt(20, 55)},
      ],
      'highs': {
        'peak_hr': {'v': 176, 't': _tlAt(18, 51)},
        'low_hr': {'v': 44, 't': _tlAt(4, 12)},
      },
    };

TimelineData get _tlFull => TimelineData(
      day: '2026-08-14',
      days: const ['2026-08-15', '2026-08-14', '2026-08-13'],
      moments: dayMoments(
        timeline: _tlJoin,
        wear: {
          'segments': [
            {'on': false, 'start': _tlAt(20, 2), 'end': _tlAt(20, 58), 'len_min': 56},
            // Under the floor: a three-minute dropout is not an event in a day.
            {'on': false, 'start': _tlAt(11, 0), 'end': _tlAt(11, 3), 'len_min': 3},
          ],
        },
        doses: [(label: 'Vitamin D 1000 IU', at: _tlAt(8, 32))],
        journal: const {
          'caffeine': JournalMetricValue(3, atMinuteOfDay: 16 * 60 + 40),
          'alcohol': JournalMetricValue(2),
        },
        fields: kJournalFields,
      ),
      notes: dayNotes(
        journal: const {'alcohol': JournalMetricValue(2)},
        fields: kJournalFields,
        journalRows: const [
          {
            'date': '2026-08-14',
            'tags_json': '["late meal","travel"]',
            'note': 'Long drive back, ate at the services around eleven.',
          },
        ],
      ),
    );

Map<String, Widget> _dayTimelineCases() => {
      'timeline_day': Builder(
          builder: (c) =>
              Column(children: timelineBody(c, _tlFull))),
      // The common day on a new strap, and the one this page must not dress
      // up: nothing was recorded, and the reason is usually the wrist.
      'timeline_empty': Builder(
          builder: (c) =>
              Column(children: timelineBody(c, const TimelineData(day: '2026-08-14')))),
      // Logged, but nothing carrying a time. The axis is empty and the block
      // underneath is not — which is the distinction the whole file is built on.
      'timeline_untimed_only': Builder(
        builder: (c) => Column(
          children: timelineBody(
            c,
            TimelineData(
              day: '2026-08-14',
              notes: dayNotes(
                journal: const {'alcohol': JournalMetricValue(2)},
                fields: kJournalFields,
                journalRows: const [
                  {'date': '2026-08-14', 'tags_json': '["travel"]', 'note': ''},
                ],
              ),
            ),
          ),
        ),
      ),
    };

// ── the month, as three strips ────────────────────────────────────────────

final DateTime _now = DateTime.now();

/// A month of a metric: enough history to shade against, and four days
/// missing, so both cell states are in every picture.
List<ChartPoint> _gridPoints(double base, double spread, {int days = 60}) => [
      for (var i = days - 1; i >= 0; i--)
        if (i % 9 != 3)
          (
            // `DateTime(y, m, d - i)` rather than a `Duration`: durations in
            // lib/ui2 are motion, and the token test enforces it.
            t: DateTime(_now.year, _now.month, _now.day - i)
                    .millisecondsSinceEpoch ~/
                1000,
            v: base + (i * 37 % 23) / 23 * spread,
          ),
    ];

Map<String, Widget> _monthGridCases() => {
      'month_grid': MonthGrid([
        gridRow('sleep', _gridPoints(360, 140)),
        gridRow('readiness', _gridPoints(38, 55)),
        gridRow('strain', _gridPoints(4, 12)),
      ]),
      // A fortnight in. One metric has a range to place a day inside and two
      // do not, and the two that do not say so in words rather than in a
      // paler version of the same claim.
      'month_grid_calibrating': MonthGrid([
        gridRow('sleep', _gridPoints(360, 140, days: 20)),
        gridRow('readiness', _gridPoints(38, 55, days: 6)),
        gridRow('strain', _gridPoints(4, 12, days: 2)),
      ]),
    };

// ── what changed ──────────────────────────────────────────────────────────

const _wcFindings = [
  SweepFinding(
      key: 'rhr',
      text: 'resting heart rate 68 bpm — the highest in 45 days '
          '(usually 53–55 bpm)',
      z: 3.4,
      high: true),
  SweepFinding(
      key: 'rmssd',
      text: 'HRV 32 ms — below your usual range (usually 41–58 ms)',
      z: -2.7,
      high: false),
];

Map<String, Widget> _whatChangedCases() => {
      'what_changed': Builder(
        builder: (c) => Column(
          children: whatChangedBody(
            c,
            WhatChangedData(
              day: '2026-08-14',
              findings: _wcFindings,
              longestHistory: 45,
              hadToday: true,
              grid: [gridRow('readiness', _gridPoints(38, 55))],
            ),
          ),
        ),
      ),
      // The normal night, and the one the screen is most likely to get wrong
      // by padding it out with numbers to look like more.
      'what_changed_quiet': Builder(
        builder: (c) => Column(
          children: whatChangedBody(
            c,
            const WhatChangedData(
                day: '2026-08-14', longestHistory: 45, hadToday: true),
          ),
        ),
      ),
      'what_changed_calibrating': Builder(
        builder: (c) => Column(
          children: whatChangedBody(
            c,
            const WhatChangedData(
                day: '2026-08-14', longestHistory: 6, hadToday: true),
          ),
        ),
      ),
    };

/// Onboarding and import — the two flows a user sees exactly once, which is
/// why they are the two nobody re-checks after a change.
Map<String, Widget> _onboardingCases() => {
      'import_report': const ImportReport(ImportOutcome(
          source: 'WHOOP export', days: 412, lateRows: 38, strandedDays: 2)),
      'import_report_failed': const ImportReport(ImportOutcome(
          source: 'physiological_cycles.csv',
          error: 'The first row named columns this importer does not know, so '
              'nothing in the file could be placed.')),
    };

/// A REAL run, on a real park loop, so the poster can be seen doing the one
/// thing the offline case cannot show: sitting on actual streets.
///
/// Deliberately not in [galleryCases]. Every case in that map is swept for
/// overflow at five text scales, and a case that reaches
/// the network would make that a function of the wifi. This is
/// screen-only, opt-in, and fetches nothing until it is on screen.
final _demoRun = ActivityResult(
  activityByName('Running')!,
  start: DateTime(2026, 8, 16, 6, 40),
  duration: Motion.tick * 920,
  avgHr: 152,
  maxHr: 171,
  calories: 214,
  strain: 8.4,
  distanceKm: 3.07,
  hr: [for (var i = 0; i < 15; i++) 138 + (i * 23 % 29) * 1.0],
  zoneMinutes: const [1, 3, 6, 4, 1],
  geo: _demoLoop,
  route: _normalisedDemoLoop,
  routePace: [for (var i = 0; i < _demoLoop.length; i++) (i * 7 % 20) / 20],
);

/// A lap of Cubbon Park, Bengaluru — about 3.07 km. Real coordinates, because
/// the whole point is that the tiles underneath are a real place.
const _demoLoop = <(double, double)>[
  (12.9763, 77.597333),
  (12.977093, 77.597514),
  (12.977862, 77.597305),
  (12.978521, 77.596848),
  (12.979079, 77.596298),
  (12.979556, 77.595704),
  (12.979903, 77.595035),
  (12.980017, 77.594288),
  (12.979867, 77.593545),
  (12.97958, 77.5929),
  (12.979384, 77.592342),
  (12.979424, 77.591733),
  (12.979626, 77.59093),
  (12.979724, 77.589952),
  (12.979465, 77.589029),
  (12.978799, 77.588459),
  (12.9779, 77.588388),
  (12.977021, 77.588702),
  (12.9763, 77.589124),
  (12.975704, 77.589429),
  (12.975126, 77.58959),
  (12.974521, 77.589739),
  (12.973936, 77.590009),
  (12.973428, 77.590427),
  (12.972974, 77.59093),
  (12.972499, 77.59148),
  (12.971988, 77.59212),
  (12.97158, 77.5929),
  (12.971505, 77.593768),
  (12.971907, 77.594541),
  (12.972697, 77.595035),
  (12.973595, 77.595229),
  (12.974323, 77.595318),
  (12.974799, 77.595569),
  (12.975164, 77.596102),
  (12.975632, 77.596787),
  (12.9763, 77.597333),
];

/// The same loop in the 0…1 box, so the no-map fallback draws the same shape.
final _normalisedDemoLoop = () {
  var loLat = _demoLoop.first.$1, hiLat = loLat;
  var loLng = _demoLoop.first.$2, hiLng = loLng;
  for (final (lat, lng) in _demoLoop) {
    loLat = min(loLat, lat);
    hiLat = max(hiLat, lat);
    loLng = min(loLng, lng);
    hiLng = max(hiLng, lng);
  }
  final k = cos((loLat + hiLat) / 2 * pi / 180).abs();
  final w = (hiLng - loLng) * k, h = hiLat - loLat;
  final span = max(w, h);
  final dx = (1 - w / span) / 2, dy = (1 - h / span) / 2;
  return [
    for (final (lat, lng) in _demoLoop)
      Offset(dx + (lng - loLng) * k / span, dy + (hiLat - lat) / span),
  ];
}();

/// The poster with a live basemap, and a photo slot.
///
/// Everything else in the gallery is a pure function of its fixtures. This one
/// is not — it fetches tiles and it reads a file the user picks — which is
/// exactly why it lives at the bottom of the screen, behind its own button,
/// and not in the map the sweeps run.
class _PosterPreview extends StatefulWidget {
  const _PosterPreview();

  @override
  State<_PosterPreview> createState() => _PosterPreviewState();
}

class _PosterPreviewState extends State<_PosterPreview> {
  RouteMosaic? _mosaic;
  File? _photo;
  bool _loading = false;
  bool _tried = false;

  /// The card, as pixels. This is the only place in the app a share can be
  /// exercised without a recorded session, so it captures the SAME way the
  /// share sheet does — boundary, 3×, `shareXFiles` with an anchor.
  final _card = GlobalKey();
  bool _sharing = false;

  @override
  void dispose() {
    _mosaic?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _tried = true;
    });
    // The card's own map styling, not the reader's palette — the same two
    // tokens the real share sheet passes, so this preview cannot show a map
    // the shipped card would never draw.
    final m = await buildRouteMosaic(
      _demoLoop,
      width: kPosterMapW.round() * 3,
      height: kPosterMapH(PosterFormat.post).round() * 3,
      bg: C.mapFloor,
      ink: C.mapCeil,
    );
    if (!mounted) {
      m?.dispose();
      return;
    }
    setState(() {
      _mosaic?.dispose();
      _mosaic = m;
      _loading = false;
    });
  }

  Future<void> _pick() async {
    try {
      final picked = await FilePicker.platform
          .pickFiles(type: FileType.image, allowMultiple: false);
      final path = picked?.files.single.path;
      if (path != null && mounted) setState(() => _photo = File(path));
    } catch (_) {/* cancelled, or no picker — neither is an error */}
  }

  /// Share the card that is on screen, rather than re-drawing a second,
  /// slightly different one. The anchor is `shareOrigin` from share.dart and
  /// not a rect invented here: `UIActivityViewController` is a popover on iPad
  /// and `share_plus` throws rather than guessing without one.
  Future<void> _share() async {
    if (_sharing) return;
    _sharing = true;
    final origin = shareOrigin(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final boundary =
          _card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return;
      await Share.shareXFiles(
        [
          XFile.fromData(png.buffer.asUint8List(),
              mimeType: 'image/png', name: 'poster.png'),
        ],
        sharePositionOrigin: origin,
      );
    } catch (e) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Could not open the share sheet.')));
      debugPrint('gallery share failed: $e');
    } finally {
      _sharing = false;
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('poster · live', style: F.over.copyWith(color: p.ink3)),
      const SizedBox(height: S.x2),
      Center(
        child: RepaintBoundary(
          key: _card,
          child: PosterCard(
            _demoRun,
            photo: _photo == null ? null : FileImage(_photo!),
            mosaic: _mosaic,
          ),
        ),
      ),
      const SizedBox(height: S.x3),
      Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Column(children: [
          SetRow(LucideIcons.map, C.optimal,
              _mosaic == null ? 'Load the map' : 'Reload the map',
              sub: 'A real lap of Cubbon Park — fetches OpenStreetMap tiles',
              value: _loading ? 'Loading' : '',
              onTap: _loading ? null : _load),
          Divider(color: p.line, height: 1),
          SetRow(LucideIcons.imagePlus, C.dialStrain,
              _photo == null ? 'Add a photo' : 'Change photo',
              sub: 'From this phone. Nothing is uploaded', onTap: _pick),
          if (_photo != null) ...[
            Divider(color: p.line, height: 1),
            SetRow(LucideIcons.trash2, C.dialStrain, 'Remove the photo', onTap: () => setState(() => _photo = null)),
          ],
          Divider(color: p.line, height: 1),
          SetRow(LucideIcons.share2, C.dialStrain, 'Share this card',
              sub: 'The real export — the boundary above, at 3×', onTap: _share),
        ]),
      ),
      if (_tried && !_loading && _mosaic == null) ...[
        const SizedBox(height: S.x3),
        const StatusCard(
          'No map came back',
          'The tiles could not be fetched, so the route is drawn on its own — '
              'which is exactly what the card does on a phone with no signal.',
          icon: LucideIcons.mapPinOff,
        ),
      ],
    ]);
  }
}

// ══════════════════ THE SCREEN ══════════════════

// ══════════════════ the activity flows ══════════════════
//
// Every activity in the catalogue, walkable end to end. A component scroll
// shows the pieces; it cannot show the ORDER — which screen follows which,
// what the hero says at each step, which tabs an archetype gets — and the
// order is what a person opening this is checking.
//
// The eight hand-written sessions above are richer than anything synthesised
// (a real loop, a heart-rate dropout, a named top set), so an activity that
// has one uses it. The other sixty-three are built from the catalogue entry
// itself — see [_placeholder].

/// A deterministic 0…1 from a name and a salt.
///
/// FNV-1a rather than `name.hashCode`: Dart's string hash is stable within a
/// run and NOT across them, which is the one property a fixture must not have
/// — a gallery that reshuffles between launches is a gallery you cannot
/// compare two screenshots of.
double _n(String name, int salt) {
  var h = 2166136261 ^ salt;
  for (final u in name.codeUnits) {
    h = ((h ^ u) * 16777619) & 0xFFFFFFFF;
  }
  return (h % 1000) / 1000;
}

/// The body weight the placeholder calories are costed at.
///
/// A real screen has no default weight — [Activity.kcal] returns null without
/// one, and that is the whole point of it. This is a FIXTURE constant, named
/// so that it cannot be mistaken for one: it exists so the calorie row has
/// something to draw, and it never leaves this file.
const _fixtureWeightKg = 72.0;

/// A finished session for [a], invented from its own catalogue entry.
///
/// Every number is derived from the activity's MET, track and name, so a
/// 1.3-MET meditation and a 23-MET sprint cannot end up sharing a heart-rate
/// curve — which is what a single shared fixture would have done, and is
/// exactly the class of bug the gallery exists to catch. The one activity
/// with NO MET falls back to a preview-only 5.0 for the shape, and keeps its
/// real null calories — see below.
///
/// This is a PREVIEW, not a measurement, and nothing outside the gallery may
/// read it. What it is faithful about is SHAPE: which fields an archetype
/// fills and which it leaves null, so the screen has to handle the same
/// absences here that it handles on a device.
ActivityResult _placeholder(Activity a) {
  final arch = archOf(a);
  final mins = 18 + (_n(a.name, 1) * 57).round();
  // The catch-all activity has no MET (it names no activity), and a fixture
  // still has to draw a heart rate and a zone spread. 5.0 is invented HERE,
  // in the preview, where inventing is the whole job — `calories` below stays
  // `a.kcal(...)` and so previews the absent figure the real screen shows.
  final met = a.met ?? 5.0;
  final avg = (58 + met * 7).clamp(50, 172).round();
  final peak = (avg + 9 + _n(a.name, 3) * 24).clamp(avg + 4, 198).round();

  // One slot per minute, and a dropout in roughly a quarter of them, because
  // a preview where the band never misses a beat is a preview that never
  // shows the hole the chart is supposed to draw.
  final drop = _n(a.name, 9) < .25;
  final hr = [
    for (var i = 0; i < mins; i++)
      drop && i > mins ~/ 3 && i < mins ~/ 3 + 4
          ? null
          : avg - 8 + (i * 13 % 21) * 1.0,
  ];

  // Mass moves up the zones with the MET. Meditation sits in Z1; a sprint
  // session spends its minutes at the top.
  final hard = (met / 23).clamp(0.0, 1.0);
  final w = [1.6 - hard, 1.4 - hard * .5, .9 + hard, .4 + hard * 1.4, .1 + hard];
  final sum = w.reduce((x, y) => x + y);
  final zones = [for (final x in w) (mins * x / sum)];

  // Fixed, never `DateTime.now()`. Spread over the preceding fortnight so a
  // list of them does not read as one impossible afternoon.
  final start = DateTime(2026, 8, 14, 6, 0)
      .subtract(Motion.tick * ((_n(a.name, 4) * 1209600).round()));

  // Speed from the MET, which is the only thing the catalogue knows about how
  // fast this activity moves. Good enough for a picture, and wrong enough
  // that nobody could mistake it for a recording.
  final km = double.parse((met * 1.02 * mins / 60).toStringAsFixed(2));
  final paceSec = (mins * 60 / km).round();
  final onRoute = arch == Arch.route || arch == Arch.journey;
  // Laps are TAPPED, never measured — so the lap times are the invention here
  // and the swim distance falls out of them, not the other way round.
  final laps = arch == Arch.laps ? 8 + (_n(a.name, 7) * 22).round() : 0;

  // One constructor, not a chain of `copyWith`: the record's own `copyWith`
  // deliberately carries the archetype fields through rather than taking
  // them, because on a device nothing may swap a session's laps for its
  // rounds. A fixture is not the reason to widen it.
  return ActivityResult(
    a,
    start: start,
    duration: Motion.tick * (mins * 60),
    private: a.private,
    avgHr: avg,
    maxHr: peak,
    calories: a.kcal(_fixtureWeightKg, mins),
    strain:
        double.parse((met * mins / 60 * 1.15).clamp(0, 21).toStringAsFixed(1)),
    hr: hr,
    zoneMinutes: zones,
    // Only a GPS activity gets a line. An indoor row or a treadmill leaves
    // this empty and the screen says so — which is the state worth previewing.
    route: onRoute && a.gps ? _route : const [],
    routePace: onRoute && a.gps
        ? [for (var i = 0; i < _route.length; i++) (i % 20) / 20]
        : null,
    distanceKm: switch (arch) {
      Arch.route || Arch.journey => a.gps ? km : null,
      Arch.laps => laps * 25 / 1000,
      _ => null,
    },
    splits: onRoute && a.gps
        ? [
            for (var i = 1; i <= km.floor(); i++)
              KmSplit(i.toDouble(), paceSec + (i * 7 % 19) - 9,
                  avgHr: avg + (i * 5 % 11) - 5),
          ]
        : const [],
    elevationM: arch == Arch.journey ? _metres : const [],
    gainM: arch == Arch.journey
        ? 120 + (_n(a.name, 5) * 620).roundToDouble()
        : null,
    lossM: arch == Arch.journey
        ? 110 + (_n(a.name, 6) * 600).roundToDouble()
        : null,
    // Two lifts, one loaded and one not: the unloaded-set caveat is a real
    // state of this screen, and a preview that never enters it is a preview
    // of half the screen.
    strength: arch == Arch.strength
        ? StrengthLog([
            for (var i = 0; i < 4; i++)
              LoggedSet(exerciseLibrary[0].key, 10 - i,
                  loadKg: 55 + i * 5 + (_n(a.name, 8) * 20).roundToDouble(),
                  at: start.add(Motion.tick * (240 * i))),
            for (var i = 0; i < 3; i++)
              LoggedSet(exerciseLibrary[8].key, 8,
                  at: start.add(Motion.tick * (1400 + 200 * i))),
          ])
        : StrengthLog.empty,
    lapSecs: [for (var i = 0; i < laps; i++) 48 + (i * 9 % 17)],
    poolLengthM: arch == Arch.laps ? 25 : null,
    stroke: arch == Arch.laps ? 'Freestyle' : null,
    rounds: arch == Arch.interval
        ? [
            for (var i = 0; i < 5 + (_n(a.name, 2) * 7).round(); i++)
              IntervalRound(30 + (i * 7 % 25), 15 + (i * 5 % 20),
                  avgHr: avg + i * 3),
          ]
        : const [],
    poses: arch == Arch.flow
        ? _poses.take(3 + (_n(a.name, 3) * 4).round()).toList()
        : const [],
    breathsPerMin: arch == Arch.flow
        ? double.parse((5 + _n(a.name, 4) * 6).toStringAsFixed(1))
        : null,
    gameScore: arch == Arch.match
        ? [
            for (var i = 0; i < 2 + (_n(a.name, 5) * 2).round(); i++)
              (6, 2 + (i * 3 % 5)),
          ]
        : const [],
  );
}

const _poses = [
  'Down dog', 'Warrior II', 'Pigeon', 'Child\'s pose', 'Bridge',
  'Triangle', 'Savasana',
];

/// The fixture behind an activity's flow: the hand-written session if it has
/// one, the synthesised one otherwise.
///
/// A GPS activity is then given REAL coordinates. This is not decoration: the
/// share sheet offers the Poster style only when `geo.length >= 2`, and the
/// Poster is what carries the OpenStreetMap basemap and the photo picker. A
/// flow built on the normalised 0…1 path alone silently hid both — the map,
/// the tile fetch, the attribution, the offline `StatusCard` and the whole
/// photo slot were unreachable from every one of these screens.
ActivityResult flowFixture(Activity a) {
  final base = _sessions.values
          .where((s) => s.activity.name == a.name)
          .firstOrNull ??
      _placeholder(a);
  if (!a.gps || base.geo.isNotEmpty) return base;
  return base.copyWith(
    geo: _demoLoop,
    // The SAME loop in both spaces, or the painters and the basemap draw two
    // different runs — the normalised path is what the no-map fallback uses.
    route: _normalisedDemoLoop,
    routePace: [
      for (var i = 0; i < _normalisedDemoLoop.length; i++) (i % 20) / 20,
    ],
  );
}

/// Every activity in the catalogue, grouped as the picker groups them. Tapping
/// one opens its flow.
class _Flows extends StatelessWidget {
  const _Flows();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ListView(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x10),
      children: [
        for (final g in activityLibrary) ...[
          Text('${g.name.toUpperCase()} · ${g.items.length}',
              style: F.over.copyWith(color: p.ink3)),
          const SizedBox(height: S.x2),
          Surface(
            pad: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(children: [
              for (final (i, a) in g.items.indexed) ...[
                SetRow(a.icon, a.color, a.name,
                    sub: archLabel(archOf(a)),
                    onTap: () => Navigator.of(c).push(MaterialPageRoute<void>(
                        builder: (_) => _FlowScreen(a)))),
                if (i < g.items.length - 1)
                  Divider(color: p.line, height: 1),
              ],
            ]),
          ),
          const SizedBox(height: S.x6),
        ],
      ],
    );
  }
}

/// One activity's flow, in the order the app walks it.
///
/// Every row pushes the REAL screen — the same
/// `liveFor`, `ActivitySummary` and `ShareSheet` the app
/// routes to — over [ActivityHost.none]. Nothing is persisted and nothing
/// reads the database, which is the only reason a gallery can push them.
class _FlowScreen extends StatelessWidget {
  final Activity a;
  const _FlowScreen(this.a);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final r = flowFixture(a);
    final synthetic = !_sessions.values.any((s) => s.activity.name == a.name);
    // Live really runs: it starts its 1 Hz tick with no feed behind it, so the
    // clock moves and the heart rate does not. Finishing it pops to the app
    // root the same way the real one does — the Summary row below is the way
    // to see the end of a session without leaving.
    final stages = <(String, IconData, String, Widget)>[
      ('Live', LucideIcons.circleDot, 'Runs for real, with no band behind it',
          liveFor(a)),
      ('Summary', LucideIcons.flag, 'What this session becomes',
          ActivitySummary(r, weightKg: _fixtureWeightKg)),
      ('Share', LucideIcons.share2, 'Styles, stat chips and the card',
          ShareSheet(r)),
    ];
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(a.name,
                sub: a.met == null
                    ? archLabel(r.arch).toUpperCase()
                    : '${archLabel(r.arch).toUpperCase()} · '
                        '${a.met!.toStringAsFixed(1)} MET'),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
              children: [
                Surface(
                  pad: const EdgeInsets.symmetric(horizontal: S.x4),
                  child: Column(children: [
                    for (final (i, s) in stages.indexed) ...[
                      SetRow(s.$2, a.color, s.$1,
                          sub: s.$3,
                          onTap: () => Navigator.of(c).push(
                              MaterialPageRoute<void>(builder: (_) => s.$4))),
                      if (i < stages.length - 1)
                        Divider(color: p.line, height: 1),
                    ],
                  ]),
                ),
                const SizedBox(height: S.x4),
                if (synthetic)
                  const StatusCard(
                    'These numbers are invented',
                    'Derived from this activity\'s MET and name so the '
                        'screens have something to draw — or from a '
                        'preview-only stand-in, where the activity has no '
                        'MET. The SHAPE is real: the fields this archetype '
                        'fills, and the ones it leaves empty.',
                    icon: LucideIcons.flaskConical,
                  )
                else
                  const StatusCard(
                    'A hand-written fixture',
                    'This one carries a real loop, a heart-rate dropout and a '
                        'named top set — the awkward cases.',
                    icon: LucideIcons.pin,
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// The whole design system on one scroll, at a text scale you choose.
///
/// The scale control is the point. 2.0× and 3.1× are what iOS hands an app
/// whose owner turned on Larger Accessibility Sizes — where a component can
/// be wrong while looking perfect on the machine it was written on.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  static const _scales = [1.0, 1.4, 2.0, 3.1];

  int _scale = 0;

  /// Flows first. The component scroll is what the sweeps cover; the flow is
  /// what a person opens the gallery to walk.
  int _mode = 0;

  @override
  Widget build(BuildContext c) {
    final cases = galleryCases();
    final flows = _mode == 0;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            // The title is the label on the Settings row that opens it. A
            // screen whose name changes with its tab is a screen nobody can
            // be told to go to.
            child: NavBar('Component gallery',
                sub: flows
                    ? '${flowActivities.length} ACTIVITY FLOWS'
                    : '${cases.length} COMPONENTS'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x3),
            child: Column(children: [
              SubTabs(const ['Flows', 'Components'], _mode,
                  (i) => setState(() => _mode = i),
                  color: C.dialStrain),
              const SizedBox(height: S.x2),
              SubTabs(const ['1.0×', '1.4×', '2.0×', '3.1×'], _scale,
                  (i) => setState(() => _scale = i),
                  color: C.dialStrain),
            ]),
          ),
          // The controls stay at the app's own scale; only what is under test
          // is overridden, or a 3.1× stepper would push itself off the screen
          // it exists to control.
          Expanded(
            child: Builder(builder: (c) {
                final gp = P.of(c);
                return MediaQuery(
                  data: MediaQuery.of(c)
                      .copyWith(textScaler: TextScaler.linear(_scales[_scale])),
                  child: ColoredBox(
                    color: gp.bg,
                    child: flows
                        ? const _Flows()
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(
                                S.x4, S.x4, S.x4, S.x10),
                            children: [
                              // FIRST, not last. It is the only case that
                              // touches the network or the filesystem, and it
                              // is also the one worth opening the gallery for
                              // — burying it under ninety other cases at 3.1x
                              // text would make it unreachable in practice.
                              const _PosterPreview(),
                              const SizedBox(height: S.x6),
                              for (final e in cases.entries) ...[
                                Text(e.key,
                                    style: F.over.copyWith(color: gp.ink3)),
                                const SizedBox(height: S.x2),
                                e.value,
                                const SizedBox(height: S.x6),
                              ],
                            ],
                          ),
                  ),
                );
              }),
          ),
        ]),
      ),
    );
  }
}

// ── WHOOP MG ECG gallery fixtures ─────────────────────────────────────────

/// A synthetic, ECG-shaped trace for the preview case: a slow wave with a
/// sharp spike each second. A fixture for the eye, never presented as data.

/// The tokens themselves (DESIGN.md §2): surfaces and
/// accents with their measured contrast, the type ramp, radii and icon sizes.
/// Rendered in the gallery's current theme, so the theme switch shows both.
Map<String, Widget> _voltSystemCases() => {
      'volt_surfaces': Builder(builder: (c) {
        final p = P.of(c);
        String r(Color a, Color b) => '${P.contrast(a, b).toStringAsFixed(1)}:1';
        return _Swatches([
          for (final (name, ground) in [
            ('bg', p.bg),
            ('card', p.card),
            ('card2', p.card2),
            ('inverse', p.inverse),
          ])
            (
              name,
              ground,
              ground == p.inverse
                  ? 'onInverse ${r(p.onInverse, ground)}'
                  : 'ink3 ${r(p.ink3, ground)}',
            ),
          ('line', p.line, ''),
          ('track', p.track, ''),
        ]);
      }),
      'volt_accents': Builder(builder: (c) {
        final p = P.of(c);
        String r(Color a, Color b) => '${P.contrast(a, b).toStringAsFixed(1)}:1';
        return _Swatches([
          for (final (name, a) in [
            ('volt', C.volt),
            ('coral', C.dialStrain),
            ('slate', C.slate),
            ('lavender', C.lavender),
            ('sky', C.dialStrain),
            ('rose', C.rose),
            ('sage', C.stressLow),
            ('amber', C.amber),
            ('aqua', C.stressLow),
          ])
            // The fill and its ink, then the same accent solved as text on a
            // card — the two ways a hue may ever be spent.
            (
              name,
              p.fill(a),
              'ink ${r(p.inkOn(p.fill(a)), p.fill(a))} · '
                  'text ${r(p.on(a), p.card)}',
            ),
        ]);
      }),
      'volt_type': Builder(builder: (c) {
        final p = P.of(c);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (name, style, sample) in [
              ('display', F.display, 'Connect your band'),
              ('t1', F.t1, 'Good morning'),
              ('t2', F.t2, 'Sleep'),
              ('head', F.head, 'Your normal range'),
              ('body', F.body, 'Every number is computed here.'),
              ('cap', F.cap, 'Synced 8:12'),
              ('over', F.over, 'RECOVERY'),
              ('n80', F.n80, '16.5'),
              ('n64', F.n64, '7h 28m'),
              ('n48', F.n48, '84'),
              ('n34', F.n34, '1,174'),
              ('n24', F.n24, '14.8'),
              ('n17', F.n17, '52 bpm'),
            ]) ...[
              Text('F.$name · ${style.fontSize!.round()}',
                  style: F.over.copyWith(color: p.ink3)),
              Text(sample, style: style.copyWith(color: p.ink)),
              const SizedBox(height: S.x2),
            ],
          ],
        );
      }),
      'volt_radii': Builder(builder: (c) {
        final p = P.of(c);
        return Wrap(spacing: S.x3, runSpacing: S.x3, children: [
          for (final (name, r) in [
            ('sm', R.rSm),
            ('md', R.rMd),
            ('lg', R.rLg),
            ('xl', R.rXl),
            ('xxl', R.rXxl),
            ('pill', R.rPill),
          ])
            Column(children: [
              Container(
                width: S.x16,
                height: S.x16,
                decoration: BoxDecoration(color: p.card2, borderRadius: r),
              ),
              const SizedBox(height: S.x1),
              Text('R.$name', style: F.cap.copyWith(color: p.ink2)),
            ]),
        ]);
      }),
      'volt_icons': Builder(builder: (c) {
        final p = P.of(c);
        return Wrap(
          spacing: S.x4,
          runSpacing: S.x3,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            for (final (name, size) in [
              ('sm', I.sm),
              ('md', I.md),
              ('lg', I.lg),
              ('xl', I.xl),
              ('hero', I.hero),
            ])
              Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.heart, size: size, color: p.ink),
                Text('I.$name', style: F.cap.copyWith(color: p.ink2)),
              ]),
          ],
        );
      }),
    };

/// A wrap of named swatches, each with the measurement under it.
class _Swatches extends StatelessWidget {
  final List<(String, Color, String)> items;
  const _Swatches(this.items);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Wrap(spacing: S.x3, runSpacing: S.x3, children: [
      for (final (name, color, note) in items)
        SizedBox(
          width: S.x16 + S.x12,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: S.x10,
              decoration: BoxDecoration(
                color: color,
                borderRadius: R.rMd,
                border: Border.all(color: p.line),
              ),
            ),
            const SizedBox(height: S.x1),
            Text(name,
                style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
            if (note.isNotEmpty)
              Text(note, style: F.over.copyWith(color: p.ink3)),
          ]),
        ),
    ]);
  }
}

/// A heart rate for the gallery's activity cards: a slow wave, no database.
Future<List<HrPoint>> _galleryHr(int from, int to) async => [
      for (var t = from; t < to; t += 300)
        (t: t, v: 55.0 + 20 * ((t ~/ 300) % 9) / 9),
    ];

const _stressBase = StressBaseline(
    hr: 62,
    hrSigma: 6,
    lnHrv: 3.9,
    lnHrvSigma: .3,
    days: 14,
    minutes: 3200,
    motionKnown: true);

/// Nutrition's day-page pieces, with the longest realistic names and numbers.
Map<String, Widget> _nutritionCases() {
  final long = FoodEntry(
    id: 'g1',
    date: '2026-12-02',
    meal: 'lunch',
    label: 'Grilled chicken breast with basmati rice and roasted vegetables',
    atTs: DateTime(2026, 12, 2, 12, 40).millisecondsSinceEpoch ~/ 1000,
    kcal: 1248,
    proteinG: 146,
    carbsG: 120,
    fatG: 35,
    source: FoodSource.manual,
  );
  const bare = FoodEntry(
      id: 'g2', date: '2026-12-02', meal: 'snack', label: 'Bakery snack');
  final job = FoodJob(
      id: 'j1', date: '2026-12-02', config: CoachConfig(), text: 'x');
  final failed = FoodJob(
      id: 'j2', date: '2026-12-02', config: CoachConfig(), text: 'x')
    ..state = FoodJobState.failed
    ..error = 'The AI service did not answer. Check your key and try again.';
  return {
    'home section': const HideableSection(HomeSection.plan,
        child: SizedBox(height: S.tap)),
    'home hidden link': const HiddenSectionsLink(),
    'nutrition week strip': NutritionWeekStrip(
      selected: '2026-12-02',
      onDay: (_) {},
      days: const [
        WeekStripDay(day: '2026-11-30', number: 30, letter: 'Mon', fraction: .9),
        WeekStripDay(day: '2026-12-01', number: 1, letter: 'Tue', fraction: 1.1),
        WeekStripDay(day: '2026-12-02', number: 2, letter: 'Wed', fraction: .4),
        WeekStripDay(day: '2026-12-03', number: 3, letter: 'Thu', future: true),
        WeekStripDay(day: '2026-12-04', number: 4, letter: 'Fri', future: true),
        WeekStripDay(day: '2026-12-05', number: 5, letter: 'Sat', future: true),
        WeekStripDay(day: '2026-12-06', number: 6, letter: 'Sun', future: true),
      ],
    ),
    'nutrition calories': const Column(children: [
      CalorieCard(
          eaten: 1676,
          target: 2894,
          burned: 2310,
          macros: [
            MacroCell(
                label: 'Protein',
                icon: LucideIcons.beef,
                color: NC.protein,
                eaten: 161,
                target: 174),
            MacroCell(
                label: 'Carbs',
                icon: LucideIcons.wheat,
                color: NC.carbs,
                eaten: 1280,
                target: 3340),
            MacroCell(
                label: 'Fat',
                icon: LucideIcons.droplet,
                color: NC.fat,
                eaten: null,
                target: 103),
          ],
          more: [
            MacroCell(
                label: 'Fibre',
                icon: LucideIcons.leaf,
                color: NC.fibre,
                eaten: 57,
                target: 25),
            MacroCell(
                label: 'Sugar',
                icon: LucideIcons.sprout,
                color: NC.sugar,
                eaten: 314),
            MacroCell(
                label: 'Sodium',
                icon: LucideIcons.waves,
                color: NC.sodium,
                eaten: 3210,
                target: 2300,
                unit: 'mg'),
          ]),
      SizedBox(height: S.x2),
      CalorieCard(eaten: 3014, target: 2894),
      SizedBox(height: S.x2),
      CalorieCard(eaten: null),
    ]),
    'hormonal': Column(children: [
      const HiSection('Mode'),
      HiOption('Menstruating', selected: true, onTap: _noop),
      const SizedBox(height: S.x2),
      HiOption('Premenopause', selected: true, neutral: true, onTap: _noop),
      const SizedBox(height: S.x2),
      HiOption('Goal', chevron: true, onTap: _noop),
      const SizedBox(height: S.x2),
      HiCheckRow('Bloating', on: true, onChanged: (_) {}),
      const Row(children: [
        HiCheckBox(true),
        SizedBox(width: S.x2),
        HiCheckBox(true, white: true),
        SizedBox(width: S.x2),
        HiCheckBox(false),
      ]),
      const SizedBox(height: S.x2),
      HiButton('Next', filled: true, onTap: _noop),
      const SizedBox(height: S.x2),
      HiButton('Upload external labs',
          filled: true, fill: HI.row, square: true, onTap: _noop),
      HiLink('Skip this', onTap: _noop),
      Wrap(spacing: S.x2, children: [
        HiChip('Overview', caps: true, on: true, onTap: _noop),
        HiChip('Cramps', onTap: _noop),
      ]),
      const SizedBox(height: S.x2),
      HiSegments(
          labels: const ['Current trimester', 'All trimesters'],
          at: 1,
          onChanged: (_) {}),
      HiSwitch(on: true, onChanged: (_) {}, label: 'Hormonal Insights'),
      HiMonth(month: DateTime(2026, 7), marked: {DateTime(2026, 7, 3)}),
      const SizedBox(height: 120, child: HiArt(HiArtKind.calendar)),
      HiTicks(days: 28, marker: 9, tint: (_) => HI.follicular),
      const SizedBox(height: S.x2),
      const HiSymptomRows(days: 28, rows: [
        ('Cramps', {1, 2, 3}),
        ('Bloating', {20, 21}),
      ]),
      const Wrap(spacing: S.x2, children: [
        HiPill('high'),
        HiPill('low', kind: HiPillKind.warn),
        HiPill('normal', kind: HiPillKind.normal),
      ]),
      const SizedBox(height: S.x2),
      const HiCard(child: HiCardTitle('Your Cycles', chevron: true)),
      const SizedBox(height: S.x2),
      const SizedBox(
          height: 200, child: PhaseBoxes(selected: CyclePhase.luteal)),
      const PhaseTolerances(phase: CyclePhase.follicular),
      const CyclePhaseStrip(days: ['2026-07-01', '2026-07-02']),
      HormonalCard(
          title: 'MENSTRUAL CYCLE INSIGHTS',
          semantic: 'Menstrual cycle insights',
          onTap: _noop,
          child: const Text('Day 7')),
      const LabsEmptyCard(),
      const LabsArt(),
      const LabTickRing(
          counts: {LabStatus.optimal: 5}, tested: 5, total: 25),
      const LabsCardBody(
          counts: {
            LabStatus.optimal: 20,
            LabStatus.sufficient: 3,
            LabStatus.outOfRange: 2,
          },
          tested: 25,
          total: 25,
          updated: 'Sep 15, 2025'),
      HiDateWheel(
          value: DateTime(2027, 4, 30),
          first: DateTime(2026, 12, 11),
          last: DateTime(2027, 9, 17),
          onChanged: (_) {}),
    ]),
    'achievements': Column(children: [
      const Wrap(spacing: S.x2, children: [
        AchievementBadge(
            shape: BadgeShape.hexagon, tone: ACH.sleep, glyph: ActIcons.mSleepPerf),
        AchievementBadge(
            shape: BadgeShape.shield, tone: ACH.bronze, glyph: ActIcons.mRecovery,
            stars: 2),
        AchievementBadge(shape: BadgeShape.diamond, tone: ACH.strain, locked: true),
        RarityPyramid(Rarity.legendary),
      ]),
      BadgeWithFigure(def: kAchievements.first, figure: '12', count: 12),
      AchievementTile(Achievement(kAchievements.first, const ['2026-01-01']),
          onTap: _noop),
      ProfileAchievements(achievements: [
        Achievement(kAchievements.first, const ['2026-01-01']),
        Achievement(kAchievements[1], const []),
      ]),
    ]),
    'labs': Column(children: [
      const Wrap(spacing: S.x2, children: [
        LabStatusPill(LabStatus.optimal),
        LabStatusPill(LabStatus.sufficient),
        LabStatusPill(LabStatus.outOfRange),
      ]),
      const SizedBox(height: S.x2),
      const LabRing(counts: {
        LabStatus.optimal: 0,
        LabStatus.sufficient: 2,
        LabStatus.outOfRange: 1,
      }),
      const LabSummaryHeader(counts: {
        LabStatus.optimal: 0,
        LabStatus.sufficient: 2,
        LabStatus.outOfRange: 1,
      }),
      LabRangeBar(marker: kLabMarkersByKey['ferritin']!, value: 42),
      const SizedBox(height: S.x2),
      LabMarkerCard(marker: kLabMarkersByKey['hematocrit']!, value: 39),
      const SizedBox(height: S.x2),
      const LabMarkerList(values: {'ferritin': 42, 'hematocrit': 39}),
      const LabTestRow(
          test: LabTest(
              id: 'g',
              name: 'Health Check',
              takenOn: '2026-04-04',
              status: 'analyzing')),
    ]),    'nutrition log': Column(children: [
      MealCard('lunch', [LogItem([long]), const LogItem([bare])],
          onAdd: _noop, onRemove: (_) {}),
      const SizedBox(height: S.x2),
      MealCard('dinner', const [],
          onAdd: _noop, before: [LogItem([long])], onAgain: _noop),
      const SizedBox(height: S.x2),
      JobCard(job),
      const SizedBox(height: S.x2),
      JobCard(failed),
      const SizedBox(height: S.x2),
      const NutritionWeekCard(
        target: 2400,
        kcal: {'2026-11-30': 2200, '2026-12-01': 2650},
        days: [
          WeekStripDay(day: '2026-11-30', number: 30, letter: 'Mon'),
          WeekStripDay(day: '2026-12-01', number: 1, letter: 'Tue', today: true),
          WeekStripDay(day: '2026-12-02', number: 2, letter: 'Wed', future: true),
        ],
      ),
      const SizedBox(height: S.x2),
      const NutritionLinkCard(
          icon: LucideIcons.target,
          title: 'Set your targets',
          sub: 'See what is left each day and how the bars fill.'),
      const SizedBox(height: S.x2),
      Align(
          alignment: Alignment.centerRight,
          child: NutritionAddButton(onTap: () {})),
    ]),
  };
}

void _noop() {}
