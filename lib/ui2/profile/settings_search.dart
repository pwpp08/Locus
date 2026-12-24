// Search over the settings tree: every page, and every option on it, found
// by what it is called, where it lives and the words people use for it.
//
// Matching, in order of rank: the title starts with the query, a word of the
// title does, the title holds it anywhere (inside another word too), the
// rest of the entry holds it, then the same with one letter wrong, missing,
// extra or two swapped. Nothing under three letters: one or two letters
// match half the tree and say nothing.

import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../blocker/app_blocker.dart' show AppBlocker;
import '../../health/health_read_access.dart' show healthSigned;
import '../screens/heart_rate_settings.dart' show HeartRateSettingsScreen;
import '../ui2.dart';
import 'alarm.dart' show AlarmScreen;
import 'app_blocker_settings.dart' show AppBlockerSettings;
import 'band_notifications.dart' show BandNotifications;
import 'data.dart' show DataScreen;
import 'device_settings.dart' show DeviceSettings;
import 'devices.dart' show MyDevices;
import 'find_band.dart' show FindBandScreen;
import 'gestures.dart' show BandGestures;
import 'import_hub.dart' show ImportHubScreen;
import 'profile.dart' show MoreRow, goto, moreGroup;
import 'report_issue.dart' show ReportIssueScreen;
import 'settings.dart'
    show
        AboutSettings,
        AiButtonSettings,
        AutomationSettings,
        NotificationSettings,
        YourDataSettings;
import 'settings_tree.dart'
    show
        ActivityDetectionScreen,
        ActivitySettings,
        AiSettings,
        AppSettings,
        IntegrationsSettings,
        LiveActivitySettings,
        MyAccountSettings,
        PrivacySettings,
        UnitsSettings;
import 'storage_screen.dart' show StorageScreen;
import 'whoop_import_screen.dart' show WhoopImportScreen;

/// One thing the search can find: a page, or an option on one.
class SettingsEntry {
  /// What the row is called.
  final String title;

  /// Where it lives, "App settings › Notifications".
  final String where;

  /// Other words for it, never shown.
  final String keys;

  final Widget Function() page;

  /// A page itself rather than an option on one.
  final bool isPage;

  const SettingsEntry(
    this.title,
    this.where,
    this.page, {
    this.keys = '',
    this.isPage = false,
  });
}

const _app = 'App settings';
const _act = 'App settings › Activity settings';
const _ai = 'App settings › AI settings';
const _notif = 'App settings › Notifications';
const _dev = 'Device settings';
const _data = 'App settings › Data export › Export and backup';

SettingsEntry _page(
  String title,
  String where,
  Widget Function() page, {
  String keys = '',
}) => SettingsEntry(title, where, page, keys: keys, isPage: true);

final bool _iphone = Platform.isIOS;

/// The tree, written out. A new settings row belongs here too.
final List<SettingsEntry> kSettingsIndex = [
  // ── pages ──
  _page(
    'My account',
    'Settings',
    () => const MyAccountSettings(),
    keys: 'profile name age height weight sex email community login',
  ),
  _page(
    'Device settings',
    'Settings',
    () => const DeviceSettings(),
    keys: 'band strap wearable battery firmware pair connect',
  ),
  _page('App settings', 'Settings', () => const AppSettings()),
  _page(
    'Privacy settings',
    'Settings',
    () => const PrivacySettings(),
    keys: 'data sharing telemetry consent',
  ),
  _page(
    'Activity settings',
    _app,
    () => const ActivitySettings(),
    keys: 'workout exercise sport',
  ),
  _page(
    'Activity detection',
    _act,
    () => const ActivityDetectionScreen(),
    keys: 'auto detect workout automatic',
  ),
  _page(
    'Heart rate settings',
    _act,
    () => const HeartRateSettingsScreen(),
    keys: 'hr zones resting max bpm pulse',
  ),
  _page(
    'Live activity',
    _act,
    () => const LiveActivitySettings(),
    keys: 'lock screen notification workout card',
  ),
  _page(
    'AI settings',
    _app,
    () => const AiSettings(),
    keys: 'coach assistant gemini model chat',
  ),
  _page(
    'AI button',
    '$_app › AI settings',
    () => const AiButtonSettings(),
    keys: 'orb coach floating',
  ),
  _page(
    'Data export',
    _app,
    () => const YourDataSettings(),
    keys: 'download csv backup',
  ),
  _page(
    'Export and backup',
    '$_app › Data export',
    () => const DataScreen(),
    keys: 'csv spreadsheet database backup restore import',
  ),
  _page(
    'Storage',
    '$_app › Data export',
    () => const StorageScreen(),
    keys: 'space disk database size',
  ),
  _page(
    'Integrations',
    _app,
    () => const IntegrationsSettings(),
    keys: 'health connect apple health google fit sync',
  ),
  _page(
    'Import your history',
    '$_app › Integrations',
    () => const ImportHubScreen(),
    keys: 'import file data',
  ),
  _page(
    'Import WHOOP data',
    '$_app › Integrations',
    () => const WhoopImportScreen(),
    keys: 'whoop export',
  ),
  _page(
    _iphone ? 'Shortcuts' : 'Tasker and Shortcuts',
    '$_app › Integrations',
    () => const AutomationSettings(),
    keys: 'automation intents',
  ),
  _page(
    'Notifications',
    _app,
    () => const NotificationSettings(),
    keys: 'alerts reminders buzz quiet',
  ),
  _page(
    'Units and time',
    _app,
    () => const UnitsSettings(),
    keys: 'metric imperial km miles clock 24h 12h',
  ),
  _page(
    'About',
    'Settings',
    () => const AboutSettings(),
    keys: 'version update licences',
  ),
  _page(
    'Report an issue',
    'Settings',
    () => const ReportIssueScreen(),
    keys: 'bug feedback problem log',
  ),
  _page(
    'Other devices',
    _dev,
    () => const MyDevices(),
    keys: 'sensor chest strap watch scale',
  ),
  if (!_iphone) _page(
    'Band buzzes',
    _dev,
    () => const BandNotifications(),
    keys: 'vibration haptic relay notifications',
  ),
  _page(
    'Find my band',
    _dev,
    () => const FindBandScreen(),
    keys: 'lost locate',
  ),
  if (AppBlocker.supported)
    _page(
      'App blocker',
      _app,
      () => const AppBlockerSettings(),
      keys: 'block apps goal steps strain focus',
    ),
  _page(
    'Double-tap',
    _dev,
    () => const BandGestures(),
    keys: 'gesture tap action',
  ),
  _page(
    'Alarm',
    'Settings',
    () => const AlarmScreen(),
    keys: 'wake smart alarm',
  ),

  // ── options ──
  SettingsEntry(
    'Live activity',
    'Live activity',
    () => const LiveActivitySettings(),
    keys: 'switch on off',
  ),
  if (!_iphone) SettingsEntry(
    'Status bar chip',
    '$_act › Live activity',
    () => const LiveActivitySettings(),
    keys: 'now bar android 16 promoted',
  ),
  if (!_iphone) SettingsEntry(
    'Live alerts',
    '$_act › Live activity',
    () => const LiveActivitySettings(),
    keys: 'live updates promoted oneplus oxygen',
  ),
  SettingsEntry(
    'Manual heart rate zones',
    '$_act › Heart rate settings',
    () => const HeartRateSettingsScreen(),
    keys: 'zone min max',
  ),
  SettingsEntry(
    'Resting heart rate',
    '$_act › Heart rate settings',
    () => const HeartRateSettingsScreen(),
    keys: 'rhr',
  ),
  SettingsEntry(
    'Max heart rate',
    '$_act › Heart rate settings',
    () => const HeartRateSettingsScreen(),
    keys: 'maximum hrmax',
  ),
  SettingsEntry(
    'AI features',
    _ai,
    () => const AiSettings(),
    keys: 'switch on off',
  ),
  SettingsEntry(
    'Memory',
    _ai,
    () => const AiSettings(),
    keys: 'remember coach',
  ),
  SettingsEntry('Emojis', _ai, () => const AiSettings()),
  SettingsEntry('My memory', _ai, () => const AiSettings()),
  SettingsEntry(
    'Daily outlook',
    _ai,
    () => const AiSettings(),
    keys: 'briefing morning length',
  ),
  SettingsEntry(
    'Food',
    _ai,
    () => const AiSettings(),
    keys: 'nutrition photo model',
  ),
  SettingsEntry('Automatic reviews', _ai, () => const AiSettings()),
  SettingsEntry(
    'Provider',
    _ai,
    () => const AiSettings(),
    keys: 'api key gemini model',
  ),
  SettingsEntry(
    'Show the button',
    '$_ai › AI button',
    () => const AiButtonSettings(),
  ),
  SettingsEntry(
    'Export as spreadsheets',
    _data,
    () => const DataScreen(),
    keys: 'csv excel',
  ),
  SettingsEntry(
    'Export heart rate, minute by minute',
    _data,
    () => const DataScreen(),
    keys: 'hr csv',
  ),
  SettingsEntry(
    'Export the database',
    _data,
    () => const DataScreen(),
    keys: 'sqlite',
  ),
  SettingsEntry(
    'Export an encrypted backup',
    _data,
    () => const DataScreen(),
    keys: 'password',
  ),
  SettingsEntry(
    'Automatic backup',
    _data,
    () => const DataScreen(),
    keys: 'how often folder schedule',
  ),
  SettingsEntry('Back up now', _data, () => const DataScreen()),
  SettingsEntry('Import a file', _data, () => const DataScreen()),
  SettingsEntry(
    'Re-analyze everything',
    _data,
    () => const DataScreen(),
    keys: 'rebuild recompute reanalyse',
  ),
  if (healthSigned) SettingsEntry(
    'Write to health store',
    '$_app › Integrations',
    () => const IntegrationsSettings(),
    keys: 'health connect apple health',
  ),
  SettingsEntry(
    'Units',
    '$_app › Units and time',
    () => const UnitsSettings(),
    keys: 'metric imperial',
  ),
  SettingsEntry(
    'Time format',
    '$_app › Units and time',
    () => const UnitsSettings(),
    keys: '24 hour 12 hour clock',
  ),
  SettingsEntry(
    'Crash reports',
    'Privacy settings',
    () => const PrivacySettings(),
    keys: 'telemetry',
  ),
  SettingsEntry(
    'Contribute my health data',
    'Privacy settings',
    () => const PrivacySettings(),
    keys: 'share upload research',
  ),
  SettingsEntry(
    'App updates',
    'About',
    () => const AboutSettings(),
    keys: 'check for updates automatically',
  ),
  SettingsEntry('Developer mode', 'About', () => const AboutSettings()),
  SettingsEntry(
    'Notices and licences',
    'About',
    () => const AboutSettings(),
    keys: 'open source',
  ),
  if (!_iphone) SettingsEntry(
    'Buzz on app notifications',
    '$_dev › Band buzzes',
    () => const BandNotifications(),
    keys: 'relay calls',
  ),
  if (!_iphone) SettingsEntry(
    'Incoming calls',
    '$_dev › Band buzzes',
    () => const BandNotifications(),
  ),
  for (final (t, k) in const [
    ('Health exceptions', 'anomaly alert'),
    ('Recovery ready', 'morning'),
    ('Band alerts', 'battery disconnected'),
    ('Alarm not confirmed', ''),
    ('No-alarm check-in', ''),
    ('Detected workouts', 'activity'),
    ('Detected naps', 'sleep'),
    ('HR zone alert', 'heart rate'),
    ('Movement nudge', 'inactivity sitting'),
    ('Step goal alerts', 'steps'),
    ('Wind-down', 'bedtime'),
    ('Medication reminders', 'pills meds'),
    ('Daily check-in', 'journal'),
    ('Water reminder', 'hydration drink'),
    ('Quiet hours', 'do not disturb silent night'),
  ])
    SettingsEntry(t, _notif, () => const NotificationSettings(), keys: k),
];

// ── matching ──

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[áàâä]'), 'a')
    .replaceAll(RegExp(r'[éèêë]'), 'e')
    .replaceAll(RegExp(r'[íìîï]'), 'i')
    .replaceAll(RegExp(r'[óòôöő]'), 'o')
    .replaceAll(RegExp(r'[úùûüű]'), 'u')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

/// Optimal string alignment distance: insertions, deletions, substitutions
/// and swaps of two neighbours each cost one.
int _osa(String a, String b) {
  final m = a.length, n = b.length;
  var d = List.generate(m + 1, (i) => List<int>.filled(n + 1, 0));
  for (var i = 0; i <= m; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= n; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= m; i++) {
    for (var j = 1; j <= n; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var v = d[i - 1][j] + 1;
      if (d[i][j - 1] + 1 < v) v = d[i][j - 1] + 1;
      if (d[i - 1][j - 1] + cost < v) v = d[i - 1][j - 1] + cost;
      if (i > 1 &&
          j > 1 &&
          a[i - 1] == b[j - 2] &&
          a[i - 2] == b[j - 1] &&
          d[i - 2][j - 2] + 1 < v) {
        v = d[i - 2][j - 2] + 1;
      }
      d[i][j] = v;
    }
  }
  return d[m][n];
}

/// Whether [t] is one edit from some stretch of a word of [text].
bool _nearIn(String t, String text) {
  final n = t.length;
  for (final w in text.split(' ')) {
    for (var len = n - 1; len <= n + 1; len++) {
      if (len < 2 || len > w.length) continue;
      for (var i = 0; i + len <= w.length; i++) {
        final part = w.substring(i, i + len);
        // A three-letter query keeps its first letter: one edit in three
        // letters otherwise matches a third of the dictionary.
        if (n <= 3 && part[0] != t[0]) continue;
        if (_osa(t, part) <= 1) return true;
      }
    }
  }
  return false;
}

/// How well [query] fits [e], lower is better; null when it does not.
/// Every word of the query must fit somewhere.
int? settingsScore(String query, SettingsEntry e) {
  final q = _norm(query);
  if (q.replaceAll(' ', '').length < 3) return null;
  final title = _norm(e.title);
  final rest = _norm('${e.where} ${e.keys}');
  if (title.startsWith(q)) return e.isPage ? 0 : 1;
  var total = 2;
  for (final t in q.split(' ')) {
    if (t.isEmpty) continue;
    final int s;
    if (title.split(' ').any((w) => w.startsWith(t))) {
      s = 1;
    } else if (title.contains(t)) {
      s = 2;
    } else if (rest.split(' ').any((w) => w.startsWith(t))) {
      s = 3;
    } else if (rest.contains(t)) {
      s = 4;
    } else if (t.length >= 3 && _nearIn(t, title)) {
      s = 5;
    } else if (t.length >= 3 && _nearIn(t, rest)) {
      s = 7;
    } else {
      return null;
    }
    total += s;
  }
  return total + (e.isPage ? 0 : 1);
}

/// The entries [query] finds, best first; empty under three letters.
List<SettingsEntry> searchSettings(String query, [List<SettingsEntry>? index]) {
  final scored = <(int, SettingsEntry)>[];
  for (final e in index ?? kSettingsIndex) {
    final s = settingsScore(query, e);
    if (s != null) scored.add((s, e));
  }
  scored.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : a.$2.title.compareTo(b.$2.title);
  });
  // An option and its page can both match the same words; one row each.
  final seen = <String>{};
  return [
    for (final (_, e) in scored)
      if (seen.add('${e.title}|${e.where}')) e,
  ];
}

// ── the field and the results ──

/// The More tab's list with a search field over it: three letters or more
/// and the list gives way to what they find, as they are typed.
class SettingsSearch extends StatefulWidget {
  final EdgeInsetsGeometry padding;
  final List<Widget> children;

  /// Over the field (the update notice); it brings its own gap below.
  final Widget? header;

  const SettingsSearch({
    super.key,
    required this.padding,
    required this.children,
    this.header,
  });

  @override
  State<SettingsSearch> createState() => _SettingsSearchState();
}

class _SettingsSearchState extends State<SettingsSearch> {
  final _ctl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  bool get _searching => _norm(_q).replaceAll(' ', '').length >= 3;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final field = Container(
      constraints: const BoxConstraints(minHeight: S.tap),
      padding: const EdgeInsets.symmetric(horizontal: S.x4),
      decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
      child: Row(
        children: [
          Icon(LucideIcons.search, size: I.sm, color: p.ink3),
          const SizedBox(width: S.x2),
          Expanded(
            child: Semantics(
              label: 'Search settings',
              textField: true,
              child: AppField(
                controller: _ctl,
                autofocus: false,
                bare: true,
                hint: 'Search settings',
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
          ),
          if (_q.isNotEmpty)
            Pressable(
              semanticLabel: 'Clear the search',
              onTap: () => setState(() {
                _ctl.clear();
                _q = '';
              }),
              child: SizedBox.square(
                dimension: S.tap,
                child: Icon(LucideIcons.x, size: I.sm, color: p.ink3),
              ),
            ),
        ],
      ),
    );
    final List<Widget> body;
    if (!_searching) {
      body = [
        if (_q.trim().isNotEmpty) ...[
          const SizedBox(height: S.x3),
          Text(
            'Keep typing: three letters or more.',
            style: F.cap.copyWith(color: p.ink3),
          ),
        ],
        ...widget.children,
      ];
    } else {
      final found = searchSettings(_q);
      body = [
        const SizedBox(height: S.x2),
        if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x8),
            child: Column(
              children: [
                Icon(LucideIcons.searchX, size: I.lg, color: p.ink3),
                const SizedBox(height: S.x3),
                Text(
                  'No setting matches “${_q.trim()}”',
                  textAlign: TextAlign.center,
                  style: F.body.copyWith(color: p.ink3),
                ),
              ],
            ),
          )
        else
          moreGroup(c, '${found.length} found', [
            for (final e in found.take(40))
              MoreRow(
                e.isPage ? LucideIcons.folder : LucideIcons.sliders,
                e.title,
                sub: e.where,
                onTap: () => goto(c, e.page()),
              ),
          ]),
      ];
    }
    return ListView(
      padding: widget.padding,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        const SizedBox(height: S.x2),
        ?widget.header,
        field,
        ...body,
      ],
    );
  }
}
