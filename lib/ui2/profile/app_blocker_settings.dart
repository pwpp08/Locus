// Settings for the goal app blocker (off by default): on or
// off, the one goal that unlocks (steps or strain), the phone's permission to
// see which app opens, and the apps to keep closed. On iPhone the permission is
// Screen Time and the apps are picked in Apple's own picker, because an app may
// not see what is installed.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../ble/android_background.dart';
import '../../blocker/app_blocker.dart';
import '../ui2.dart';
import 'profile.dart' show SetRow, setRowTitle, settingsGroup;
import 'settings.dart' show settingsPage;
import 'settings_tree.dart' show SwitchHead;

class AppBlockerSettings extends StatefulWidget {
  const AppBlockerSettings({super.key});

  @override
  State<AppBlockerSettings> createState() => _AppBlockerSettingsState();
}

class _AppBlockerSettingsState extends State<AppBlockerSettings> {
  final _b = AppBlocker.instance;
  bool _service = false;
  List<({String package, String label, Uint8List? icon})>? _apps;

  /// iPhone: how many apps, groups and sites are picked.
  int _picked = 0;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // The permission is flipped in the phone's settings: read it again on
    // the way back.
    _life = AppLifecycleListener(onResume: _check);
    _b.addListener(_changed);
    unawaited(_b.load());
    unawaited(_check());
    if (Platform.isIOS) {
      unawaited(AppBlocker.pickedCount().then(_setPicked, onError: (_) {}));
      return;
    }
    unawaited(AndroidBackground.launcherApps().then((a) {
      a.sort((x, y) => x.label.toLowerCase().compareTo(y.label.toLowerCase()));
      if (mounted) setState(() => _apps = a);
    }));
  }

  void _setPicked(int n) {
    if (mounted) setState(() => _picked = n);
  }

  Future<bool> _allow() async {
    final ok = await AppBlocker.requestAccess();
    if (mounted) setState(() => _service = ok);
    return ok;
  }

  Future<void> _pick() async {
    if (!_service && !await _allow()) return;
    _setPicked(await AppBlocker.pickApps());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _check() async {
    final on = await AppBlocker.serviceEnabled();
    if (mounted && on != _service) setState(() => _service = on);
  }

  @override
  void dispose() {
    _life.dispose();
    _b.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final note = F.cap.copyWith(color: p.ink3, height: 1.5);
    Widget pick(BlockGoal g, IconData icon, String label, String sub) =>
        SetRow(icon, C.dialStrain, label,
            sub: sub,
            trailing: Icon(_b.goal == g ? LucideIcons.check : LucideIcons.circle,
                size: I.sm, color: _b.goal == g ? p.ink : p.line),
            onTap: () => _b.setGoal(g));

    return settingsPage(c, 'App blocker', [
      const SizedBox(height: S.x4),
      SwitchHead('Block apps until my goal', _b.enabled,
          onTap: () => _b.setEnabled(!_b.enabled)),
      const SizedBox(height: S.x2),
      Text(
        'The apps you choose stay closed until you reach today\'s goal. '
        'Opening one shows how far you are, with up to '
        '$kBlockPassesPerDay extra $kBlockPassMinutes-minute passes a day.',
        style: note,
      ),
      const SizedBox(height: S.x4),
      settingsGroup(c, 'Unlocks with', [
        pick(BlockGoal.steps, LucideIcons.footprints, 'Step goal',
            '${_b.stepGoal} steps'),
        pick(BlockGoal.strain, LucideIcons.activity, 'Strain target',
            'today\'s target zone'),
      ]),
      const SizedBox(height: S.x4),
      if (Platform.isIOS) ..._iphone(note) else ...[
      settingsGroup(c, 'Permission', [
        SetRow(LucideIcons.shieldCheck, C.dialStrain, 'App detection',
            value: _service ? 'On' : 'Off',
            onTap: AppBlocker.openAccessibilitySettings),
      ]),
      const SizedBox(height: S.x2),
      Text(
        'Android asks for this under Accessibility: Locus is told which app '
        'opens, never what is on the screen.',
        textAlign: TextAlign.center,
        style: note,
      ),
      if (_b.enabled && !_service) ...[
        const SizedBox(height: S.x4),
        const StatusCard('Not blocking yet',
            'Turn on Locus app blocker in Accessibility, or nothing is blocked.'),
      ],
      const SizedBox(height: S.x6),
      Text('APPS', style: setRowTitle(p)),
      const SizedBox(height: S.x2),
      if (_apps == null)
        Text('Loading apps…', style: note)
      else
        for (final a in _apps!)
          _AppRow(
            name: a.label,
            icon: a.icon,
            on: _b.apps.contains(a.package),
            onChanged: (v) => _b.setApp(a.package, v),
          ),
      ],
    ]);
  }

  List<Widget> _iphone(TextStyle note) => [
        settingsGroup(context, 'Apps', [
          SetRow(LucideIcons.shieldCheck, C.dialStrain, 'Screen Time access',
              value: _service ? 'On' : 'Off',
              onTap: _service ? null : () => unawaited(_allow())),
          SetRow(LucideIcons.appWindow, C.dialStrain, 'Apps to block',
              value: _picked == 0 ? 'None' : '$_picked',
              onTap: () => unawaited(_pick())),
        ]),
        const SizedBox(height: S.x2),
        Text(
          'Your iPhone keeps the list: Locus never learns which apps you '
          'picked. To take the access back, open Settings, then Screen Time.',
          textAlign: TextAlign.center,
          style: note,
        ),
        if (_b.enabled && (!_service || _picked == 0)) ...[
          const SizedBox(height: S.x4),
          StatusCard(
              'Not blocking yet',
              _service
                  ? 'Pick at least one app to block.'
                  : 'Allow Screen Time access, or nothing is blocked.'),
        ],
      ];
}

class _AppRow extends StatelessWidget {
  final String name;
  final Uint8List? icon;
  final bool on;
  final ValueChanged<bool> onChanged;

  const _AppRow(
      {required this.name, this.icon, required this.on, required this.onChanged});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final px = (S.x8 * MediaQuery.devicePixelRatioOf(c)).round();
    final img = icon;
    return Pressable(
      onTap: () => onChanged(!on),
      semanticLabel: '$name, ${on ? 'blocked' : 'not blocked'}',
      child: SizedBox(
        height: S.tap + S.x2,
        child: Row(children: [
          ClipRRect(
            borderRadius: R.rSm,
            child: img != null && img.isNotEmpty
                ? Image.memory(img,
                    width: S.x8, height: S.x8, cacheWidth: px, gaplessPlayback: true)
                : Container(
                    width: S.x8,
                    height: S.x8,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: p.wash(C.dialStrain), borderRadius: R.rSm),
                    child: Icon(LucideIcons.appWindow,
                        size: I.sm, color: p.on(C.dialStrain)),
                  ),
          ),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(name,
                style: F.body.copyWith(color: p.ink),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: S.x2),
          ExcludeSemantics(child: AppSwitch(on, onChanged, semanticLabel: name)),
        ]),
      ),
    );
  }
}
