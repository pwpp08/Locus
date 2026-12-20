// "I feel ill": the confirm card the Quick actions row opens, and the Home
// card that stands while the mode runs (IllnessMode).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../blocker/app_blocker.dart';
import '../../../data/day_label.dart' show todayLabel;
import '../../../state/app_state.dart';
import '../../../state/illness_mode.dart';
import '../../ui2.dart';

/// After the mode changes: today's strain target is worked out again and the
/// app blocker is told.
void _apply(BuildContext c) {
  AppState? app;
  try {
    app = c.read<AppState>();
  } catch (_) {}
  if (app != null) unawaited(app.rederiveDays({todayLabel()}));
  unawaited(AppBlocker.instance.refresh());
}

/// The question before "I feel ill" starts, as the popup guide lays one out.
Future<void> askFeelingIll(BuildContext c) async {
  final m = IllnessMode.instance;
  await m.load();
  if (!c.mounted) return;
  final ok = await showCardDialog<bool>(
    c,
    builder: (d) => CardDialog(
      title: 'Feeling ill?',
      body: 'Until you say you feel well again, your strain target stays '
          'easy, the coach keeps its advice gentle and blocked apps open. Your '
          'sick days are left out of your normal. Rest up.',
      actions: [
        CardButton('I feel ill', onTap: () => Navigator.of(d).pop(true)),
        CardButton('Cancel',
            outline: true, onTap: () => Navigator.of(d).pop(false)),
      ],
    ),
  );
  if (ok != true || !c.mounted) return;
  await m.start();
  if (c.mounted) _apply(c);
}

/// Home's card while the mode runs: what it does, which day of it this is,
/// and the two ways out of it. Nothing at all when it is not running.
class IllnessHomeCard extends StatefulWidget {
  const IllnessHomeCard({super.key});

  @override
  State<IllnessHomeCard> createState() => _IllnessHomeCardState();
}

class _IllnessHomeCardState extends State<IllnessHomeCard> {
  final _m = IllnessMode.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_m.load());
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
        listenable: _m,
        builder: (c, _) => AnimatedSize(
          duration: motion(c, Motion.slow),
          curve: Ease.standard,
          alignment: Alignment.topCenter,
          child: _m.progress == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: S.x3),
                  child: IllnessCardView(
                    day: _m.progress!.day,
                    of: _m.progress!.of,
                    onStillIll: () async {
                      await _m.extend();
                      if (c.mounted) _apply(c);
                    },
                    onWell: () async {
                      await _m.end();
                      if (c.mounted) _apply(c);
                    },
                  ),
                ),
        ),
      );
}

/// The card itself, for the gallery and tests.
class IllnessCardView extends StatelessWidget {
  final int day, of;
  final VoidCallback? onStillIll, onWell;
  const IllnessCardView(
      {super.key,
      required this.day,
      required this.of,
      this.onStillIll,
      this.onWell});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion(c, Motion.slow),
      curve: Ease.standard,
      builder: (c, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
            offset: Offset(0, (1 - t) * S.x3), child: child),
      ),
      child: Container(
        padding: const EdgeInsets.all(S.x4),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Row(children: [
            Container(
              width: S.x10,
              height: S.x10,
              decoration:
                  BoxDecoration(color: p.ink.withValues(alpha: .1), shape: BoxShape.circle),
              child: Icon(LucideIcons.thermometer, size: I.md, color: p.ink),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Taking it easy',
                        style: F.body.copyWith(color: p.ink)),
                    Text('Day $day of $of · easy strain target, gentle coach',
                        style: F.cap.copyWith(color: p.ink3)),
                  ]),
            ),
          ]),
          const SizedBox(height: S.x3),
          // One segment per day, today's and the past ones filled.
          Row(children: [
            for (var i = 0; i < of; i++) ...[
              if (i > 0) const SizedBox(width: S.x1),
              Expanded(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: i < day ? 1 : 0),
                  duration: motion(c, Motion.hero),
                  curve: Ease.standard,
                  builder: (c, v, _) => Container(
                    height: S.x1,
                    decoration: BoxDecoration(
                      color: Color.lerp(p.line, p.ink, v),
                      borderRadius: R.rSm,
                    ),
                  ),
                ),
              ),
            ],
          ]),
          const SizedBox(height: S.x4),
          Row(children: [
            Expanded(
                child: BigButton('Still ill',
                    compact: true, fill: true, outline: true,
                    onTap: onStillIll)),
            const SizedBox(width: S.x2),
            Expanded(
                child: BigButton('I feel well again',
                    compact: true, fill: true, onTap: onWell)),
          ]),
        ]),
      ),
    );
  }
}
