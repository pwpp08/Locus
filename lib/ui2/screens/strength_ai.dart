// GENERATE WITH AI: a short chat. The person says what they want (muscle
// groups, lifts, equipment, a time), the coach builds a workout from it with
// their own AI key (ai/workout_ai.dart), and a card shows what was built.
// Change requests rebuild it; REVIEW WORKOUT opens it in the editor. Names the
// library cannot match are said, never turned into lifts.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ai/workout_ai.dart';
import '../../coach/coach_config.dart';
import '../../coach/coach_engine.dart' show CoachException;
import '../../data/strength_store.dart';
import '../activity/catalogue.dart';
import '../ui2.dart';
import 'coach.dart' show CoachSetup, coachReadyNow;
import 'home_screen.dart' show go;
import 'strength_flow_parts.dart';
import 'strength_workout.dart' show BuiltWorkout;

/// One line of the chat: the person's, the coach's, or the coach's workout.
class AiLine {
  final bool mine;
  final String text;
  final BuiltWorkout? built;
  final List<String> missed;
  const AiLine(this.mine, this.text, {this.built, this.missed = const []});
}

class StrengthAiScreen extends StatefulWidget {
  /// Test seams: the engine (else the person's own AI key), whether the key
  /// is set up, and a conversation to start from.
  final WorkoutAiEngine? engine;
  final bool? ready;
  final List<AiLine> lines;
  const StrengthAiScreen({super.key, this.engine, this.ready, this.lines = const []});

  @override
  State<StrengthAiScreen> createState() => _StrengthAiScreenState();
}

class _StrengthAiScreenState extends State<StrengthAiScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  late final List<AiLine> _lines = [...widget.lines];
  final List<String> _asked = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final l in widget.lines) {
      if (l.mine) _asked.add(l.text);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _ready => widget.ready ?? coachReadyNow(context);

  BuiltWorkout? get _last {
    for (final l in _lines.reversed) {
      if (l.built != null) return l.built;
    }
    return null;
  }

  Future<void> _send(String text) async {
    final t = text.trim();
    if (t.isEmpty || _busy) return;
    _ctrl.clear();
    setState(() {
      _lines.add(AiLine(true, t));
      _asked.add(t);
      _busy = true;
    });
    _toEnd();
    try {
      final engine =
          widget.engine ?? WorkoutAiEngine(config: context.read<CoachConfig>());
      final r = await engine.buildFrom(_asked);
      if (!mounted) return;
      if (r == null) {
        setState(() {
          _busy = false;
          _lines.add(const AiLine(false,
              'I could not build a workout from that. Tell me the muscle '
              'groups or the lifts, and I will have another go.'));
        });
        return;
      }
      final matched = <PlannedExercise>[];
      final missed = <String>[];
      for (final e in r.exercises) {
        final def = findExercise(e.name);
        if (def == null) {
          missed.add(e.name);
          continue;
        }
        matched.add(PlannedExercise(def.key, [
          for (var i = 0; i < e.sets; i++)
            PlannedSet(e.reps, def.bodyweight ? null : e.kg),
        ]));
      }
      setState(() {
        _busy = false;
        _lines.add(AiLine(
          false,
          matched.isEmpty
              ? 'I could not match any of those to lifts in the library. '
                  'Try naming them another way.'
              : 'Here is your “${r.name}” workout. Tell me what to change '
                  'and I will rework it.',
          built: matched.isEmpty ? null : (name: r.name, exercises: matched),
          missed: missed,
        ));
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lines.add(AiLine(
            false,
            e is CoachException
                ? e.message
                : 'I could not reach your AI. Check its setup and try again.'));
      });
    }
    _toEnd();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: Motion.base, curve: Curves.easeOut);
        }
      });

  void _review() {
    final b = _last;
    if (b != null) Navigator.of(context).pop(b);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ready = _ready;
    final chips = _last != null
        ? const ['That sounds perfect, start it now', 'Make it shorter', 'Add more exercises']
        : const ['Legs workout with bodyweight exercises', 'Upper body push', 'Full body in 30 minutes'];
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Column(children: [
        Padding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(c).top + S.x3),
          child: SizedBox(
            height: S.x10,
            child: Row(children: [
              const SizedBox(width: S.x4),
              Container(
                height: S.x8,
                padding: const EdgeInsets.symmetric(horizontal: S.x3),
                decoration: BoxDecoration(
                    color: p.ink.withValues(alpha: .08), borderRadius: R.rPill),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  CoachMark(size: I.sm + S.x1, color: p.ink),
                  const SizedBox(width: S.x2),
                  Text('Coach', style: F.stRow.copyWith(color: p.ink2)),
                ]),
              ),
              const Spacer(),
              Pressable(
                onTap: () => Navigator.of(c).maybePop(),
                semanticLabel: 'Close',
                child: SizedBox.square(
                    dimension: S.x12,
                    child: Icon(LucideIcons.x, size: I.lg, color: p.ink)),
              ),
              const SizedBox(width: S.x2),
            ]),
          ),
        ),
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, S.x4),
            children: [
              _say(p,
                  'Hey! What strength training workout would you like to '
                  'build today?'),
              const SizedBox(height: S.x4),
              _say(p,
                  'You can tell me muscle groups (like legs, upper body '
                  'push, back & biceps), specific exercises you enjoy, '
                  'equipment you want to use, or even paste notes from a '
                  'workout to copy. I’ll handle sets, reps, and weights.'),
              if (!ready) ...[
                const SizedBox(height: S.x4),
                _say(p,
                    'To build one I need your own AI key. Add it and this '
                    'works right here.'),
                const SizedBox(height: S.x4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 180,
                    child: SwButton('Set up AI',
                        onTap: () => go(c, const CoachSetup())),
                  ),
                ),
              ],
              for (final l in _lines) ...[
                const SizedBox(height: S.x4),
                if (l.mine)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(c).width * .72),
                      padding: const EdgeInsets.symmetric(
                          horizontal: S.x4, vertical: S.x3),
                      decoration: BoxDecoration(
                          color: p.ink.withValues(alpha: .1),
                          borderRadius: R.rLg),
                      child: Text(l.text,
                          style: F.body.copyWith(
                              color: p.ink, fontWeight: FontWeight.w500)),
                    ),
                  )
                else ...[
                  _say(p, l.text),
                  if (l.missed.isNotEmpty) ...[
                    const SizedBox(height: S.x2),
                    Text('Not in the library: ${l.missed.join(', ')}',
                        style: F.cap.copyWith(color: p.ink3)),
                  ],
                  if (l.built != null) ...[
                    const SizedBox(height: S.x4),
                    _Card(l.built!, onReview: _review),
                  ],
                ],
              ],
              if (_busy) ...[
                const SizedBox(height: S.x4),
                Text('Building…', style: F.body.copyWith(color: p.ink3)),
              ],
            ],
          ),
        ),
        if (ready)
          SizedBox(
            height: S.x10,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              children: [
                for (final t in chips)
                  Padding(
                    padding: const EdgeInsets.only(right: S.x2),
                    child: Pressable(
                      onTap: () => t.startsWith('That sounds')
                          ? _review()
                          : _send(t),
                      semanticLabel: t,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: S.x3 + S.x1),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: p.ink, borderRadius: R.rLg),
                        child: Text(t,
                            style: F.stRow.copyWith(color: p.bg)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(S.x4, S.x3, S.x4,
              MediaQuery.paddingOf(c).bottom + S.x3),
          child: Container(
            height: S.x12 + S.x2,
            padding: const EdgeInsets.only(left: S.x4, right: S.x2),
            decoration: BoxDecoration(
              color: p.bg.withValues(alpha: .6),
              borderRadius: R.rLg,
              border: Border.all(color: p.ink.withValues(alpha: .14)),
            ),
            child: Row(children: [
              Expanded(
                child: AppField(
                  bare: true,
                  controller: _ctrl,
                  enabled: ready,
                  hint: 'Ask Coach anything',
                  semanticLabel: 'Message',
                  textStyle: F.swField,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                ),
              ),
              Pressable(
                onTap: ready ? () => _send(_ctrl.text) : null,
                semanticLabel: 'Send',
                child: SizedBox.square(
                    dimension: S.x10,
                    child: Icon(LucideIcons.arrowUp,
                        size: I.md, color: ready ? p.ink : p.ink3)),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _say(P p, String t) => Text(t,
      style: F.head.copyWith(
          color: p.ink, fontWeight: FontWeight.w400, height: 1.7, letterSpacing: -.2));
}

/// The built workout, as the chat shows it.
class _Card extends StatelessWidget {
  final BuiltWorkout w;
  final VoidCallback onReview;
  const _Card(this.w, {required this.onReview});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final sets = w.exercises.fold<int>(0, (a, e) => a + e.sets.length);
    return Container(
      padding: const EdgeInsets.all(S.x4),
      decoration: BoxDecoration(
        color: p.ink.withValues(alpha: .06),
        borderRadius: R.rLg,
        border: Border.all(color: C.dialStrain.withValues(alpha: .7)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(w.name,
            style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w500)),
        Text('${w.exercises.length} exercises, $sets sets total',
            style: F.stBody.copyWith(color: p.ink3)),
        const SizedBox(height: S.x4),
        for (final e in w.exercises)
          Padding(
            padding: const EdgeInsets.only(bottom: S.x3),
            child: IntrinsicHeight(
              child: Row(children: [
                Container(
                    width: 2,
                    margin: const EdgeInsets.only(right: S.x3),
                    color: p.ink.withValues(alpha: .2)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(exerciseByKey(e.key)?.label ?? e.key,
                        style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w500)),
                    Text(
                        '${e.sets.length} sets, ${e.sets.isEmpty ? 0 : e.sets.first.reps} reps'
                        '${e.sets.isNotEmpty && e.sets.first.kg != null ? ', ${e.sets.first.kg!.round()} kg' : ', bodyweight'}',
                        style: F.stBody.copyWith(color: p.ink3)),
                  ]),
                ),
              ]),
            ),
          ),
        const SizedBox(height: S.x1),
        Pressable(
          onTap: onReview,
          semanticLabel: 'Review workout',
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('REVIEW WORKOUT',
                style: F.stCaps.copyWith(color: p.ink, letterSpacing: 1.2)),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.arrowRight, size: I.md, color: p.ink),
          ]),
        ),
      ]),
    );
  }
}
