// ACHIEVEMENTS — every badge by category on one page (the header's totals,
// a row of category chips, then a three-across grid per category), one
// badge's own page (the badge large, what earns it, how rare the rule is,
// the way to its next milestone and every milestone reached), and the row of
// earned badges on the profile.
//
// The layout follows the reference screens in Whoop/refs/achievements; the
// names, words and pictures are Locus's own.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../compute/profile.dart' show birthDateOf;
import '../../data/day_label.dart';
import '../../state/app_state.dart';
import '../activity/catalogue.dart' show activityByName;
import '../activity/share.dart' show shareOrigin;
import '../screens/dial_parts.dart';
import '../screens/home_screen.dart' show repoOf;
import '../screens/trend_view.dart' show TrendLoader;
import '../ui2.dart';
import 'achievement_badge.dart';
import 'achievement_rules.dart';
import 'profile.dart' show goto;

// ── reading ─────────────────────────────────────────────────────────────────

/// Reads what the achievements are counted from and counts them. Empty when
/// there is no repository (the renders) or nothing could be read.
Future<List<Achievement>> loadAchievements(BuildContext c) async {
  final repo = repoOf(c);
  if (repo == null) return const [];
  final series = <String, Map<String, double>>{};
  var sessions = const <Map<String, dynamic>>[];
  DateTime? birthday;
  try {
    birthday = birthDateOf(c.read<AppState>().user ?? const {});
  } catch (_) {}
  for (final k in kAchievementSeries) {
    try {
      series[k] = await dialSeries(repo, k);
    } catch (_) {}
  }
  try {
    sessions = await repo.getSessions(
      from: 0,
      to: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
  } catch (_) {}
  final age = await (() async {
    try {
      return await TrendLoader(repo).whoopAge(asOf: todayLabel());
    } catch (_) {
      return null;
    }
  })();
  if (!c.mounted) return const [];
  final names = <String, String>{};
  return achievementsOf(
    AchievementInputs(
      series: series,
      sessions: sessions,
      age: age,
      birthday: birthday,
    ),
    activityName: (k) =>
        names[k] ??= activityByName(k)?.displayName(c) ?? k,
  );
}

// ── shared pieces ───────────────────────────────────────────────────────────

/// The badge's colours as it stands: dark while locked, red for one you
/// would rather not earn, the category's own until a hundred, then metal.
List<Color> toneOf(AchievementDef d, int count, {bool unlocked = true}) {
  if (!unlocked) return ACH.locked;
  if (d.bad) return ACH.red;
  return switch (d.years ? 0 : starsFor(count)) {
    5 => ACH.prism,
    4 => ACH.gold,
    3 => ACH.silver,
    2 => ACH.bronze,
    _ => switch (d.category) {
      AchCategory.sleep => ACH.sleep,
      AchCategory.recovery => ACH.recovery,
      AchCategory.strain => ACH.strain,
      AchCategory.healthspan => ACH.healthspan,
      AchCategory.other => ACH.other,
      AchCategory.activities => ACH.activity,
    },
  };
}

int _seed(String id) => id.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0xFFFF);

/// The figure under the badge: the count, or years off for Healthspan.
String figureOf(Achievement a) {
  if (a.def.atTarget) {
    return a.unlocked
        ? (a.value != null ? '${a.value!.round()}%' : '✓')
        : '0';
  }
  if (a.def.years) return a.unlocked ? yearsText(a.years!) : '0';
  return a.unlocked ? shortCount(a.count) : '0';
}

/// A badge with its figure set over its foot, the way every list shows it.
class BadgeWithFigure extends StatelessWidget {
  const BadgeWithFigure({
    super.key,
    required this.def,
    required this.figure,
    required this.count,
    this.unlocked = true,
    this.size = ACH.grid,
    this.dim = false,
  });

  final AchievementDef def;
  final String figure;
  final int count;
  final bool unlocked;
  final double size;

  /// The next milestone's mark: the badge in grey, its figure too.
  final bool dim;

  @override
  Widget build(BuildContext c) {
    final fs = size * ACH.numShare;
    final lit = unlocked && !dim;
    return SizedBox(
      width: size,
      height: size * (1 - ACH.numLift) + fs,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          AchievementBadge(
            shape: def.category.shape,
            tone: dim ? ACH.locked : toneOf(def, count, unlocked: unlocked),
            glyph: def.icon,
            locked: !unlocked && !dim,
            stars: lit && !def.years ? starsFor(count) : 0,
            seed: _seed(def.id),
            size: size,
          ),
          Positioned(
            top: size * (1 - ACH.numLift),
            left: -size * .3,
            right: -size * .3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                figure,
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: LV.numeral(fs, color: lit ? DC.pure : ACH.lockedNum).copyWith(
                  shadows: const [Shadow(color: ACH.shadow, blurRadius: S.x3)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The stepped pyramid that marks how rare a rule is, its tip in the rarity's
/// colour (legendary also glows).
class RarityPyramid extends StatelessWidget {
  const RarityPyramid(this.rarity, {super.key, this.size = S.x4});

  final Rarity rarity;
  final double size;

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(size * 1.25, size),
      painter: _PyramidPainter(rarity),
    ),
  );
}

class _PyramidPainter extends CustomPainter {
  const _PyramidPainter(this.rarity);
  final Rarity rarity;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final tip = switch (rarity) {
      Rarity.legendary => ACH.legendary,
      Rarity.epic => ACH.epic,
      _ => ACH.rare,
    };
    if (rarity == Rarity.legendary) {
      canvas.drawCircle(
        Offset(w / 2, h * .28),
        h * .42,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(w / 2, h * .28),
            h * .42,
            [ACH.legendaryGlow, ACH.legendaryGlow.withValues(alpha: 0)],
          ),
      );
    }
    // The steps, widest at the foot.
    const steps = 3;
    final top = h * .46, stepH = (h - top) / steps;
    for (var i = 0; i < steps; i++) {
      final y0 = top + i * stepH, y1 = y0 + stepH * .78;
      final half0 = w * (.18 + .1 * i), half1 = w * (.23 + .1 * i);
      canvas.drawPath(
        Path()
          ..moveTo(w / 2 - half0, y0)
          ..lineTo(w / 2 + half0, y0)
          ..lineTo(w / 2 + half1, y1)
          ..lineTo(w / 2 - half1, y1)
          ..close(),
        Paint()
          ..color = Color.lerp(ACH.pyramidStep, ACH.pyramidStepLow, i / steps)!,
      );
    }
    // The tip: two faces, the left one lit.
    final apex = Offset(w / 2, h * .04), foot = top - stepH * .12;
    final l = Offset(w / 2 - w * .17, foot), r = Offset(w / 2 + w * .17, foot);
    final m = Offset(w / 2 + w * .02, foot);
    canvas.drawPath(
      Path()
        ..moveTo(apex.dx, apex.dy)
        ..lineTo(l.dx, l.dy)
        ..lineTo(m.dx, m.dy)
        ..close(),
      Paint()..color = Color.lerp(tip, ACH.chipOn, .35)!,
    );
    canvas.drawPath(
      Path()
        ..moveTo(apex.dx, apex.dy)
        ..lineTo(m.dx, m.dy)
        ..lineTo(r.dx, r.dy)
        ..close(),
      Paint()..color = tip,
    );
  }

  @override
  bool shouldRepaint(_PyramidPainter o) => o.rarity != rarity;
}

/// The line under a badge in a list: "2 of 5" on the way to unlocking, the
/// rarity once earned, nothing for an everyday one.
class _Under extends StatelessWidget {
  const _Under(this.a);
  final Achievement a;

  @override
  Widget build(BuildContext c) {
    final d = a.def;
    if (!d.years && !a.unlocked && a.count > 0) {
      return Text.rich(
        TextSpan(children: [
          TextSpan(text: '${a.count}', style: ACH.toNextBold.copyWith(color: DC.pure)),
          TextSpan(text: ' of ${d.unlockAt}'),
        ]),
        textAlign: TextAlign.center,
        style: ACH.under.copyWith(color: ACH.sub),
      );
    }
    if (a.unlocked && d.rarity != Rarity.common) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RarityPyramid(d.rarity, size: S.x3 + S.half),
          const SizedBox(width: S.x1),
          Flexible(
            child: Text(
              d.rarity.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ACH.under.copyWith(color: ACH.sub),
            ),
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }
}

/// One badge in a list: the badge, its figure, its name and the line under.
class AchievementTile extends StatelessWidget {
  const AchievementTile(this.a, {super.key, this.size = ACH.grid, this.onTap});

  final Achievement a;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap ?? () => goto(c, AchievementScreen(a)),
    semanticLabel: '${a.def.name}, '
        '${a.unlocked ? (a.def.atTarget ? figureOf(a) : a.def.years ? '${figureOf(a)} years' : '${a.count} times') : 'locked'}',
    child: ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BadgeWithFigure(
            def: a.def,
            figure: figureOf(a),
            count: a.count,
            unlocked: a.unlocked,
            size: size,
          ),
          const SizedBox(height: S.x1),
          Text(
            a.def.name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: ACH.name.copyWith(color: DC.pure),
          ),
          const SizedBox(height: S.half),
          _Under(a),
        ],
      ),
    ),
  );
}

// ── the page of every badge ────────────────────────────────────────────────

class AchievementsScreen extends StatefulWidget {
  /// The achievements to show, for tests and pictures; read when null.
  final List<Achievement>? achievements;
  const AchievementsScreen({super.key, this.achievements});

  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  late List<Achievement> _all = widget.achievements ?? const [];
  AchCategory? _only;

  @override
  void initState() {
    super.initState();
    if (widget.achievements == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final a = await loadAchievements(context);
        if (mounted) setState(() => _all = a);
      });
    }
  }

  @override
  Widget build(BuildContext c) {
    final t = achievementTotals(_all);
    final cats = [
      for (final k in AchCategory.values)
        if (_all.any((a) => a.def.category == k)) k,
    ];
    return DialScaffold(
      title: 'Achievements',
      children: [
        const SizedBox(height: S.x2),
        _Totals(t),
        const SizedBox(height: S.x6),
        _Chips(
          cats: cats,
          only: _only,
          onPick: (k) => setState(() => _only = k),
        ),
        for (final k in cats)
          if (_only == null || _only == k) ...[
            const SizedBox(height: S.x8),
            _SectionRule(k.label.toUpperCase()),
            const SizedBox(height: S.x6),
            _Grid([for (final a in _all) if (a.def.category == k) a]),
          ],
      ],
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals(this.t);
  final ({int total, int unique, int rare}) t;

  @override
  Widget build(BuildContext c) {
    Widget cell(String v, String label, {Widget? mark}) => Expanded(
      child: Column(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(v, textScaler: TextScaler.noScaling, style: ACH.stat),
              if (mark != null) ...[const SizedBox(width: S.x2), mark],
            ],
          ),
          const SizedBox(height: S.x1),
          Text(label, style: ACH.statLabel.copyWith(color: ACH.sub)),
        ],
      ),
    );
    Widget rule() => Container(width: S.hair, height: ACH.statH, color: ACH.statRule);
    return Semantics(
      label: '${t.total} total, ${t.unique} unique, ${t.rare} rare',
      child: ExcludeSemantics(
        child: Row(
          children: [
            cell('${t.total}', 'Total'),
            rule(),
            cell('${t.unique}', 'Unique'),
            rule(),
            cell('${t.rare}', 'Rare',
                mark: const RarityPyramid(Rarity.legendary, size: S.x6)),
          ],
        ),
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({required this.cats, required this.only, required this.onPick});
  final List<AchCategory> cats;
  final AchCategory? only;
  final ValueChanged<AchCategory?> onPick;

  @override
  Widget build(BuildContext c) {
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsets.only(right: S.x2),
      child: Pressable(
        onTap: tap,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: Motion.fast,
          height: ACH.chipH,
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? ACH.chipOn : ACH.chip,
            borderRadius: const BorderRadius.all(Radius.circular(ACH.chipH / 3)),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: ACH.chipText.copyWith(color: on ? ACH.chipOnInk : ACH.chipInk),
          ),
        ),
      ),
    );
    return SizedBox(
      height: ACH.chipH,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          chip('All', only == null, () => onPick(null)),
          for (final k in cats) chip(k.label, only == k, () => onPick(k)),
        ],
      ),
    );
  }
}

class _SectionRule extends StatelessWidget {
  const _SectionRule(this.text);
  final String text;

  @override
  Widget build(BuildContext c) => Row(
    children: [
      Text(text, style: ACH.section.copyWith(color: ACH.sub)),
      const SizedBox(width: S.x4),
      const Expanded(child: Divider(height: S.hair, thickness: S.hair, color: ACH.rule)),
    ],
  );
}

class _Grid extends StatelessWidget {
  const _Grid(this.items);
  final List<Achievement> items;

  @override
  Widget build(BuildContext c) => Column(
    children: [
      for (var i = 0; i < items.length; i += 3) ...[
        if (i > 0) const SizedBox(height: S.x8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var j = i; j < i + 3; j++)
              Expanded(
                child: j < items.length
                    ? AchievementTile(items[j])
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ],
    ],
  );
}

// ── one badge's page ────────────────────────────────────────────────────────

/// "Apr 21, 2025".
String achievementDate(String day) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep',
      'Oct', 'Nov', 'Dec'];
  final d = DateTime.parse(day);
  return '${m[d.month - 1]} ${d.day}, ${d.year}';
}

class AchievementScreen extends StatefulWidget {
  const AchievementScreen(this.a, {super.key});
  final Achievement a;

  @override
  State<AchievementScreen> createState() => _AchievementScreenState();
}

class _AchievementScreenState extends State<AchievementScreen> {
  final _card = GlobalKey();

  Future<Uint8List?> _png() async {
    final box = _card.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return null;
    final image = await box.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  Future<void> _share() async {
    final origin = shareOrigin(context);
    final bytes = await _png();
    final a = widget.a;
    final text = a.def.years
        ? 'I earned ${a.def.name} on Locus.'
        : 'I earned ${a.def.name} ${a.count} '
              '${a.count == 1 ? 'time' : 'times'} on Locus.';
    try {
      await Share.shareXFiles(
        [
          if (bytes != null)
            XFile.fromData(bytes, mimeType: 'image/png', name: 'achievement.png'),
        ],
        text: text,
        sharePositionOrigin: origin,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext c) {
    final a = widget.a;
    final d = a.def;
    final tone = toneOf(d, a.count, unlocked: a.unlocked);
    return DialScaffold(
      title: 'Achievement',
      backdrop: Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: ACH.hero * 2.6,
        child: PageGround(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                tone[1].withValues(alpha: a.unlocked ? .85 : .5),
                tone[1].withValues(alpha: a.unlocked ? .25 : .12),
                tone[1].withValues(alpha: 0),
              ],
              stops: const [0, .45, 1],
            ),
          ),
        ),
      ),
      trailing: a.unlocked
          ? Pressable(
              onTap: _share,
              semanticLabel: 'Share achievement',
              child: const SizedBox(
                width: S.x10,
                height: S.x10,
                child: Center(
                  child: Icon(LucideIcons.share, size: I.lg, color: DC.pure),
                ),
              ),
            )
          : null,
      children: [
        RepaintBoundary(
          key: _card,
          child: Column(
            children: [
              const SizedBox(height: S.x6),
              Center(
                child: BadgeWithFigure(
                  def: d,
                  figure: figureOf(a),
                  count: a.count,
                  unlocked: a.unlocked,
                  size: ACH.hero,
                ),
              ),
              const SizedBox(height: S.x4),
              Text(d.name,
                  textAlign: TextAlign.center,
                  style: ACH.heroName.copyWith(color: DC.pure)),
              const SizedBox(height: S.x2),
              Text(d.line,
                  textAlign: TextAlign.center,
                  style: ACH.heroLine.copyWith(color: ACH.sub)),
              if (d.rarity != Rarity.common) ...[
                const SizedBox(height: S.x6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    RarityPyramid(d.rarity, size: S.x10),
                    const SizedBox(width: S.x3),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.rarity.label,
                            style: ACH.rarity.copyWith(color: DC.pure)),
                        const SizedBox(height: S.half),
                        Text('RARITY',
                            style: ACH.rarityCaps.copyWith(color: ACH.sub)),
                      ],
                    ),
                  ],
                ),
              ],
              const SizedBox(height: S.x6),
            ],
          ),
        ),
        if (!d.years) ...[
          _ToNext(a),
          const SizedBox(height: S.x4),
        ] else if (a.years != null) ...[
          _YearsNote(a),
          const SizedBox(height: S.x4),
        ],
        if (a.unlocked) _ShareButton(onTap: _share),
        if (a.reached.isNotEmpty) ...[
          const SizedBox(height: S.x8),
          Padding(
            padding: const EdgeInsets.only(left: S.x1),
            child: Text('Milestones', style: ACH.heading.copyWith(color: DC.pure)),
          ),
          const SizedBox(height: S.x5),
          _Milestones(a),
        ],
      ],
    );
  }
}

/// The way to the next milestone: the last one reached, a bar, the next one.
class _ToNext extends StatelessWidget {
  const _ToNext(this.a);
  final Achievement a;

  @override
  Widget build(BuildContext c) {
    final d = a.def;
    final from = a.last, to = a.next;
    final left = to - a.count;
    Widget mark(int n, {bool dim = false}) => BadgeWithFigure(
      def: d,
      figure: shortCount(n),
      count: n,
      unlocked: n > 0,
      dim: dim,
      size: ACH.mile,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x3),
      decoration: const BoxDecoration(
        color: ACH.card,
        borderRadius: BorderRadius.all(Radius.circular(S.x4)),
      ),
      child: Row(
        children: [
          mark(a.unlocked ? a.count : 0),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
              children: [
                Text(
                  '$left more',
                  style: ACH.toNextBold.copyWith(color: DC.pure),
                ),
                const SizedBox(height: S.x2),
                ClipRRect(
                  borderRadius: const BorderRadius.all(Radius.circular(S.half)),
                  child: SizedBox(
                    height: S.x1,
                    child: Stack(
                      children: [
                        const Positioned.fill(child: ColoredBox(color: ACH.track)),
                        FractionallySizedBox(
                          widthFactor: share(a.count - from, to - from),
                          heightFactor: 1,
                          alignment: Alignment.centerLeft,
                          child: ColoredBox(
                            color: toneOf(d, a.count)[a.unlocked ? 1 : 0],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: S.x2),
                Text(
                  a.unlocked
                      ? 'until your next milestone.'
                      : 'until you unlock it.',
                  textAlign: TextAlign.center,
                  style: ACH.toNext.copyWith(color: ACH.sub),
                ),
              ],
            ),
          ),
          const SizedBox(width: S.x3),
          mark(to, dim: true),
        ],
      ),
    );
  }
}

/// A Healthspan badge's page: what its part of the Locus Age is worth now.
class _YearsNote extends StatelessWidget {
  const _YearsNote(this.a);
  final Achievement a;

  @override
  Widget build(BuildContext c) {
    final y = a.years!;
    final text = a.def.atTarget
        ? (a.unlocked
            ? 'At or above target — adding no years to your Locus Age right now.'
            : 'Adding ${yearsText(y, signed: false)} years to your Locus Age '
                'right now.')
        : y <= -yearsToUnlock
        ? 'Taking ${yearsText(y.abs(), signed: false)} years off your '
              'Locus Age right now.'
        : y >= yearsToUnlock
        ? 'Adding ${yearsText(y, signed: false)} years to your Locus Age '
              'right now.'
        : 'Not moving your Locus Age either way right now.';
    return Text(text,
        textAlign: TextAlign.center,
        style: ACH.heroLine.copyWith(color: ACH.sub));
  }
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: 'Share achievement',
    child: Container(
      constraints: const BoxConstraints(minHeight: SK.buttonH),
      padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
      decoration: const BoxDecoration(color: SK.raised, borderRadius: R.rXl),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(LucideIcons.share, size: I.sm, color: SK.ink),
          const SizedBox(width: S.x3),
          Flexible(
            child: Text('SHARE ACHIEVEMENT', style: SK.button.copyWith(color: SK.ink)),
          ),
        ],
      ),
    ),
  );
}

/// Every milestone reached, the latest first, each with its day.
class _Milestones extends StatelessWidget {
  const _Milestones(this.a);
  final Achievement a;

  @override
  Widget build(BuildContext c) {
    final r = a.reached.reversed.toList();
    return Column(
      children: [
        for (var i = 0; i < r.length; i += 3) ...[
          if (i > 0) const SizedBox(height: S.x6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var j = i; j < i + 3; j++)
                Expanded(
                  child: j < r.length
                      ? Column(
                          children: [
                            BadgeWithFigure(
                              def: a.def,
                              figure: shortCount(r[j].at),
                              count: r[j].at,
                              size: ACH.mile + S.x4,
                            ),
                            const SizedBox(height: S.x1),
                            Text(achievementDate(r[j].day),
                                style: ACH.date.copyWith(color: ACH.sub)),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ── the profile's row ──────────────────────────────────────────────────────

/// "Achievements (12)" and the earned badges in a row that scrolls, the most
/// recent first; the heading opens the page of every badge.
class ProfileAchievements extends StatefulWidget {
  /// For tests and pictures; read when null.
  final List<Achievement>? achievements;
  const ProfileAchievements({super.key, this.achievements});

  @override
  State<ProfileAchievements> createState() => _ProfileAchievementsState();
}

class _ProfileAchievementsState extends State<ProfileAchievements> {
  late List<Achievement>? _all = widget.achievements;

  @override
  void initState() {
    super.initState();
    if (_all == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final a = await loadAchievements(context);
        if (mounted) setState(() => _all = a);
      });
    }
  }

  @override
  Widget build(BuildContext c) {
    final all = _all;
    if (all == null || all.isEmpty) return const SizedBox.shrink();
    final earned = [for (final a in all) if (a.unlocked) a]
      ..sort((x, y) => (y.lastDay ?? '').compareTo(x.lastDay ?? ''));
    final shown = earned.isNotEmpty
        ? earned
        : [for (final a in all) if (!a.def.years) a].take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pressable(
          onTap: () => goto(c, AchievementsScreen(achievements: all)),
          semanticLabel: 'Achievements, ${earned.length} earned',
          child: Row(
            children: [
              Expanded(
                child: dialHeading(earned.isEmpty
                    ? 'Achievements'
                    : 'Achievements (${earned.length})'),
              ),
              const Icon(LucideIcons.chevronRight, size: I.lg, color: DC.ink2),
            ],
          ),
        ),
        const SizedBox(height: S.x4),
        // A plain scrolling row, not a fixed-height list: it grows with
        // the names at a large text size.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) const SizedBox(width: S.x2),
                SizedBox(
                  width: ACH.row + S.x6,
                  child: AchievementTile(shown[i], size: ACH.row),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
