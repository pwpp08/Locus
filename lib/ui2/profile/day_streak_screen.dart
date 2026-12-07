// The day streak page: a big flame with the count, the week, the next
// milestone, a line about where the streak stands, and a way to share it. The
// explainer behind LEARN MORE lives here too (DayStreakHowScreen).
//
// The card is dragged by one rule: the streak is the number of days in a row
// the band was worn enough for the day to be scored (compute/day_streak.dart).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/day_streak.dart';
import '../ui2.dart';
import '../screens/home_screen.dart' show repoOf;
import 'day_streak_share.dart';
import 'streak_flame.dart';

export 'streak_flame.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// "Jul 22, 2026".
String streakDateLabel(DateTime d) =>
    '${_months[d.month - 1]} ${d.day}, ${d.year}';

/// The day streak page. [streak] null reads it from the repository.
class DayStreakScreen extends StatefulWidget {
  const DayStreakScreen({super.key, this.streak});

  final DayStreak? streak;

  @override
  State<DayStreakScreen> createState() => _DayStreakScreenState();
}

class _DayStreakScreenState extends State<DayStreakScreen> {
  DayStreak? _streak;

  @override
  void initState() {
    super.initState();
    _streak = widget.streak;
    if (_streak == null) _load();
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) {
      if (mounted) setState(() => _streak = dayStreakFrom(const {}, DateTime.now()));
      return;
    }
    final s = await loadDayStreak(repo);
    if (mounted) setState(() => _streak = s);
  }

  @override
  Widget build(BuildContext c) {
    final s = _streak ?? dayStreakFrom(const {}, DateTime.now());
    final top = MediaQuery.paddingOf(c).top;
    final bottom = MediaQuery.paddingOf(c).bottom;
    final tier = FlameTier.of(s.current);
    final msg = streakMessageOf(s.stage);
    return Scaffold(
      backgroundColor: SK.ground,
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.fromLTRB(
              S.x4,
              top + SK.barH,
              S.x4,
              bottom + S.x8,
            ),
            children: [
              _Hero(streak: s, tier: tier),
              const SizedBox(height: SK.afterStats),
              _WeekCard(week: s.week, tier: tier),
              const SizedBox(height: SK.gap),
              _MilestoneCard(streak: s, tier: tier),
              const SizedBox(height: SK.gap),
              _TextCard(title: msg.title, body: msg.body),
              const SizedBox(height: SK.gap),
              _ShareButton(onTap: () => showDayStreakShare(c, s)),
              const SizedBox(height: SK.gap),
              _LearnCard(
                onTap: () => Navigator.of(c).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DayStreakHowScreen(),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: _Bar(
              top: top,
              onShare: () => showDayStreakShare(c, s),
            ),
          ),
        ],
      ),
    );
  }
}

/// Back, DAY STREAK, share; over a fade so the page slides under it.
class _Bar extends StatelessWidget {
  const _Bar({required this.top, this.onShare, this.share = true});

  final double top;
  final VoidCallback? onShare;
  final bool share;

  @override
  Widget build(BuildContext c) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [SK.ground, SK.ground, SK.ground.withValues(alpha: 0)],
        stops: const [0, .72, 1],
      ),
    ),
    child: Padding(
      padding: EdgeInsets.only(top: top + S.x1, bottom: S.x3 - S.x1),
      child: SizedBox(
        height: SK.barH - S.x3,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: S.x2,
              child: Pressable(
                onTap: () => Navigator.of(c).maybePop(),
                semanticLabel: 'Back',
                child: const SizedBox(
                  width: S.x12,
                  height: S.x12,
                  child: Icon(LucideIcons.chevronLeft, size: I.xl, color: SK.ink),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x16),
              child: Semantics(
                header: true,
                child: Text(
                  'DAY STREAK',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.dNav.copyWith(color: SK.ink),
                ),
              ),
            ),
            if (share)
              Positioned(
                right: S.x2,
                child: Pressable(
                  onTap: onShare,
                  semanticLabel: 'Share day streak',
                  child: const SizedBox(
                    width: S.x12,
                    height: S.x12,
                    child: Icon(LucideIcons.share, size: I.lg, color: SK.sub),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The big flame with the count over its foot, the words and the two figures.
class _Hero extends StatelessWidget {
  const _Hero({required this.streak, required this.tier});

  final DayStreak streak;
  final FlameTier tier;

  @override
  Widget build(BuildContext c) {
    final (w, h) = switch (tier) {
      FlameTier.small => (SK.smallW, SK.smallH),
      FlameTier.medium => (SK.midW, SK.midH),
      FlameTier.large => (SK.bigW, SK.bigH),
    };
    final lit = streak.current > 0;
    return Semantics(
      label: '${streak.current} day streak',
      child: Column(
        children: [
          SizedBox(
            height: SK.stageH,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: _SparkPainter(tier, lit)),
                ),
                Positioned(
                  bottom: SK.flameFoot,
                  child: CustomPaint(
                    size: Size(w, h),
                    painter: FlamePainter(tier: tier, lit: lit, foot: true, glow: true),
                  ),
                ),
                Positioned(
                  top: SK.heroNumTop - S.x8,
                  child: IgnorePointer(
                    child: const CustomPaint(
                      size: Size(SK.glowW, SK.glowH),
                      painter: _GlowPainter(),
                    ),
                  ),
                ),
                Positioned(
                  top: SK.heroNumTop - S.x4,
                  child: MediaQuery(
                    data: MediaQuery.of(c).copyWith(
                      textScaler: TextScaler.noScaling,
                    ),
                    child: Text(
                      '${streak.current}',
                      style: SK.heroNum.copyWith(
                        color: SK.ink,
                        shadows: const [
                          Shadow(color: SK.shadow, blurRadius: S.x4),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: SK.titleGap),
          Text('Day Streak', style: SK.title.copyWith(color: SK.ink)),
          const SizedBox(height: SK.taglineGap),
          Text(
            'Wear your band daily',
            textAlign: TextAlign.center,
            style: SK.tagline.copyWith(color: SK.sub),
          ),
          const SizedBox(height: SK.statGap),
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _Stat(
                    value: streak.started == null
                        ? '-'
                        : streakDateLabel(streak.started!),
                    label: 'Streak started',
                  ),
                ),
                const VerticalDivider(
                  width: S.hair,
                  thickness: S.hair,
                  color: SK.hairline,
                ),
                Expanded(
                  child: _Stat(value: '${streak.max}', label: 'Max streak'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: S.x2),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: SK.statValue.copyWith(color: SK.ink)),
        ),
        const SizedBox(height: S.x1 - S.hair),
        Text(
          label,
          textAlign: TextAlign.center,
          style: SK.statLabel.copyWith(color: SK.sub),
        ),
      ],
    ),
  );
}

/// The dark pool the count sits in, an ellipse that fades to nothing.
class _GlowPainter extends CustomPainter {
  const _GlowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(1, size.height / size.width);
    canvas.drawCircle(
      Offset.zero,
      size.width / 2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            SK.ground,
            SK.ground.withValues(alpha: .7),
            SK.ground.withValues(alpha: 0),
          ],
          stops: const [0, .5, 1],
        ).createShader(
          Rect.fromCircle(center: Offset.zero, radius: size.width / 2),
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlowPainter old) => false;
}

/// A few small points of light over the flame.
class _SparkPainter extends CustomPainter {
  const _SparkPainter(this.tier, this.lit);

  final FlameTier tier;
  final bool lit;

  // dx from the centre, y from the stage top, radius.
  static const _small = [
    (-5.0, 129.0, 1.1, false),
    (21.0, 140.0, 1.0, false),
    (-37.0, 205.0, 1.1, true),
    (36.0, 193.0, 1.3, true),
  ];
  static const _big = [
    (-31.0, 88.0, 1.2, false),
    (-17.0, 87.0, 1.5, true),
    (5.0, 85.0, 1.6, true),
    (22.0, 137.0, 1.3, true),
    (-31.0, 166.0, 1.2, true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (final (dx, y, r, warm) in tier == FlameTier.small ? _small : _big) {
      canvas.drawCircle(
        Offset(size.width / 2 + dx, y),
        r,
        Paint()..color = lit && warm ? SK.spark : SK.sparkDim,
      );
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.tier != tier || old.lit != lit;
}

BoxDecoration _cardLook([Gradient? g]) => BoxDecoration(
  color: g == null ? SK.card : null,
  gradient: g,
  borderRadius: SK.rCard,
  boxShadow: const [
    BoxShadow(color: SK.shadow, blurRadius: S.x6, offset: Offset(0, S.x1)),
  ],
);

/// THIS WEEK: Monday to Sunday, a flame for a worn day, a cross for a missed
/// one, a dashed circle for a day still open or to come. With [compact] it is
/// the smaller one the explainer shows. [today] marks the day whose name is
/// white; null takes it from [week].
class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.week,
    this.tier = FlameTier.small,
    this.compact = false,
    this.today,
  });

  final List<StreakDay> week;
  final FlameTier tier;
  final bool compact;
  final int? today;

  int get _today {
    if (today != null) return today!;
    final i = week.indexOf(StreakDay.pending);
    if (i >= 0) return i;
    final f = week.indexOf(StreakDay.future);
    return f > 0 ? f - 1 : (f == 0 ? 0 : 6);
  }

  @override
  Widget build(BuildContext c) {
    final cell = compact ? SK.dayCell - S.x2 + S.x1 : SK.dayCell;
    final t = _today;
    return Container(
      decoration: _cardLook(),
      padding: EdgeInsets.fromLTRB(
        S.x2,
        compact ? S.x4 - S.x1 : S.x4,
        S.x2,
        compact ? S.x4 - S.x1 : S.x4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: S.x2),
            child: Text(
              'THIS WEEK',
              style: (compact ? SK.miniCap : SK.cardCap).copyWith(color: SK.ink),
            ),
          ),
          SizedBox(height: compact ? S.x3 : S.x4 - S.hair),
          Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _days[i],
                            style: (compact ? SK.miniDay : SK.dayCap).copyWith(
                              color: i == t ? SK.ink : SK.label,
                            ),
                          ),
                        ),
                        SizedBox(height: compact ? S.x2 : S.x2),
                        _DayDot(
                          state: week[i],
                          tier: tier,
                          cell: cell,
                          compact: compact,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({
    required this.state,
    required this.tier,
    required this.cell,
    required this.compact,
  });

  final StreakDay state;
  final FlameTier tier;
  final double cell;
  final bool compact;

  @override
  Widget build(BuildContext c) {
    final label = switch (state) {
      StreakDay.worn => 'worn',
      StreakDay.missed => 'missed',
      StreakDay.pending => 'today, not yet',
      StreakDay.future => 'to come',
    };
    return Semantics(
      label: label,
      child: SizedBox(
        width: cell,
        height: cell,
        child: switch (state) {
          StreakDay.worn => Center(
            child: StreakFlame(
              size: compact ? SK.dayFlame - S.x1 : SK.dayFlame,
              tier: tier,
            ),
          ),
          StreakDay.missed => DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: SK.missRing, width: SK.missStroke),
            ),
            child: CustomPaint(painter: _Cross(compact)),
          ),
          _ => const CustomPaint(painter: _DashRing()),
        },
      ),
    );
  }
}

/// The bold cross of a missed day.
class _Cross extends CustomPainter {
  const _Cross(this.compact);

  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final a = size.shortestSide * .16;
    final p = Paint()
      ..color = SK.missCross
      ..strokeWidth = compact ? S.x1 - S.hair : S.half + S.hair / 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c.translate(-a, -a), c.translate(a, a), p);
    canvas.drawLine(c.translate(a, -a), c.translate(-a, a), p);
  }

  @override
  bool shouldRepaint(_Cross old) => old.compact != compact;
}

class _DashRing extends CustomPainter {
  const _DashRing();

  @override
  void paint(Canvas canvas, Size size) {
    final r = (size.shortestSide - SK.dashStroke) / 2;
    final path = Path()
      ..addOval(Rect.fromCircle(center: size.center(Offset.zero), radius: r));
    final paint = Paint()
      ..color = SK.dash
      ..style = PaintingStyle.stroke
      ..strokeWidth = SK.dashStroke;
    for (final m in path.computeMetrics()) {
      const on = 3.4, off = 3.4;
      for (var d = 0.0; d < m.length; d += on + off) {
        canvas.drawPath(m.extractPath(d, math.min(d + on, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashRing old) => false;
}

/// The two medallions and the bar between them.
class _MilestoneCard extends StatelessWidget {
  const _MilestoneCard({required this.streak, required this.tier});

  final DayStreak streak;
  final FlameTier tier;

  @override
  Widget build(BuildContext c) {
    final d = switch (tier) {
      FlameTier.small => SK.medal,
      FlameTier.medium => SK.medal + S.x2 - S.half,
      FlameTier.large => SK.medal + S.x4 - S.half,
    };
    final n = streak.daysToNext;
    return Container(
      decoration: _cardLook(),
      constraints: const BoxConstraints(minHeight: SK.milestoneH),
      padding: const EdgeInsets.fromLTRB(S.x6, S.x6, S.x6, S.x4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _Medal(
            number: streak.milestone,
            tier: tier,
            diameter: d,
            lit: true,
          ),
          const SizedBox(width: S.x4),
          Expanded(
            child: Center(
             child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: SK.barW),
              child: Padding(
              padding: const EdgeInsets.only(bottom: S.x2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    n == 1 ? '1 more day' : '$n more days',
                    textAlign: TextAlign.center,
                    style: SK.toGo.copyWith(color: SK.ink),
                  ),
                  const SizedBox(height: S.x2),
                  ClipRRect(
                    borderRadius: R.rPill,
                    child: SizedBox(
                      height: SK.barThick,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const ColoredBox(color: SK.track),
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: streak.progress,
                            child: const ColoredBox(color: SK.bar),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: S.x3),
                  Text(
                    'to unlock your next milestone.',
                    textAlign: TextAlign.center,
                    style: SK.toGoSub.copyWith(color: SK.sub),
                  ),
                ],
              ),
            ),
            ),
            ),
          ),
          const SizedBox(width: S.x4),
          _Medal(
            number: streak.nextMilestone,
            tier: tier,
            diameter: d,
            lit: false,
          ),
        ],
      ),
    );
  }
}

/// A dark medallion with a ring (orange once reached, grey while locked), a
/// flame in it and the number overlapping its foot.
class _Medal extends StatelessWidget {
  const _Medal({
    required this.number,
    required this.tier,
    required this.diameter,
    required this.lit,
  });

  final int number;
  final FlameTier tier;
  final double diameter;
  final bool lit;

  @override
  Widget build(BuildContext c) {
    final fh = diameter * (tier == FlameTier.small ? .44 : .52);
    return Semantics(
      label: lit ? 'Reached $number' : 'Next milestone $number',
      child: SizedBox(
        width: diameter,
        height: diameter + S.x5,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            SizedBox(
              width: diameter,
              height: diameter,
              child: CustomPaint(
                painter: _MedalPainter(lit),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: S.x2),
                    child: StreakFlame(size: fh, lit: lit, tier: tier, glow: lit),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: S.x1,
              child: MediaQuery(
                data: MediaQuery.of(c).copyWith(textScaler: TextScaler.noScaling),
                child: Text(
                  '$number',
                  style: SK.medalNum.copyWith(
                    color: SK.ink,
                    shadows: const [
                      Shadow(color: SK.shadow, blurRadius: S.x2),
                      Shadow(color: SK.shadow, blurRadius: S.x1),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The medallion's body: a drop shadow, a dark dome lit from above, a rim
/// that catches the light at the top and falls away below, and a glow round
/// the ring once it is reached.
class _MedalPainter extends CustomPainter {
  const _MedalPainter(this.lit);

  final bool lit;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final centre = Offset(r, r);
    final stroke = SK.medalStroke;
    canvas.drawCircle(
      centre.translate(0, S.x1),
      r,
      Paint()
        ..color = SK.shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, S.x2),
    );
    if (lit) {
      canvas.drawCircle(
        centre,
        r,
        Paint()
          ..color = SK.ringHi.withValues(alpha: .28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, S.x2),
      );
    }
    final face = Rect.fromCircle(center: centre, radius: r);
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -.35),
          radius: 1.0,
          colors: [
            lit ? SK.medalWarm : SK.medalTop,
            SK.medalTop,
            SK.medalFoot,
          ],
          stops: const [0, .45, 1],
        ).createShader(face),
    );
    // The rim.
    canvas.drawCircle(
      centre,
      r - stroke / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: lit
              ? const [SK.ringHi, SK.ringLo]
              : const [SK.ringGreyHi, SK.ringGreyLo],
        ).createShader(face),
    );
    // The dark line just inside it.
    canvas.drawCircle(
      centre,
      r - stroke - S.hair / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = S.hair
        ..color = SK.medalFoot,
    );
    // The light on the upper edge.
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: r - stroke * 2),
      3.5,
      1.5,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = S.hair
        ..color = SK.shine.withValues(alpha: lit ? .22 : .14),
    );
  }

  @override
  bool shouldRepaint(_MedalPainter old) => old.lit != lit;
}

class _TextCard extends StatelessWidget {
  const _TextCard({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext c) => Container(
    width: double.infinity,
    decoration: _cardLook(),
    padding: const EdgeInsets.fromLTRB(S.x5, S.x4 + S.half, S.x5, S.x4 + S.half),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: SK.msgTitle.copyWith(color: SK.ink)),
        const SizedBox(height: S.hair),
        Text(body, style: SK.msgBody.copyWith(color: SK.body)),
      ],
    ),
  );
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: 'Share day streak',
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
            child: Text(
              'SHARE DAY STREAK',
              style: SK.button.copyWith(color: SK.ink),
            ),
          ),
        ],
      ),
    ),
  );
}

class _LearnCard extends StatelessWidget {
  const _LearnCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: 'How streaks work',
    child: Container(
      constraints: const BoxConstraints(minHeight: SK.learnH),
      padding: const EdgeInsets.fromLTRB(S.x4, S.x4 + S.half, S.x5, S.x4 + S.half),
      decoration: const BoxDecoration(color: SK.raised, borderRadius: SK.rCard),
      child: Row(
        children: [
          const SizedBox(width: S.x3),
          const _CalendarArt(),
          const SizedBox(width: S.x8 - S.x1),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('How streaks work',
                    style: SK.cardTitle.copyWith(color: SK.ink)),
                const SizedBox(height: S.x1),
                Text(
                  'Learn how your day streak works and why it matters.',
                  style: SK.cardBody.copyWith(color: SK.body),
                ),
                const SizedBox(height: S.x2),
                Row(
                  children: [
                    Flexible(
                      child: Text('LEARN MORE',
                          style: SK.linkCap.copyWith(color: SK.link)),
                    ),
                    const SizedBox(width: S.x3),
                    const Icon(LucideIcons.arrowRight,
                        size: I.md, color: SK.link),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// A small tear-off calendar: a grey plate, two rings, rows of blue days.
class _CalendarArt extends StatelessWidget {
  const _CalendarArt({this.scale = 1});

  final double scale;

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(SK.calW * scale, SK.calH * scale),
      painter: const _CalendarPainter(),
    ),
  );
}

class _CalendarPainter extends CustomPainter {
  const _CalendarPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final plate = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, h * .12, w, h * .88),
      Radius.circular(w * .06),
    );
    canvas.drawRRect(
      plate,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [SK.calBody, SK.calFoot],
        ).createShader(plate.outerRect),
    );
    final ring = Paint()
      ..color = SK.calBody
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * .05;
    for (final x in [w * .2, w * .78]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - w * .05, 0, w * .1, h * .26),
          Radius.circular(w * .05),
        ),
        ring,
      );
    }
    final dot = Paint()..color = SK.calDot.withValues(alpha: .85);
    for (var r = 0; r < 4; r++) {
      for (var k = 0; k < 7; k++) {
        canvas.drawCircle(
          Offset(w * (.16 + k * .11), h * (.44 + r * .12)),
          w * .02,
          dot,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CalendarPainter old) => false;
}

// ── the explainer ───────────────────────────────────────────────────────────

/// What a day streak is and how it works, opened from LEARN MORE.
class DayStreakHowScreen extends StatelessWidget {
  const DayStreakHowScreen({super.key});

  static const _example = [
    StreakDay.worn,
    StreakDay.worn,
    StreakDay.worn,
    StreakDay.worn,
    StreakDay.worn,
    StreakDay.worn,
    StreakDay.future,
  ];

  @override
  Widget build(BuildContext c) {
    final top = MediaQuery.paddingOf(c).top;
    final bottom = MediaQuery.paddingOf(c).bottom;
    Widget p(String t) => Padding(
      padding: const EdgeInsets.only(bottom: S.x3),
      child: Text(t, style: SK.howBody.copyWith(color: SK.body)),
    );
    const rule = Padding(
      padding: EdgeInsets.symmetric(vertical: S.x8),
      child: Divider(height: S.hair, thickness: S.hair, color: SK.hairline),
    );
    return Scaffold(
      backgroundColor: SK.ground,
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.fromLTRB(
              S.x5,
              top + SK.barH + S.x4,
              S.x5,
              bottom + S.x8,
            ),
            children: [
              Text(
                'Day and night wear is what builds a habit that lasts.',
                style: SK.howHead.copyWith(color: SK.ink),
              ),
              const SizedBox(height: S.x6),
              const _ArtPanel(child: _StrapArt()),
              const SizedBox(height: S.x10 + S.x6),
              Text('What is a day streak?',
                  style: SK.howH2.copyWith(color: SK.ink)),
              const SizedBox(height: S.x3),
              p(
                'Your day streak counts how many days in a row you wear your '
                'band, and shows how steady you have been.',
              ),
              rule,
              Text('How it works', style: SK.howH2.copyWith(color: SK.ink)),
              const SizedBox(height: S.x4),
              const _WeekCard(
                week: _example,
                tier: FlameTier.large,
                compact: true,
                today: 5,
              ),
              const SizedBox(height: S.x6),
              p('A streak starts the first day you wear your band for most of '
                  'the day.'),
              p('To keep it going, put the band on again each day.'),
              p('Take it off for a whole day and the count starts over at 0.'),
              rule,
              Text('Wear it daily, see more of your health',
                  style: SK.howH2.copyWith(color: SK.ink)),
              const SizedBox(height: S.x4),
              const _ArtPanel(warm: true, child: _FlameArt()),
              const SizedBox(height: S.x6),
              p('A streak is about more than a number. People who wear their '
                  'band every day get sturdier baselines, so sleep, recovery '
                  'and strain say more about them.'),
              p('Each day you add is one more day of data to learn from, and '
                  'a small promise to your future self.'),
              const SizedBox(height: S.x8),
              const _StudyCard(),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: _Bar(top: top, share: false),
          ),
        ],
      ),
    );
  }
}

class _ArtPanel extends StatelessWidget {
  const _ArtPanel({required this.child, this.warm = false});

  final Widget child;
  final bool warm;

  @override
  Widget build(BuildContext c) => Container(
    height: SK.artH,
    width: double.infinity,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: SK.rCard,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: warm
            ? const [SK.warmPanelTop, SK.warmPanelFoot]
            : const [SK.artTop, SK.artFoot],
      ),
    ),
    child: child,
  );
}

class _StrapArt extends StatelessWidget {
  const _StrapArt();

  @override
  Widget build(BuildContext c) => Stack(
    alignment: Alignment.center,
    children: [
      Container(
        width: SK.strapH,
        height: SK.strapH,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              SK.strapGlow.withValues(alpha: .22),
              SK.strapGlow.withValues(alpha: 0),
            ],
          ),
        ),
      ),
      const StrapIcon(color: SK.strap, height: SK.strapH, closed: true),
    ],
  );
}

class _FlameArt extends StatelessWidget {
  const _FlameArt();

  @override
  Widget build(BuildContext c) => const StreakFlame(
    size: SK.bigH - S.x8,
    tier: FlameTier.large,
  );
}

class _StudyCard extends StatelessWidget {
  const _StudyCard();

  @override
  Widget build(BuildContext c) => Container(
    padding: const EdgeInsets.all(S.x4),
    decoration: const BoxDecoration(
      borderRadius: SK.rCard,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [SK.studyTop, SK.studyFoot],
      ),
    ),
    child: Row(
      children: [
        const _CalendarArt(scale: .8),
        const SizedBox(width: S.x4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Why daily wear counts',
                  style: SK.cardTitle.copyWith(color: SK.ink)),
              const SizedBox(height: S.x1),
              Text(
                'Wearing your band every day gives steadier baselines and '
                'clearer trends in sleep and recovery.',
                style: SK.cardBody.copyWith(color: SK.body),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
