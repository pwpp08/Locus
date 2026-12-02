import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../grammar.dart' show AppSwitch, BigButton, Pressable;
import '../../theme.dart' show C, F, I, P, R, S;
import '../../ui2.dart' show LucideIcons;
import '../trend_view.dart'
    show
        kCompareTile,
        kStrainRecoveryTile,
        kStressTile,
        kTrendCatalogue,
        trendMetricOf;

/// What the editor hands back: the tiles in order, and the metrics drawn as
/// something other than a row: their week chart (2×2), a half-width tile
/// (1×1) or a full-width tile (2×1).
typedef DashboardChoice = ({
  List<String> tiles,
  Set<String> expanded,
  Set<String> small,
  Set<String> wide,
});

/// How big a metric sits on My Dashboard.
enum DashSize { row, small, wide, large }

class HomeDashboardEditor extends StatefulWidget {
  final List<String> selected;

  /// Metrics currently drawn expanded (2×2), as a 1×1 and as a 2×1 tile.
  final Set<String> expanded, small, wide;
  const HomeDashboardEditor(
      {super.key,
      required this.selected,
      this.expanded = const {},
      this.small = const {},
      this.wide = const {}});

  @override
  State<HomeDashboardEditor> createState() => _HomeDashboardEditorState();
}

class _HomeDashboardEditorState extends State<HomeDashboardEditor> {
  late final List<String> _order = [
    ...widget.selected,
    for (final k in [
      kStressTile,
      kStrainRecoveryTile,
      kCompareTile,
      for (final m in kTrendCatalogue) m.id,
    ])
      if (!widget.selected.contains(k)) k,
  ];
  late final Set<String> _on = {...widget.selected};
  late final Map<String, DashSize> _size = {
    for (final k in widget.small) k: DashSize.small,
    for (final k in widget.wide) k: DashSize.wide,
    for (final k in widget.expanded) k: DashSize.large,
  };

  Set<String> _of(DashSize z) => {
        for (final e in _size.entries)
          if (e.value == z && _on.contains(e.key)) e.key,
      };

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(S.gutter, S.x5, S.gutter, S.x4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('MY DASHBOARD', style: F.caps.copyWith(color: p.ink)),
          const SizedBox(height: S.x1),
          Text('Choose what to show and how big: a row, or a 1×1, 2×1 or '
              '2×2 tile. Two 1×1 tiles sit side by side. Drag to reorder.',
              style: F.cap.copyWith(color: p.ink3)),
          const SizedBox(height: S.x3),
          SizedBox(
            height: MediaQuery.sizeOf(c).height * .55,
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: _order.length,
              onReorder: (from, to) => setState(() {
                if (to > from) to--;
                _order.insert(to, _order.removeAt(from));
              }),
              itemBuilder: (c, i) {
                final k = _order[i];
                final m = trendMetricOf(k);
                final title = m?.title ??
                    switch (k) {
                      kCompareTile => 'Compare metrics',
                      kStressTile => 'Stress Monitor',
                      _ => 'Strain & Recovery',
                    };
                return Padding(
                  key: ValueKey(k),
                  padding: const EdgeInsets.symmetric(vertical: S.x1),
                  child: Row(children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: SizedBox(
                        width: S.tap,
                        height: S.tap,
                        child: Icon(LucideIcons.gripVertical,
                            size: I.md, color: p.ink3),
                      ),
                    ),
                    Icon(
                        m?.icon ??
                            switch (k) {
                              kCompareTile => LucideIcons.gitCompareArrows,
                              kStressTile => LucideIcons.brain,
                              _ => LucideIcons.chartColumn,
                            },
                        size: I.md, color: p.ink2),
                    const SizedBox(width: S.x3),
                    Expanded(
                      child: Text(title, style: F.body.copyWith(color: p.ink)),
                    ),
                    // Row or tile. The other cards are always full width.
                    if (m != null)
                      _SizePicker(
                        size: _size[k] ?? DashSize.row,
                        enabled: _on.contains(k),
                        title: title,
                        onPick: (z) => setState(() => _size[k] = z),
                      ),
                    const SizedBox(width: S.x2),
                    AppSwitch(
                      _on.contains(k),
                      (v) => setState(() => v ? _on.add(k) : _on.remove(k)),
                      semanticLabel: title,
                    ),
                  ]),
                );
              },
            ),
          ),
          const SizedBox(height: S.x3),
          BigButton(
            l?.actionSave ?? 'Save',
            color: C.white,
            onTap: () => Navigator.of(c).pop<DashboardChoice>((
              tiles: [
                for (final k in _order)
                  if (_on.contains(k)) k,
              ],
              expanded: _of(DashSize.large),
              small: _of(DashSize.small),
              wide: _of(DashSize.wide),
            )),
          ),
        ]),
      ),
    );
  }
}

/// Row, 1×1, 2×1 or 2×2: four glyphs in one small tile, the chosen one lit.
class _SizePicker extends StatelessWidget {
  final DashSize size;
  final bool enabled;
  final String title;
  final ValueChanged<DashSize> onPick;
  const _SizePicker({
    required this.size,
    required this.enabled,
    required this.title,
    required this.onPick,
  });

  static const _glyphs = {
    DashSize.row: (LucideIcons.minus, 'a row'),
    DashSize.small: (LucideIcons.square, 'a 1 by 1 tile'),
    DashSize.wide: (LucideIcons.rectangleHorizontal, 'a 2 by 1 tile'),
    DashSize.large: (LucideIcons.chartColumn, 'a 2 by 2 week chart'),
  };

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Opacity(
      opacity: enabled ? 1 : .4,
      child: Container(
        padding: const EdgeInsets.all(S.half),
        decoration: BoxDecoration(
          color: p.ink.withValues(alpha: .06),
          borderRadius: R.rLg,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final MapEntry(key: z, value: (icon, words)) in _glyphs.entries)
            Pressable(
              onTap: enabled ? () => onPick(z) : null,
              semanticLabel: z == size
                  ? '$title shown as $words'
                  : 'Show $title as $words',
              child: Container(
                width: S.x6 + S.x1,
                height: S.x8,
                alignment: Alignment.center,
                decoration: z == size
                    ? BoxDecoration(color: p.card, borderRadius: R.rMd)
                    : null,
                child: Icon(icon, size: I.sm, color: z == size ? p.ink : p.ink3),
              ),
            ),
        ]),
      ),
    );
  }
}
