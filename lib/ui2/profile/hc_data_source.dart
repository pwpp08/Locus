// hc_data_source.dart — the Health Connect / Apple Health DATA SOURCE screen,
// laid out directly off the reference screenshots: a single dark rounded card
// with the Health Connect icon badge, connection status, live multi-step sync
// progress bar, full-width primary action button (SYNC NOW / SYNCING...),
// Open Health Connect and Re-import rows, and an expandable Data types list
// backed by real platform permission checks (never fabricated).

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:health/health.dart';
import 'package:provider/provider.dart';

import '../../data/db.dart' show LocalDb;
import '../../health/hc_cycle.dart' show importCycleFromHealthConnect;
import '../../health/hc_wearable.dart' show HcWearable, hcCursor;
import '../../health/health_history_import.dart' show HealthHistoryImporter;
import '../../health/health_import_state.dart' show isAppleHealth, storeName;
import '../../health/health_measurement_import.dart'
    show ImportedMeasurementImporter;
import '../../health/health_workout_import.dart' show HealthWorkoutImporter;
import '../../state/app_state.dart';
import '../ui2.dart';

/// One row inside the expandable `Data types` accordion.
class HcTypePermission {
  final String label;

  /// `true` when granted, `false` when denied/not granted, `null` while
  /// checking or when the platform doesn't expose a read status.
  final bool? allowed;

  /// Optional Health Connect / HealthKit data type checked by this row.
  final HealthDataType? type;

  const HcTypePermission({
    required this.label,
    this.allowed,
    this.type,
  });
}

/// The Health Connect data types declared in `AndroidManifest.xml`, in the
/// reference screen's order.
const List<(String, HealthDataType)> kHcManifestReadTypes = [
  ('Sleep', HealthDataType.SLEEP_SESSION),
  ('Heart rate', HealthDataType.HEART_RATE),
  ('Resting heart rate', HealthDataType.RESTING_HEART_RATE),
  ('Heart rate variability', HealthDataType.HEART_RATE_VARIABILITY_RMSSD),
  ('Respiratory rate', HealthDataType.RESPIRATORY_RATE),
  ('Blood oxygen', HealthDataType.BLOOD_OXYGEN),
  ('Steps', HealthDataType.STEPS),
  ('Distance', HealthDataType.DISTANCE_DELTA),
  ('Exercise', HealthDataType.WORKOUT),
  ('Calories', HealthDataType.TOTAL_CALORIES_BURNED),
  ('Active calories', HealthDataType.ACTIVE_ENERGY_BURNED),
  ('Weight', HealthDataType.WEIGHT),
  ('Height', HealthDataType.HEIGHT),
  ('Body fat', HealthDataType.BODY_FAT_PERCENTAGE),
  ('Blood glucose', HealthDataType.BLOOD_GLUCOSE),
  ('Blood pressure', HealthDataType.BLOOD_PRESSURE_SYSTOLIC),
  ('Body temperature', HealthDataType.BODY_TEMPERATURE),
  ('Period flow', HealthDataType.MENSTRUATION_FLOW),
];

/// Apple Health read types corresponding to the same list on iOS.
const List<(String, HealthDataType)> kAppleHealthReadTypes = [
  ('Sleep', HealthDataType.SLEEP_SESSION),
  ('Heart rate', HealthDataType.HEART_RATE),
  ('Resting heart rate', HealthDataType.RESTING_HEART_RATE),
  ('Heart rate variability', HealthDataType.HEART_RATE_VARIABILITY_SDNN),
  ('Respiratory rate', HealthDataType.RESPIRATORY_RATE),
  ('Blood oxygen', HealthDataType.BLOOD_OXYGEN),
  ('Steps', HealthDataType.STEPS),
  ('Distance', HealthDataType.DISTANCE_WALKING_RUNNING),
  ('Exercise', HealthDataType.WORKOUT),
  ('Active calories', HealthDataType.ACTIVE_ENERGY_BURNED),
  ('Weight', HealthDataType.WEIGHT),
  ('Height', HealthDataType.HEIGHT),
  ('Body fat', HealthDataType.BODY_FAT_PERCENTAGE),
  ('Blood glucose', HealthDataType.BLOOD_GLUCOSE),
  ('Blood pressure', HealthDataType.BLOOD_PRESSURE_SYSTOLIC),
  ('Body temperature', HealthDataType.BODY_TEMPERATURE),
  ('Period flow', HealthDataType.MENSTRUATION_FLOW),
];

/// Pure presentation of the DATA SOURCE screen (used by tests & the screen).
class HcDataSourceView extends StatefulWidget {
  final String title;
  final String sourceName;
  final String statusText;
  final bool isApple;
  final bool syncing;
  final bool connected;

  /// Label beside the progress bar (e.g. `Reading Health Connect...`).
  final String? progressLabel;

  /// Progress from 0.0 to 1.0.
  final double progress;
  final List<HcTypePermission> permissions;
  final bool initialExpanded;
  final VoidCallback? onSync;
  final VoidCallback? onOpenStore;
  final VoidCallback? onReimport;
  final VoidCallback? onRequestPermissions;
  final VoidCallback? onClose;

  /// Optional extra cards rendered below the main Data Source card (e.g. write
  /// toggle in Integrations, Forget device in Device detail).
  final List<Widget> footer;

  const HcDataSourceView({
    super.key,
    this.title = 'DATA SOURCE',
    required this.sourceName,
    required this.statusText,
    this.isApple = false,
    this.syncing = false,
    this.connected = true,
    this.progressLabel,
    this.progress = 0,
    this.permissions = const [],
    this.initialExpanded = false,
    this.onSync,
    this.onOpenStore,
    this.onReimport,
    this.onRequestPermissions,
    this.onClose,
    this.footer = const [],
  });

  @override
  State<HcDataSourceView> createState() => _HcDataSourceViewState();
}

class _HcDataSourceViewState extends State<HcDataSourceView> {
  late bool _expanded = widget.initialExpanded;

  String _summaryText() {
    if (widget.permissions.isEmpty) return 'Not checked';
    final known = widget.permissions.where((e) => e.allowed != null).toList();
    if (known.isEmpty) return 'Checking…';
    final allowed = known.where((e) => e.allowed == true).length;
    if (allowed == widget.permissions.length) return 'All allowed';
    return '$allowed/${widget.permissions.length} allowed';
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final syncing = widget.syncing;
    final pct = (widget.progress.clamp(0.0, 1.0) * 100).round();
    final showProgress =
        syncing || (widget.progressLabel != null && widget.progressLabel!.isNotEmpty);

    return Scaffold(
      backgroundColor: HC.page,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Top bar
            SizedBox(
              height: S.x12 + S.x2,
              child: Row(
                children: [
                  Pressable(
                    semanticLabel: 'Back',
                    onTap: widget.onClose ?? () => Navigator.of(c).maybePop(),
                    child: SizedBox.square(
                      dimension: S.tap + S.x4,
                      child: Icon(
                        LucideIcons.chevronLeft,
                        size: I.xl,
                        color: DC.pure,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      widget.title.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: F.caps.copyWith(
                        color: DC.pure,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: S.tap + S.x4),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  S.x4,
                  S.x2,
                  S.x4,
                  S.x10 + MediaQuery.viewPaddingOf(c).bottom,
                ),
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: HC.card,
                      borderRadius:
                          const BorderRadius.all(Radius.circular(HC.cardRadius)),
                      border: Border.all(color: HC.cardRim, width: S.hair),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            S.x5,
                            S.x5,
                            S.x5,
                            S.x5,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'DATA SOURCE',
                                style: F.caps.copyWith(
                                  color: DC.pure,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.4,
                                ),
                              ),
                              const SizedBox(height: S.x5),
                              Row(
                                children: [
                                  _StoreBadge(isApple: widget.isApple),
                                  const SizedBox(width: S.x4),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          widget.sourceName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: F.head.copyWith(
                                            color: DC.pure,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: S.half),
                                        Text(
                                          widget.statusText,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: F.cap.copyWith(color: DS.sub),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (showProgress) ...[
                                const SizedBox(height: S.x6),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        widget.progressLabel ?? 'Syncing…',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: F.body.copyWith(
                                          color: DC.pure,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: S.x1),
                                    Text(
                                      '$pct%',
                                      style: F.num(F.body).copyWith(
                                        color: DC.pure,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: S.x2),
                                ClipRRect(
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(HC.barH / 2),
                                  ),
                                  child: Container(
                                    height: HC.barH,
                                    color: HC.barTrack,
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor:
                                          widget.progress.clamp(0.0, 1.0),
                                      child: Container(color: DC.pure),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: S.x5),
                              Pressable(
                                semanticLabel: syncing
                                    ? 'Syncing'
                                    : widget.connected
                                        ? 'Sync now'
                                        : 'Connect',
                                onTap: syncing ? null : widget.onSync,
                                child: Container(
                                  height: HC.buttonH,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: syncing ? HC.syncingFill : DC.pure,
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(HC.buttonRadius),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _SyncSpinner(
                                        spinning: syncing,
                                        color: syncing
                                            ? HC.syncingInk
                                            : DC.scrim,
                                      ),
                                      const SizedBox(width: S.x2),
                                      Text(
                                        syncing
                                            ? 'SYNCING...'
                                            : widget.connected
                                                ? 'SYNC NOW'
                                                : 'CONNECT',
                                        style: F.caps.copyWith(
                                          color: syncing
                                              ? HC.syncingInk
                                              : DC.scrim,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.4,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(color: HC.divider, height: S.hair),
                        _ActionRow(
                          label: 'Open ${widget.isApple ? 'Apple Health' : 'Health Connect'}',
                          enabled: widget.onOpenStore != null,
                          onTap: widget.onOpenStore,
                        ),
                        const Divider(color: HC.divider, height: S.hair),
                        _ActionRow(
                          label: 'Re-import',
                          enabled: !syncing && widget.onReimport != null,
                          onTap: syncing ? null : widget.onReimport,
                        ),
                        const Divider(color: HC.divider, height: S.hair),
                        // Expandable Data types header
                        Pressable(
                          semanticLabel: _expanded
                              ? 'Collapse data types'
                              : 'Expand data types',
                          onTap: () => setState(() => _expanded = !_expanded),
                          child: Container(
                            constraints:
                                const BoxConstraints(minHeight: HC.rowH),
                            padding: const EdgeInsets.symmetric(horizontal: S.x5),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Data types',
                                    style: F.body.copyWith(
                                      color: DC.pure,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Text(
                                  _summaryText(),
                                  style: F.body.copyWith(color: DS.sub),
                                ),
                                const SizedBox(width: S.x2),
                                Icon(
                                  _expanded
                                      ? LucideIcons.chevronUp
                                      : LucideIcons.chevronDown,
                                  size: I.md,
                                  color: DS.sub,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_expanded)
                          for (final perm in widget.permissions) ...[
                            const Divider(color: HC.divider, height: S.hair),
                            _PermissionRow(
                              perm: perm,
                              onTap: perm.allowed == false
                                  ? widget.onRequestPermissions
                                  : null,
                            ),
                          ],
                      ],
                    ),
                  ),
                  for (final w in widget.footer) ...[
                    const SizedBox(height: S.x4),
                    w,
                  ],
                  if (!widget.connected && widget.onRequestPermissions != null) ...[
                    const SizedBox(height: S.x3),
                    Center(
                      child: Text(
                        'Allow access in ${widget.isApple ? 'Apple Health' : 'Health Connect'} to sync.',
                        style: F.cap.copyWith(color: p.ink3),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final String label;
  final bool enabled;
  final VoidCallback? onTap;
  const _ActionRow({
    required this.label,
    required this.enabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) => Pressable(
        semanticLabel: label,
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: HC.rowH),
          padding: const EdgeInsets.symmetric(horizontal: S.x5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: F.body.copyWith(
                    color: enabled ? DC.pure : DS.model,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Icon(
                LucideIcons.chevronRight,
                size: I.md,
                color: enabled ? DS.sub : DS.model,
              ),
            ],
          ),
        ),
      );
}

class _PermissionRow extends StatelessWidget {
  final HcTypePermission perm;
  final VoidCallback? onTap;
  const _PermissionRow({required this.perm, this.onTap});

  @override
  Widget build(BuildContext c) {
    final allowed = perm.allowed;
    final row = Container(
      constraints: const BoxConstraints(minHeight: HC.rowH),
      padding: const EdgeInsets.symmetric(horizontal: S.x5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              perm.label,
              style: F.body.copyWith(
                color: DC.pure,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Text(
            allowed == null
                ? 'Checking…'
                : allowed
                    ? 'Allowed'
                    : 'Not allowed',
            style: F.cap.copyWith(
              color: allowed == true ? DS.sub : DS.model,
            ),
          ),
          const SizedBox(width: S.x3),
          if (allowed == true)
            const Icon(LucideIcons.check, size: I.md, color: HC.allowed)
          else if (allowed == false)
            const Icon(LucideIcons.x, size: I.sm, color: DS.model)
          else
            const SizedBox(width: I.md),
        ],
      ),
    );
    return onTap == null
        ? row
        : Pressable(
            semanticLabel: '${perm.label}, tap to allow',
            onTap: onTap,
            child: row,
          );
  }
}

/// Crisp white rounded-square badge with a custom-painted Health Connect (or
/// Apple Health) emblem — zero image assets needed.
class _StoreBadge extends StatelessWidget {
  final bool isApple;
  const _StoreBadge({required this.isApple});

  @override
  Widget build(BuildContext c) => Container(
        width: HC.iconBox,
        height: HC.iconBox,
        decoration: const BoxDecoration(
          color: DC.pure,
          borderRadius: BorderRadius.all(Radius.circular(HC.iconRadius)),
        ),
        child: isApple
            ? const Icon(LucideIcons.heart, size: I.lg, color: HC.logoRed)
            : CustomPaint(painter: _HealthConnectLogoPainter()),
      );
}

class _HealthConnectLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final s = size.shortestSide;
    final stroke = s * 0.145;
    final r = s * 0.14;

    // Left lobe (dark blue tilted capsule)
    canvas.save();
    canvas.translate(cx - s * 0.085, cy + s * 0.02);
    canvas.rotate(-math.pi / 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: s * 0.24, height: s * 0.44),
        Radius.circular(r),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = HC.logoDark,
    );
    canvas.restore();

    // Right lobe (bright blue / teal tilted capsule)
    canvas.save();
    canvas.translate(cx + s * 0.085, cy + s * 0.02);
    canvas.rotate(math.pi / 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: s * 0.24, height: s * 0.44),
        Radius.circular(r),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = HC.logoBlue,
    );
    canvas.restore();

    // Teal dot accent matching the upper-right highlight
    canvas.drawCircle(
      Offset(cx + s * 0.11, cy + s * 0.03),
      s * 0.055,
      Paint()..color = HC.logoTeal,
    );
  }

  @override
  bool shouldRepaint(covariant _HealthConnectLogoPainter oldDelegate) => false;
}

/// Ticker-driven spinning refresh icon (respects reduced motion; avoids
/// infinite `AnimationController.repeat()`).
class _SyncSpinner extends StatefulWidget {
  final bool spinning;
  final Color color;
  const _SyncSpinner({required this.spinning, required this.color});

  @override
  State<_SyncSpinner> createState() => _SyncSpinnerState();
}

class _SyncSpinnerState extends State<_SyncSpinner>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((elapsed) {
    _turns.value =
        (elapsed.inMicroseconds / Duration.microsecondsPerSecond) * 0.85;
  });
  final _turns = ValueNotifier<double>(0);

  void _sync() {
    final active = widget.spinning && Motion.enabled(context);
    if (active && !_ticker.isActive) {
      _ticker.start();
    } else if (!active && _ticker.isActive) {
      _ticker.stop();
      _turns.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_SyncSpinner old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder<double>(
        valueListenable: _turns,
        builder: (_, t, child) => Transform.rotate(
          angle: t * 2 * math.pi,
          child: child,
        ),
        child: Icon(LucideIcons.refreshCw, size: I.md, color: widget.color),
      );
}

/// Live Health Connect / Apple Health Data Source screen wired to real
/// platform permissions and real import + derive passes.
class HcDataSourceScreen extends StatefulWidget {
  /// Optional specific wearable package id (`com.ouraring.oura`, etc.) when
  /// opened from an `hc:<pkg>` device row.
  final String? packageId;

  /// Optional display name override (otherwise `Health Connect` / `Apple Health`).
  final String? deviceName;

  /// Extra cards placed below the main Data Source card.
  final List<Widget> footer;

  const HcDataSourceScreen({
    super.key,
    this.packageId,
    this.deviceName,
    this.footer = const [],
  });

  @override
  State<HcDataSourceScreen> createState() => _HcDataSourceScreenState();
}

class _HcDataSourceScreenState extends State<HcDataSourceScreen> {
  final _health = Health();
  bool _syncing = false;
  bool _connected = false;
  String? _progressLabel;
  double _progress = 0;
  String _statusText = 'Checking access…';
  List<HcTypePermission> _permissions = const [];

  @override
  void initState() {
    super.initState();
    _permissions = [
      for (final (label, type) in _types)
        HcTypePermission(label: label, type: type),
      if (!isAppleHealth) const HcTypePermission(label: 'Past data'),
    ];
    unawaited(_loadPermissions());
  }

  List<(String, HealthDataType)> get _types =>
      isAppleHealth ? kAppleHealthReadTypes : kHcManifestReadTypes;

  Future<void> _loadPermissions() async {
    final next = <HcTypePermission>[];
    var anyGranted = false;
    try {
      await _health.configure();
      for (final (label, type) in _types) {
        bool? ok;
        try {
          ok = await _health.hasPermissions(
            [type],
            permissions: const [HealthDataAccess.READ],
          );
        } catch (_) {
          ok = null;
        }
        if (ok == true) anyGranted = true;
        next.add(HcTypePermission(label: label, type: type, allowed: ok));
      }
      if (!isAppleHealth) {
        bool? histOk;
        try {
          histOk = await _health.isHealthDataHistoryAuthorized();
        } catch (_) {
          histOk = null;
        }
        next.add(HcTypePermission(label: 'Past data', allowed: histOk));
      }
    } catch (_) {
      for (final (label, type) in _types) {
        next.add(HcTypePermission(label: label, type: type, allowed: false));
      }
      if (!isAppleHealth) {
        next.add(const HcTypePermission(label: 'Past data', allowed: false));
      }
    }
    if (!mounted) return;
    setState(() {
      _permissions = next;
      _connected = anyGranted || widget.packageId != null;
      if (!_syncing) {
        _statusText = anyGranted
            ? 'Connected'
            : widget.packageId != null
                ? 'Connected · check permissions'
                : 'Not connected';
      }
    });
  }

  Future<void> _requestPermissions() async {
    try {
      await _health.configure();
      final types = [for (final (_, t) in _types) t];
      final perms = [for (final _ in types) HealthDataAccess.READ];
      await _health.requestAuthorization(types, permissions: perms);
      if (!isAppleHealth) {
        try {
          await _health.requestHealthDataHistoryAuthorization();
        } catch (_) {}
      }
    } catch (_) {}
    await _loadPermissions();
  }

  Future<void> _runSync({required bool fullReimport}) async {
    if (_syncing) return;
    final app = _safeApp(context);
    setState(() {
      _syncing = true;
      _statusText = 'Syncing...';
      _progressLabel = 'Reading $storeName...';
      _progress = 0.12;
    });
    try {
      if (fullReimport && widget.packageId != null) {
        await LocalDb.setCursor(hcCursor(widget.packageId!), '');
      }
      if (mounted) {
        setState(() {
          _progressLabel = 'Reading $storeName...';
          _progress = 0.35;
        });
      }
      if (widget.packageId != null) {
        await HcWearable().read(widget.packageId!);
      } else {
        await HcWearable.readAll();
      }
      if (mounted) {
        setState(() {
          _progressLabel = 'Reading $storeName...';
          _progress = 0.62;
        });
      }
      try {
        await HealthWorkoutImporter().sync();
      } catch (_) {}
      try {
        await HealthHistoryImporter().sync();
      } catch (_) {}
      try {
        await ImportedMeasurementImporter().sync();
      } catch (_) {}
      if (!Platform.isIOS) {
        try {
          await importCycleFromHealthConnect();
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _progressLabel = 'Scoring Recovery, Sleep and Strain...';
          _progress = 0.80;
        });
      }
      try {
        await app?.reanalyzeForNapEdit();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _progressLabel = 'Matching your journal...';
          _progress = 0.96;
        });
      }
      app?.insightsRevision.value++;
      if (mounted) {
        setState(() {
          _progressLabel = 'Matching your journal...';
          _progress = 1.0;
        });
      }
      await Future<void>.delayed(Motion.fast * 2);
      if (mounted) {
        setState(() {
          _syncing = false;
          _connected = true;
          _progressLabel = null;
          _progress = 0;
          _statusText = 'Connected · Synced just now';
        });
      }
      await _loadPermissions();
    } catch (_) {
      if (mounted) {
        setState(() {
          _syncing = false;
          _progressLabel = null;
          _progress = 0;
          _statusText = 'Sync failed — tap to retry';
        });
      }
    }
  }

  static AppState? _safeApp(BuildContext c) {
    try {
      return c.read<AppState>();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext c) {
    final app = _safeApp(c);
    final label = widget.deviceName == null || widget.deviceName!.isEmpty
        ? storeName
        : '${widget.deviceName!} · $storeName';
    return HcDataSourceView(
      sourceName: label,
      statusText: _statusText,
      isApple: isAppleHealth,
      syncing: _syncing,
      connected: _connected,
      progressLabel: _progressLabel,
      progress: _progress,
      permissions: _permissions,
      onSync: _connected
          ? () => unawaited(_runSync(fullReimport: false))
          : () => unawaited(_requestPermissions()),
      onOpenStore: app == null ? null : () => unawaited(app.openHealthConnect()),
      onReimport: () => unawaited(_runSync(fullReimport: true)),
      onRequestPermissions: () => unawaited(_requestPermissions()),
      footer: widget.footer,
    );
  }
}
