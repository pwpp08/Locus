// The coach's pieces: its ground, the two sides of a conversation, the
// gradient-edged card its figures and workouts sit in, the reply chips and the
// scroll-down button. Kept apart from `coach.dart`, which owns the state, so
// each can be drawn on its own in the gallery.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../coach/coach_files.dart' show CoachFileChip;
import 'coach_ask.dart' show CoachFileChipView;
import '../../coach/coach_model_router.dart' show ModelPair, modelLabel;
import '../../coach/coach_prompt.dart'
    show dropEchoedLinks, kChartLinkIds, withoutChartLinks;
import '../../coach/coach_sections.dart';
import '../../coach/coach_style.dart' show CoachMarkColor, CoachStyle;
import '../ui2.dart';
import 'trend_view.dart' show TrendViewScreen;

/// The AI surface, as the review bar on a feature page paints it
/// (`CoachPill`, coach_here.dart): violet-navy running left to right into
/// slate under a hairline edge. Every card the coach speaks in uses it, so a
/// chat answer and a page's review are one family. [pill] is the deeper
/// ground of the analyzing pill, for small controls.
BoxDecoration aiSurface({double radius = R.xxl, bool pill = false}) =>
    BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: pill ? const [C.aiPillA, C.aiPillB] : const [C.aiBarA, C.aiBarB],
        stops: pill ? const [0, 1] : const [0, .45],
      ),
      border: Border.all(color: C.aiEdge),
    );

/// The review bar's words: white, semibold, 1.35 lines, at the bar's 13.
/// [long] is long prose: `F.dBody` (15, medium, open spacing) in near-white
/// at 1.55 lines. It used to be a regular-weight grey with tight spacing,
/// which washed out on the light top of the coach's ground (2026-12-20).
TextStyle aiTextStyle({bool long = false}) => long
    ? F.dBody.copyWith(
        color: const P().ink.withValues(alpha: .9), height: 1.55)
    : F.cap.copyWith(
        color: C.white, fontWeight: FontWeight.w600, height: 1.35);

/// The coach's ground: warm taupe under the header, through slate and navy,
/// into the near-black floor. The fall is a fixed [C.coachDusk] deep, so a
/// short sheet and a tall one start the same way. Always dark (the app is).
class CoachGround extends StatelessWidget {
  final Widget child;
  const CoachGround({super.key, required this.child});

  @override
  Widget build(BuildContext c) => ColoredBox(
        color: C.coachFloor,
        child: Stack(children: [
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: C.coachDusk,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: C.coachNight,
                  stops: C.coachNightStops,
                ),
              ),
            ),
          ),
          child,
        ]),
      );
}

/// The top of the coach: its orb and name in a translucent pill.
class CoachTag extends StatelessWidget {
  final String label;
  const CoachTag(this.label, {super.key});

  @override
  Widget build(BuildContext c) => Container(
        padding: const EdgeInsets.fromLTRB(S.x1, S.x1, S.x3, S.x1),
        decoration: aiSurface(radius: R.pill, pill: true),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const AiOrb(size: S.x6),
          const SizedBox(width: S.x2),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.body.copyWith(color: C.white)),
          ),
        ]),
      );
}

/// The message box: a dark field in a violet-to-blue edge, lit at the left
/// and fading into the ground at the right. [child] is the row inside it.
class CoachMessageBox extends StatelessWidget {
  final Widget child;
  const CoachMessageBox({super.key, required this.child});

  @override
  Widget build(BuildContext c) => Container(
        padding: const EdgeInsets.all(S.hair + S.half / 4),
        decoration: BoxDecoration(
          borderRadius: R.rXl,
          gradient: LinearGradient(colors: [
            C.coachGoA,
            C.coachGoB.withValues(alpha: .35),
          ]),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: S.tap),
          padding: const EdgeInsets.only(left: S.x4),
          decoration: const BoxDecoration(
            color: C.coachField,
            borderRadius: BorderRadius.all(Radius.circular(R.xl - S.hair)),
          ),
          child: child,
        ),
      );
}

/// The person's turn: a translucent bubble on the right, with a chip under
/// it for each document that went with the question.
class CoachUserBubble extends StatelessWidget {
  final String text;
  final List<CoachFileChip> files;
  const CoachUserBubble(this.text, {super.key, this.files = const []});

  @override
  Widget build(BuildContext c) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(left: S.x12, bottom: S.x5),
          padding:
              const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
          decoration: BoxDecoration(
            color: C.white.withValues(alpha: .11),
            borderRadius: R.rXxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text,
                  style: F.body.copyWith(
                      color: C.white,
                      fontWeight: FontWeight.w400,
                      height: 1.4)),
              for (final f in files) ...[
                const SizedBox(height: S.x2),
                CoachFileChipView(file: f),
              ],
            ],
          ),
        ),
      );
}

/// The coach's turn: no card. The orb at the left, the words beside it on the
/// ground, aired out (1.6 lines, bullets indented under a hanging dot), bold
/// where it matters, and under a finished answer, copy and (on the latest
/// one) answer again.
class CoachAnswer extends StatelessWidget {
  final String text;

  /// Whether to show the row under it: false while it is still arriving.
  final bool actions;

  /// Ask again for a new answer; null hides the button.
  final VoidCallback? onRegenerate;

  /// Which model answered ("Flash"), a small grey line under the reply; set
  /// only while Auto model choice is on.
  final String? model;

  const CoachAnswer(this.text,
      {super.key, this.actions = true, this.onRegenerate, this.model});

  @override
  Widget build(BuildContext c) => Padding(
        padding: EdgeInsets.only(bottom: actions ? S.x3 : S.x5),
        child: Padding(
            padding: const EdgeInsets.only(right: S.x2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // The coach's mark at the bar's left, level with the first line,
              // as the review bar carries it.
              const Padding(
                padding: EdgeInsets.only(top: S.half),
                child: AiOrb(size: kCoachAvatar),
              ),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _answerBody(c),
                    if (actions)
                      // The glyphs sit on the text's left edge; their tap
                      // areas reach out past it. The model's name closes
                      // the row.
                      Transform.translate(
                        offset: const Offset(-(S.tap - I.sm) / 2, 0),
                        child: Row(children: [
                          _CopyButton(text),
                          if (onRegenerate != null)
                            Pressable(
                              onTap: onRegenerate,
                              semanticLabel: 'Answer again',
                              child: const SizedBox.square(
                                dimension: S.tap,
                                child: Icon(LucideIcons.refreshCw,
                                    size: I.sm, color: C.aiWordDim),
                              ),
                            ),
                          const Spacer(),
                          if (model != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                  right: (S.tap - I.sm) / 2),
                              child: Text(model!,
                                  style:
                                      F.over.copyWith(color: C.aiWordDim)),
                            ),
                        ]),
                      ),
                  ],
                ),
              ),
            ]),
        ),
      );

  /// The words: folded sections for a long, multi-topic reply, else markdown.
  Widget _answerBody(BuildContext c) {
    // The prose sits a step back so the bold figures lead the eye.
    final style = aiTextStyle(long: true);
    final reply = parseAiReply(text, streaming: !actions);
    return reply.folded
        ? CoachFolds(reply, style: style)
        : aiMarkdown(c, text, style);
  }
}

/// A model's words, as every screen shows them: aired out, bold leading the
/// eye, and figures that open their chart underlined.
Widget aiMarkdown(BuildContext context, String text, TextStyle style) =>
    GptMarkdown(
      blockQuoteBuilder: (c, content, _) => CoachCallout(content),
      unOrderedListBuilder: (c, child, config) => CoachBullet(child, config),
      spacedParagraphs(text),
      style: style,
      inlineComponents: kCoachInlineMarkdown,
      // Our own chart links; any other link keeps the package's look and,
      // as before, opens nothing.
      linkBuilder: (c, span, url, base) {
        final id = _chartIdOfUrl(url);
        if (!url.startsWith(_chartScheme)) return Text.rich(span);
        return Text(span.toPlainText(),
            // The paragraph already scales its inline widgets.
            textScaler: TextScaler.noScaling,
            style: base.copyWith(
                color: C.white,
                fontWeight: FontWeight.w700,
                decoration: id == null ? null : TextDecoration.underline,
                decorationColor: C.dialStrain,
                decorationThickness: 2));
      },
      onLinkTap: (url, _) {
        final id = _chartIdOfUrl(url);
        if (id == null) return;
        Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => TrendViewScreen(initial: id)));
      },
    );

/// A bullet in a reply: indented under the paragraph above it, a small dot
/// hanging at the left, a step of air under it before the next.
class CoachBullet extends StatelessWidget {
  final Widget child;
  final GptMarkdownConfig config;
  const CoachBullet(this.child, this.config, {super.key});

  @override
  Widget build(BuildContext c) {
    final style = config.style ?? aiTextStyle(long: true);
    final size = (style.fontSize ?? 15) * (style.height ?? 1.6);
    return Padding(
      padding: const EdgeInsets.only(left: S.x4, bottom: S.x1),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: size,
          child: Center(
            child: Container(
              width: S.x1 + S.half,
              height: S.x1 + S.half,
              decoration: BoxDecoration(
                  color: style.color, shape: BoxShape.circle),
            ),
          ),
        ),
        const SizedBox(width: S.x4),
        Expanded(child: child),
      ]),
    );
  }
}

const _chartScheme = 'chart:';

String? _chartIdOfUrl(String url) {
  if (!url.startsWith(_chartScheme)) return null;
  final id = url.substring(_chartScheme.length);
  return kChartLinkIds.contains(id) ? id : null;
}

final _chartWords = [
  (RegExp(r'\bhrv\b'), 'hrv'),
  (RegExp(r'\brecovery\b'), 'recovery'),
  (RegExp(r'resting (heart rate|hr)\b|\brhr\b'), 'resting_hr'),
  (RegExp(r'respiratory rate'), 'resp_rate'),
  (RegExp(r'\bstrain\b'), 'strain'),
  (RegExp(r'\bsteps\b'), 'steps'),
  (RegExp(r'sleep performance'), 'sleep_perf'),
  (RegExp(r'sleep debt'), 'sleep_debt'),
  (RegExp(r'sleep efficiency'), 'efficiency'),
  (RegExp(r'\bof sleep\b|\basleep\b'), 'hvn_hours'),
  (RegExp(r'\bstress\b'), 'day_stress'),
  (RegExp(r'\bcalories\b|\bkcal\b'), 'calories'),
];

/// The chart a bold phrase is about, when it states a figure and names its
/// metric ("**recovery 67%**"): a link even when the model wrote none.
String? chartIdFor(String bold) {
  if (bold.length > 32 || !bold.contains(RegExp(r'\d'))) return null;
  final t = bold.toLowerCase();
  for (final (words, id) in _chartWords) {
    if (words.hasMatch(t)) return id;
  }
  return null;
}

/// Markdown's inline syntaxes with bold made the answer's anchor: full white
/// and heavier than the dimmed prose round it, so a glance down the reply
/// lands on the figures and the verdicts.
final List<MarkdownComponent> kCoachInlineMarkdown = [
  for (final m in MarkdownComponent.inlineComponents)
    m is BoldMd ? CoachBoldMd() : m,
];

/// `**bold**` in the coach's voice: white, w700.
class CoachBoldMd extends BoldMd {
  @override
  InlineSpan span(BuildContext context, String text, GptMarkdownConfig config) {
    final match = exp.firstMatch(text.trim());
    // At the text's own size: the phrase stands out without growing.
    final conf = config.copyWith(
      style: (config.style ?? const TextStyle()).copyWith(
        color: C.white,
        fontWeight: FontWeight.w600,
      ),
    );
    final id = chartIdFor('${match?[1]}');
    if (id != null && config.linkBuilder != null) {
      return buildLinkSpan(context, conf,
          url: '$_chartScheme$id', label: '${match?[1]}');
    }
    final words = '${match?[1]}'.trim().split(RegExp(r'\s+'));
    // Plain words: a rounded marker, one chip a word so it wraps. Each chip
    // learns after layout whether it starts or ends a line and rounds that
    // side, so every line of a wrapped phrase has its own rounded ends.
    if (words.every((w) => !w.contains(RegExp(r'[*_`\[]')))) {
      final run = MarkRun();
      return TextSpan(children: [
        for (var i = 0; i < words.length; i++)
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: MarkChip(run, i, words[i], conf.style),
          ),
      ]);
    }
    return TextSpan(
      children: MarkdownComponent.generate(
          context, '${match?[1]}', conf, false),
      style: conf.style,
    );
  }
}

/// The colour chosen in AI settings, for highlights and the callout.
Color coachMarkColor() => switch (CoachStyle.mark) {
      CoachMarkColor.violet => CMK.violet,
      CoachMarkColor.blue => CMK.blue,
      CoachMarkColor.teal => CMK.teal,
      CoachMarkColor.amber => CMK.amber,
      CoachMarkColor.rose => CMK.rose,
    };

/// A `> quote` in a reply: the thing to do, in a soft rounded block of the
/// chosen colour.
class CoachCallout extends StatelessWidget {
  final Widget content;
  const CoachCallout(this.content, {super.key});

  @override
  Widget build(BuildContext c) {
    final tone = coachMarkColor();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: S.x1),
      padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: .22),
        borderRadius: R.rXl,
      ),
      child: content,
    );
  }
}

/// The chips of one highlighted phrase, in order, so each can see its
/// neighbours' lines.
class MarkRun {
  final _chips = <int, _MarkChipState>{};

  /// Decide every chip's rounded sides from where the chips sit now.
  void settle() {
    final at = [
      for (final k in _chips.keys.toList()..sort()) k,
    ];
    double? mid(int k) {
      final b = _chips[k]?.context.findRenderObject();
      if (b is! RenderBox || !b.attached || !b.hasSize) return null;
      return b.localToGlobal(Offset.zero).dy + b.size.height / 2;
    }

    for (var n = 0; n < at.length; n++) {
      final me = mid(at[n]);
      if (me == null) continue;
      bool apart(int other) {
        final o = other < 0 || other >= at.length ? null : mid(at[other]);
        return o == null || (o - me).abs() > 3;
      }

      _chips[at[n]]!._set(left: apart(n - 1), right: apart(n + 1));
    }
  }
}

/// One word of a highlighted phrase.
class MarkChip extends StatefulWidget {
  final MarkRun run;
  final int index;
  final String word;
  final TextStyle? style;
  const MarkChip(this.run, this.index, this.word, this.style, {super.key});

  @override
  State<MarkChip> createState() => _MarkChipState();
}

class _MarkChipState extends State<MarkChip> {
  bool _left = true, _right = true;

  @override
  void initState() {
    super.initState();
    widget.run._chips[widget.index] = this;
  }

  @override
  void didUpdateWidget(MarkChip old) {
    super.didUpdateWidget(old);
    old.run._chips.remove(old.index);
    widget.run._chips[widget.index] = this;
  }

  @override
  void dispose() {
    if (widget.run._chips[widget.index] == this) {
      widget.run._chips.remove(widget.index);
    }
    super.dispose();
  }

  void _set({required bool left, required bool right}) {
    if (!mounted || (left == _left && right == _right)) return;
    setState(() {
      _left = left;
      _right = right;
    });
  }

  @override
  Widget build(BuildContext c) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.run.settle();
    });
    const r = Radius.circular(S.x2);
    return Container(
      padding: EdgeInsets.only(
          left: _left ? S.x1 : S.half, right: _right ? S.x1 : S.half),
      decoration: BoxDecoration(
        color: coachMarkColor().withValues(alpha: .3),
        borderRadius: BorderRadius.horizontal(
          left: _left ? r : Radius.zero,
          right: _right ? r : Radius.zero,
        ),
      ),
      // A tighter line box than the paragraph's, so the chip is shorter than
      // its line and chips on lines above and below never touch.
      child: Text(widget.word, style: widget.style?.copyWith(height: 1.25)),
    );
  }
}

/// The coach's mark beside each answer.
const double kCoachAvatar = S.x6 + S.half;

final _listLine = RegExp(r'^\s*([-*+]|\d+[.)])\s');
final _boldRoundLink =
    RegExp(r'\*\*\s*(\[[^\]]*\]\(chart:[a-z0-9_]+\))\s*\*\*');
final _boldInLink = RegExp(r'\[\*\*([^\]*]*)\*\*\](?=\(chart:)');

/// Two bold runs with only spaces between ("**54** **bpm**"): models write a
/// figure and its unit that way, and each run became its own pill.
final _boldPair =
    RegExp(r'\*\*([^*\[\]\n]+?)\*\*([  ]+)\*\*([^*\[\]\n]+?)\*\*');

/// [line] with every run of adjacent bold phrases made one phrase.
String joinBoldRuns(String line) {
  for (;;) {
    final next = line.replaceFirstMapped(
        _boldPair, (m) => '**${m[1]}${m[2]}${m[3]}**');
    if (next == line) return line;
    line = next;
  }
}

/// [md] laid out to be skimmed, outside code fences: one blank line between
/// blocks and round a list, none between a list's own items. Bold around or
/// inside a chart link is dropped (the link is bold already), a link that
/// only repeats the words beside it is folded into them ([dropEchoedLinks]),
/// and adjacent bold runs join into one ([joinBoldRuns]).
String spacedParagraphs(String md) {
  final out = StringBuffer();
  var fenced = false;
  var blank = false;
  var wasItem = false;
  for (var line in md.split('\n')) {
    final fence = line.trimLeft().startsWith('```');
    if (!fenced && line.trim().isEmpty) {
      blank = true;
      continue;
    }
    final item = !fenced && _listLine.hasMatch(line);
    // An indented line under an item belongs to it.
    final continues = wasItem && !item && line.startsWith('  ');
    if (!fenced && !fence) {
      line = joinBoldRuns(dropEchoedLinks(line)
          .replaceAllMapped(_boldRoundLink, (m) => m[1]!)
          .replaceAllMapped(_boldInLink, (m) => '[${m[1]}]'));
    }
    if (out.isNotEmpty) {
      final gap = !fenced &&
          !continues &&
          !(item && wasItem) &&
          (blank || item != wasItem);
      out.write(gap ? '\n\n' : '\n');
    }
    if (fence) fenced = !fenced;
    blank = false;
    wasItem = item || continues;
    out.write(line);
  }
  return out.toString();
}

/// The dot a section wears: its metric's colour, or a neutral grey.
Color foldColor(String title) {
  final t = title.toLowerCase();
  bool has(List<String> w) => w.any(t.contains);
  if (has(['sleep', 'nap', 'bed'])) return C.dialSleep;
  if (has(['strain', 'workout', 'activity', 'training', 'exercise', 'run']) &&
      !has(['tonight', 'plan'])) {
    return C.dialStrain;
  }
  if (has(['stress'])) return C.stressWarm;
  if (has(['recovery', 'hrv', 'heart', 'readiness'])) return C.recYellow;
  return C.white.withValues(alpha: .6);
}

/// A long answer laid out to be read in a glance: a bold takeaway, a short
/// summary under it, then one closed row per section (dot, title, gist,
/// chevron) that opens to the section's words.
class CoachFolds extends StatelessWidget {
  final AiReply reply;

  /// The body style of the summary and of each opened section.
  final TextStyle style;
  const CoachFolds(this.reply, {super.key, required this.style});

  @override
  Widget build(BuildContext c) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (reply.takeaway.isNotEmpty)
            Text(reply.takeaway,
                style: F.head.copyWith(
                    color: C.white, fontWeight: FontWeight.w700, height: 1.35)),
          if (reply.summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: S.x2),
              child: aiMarkdown(c, reply.summary, style),
            ),
          const SizedBox(height: S.x3),
          for (var i = 0; i < reply.sections.length; i++)
            _FoldRow(key: ValueKey(i), section: reply.sections[i], style: style),
        ],
      );
}

class _FoldRow extends StatefulWidget {
  final AiSection section;
  final TextStyle style;
  const _FoldRow({super.key, required this.section, required this.style});

  @override
  State<_FoldRow> createState() => _FoldRowState();
}

class _FoldRowState extends State<_FoldRow> {
  bool _open = false;

  @override
  Widget build(BuildContext c) {
    final s = widget.section;
    final soft = C.white.withValues(alpha: .6);
    final title = Text(s.title,
        maxLines: bigText(c) ? null : 1,
        overflow: bigText(c) ? null : TextOverflow.ellipsis,
        style: F.body.copyWith(color: C.white, fontWeight: FontWeight.w600));
    final gist = Text(s.gist,
        maxLines: bigText(c) ? null : 1,
        overflow: bigText(c) ? null : TextOverflow.ellipsis,
        textAlign: bigText(c) ? TextAlign.start : TextAlign.end,
        style: F.cap.copyWith(color: soft, fontWeight: FontWeight.w400));
    final dot = Container(
      width: S.x2,
      height: S.x2,
      decoration:
          BoxDecoration(color: foldColor(s.title), shape: BoxShape.circle),
    );
    final chevron = AnimatedRotation(
      turns: _open ? .5 : 0,
      duration: motion(c, Motion.base),
      curve: Ease.standard,
      child: Icon(LucideIcons.chevronDown, size: I.sm, color: soft),
    );
    final showGist = !_open && s.gist.isNotEmpty;
    final Widget head = bigText(c)
        // Large text: the gist goes under the title, both free to wrap.
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
                padding: const EdgeInsets.only(top: S.x2), child: dot),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, if (showGist) gist]),
            ),
            const SizedBox(width: S.x2),
            chevron,
          ])
        : LayoutBuilder(
            builder: (c, box) => Row(children: [
              dot,
              const SizedBox(width: S.x3),
              ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                  child: title),
              const SizedBox(width: S.x3),
              Expanded(child: showGist ? gist : const SizedBox.shrink()),
              const SizedBox(width: S.x2),
              chevron,
            ]),
          );
    return Semantics(
      expanded: _open,
      child: DecoratedBox(
        decoration:
            const BoxDecoration(border: Border(top: BorderSide(color: DC.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Pressable(
            onTap: () => setState(() => _open = !_open),
            semanticLabel: s.gist.isEmpty ? s.title : '${s.title}, ${s.gist}',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x3),
              child: head,
            ),
          ),
          AnimatedSize(
            duration: motion(c, Motion.base),
            curve: Ease.standard,
            alignment: Alignment.topCenter,
            child: _open
                ? TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: motion(c, Motion.base),
                    curve: Ease.standard,
                    builder: (_, v, child) => Opacity(opacity: v, child: child),
                    child: Padding(
                      padding: const EdgeInsets.only(
                          left: S.x5, bottom: S.x3),
                      child: SizedBox(
                          width: double.infinity,
                          child: aiMarkdown(c, s.body, widget.style)),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ]),
      ),
    );
  }
}

class _CopyButton extends StatefulWidget {
  final String text;
  const _CopyButton(this.text);

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _done = false;
  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: () async {
          await Clipboard.setData(
              ClipboardData(text: withoutChartLinks(widget.text)));
          if (!mounted) return;
          setState(() => _done = true);
          _t?.cancel();
          _t = Timer(Motion.copied, () {
            if (mounted) setState(() => _done = false);
          });
        },
        semanticLabel: _done ? 'Copied' : 'Copy',
        child: SizedBox.square(
          dimension: S.tap,
          child: Icon(_done ? LucideIcons.check : LucideIcons.copy,
              size: I.sm, color: C.aiWordDim),
        ),
      );
}

/// The frame the coach's figures and workouts sit in: the AI surface.
class CoachCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const CoachCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(S.x4),
  });

  @override
  Widget build(BuildContext c) => Container(
        padding: padding,
        decoration: aiSurface(),
        child: child,
      );
}

/// A coach card's one action: a violet-to-blue button in spaced caps. [done]
/// turns it into a quiet confirmation with a tick.
class CoachGoButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool done;
  const CoachGoButton(this.label, {super.key, this.onTap, this.done = false});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: done ? null : onTap,
        semanticLabel: label,
        child: Container(
          height: S.tap,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: R.rLg,
            gradient: const LinearGradient(colors: [C.coachGoA, C.coachGoB]),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (done) ...[
              const Icon(LucideIcons.check, size: I.sm, color: C.white),
              const SizedBox(width: S.x2),
            ],
            Text(label.toUpperCase(),
                style: F.cap.copyWith(
                    color: C.white,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5)),
          ]),
        ),
      );
}

/// What to say next: white pills in a row that scrolls sideways.
class CoachReplyChips extends StatelessWidget {
  final List<String> replies;
  final ValueChanged<String> onTap;
  const CoachReplyChips(this.replies, {super.key, required this.onTap});

  @override
  Widget build(BuildContext c) => SizedBox(
        height: S.tap,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          itemCount: replies.length,
          separatorBuilder: (_, _) => const SizedBox(width: S.x2),
          itemBuilder: (_, i) => Pressable(
            onTap: () => onTap(replies[i]),
            semanticLabel: replies[i],
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: S.x4, vertical: S.x2),
                decoration: const BoxDecoration(
                    color: C.white, borderRadius: R.rPill),
                child: Text(replies[i],
                    maxLines: 1,
                    style: F.body.copyWith(
                        color: C.char, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
        ),
      );
}

/// Back to the newest line: a white disc with a down arrow.
class CoachScrollDown extends StatelessWidget {
  final VoidCallback onTap;
  const CoachScrollDown({super.key, required this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: 'Scroll to the newest message',
        child: Container(
          width: S.x10,
          height: S.x10,
          decoration:
              const BoxDecoration(color: C.white, shape: BoxShape.circle),
          child: const Icon(LucideIcons.arrowDown, size: I.md, color: C.char),
        ),
      );
}

/// The first row of the coach's model list: Auto, which picks between the
/// provider's everyday and stronger model by itself (coach_model_router.dart).
class AutoModelRow extends StatelessWidget {
  final ModelPair pair;
  final bool selected;
  final VoidCallback onTap;
  const AutoModelRow(
      {super.key,
      required this.pair,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        semanticLabel: 'Auto',
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: S.tap),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x2),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Auto',
                        style: F.cap.copyWith(
                            color: selected ? p.ink : p.ink2,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: S.half),
                    Text(
                        '${modelLabel(pair.strong)} for files and harder '
                        'questions, ${modelLabel(pair.lite)} for the rest',
                        style: F.over.copyWith(color: p.ink3, height: 1.4)),
                  ],
                ),
              ),
              const SizedBox(width: S.x3),
              Icon(
                selected ? LucideIcons.circleCheck : LucideIcons.circle,
                size: I.sm,
                color: selected ? p.on(C.dialStrain) : p.ink3,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
