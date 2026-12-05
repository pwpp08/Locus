// AI settings → Memory → What leaves the phone: which provider the AI talks
// to, which kinds of data it may read, and what the last request actually
// contained (a summary and a short preview of the instructions and of the
// last thing said). Nothing here is stored; it is read from the last request
// this run made.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../coach/coach_config.dart';
import '../../coach/coach_memory.dart';
import '../../coach/coach_sent.dart';
import '../ui2.dart';
import 'home_screen.dart' show go;

/// Opens the page.
void openAiSent(BuildContext c) => go(c, const _AiSentScreen());

const _categories = <(IconData, String, String)>[
  (LucideIcons.moon, 'Sleep', 'Nights, stages, naps, sleep need and debt'),
  (LucideIcons.heartPulse, 'Recovery and heart',
      'Resting heart rate, HRV, readiness, heart-rate curves'),
  (LucideIcons.flame, 'Strain and workouts',
      'Day strain, logged and detected activities, strength sets'),
  (LucideIcons.activity, 'Stress and breathing', 'Stress levels, breathing sessions'),
  (LucideIcons.footprints, 'Steps and activity', 'Daily steps and active energy'),
  (LucideIcons.bookOpen, 'Journal', 'Tags, numbers and notes you logged'),
  (LucideIcons.utensils, 'Food and medications', 'Meals, supplements, doses'),
  (LucideIcons.calendar, 'Cycle and labs', 'Only if you track them'),
];

class _AiSentScreen extends StatelessWidget {
  const _AiSentScreen();

  static String _when(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  static String _size(int b) =>
      b < 1024 ? '$b bytes' : '${(b / 1024).toStringAsFixed(1)} KB';

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final cfg = c.watch<CoachConfig>();
    final host = Uri.tryParse(cfg.baseUrl)?.host ?? cfg.baseUrl;
    final sent = CoachSent.last;
    return Scaffold(
      backgroundColor: DS.foot,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: DS.page,
            stops: DS.pageStops,
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(children: [
            SizedBox(
              height: S.x12 + S.x2,
              child: Row(children: [
                const SizedBox(width: S.x2),
                Pressable(
                  semanticLabel: 'Back',
                  onTap: () => Navigator.of(c).maybePop(),
                  child: SizedBox.square(
                    dimension: S.tap + S.x2,
                    child: Icon(LucideIcons.chevronLeft,
                        size: I.xl + S.x2, color: p.ink),
                  ),
                ),
                Expanded(
                  child: Text('WHAT LEAVES THE PHONE',
                      textAlign: TextAlign.center,
                      style: F.cap.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2)),
                ),
                const SizedBox.square(dimension: S.tap + S.x4),
              ]),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(S.x4, S.x4, S.x4,
                    MediaQuery.viewPaddingOf(c).bottom + S.x6),
                children: [
                  Text(
                      'Only when you use the AI, and only what it needs to '
                      'answer. Your data stays on this phone otherwise.',
                      style: MEM.lede.copyWith(color: MEM.sub)),
                  const SizedBox(height: S.x5),
                  _head('PROVIDER'),
                  _Card(children: [
                    _line(p, 'Sent to', host.isEmpty ? 'Not set up' : host),
                    _line(p, 'Model', cfg.model.isEmpty ? '—' : cfg.model),
                    _line(p, 'Your notes',
                        CoachMemory.enabled ? 'Included' : 'Off'),
                  ]),
                  const SizedBox(height: S.x5),
                  _head('LAST REQUEST'),
                  _Card(children: [
                    if (sent == null)
                      Text('Nothing has been sent yet this session.',
                          style: F.body.copyWith(color: MEM.sub))
                    else ...[
                      _line(p, 'When', _when(sent.at)),
                      _line(p, 'To', sent.host),
                      _line(p, 'Size', _size(sent.bytes)),
                      _line(p, 'Messages', '${sent.messages}'),
                      _line(p, 'Tools offered', '${sent.tools}'),
                      if (sent.userPreview.isNotEmpty) ...[
                        const SizedBox(height: S.x3),
                        Text('LAST THING YOU SENT',
                            style: F.over.copyWith(color: MEM.sub)),
                        const SizedBox(height: S.x1),
                        Text(sent.userPreview,
                            style: F.body.copyWith(color: p.ink, height: 1.4)),
                      ],
                      if (sent.systemPreview.isNotEmpty) ...[
                        const SizedBox(height: S.x3),
                        Text('INSTRUCTIONS (START)',
                            style: F.over.copyWith(color: MEM.sub)),
                        const SizedBox(height: S.x1),
                        Text(sent.systemPreview,
                            style: F.cap.copyWith(color: MEM.sub, height: 1.4)),
                      ],
                    ],
                  ]),
                  const SizedBox(height: S.x5),
                  _head('WHAT THE AI CAN READ'),
                  _Card(children: [
                    for (final (icon, name, what) in _categories)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: S.x1),
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(icon, size: I.md, color: MEM.violet),
                              const SizedBox(width: S.x3),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(name,
                                        style: F.body.copyWith(color: p.ink)),
                                    Text(what,
                                        style: F.cap.copyWith(color: MEM.sub)),
                                  ],
                                ),
                              ),
                            ]),
                      ),
                  ]),
                  const SizedBox(height: S.x4),
                  Text(
                      'It asks for these one question at a time, as summaries '
                      'and daily values. Raw band records and heartbeat '
                      'samples are never readable by it. Pictures and files '
                      'go only when you attach them.',
                      textAlign: TextAlign.center,
                      style: F.cap.copyWith(color: MEM.sub, height: 1.5)),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.only(bottom: S.x2, left: S.x1),
        child: Text(t, style: F.over.copyWith(color: MEM.sub)),
      );

  Widget _line(P p, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x1),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: F.body.copyWith(color: MEM.sub)),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(v,
                textAlign: TextAlign.right,
                style: F.body.copyWith(color: p.ink)),
          ),
        ]),
      );
}

class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});

  @override
  Widget build(BuildContext c) => Container(
        padding: const EdgeInsets.all(S.x4),
        decoration: const BoxDecoration(
          borderRadius: R.rXl,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [MEM.rowA, MEM.rowB],
          ),
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}
