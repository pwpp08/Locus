// The cycle overlay on Trends: a thin strip under a daily chart, each day in
// its estimated phase's colour, shown when Hormonal Insights is on in
// menstruating mode with "Show cycle overlay on trends" left on.

import 'package:flutter/material.dart';

import '../../data/hormonal_store.dart';
import '../../hormonal/cycle_model.dart';
import '../ui2.dart';
import 'hi_kit.dart';

/// Whether the overlay should show at all, from the saved settings.
bool cycleOverlayOn() {
  final s = HormonalPrefs.settings;
  return s.on && s.mode == 'menstruating' && s.overlay;
}

/// One segment per day in [days] (yyyy-MM-dd, oldest first), lined up under
/// a chart whose plot starts [gutter] in from the left. Days before the first
/// logged period, or with phases unknown, stay empty.
class CyclePhaseStrip extends StatefulWidget {
  final List<String> days;
  final double gutter;
  const CyclePhaseStrip({super.key, required this.days, this.gutter = S.x10});

  @override
  State<CyclePhaseStrip> createState() => _CyclePhaseStripState();
}

class _CyclePhaseStripState extends State<CyclePhaseStrip> {
  CycleModel? _model;

  @override
  void initState() {
    super.initState();
    _load();
    hormonalRevision.addListener(_load);
  }

  @override
  void dispose() {
    hormonalRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!cycleOverlayOn()) {
      if (mounted && _model != null) setState(() => _model = null);
      return;
    }
    final s = HormonalPrefs.settings;
    final d = await CycleStore.days();
    final m = CycleModel.from(
      period: d.period,
      ovulation: d.ovulation,
      hidden: s.hidden.toSet(),
      settingLength: s.cycleLength,
      phases: !contraceptionHormonal(s.contraception),
    );
    if (mounted) setState(() => _model = m);
  }

  @override
  Widget build(BuildContext c) {
    final m = _model;
    if (m == null || widget.days.isEmpty || !cycleOverlayOn()) {
      return const SizedBox.shrink();
    }
    final phases = [
      for (final d in widget.days)
        DateTime.tryParse(d) == null ? null : m.phaseOn(DateTime.parse(d)),
    ];
    if (phases.every((p) => p == null)) return const SizedBox.shrink();
    return Semantics(
      label: 'Estimated cycle phases',
      child: Padding(
        padding: EdgeInsets.fromLTRB(widget.gutter, S.x2, 0, 0),
        child: SizedBox(
          height: S.x1 + S.half,
          child: Row(
            children: [
              for (final ph in phases)
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: S.hair),
                    decoration: BoxDecoration(
                      color: ph == null ? null : phaseColor(ph),
                      borderRadius: R.rSm,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
