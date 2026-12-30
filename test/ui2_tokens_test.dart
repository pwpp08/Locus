// The token guard for lib/ui2.
//
// A design system is only a system while every screen spends the same
// vocabulary. The one it replaces did not have this test, and the audit found
// the result: 223 call sites on a caption colour that fails AA, raw hex
// scattered through screens, a dozen one-off font sizes, and thirteen infinite
// animation loops with nothing gating them.
//
// None of that is caught by review at the fortieth screen. It is caught here,
// on the first one.
//
// Built on test/support/dart_source.dart so a token named inside a comment or
// a string literal is not a violation — the naive per-line regex this
// replaced flagged its own documentation.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/dart_source.dart';

/// Where the vocabulary is *defined*. This one file is allowed to write raw
/// colours and sizes; it is the only place they may appear.
const _tokenFile = 'lib/ui2/theme.dart';

/// Where `Pressable` is defined — the one place a raw gesture is legal.
const _gestureFile = 'lib/ui2/grammar.dart';

/// Screens written before these rules were enforced again. The design
/// overhaul has emptied it: every file is held to every rule. Keep it empty.
const _pendingOverhaul = <String>{};

final _rules = <_Rule>[
  _Rule(
    'raw fontSize:',
    RegExp(r'\bfontSize\s*:'),
    'Type comes from F (F.body, F.cap, F.n34 …). Seven steps, no eighth.',
    allow: {_tokenFile},
  ),
  _Rule(
    'raw Color(0x…)',
    // Fully transparent is not a colour, it is the absence of one, and every
    // theme agrees on it.
    RegExp(r'Color\(0x(?!00000000\))'),
    'Colour comes from C / P. If a new pigment is genuinely needed it is '
        'declared in theme.dart and swept by ui2_contrast_test.',
    allow: {_tokenFile},
  ),
  _Rule(
    'Colors.white / Colors.black',
    RegExp(r'\bColors\.(white|black)\b'),
    'Hard white is a hole in a dark card. Use p.card / p.ink / p.inkOn(fill).',
  ),
  _Rule(
    'numeric BorderRadius.circular',
    RegExp(r'BorderRadius\.circular\(\s*\d'),
    'Radii come from R (R.rSm … R.rPill).',
    allow: {_tokenFile},
  ),
  _Rule(
    'infinite .repeat()',
    RegExp(r'\.repeat\s*\('),
    'A loop that never ends cannot be stopped by the reduced-motion gate. '
        'Drive ambient motion from a caller-owned phase value instead — see '
        'BreathRing.t.',
  ),
  _Rule(
    'ungated Duration(',
    // `motion(context, …)` is the gate. Motion.fast/base/slow are the token
    // constants it is fed.
    RegExp(r'Duration\((?!\s*\))'),
    'Durations come from Motion.fast/base/slow and pass through '
        'motion(context, …) so reduced motion collapses them to zero.',
    // home_screen's `_tapGrace` is a `Timer` bridging a tap to the first
    // sync signal, not an animation — reduced motion has no opinion on how
    // long a network round trip gets before the button gives up on it, and
    // `Timer` has no non-`Duration` constructor to dodge this the way
    // beats.dart's wall-clock math does.
    allow: {
      _tokenFile,
      'lib/ui2/screens/home_screen.dart',
      'lib/ui2/screens/start_activity.dart',
      // Remind-me-later delays: a wall-clock offset, not an animation.
      'lib/ui2/screens/journal_reminder_sheet.dart',
    },
  ),
  _Rule(
    'raw gesture detector',
    // `Listener` is on this list because it was NOT, and the hypnogram scrub
    // walked straight through the gap: a precise continuous drag, no discrete
    // alternative, no semantics, over a silent painter. Raw pointer events are
    // a gesture whatever the widget is called.
    RegExp(r'\b(GestureDetector|InkWell|RawGestureDetector|Listener)\b'),
    'Pressable is the only gesture primitive and Scrubber the only drag — they '
        'are what apply the 44 pt minimum and the slider semantics, so a call '
        'site that bypasses them is a call site that opts out of them.',
    allow: {_gestureFile},
  ),
  _Rule(
    'raw BackdropFilter',
    // DESIGN.md §6: blur is budgeted — two on screen, never in a list
    // item — and only `Glass` knows the budget and the solid fallback.
    RegExp(r'\bBackdropFilter\s*\('),
    'Use Glass. It carries the blur budget and renders solid under high '
        'contrast and Perf.lowGlass.',
    allow: {_gestureFile},
  ),
  // ── the raw-widget leaks (closed) ──────────────
  // Each of these used to be written raw at 12–38 call sites, each styled
  // slightly differently. The component carries the one style.
  _Rule(
    'raw TextButton',
    RegExp(r'\bTextButton\b'),
    'Use TextAction (a text link) or BigButton (a dialog action).',
    allow: {_gestureFile},
  ),
  _Rule(
    'raw AlertDialog',
    RegExp(r'\bAlertDialog\s*\('),
    'Use AppDialog.',
    allow: {_gestureFile},
  ),
  _Rule(
    'raw showModalBottomSheet',
    RegExp(r'\bshowModalBottomSheet\s*[<(]'),
    'Use AppSheet.open (a sheet with its own content) or AppSheet.show.',
    allow: {_gestureFile, ..._pendingOverhaul},
  ),
  _Rule(
    'raw showDialog',
    RegExp(r'showDialog\s*[<(]'),
    'Every popup is a sheet in the shared style: showAppDialog with an '
        'AppDialog, or AppSheet.open with SheetFrame (see sheet_parts.dart).',
    allow: {
      _gestureFile,
      // The analysing pill is a wait indicator, not a popup.
      'lib/ui2/nutrition/food_parts.dart',
    },
  ),
  _Rule(
    'raw TextField',
    RegExp(r'\b(TextField|TextFormField)\s*\('),
    'Use AppField.',
    allow: {
      _gestureFile,
      // The setup account fields: a focus ring, autofill hints for password
      // managers and a show/hide eye, none of which AppField carries.
      'lib/ui2/onboarding/flow_parts.dart',
    },
  ),
  _Rule(
    'raw Switch',
    RegExp(r'\bSwitch(\.adaptive)?\s*\('),
    'Use AppSwitch.',
    allow: {_gestureFile, ..._pendingOverhaul},
  ),
  _Rule(
    'Material control',
    // Each draws Material's own look (volt fills, Material type, its own
    // shapes) instead of the system's.
    RegExp(r'(SegmentedButton|DropdownButton|DropdownMenu|FilledButton|'
        r'ElevatedButton|OutlinedButton|IconButton|ToggleButtons|'
        r'showDatePicker|showTimePicker|SwitchListTile|CheckboxListTile|'
        r'RadioListTile)'),
    'Use RangeSegments (a choice), an AppSheet list (a long choice), BigButton '
        'or TextAction (an action), RoundIconButton (an icon action), pickDate '
        'and pickTime (a day, a time), AppSwitch in a SetRow (on/off).',
  ),
  _Rule(
    'numeric Icon size',
    // One `Icon(…)` call: balanced parentheses only, so it cannot run on into
    // the next widget and flag a size that belongs to something else.
    RegExp(r'\bIcon\((?:[^()]|\([^()]*\))*?\bsize:\s*\d'),
    'Icon sizes come from I (I.sm 16, I.md 20, I.lg 24, I.xl 32, I.hero 48).',
    allow: {_tokenFile, ..._pendingOverhaul},
    multiline: true,
  ),
  _Rule(
    'numeric EdgeInsets',
    // A zero is not a size; `S.x10` and `pips - 1` are not literals.
    RegExp(r'EdgeInsets\.\w+\([^)]*[(:,]\s*[1-9]\d*(\.\d+)?\s*[,)]'),
    'Spacing comes from S (S.x1 … S.x16, S.half, S.gutter).',
    allow: {_tokenFile},
  ),
  _Rule(
    'raw Image.asset',
    RegExp(r'\bImage\.asset\s*\('),
    'The app has no bundled pictures: draw with Lucide glyphs and the marks '
        'in marks.dart.',
    allow: {
      _tokenFile,
      // The grain overlay is part of the vocabulary itself.
      _gestureFile,
      // The app-icon picker shows the launcher icons the user can choose
      // between.
      'lib/ui2/profile/settings.dart',
      // Device settings shows the band itself, as the reference page does.
      'lib/ui2/profile/device_settings.dart',
      // The Heart Screener card shows the heart picture the user supplied.
      'lib/ui2/screens/ecg/heart_screener_card.dart',
      // The chest strap glyph is the user's own drawing, tinted like an icon.
      'lib/ui2/device_icons.dart',
      // Get Started's charging card shows the band on its strap.
      'lib/ui2/screens/home/home_get_started.dart',
      // So does the dashboard's card before the first night.
      'lib/ui2/screens/home/home_calibrating.dart',
      // The community's team banners and page backdrops: free stock photos
      // the user approved, all drawn through one helper there.
      'lib/ui2/community/community_parts.dart',
      // The Home cards' clay pictures, cut from a generated sheet and all
      // loaded through cardArtImage there.
      'lib/ui2/screens/home/card_pictures.dart',
    },
  ),
];

class _Rule {
  final String name;
  final RegExp pattern;
  final String why;
  final Set<String> allow;

  /// Match against the whole file instead of line by line, for a call that
  /// spans lines (an `Icon(` whose `size:` is on the next line).
  final bool multiline;
  _Rule(this.name, this.pattern, this.why,
      {this.allow = const {}, this.multiline = false});
}

void main() {
  final root = Directory('lib/ui2');

  test('lib/ui2 exists and is where the design system lives', () {
    expect(root.existsSync(), isTrue, reason: 'run this from the package root');
    expect(
      root.listSync().whereType<File>().where((f) => f.path.endsWith('.dart')),
      isNotEmpty,
    );
  });

  final files =
      root
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  for (final rule in _rules) {
    test('no ${rule.name} outside the token boundary', () {
      final hits = <String>[];
      for (final f in files) {
        // Forward slashes, so the allow-list matches on Windows too.
        final rel =
            f.path.replaceAll(r'\', '/').replaceFirst(RegExp(r'^\./'), '');
        if (rule.allow.contains(rel)) continue;
        final lines = codeLines(f.readAsStringSync());
        if (rule.multiline) {
          final text = lines.join('\n');
          for (final m in rule.pattern.allMatches(text)) {
            final line = '\n'.allMatches(text.substring(0, m.start)).length;
            hits.add('$rel:${line + 1}  ${lines[line].trim()}');
          }
          continue;
        }
        for (var i = 0; i < lines.length; i++) {
          if (rule.pattern.hasMatch(lines[i])) {
            hits.add('$rel:${i + 1}  ${lines[i].trim()}');
          }
        }
      }
      expect(hits, isEmpty, reason: '${rule.why}\n\n${hits.join('\n')}');
    });
  }

  test('every ui2 file is reachable from the barrel', () {
    final barrel = File('lib/ui2/ui2.dart').readAsStringSync();
    // The VOCABULARY is what the barrel publishes — the files directly in
    // lib/ui2. Screens live in subdirectories (onboarding/, profile/,
    // screens/) and are imported by the router by path: exporting them from
    // the barrel every screen imports would be a cycle, and a screen nobody
    // can reach is caught by the router failing to compile, not by a grep.
    // The token rules above still sweep every file, subdirectories included.
    for (final f in root.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith('.dart') || name == 'ui2.dart') continue;
      expect(
        barrel,
        contains("export '$name';"),
        reason:
            '$name is not exported from lib/ui2/ui2.dart — a component '
            'nobody can import is a component nobody will use.',
      );
    }
  });

  test('every component is in the gallery', () {
    final gallery = File('lib/ui2/profile/gallery.dart').readAsStringSync();
    final missing = <String>[];
    for (final f
        in root
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      for (final line in codeLines(f.readAsStringSync())) {
        // Public only. A private class is one file's own scaffolding, not a
        // piece of the vocabulary anybody else can spend.
        final m = RegExp(
          r'^class ([A-Z]\w*) extends St(ateless|ateful)Widget',
        ).firstMatch(line);
        final name = m?.group(1);
        if (name == null || _notComponents.contains(name)) continue;
        if (!gallery.contains(name)) missing.add(name);
      }
    }
    expect(
      missing,
      isEmpty,
      reason:
          'The gallery claims to hold every component in lib/ui2, and '
          'these are not in it:\n  ${missing.join('\n  ')}\n\n'
          'Add a case to gallery.dart, or add the name to _notComponents in '
          'this file with the reason it is a screen and not a component. '
          'A gallery that is only MOSTLY complete is one nobody trusts, and '
          'the sweeps it feeds (overflow at 3.1x, the 44 pt tap floor) only '
          'cover what is in it.',
    );
  });
}

/// Whole screens and routes — the things a gallery cannot put in a scroll
/// because they are `Scaffold`s, own a lifecycle, or read the database. Every
/// name here is deliberate: a new widget that is neither in the gallery nor on
/// this list fails the test above, so the choice has to be made rather than
/// drifted into.
const _notComponents = {
  // Where a page stands in a wide window, not something it shows
  // (wide_layout_test measures them).
  'PageColumn', 'PageGround', 'PageBleed', 'PaneMark', 'FlatScaffold',
  'CardColumn',
  // The achievements pages: routes over the store, drawn by
  // achievement_shots_test.
  'AchievementsScreen', 'AchievementScreen',
  // Integrations and the Strava pages: whole screens (strava_shots_test
  // photographs them against the reference flow); the health store's page
  'IntegrationsScreen',
  'StravaScreen',
  'StravaActivitiesScreen',
  'HealthStoreSettings',
  'HcDataSourceView',
  'HcDataSourceScreen',
  // Full-screen routes with their own Scaffolds/lifecycles.
  'RouteEditorScreen',
  'McpScreen',
  'AlarmDismissScreen',
  // Low-level pointer wrapper primitive (like HoldDrag).
  'PointerPad',
  // The Steps trend's band-motion button: reads the day from the repo
  'BandMotionSteps',
  // Hormonal Insights, the cycle, pregnancy and the lab pages: whole pages
  // (hormonal_shots_test photographs them against the references); HiPage
  // is the frame those pages share, drawn by every one of them
  'HiPage',
  // The Health tab's hormonal and lab cards, read from the database
  // (HormonalCard, their shell, is in the gallery)
  'HormonalHealthCards',
  'CycleInsightsScreen',
  'PhaseGuidanceScreen',
  'CycleSymptomsScreen',
  'YourCyclesScreen',
  'EditCycleScreen',
  'SymptomPatternsScreen',
  'CycleInfoScreen',
  'HormonalSettingsScreen',
  'HormonalSetupScreen',
  'LabAgreementScreen',
  'LabDetailsScreen',
  'LabChooseScreen',
  'LabEditBiomarkersScreen',
  'LabHormonalScreen',
  'LabsSummaryScreen',
  'LabHistoryScreen',
  'LabTestResultsScreen',
  'BiomarkerDetailsScreen',
  'PregnancySetupScreen',
  'PregnancyInsightsScreen',
  'PostpartumOnboardingScreen',
  'PreviousPregnanciesScreen',
  'PregnancyEditScreen',  // Home's loading blocks: their light keeps crossing while Home loads, so a
  // gallery that settles on quiet cannot hold them; home_skeleton_test draws it
  'HomeSkeleton',
  // Draws nothing of its own: marks a floating coach button for the coach
  // panel to grow out of (coach_panel_test)
  'CoachOrbAnchor',
  // The More tab's list with its search field: a whole tab, not a part
  // (settings_search_test)
  'SettingsSearch',
  'BandMotionStepsRow',
  // Where "Workout in progress?" lands: a whole page that starts a session
  'OngoingWorkoutScreen',
  'CoachBullet',
  // The streak milestone popup: a whole page; streak_milestone_test draws it
  'StreakMilestoneScreen',
  // The hero flame's clock: it idles forever, so a gallery that settles on
  // quiet cannot hold it; day_streak_screen_test draws it
  'FlameLife',
  // Draws nothing of its own: asks whether the band lasts the night and
  // hands the answer to a builder (battery_states_test draws both users)
  'BatteryWatch',
  // Levels: a whole page; levels_screen_test draws it at 1x and 3.1x
  'LevelsScreen',
  // Weekly plans: screens and the pieces only they use, drawn by
  // plans_screens_test at 1x and 3.1x
  'SelectPlanScreen', 'PlanDetailsScreen', 'MetricGoalsScreen',
  'BehaviorGoalScreen', 'ActivityGoalsScreen', 'SelectActivitiesSheet',
  'PlanOverviewScreen', 'WeeklyResultsScreen', 'HomeMyPlan', 'PlanPage',
  'PlanButton', 'PlanRule', 'PlanEdit', 'PlanSectionHead', 'PlanLegend',
  'PlanCard', 'PlanInfoMark', 'PlanRing', 'PlanDayCircle', 'PlanToggle',
  'PlanAddBox', 'PlanGauge',
  // The day streak page and its explainer: whole pages (a Scaffold)
  'DayStreakScreen', 'DayStreakHowScreen',
  // The Nutrition page's card entrance (fade, rise, glow): motion only
  'CardReveal',
  // Home's MY JOURNAL card: home_journal_test draws it at 3.1x
  'HomeJournal', 'HomeJournalCard',
  // More's update bar: more_menu_test draws it at 3.1x
  'UpdateNoticeBar', 'UpdateNoticeCard',
  // shell and routing
  // the coach panel's pull handle: coach_panel_test drags it shut
  'PullDrag',
  'AppShell', 'Domain', 'GalleryScreen',
  // More's Activity history: a whole page that reads the sessions table
  'ActivityHistoryScreen',
  // daytime / sleep source choice: reads paired devices and writes the choice
  'DataSourcesScreen', 'ImportHubScreen',
  // the Fitbit Air guide: a route that opens Health Connect and the comparison
  'HealthConnectGuideScreen',
  // My sources' and the device picker's card and icon well: device_picker_test
  // and my_sources_test render them on their pages
  'DeviceCard', 'DeviceWell',
  // the Helio key card (reads the keychain) and the Zepp sign-in route (a WebView)
  'HelioKeyCard', 'ZeppSignInScreen',
  // Find my band: whole pages (a Scaffold); find_band_test renders the view
  'FindBandScreen', 'FindBandView',
  // the travel plan: whole pages (a Scaffold); travel_plan_test renders the
  // view
  'TravelPlanScreen', 'TravelPlanView',
  // onboarding routes
  'BootSplash', 'WelcomeScreen', 'WelcomeView', 'PairingScreen', 'PairingView',
  'OnboardingPage',
  'ProfileSetupScreen', 'ProfileSetupView',
  // profile routes
  'ProfileHome', 'ProfileHomeView', 'AboutSettings', 'AboutView',
  // Notices and licences: Scaffold routes; the licence list reads Flutter's
  // LicenseRegistry
  'NoticesScreen', 'OpenSourceLicences',
  // Add sleep / edit time in bed: a sheet that reads the night's heart rate
  // and movement from the database
  'TimeInBedSheet',
  // Gesture primitives with no look of their own: whatever they wrap is what
  // the gallery shows (the time-in-bed chart, My Dashboard's cards).
  'SideDragAt', 'HoldDrag', 'TapAway',
  // The settings tree: each a Scaffold route of settings groups.
  'MyAccountSettings', 'AppSettings', 'ActivitySettings',
  'ActivityDetectionScreen', 'AiSettings', 'IntegrationsSettings',
  'UnitsSettings', 'PrivacySettings', 'LiveActivitySettings',
  'DeviceSettings', 'DeviceSettingsView',
  'YourDataSettings', 'YourDataView',
  'NotificationSettings', 'NotificationSettingsView', 'EditProfile',
  'EditProfileView', 'DataScreen', 'AlarmScreen', 'AlarmScreenView',
  'HeartRateSettingsScreen',
  // Reads the cross-day rollup and the armed alarm; the recommendation
  // dialog it opens is private.
  'SleepPlannerScreen',
  // Reads every metric's daily values through a TrendLoader (the database,
  // sessions and the cross-day rollup). Its rows have a gallery case.
  'TrendViewScreen', 'StressMonitorScreen',
  'ReportIssueScreen',
  // Scaffold routes over the database: the weight trend and its log sheet
  // (writes a reading), the healthspan page and the profile highlights.
  'WeightTrendScreen', 'LogWeightSheet',
  // AI settings → Memory: a Scaffold over the saved notes.
  'CoachMemoryScreen',
  // Opt-in image update (kFirmwareFlashEnabled): a Scaffold route that claims
  // the BLE link; firmware_flash_test drives its controller through a seam.
  'FirmwareFlashScreen',
  // The Health tab and Locus Age read the database and run a ticker forever;
  // the storage and import pages are Scaffold routes over the app state.
  'HealthTab', 'HealthTabView', 'LocusAgeScreen', 'TouchWatcher', 'StorageScreen',
  'WhoopImportScreen',
  'DataHighlightsScreen',
  // The profile's own top, its avatar, sheets and saved screen: routes and
  // sheets over the profile map, drawn by profile_header_test, edit_profile_test
  // and profile_photo_flow_test.
  'PfAvatar', 'ProfileGround', 'MyProfileHeader', 'ProfileHeaderView',
  'ProfileAction', 'GenderSheet',
  'CountrySheet', 'SetPhotoSheet', 'PhotoSavedScreen',
  // The two comparison cards need a TrendLoader (database reads) or a whole
  // WorkoutDetail; a gallery case would be a photograph of a fixture.
  'MyDevices', 'MyDevicesView', 'DeviceDetail', 'DeviceDetailView', 'RePair',
  // The strap-buzz relay picker: a Scaffold route over a live
  // NotificationRelay, whose list is whatever the OS notification stream has
  // handed us this session. `BandNotificationsView` is the pure half and is
  // what `band_notifications_test.dart` pumps.
  'BandNotifications', 'BandNotificationsView',
  // Both are Scaffold routes that read the database and ask the OS for a
  // permission on tap — a gallery case would either mock all of that or
  // trigger a real health-store prompt from a screenshot sweep.
  'PhoneImport', 'AutomationSettings',
  // The second-sensor pairing route. A Scaffold that owns a BLE scan, reads
  // the `device` table and asks CoreBluetooth whether AccessorySetupKit has
  // provisioned anything — a gallery case would be a photograph of a fixture,
  // and a screenshot sweep would start a real radio scan. `PairSensorView` is
  // the pure half and is what `pair_sensor_test.dart` pumps, at a real phone
  // width, in each of its states.
  'PairSensorScreen', 'PairSensorView',
  // The unified device picker — first pair, re-pair, and add-a-sensor now
  // all reach this one screen. Same reason as PairSensorScreen above (owns a
  // live BLE scan across every notify-class registry entry at once, reads
  // the `device` table, checks the iOS ASK gate on init) plus its own:
  // `PairingScreen` is one of its sub-routes, and a gallery case pushing
  // into that would try the SAME live-radio work a second time.
  // `DevicePickerView` is the pure half; `device_picker_test.dart` pumps it
  // in each of its states instead.
  'DevicePickerScreen', 'DevicePickerView',
  // The per-signal priority editor. A Scaffold route that reads AppState and
  // `signal_priority` on load (M6) — the gallery has no Provider<AppState>
  // above it, so a case would crash the sweep at its own postFrameCallback
  // rather than render a fixture. No pure half exists yet to pump instead
  // (there is nothing today to hand it — every install has one device); add
  // one and a gallery case together if that changes.
  'SignalPriorityScreen',
  // A wearable's numbers for today: a Scaffold route that reads the active
  // wearable, the day and the device's observations. `WearableDayView` is
  // the pure half and is what `wearable_numbers_test.dart` pumps.
  'WearableDayScreen', 'WearableDayView',
  // Home and Health's loader for the active wearable's cells: it reads the
  // database. `WearableCellsCard` is its pure half, and has a gallery case.
  'WearableCells',
  // A paired device's beta "use this device" switch: reads and flips the
  // device flags in the database, and opens a confirm sheet that re-derives.
  // Pumped off a real database by device_use_switch_test.dart.
  'DeviceUseSwitch',
  // Scaffold routes and a sheet that need the database, AppState, the network or
  // Health Connect, which a gallery sweep has none of: the battery chart reads
  // `band_battery`; the step-calibration walk test polls the live IMU and the
  // account screen talks to Google sign-in; the update dialog is a release
  // fetched from GitHub; the device comparison reads Health Connect.
  'BatteryDetailScreen', 'StepCalibrationScreen',
  'UpdateDialog', 'WatchCompareScreen',
  // The double-tap picker. A Scaffold route whose whole content is decided by
  // what the OS answered to a method channel, so a gallery case would be a
  // photograph of a fixture rather than of the screen. Rendered instead by
  // band_gestures_test.dart, at a real phone width, in both the has-native and
  // the native-unreachable state.
  'BandGestures', 'BandGesturesView',
  // The exercise page's records card and its line (strength_records_test).
  'RecordsHero', 'OneRmLine',
  // "I feel ill" on Home (illness_mode_test).
  'IllnessHomeCard', 'IllnessCardView',
  // Year in review, the health report and Reports' doors (year_review_test,
  // health_report_test).
  'YearReviewScreen', 'YearCard', 'HealthReportPicker', 'ReportDoor',
  // The goal app blocker: its settings page and the screen a blocked app
  // opens to (app_blocker_test renders the view).
  'AppBlockerSettings', 'AppBlockedScreen', 'AppBlockedView',
  // FULL-BLEED, so it is a screen element rather than a component: it takes
  // the whole window width back off its parent's padding via OverflowBox. The
  // gallery lays every case out in a ~179 logical-px cell, which is narrower
  // than the card's own copy needs — a golden of it there photographs the
  // fixture squeezing it, not the card. Covered instead by
  // `start_session_card_test.dart`, which renders it at a real phone width and
  // asserts the copy is not truncated and nothing overflows.
  // The dial screens and the parts only they use: laid out for the full page
  // (a ring as wide as the screen, week charts with fixed plots), so a gallery
  // cell would only be squeezing them. ui2_sleep_detail_test pumps them at 3.1x.
  'BehaviorInsightsScreen', 'BehaviorDetailsScreen', 'EditTimeInBedSheet',
  'DialScaffold', 'DialRing', 'CaretPanel', 'TierBar',
  'ValueDelta', 'DialInfo', 'HatchBar', 'WeekChart', 'WeekCard',
  // Behavior Insights' column heads, shared with the report's journal card.
  'ImpactHeader',
  // The weekly and monthly reports: dial-screen routes laid out for the full
  // page (three 100 pt rings across, cards at the page's width) that read
  // seven series and the journal. reports_test pumps them at 3.1x.
  'ReportsScreen', 'ReportScreen', 'ReportBody', 'ReportRow',
  // The calibration milestones and the onboarding page after it: Scaffold
  // routes. Their parts (MilestoneCard, NightPips, NightWheel) have gallery
  // cases, and calibration_test pumps both at a real phone width.
  'MilestonesScreen', 'WhatToExpectScreen',
  // Setup's four pages and their frame: full-screen routes laid out on their
  // reference at a phone's width. Their parts (SetupNext, SetupField, the
  // wheels, the pictures) have gallery cases. The Get Started section reads
  // its done flags from Prefs and opens routes; Home is its only host.
  'NamePage', 'BirthdayPage', 'BodyPage', 'SexPage', 'SetupFrame',
  'GetStartedSection',
  // CREATE SCHEDULE: a sheet's three steps at a phone's width, and its wake
  // time drum (three fixed columns under one band). The overlay a write runs
  // under is a full-screen route. tmp-free: schedule_flow_test pumps them.
  'AlarmEditorSheet', 'WakeTimeDrum', 'MarkChip', 'StatusOverlay',
  // tabs and drill-downs
  'HomeScreen', 'HealthScreen', 'WorkoutScreen', 'NutritionScreen', 'NutritionGoalsScreen', 'NutritionTrendsScreen',
  'WellnessScreen', 'MetricDetail', 'ReadinessDetail',
  'SleepDetail', 'SleepTab', 'CircadianDetail', 'DayStrainDetail',
  // HomeScreen sub-sections (screen subcomponents reading AppState,
  // repository data, or executing home navigation drill-downs)
  // My Dashboard's edit mode and its add sheet: dashboard_expanded_test
  // drives them through DashboardRows.
  'HomeSwipeAway', 'DashboardGrid', 'DashboardAddScreen', 'HomeDials',
  'HomeScoreDial',
  'HomeDeviceStatus', 'HomeSyncArrow', 'HomeMonitors',
  'HomeSectionHead', 'HomeMyDay', 'HomeActivityRow', 'HomeNoSleepRow',
  'HomeTonightsSleep',
  // The live heart rate and the five overnight vitals: owns the realtime-HR
  // stream while it is open and reads the day bundle and five series.
  'HealthMonitorScreen',
  'DayStepsDetail',

  // Reads the day bundle AND the raw beat store to draw one night's Poincaré
  // cloud — a gallery case would have to mock 27 000 beat intervals.
  'Beats',
  'Investigate',
  'JournalCompose', 'JournalFindings',
  // The journal's pencil sheet: a full-height route over the catalogue that
  // writes the owner's choice. Its row, BehaviorPickRow, has a gallery case.
  'SelectBehaviorsSheet',
  'LogFoodSheet', 'FoodAiSheet', 'CalmBreathing',
  // Where the hydration notification lands: a Scaffold route that reads and
  // writes the day's journal metrics. The one control on it — FieldStepper —
  // IS in the gallery.
  // The coach chat and its BYOK setup: Scaffold routes that own an engine, a
  // 120 s network call and the keychain. `CoachFigure` — the part a gallery can
  // actually hold — IS in it.
  'CoachScreen', 'CoachSetup', 'AiBriefingScreen',
  // The day-scoped Scaffold route: it resolves a day, then reads the bundle
  // plus three or four stores to fill it. Its BODY is what a gallery can hold
  // and is in it as a case — `timeline_day` and its empty and calibrating
  // states — along with the row component it is built out of.
  'DayTimelineScreen',
  // Two more day/history Scaffold routes. `NapsScreen` resolves a day, reads
  // the bundle AND `sleep_nap`, and every control on it writes an edit and
  // forces a re-derive; `FindingsLog` is a Scaffold over a recomputed history.
  // The ROWS both are built out of — `nap_row`, `nap_row_none`,
  // `nap_unjudged`, `finding_row`, `finding_row_plain` — are in the gallery.
  'NapsScreen', 'FindingsLog',
  // a live session — a stateful screen with a clock, per archetype
  'LiveShell', 'LiveTick', 'LiveMeasured', 'LiveStrength', 'LiveSwim',
  'LiveFlow', 'LiveMatch', 'LiveInterval',
  // the activity flow: pick → set up → do → summarise → share
  'ActivitySummary', 'ShareSheet',
  // The two write routes for a session the band did not capture as it
  // happened. Both are Scaffolds that read `sessions` / `workout_suggestions`
  // and write through the repo; the second also asks the OS for a date and a
  // time picker on tap. Covered by `log_workout_test.dart`, which pumps each
  // at a real phone width against injected rows.
  'IdentifyActivityScreen', 'LogWorkout',
  'DetectedActivitiesScreen', 'StrengthTrainerScreen', 'StrengthInfoScreen', 'StrengthArt', 'StrengthDumbbell', 'StrengthRecordScreen', 'StrengthWorkoutScreen', 'PlusMenu',
  'WindowEditor', 'WindowPreview',
  // A settings page of SetRow and SetDropdown, all in the gallery already;
  // covered by `ai_button_test.dart`.
  'AiButtonSettings',
  // The community's pages: they read a signed-in server session, which a
  // gallery cannot have. The leaderboard rules are in
  // `community_leaderboard_test.dart`; the avatar is in the gallery.
  'CommunityScreen', 'TeamScreen', 'MemberProfile',
  // The window chart's bpm gutter: drawn against the chart's own plot rect,
  // meaningless on its own.
  'WindowTicks',
  // A Home tile's picture: one painter per metric, drawn inside the tile (whose
  // own figure and semantics it never replaces).
  'DashTileArt', 'LoadSplitBar', 'MyDayStrip', 'CoachHere', 'CoachPill',
  // Strain's training readiness: reads five series, the load and the last
  // 72 h of sessions. Its body, TrainingReadinessView, is in the gallery.
  'TrainingReadinessCard',
  'TrainingStatusCard',
  // The frame those two bodies are drawn in; the gallery shows both of them.
  'TrainingCard',
  // The activity list is a sheet's whole page; the start screen owns the live
  // heart rate and opens a session.
  'ActivityChooser', 'StartActivityScreen',
  // A session's own screen and the day's heart rate: both read the band's
  // store, and the second turns the phone sideways.
  'WorkoutDetailScreen', 'NapDetailScreen', 'DayHeartScreen', // Full review/editor routes.
  // The first-run setup: one route whose pages and parts exist only inside
  // it, copied from the recorded reference flow. The account pages reopen
  // from My account and a reset link; nothing else uses them.
  'SetupFlow', 'AccountLaterScreen', 'NewPasswordScreen', 'FullTermsScreen',
  'EnvelopeArt', 'PhoneNoticeArt', 'FlowWelcomeView', 'FlowStoryView', 'FlowEmailView',
  'FlowModeSwitch', 'FlowError', 'FlowCreatePasswordView', 'FlowLogInView',
  'FlowAccountHelp', 'FlowTermsView', 'FlowHealthView', 'FlowRow',
  'FlowHcSetupView', 'FlowSourceRow',
  'FlowCapabilitiesView', 'FlowDeviceCard', 'FlowHrListView', 'FlowBrandView',
  'FlowChooseBandView', 'FlowConnectingView', 'FlowHistoryView',
  'FlowDoneView', 'FlowPage', 'FlowBar', 'FlowDashes', 'FlowCorner',
  'FlowHelp', 'FlowArrowFoot', 'FlowPill', 'FlowLink', 'FlowLabel',
  'FlowField', 'FlowRule', 'FlowNote', 'FlowRunBar',
  // A sheet that writes a custom activity type to Prefs; its parts
  // (AppField, RangeSegments, BigButton) are in the gallery.
  'CustomActivitySheet',
  // The review bar inside a detected nap's own screen.
  'NapReviewBar',
  // A route reading a year of the store: the recovery forecast, what moves
  // HRV and RHR, weekly hours by session. your_patterns_test pumps it.
  'YourPatternsScreen',
  // The sick period screen and one period's page: routes over IllnessMode's
  // history and a year of series. sick_period_test pumps both at 3.1x.
  'SickPeriodScreen', 'SickPeriodDetail',
  // The recap's parts, shared with the sick period and Your Patterns: laid
  // out for a full-width card (a 7-column grid of mornings, signal charts
  // across the page), so a gallery cell would only squeeze them. reports_test
  // and sick_period_test pump them at 3.1x.
  'RecapCard', 'RecapTitle', 'RecapDelta', 'RecapTile', 'CountChip',
  'MorningGrid', 'RecapBar', 'SignalChart', 'RecoveryBars',
  // the add-food flow: screens and the small private-ish parts they share
  'FoodResultScreen', 'FoodFixPage', 'FoodSearchScreen', 'QuickAddForm',
  'FoodAiOffCard', 'FoodChip', 'FoodMealChips', 'FoodPage', 'FoodCard',
  'FoodKicker', 'FoodAnalyzingPill', 'FoodGlyphDisc', 'FoodSplitBar',
  'FoodEmpty',
  // The Heart Screener (MG band ECG): its screens read the database or a
  // controller, and its parts are drawn by ecg_screens_test (renders)
  'HeartScreenerScreen', 'EcgReportsScreen', 'EcgDetailsScreen',
  'EcgCaptureScreen', 'EcgCaptureView', 'EcgHeader', 'EcgInfoButton',
  'EcgPage', 'EcgTile', 'EcgResultRows', 'EcgRowCard', 'EcgPreview',
  'HeartScreenerCard',
  // The strength workout flow: pages and their parts, drawn by strength_flow_test
  'SwBar',
  'SwBarButton',
  'SwPhaseRing',
  'SwHeart',
  'SwSetCard',
  'SwPeriodNote',
  'SwMark',
  'SwTabs',
  'SwKeypad',
  'SwRpeDialog',
  'SwSavingPage',
  'SwButton',
  'SwFoot',
  'SwDashed',
  'SwTile',
  'SwRow',
  'SwHandle',
  'SwAltSwipe',
  // Home's one-off "new in Locus" card.
  'PatternsNewsCard',
  'SummaryHero',
  'SummaryStatGrid',
  'SummaryCard',
  'SummaryCaption',
  // A set row's swipe-left Delete: only means anything around a live row.
  'SwipeToDelete',
  'SwCoachMark',
  'SwCheckPage',
  'SwCheckBody',
  'SwInput',
  'StrengthPickScreen',
  'CustomExerciseScreen',
  'ExerciseDetailScreen',
  'NameWorkoutScreen',
  'StrengthAiScreen',
  'WorkoutDetailsScreen',
  'RoutineExercisesScreen',
  'CountdownScreen',
};
