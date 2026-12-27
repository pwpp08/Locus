// Integrations and the Strava connection, laid out on the reference flow
// "Connecting to Strava" (Whoop/refs/strava_flow): the Integrations list with
// its Connected / Not connected sections, the Strava page (what connecting
// shares, LEARN MORE, CONNECT, PRIVACY POLICY), SUCCESS, the connected page
// (import and auto-share switches, SELECT ACTIVITIES, DISCONNECT) and the
// activity picker (search, all, popular, A to Z, SAVE ACTIVITIES).
//
// Kept ours: the dark grounds, our white button and its rounded rectangle,
// and no green on words (the connected tick is green, its word is not). No
// photo behind the Strava page's header, by the person's choice.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../import/strava_import.dart';
import '../../import/strava_share.dart';
import '../../health/health_import_state.dart';
import '../activity/catalogue.dart' show Activity, allActivities;
import '../screens/status_overlay.dart' show runWithStatus;
import '../ui2.dart';
import 'profile.dart' show goto, moreCard, setRowTitle;
import 'settings.dart' show settingsGround;

/// The section heading the reference draws: grey spaced caps and a hairline
/// running on to the right edge.
class _RuleHead extends StatelessWidget {
  final String text;
  const _RuleHead(this.text);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.only(top: S.x6, bottom: S.x3),
      child: Row(
        children: [
          Text(text.toUpperCase(), style: ST.head.copyWith(color: p.ink2)),
          const SizedBox(width: S.x3),
          Expanded(
            child: Container(height: 1, color: p.ink.withValues(alpha: .12)),
          ),
        ],
      ),
    );
  }
}

/// The ticked square: green with a dark check (connected, and in the picker
/// white with a dark check, its outline when not ticked).
class _Tick extends StatelessWidget {
  final bool on;
  const _Tick(this.on);
  static const size = S.x6 + S.x1;

  @override
  Widget build(BuildContext c) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: on ? DC.pure : null,
          border: on ? null : Border.all(color: DC.ink2, width: 1.6),
          borderRadius: BorderRadius.circular(size * .22),
        ),
        child: on
            ? Icon(LucideIcons.check, size: size * .66, color: DC.bgFoot)
            : null,
      );
}

/// The connected tick: a dim green square with a green check.
class _ConnectedTick extends StatelessWidget {
  const _ConnectedTick();

  @override
  Widget build(BuildContext c) => Container(
        width: S.x6,
        height: S.x6,
        decoration: BoxDecoration(
          color: C.optimal.withValues(alpha: .22),
          borderRadius: BorderRadius.circular(S.x1),
        ),
        child: const Icon(LucideIcons.check, size: I.sm, color: C.optimal),
      );
}

/// Strava's place in a list: a mountain glyph (not Strava's own mark).
Widget stravaGlyph(Color tint, double size) =>
    Icon(LucideIcons.mountain, size: size, color: tint);

// ══════════════════ INTEGRATIONS ══════════════════

/// Settings › Integrations: the phone's health store on a card of its own at
/// the top, then each service under Connected or Not connected.
class IntegrationsScreen extends StatefulWidget {
  /// The health store's own page, opened from the top card; null without one.
  final Widget? healthStore;
  final String storeName;

  /// Our other ways in, under the services.
  final List<Widget> more;
  const IntegrationsScreen({
    super.key,
    required this.healthStore,
    required this.storeName,
    this.more = const [],
    this.account,
  });

  /// The account to read; the phone's own when null (a render passes one).
  final StravaAccount? account;

  @override
  State<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends State<IntegrationsScreen> {
  late final _strava = widget.account ?? StravaAccount();
  bool? _on;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final on = await _strava.connected();
    if (mounted) setState(() => _on = on);
  }

  Future<void> _openStrava() async {
    await goto(context, StravaScreen(account: widget.account));
    await _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final strava = Pressable(
      semanticLabel: _on == true ? 'Strava, connected' : 'Strava',
      onTap: _openStrava,
      child: Container(
        constraints: const BoxConstraints(minHeight: ST.rowH),
        padding: const EdgeInsets.symmetric(horizontal: ST.inset),
        decoration: moreCard(p),
        child: Row(children: [
          SizedBox(
              width: I.lg + S.x1,
              child: Center(child: stravaGlyph(ST.glyph, I.lg))),
          const SizedBox(width: S.x5),
          Expanded(
            child: Text('STRAVA', style: setRowTitle(p)),
          ),
          if (_on == true) const _ConnectedTick(),
        ]),
      ),
    );
    return settingsGround(
      c,
      Column(children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: S.x4),
          child: NavBar('Integrations'),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
                ST.margin, S.x2, ST.margin, S.x10),
            children: [
              if (widget.healthStore case final store?)
                _StoreCard(
                  name: widget.storeName,
                  onTap: () => goto(c, store),
                ),
              if (_on != null) ...[
                _RuleHead(_on! ? 'Connected' : 'Not connected'),
                strava,
              ],
              if (widget.more.isNotEmpty) ...[
                const _RuleHead('More'),
                for (var i = 0; i < widget.more.length; i++) ...[
                  if (i > 0) const SizedBox(height: ST.gap),
                  widget.more[i],
                ],
              ],
            ],
          ),
        ),
      ]),
    );
  }
}

/// The health store's card at the top of Integrations: taller than a row,
/// its name low on the left, a chevron on the right.
class _StoreCard extends StatelessWidget {
  final String name;
  final VoidCallback onTap;
  const _StoreCard({required this.name, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      semanticLabel: name,
      onTap: onTap,
      child: Container(
        height: S.x16 + S.x12 + S.x1,
        padding: const EdgeInsets.fromLTRB(ST.inset, 0, ST.inset, S.x5),
        decoration: BoxDecoration(
          borderRadius: R.rLg,
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              Color.alphaBlend(p.ink.withValues(alpha: .10), ST.face),
              ST.face,
            ],
          ),
        ),
        child: Stack(children: [
          Positioned(
            right: S.x8,
            top: S.x4,
            child: Icon(LucideIcons.heart,
                size: S.x12, color: p.ink.withValues(alpha: .07)),
          ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Row(children: [
              Container(
                width: S.x6 + S.x1,
                height: S.x6 + S.x1,
                decoration: BoxDecoration(
                  color: p.ink.withValues(alpha: .2),
                  borderRadius: BorderRadius.circular(S.x1 + S.half),
                ),
                child: Icon(LucideIcons.heart, size: I.sm, color: p.ink),
              ),
              const SizedBox(width: S.x4),
              Expanded(
                child: Text(name.toUpperCase(), style: setRowTitle(p)),
              ),
              Icon(LucideIcons.chevronRight, size: I.md, color: p.ink),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ══════════════════ STRAVA ══════════════════

const _kStravaPrivacy = 'https://www.strava.com/legal/privacy';

/// The Strava page: what connecting does and CONNECT, or, once connected,
/// the import and sharing choices and DISCONNECT.
class StravaScreen extends StatefulWidget {
  /// The account to use; the phone's own when null (a render passes one).
  final StravaAccount? account;
  const StravaScreen({super.key, this.account});

  @override
  State<StravaScreen> createState() => _StravaScreenState();
}

class _StravaScreenState extends State<StravaScreen> {
  late final _acct = widget.account ?? StravaAccount();
  bool? _on;
  bool _import = true, _share = false;
  Set<String>? _types;
  DateTime? _last;
  String? _note;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final on = await _acct.connected();
    final imp = await StravaPrefs.importOn();
    final share = await StravaPrefs.shareOn();
    final types = await StravaPrefs.shareTypes();
    final last = await lastImportAt(HealthImport.strava);
    if (!mounted) return;
    setState(() {
      _on = on;
      _import = imp;
      _share = share;
      _types = types;
      _last = last;
    });
  }

  /// CONNECT: the person's own Strava API app first when there is none,
  /// then Strava's sign-in, then SUCCESS and the first import.
  Future<void> _connect() async {
    final cred = await _acct.credentials();
    if (!mounted) return;
    if (cred == null) {
      final saved = await _setUp(context, _acct);
      if (!saved || !mounted) return;
    }
    String? err;
    final ok = await runWithStatus(
      context,
      working: 'CONNECTING',
      workingLine: 'Finish signing in on Strava',
      done: 'SUCCESS',
      doneLine: 'Strava connected',
      task: () async {
        err = await _acct.signIn();
        if (err != null) throw StateError(err!);
      },
    );
    if (!mounted) return;
    setState(() => _note = ok ? null : (err ?? 'Strava did not connect.'));
    if (ok) {
      // A fresh connection reads at once rather than waiting six hours.
      unawaited(_acct.sync().then((_) => _load()));
    }
    await _load();
  }

  Future<void> _disconnect() async {
    final yes = await confirmRemove(
      context,
      title: 'Disconnect Strava?',
      body: 'Activities already brought in stay. Nothing more is imported '
          'or shared.',
      remove: 'Disconnect',
    );
    if (!yes) return;
    await _acct.signOut();
    await StravaPrefs.setShare(false);
    if (mounted) setState(() => _note = null);
    await _load();
  }

  Future<void> _setImport(bool v) async {
    await StravaPrefs.setImport(v);
    if (!mounted) return;
    setState(() => _import = v);
    if (v) {
      setState(() => _busy = true);
      final r = await _acct.sync();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _note = r.error;
      });
      await _load();
    }
  }

  Future<void> _setShare(bool v) async {
    final write = await _acct.canWrite();
    if (!mounted) return;
    if (v && !write) {
      // The connection predates sharing, or uploading was unticked: ask
      // Strava again, this time for both.
      final again = await AppDialog.show(
        context,
        title: 'Allow uploads',
        body: 'Strava needs your permission to add activities. Sign in again '
            'and keep "Upload your activities" ticked.',
        primary: 'Continue',
        secondary: 'Cancel',
      );
      if (again != DialogChoice.primary || !mounted) return;
      await _connect();
      if (!await _acct.canWrite()) {
        if (mounted) {
          setState(() => _note = 'Uploads were not allowed on Strava.');
        }
        return;
      }
    }
    await StravaPrefs.setShare(v);
    if (mounted) setState(() => _share = v);
  }

  Future<void> _pick() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => StravaActivitiesScreen(initial: _types),
    ));
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final on = _on;
    final body = ST.prose.copyWith(color: p.ink.withValues(alpha: .88));
    final bottom = MediaQuery.paddingOf(c).bottom;
    return Scaffold(
      backgroundColor: DC.bgFoot,
      body: PageGround(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [ST.connectTop, ST.connectMid, DC.bgFoot],
            stops: [0, .32, .7],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: S.x4),
              child: NavBar(''),
            ),
            Expanded(
              child: on == null
                  ? const SizedBox.shrink()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                          ST.margin, S.x4, ST.margin, S.x8),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: stravaGlyph(p.ink, S.x10),
                        ),
                        const SizedBox(height: S.x4),
                        Text('Strava', style: HI.big.copyWith(color: p.ink)),
                        const SizedBox(height: S.x5),
                        if (on) ...[
                          Row(children: [
                            const _ConnectedTick(),
                            const SizedBox(width: S.x3),
                            Text('CONNECTED',
                                style: ST.head.copyWith(color: p.ink)),
                          ]),
                          const SizedBox(height: S.x6),
                          Text('Your Locus and Strava accounts are connected.',
                              style: body),
                          const SizedBox(height: S.x4),
                          Text(
                            'Bring your Strava activities in, share the '
                            'workouts you track here to Strava as they '
                            'finish, and choose which kinds go.',
                            style: body,
                          ),
                          const SizedBox(height: S.x5),
                          Container(
                              height: 1, color: p.ink.withValues(alpha: .12)),
                          _SwitchLine(
                            'Import activities from Strava',
                            _import,
                            _setImport,
                            sub: _busy
                                ? 'Reading Strava…'
                                : _last == null
                                    ? null
                                    : 'Last read ${relativeAgo(_last!)}',
                          ),
                          _SwitchLine('Automatically share to Strava', _share,
                              _setShare),
                          const SizedBox(height: S.x2),
                          _SelectRow(types: _types, onTap: _pick),
                        ] else ...[
                          Text(
                            'Connect your Locus account to Strava to share '
                            'and import activity data.',
                            style: body,
                          ),
                          const SizedBox(height: S.x4),
                          Text(
                            'When enabled, Locus may share your workouts with '
                            'Strava: their kind, start and length, the route '
                            'and heart rate when recorded, strain and '
                            'calories. Strava\'s privacy policy governs how '
                            'this data is used. Your Strava activities can '
                            'also be imported into Locus.',
                            style: body,
                          ),
                          const SizedBox(height: S.x4),
                          Text(
                            'Do you authorize Locus to share data with and '
                            'import data from Strava? You can disconnect at '
                            'any time in Integrations.',
                            style: body,
                          ),
                          const SizedBox(height: S.x6),
                          _LinkArrow('LEARN MORE',
                              onTap: () => _learnMore(c, _acct)),
                        ],
                        if (_note != null) ...[
                          const SizedBox(height: S.x5),
                          Text(_note!,
                              style: F.cap.copyWith(
                                  color: C.strainDown, height: 1.4)),
                        ],
                      ],
                    ),
            ),
            if (on != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                    ST.margin + S.x4, S.x2, ST.margin + S.x4, bottom + S.x5),
                child: Column(children: [
                  if (on)
                    BigButton('DISCONNECT', outline: true, onTap: _disconnect)
                  else ...[
                    BigButton('CONNECT', onTap: _connect),
                    const SizedBox(height: S.x4),
                    Pressable(
                      semanticLabel: 'Strava privacy policy',
                      onTap: () => launchUrl(Uri.parse(_kStravaPrivacy),
                          mode: LaunchMode.externalApplication),
                      child: Padding(
                        padding: const EdgeInsets.all(S.x2),
                        child: Text('PRIVACY POLICY',
                            style: ST.head.copyWith(color: p.ink)),
                      ),
                    ),
                  ],
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// "2 h ago", "3 days ago", "just now".
String relativeAgo(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  final days = d.inDays;
  return days == 1 ? 'yesterday' : '$days days ago';
}

/// A sentence with its switch on the right, as the connected page's two.
class _SwitchLine extends StatelessWidget {
  final String title;
  final String? sub;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchLine(this.title, this.value, this.onChanged, {this.sub});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      semanticLabel: title,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: F.body
                        .copyWith(color: p.ink, fontWeight: FontWeight.w500)),
                if (sub != null) ...[
                  const SizedBox(height: S.half),
                  Text(sub!, style: F.cap.copyWith(color: p.ink3)),
                ],
              ],
            ),
          ),
          AppSwitch(value, onChanged, semanticLabel: title),
        ]),
      ),
    );
  }
}

/// SELECT ACTIVITIES with what is chosen under it, on a card, and a chevron.
class _SelectRow extends StatelessWidget {
  final Set<String>? types;
  final VoidCallback onTap;
  const _SelectRow({required this.types, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final names = types == null
        ? null
        : [
            for (final a in allActivities)
              if (types!.contains(activityKeyOf(a.name))) a.displayName(c),
          ];
    final sub = names == null
        ? 'All activities'
        : names.isEmpty
            ? 'None'
            : names.length <= 3
                ? names.join(', ')
                : '${names.take(3).join(', ')} +${names.length - 3} more';
    return Pressable(
      semanticLabel: 'Select activities: $sub',
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x3, S.x4),
        decoration: moreCard(p),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SELECT ACTIVITIES', style: setRowTitle(p)),
                const SizedBox(height: S.x1),
                Text(sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ST.sub.copyWith(color: p.ink2)),
              ],
            ),
          ),
          Icon(LucideIcons.chevronRight, size: I.md, color: p.ink),
        ]),
      ),
    );
  }
}

/// Spaced caps with an arrow after them: LEARN MORE →.
class _LinkArrow extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _LinkArrow(this.label, {required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Align(
      alignment: Alignment.centerLeft,
      child: Pressable(
        semanticLabel: label,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: ST.head.copyWith(color: p.ink)),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.arrowRight, size: I.md, color: p.ink),
          ]),
        ),
      ),
    );
  }
}

/// What connecting needs and does, in a sheet.
void _learnMore(BuildContext c, StravaAccount acct) {
  AppSheet.show<void>(
    c,
    title: 'Strava and Locus',
    child: Builder(builder: (sc) {
      final p = P.of(sc);
      final t = F.body.copyWith(color: p.ink2, height: 1.45);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Imported activities show in your history with Strava named, '
            'count toward your week, and never change your strain, '
            'recovery or records.',
            style: t,
          ),
          const SizedBox(height: S.x3),
          Text(
            'Shared workouts go up as they finish: with their route and '
            'heart rate when the workout recorded one, otherwise as a manual '
            'activity. Only the kinds you pick are shared.',
            style: t,
          ),
          const SizedBox(height: S.x3),
          Text(
            acct.bakedIn
                ? 'You sign in on Strava. Locus keeps only a token on this '
                    'phone.'
                : 'Strava lets an app in only through an API app of its '
                    'own. Locus is open source, so you make a free one '
                    'once (about a minute) and CONNECT walks you through it.',
            style: t,
          ),
        ],
      );
    }),
  );
}

/// The person's own Strava API app: the three steps and the two boxes.
/// True when they saved one.
Future<bool> _setUp(BuildContext context, StravaAccount acct) async {
  final id = TextEditingController(), secret = TextEditingController();
  var saved = false;
  await AppSheet.show<void>(context,
      title: 'Set up Strava',
      child: Builder(builder: (sc) {
        final p = P.of(sc);
        Widget step(String n, String t) => Padding(
              padding: const EdgeInsets.only(bottom: S.x2),
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                        width: S.x6,
                        child: Text(n, style: F.cap.copyWith(color: p.ink3))),
                    Expanded(
                        child: Text(t,
                            style:
                                F.cap.copyWith(color: p.ink, height: 1.5))),
                  ]),
            );
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              step('1',
                  'In a browser, open strava.com/settings/api and create an app. Any name works.'),
              step('2',
                  'Set its Authorization Callback Domain to strava-callback'),
              step('3',
                  'Copy its Client ID and Client Secret into the two boxes below.'),
              const SizedBox(height: S.x3),
              AppField(
                  label: 'Client ID',
                  controller: id,
                  keyboardType: TextInputType.number,
                  autocorrect: false),
              const SizedBox(height: S.x3),
              AppField(
                  label: 'Client Secret',
                  controller: secret,
                  obscure: true,
                  autocorrect: false,
                  enableSuggestions: false),
              const SizedBox(height: S.x4),
              BigButton('SAVE', compact: true, fill: true, onTap: () async {
                if (id.text.trim().isEmpty || secret.text.trim().isEmpty) {
                  return;
                }
                await acct.saveCredentials(id.text, secret.text);
                saved = true;
                if (sc.mounted) Navigator.of(sc).pop();
              }),
            ]);
      }));
  return saved;
}

// ══════════════════ SELECT ACTIVITIES ══════════════════

/// The kinds the reference lists as popular on Strava, in its order.
const kStravaPopular = [
  'cycling',
  'functional',
  'running',
  'swimming',
  'walking',
];

/// Which kinds are shared: search, ALL ACTIVITIES, the popular five, then
/// every kind A to Z, and SAVE ACTIVITIES. Pops true when saved.
class StravaActivitiesScreen extends StatefulWidget {
  /// The kinds ticked now; null is all of them.
  final Set<String>? initial;
  const StravaActivitiesScreen({super.key, this.initial});

  @override
  State<StravaActivitiesScreen> createState() => _StravaActivitiesScreenState();
}

class _StravaActivitiesScreenState extends State<StravaActivitiesScreen> {
  late final List<Activity> _all = [
    for (final a in allActivities)
      if (a.name.toLowerCase() != 'custom activity') a,
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  late final Set<String> _keys = {for (final a in _all) activityKeyOf(a.name)};
  late Set<String> _on = widget.initial == null
      ? {..._keys}
      : {...widget.initial!.where(_keys.contains)};
  final _search = TextEditingController();
  String _q = '';

  bool get _allOn => _on.length == _keys.length;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _flip(String k) => setState(() {
        if (!_on.remove(k)) _on.add(k);
      });

  Future<void> _save() async {
    final keys = _allOn ? null : {..._on};
    final ok = await runWithStatus(
      context,
      working: 'SAVING',
      done: 'SUCCESS',
      doneLine: 'Strava settings saved',
      task: () => StravaPrefs.setShareTypes(keys),
    );
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final bottom = MediaQuery.paddingOf(c).bottom;
    final q = _q.trim().toLowerCase();
    bool match(Activity a) =>
        q.isEmpty || a.displayName(c).toLowerCase().contains(q);
    final popular = [
      for (final k in kStravaPopular)
        ?_all.where((a) => activityKeyOf(a.name) == k).firstOrNull,
    ].where(match).toList();
    final az = _all.where(match).toList();
    return FlatScaffold(
      backgroundColor: DC.bgFoot,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          SizedBox(
            height: S.x12 + S.x2,
            child: Stack(children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Pressable(
                  semanticLabel: 'Close',
                  onTap: () => Navigator.of(c).pop(),
                  child: Padding(
                    padding: const EdgeInsets.all(S.x4),
                    child: Icon(LucideIcons.x, size: I.lg, color: p.ink),
                  ),
                ),
              ),
              Center(
                child: Text('SELECT ACTIVITIES',
                    style: ST.head.copyWith(color: p.ink)),
              ),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                  ST.margin, S.x2, ST.margin, S.x6),
              children: [
                Container(
                  height: S.x12,
                  padding: const EdgeInsets.symmetric(horizontal: S.x4),
                  decoration: BoxDecoration(
                    color: p.ink.withValues(alpha: .06),
                    border: Border.all(color: p.ink.withValues(alpha: .1)),
                    borderRadius: R.rLg,
                  ),
                  child: Row(children: [
                    Icon(LucideIcons.search, size: I.md, color: p.ink2),
                    const SizedBox(width: S.x3),
                    Expanded(
                      child: AppField(
                        bare: true,
                        hint: 'Search',
                        controller: _search,
                        onChanged: (v) => setState(() => _q = v),
                        semanticLabel: 'Search activities',
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: S.x5),
                Text('Select activities to be shared to Strava automatically.',
                    style: F.cap.copyWith(color: p.ink2)),
                const SizedBox(height: S.x5),
                if (q.isEmpty)
                  _PickRow(
                    on: _allOn,
                    title: 'All activities',
                    onTap: () => setState(
                        () => _on = _allOn ? <String>{} : {..._keys}),
                  ),
                if (popular.isNotEmpty) ...[
                  const _RuleHead('Popular on Strava'),
                  for (final a in popular)
                    _PickRow(
                      on: _on.contains(activityKeyOf(a.name)),
                      icon: a.icon,
                      title: a.displayName(c),
                      onTap: () => _flip(activityKeyOf(a.name)),
                    ),
                ],
                if (az.isNotEmpty) ...[
                  const _RuleHead('All A-Z'),
                  for (final a in az)
                    _PickRow(
                      on: _on.contains(activityKeyOf(a.name)),
                      icon: a.icon,
                      title: a.displayName(c),
                      onTap: () => _flip(activityKeyOf(a.name)),
                    ),
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
                ST.margin + S.x4, S.x3, ST.margin + S.x4, bottom + S.x5),
            child: BigButton('SAVE ACTIVITIES', onTap: _save),
          ),
        ]),
      ),
    );
  }
}

/// One line of the picker: the box, the kind's glyph, its name in caps.
class _PickRow extends StatelessWidget {
  final bool on;
  final IconData? icon;
  final String title;
  final VoidCallback onTap;
  const _PickRow(
      {required this.on, this.icon, required this.title, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      semanticLabel: '$title, ${on ? 'shared' : 'not shared'}',
      onTap: onTap,
      child: SizedBox(
        height: S.x12 + S.x1,
        child: Row(children: [
          _Tick(on),
          const SizedBox(width: S.x5),
          if (icon != null) ...[
            SizedBox(
                width: I.lg + S.x1,
                child: Icon(icon, size: I.lg, color: p.ink)),
            const SizedBox(width: S.x4),
          ],
          Expanded(
            child: Text(title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: setRowTitle(p)),
          ),
        ]),
      ),
    );
  }
}
