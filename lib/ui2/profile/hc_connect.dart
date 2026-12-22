// The two ways a ring or watch reaches Locus, side by side, and the Health
// Connect way's own steps.
//
// Directly over Bluetooth, Locus takes the device over and its own app has to
// step aside (a ring holds one key; a watch talks to one app at a time).
// Through Health Connect the device stays with its own app, which writes what
// it measured, and Locus reads that back (`health/hc_wearable.dart`). Neither
// is the default: the user picks.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../health/health_import_state.dart' show isAppleHealth, storeName;
import '../../health/health_read_access.dart' show healthSigned, kHealthNotSigned;
import '../../health/hc_background.dart';
import '../../health/hc_wearable.dart';
import '../../l10n/display_text.dart';
import '../../state/app_state.dart';
import '../ui2.dart';
import 'hc_motion.dart';

/// How a device reaches Locus.
enum DeviceRoute { healthConnect, bluetooth }

/// The two routes as two cards side by side; [chosen] null until one is
/// picked.
class RouteChoice extends StatelessWidget {
  /// The device's own app ("Oura").
  final String app;
  final DeviceRoute? chosen;
  final ValueChanged<DeviceRoute>? onChoose;
  const RouteChoice(
      {super.key, required this.app, this.chosen, this.onChoose});

  Widget _card(BuildContext c, DeviceRoute r, IconData icon, String title,
      String sub) {
    final p = P.of(c);
    final on = chosen == r;
    return Expanded(
      child: Pressable(
        semanticLabel: title,
        onTap: onChoose == null ? null : () => onChoose!(r),
        child: Container(
          padding: const EdgeInsets.all(S.x4),
          decoration: BoxDecoration(
            color: on ? C.dialStrain.withValues(alpha: .14) : p.card,
            borderRadius: R.rLg,
            border: Border.all(
                color: on ? C.dialStrain : p.line, width: on ? S.half : S.hair),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: I.lg, color: on ? C.dialStrain : p.ink2),
            const SizedBox(height: S.x3),
            Text(title,
                style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            const SizedBox(height: S.x1),
            Text(sub, style: F.cap.copyWith(color: p.ink3, height: 1.4)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Section(
      uiText(c, 'How should it connect?'),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(uiText(c, 'Keep using the $app app?'),
            style: F.body.copyWith(color: p.ink2)),
        const SizedBox(height: S.x3),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _card(
                c,
                DeviceRoute.healthConnect,
                LucideIcons.heartPulse,
                uiText(c, 'Keep the $app app'),
                uiText(c,
                    'Through $storeName. Both apps work; numbers arrive when $app syncs.')),
            const SizedBox(width: S.x3),
            _card(
                c,
                DeviceRoute.bluetooth,
                LucideIcons.bluetooth,
                uiText(c, 'Locus only'),
                uiText(c,
                    'Direct Bluetooth. More detail, but the $app app has to step aside.')),
          ]),
        ),
      ]),
    );
  }
}

/// The Health Connect route: what to switch on in the device's app, then
/// Connect, which asks for access, finds the app's data and reads it.
class HcConnectCard extends StatefulWidget {
  /// The package the device's app writes under.
  final String package;

  /// Drawn above the steps in place of the setup animation ([HcSetupMotion],
  /// with the device's own look).
  final Widget? motion;
  const HcConnectCard(this.package, {super.key, this.motion});

  @override
  State<HcConnectCard> createState() => _HcConnectCardState();
}

class _HcConnectCardState extends State<HcConnectCard> {
  var _busy = false;
  String? _done, _problem;

  /// Other apps that wrote heart rate, when the expected one did not.
  List<(String, int)> _others = const [];

  Future<void> _connect([String? pkg]) async {
    if (_busy) return;
    setState(() => (_busy = true, _problem = null, _done = null));
    final w = HcWearable();
    String? problem, done;
    var others = const <(String, int)>[];
    if (!await healthSigned()) {
      problem = kHealthNotSigned;
    } else if (!await w.requestAccess()) {
      problem = 'Locus may not read from $storeName yet. Allow it in '
          '$storeName, then try again.';
    } else {
      final target = pkg ??
          ((await w.sources()).any((s) => s.$1 == widget.package)
              ? widget.package
              : null);
      if (target == null) {
        others = await w.sources();
        problem = 'Nothing from ${hcAppName(widget.package)} in $storeName '
            'yet. Check its sharing is on and let it sync, then try again.';
      } else {
        final r = await w.connect(target);
        // Reading with the app closed needs its own permission.
        final background = await HcBackgroundRead.ask();
        await HcBackgroundRead.sync();
        done = 'Connected to ${hcAppName(target)}. Read ${r.readings} heart '
            'rate readings and ${r.nights} nights; new ones arrive '
            '${background ? 'about every half hour' : isAppleHealth ? 'when you open Locus, and when iPhone lets it work in the background' : 'each time you open Locus'}.';
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
      _done = done;
      _others = others;
    });
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final app = hcAppName(widget.package);
    final steps = [
      'Open the $app app. In its settings find $storeName (often under Connected apps) and turn sharing on.',
      isAppleHealth
          ? 'Allow heart rate, sleep and steps.'
          : 'Allow heart rate, sleep, steps and heart rate variability.',
      'Let $app sync, so there is something to read.',
      'Tap Connect below and allow Locus to read from $storeName.',
    ];
    return Section(
      uiText(c, 'Through $storeName'),
      Surface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          widget.motion ??
              HcSetupMotion(app: app, device: hcDeviceKind(widget.package)),
          const SizedBox(height: S.x4),
          for (var n = 0; n < steps.length; n++)
            Padding(
              padding: EdgeInsets.only(top: n == 0 ? 0 : S.x3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: S.x6,
                  child: Text('${n + 1}',
                      style: F.body.copyWith(
                          color: p.ink3, fontWeight: FontWeight.w800)),
                ),
                Expanded(
                  child: Text(uiText(c, steps[n]),
                      style: F.body.copyWith(color: p.ink, height: 1.35)),
                ),
              ]),
            ),
          const SizedBox(height: S.x5),
          BigButton(
            _done != null ? uiText(c, 'Read again') : uiText(c, 'Connect'),
            icon: LucideIcons.heartPulse,
            busy: _busy,
            onTap: _busy ? null : () => _connect(),
          ),
          if (_done != null) ...[
            const SizedBox(height: S.x3),
            Text(uiText(c, _done!),
                style: F.cap.copyWith(color: p.ink2, height: 1.5)),
          ],
          if (_problem != null) ...[
            const SizedBox(height: S.x3),
            Text(uiText(c, _problem!),
                style: F.cap.copyWith(color: C.strainDown, height: 1.5)),
            const SizedBox(height: S.x2),
            TextAction(uiText(c, 'Open $storeName'),
                () => c.read<AppState>().openHealthConnect()),
          ],
          if (_others.isNotEmpty) ...[
            const SizedBox(height: S.x3),
            Text(uiText(c, 'Heart rate from other apps. Use one of these?'),
                style: F.cap.copyWith(color: p.ink3)),
            for (final (pkg, _) in _others)
              TextAction(hcAppName(pkg), () => _connect(pkg)),
          ],
          const SizedBox(height: S.x4),
          Divider(color: p.line, height: S.hair),
          const SizedBox(height: S.x3),
          Text(
              uiText(c,
                  'Heart rate and sleep as $app wrote them; Locus works out resting heart rate, strain and recovery from them. ${isAppleHealth ? 'Its steps are' : 'Its HRV and steps are'} shown as $app’s own.'),
              style: F.cap.copyWith(color: p.ink2, height: 1.5)),
          const SizedBox(height: S.x2),
          Text(
              uiText(c,
                  'No live heart rate, alarms or buzzes, and the day is only as fresh as $app’s last sync.'),
              style: F.cap.copyWith(color: p.ink3, height: 1.5)),
        ]),
      ),
    );
  }
}

/// What a device whose app writes under [pkg] looks like, for the setup
/// picture: a ring, a band, a chest strap, else a smartwatch.
DeviceKind hcDeviceKind(String pkg) => switch (pkg) {
      'com.ouraring.oura' || 'com.ultrahuman.android' => DeviceKind.ring,
      'com.fitbit.FitbitMobile' || 'com.xiaomi.hm.health' => DeviceKind.band,
      'fi.polar.polarflow' => DeviceKind.strap,
      _ => DeviceKind.watch,
    };
