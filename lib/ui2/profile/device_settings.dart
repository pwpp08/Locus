// Device settings: the band, laid out after the reference's device page.
//
// A header that says what is connected (and lets you rename it) and how far
// its data has synced, then two tabs. STATUS is the band itself: a picture
// of it, and its battery. ADVANCED is what can be done to it, one card each
// with a line under it saying what it does.
//
// Left out on purpose, though the reference has them:
//   · Broadcast heart rate. The band's switch for it is a permanent setting
//     the protocol library blocks, its bytes are unconfirmed, and a WHOOP 4.0
//     cannot report whether it is on. Its banner's place shows the live heart
//     rate instead.
//   · Firmware check, erase device data and reboot. All three are on the
//     dangerous-opcode list (firmware load, force-trim, reboot), which is
//     never sent from a tap in this app.
//   · Regulatory labels and safety statements: they are the band maker's
//     documents, not ours to publish.

import 'dart:convert' show jsonDecode;
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:provider/provider.dart';

import '../../health/hc_wearable.dart' show HcWearable, kHealthConnectFamily;
import '../../health/health_source.dart' show shownDeviceLabel;
import 'hc_data_source.dart' show HcDataSourceScreen;
import '../../data/db.dart' show LocalDb;
import '../../l10n/app_localizations.dart';
import '../../l10n/date_text.dart' show localizedDate;
import '../../state/app_state.dart';
import '../../state/clock_format.dart' show formatClockOf;
import '../screens/battery_detail_screen.dart' show BatteryDetailScreen;
import '../screens/home/home_header.dart' show deviceBatteryOf;
import '../screens/start_activity.dart' show HeartPainter;
import '../screens/watch_compare_screen.dart' show WatchCompareScreen;
import '../ui2.dart';
import 'band_notifications.dart' show BandNotifications;
import 'devices.dart'
    show
        DeviceDetail,
        MyDevices,
        RePair,
        bandLabelFor,
        confirmForgetBand,
        liveSources,
        renameBand;
import 'find_band.dart' show FindBandScreen;
import 'gestures.dart' show BandGestures;
import 'profile.dart';

/// The band on the STATUS tab: a product render the user supplied, cut out
/// of its black studio ground (transparent WebP, no maker's mark in frame).
const kBandArt = 'assets/images/band.webp';

/// Its width over its height (900 × 1021).
const kBandAspect = 900 / 1021;

/// The band render itself, filling the box it is given.
class BandArt extends StatelessWidget {
  const BandArt({super.key});

  @override
  Widget build(BuildContext c) =>
      Image.asset(kBandArt, fit: BoxFit.contain, excludeFromSemantics: true);
}

class DeviceSettings extends StatefulWidget {
  const DeviceSettings({super.key});

  @override
  State<DeviceSettings> createState() => _DeviceSettingsState();
}

class _DeviceSettingsState extends State<DeviceSettings> {
  /// The firmware the band last reported, from the record the BLE path keeps
  /// (`LocalDb.kBandFirmwareKey`). Null until read, and for a band that has
  /// never said: a WHOOP 4.0 is not asked.
  String? _firmware;

  @override
  void initState() {
    super.initState();
    LocalDb.computeFreshness(LocalDb.kBandFirmwareKey)
        .then((row) {
          final raw = row?['payload_json'];
          if (raw is! String) return;
          final fw = (jsonDecode(raw) as Map?)?['fw'];
          if (fw is String && fw.isNotEmpty && mounted) {
            setState(() => _firmware = fw);
          }
        })
        .catchError((Object _) {});
    // The STATUS banner shows the live heart rate: own the stream while the
    // page is open, as every live-HR screen does.
    try {
      _liveHrOwner = context.read<AppState>()..retainLiveHrView();
    } catch (_) {
      // No AppState above (goldens): no stream to own.
    }
  }

  AppState? _liveHrOwner;

  @override
  void dispose() {
    _liveHrOwner?.releaseLiveHrView();
    super.dispose();
  }

  /// Pair a different band: the one paired now is forgotten first, as the
  /// row says, then the picker opens.
  Future<void> _pairAnother(BuildContext c, AppState app, String name) async {
    final nav = Navigator.of(c);
    final choice = await AppDialog.show(
      c,
      title: 'Pair another band?',
      body:
          '$name is forgotten first. Everything already saved on this '
          'phone stays.',
      primary: 'Forget and pair',
      secondary: 'Cancel',
    );
    if (choice != DialogChoice.primary) return;
    await app.unpair();
    await nav.push(MaterialPageRoute<void>(builder: (_) => const RePair()));
  }

  @override
  Widget build(BuildContext c) {
    final app = c.watch<AppState>();
    final paired = app.isPaired;
    final hcRows = [
      for (final r in app.sensors)
        if (r['id'] is String &&
            (r['adapter_id'] == kHealthConnectFamily ||
                (r['id'] as String).startsWith('hc:')))
          r,
    ];
    if (!paired && hcRows.isNotEmpty) {
      final row = hcRows.first;
      final id = row['id'] as String;
      final pkg = id.startsWith('hc:') ? id.substring(3) : null;
      final label = shownDeviceLabel(row['label'] as String?);
      return HcDataSourceScreen(
        packageId: pkg,
        deviceName: label,
        footer: [
          settingsGroup(c, '', [
            SetRow(LucideIcons.watch, C.dialStrain, 'Pair a band',
                onTap: () => goto(c, const RePair())),
            SetRow(LucideIcons.layers, C.dialStrain, 'My devices',
                onTap: () => goto(c, const MyDevices())),
          ]),
        ],
      );
    }
    final name = app.strapName ?? 'Your band';
    final battery = deviceBatteryOf(c);
    final band = [
      for (final s in liveSources(app))
        if (s.isBand) s,
    ];
    return DeviceSettingsView(
      paired: paired,
      name: name,
      connected: app.isConnected,
      syncing: app.syncingNow,
      syncedTo: app.lastRecordAt,
      battery: battery?.$1,
      heartRate: app.liveHr,
      charging: battery?.$2 ?? false,
      model: bandLabelFor(app.device.generation ?? app.paired?.generation),
      serial: app.paired?.serial ?? app.device.serial,
      firmware: _firmware,
      buzzes: defaultTargetPlatform == TargetPlatform.android,
      onInfo: band.isEmpty ? null : () => goto(c, DeviceDetail(band.first)),
      // The name lives on the strap, so a rename needs the link.
      onRename: app.isConnected ? () => renameBand(c, app, name) : null,
      onSync: paired ? app.syncNow : null,
      onPair: paired
          ? () => _pairAnother(c, app, name)
          : () => goto(c, const RePair()),
      onUnpair: paired ? () => confirmForgetBand(c, app, name) : null,
      onOtherDevices: () => goto(c, const MyDevices()),
      onBuzzes: () => goto(c, const BandNotifications()),
      onFind: paired ? () => goto(c, const FindBandScreen()) : null,
      onDoubleTap: () => goto(c, const BandGestures()),
      onCompare: HcWearable.available
          ? () => goto(c, const WatchCompareScreen())
          : null,
      onBattery: () => goto(c, const BatteryDetailScreen()),
    );
  }
}

class DeviceSettingsView extends StatefulWidget {
  final bool paired, connected, syncing, charging;
  final String name;

  /// The newest reading the band has handed over; null before any.
  final DateTime? syncedTo;

  /// 0–100, null when no battery reading is known.
  final double? battery;

  /// The band's heart rate right now (`AppState.liveHr`): null when there
  /// is no fresh reading, and then the banner says why instead of a number.
  final int? heartRate;

  /// The registry's name for the band ("WHOOP 4.0"), its serial and its
  /// firmware: each null when nothing has said, and then not drawn.
  final String? model, serial, firmware;

  /// Band buzzes reads which app notified: an Android capability only.
  final bool buzzes;

  final VoidCallback? onInfo,
      onRename,
      onSync,
      onPair,
      onUnpair,
      onOtherDevices,
      onBuzzes,
      onFind,
      onDoubleTap,
      onCompare,
      onBattery;

  /// 0 STATUS, 1 ADVANCED.
  final int initialTab;

  const DeviceSettingsView({
    super.key,
    this.paired = true,
    this.connected = false,
    this.syncing = false,
    this.charging = false,
    this.name = 'Your band',
    this.syncedTo,
    this.battery,
    this.heartRate,
    this.model,
    this.serial,
    this.firmware,
    this.buzzes = true,
    this.onInfo,
    this.onRename,
    this.onSync,
    this.onPair,
    this.onUnpair,
    this.onOtherDevices,
    this.onBuzzes,
    this.onFind,
    this.onDoubleTap,
    this.onCompare,
    this.onBattery,
    this.initialTab = 0,
  });

  @override
  State<DeviceSettingsView> createState() => _DeviceSettingsViewState();
}

class _DeviceSettingsViewState extends State<DeviceSettingsView> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      backgroundColor: DS.foot,
      body: PageGround(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: DS.page,
            stops: DS.pageStops,
          ),
        ),
        // The foot is the tabs' own: the banner sits low over the home
        // indicator, as the reference's does, and the list pads for it.
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _topBar(c, p),
              const SizedBox(height: S.x8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x8),
                child: _header(c, p),
              ),
              const SizedBox(height: S.half),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x8),
                child: Row(
                  children: [
                    _TabLabel(
                      'Status',
                      on: _tab == 0,
                      onTap: () => setState(() => _tab = 0),
                    ),
                    const SizedBox(width: S.x6 + S.x1),
                    _TabLabel(
                      'Advanced',
                      on: _tab == 1,
                      onTap: () => setState(() => _tab = 1),
                    ),
                  ],
                ),
              ),
              Expanded(child: _tab == 0 ? _status(c, p) : _advanced(c, p)),
            ],
          ),
        ),
      ),
    );
  }

  /// Space under the last thing on the page: clear of a button bar, but over
  /// a gesture bar or home indicator the way the reference's banner is.
  double _foot(BuildContext c) {
    final inset = MediaQuery.viewPaddingOf(c).bottom;
    return inset > S.x10 ? inset + S.x2 : S.x2 + S.hair;
  }

  Widget _topBar(BuildContext c, P p) => SizedBox(
    height: S.x12 + S.x2,
    child: Row(
      children: [
        Pressable(
          semanticLabel: 'Close',
          onTap: () => Navigator.of(c).maybePop(),
          child: SizedBox.square(
            dimension: S.tap + S.x4,
            child: Icon(LucideIcons.x, size: I.hero, color: p.ink),
          ),
        ),
        Expanded(
          child: Text(
            'DEVICE SETTINGS',
            textAlign: TextAlign.center,
            style: setRowTitle(p).copyWith(letterSpacing: 1),
          ),
        ),
        SizedBox.square(
          dimension: S.tap + S.x4,
          child: widget.onInfo == null
              ? null
              : Pressable(
                  semanticLabel: 'About this band',
                  onTap: widget.onInfo,
                  child: Icon(LucideIcons.info, size: I.xl, color: p.ink),
                ),
        ),
      ],
    ),
  );

  Widget _header(BuildContext c, P p) {
    final w = widget;
    final l = AppLocalizations.of(c);
    final at = w.syncedTo;
    final when = at == null
        ? '--'
        : '${localizedDate(at, l?.localeName ?? 'en', pattern: 'MMM d')}, '
              '${formatClockOf(at)}';
    final name = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            w.name.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: F.body.copyWith(
              color: p.ink,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
            ),
          ),
        ),
        if (w.onRename != null) ...[
          const SizedBox(width: S.x1 + S.half),
          const Icon(LucideIcons.pencil, size: I.md, color: DS.pencil),
        ],
      ],
    );
    // Each side is one tap target (the whole name renames, the whole sync
    // block syncs), so the small glyphs never have to be the thing hit. A tap
    // target is at least 44 tall: its content sits at the top of it, so the
    // name stays tight under its label as in the reference.
    // (A Pressable centres anything smaller than 44, so the block is made 44
    // itself, its content pinned to the top inside it.)
    Widget top(Alignment a, Widget child) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: S.tap),
      child: Align(alignment: a, child: child),
    );
    final left = top(
      Alignment.topLeft,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            !w.paired
                ? 'NO BAND PAIRED'
                : w.connected
                ? 'CONNECTED TO'
                : 'NOT CONNECTED',
            style: DS.kicker.copyWith(
              color: w.connected ? DS.connected : DS.tabOff,
            ),
          ),
          const SizedBox(height: S.x1),
          name,
        ],
      ),
    );
    final right = top(
      Alignment.topRight,
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                w.syncing ? 'CATCHING UP' : 'SYNCED TO',
                style: DS.kicker.copyWith(color: DS.syncLabel),
              ),
              const SizedBox(height: S.x1),
              Text(
                when,
                style: F.num(
                  F.caps,
                ).copyWith(color: p.ink, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(width: S.x3),
          _SyncCloud(
            syncing: w.syncing,
            done: !w.syncing && w.syncedTo != null,
          ),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: w.onRename == null
              ? left
              : Pressable(
                  semanticLabel: 'Rename the band',
                  onTap: w.onRename,
                  child: left,
                ),
        ),
        if (w.paired) ...[
          const SizedBox(width: S.x2),
          Pressable(semanticLabel: 'Sync now', onTap: w.onSync, child: right),
        ],
      ],
    );
  }

  /// The band, its battery in the lower right, and the banner at the foot.
  Widget _status(BuildContext c, P p) {
    final w = widget;
    final pct = w.battery;
    final tone = pct == null
        ? p.ink3
        : pct >= 50
        ? C.recGreen
        : pct >= 20
        ? C.recYellow
        : C.recRed;
    // Placed in proportion to the space between the tabs and the banner, as
    // the reference places its photo: the band 56 % of that height, a fifth
    // of the way down (the far loop bleeding off the left edge), its right edge at 64.5 % of the width; the
    // battery a fifth of the height up from the banner.
    final stage = LayoutBuilder(
      builder: (c, box) {
        final h = box.maxHeight, bandH = h * .56;
        final bandW = bandH * kBandAspect;
        return Stack(
          children: [
            Positioned(
              // Off the phone's own proportion the band must not drift to the
              // middle: in a wider window it keeps to the left edge, where it
              // sits on a phone, rather than following the width.
              left: math.min(box.maxWidth * .645 - bandW, S.x3),
              top: h * .235,
              width: bandW,
              height: bandH,
              child: const ExcludeSemantics(child: BandArt()),
            ),
            Positioned(
              right: S.x10,
              bottom: h * .185,
              // The whole reading opens the battery's own page.
              child: Pressable(
                semanticLabel: pct == null
                    ? 'Battery unknown. Open battery'
                    : 'Battery ${pct.round()}%. Open battery',
                onTap: w.onBattery,
                child: ExcludeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              if (w.charging) ...[
                                Icon(LucideIcons.zap, size: I.md, color: tone),
                                const SizedBox(width: S.x1),
                              ],
                              Text(
                                pct == null ? '--' : '${pct.round()}',
                                style: F.n34.copyWith(color: p.ink),
                              ),
                              const SizedBox(width: S.x1 + S.half),
                              Text('%', style: F.n17.copyWith(color: p.ink)),
                            ],
                          ),
                          if (w.model != null) ...[
                            const SizedBox(height: S.x1),
                            Text(
                              w.model!,
                              style: F.over.copyWith(
                                color: DS.model,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(width: S.x4 + S.half),
                      // The charge as a vertical bar, filled from the foot.
                      Container(
                        width: S.x1,
                        height: S.x16 + S.x12 + S.half,
                        decoration: const BoxDecoration(
                          color: DS.track,
                          borderRadius: R.rPill,
                        ),
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          heightFactor: ((pct ?? 0) / 100).clamp(0.0, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: tone,
                              borderRadius: R.rPill,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: stage),
        if (w.paired)
          Padding(
            padding: EdgeInsets.fromLTRB(
              S.x2 + S.hair,
              0,
              S.x2 + S.hair,
              _foot(c),
            ),
            child: _liveBanner(p),
          ),
      ],
    );
  }

  /// Where the reference has its broadcast switch: the heart rate the band is
  /// reading right now, which says at a glance that it is on and working.
  /// No number without a fresh reading; the line under the title says why.
  Widget _liveBanner(P p) {
    final w = widget;
    final bpm = w.heartRate;
    final why = bpm != null
        ? 'LIVE FROM YOUR BAND'
        : w.connected
        ? 'WAITING FOR A READING'
        : 'CONNECT THE BAND TO SEE IT';
    return Semantics(
      label: bpm == null
          ? 'Heart rate now: none. ${why.toLowerCase()}'
          : 'Heart rate now: $bpm beats per minute',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: S.x16 + S.x1 + S.half),
          padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x6, S.x3),
          decoration: const BoxDecoration(color: DS.card, borderRadius: R.rXl),
          child: Row(
            children: [
              Container(
                width: S.x8 + S.half,
                height: S.x8 + S.half,
                decoration: const BoxDecoration(
                  color: DS.disc,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: CustomPaint(
                  size: const Size.square(I.md),
                  painter: HeartPainter(p.ink),
                ),
              ),
              const SizedBox(width: S.x6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'HEART RATE NOW',
                      style: F.cap.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: S.x1),
                    Text(
                      why,
                      style: DS.kicker.copyWith(
                        color: DS.sub,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: S.x3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    bpm == null ? '--' : '$bpm',
                    style: F.n24.copyWith(color: bpm == null ? DS.sub : p.ink),
                  ),
                  const SizedBox(width: S.x1),
                  Text('BPM', style: DS.kicker.copyWith(color: DS.sub)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One action: its card, and a line under it saying what it does.
  Widget _item(
    P p,
    Object icon,
    String title,
    String about,
    VoidCallback? onTap, {
    IconData? badge,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      MoreRow(icon, title, badge: badge, onTap: onTap),
      Padding(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x6),
        child: Text(about, style: F.cap.copyWith(color: p.ink3, height: 1.5)),
      ),
    ],
  );

  Widget _advanced(BuildContext c, P p) {
    final w = widget;
    Widget fact(Object icon, String label, String value) => Expanded(
      child: Column(
        children: [
          iconOf(icon, size: I.xl, color: p.ink3),
          const SizedBox(height: S.x3),
          Text(
            label,
            style: F.over.copyWith(
              color: p.ink3,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: S.half),
          Text(
            value,
            textAlign: TextAlign.center,
            style: F.num(
              F.cap,
            ).copyWith(color: p.ink, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(S.x4, S.x8, S.x4, S.x10 + _foot(c)),
      children: [
        if (w.serial != null || w.firmware != null) ...[
          Row(
            children: [
              if (w.serial != null)
                fact(DeviceGlyph.band, 'DEVICE ID', w.serial!),
              if (w.firmware != null)
                fact(LucideIcons.cpu, 'FIRMWARE', w.firmware!),
            ],
          ),
          const SizedBox(height: S.x8),
        ],
        _item(
          p,
          DeviceGlyph.band,
          w.paired ? 'Pair another band' : 'Pair a band',
          w.paired
              ? 'Pair a different band with Locus. The band paired now is '
                    'forgotten first.'
              : 'Pair your band with Locus.',
          w.onPair,
          badge: LucideIcons.plus,
        ),
        if (w.paired)
          _item(
            p,
            DeviceGlyph.band,
            'Unpair band',
            'Forget your band in Locus. It stops syncing until you pair it '
                'again; everything already saved on this phone stays.',
            w.onUnpair,
            badge: LucideIcons.minus,
          ),
        _item(
          p,
          LucideIcons.bluetooth,
          'Other devices',
          'Chest straps, rings and scales paired beside the band, and which '
              'one is trusted first.',
          w.onOtherDevices,
        ),
        if (w.paired)
          _item(
            p,
            LucideIcons.radar,
            'Find my band',
            'How near your band is, from its Bluetooth signal, and a buzz to '
                'hear it by.',
            w.onFind,
          ),
        if (w.buzzes)
          _item(
            p,
            LucideIcons.vibrate,
            'Band buzzes',
            'Which phone notifications the band buzzes for.',
            w.onBuzzes,
          ),
        _item(
          p,
          LucideIcons.hand,
          'Double-tap',
          'What a double-tap on the band does.',
          w.onDoubleTap,
        ),
        if (w.onCompare != null)
          _item(
          p,
          LucideIcons.gitCompareArrows,
          'Compare with watch',
          'Your band’s numbers next to another watch’s.',
          w.onCompare,
        ),
      ],
    );
  }
}

/// A tab name in caps, underlined while it is the one shown.
class _TabLabel extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _TabLabel(this.label, {required this.on, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      semanticLabel: label,
      onTap: onTap,
      // 44 square at least, the name and its underline in the lower left of
      // it (a Pressable would otherwise centre a word narrower than 44).
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: S.tap, minHeight: S.tap),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label.toUpperCase(),
                  style: DS.tab.copyWith(color: on ? p.ink : DS.tabOff),
                ),
                const SizedBox(height: S.x1 + S.half),
                Container(
                  height: S.half,
                  decoration: BoxDecoration(
                    color: p.ink.withValues(alpha: on ? 1 : 0),
                    borderRadius: R.rPill,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The sync mark beside SYNCED TO, after the reference's: a cloud outline
/// with an arrow up in it. While the band catches up a bright stretch runs
/// round the outline, a lap every [DS.cloudLap] seconds; once it has caught
/// up the run stops and a green tick takes the arrow's place.
class _SyncCloud extends StatefulWidget {
  final bool syncing, done;
  const _SyncCloud({required this.syncing, required this.done});

  @override
  State<_SyncCloud> createState() => _SyncCloudState();
}

class _SyncCloudState extends State<_SyncCloud>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((t) => _phase.value =
      (t.inMicroseconds / Duration.microsecondsPerSecond / DS.cloudLap) % 1);
  final _phase = ValueNotifier<double>(0);

  void _sync() {
    final run = widget.syncing && Motion.enabled(context);
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_SyncCloud old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Semantics(
        label: widget.syncing
            ? 'Syncing'
            : widget.done
                ? 'Synced'
                : 'Not synced yet',
        child: CustomPaint(
          size: const Size.square(I.xl),
          painter: _CloudPaint(
            phase: _phase,
            running: widget.syncing,
            done: widget.done,
          ),
        ),
      );
}

class _CloudPaint extends CustomPainter {
  final ValueNotifier<double> phase;
  final bool running, done;
  _CloudPaint({required this.phase, required this.running, required this.done})
      : super(repaint: phase);

  /// A cloud drawn symmetric about the middle of its 24-unit square: a big
  /// crown between two equal shoulders over a flat foot, so the arrow and
  /// the tick can sit dead centre in it.
  static final Path _cloud = Path.combine(
    PathOperation.union,
    Path.combine(
      PathOperation.union,
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(6.6, 14.3), radius: 3.9))
        ..addOval(Rect.fromCircle(center: const Offset(17.4, 14.3), radius: 3.9)),
      Path()..addOval(Rect.fromCircle(center: const Offset(12, 10.6), radius: 5.6)),
    ),
    Path()..addRect(const Rect.fromLTRB(6.6, 13, 17.4, 18.2)),
  );

  /// The middle of the cloud's body, where the arrow and tick are centred.
  static const _mid = Offset(12, 13.2);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
        _cloud, Paint.from(line)..color = running ? DS.cloudIdle : DC.pure);
    if (running) {
      // The bright stretch: a fifth of the outline, its tail fading.
      final m = _cloud.computeMetrics().first;
      final len = m.length, run = len * .22;
      final head = phase.value * len;
      const steps = 8;
      for (var i = 0; i < steps; i++) {
        final a = head - run + run * i / steps;
        final b = head - run + run * (i + 1) / steps;
        final seg = Paint.from(line)
          ..strokeWidth = 1.9
          ..color = DC.pure.withValues(alpha: (i + 1) / steps);
        _stroke(canvas, m, a, b, len, seg);
      }
    }
    canvas.translate(_mid.dx, _mid.dy);
    if (done) {
      canvas.drawPath(
          Path()
            ..moveTo(-3.1, .1)
            ..lineTo(-.9, 2.2)
            ..lineTo(3.1, -2.1),
          Paint.from(line)
            ..strokeWidth = 1.8
            ..color = DS.connected);
    } else {
      final arrow = Paint.from(line)..color = DC.pure;
      canvas.drawLine(const Offset(0, 3), const Offset(0, -3), arrow);
      canvas.drawPath(
          Path()
            ..moveTo(-2.5, -.5)
            ..lineTo(0, -3)
            ..lineTo(2.5, -.5),
          arrow);
    }
    canvas.restore();
  }

  /// Strokes [from]..[to] along [m], wrapping past the start.
  static void _stroke(
      Canvas c, PathMetric m, double from, double to, double len, Paint p) {
    if (from < 0 && to <= 0) {
      c.drawPath(m.extractPath(from + len, to + len), p);
    } else if (from < 0) {
      c.drawPath(m.extractPath(from + len, len), p);
      c.drawPath(m.extractPath(0, to), p);
    } else {
      c.drawPath(m.extractPath(from, math.min(to, len)), p);
    }
  }

  @override
  bool shouldRepaint(_CloudPaint old) =>
      old.running != running || old.done != done;
}
