// ECG DETAILS: the whole recording on paper you scroll through, the band's
// result in four lines and what it means, with the reminder that none of it
// is a diagnosis.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../ecg/ecg_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../ui2.dart';
import 'ecg_kit.dart';

/// 25 mm/s paper: a 0.2 s square is [_cell] dp, so a second is five of them.
const double _cell = 39;
const double _pxPerSecond = _cell * 5;
const double _paperHeight = 232;

class EcgDetailsScreen extends StatefulWidget {
  final EcgReading reading;
  final EcgSource source;

  /// A render hands the samples in; otherwise they are read from [source].
  final Int16List? samples;
  const EcgDetailsScreen({
    super.key,
    required this.reading,
    this.source = const LocalDbEcgSource(),
    this.samples,
  });

  @override
  State<EcgDetailsScreen> createState() => _EcgDetailsScreenState();
}

class _EcgDetailsScreenState extends State<EcgDetailsScreen> {
  Int16List? _wave;

  @override
  void initState() {
    super.initState();
    _wave = widget.samples;
    if (_wave == null) _load();
  }

  Future<void> _load() async {
    Int16List w;
    try {
      w = await widget.source.waveform(widget.reading.id);
    } catch (_) {
      w = Int16List(0);
    }
    if (mounted) setState(() => _wave = w);
  }

  Future<void> _delete(BuildContext c) async {
    final l = AppLocalizations.of(c)!;
    final ok = await showAppDialog<bool>(
      c,
      builder: (d) => AppDialog(
        title: l.ecgDeleteTitle,
        body: l.ecgDeleteBody,
        secondary: l.ecgCancel,
        destructive: l.ecgDeleteVerb,
        onChoice: (x) => Navigator.of(d).pop(x == DialogChoice.destructive),
      ),
    );
    if (ok != true) return;
    await widget.source.delete(widget.reading.id);
    if (c.mounted) Navigator.of(c).pop();
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c)!;
    final r = widget.reading;
    final when = DateFormat.yMMMd().add_jms().format(ecgWhen(r));
    final tone = ecgToneOf(r.category);
    return EcgPage(
      child: Column(
        children: [
          EcgHeader(
            l.ecgDetailsTitle,
            close: true,
            trailing: EcgInfoButton(
              () => showInfoSheet(
                c,
                l.ecgDetailsTitle,
                l.ecgDetailsInfoBody,
                accent: (color: EG.purple, icon: LucideIcons.heartPulse),
              ),
              color: DC.pure,
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(
                bottom: S.x10 + MediaQuery.viewPaddingOf(c).bottom,
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x3),
                  child: Text(when, style: EG.cardSub.copyWith(color: EG.sub)),
                ),
                _Paper(samples: _wave, emptyText: l.ecgWaveformEmpty),
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, 0),
                  child: Text(
                    l.ecgDisclaimer,
                    style: EG.cardSub.copyWith(color: EG.sub, height: 1.3),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, 0),
                  child: Text(
                    ecgTitleOf(l, r.category),
                    style: EG.heading.copyWith(color: EG.ink),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.x4, S.x5, S.x4, 0),
                  child: EcgResultRows(
                    ecgRows(l, r.category),
                    style: EG.rowText,
                    tile: 22,
                    gap: 8.5,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, 0),
                  child: Text(
                    ecgExplainOf(l, r.category),
                    style: EG.bodyText.copyWith(color: EG.body),
                  ),
                ),
                if (tone == EcgTone.warn)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, 0),
                    child: Text(
                      l.ecgNotDiagnosis,
                      style: EG.note.copyWith(color: EG.sub),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: S.x4),
                  child: Center(
                    child: TextAction(l.ecgDelete, () => _delete(c)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The paper, full width, scrolling sideways through the recording with the
/// seconds written under it.
class _Paper extends StatelessWidget {
  final Int16List? samples;
  final String emptyText;
  const _Paper({required this.samples, required this.emptyText});

  @override
  Widget build(BuildContext c) {
    final s = samples;
    final width = MediaQuery.sizeOf(c).width;
    if (s != null && s.isEmpty) {
      return Container(
        height: _paperHeight,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: EG.paper,
          border: Border.symmetric(horizontal: BorderSide(color: EG.paperLine)),
        ),
        child: Text(emptyText, style: EG.cardSub.copyWith(color: EG.sub)),
      );
    }
    final seconds = s == null ? 0 : (s.length / kEcgSampleRateHz).ceil();
    final w = (seconds * _pxPerSecond + S.x4).clamp(width, double.infinity);
    final fit = s == null ? (mid: 0.0, half: 150.0) : ecgFit(s);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: w,
        child: Column(
          children: [
            // The paper melts into the page at its top and foot rather than
            // ending on a hard rule.
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (b) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  DC.pure.withValues(alpha: 0),
                  DC.pure,
                  DC.pure,
                  DC.pure.withValues(alpha: 0),
                ],
                stops: const [0, .2, .8, 1],
              ).createShader(b),
              child: Container(
              height: _paperHeight,
              color: EG.paper,
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: CustomPaint(
                      painter: EcgPaperPainter(cell: _cell, dx: S.x4),
                    ),
                  ),
                  if (s != null)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: EcgTracePainter(
                          samples: s,
                          pxPerSample: _pxPerSecond / kEcgSampleRateHz,
                          mid: fit.mid,
                          half: fit.half,
                          fill: .7,
                          stroke: 1.8,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            ),
            SizedBox(
              height: S.x8,
              child: Stack(
                children: [
                  for (var i = 1; i <= seconds; i++)
                    Positioned(
                      left: i * _pxPerSecond - S.x4,
                      top: S.x2,
                      child: Text(
                        '${i}s',
                        style: EG.axis.copyWith(color: EG.sub),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
