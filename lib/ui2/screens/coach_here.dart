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

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../coach/coach_config.dart';
import '../../coach/coach_engine.dart';
import '../../coach/coach_style.dart';
import '../../state/ai_button_prefs.dart';
import '../../state/ai_master.dart';
import '../../state/prefs.dart';
import '../app_shell.dart' show AiOrb;
import '../grammar.dart' show Pressable;
import '../theme.dart' show C, F, I, Motion, P, S, motion;
import '../ui2.dart' show LucideIcons;
import 'coach.dart' show CoachSeed, coachReady, coachReadyNow, openCoachSheet;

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
  const ReviewTopic({
    required this.key,
    required this.title,
    required this.question,
    required this.facts,
  });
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
  const CoachHere({
    super.key,
    required this.child,
    required this.topic,
    this.auto = false,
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
    _sweep = AnimationController(vsync: this, duration: Motion.sweep)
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
    if (cached != null) {
      _arrive(cached, open: open);
      return;
    }
    final cfg = context.read<CoachConfig>();
    setState(() => _phase = _Phase.analyzing);
    if (Motion.enabled(context)) _sweep.forward(from: 0);
    final text = await writeReview(cfg, t);
    if (!mounted) return;
    _sweep.stop();
    if (text == null) {
      setState(() => _phase = _Phase.idle);
      // A press that got no answer still opens the coach, on the question.
      if (open) openCoachSheet(context, initialMessage: t.question);
      return;
    }
    ReviewCache.write(t, text);
    _arrive(text, open: open);
  }

  void _arrive(String text, {required bool open}) {
    _text = text;
    if (open) {
      setState(() => _phase = _Phase.idle);
      _openChat();
      return;
    }
    setState(() => _phase = _Phase.ready);
    // The bar folds back into the button after a while; the review is kept.
    _fold?.cancel();
    _fold = Timer(Motion.refreshCap, () {
      if (mounted && _phase == _Phase.ready) {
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
        setState(() => _phase = _Phase.idle);
        _openChat();
      case _Phase.idle:
        if (_text != null && _topic != null) {
          _openChat();
          return;
        }
        final t = widget.topic();
        if (t == null) {
          openCoachSheet(context);
          return;
        }
        _run(t, open: true);
    }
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
    final p = P.of(c);
    final side = AiButtonPrefs.side;
    final width = MediaQuery.sizeOf(c).width - S.gutter * 2;
    final target = switch (_phase) {
      _Phase.idle => side,
      _Phase.analyzing => math.min(width, S.x16 * 3 + S.x4),
      _Phase.ready => width,
    };
    final body = switch (_phase) {
      _Phase.idle => AiOrb(size: side, framed: true),
      _ => _pill(c, p, side),
    };
    return Pressable(
      onTap: _press,
      semanticLabel: switch (_phase) {
        _Phase.idle => 'Ask the AI coach',
        _Phase.analyzing => 'Analyzing',
        _Phase.ready => 'Open the review in the coach',
      },
      child: AnimatedContainer(
        duration: motion(c, Motion.slow),
        curve: Curves.easeOutCubic,
        width: target,
        height: side,
        alignment: Alignment.centerLeft,
        child: body,
      ),
    );
  }

  /// The pill and the bar: the orb at the left, then the words.
  Widget _pill(BuildContext c, P p, double side) => CoachPill(
        sweep: _sweep,
        analyzing: _phase == _Phase.analyzing,
        text: _text,
        side: side,
      );
}

/// The analyzing pill and the review bar: the orb, then "Analyzing…" or the
/// first lines of the review, inside a rim of light that runs round it while
/// it analyses ([sweep] is one pass of that light).
class CoachPill extends StatelessWidget {
  final Animation<double> sweep;
  final bool analyzing;
  final String? text;
  final double side;
  const CoachPill({
    super.key,
    required this.sweep,
    required this.analyzing,
    required this.side,
    this.text,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final inner = Color.alphaBlend(C.aiRingA.withValues(alpha: .10), C.aiCore);
    final radius = BorderRadius.circular(side * .31);
    return AnimatedBuilder(
      animation: sweep,
      builder: (c, child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: SweepGradient(
            transform: GradientRotation(sweep.value * 2 * math.pi),
            colors: analyzing
                ? [
                    C.aiRingA.withValues(alpha: .25),
                    C.aiRingB,
                    C.aiRingA.withValues(alpha: .25),
                    C.aiRingA.withValues(alpha: .25),
                  ]
                : [
                    C.aiRingA.withValues(alpha: .7),
                    C.aiRingB.withValues(alpha: .7),
                    C.aiRingA.withValues(alpha: .7),
                  ],
            stops: analyzing ? const [0, .25, .5, 1] : null,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(S.hair + S.hair / 2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: inner,
              borderRadius:
                  BorderRadius.circular(side * .31 - (S.hair + S.hair / 2)),
            ),
            child: child,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.x3),
        child: Row(children: [
          AiOrb(size: side * .5),
          const SizedBox(width: S.x3),
          Expanded(
            child: analyzing
                ? Text('Analyzing…',
                    maxLines: 1,
                    style: F.body.copyWith(
                        color: p.ink2, fontWeight: FontWeight.w600))
                : Text(text ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F.cap.copyWith(color: p.ink, height: 1.35)),
          ),
          if (!analyzing) ...[
            const SizedBox(width: S.x2),
            Icon(LucideIcons.chevronUp, size: I.md, color: p.ink2),
          ],
        ]),
      ),
    );
  }
}
