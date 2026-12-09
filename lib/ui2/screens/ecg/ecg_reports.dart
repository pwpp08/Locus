// ALL ECG REPORTS: every saved reading, newest first, in the hub's rows.

import 'package:flutter/material.dart';

import '../../../ecg/ecg_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../ui2.dart';
import 'ecg_details.dart';
import 'ecg_kit.dart';

class EcgReportsScreen extends StatefulWidget {
  final EcgSource source;
  final DateTime? now;
  const EcgReportsScreen({
    super.key,
    this.source = const LocalDbEcgSource(),
    this.now,
  });

  @override
  State<EcgReportsScreen> createState() => _EcgReportsScreenState();
}

class _EcgReportsScreenState extends State<EcgReportsScreen> {
  List<EcgReading>? _readings;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<EcgReading> rs;
    try {
      rs = await widget.source.readings();
    } catch (_) {
      rs = const [];
    }
    if (mounted) setState(() => _readings = rs);
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c)!;
    final now = widget.now ?? DateTime.now();
    final rs = _readings;
    return EcgPage(
      child: Column(
        children: [
          EcgHeader(l.ecgAllReports),
          Expanded(
            child: rs == null
                ? const SizedBox.shrink()
                : rs.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(S.x8),
                        child: Center(
                          child: Text(
                            l.ecgNoReportsBody,
                            textAlign: TextAlign.center,
                            style: EG.cardSub.copyWith(color: EG.sub),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          S.x4,
                          S.x2,
                          S.x4,
                          S.x10 + MediaQuery.viewPaddingOf(c).bottom,
                        ),
                        itemCount: rs.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: S.x3),
                        itemBuilder: (c, i) {
                          final r = rs[i];
                          return EcgRowCard(
                            lead: EcgTile(ecgToneOf(r.category)),
                            title: ecgTitleOf(l, r.category),
                            sub: ecgAgo(l, ecgWhen(r), now),
                            fill: EG.card,
                            onTap: () => ecgPush(
                              c,
                              EcgDetailsScreen(
                                reading: r,
                                source: widget.source,
                              ),
                            ).then((_) => _load()),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
