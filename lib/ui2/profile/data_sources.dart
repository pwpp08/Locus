// Data sources: which device each part of the day comes from, in one place
// (the user, 2026-12-03, replacing "Daytime and sleep", "Which source wins"
// and the metric pages' "Prefer this device").
//
// Three ordered lists, Sleep, Workouts and the rest of the day: each part
// comes from the first device on its list that recorded it, and the next one
// fills in when that one was off. Two devices are never averaged. Under them,
// the switch that lets a device be used at all (rule R6), and the
// per-measurement override for the rare case one signal should come from
// somewhere else (the old priority editor, one tap further).
//
// The pure half ([DataSourcesView]) draws values so the gallery can show it;
// [DataSourcesScreen] reads the paired devices and writes through
// `canonical.dart` (`setSourceOrder`, `setSourceOn`), which re-derives the
// days a change moves.

import 'package:flutter/material.dart';
import '../../health/health_source.dart' show shownDeviceLabel;
import 'package:provider/provider.dart';

import '../../compute/inputs/canonical.dart';
import '../../compute/inputs/source_order.dart';
import '../../data/db.dart' show LocalDb;
import '../../l10n/display_text.dart';
import '../../state/app_state.dart';
import '../ui2.dart';
import 'devices.dart'
    show SignalPriorityScreen, contendedSignalsOf, liveSources;
import 'hc_connect.dart' show hcDeviceKind;
import 'profile.dart';
import 'wearable_numbers.dart' show wearableName;

/// One device as the page draws it.
typedef SourceRowData = ({String id, String label, Object icon, bool on});

/// The lists' titles, in the page's order.
const kSourceUseTitles = {
  SourceUse.sleep: 'Sleep',
  SourceUse.workout: 'Workouts',
  SourceUse.day: 'Rest of the day',
};

/// A device's icon by adapter: its own look, a watch for a phone's health
/// store (a Galaxy Watch arrives through it).
Object sourceIcon(String adapter, {bool primary = false}) => primary
    ? DeviceGlyph.band
    : DeviceGlyph(deviceKindOf(adapter) ?? DeviceKind.watch);

class DataSourcesView extends StatelessWidget {
  /// Each list's devices in order, flagged-on only.
  final Map<SourceUse, List<SourceRowData>> lists;

  /// Every paired device but the band, with its on/off switch.
  final List<SourceRowData> devices;
  final bool busy;
  final void Function(SourceUse use, List<String> ids)? onReorder;
  final void Function(String id, bool on)? onToggle;

  /// The per-measurement override; null hides the row (nothing contends).
  final VoidCallback? onPerMeasurement;

  const DataSourcesView({
    super.key,
    this.lists = const {},
    this.devices = const [],
    this.busy = false,
    this.onReorder,
    this.onToggle,
    this.onPerMeasurement,
  });

  Widget _list(BuildContext c, SourceUse use) {
    final p = P.of(c);
    final rows = lists[use] ?? const <SourceRowData>[];
    return Section(
      uiText(c, kSourceUseTitles[use]!),
      Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4),
        child: ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: !busy,
          onReorder: (from, to) {
            final ids = [for (final r in rows) r.id];
            // `to` is the index before the removal.
            ids.insert(to > from ? to - 1 : to, ids.removeAt(from));
            onReorder?.call(use, ids);
          },
          children: [
            for (final (i, r) in rows.indexed)
              SetRow(
                r.icon,
                C.dialStrain,
                r.label,
                key: ValueKey('${use.name}:${r.id}'),
                keepCase: true,
                sub: uiText(c, i == 0 ? 'Main' : 'If the one above was off'),
                trailing: rows.length > 1
                    ? Icon(LucideIcons.gripVertical, size: I.md, color: p.ink3)
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(uiText(c, 'Data sources'),
                sub: uiText(c, 'Which device each number comes from')),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
              children: [
                Text(
                  uiText(c,
                      'Each part of your day comes from the first device on its list that recorded it. If that one was off, charging or not worn, the next one fills in. Two devices are never averaged, and every score is calculated by Locus.'),
                  style: F.cap.copyWith(color: p.ink3, height: 1.5),
                ),
                const SizedBox(height: S.x4),
                for (final use in kSourceUseTitles.keys) _list(c, use),
                Text(
                  uiText(c, 'Hold a device and drag it to change the order.'),
                  // A caption under a card is centred (DESIGN.md).
                  textAlign: TextAlign.center,
                  style: F.over.copyWith(color: p.ink3),
                ),
                if (devices.isNotEmpty) ...[
                  const SizedBox(height: S.x4),
                  Section(
                    uiText(c, 'Use for scores'),
                    Surface(
                      pad: const EdgeInsets.symmetric(horizontal: S.x4),
                      child: Column(children: [
                        for (final d in devices)
                          SetRow(
                            d.icon,
                            C.dialStrain,
                            d.label,
                            keepCase: true,
                            sub: uiText(
                                c,
                                d.on
                                    ? 'On every list above'
                                    : 'Left out of every list'),
                            switchValue: d.on,
                            onTap: busy
                                ? null
                                : () => onToggle?.call(d.id, !d.on),
                          ),
                      ]),
                    ),
                  ),
                ],
                if (onPerMeasurement != null) ...[
                  const SizedBox(height: S.x4),
                  Surface(
                    pad: const EdgeInsets.symmetric(horizontal: S.x4),
                    child: SetRow(
                      LucideIcons.arrowUpDown,
                      C.dialStrain,
                      uiText(c, 'Per measurement'),
                      sub: uiText(c,
                          'One measurement from another device, such as heart-rate variability from a chest strap'),
                      onTap: busy ? null : onPerMeasurement,
                    ),
                  ),
                ],
                const SizedBox(height: S.x4),
                Text(
                  uiText(c,
                      'A change recalculates the days it moves. Turning a device on that has not been checked on real hardware is experimental.'),
                  textAlign: TextAlign.center,
                  style: F.over.copyWith(color: p.ink3, height: 1.5),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.only(top: S.x4),
                    child: Center(
                        child: SizedBox.square(
                            dimension: S.x6,
                            child: CircularProgressIndicator(strokeWidth: 2))),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class DataSourcesScreen extends StatefulWidget {
  const DataSourcesScreen({super.key});

  @override
  State<DataSourcesScreen> createState() => _DataSourcesScreenState();
}

class _DataSourcesScreenState extends State<DataSourcesScreen> {
  Map<SourceUse, List<SourceRowData>> _lists = const {};
  List<SourceRowData> _devices = const [];
  List<SourceDevice> _all = const [];
  bool _contended = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final contended = contendedSignalsOf(liveSources(app)).isNotEmpty;
    final labels = {
      for (final r in await LocalDb.deviceRows())
        r['id'] as String: shownDeviceLabel(r['label'] as String?) ??
            wearableName((r['adapter_id'] as String?) ?? ''),
    };
    final all = [
      for (final d in await sourceDevices())
        // A band with no device row yet (none paired) is nobody's choice.
        if (!(isPrimarySource(d) && d.adapter == kNoBandAdapter)) d,
    ];
    SourceRowData row(SourceDevice d, bool on) => (
          id: d.id,
          label: labels[d.id] ?? wearableName(d.adapter),
          // A Health Connect device looks like what its app pairs with.
          icon: d.id.startsWith('hc:')
              ? DeviceGlyph(hcDeviceKind(d.id.substring(3)))
              : sourceIcon(d.adapter, primary: isPrimarySource(d)),
          on: on,
        );
    final on = {for (final d in all) d.id: await sourceOn(d)};
    final lists = <SourceUse, List<SourceRowData>>{};
    for (final use in SourceUse.values) {
      lists[use] = [
        for (final id in await sourceOrder(use))
          if (all.where((d) => d.id == id).firstOrNull case final d?)
            if (on[id] == true) row(d, true),
      ];
    }
    if (!mounted) return;
    setState(() {
      _all = all;
      _lists = lists;
      _devices = [
        for (final d in all)
          if (!isPrimarySource(d)) row(d, on[d.id] == true),
      ];
      _contended = contended;
    });
  }

  Future<void> _run(Future<void> Function() change) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await change();
    } catch (_) {/* the load below shows what is stored */}
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext c) => DataSourcesView(
        lists: _lists,
        devices: _devices,
        busy: _busy,
        onReorder: (use, ids) {
          // Shown at once; the stored list keeps the flagged-off devices
          // where they were, after the ones on it.
          setState(() => _lists = {
                ..._lists,
                use: [
                  for (final id in ids)
                    _lists[use]!.firstWhere((r) => r.id == id),
                ],
              });
          _run(() async {
            final full = await sourceOrder(use);
            await setSourceOrder(use, [
              ...ids,
              for (final id in full)
                if (!ids.contains(id)) id,
            ]);
          });
        },
        onToggle: (id, on) => _run(() async {
          final d = _all.firstWhere((d) => d.id == id);
          await setSourceOn(d, on);
        }),
        onPerMeasurement: _contended
            ? () => goto(c, const SignalPriorityScreen())
            : null,
      );
}
