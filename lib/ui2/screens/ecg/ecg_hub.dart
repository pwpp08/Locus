// The Heart Screener hub: take a new reading, the last report with a preview
// of its trace and four result lines, the one before it, and all reports.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../ecg/ecg_controller.dart';
import '../../../ecg/ecg_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/app_state.dart';
import '../../ui2.dart';
import 'ecg_capture.dart';
import 'ecg_details.dart';
import 'ecg_kit.dart';
import 'ecg_reports.dart';

class HeartScreenerScreen extends StatefulWidget {
  final EcgSource source;

  /// Null reads it from the app when a reading starts.
  final EcgController? controller;

  /// Fixed for a render.
  final DateTime? now;
  const HeartScreenerScreen({
    super.key,
    this.source = const LocalDbEcgSource(),
    this.controller,
    this.now,
  });

  @override
  State<HeartScreenerScreen> createState() => _HeartScreenerScreenState();
}

class _HeartScreenerScreenState extends State<HeartScreenerScreen> {
  List<EcgReading>? _readings;
  Int16List? _wave;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<EcgReading> rs;
    Int16List? wave;
    try {
      rs = await widget.source.readings(limit: 20);
      if (rs.isNotEmpty) wave = await widget.source.waveform(rs.first.id);
    } catch (_) {
      rs = const [];
    }
    if (mounted) {
      setState(() {
        _readings = rs;
        _wave = wave;
      });
    }
  }

  EcgController _controller(BuildContext c) =>
      widget.controller ?? c.read<AppState>().ecg;

  Future<void> _take(BuildContext c) async {
    final ctl = _controller(c);
    await ecgPush(c, EcgCaptureScreen(controller: ctl, source: widget.source));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c)!;
    final now = widget.now ?? DateTime.now();
    final rs = _readings;
    final last = rs == null || rs.isEmpty ? null : rs.first;
    final older = rs != null && rs.length > 1 ? rs[1] : null;
    return EcgPage(
      child: Column(
        children: [
          EcgHeader(l.ecgHeartScreener),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                S.x4,
                S.x2,
                S.x4,
                S.x10 + MediaQuery.viewPaddingOf(c).bottom,
              ),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: S.x1),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Text(
                            l.ecgHubHeading,
                            style: EG.heading.copyWith(color: EG.ink),
                          ),
                        ),
                      ),
                    ),
                    EcgInfoButton(
                      () => showInfoSheet(
                        c,
                        l.ecgHubHeading,
                        l.ecgHubInfoBody,
                        accent: (color: EG.purple, icon: LucideIcons.heartPulse),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: S.x4),
                _TakeRow(label: l.ecgTakeNewReading, onTap: () => _take(c)),
                const SizedBox(height: S.x4),
                if (rs == null)
                  const SizedBox(height: S.x16)
                else if (last == null)
                  _Empty(l)
                else ...[
                  _LastReport(
                    reading: last,
                    wave: _wave,
                    now: now,
                    onTap: () => ecgPush(
                      c,
                      EcgDetailsScreen(reading: last, source: widget.source),
                    ).then((_) => _load()),
                  ),
                  if (older != null) ...[
                    const SizedBox(height: S.x4),
                    EcgRowCard(
                      lead: EcgTile(ecgToneOf(older.category)),
                      title: ecgTitleOf(l, older.category),
                      sub: ecgAgo(l, ecgWhen(older), now),
                      fill: EG.card,
                      onTap: () => ecgPush(
                        c,
                        EcgDetailsScreen(reading: older, source: widget.source),
                      ).then((_) => _load()),
                    ),
                  ],
                  const SizedBox(height: S.x4),
                  EcgRowCard(
                    minHeight: 54,
                    lead: const Icon(
                      LucideIcons.list,
                      size: I.lg,
                      color: EG.ink,
                    ),
                    title: l.ecgAllReports,
                    caps: true,
                    fill: EG.card,
                    onTap: () => ecgPush(
                      c,
                      EcgReportsScreen(source: widget.source, now: widget.now),
                    ).then((_) => _load()),
                  ),
                ],
                // The reference's second section, under a rule. This band
                // has no background check, so it says so instead of a switch.
                const SizedBox(height: S.x6),
                const Divider(height: 1, color: EG.divider),
                const SizedBox(height: S.x6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: S.x1),
                        child: Text(
                          l.ecgIhrnTitle,
                          style: EG.heading.copyWith(color: EG.ink),
                        ),
                      ),
                    ),
                    EcgInfoButton(
                      () => showInfoSheet(
                        c,
                        l.ecgIhrnTitle,
                        l.ecgBackgroundNote,
                        accent: (color: EG.purple, icon: LucideIcons.heartPulse),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: S.x3),
                Text(
                  l.ecgIhrnBody,
                  style: EG.bodyText.copyWith(color: EG.body),
                ),
                const SizedBox(height: S.x8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "+ TAKE A NEW ECG READING": a purple wash over the page.
class _TakeRow extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _TakeRow({required this.label, required this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
    semanticLabel: label,
    onTap: onTap,
    child: Container(
      height: S.x8 + S.x6,
      padding: const EdgeInsets.symmetric(horizontal: S.x5),
      decoration: const BoxDecoration(color: EG.action, borderRadius: R.rButton),
      child: Row(
        children: [
          const Icon(LucideIcons.plus, size: I.lg, color: EG.purple),
          const SizedBox(width: S.x4),
          Expanded(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: EG.actionCaps.copyWith(color: EG.ink),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  final AppLocalizations l;
  const _Empty(this.l);

  @override
  Widget build(BuildContext c) => Container(
    padding: const EdgeInsets.all(S.x5),
    decoration: const BoxDecoration(color: EG.card, borderRadius: R.rXl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.ecgNoReportsTitle, style: EG.cardTitle.copyWith(color: EG.ink)),
        const SizedBox(height: S.x2),
        Text(l.ecgNoReportsBody, style: EG.cardSub.copyWith(color: EG.sub)),
      ],
    ),
  );
}

class _LastReport extends StatelessWidget {
  final EcgReading reading;
  final Int16List? wave;
  final DateTime now;
  final VoidCallback onTap;
  const _LastReport({
    required this.reading,
    required this.wave,
    required this.now,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c)!;
    final w = wave;
    return Pressable(
      semanticLabel: l.ecgLastReport,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(S.x4),
        decoration: const BoxDecoration(color: EG.card, borderRadius: R.rXl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                EcgTile(ecgToneOf(reading.category)),
                const SizedBox(width: S.x4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.ecgLastReport,
                        style: EG.cardTitle.copyWith(color: EG.ink),
                      ),
                      Text(
                        ecgAgo(l, ecgWhen(reading), now),
                        style: EG.cardSub.copyWith(color: EG.sub),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  LucideIcons.chevronRight,
                  size: I.lg,
                  color: EG.chevron,
                ),
              ],
            ),
            if (w != null && w.isNotEmpty) ...[
              const SizedBox(height: S.x3),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x2),
                child: EcgPreview(w),
              ),
            ],
            const SizedBox(height: S.x4),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: S.x4,
                vertical: S.x4,
              ),
              decoration: const BoxDecoration(
                color: EG.panel,
                borderRadius: R.rXl,
              ),
              child: EcgResultRows(
                ecgRows(l, reading.category),
                style: EG.rowText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
