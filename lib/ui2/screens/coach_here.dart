// The coach button on a screen that has something to say about itself (the
// user's video, 2026-12-03). On an opened activity, night or nap it reviews
// what is on screen by itself: the round button grows into an "Analyzing…"
// pill with a light running round its rim, then into a bar with the first
// lines of the review and a chevron, and a tap opens the coach with the
// review as its first turn. On a chart or a tab it waits to be pressed, then
// does the same and opens the coach when the answer is back. Home keeps its
// plain button, which only opens the chat.
//
// Everything here is off with the AI switch ([AiMaster]) and without a model
// to ask; the screens underneath never depend on it.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../coach/coach_config.dart';
import '../../coach/coach_engine.dart';
import '../../coach/coach_style.dart';
import '../../state/ai_button_prefs.dart';
import '../../state/ai_master.dart';
import '../../state/app_state.dart';
import '../../state/prefs.dart';
import '../../data/day_label.dart';
import '../app_shell.dart' show AiOrb;
import '../grammar.dart' show Pressable;
import '../theme.dart' show C, F, I, Motion, S, motion;
import '../ui2.dart' show LucideIcons;
import 'coach.dart' show CoachSeed, coachReady, coachReadyNow, openCoachSheet;
import 'home_screen.dart' show repoOf;

/// What one screen asks the coach about itself.
class ReviewTopic {
  /// Stable for the thing on screen (`activity:<id>`, `sleep:<day>`): the
  /// review is kept under it, with a fingerprint of [facts], so reopening the
  /// screen shows it again without another call, and changed numbers get a new
  /// one.
  final String key;

  /// The chat's title.
  final String title;

  /// The question the review answers, as the chat shows and remembers it.
  final String question;

  /// Every number the review may use, as plain lines. The model is told to
  /// use nothing else.
  final String facts;

  /// Answered by the full coach with its tools (it reads the data itself),
  /// for a screen with no facts of its own to hand over.
  final bool tools;
  const ReviewTopic({
    required this.key,
    required this.title,
    required this.question,
    required this.facts,
    this.tools = false,
  });
}

/// [question] put to the whole coach, tools and all, out of sight: its
/// answer, or null when there is none. Nothing it would write is written
/// (every confirmation is refused); the chat that opens after can.
Future<String?> askCoach(BuildContext c, String question) async {
  final repo = repoOf(c);
  if (repo == null) return null;
  final app = c.read<AppState>();
  final engine = CoachEngine(
    config: c.read<CoachConfig>(),
    api: repo,
    storageKey: (app.user?['id'] ?? 'local').toString(),
  );
  engine.newSession();
  try {
    await engine.send(question,
        onItem: (_) {}, onStatus: (_) {}, confirm: (_) async => false);
    final answers = [
      for (final i in engine.transcript)
        if (i.kind == CoachItemKind.assistant && (i.text ?? '').trim() != '')
          i.text!.trim(),
    ];
    if (answers.isEmpty) return null;
    final (body, _) = splitReplies(answers.last);
    return body.trim().isEmpty ? null : body.trim();
  } catch (_) {
    return null;
  } finally {
    engine.dispose();
  }
}

/// The review prompt: short, plain, and only about [facts].
String reviewSystemPrompt() => [
      'You are the coach inside a health app. The person has opened one screen '
          'and you write a short review of what is on it.',
      'Use only the facts given. Never invent a number, a cause or a trend '
          'that is not in them. If the facts are thin, say so in one sentence.',
      'Write two or three short sentences, at most 55 words, in plain text: no '
          'lists, no headings, no markdown, no questions. Speak to the person '
          'as "you". Say what stood out first, then one useful thing to do or '
          'watch. No diagnoses.',
      CoachStyle.promptSection(),
    ].join('\n\n');

String _fingerprint(String s) {
  var h = 0x811c9dc5;
  for (final u in s.codeUnits) {
    h = ((h ^ u) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

/// Reviews already written this run and on this phone.
class ReviewCache {
  static String _k(ReviewTopic t) =>
      'review.${t.key}.${_fingerprint(t.facts)}';

  static String? read(ReviewTopic t) {
    final v = Prefs.getString(_k(t), '');
    return v.isEmpty ? null : v;
  }

  static void write(ReviewTopic t, String text) =>
      Prefs.setString(_k(t), text);
}

/// Asks the model for [t]'s review; null when it cannot be had.
Future<String?> writeReview(CoachConfig config, ReviewTopic t) async {
  try {
    final raw = await CoachEngine.chatOnce(config: config, messages: [
      {'role': 'system', 'content': reviewSystemPrompt()},
      {
        'role': 'user',
        'content': '${t.question}\n\nFacts:\n${t.facts}',
      },
    ]);
    final (body, _) = splitReplies(raw);
    final text = body.trim();
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

enum _Phase { idle, analyzing, ready }

/// Puts the coach button over [child], bottom right (or where the AI button
/// is set to sit). [auto] reviews the screen as it opens; otherwise the
/// button waits for a press.
class CoachHere extends StatefulWidget {
  final Widget child;

  /// Built when the review is asked for, so the numbers are the ones on
  /// screen then. Null while the screen has nothing to review yet.
  final ReviewTopic? Function() topic;
  final bool auto;

  /// The screen's name. A screen with nothing of its own to review (topic
  /// null) still opens the coach on it: "my" plus its name.
  final String? screen;
  const CoachHere({
    super.key,
    required this.child,
    required this.topic,
    this.auto = false,
    this.screen,
  });

  @override
  State<CoachHere> createState() => _CoachHereState();
}

class _CoachHereState extends State<CoachHere>
    with SingleTickerProviderStateMixin {
  _Phase _phase = _Phase.idle;
  String? _text;
  ReviewTopic? _topic;
  Timer? _fold;
  late final AnimationController _sweep;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    // One pass at a time: while it analyses, each finished pass starts the
    // next, and only when motion is allowed.
    _sweep = AnimationController(vsync: this, duration: Motion.lap)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed &&
            _phase == _Phase.analyzing &&
            mounted &&
            Motion.enabled(context)) {
          _sweep.forward(from: 0);
        }
      });
    if (widget.auto) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _auto());
    }
  }

  @override
  void dispose() {
    _fold?.cancel();
    _sweep.dispose();
    super.dispose();
  }

  bool get _wanted => AiMaster.on && AiButtonPrefs.on && coachReadyNow(context);

  /// The opening of an activity, night or nap: review it unasked, unless the
  /// person has switched that off.
  Future<void> _auto() async {
    if (!mounted || _started || !AiMaster.autoReviews || !_wanted) return;
    final t = widget.topic();
    if (t == null) {
      // The screen is still loading: look again shortly.
      Timer(Motion.roll, () {
        if (mounted && !_started) _auto();
      });
      return;
    }
    _started = true;
    await _run(t, open: false);
  }

  Future<void> _run(ReviewTopic t, {required bool open}) async {
    _topic = t;
    final cached = ReviewCache.read(t);
    if (cached != null && open) {
      _arrive(cached, open: open);
      return;
    }
    final cfg = context.read<CoachConfig>();
    setState(() => _phase = _Phase.analyzing);
    if (Motion.enabled(context)) _sweep.forward(from: 0);
    // "Analyzing…" stays up a moment even for a kept review, as it does in
    // the reference: the bar never just jumps in.
    final results = await Future.wait<String?>([
      cached != null
          ? Future.value(cached)
          : t.tools
              ? askCoach(context, t.question)
              : writeReview(cfg, t),
      Future<String?>.delayed(
          Motion.enabled(context) ? Motion.analyzeMin : Duration.zero),
    ]);
    final text = results.first;
    if (!mounted) return;
    if (text == null) {
      _sweep.stop();
      setState(() => _phase = _Phase.idle);
      // No answer: say so, rather than open the chat on a question.
      if (open) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('The coach could not answer just now.')));
      }
      return;
    }
    if (cached == null) ReviewCache.write(t, text);
    _arrive(text, open: open);
  }

  void _arrive(String text, {required bool open}) {
    _text = text;
    if (open) {
      _sweep.stop();
      setState(() => _phase = _Phase.idle);
      _openChat();
      return;
    }
    setState(() => _phase = _Phase.ready);
    // The bar folds back into the button after a while; the review is kept.
    _fold?.cancel();
    _fold = Timer(Motion.refreshCap, () {
      if (mounted && _phase == _Phase.ready) {
        _sweep.stop();
        setState(() => _phase = _Phase.idle);
      }
    });
  }

  void _openChat() {
    final t = _topic;
    final text = _text;
    if (t == null || text == null) return;
    openCoachSheet(context,
        seed: CoachSeed(t.question, text, title: t.title));
  }

  void _press() {
    switch (_phase) {
      case _Phase.analyzing:
        return;
      case _Phase.ready:
        _fold?.cancel();
        _sweep.stop();
        setState(() => _phase = _Phase.idle);
        _openChat();
      case _Phase.idle:
        if (_text != null && _topic != null) {
          _openChat();
          return;
        }
        final t = widget.topic() ?? _screenTopic();
        if (t == null) {
          openCoachSheet(context);
          return;
        }
        _run(t, open: true);
    }
  }

  /// A screen with no facts of its own: the coach looks at it with its
  /// tools. Kept for the day, like any review.
  ReviewTopic? _screenTopic() {
    final name = widget.screen;
    if (name == null) return null;
    return ReviewTopic(
      key: 'screen:${name.toLowerCase()}',
      title: name,
      question: 'What stands out in my ${name.toLowerCase()} lately?',
      facts: todayLabel(),
      tools: true,
    );
  }

  @override
  Widget build(BuildContext c) {
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      ValueListenableBuilder<int>(
        valueListenable: AiMaster.changed,
        builder: (c, _, _) {
          if (!AiMaster.on || !AiButtonPrefs.on || !coachReady(c)) {
            return const SizedBox.shrink();
          }
          return _placed(c);
        },
      ),
    ]);
  }

  Widget _placed(BuildContext c) {
    final spot = AiButtonPrefs.spot;
    final right =
        spot == AiButtonSpot.bottomRight || spot == AiButtonSpot.middleRight;
    final bottom =
        spot == AiButtonSpot.bottomRight || spot == AiButtonSpot.bottomLeft;
    return SafeArea(
      child: Align(
        alignment: bottom
            ? (right ? Alignment.bottomRight : Alignment.bottomLeft)
            : Alignment(right ? 1 : -1, .15),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              S.gutter, S.x3, S.gutter, bottom ? S.x4 : S.x3),
          child: Opacity(
            opacity: _phase == _Phase.idle ? AiButtonPrefs.opacity : 1,
            child: _button(c),
          ),
        ),
      ),
    );
  }

  Widget _button(BuildContext c) {
    final side = AiButtonPrefs.side;
    final width = MediaQuery.sizeOf(c).width - S.gutter * 2;
    // The reference's sizes against its 56 tall button: the analyzing pill
    // is about 2.9 of its height wide, the review bar the screen's width.
    final target = switch (_phase) {
      _Phase.idle => side,
      _Phase.analyzing => math.min(width, side * 2.9),
      _Phase.ready => width,
    };
    return Pressable(
      onTap: _press,
      semanticLabel: switch (_phase) {
        _Phase.idle => 'Ask the AI coach',
        _Phase.analyzing => 'Analyzing',
        _Phase.ready => 'Open the review in the coach',
      },
      child: AnimatedContainer(
        duration: motion(c, Motion.hero),
        curve: Curves.easeOutCubic,
        width: target,
        height: side,
        child: _phase == _Phase.idle
            ? AiOrb(size: side, framed: true)
            : CoachPill(
                sweep: _sweep,
                analyzing: _phase == _Phase.analyzing,
                text: _text,
                side: side,
              ),
      ),
    );
  }
}

/// The analyzing pill and the review bar, copied off the reference video:
/// a violet-navy ground under a hairline edge, the orb at the left, and
/// "Analyzing…" with a light running through its letters while one short
/// comet of blue-violet light circles the edge. Ready, the bar runs the
/// screen's width with the review's first two lines and a chevron.
class CoachPill extends StatelessWidget {
  final Animation<double> sweep;
  final bool analyzing;
  final String? text;
  final double side;

  /// The words while analyzing (default "Analyzing…"), and an optional quiet
  /// line under them.
  final String? label, sub;
  const CoachPill({
    super.key,
    required this.sweep,
    required this.analyzing,
    required this.side,
    this.text,
    this.label,
    this.sub,
  });

  @override
  Widget build(BuildContext c) {
    final radius = side * .31;
    final orb = side * .45;
    return AnimatedBuilder(
      animation: sweep,
      builder: (c, child) => CustomPaint(
        painter: _PillPainter(
          t: sweep.value,
          radius: radius,
          glow: analyzing,
          bar: !analyzing,
        ),
        child: child,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Padding(
          padding: EdgeInsets.only(left: (side - orb) / 2, right: S.x4),
          child: Row(children: [
            AiOrb(size: orb),
            const SizedBox(width: S.x3),
            Expanded(
              child: AnimatedSwitcher(
                duration: motion(c, Motion.slow),
                switchInCurve: const Interval(.4, 1, curve: Curves.easeOut),
                child: analyzing
                    ? Column(
                        key: const ValueKey('a'),
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Shimmer(
                            sweep: sweep,
                            child: Text(label ?? 'Analyzing…',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                                style: F.body.copyWith(
                                    color: C.white,
                                    fontWeight: FontWeight.w600)),
                          ),
                          if (sub != null)
                            Text(sub!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: F.cap.copyWith(color: C.aiWordDim)),
                        ],
                      )
                    : Row(key: const ValueKey('r'), children: [
                        Expanded(
                          child: Text(text ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: F.cap.copyWith(
                                  color: C.white,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35)),
                        ),
                        const SizedBox(width: S.x2),
                        const Icon(LucideIcons.chevronUp,
                            size: I.md, color: C.aiWordDim),
                      ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The words in their dim grey with a band of white light passing through
/// them, twice a lap.
class _Shimmer extends StatelessWidget {
  final Animation<double> sweep;
  final Widget child;
  const _Shimmer({required this.sweep, required this.child});

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
        animation: sweep,
        builder: (_, w) {
          final x = (sweep.value * 2 % 1) * 3 - 1; // -1 .. 2, past both ends
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => LinearGradient(
              colors: const [C.aiWordDim, C.white, C.aiWordDim],
              stops: [
                (x - .35).clamp(0.0, 1.0),
                x.clamp(0.0, 1.0),
                (x + .35).clamp(0.0, 1.0),
              ],
            ).createShader(r),
            child: w,
          );
        },
        child: child,
      );
}

class _PillPainter extends CustomPainter {
  final double t, radius;
  final bool glow, bar;
  _PillPainter({
    required this.t,
    required this.radius,
    required this.glow,
    required this.bar,
  });

  @override
  void paint(Canvas canvas, Size s) {
    final rr = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(radius));
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: bar ? const [C.aiBarA, C.aiBarB] : const [C.aiPillA, C.aiPillB],
          stops: bar ? const [0, .45] : const [0, 1],
        ).createShader(Offset.zero & s),
    );
    canvas.drawRRect(
      rr.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = C.aiEdge,
    );
    if (!glow) return;
    // The comet: a fifth of the edge, bright at its head and fading behind,
    // drawn twice: once blurred for the glow round the edge, once sharp.
    final metric = (Path()..addRRect(rr.deflate(.75))).computeMetrics().first;
    final len = metric.length;
    final head = t * len;
    final tail = len * .2;
    const steps = 14;
    for (final blur in [true, false]) {
      for (var i = 0; i < steps; i++) {
        final a = head - tail * (i + 1) / steps;
        final b = head - tail * i / steps;
        final seg = _wrapped(metric, a, b, len);
        final k = 1 - i / steps;
        final colour = Color.lerp(C.aiGlowB, C.aiGlowA, k)!;
        canvas.drawPath(
          seg,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = blur ? 4 : 1.5
            ..color = colour.withValues(alpha: (blur ? .45 : .95) * k)
            ..maskFilter =
                blur ? const MaskFilter.blur(BlurStyle.normal, 5) : null,
        );
      }
    }
  }

  Path _wrapped(PathMetric m, double a, double b, double len) {
    double w(double v) => ((v % len) + len) % len;
    final x = w(a), y = w(b);
    if (x <= y) return m.extractPath(x, y);
    return m.extractPath(x, len)..addPath(m.extractPath(0, y), Offset.zero);
  }

  @override
  bool shouldRepaint(_PillPainter o) =>
      o.t != t || o.glow != glow || o.bar != bar || o.radius != radius;
}
