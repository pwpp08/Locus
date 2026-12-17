// What a double-tap on the band does.
//
// The engine for this shipped a long time ago — the event decode, the recency
// and debounce guards, the persisted mapping, the native channel — and then the
// screen that sets it died with the old `lib/ui` tree. So the mapping sat on its
// `none` default with nothing able to change it: a feature that ran on every
// live event and could never do anything. This is the missing half.
//
// The list is not a fixed menu. It is whatever THIS phone said it can actually
// do — `GestureSettings.supported`, seeded from `DeviceActions.capabilities()`.
// An action drawn here and then silently doing nothing is worse than one that
// was never offered: iOS cannot touch system volume or a third-party player, and
// only Android has the Tasker broadcast, so on an iPhone those are simply not in
// the list. When native answers with nothing at all, the phone actions are
// absent AND SAY SO, rather than leaving a gap to guess at.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../gestures/device_action.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../ui2.dart';
import 'profile.dart';
import 'settings.dart' show settingsGround;

class BandGestures extends StatelessWidget {
  const BandGestures({super.key});

  @override
  Widget build(BuildContext c) {
    // `gestureSettings` is a ChangeNotifier the dispatcher reads live, so the
    // screen listens to the same object rather than keeping its own copy —
    // picking an action has to move the thing the band is about to consult.
    final g = c.read<AppState>().gestureSettings;
    return ListenableBuilder(
      listenable: g,
      builder: (c, _) => BandGesturesView(
        chosen: g.doubleTap,
        supported: g.supported,
        onPick: g.setDoubleTap,
        confirm: g.confirmBuzz,
        onConfirm: g.setConfirmBuzz,
      ),
    );
  }
}

class BandGesturesView extends StatelessWidget {
  final DeviceAction chosen;

  /// What this phone can do. Always contains [DeviceAction.none].
  final Set<DeviceAction> supported;

  final ValueChanged<DeviceAction>? onPick;

  /// Buzz to confirm: whether the band answers a tap it acted on.
  final bool confirm;
  final ValueChanged<bool>? onConfirm;

  const BandGesturesView({
    super.key,
    required this.chosen,
    required this.supported,
    this.onPick,
    this.confirm = true,
    this.onConfirm,
  });

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    // Enum order, filtered to this phone: nothing first (it is the default and
    // the way back out), then the in-app actions, then whatever the OS offered.
    final offered = [
      DeviceAction.none,
      ...DeviceAction.values.where((a) => a.isInApp && supported.contains(a)),
      ...DeviceAction.values.where((a) => a.isNative && supported.contains(a)),
    ];
    final noPhoneActions = !offered.any((a) => a.isNative);

    return settingsGround(
        c,
        Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(l?.gesturesNavTitle ?? 'Double-tap'),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
              children: [
                // The page's intro, in grey under the title.
                Padding(
                  padding: const EdgeInsets.only(top: S.x2),
                  child: Text(
                    l?.gesturesSectionBody ??
                        'Works only while the app is connected. A tap the band saved while your phone was away is ignored, so it never fires hours late.',
                    style: ST.note,
                  ),
                ),
                settingsGroup(c, l?.gesturesItDoesTitle ?? 'It does', [
                  for (final a in offered)
                    _ActionRow(
                      action: a,
                      selected: a == chosen,
                      onTap: onPick == null ? null : () => onPick!(a),
                    ),
                ]),
                settingsGroup(c, 'Feedback', [
                  SetRow(
                    LucideIcons.vibrate,
                    C.dialSleep,
                    'Buzz to confirm',
                    spoken: 'The band buzzes once when the action worked, '
                        'twice when it could not.',
                    trailing: AppSwitch(confirm, onConfirm,
                        semanticLabel: 'Buzz to confirm'),
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, 0),
                  child: Text(
                      'One buzz when the action worked, two when it could not.',
                      textAlign: TextAlign.center,
                      style: ST.note),
                ),
                if (noPhoneActions) ...[
                  const SizedBox(height: S.x6),
                  StatusCard(
                    l?.gesturesNoPhoneActionsTitle ?? 'Nothing on the phone?',
                    l?.gesturesNoPhoneActionsBody ??
                        'Ring my phone and flashlight are missing because the app could not reach the system to ask what’s allowed. Reopen the app and come back.',
                  ),
                ],
              ],
            ),
          ),
        ]));
  }
}

/// One choice: a settings row with what it does under the name, and a tick
/// when it is the live mapping.
class _ActionRow extends StatelessWidget {
  final DeviceAction action;
  final bool selected;
  final VoidCallback? onTap;

  const _ActionRow({required this.action, required this.selected, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    // A choice is its name alone, as the reference's choices are; what it
    // does is read out with it.
    return Semantics(
      selected: selected,
      child: SetRow(
        _iconOf(action),
        C.dialSleep,
        action.localizedLabel(c),
        spoken: '${action.localizedBlurb(c)}'
            '${selected ? (l?.settingsSelectedSuffix ?? ' Selected.') : ''}',
        trailing: Icon(selected ? LucideIcons.check : LucideIcons.circle,
            size: I.sm, color: selected ? p.ink : p.line),
        onTap: onTap,
      ),
    );
  }
}

IconData _iconOf(DeviceAction a) => switch (a) {
      DeviceAction.none => LucideIcons.circleSlash,
      DeviceAction.mediaPlayPause => LucideIcons.play,
      DeviceAction.mediaNext => LucideIcons.skipForward,
      DeviceAction.mediaPrev => LucideIcons.skipBack,
      DeviceAction.volumeUp => LucideIcons.volume2,
      DeviceAction.volumeDown => LucideIcons.volume1,
      DeviceAction.ringPhone => LucideIcons.bellRing,
      DeviceAction.torch => LucideIcons.flashlight,
      DeviceAction.markMoment => LucideIcons.bookmark,
      DeviceAction.workoutToggle => LucideIcons.dumbbell,
      DeviceAction.logWater => LucideIcons.glassWater,
      DeviceAction.broadcastToTasker => LucideIcons.zap,
    };
