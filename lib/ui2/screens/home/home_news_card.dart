// A "new in Locus" card under the dials, copied from the reference's "One Rep
// Max is now available" card: a peach-to-purple rim, a title, a line, a purple
// link with its arrow, and a picture on the right. A tap on the link opens the
// feature; the cross puts the card away for good.

import 'package:flutter/material.dart';

import '../../../state/prefs.dart';
import '../../ui2.dart';
import '../your_patterns.dart' show YourPatternsScreen;
import 'card_pictures.dart' show cardArtImage;

const kPatternsNewsPref = 'home.news.patterns_dismissed';

class PatternsNewsCard extends StatefulWidget {
  const PatternsNewsCard({super.key});

  @override
  State<PatternsNewsCard> createState() => _PatternsNewsCardState();
}

class _PatternsNewsCardState extends State<PatternsNewsCard> {
  late bool _gone = Prefs.getBool(kPatternsNewsPref, false);

  void _dismiss() {
    Prefs.setBool(kPatternsNewsPref, true);
    setState(() => _gone = true);
  }

  @override
  Widget build(BuildContext c) {
    if (_gone) return const SizedBox.shrink();
    final p = P.of(c);
    void open() => Navigator.of(c).push(MaterialPageRoute<void>(
        builder: (_) => const YourPatternsScreen()));
    return Padding(
      padding: const EdgeInsets.only(top: S.x4),
      child: Container(
        padding: const EdgeInsets.all(S.hair * 1.5),
        decoration: BoxDecoration(
          borderRadius: R.rCard,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [C.newsRimFrom, C.newsRimTo],
          ),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(S.x5, S.x5, S.x3, S.x5),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rCard),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your Patterns is now in Locus',
                        style: F.head.copyWith(color: p.ink, height: 1.35)),
                    const SizedBox(height: S.x1),
                    Text(
                        'Tomorrow\'s recovery, what moves your HRV and '
                        'resting heart rate, and your weekly training hours.',
                        style: F.body.copyWith(color: p.ink2, height: 1.45)),
                    const SizedBox(height: S.x3),
                    Pressable(
                      onTap: open,
                      semanticLabel: 'View Your Patterns',
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: S.tap),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(
                            child: Text('VIEW YOUR PATTERNS',
                                style: F.caps.copyWith(
                                    color: C.newsLink, letterSpacing: 1.4)),
                          ),
                          const SizedBox(width: S.x2),
                          const Icon(LucideIcons.arrowRight,
                              size: I.md, color: C.newsLink),
                        ]),
                      ),
                    ),
                  ]),
            ),
            Column(children: [
              Pressable(
                onTap: _dismiss,
                semanticLabel: 'Hide this card',
                child: Container(
                  width: S.x10,
                  height: S.x10,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: p.ink.withValues(alpha: .08),
                      borderRadius: R.rMd),
                  child: Icon(LucideIcons.x, size: I.sm, color: p.ink3),
                ),
              ),
              const SizedBox(height: S.x2),
              cardArtImage('metronome', width: 88, height: 88),
            ]),
          ]),
        ),
      ),
    );
  }
}
