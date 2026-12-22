// LEVELS: the person's level and its badge, how far it is to the next one, and
// all thirty levels in a grid (the ones not yet reached dimmed and locked).
// One recovery is one day that has a recovery score; the "?" says so.

import 'package:flutter/material.dart';

import '../../compute/levels.dart';
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../screens/home/home_data.dart' show pointsOf;
import '../screens/home_screen.dart' show repoOf;
import '../ui2.dart';
import 'level_badge.dart';

/// The person's recoveries: the days that have a recovery score.
Future<int> loadRecoveryCount(LocalRepository repo) async {
  final days = <String>{};
  for (final p in pointsOf(await repo.getChart('recovery'))) {
    if (p.v > 0) {
      days.add(dayLabelOf(DateTime.fromMillisecondsSinceEpoch(p.t * 1000)));
    }
  }
  return days.length;
}

class LevelsScreen extends StatefulWidget {
  const LevelsScreen({super.key, this.recoveries});

  /// The recoveries to show; read from the repository when null.
  final int? recoveries;

  @override
  State<LevelsScreen> createState() => _LevelsScreenState();
}

class _LevelsScreenState extends State<LevelsScreen> {
  int? _loaded;

  @override
  void initState() {
    super.initState();
    if (widget.recoveries == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) return;
    final n = await loadRecoveryCount(repo);
    if (mounted) setState(() => _loaded = n);
  }

  void _help() {
    AppSheet.show<void>(
      context,
      title: 'How levels work',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in const [
            'Every day that has a recovery score counts as one recovery.',
            'Your level goes up as your recoveries add up: level 2 at 4, '
                'level 3 at 7, and on to level 30 at 3000.',
            'The levels are named for ten materials, from carbon to diamond. '
                'From bronze up, each ring carries more stars.',
            'A level stays yours once you reach it.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: S.x3),
              child: Text(line, style: LV.sheetBody.copyWith(color: LV.sheetInk)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final stand = LevelStanding(widget.recoveries ?? _loaded ?? 0);
    return FlatScaffold(
      backgroundColor: LV.grid,
      body: Column(
        children: [
          PageGround(
            decoration: const BoxDecoration(color: LV.hero),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: LV.barH,
                child: Stack(
                  children: [
                    Positioned(
                      left: LV.barLeft - S.x2 - S.x1 + S.half,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Pressable(
                          onTap: () => Navigator.of(c).maybePop(),
                          semanticLabel: 'Back',
                          child: const Icon(
                            LucideIcons.arrowLeft,
                            size: I.lg,
                            color: LV.ink,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: LV.titleLeft,
                      right: S.x16,
                      top: 0,
                      bottom: 0,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Semantics(
                          header: true,
                          child: Text(
                            'LEVELS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: LV.title.copyWith(color: LV.ink),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: LV.helpRight - S.x2,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Pressable(
                          onTap: _help,
                          semanticLabel: 'How levels work',
                          child: Container(
                            width: LV.helpSize,
                            height: LV.helpSize,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: LV.helpInk,
                                width: LV.helpStroke,
                              ),
                            ),
                            child: Text(
                              '?',
                              style: LV.help.copyWith(color: LV.helpInk),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _Hero(stand),
                _Grid(stand),
                SizedBox(height: MediaQuery.paddingOf(c).bottom),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The big badge, its material and level, and the bar to the next level.
class _Hero extends StatelessWidget {
  const _Hero(this.stand);

  final LevelStanding stand;

  @override
  Widget build(BuildContext c) {
    final level = stand.level;
    return ColoredBox(
      color: LV.hero,
      child: Column(
        children: [
          const SizedBox(height: LV.heroTop),
          // the ring is 1.54 strap heights across; the badge's own square is
          // wider (it holds the outer rings of the higher materials)
          SizedBox(
            height: LV.heroBadge * 1.54,
            child: OverflowBox(
              maxHeight: LV.heroBadge * LV.box,
              child: LevelBadge(
                level: level,
                unlocked: true,
                current: true,
                size: LV.heroBadge,
              ),
            ),
          ),
          const SizedBox(height: LV.heroGapTop),
          _Line(stand.material.label.toUpperCase(), LV.heroMatStyle, LV.heroMat),
          const SizedBox(height: LV.heroGapMid),
          _Line('LEVEL $level', LV.heroLevelStyle, LV.ink),
          const SizedBox(height: LV.heroGapBar),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LV.progressInset),
            child: Row(
              children: [
                SizedBox(
                  width: LV.progressEnd,
                  child: Center(
                    child: LevelBadge(
                      level: level,
                      unlocked: true,
                      current: true,
                      size: LV.progressBadge,
                      ring: false,
                    ),
                  ),
                ),
                const SizedBox(width: LV.progressGap),
                Expanded(child: _Track(stand.progress)),
                const SizedBox(width: LV.progressGap),
                SizedBox(
                  width: LV.progressEnd,
                  child: Center(
                    child: stand.isTop
                        ? const SizedBox.shrink()
                        : const LevelBadge.outline(),
                  ),
                ),
              ],
            ),
          ),
          if (!stand.isTop) ...[
            const SizedBox(height: LV.toNextGap),
            _Line('${stand.toNext} more Recoveries to Level ${level + 1}',
                LV.toNext, LV.toNextInk),
          ],
          const SizedBox(height: LV.heroFoot),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text, this.style, this.color);

  final String text;
  final TextStyle style;
  final Color color;

  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: S.gutter),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, maxLines: 1, style: style.copyWith(color: color)),
    ),
  );
}

/// The bar: a track with a white fill inset in it.
class _Track extends StatelessWidget {
  const _Track(this.progress);

  final double progress;

  @override
  Widget build(BuildContext c) => Semantics(
    label: 'Progress to the next level',
    value: '${(progress * 100).round()}%',
    child: Container(
      height: LV.trackH,
      decoration: const BoxDecoration(color: LV.track, borderRadius: R.rPill),
      padding: const EdgeInsets.symmetric(horizontal: LV.fillInset),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: progress,
        child: Container(
          height: LV.fillH,
          decoration: const BoxDecoration(color: LV.fill, borderRadius: R.rPill),
        ),
      ),
    ),
  );
}

/// All thirty levels, three to a row.
class _Grid extends StatelessWidget {
  const _Grid(this.stand);

  final LevelStanding stand;

  @override
  Widget build(BuildContext c) {
    return ColoredBox(
      color: LV.grid,
      child: Padding(
        padding: const EdgeInsets.only(top: LV.gridTop, bottom: LV.gridFoot),
        child: Column(
          children: [
            for (var r = 0; r < kMaxLevel ~/ 3; r++) ...[
              if (r > 0) const SizedBox(height: LV.gridRow),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var k = 0; k < 3; k++)
                    Expanded(child: _Cell(r * 3 + k + 1, stand)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.level, this.stand);

  final int level;
  final LevelStanding stand;

  @override
  Widget build(BuildContext c) {
    final unlocked = stand.recoveries >= thresholdOf(level);
    final dim = unlocked ? null : LV.lockedInk;
    final side = LV.gridBadge * LV.box;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x1),
      child: Column(
        children: [
          SizedBox(
            height: side,
            child: Center(
              child: LevelBadge(
                level: level,
                unlocked: unlocked,
                current: level == stand.level,
              ),
            ),
          ),
          const SizedBox(height: LV.gridGap),
          _Line2(materialOf(level).label.toUpperCase(), LV.cellMat,
              dim ?? LV.matInk),
          const SizedBox(height: LV.cellGapA),
          _Line2('LEVEL $level', LV.cellLevel, dim ?? LV.ink),
          const SizedBox(height: LV.cellGapB),
          _Line2(level == 1 ? 'First day' : '${thresholdOf(level)} Recoveries',
              LV.cellRec, dim ?? LV.recInk),
        ],
      ),
    );
  }
}

class _Line2 extends StatelessWidget {
  const _Line2(this.text, this.style, this.color);

  final String text;
  final TextStyle style;
  final Color color;

  @override
  Widget build(BuildContext c) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, style: style.copyWith(color: color)),
  );
}
