// YOUR YEAR — the last 365 days as a short story (compute/year_review.dart):
// how long you slept, how your mornings went, what your heart did, how hard
// you pushed, then one card with it all to share. Pages turn on their own
// after a reading time (Motion.story) or on a tap; the left third of the
// screen goes back. Every figure counts up or draws in as its page arrives.
// A page whose figures are missing is left out rather than shown with dashes.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../../compute/year_review.dart';
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../ui2.dart';
import 'dial_parts.dart' show dialSeries;
import 'home_screen.dart' show repoOf;

/// Reads the year off [repo], then shows it.
class YearReviewScreen extends StatefulWidget {
  /// Given in tests and shots; read off the repository otherwise.
  final YearReview? review;
  final int initialPage;

  /// Pages turn on their own; off in shots.
  final bool autoAdvance;
  const YearReviewScreen(
      {super.key, this.review, this.initialPage = 0, this.autoAdvance = true});

  static Future<YearReview> load(LocalRepository repo, String today) async =>
      yearReview(today, {
        for (final k in kYearSeries) k: await dialSeries(repo, k),
      });

  @override
  State<YearReviewScreen> createState() => _YearReviewScreenState();
}

class _YearReviewScreenState extends State<YearReviewScreen>
    with SingleTickerProviderStateMixin {
  YearReview? _r;
  late int _page = widget.initialPage;
  late final _clock = AnimationController(vsync: this, duration: Motion.story)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _go(1);
    });
  final _card = GlobalKey();
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _r = widget.review;
    if (_r == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final repo = repoOf(context);
        if (repo == null) return;
        final r = await YearReviewScreen.load(repo, todayLabel());
        if (mounted) setState(() => _r = r);
        _start();
      });
    } else {
      _start();
    }
  }

  void _start() {
    if (widget.autoAdvance && mounted) _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  List<Widget Function()> _pages(YearReview r) => [
        () => _Intro(r),
        if (r.sleepHoursTotal != null) () => _Sleep(r),
        if (r.recoveryMean != null) () => _Recovery(r),
        if (r.rhrFirst != null || r.hrvByMonth.length >= 2) () => _Heart(r),
        if (r.strainMean != null || r.stepsTotal != null) () => _Strain(r),
        () => _Summary(r, cardKey: _card, onShare: _share),
      ];

  void _go(int by) {
    final r = _r;
    if (r == null) return;
    final n = _pages(r).length;
    final next = _page + by;
    if (next < 0) return;
    if (next >= n) {
      _clock.stop();
      return;
    }
    setState(() => _page = next);
    // The last page waits for the reader.
    if (next < n - 1 && widget.autoAdvance) {
      _clock.forward(from: 0);
    } else {
      _clock.value = 1;
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    _sharing = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final b = _card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return;
      final image = await b.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return;
      await Share.shareXFiles([
        XFile.fromData(png.buffer.asUint8List(),
            mimeType: 'image/png', name: 'my-year.png'),
      ]);
    } catch (e) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Could not open the share sheet.')));
    } finally {
      _sharing = false;
    }
  }

  @override
  Widget build(BuildContext c) {
    final r = _r;
    final pages = r == null ? const <Widget Function()>[] : _pages(r);
    final page = _page.clamp(0, pages.isEmpty ? 0 : pages.length - 1);
    final tint = _tintOf(r, pages.length, page);
    return Scaffold(
      backgroundColor: DC.bgFoot,
      body: AnimatedContainer(
        duration: motion(c, Motion.hero),
        curve: Ease.standard,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(DC.bgFoot, tint, .24)!, DC.bgFoot, DC.bgFoot],
            stops: const [0, .62, 1],
          ),
        ),
        child: SafeArea(
          child: r == null
              ? const Center(child: CircularProgressIndicator())
              : !r.enough
                  ? _NotYet(onClose: () => Navigator.of(c).maybePop())
                  : Stack(children: [
                      // Tap zones under the content: the left third goes back.
                      Positioned.fill(
                        child: Row(children: [
                          Expanded(
                            child: Pressable(
                              pressScale: 1,
                              semanticLabel: 'Previous page',
                              onTap: () => _go(-1),
                              child: const SizedBox.expand(),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Pressable(
                              pressScale: 1,
                              semanticLabel: 'Next page',
                              onTap: () => _go(1),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ]),
                      ),
                      Column(children: [
                        Padding(
                          padding:
                              const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, 0),
                          child: _Segments(
                              count: pages.length, page: page, clock: _clock),
                        ),
                        Padding(
                          padding:
                              const EdgeInsets.fromLTRB(S.x4, S.x2, S.x2, 0),
                          child: Row(children: [
                            Text('YOUR YEAR',
                                style: F.caps.copyWith(color: DC.ink2)),
                            const Spacer(),
                            Pressable(
                              semanticLabel: 'Close',
                              onTap: () => Navigator.of(c).maybePop(),
                              child: const SizedBox.square(
                                dimension: S.tap,
                                child: Icon(LucideIcons.x,
                                    size: I.md, color: DC.ink),
                              ),
                            ),
                          ]),
                        ),
                        Expanded(
                          child: IgnorePointer(
                            ignoring: page != pages.length - 1,
                            child: AnimatedSwitcher(
                              duration: motion(c, Motion.slow),
                              switchInCurve: Ease.standard,
                              transitionBuilder: (w, a) => FadeTransition(
                                opacity: a,
                                child: SlideTransition(
                                  position: Tween(
                                          begin: const Offset(0, .04),
                                          end: Offset.zero)
                                      .animate(a),
                                  child: w,
                                ),
                              ),
                              child: KeyedSubtree(
                                  key: ValueKey(page), child: pages[page]()),
                            ),
                          ),
                        ),
                      ]),
                    ]),
        ),
      ),
    );
  }

  /// Each page's colour, washed into the top of the ground.
  Color _tintOf(YearReview? r, int n, int page) {
    if (r == null || n == 0) return DC.bgFoot;
    if (page == n - 1) return C.lavender;
    final kinds = [
      C.lavender,
      if (r.sleepHoursTotal != null) C.dialSleep,
      if (r.recoveryMean != null) C.lavender,
      if (r.rhrFirst != null || r.hrvByMonth.length >= 2) C.blueSoft,
      if (r.strainMean != null || r.stepsTotal != null) C.dialStrain,
    ];
    return kinds[page.clamp(0, kinds.length - 1)];
  }
}

// ══════════════════ parts ══════════════════

/// The story's progress: one segment per page, the current one filling.
class _Segments extends StatelessWidget {
  final int count, page;
  final Animation<double> clock;
  const _Segments(
      {required this.count, required this.page, required this.clock});

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
        animation: clock,
        builder: (c, _) => Row(children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: S.x1),
            Expanded(
              child: ClipRRect(
                borderRadius: R.rSm,
                child: SizedBox(
                  height: 3,
                  child: Stack(fit: StackFit.expand, children: [
                    ColoredBox(color: DC.ink.withValues(alpha: .18)),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: i < page
                          ? 1
                          : i == page
                              ? clock.value
                              : 0,
                      child: const ColoredBox(color: DC.ink),
                    ),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      );
}

/// A figure that counts up from zero as its page arrives.
class _Count extends StatelessWidget {
  final double value;
  final String Function(double v) format;
  final TextStyle style;
  const _Count(this.value, this.format, this.style);

  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: motion(c, Motion.roll),
        curve: Curves.easeOutQuart,
        builder: (c, v, _) => Text(format(v), style: style),
      );
}

/// Arrives a beat after the page: [order] beats.
class _Rise extends StatelessWidget {
  final int order;
  final Widget child;
  const _Rise(this.order, this.child);

  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion(c, Motion.hero) * (1 + order * .5),
        curve: Interval(order * .25 / (1 + order * .25), 1,
            curve: Ease.standard),
        builder: (c, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
              offset: Offset(0, (1 - t) * S.x4), child: child),
        ),
        child: child,
      );
}

String _int(double v) {
  final s = v.round().abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String _hm(double hours) {
  final m = (hours * 60).round();
  return '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December',
];

String _date(String day) {
  final d = DateTime.parse(day);
  return '${d.day} ${_months[d.month - 1]}';
}

String _month(String day) => _months[DateTime.parse(day).month - 1];

/// One page's layout: a kicker, the big figure, then the lines under it.
class _Page extends StatelessWidget {
  final String kicker;
  final Widget hero;
  final String? unit;
  final List<Widget> below;
  const _Page(
      {required this.kicker,
      required this.hero,
      this.unit,
      this.below = const []});

  @override
  Widget build(BuildContext c) => Padding(
        // Centred a little above the middle, so the figure sits where the
        // eye lands and the page has no empty half.
        padding: const EdgeInsets.fromLTRB(S.x6, S.x6, S.x6, S.x16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Rise(0, Text(kicker, style: F.t2.copyWith(color: DC.ink2))),
            const SizedBox(height: S.x3),
            _Rise(
              0,
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(child: FittedBox(child: hero)),
                  if (unit != null) ...[
                    const SizedBox(width: S.x2),
                    Text(unit!, style: F.t2.copyWith(color: DC.ink2)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: S.x6),
            for (final (i, w) in below.indexed) _Rise(i + 1, w),
          ],
        ),
      );
}

/// A line of the story under the figure.
class _Line extends StatelessWidget {
  final String text;
  const _Line(this.text);

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.only(bottom: S.x3),
        child: Text(text,
            style: F.head.copyWith(color: DC.ink, height: 1.35)),
      );
}

// ══════════════════ pages ══════════════════

class _Intro extends StatelessWidget {
  final YearReview r;
  const _Intro(this.r);

  @override
  Widget build(BuildContext c) => _Page(
        kicker: '${_date(r.from)} ${r.from.substring(0, 4)} – '
            '${_date(r.to)} ${r.to.substring(0, 4)}',
        hero: _Count(r.daysTracked.toDouble(), _int,
            F.n80.copyWith(color: DC.ink)),
        unit: 'days',
        below: const [
          _Line('That is how many days you wore it this year.'),
          _Line('Here is what they added up to.'),
        ],
      );
}

class _Sleep extends StatelessWidget {
  final YearReview r;
  const _Sleep(this.r);

  @override
  Widget build(BuildContext c) => _Page(
        kicker: 'You slept',
        hero: _Count(r.sleepHoursTotal!, _int, F.n80.copyWith(color: DC.ink)),
        unit: 'hours',
        below: [
          _Line('That is ${_hm(r.sleepHoursMean!)} a night on average.'),
          if (r.longestNight case final n?)
            _Line('Your longest night: ${_hm(n.hours)}, on ${_date(n.day)}.'),
        ],
      );
}

class _Recovery extends StatelessWidget {
  final YearReview r;
  const _Recovery(this.r);

  @override
  Widget build(BuildContext c) {
    final total = r.green + r.yellow + r.red;
    return _Page(
      kicker: 'Your average recovery',
      hero: _Count(r.recoveryMean!, (v) => '${v.round()}%',
          F.n80.copyWith(color: DC.ink)),
      below: [
        if (total > 0) ...[
          _BandBar(green: r.green, yellow: r.yellow, red: r.red),
          const SizedBox(height: S.x3),
          Row(children: [
            for (final (n, label, color) in [
              (r.green, 'green', C.recGreen),
              (r.yellow, 'yellow', C.recYellow),
              (r.red, 'red', C.recRed),
            ]) ...[
              Container(
                  width: S.x2,
                  height: S.x2,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: S.x1),
              Text('$n $label', style: F.cap.copyWith(color: DC.ink2)),
              const SizedBox(width: S.x4),
            ],
          ]),
          const SizedBox(height: S.x6),
        ],
        if (r.greenStreak >= 2)
          _Line('Your longest green run: ${r.greenStreak} mornings in a row.'),
      ],
    );
  }
}

/// Green, yellow and red mornings as one bar, each part growing in turn.
class _BandBar extends StatelessWidget {
  final int green, yellow, red;
  const _BandBar({required this.green, required this.yellow, required this.red});

  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion(c, Motion.roll),
        curve: Ease.standard,
        builder: (c, t, _) => SizedBox(
          height: S.x3,
          child: CustomPaint(
            size: Size.infinite,
            painter: _BandPainter([green, yellow, red], t),
          ),
        ),
      );
}

class _BandPainter extends CustomPainter {
  final List<int> parts;
  final double t;
  _BandPainter(this.parts, this.t);

  @override
  void paint(Canvas cv, Size s) {
    final total = parts.fold<int>(0, (a, b) => a + b);
    if (total == 0) return;
    const gap = 3.0, corner = Radius.circular(2);
    final colors = [C.recGreen, C.recYellow, C.recRed];
    final usable = s.width - gap * (parts.where((p) => p > 0).length - 1);
    var x = 0.0;
    for (var i = 0; i < parts.length; i++) {
      if (parts[i] == 0) continue;
      final w = usable * parts[i] / total;
      // Part i grows over its share of the sweep.
      final local = ((t * 3 - i) ).clamp(0.0, 1.0);
      cv.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, 0, w * local, s.height), corner),
          Paint()..color = colors[i]);
      x += w + gap;
    }
  }

  @override
  bool shouldRepaint(_BandPainter o) => o.t != t;
}

class _Heart extends StatelessWidget {
  final YearReview r;
  const _Heart(this.r);

  @override
  Widget build(BuildContext c) {
    final a = r.rhrFirst, b = r.rhrLast;
    final down = a != null && b != null && b < a - .5;
    return _Page(
      kicker: a != null ? 'Your resting heart rate' : 'Your HRV',
      hero: a != null && b != null
          ? Text('${a.round()} → ${b.round()}',
              style: F.n64.copyWith(color: DC.ink))
          : _Count(r.bestHrvMonth!.mean, (v) => '${v.round()}',
              F.n80.copyWith(color: DC.ink)),
      unit: a != null ? 'bpm' : 'ms',
      below: [
        if (a != null && b != null)
          _Line(down
              ? 'It came down ${(a - b).round()} beats a minute from your first month to your last.'
              : 'From your first month to your last.'),
        if (r.hrvByMonth.length >= 2) ...[
          const SizedBox(height: S.x2),
          Text('HRV BY MONTH', style: F.caps.copyWith(color: DC.ink2)),
          const SizedBox(height: S.x2),
          SizedBox(
            height: 96,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: motion(c, Motion.roll),
              curve: Ease.standard,
              builder: (c, t, _) => CustomPaint(
                size: Size.infinite,
                painter: _LinePainter(
                    [for (final m in r.hrvByMonth) m.mean], t, C.lavender),
              ),
            ),
          ),
          const SizedBox(height: S.x3),
          if (r.bestHrvMonth case final m?)
            _Line('Highest in ${_month(m.month)}: ${m.mean.round()} ms.'),
        ],
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<double> v;
  final double t;
  final Color color;
  _LinePainter(this.v, this.t, this.color);

  @override
  void paint(Canvas cv, Size s) {
    if (v.length < 2) return;
    final lo = v.reduce((a, b) => a < b ? a : b);
    final hi = v.reduce((a, b) => a > b ? a : b);
    final span = hi - lo < 1e-9 ? 1.0 : hi - lo;
    const pad = 6.0;
    Offset at(int i) => Offset(
        pad + (s.width - pad * 2) * i / (v.length - 1),
        pad + (s.height - pad * 2) * (1 - (v[i] - lo) / span));
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < v.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    final m = path.computeMetrics().first;
    final part = m.extractPath(0, m.length * t);
    // The area under the drawn part, faint.
    final b = part.getBounds();
    final fill = Path.from(part)
      ..lineTo(b.right, s.height)
      ..lineTo(at(0).dx, s.height)
      ..close();
    cv.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: .28), color.withValues(alpha: 0)],
          ).createShader(Offset.zero & s));
    cv.drawPath(
        part,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round);
    if (t >= 1) {
      final best = v.indexOf(hi);
      cv.drawCircle(at(best), 6, Paint()..color = DC.bgFoot);
      cv.drawCircle(at(best), 4.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.t != t;
}

class _Strain extends StatelessWidget {
  final YearReview r;
  const _Strain(this.r);

  @override
  Widget build(BuildContext c) => _Page(
        kicker: r.stepsTotal != null ? 'You walked' : 'Your average strain',
        hero: r.stepsTotal != null
            ? _Count(r.stepsTotal!, _int, F.n64.copyWith(color: DC.ink))
            : _Count(r.strainMean!, (v) => v.toStringAsFixed(1),
                F.n80.copyWith(color: DC.ink)),
        unit: r.stepsTotal != null ? 'steps' : null,
        below: [
          if (r.stepsTotal != null && r.strainMean != null)
            _Line('Your strain averaged ${r.strainMean!.toStringAsFixed(1)} a day.'),
          if (r.hardestDay case final h?)
            _Line('Your hardest day: ${h.strain.toStringAsFixed(1)} strain, '
                'on ${_date(h.day)}.'),
        ],
      );
}

/// The last page: everything on one card to share.
class _Summary extends StatelessWidget {
  final YearReview r;
  final GlobalKey cardKey;
  final VoidCallback onShare;
  const _Summary(this.r, {required this.cardKey, required this.onShare});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, S.x4),
        child: Column(children: [
          Expanded(
            child: Center(
              child: _Rise(
                0,
                RepaintBoundary(key: cardKey, child: YearCard(r)),
              ),
            ),
          ),
          const SizedBox(height: S.x4),
          _Rise(
              1,
              BigButton('Share my year',
                  fill: true, icon: LucideIcons.share, onTap: onShare)),
        ]),
      );
}

/// The year on one card, at a fixed size: it is exported as a picture.
class YearCard extends StatelessWidget {
  final YearReview r;
  const YearCard(this.r, {super.key});

  @override
  Widget build(BuildContext c) {
    final cells = <(String, String)>[
      ('DAYS WORN', _int(r.daysTracked.toDouble())),
      if (r.sleepHoursMean != null) ('SLEEP A NIGHT', _hm(r.sleepHoursMean!)),
      if (r.recoveryMean != null)
        ('AVG RECOVERY', '${r.recoveryMean!.round()}%'),
      if (r.greenStreak >= 2) ('GREEN RUN', '${r.greenStreak} days'),
      if (r.rhrLast != null) ('RESTING HR', '${r.rhrLast!.round()} bpm'),
      if (r.bestHrvMonth != null)
        ('BEST HRV', '${r.bestHrvMonth!.mean.round()} ms'),
      if (r.strainMean != null)
        ('AVG STRAIN', r.strainMean!.toStringAsFixed(1)),
      if (r.stepsTotal != null) ('STEPS', _int(r.stepsTotal!)),
    ].take(6).toList();
    return MediaQuery.withNoTextScaling(
      child: Container(
        width: 320,
        padding: const EdgeInsets.all(S.x5),
        decoration: BoxDecoration(
          borderRadius: R.rLg,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(DC.card, C.lavender, .22)!,
              DC.card,
            ],
          ),
          border: Border.all(color: DC.ink.withValues(alpha: .08)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('MY YEAR', style: F.caps.copyWith(color: DC.ink2)),
            const SizedBox(height: S.x1),
            Text(
                '${_date(r.from)} ${r.from.substring(0, 4)} – '
                '${_date(r.to)} ${r.to.substring(0, 4)}',
                style: F.body.copyWith(color: DC.ink)),
            const SizedBox(height: S.x5),
            for (var i = 0; i < cells.length; i += 2) ...[
              if (i > 0) const SizedBox(height: S.x4),
              Row(children: [
                for (final cell in cells.skip(i).take(2))
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(cell.$1,
                              style: F.over.copyWith(color: DC.ink2)),
                          const SizedBox(height: S.half),
                          Text(cell.$2,
                              style: F.n24.copyWith(color: DC.ink)),
                        ]),
                  ),
                if (cells.length - i == 1) const Spacer(),
              ]),
            ],
            const SizedBox(height: S.x5),
            Text('Locus', style: F.wordmark.copyWith(color: DC.ink)),
          ],
        ),
      ),
    );
  }
}

class _NotYet extends StatelessWidget {
  final VoidCallback onClose;
  const _NotYet({required this.onClose});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.all(S.x6),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('Your year is still young',
              textAlign: TextAlign.center,
              style: F.t2.copyWith(color: DC.ink)),
          const SizedBox(height: S.x2),
          Text('Wear your band for two weeks and your story starts here.',
              textAlign: TextAlign.center,
              style: F.body.copyWith(color: DC.ink2)),
          const SizedBox(height: S.x6),
          BigButton('Close', fill: true, outline: true, onTap: onClose),
        ]),
      );
}
