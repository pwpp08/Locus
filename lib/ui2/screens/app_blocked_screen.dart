// The screen a blocked app opens to (goal app blocker, Android only): where
// today stands against the chosen goal, Close, and up to three five-minute
// passes a day. Reached through the `/app-block` route `AppBlocker.kt` sends.

import 'dart:async';

import 'package:flutter/material.dart';

import '../../blocker/app_blocker.dart';
import '../ui2.dart';

class AppBlockedScreen extends StatefulWidget {
  final String package;
  final String name;

  const AppBlockedScreen({super.key, required this.package, required this.name});

  @override
  State<AppBlockedScreen> createState() => _AppBlockedScreenState();
}

class _AppBlockedScreenState extends State<AppBlockedScreen> {
  BlockProgress? _pr;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    // Refresh tells the service too: a goal met while Locus was closed
    // unlocks here, and the next open goes straight through.
    final pr = await AppBlocker.instance.refresh() ?? await AppBlocker.instance.progress();
    if (mounted) setState(() => _pr = pr);
  }

  void _close() {
    unawaited(AppBlocker.goHome());
    Navigator.of(context).maybePop();
  }

  Future<void> _pass() async {
    final ok = await AppBlocker.instance.takePass(widget.package);
    if (ok && mounted) Navigator.of(context).maybePop();
  }

  void _open() {
    unawaited(AppBlocker.open(widget.package));
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext c) {
    final pr = _pr;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(S.x6, S.x10, S.x6, S.x6),
          child: pr == null
              ? const SizedBox.shrink()
              : AppBlockedView(
                  name: widget.name,
                  progress: pr,
                  passesLeft: AppBlocker.instance.passesLeft,
                  onClose: _close,
                  onPass: _pass,
                  onOpen: _open,
                ),
        ),
      ),
    );
  }
}

/// The blocked screen's content, separate from its I/O for the gallery and
/// tests.
class AppBlockedView extends StatelessWidget {
  final String name;
  final BlockProgress progress;
  final int passesLeft;
  final VoidCallback? onClose, onPass, onOpen;

  const AppBlockedView({
    super.key,
    required this.name,
    required this.progress,
    required this.passesLeft,
    this.onClose,
    this.onPass,
    this.onOpen,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final pr = progress;
    final steps = pr.goal == BlockGoal.steps;
    final value = steps ? _thousands(pr.now.round()) : pr.now.toStringAsFixed(1);
    final target = steps
        ? 'of ${_thousands(pr.target.round())} steps'
        : 'of ${pr.target.toStringAsFixed(1)} strain';
    final title = pr.met ? 'Goal reached' : 'Goal not reached yet';
    final body = pr.met
        ? '$name is open again for the rest of today.'
        : steps
            ? '$name opens once you reach today\'s step goal.'
            : '$name opens once your strain reaches today\'s target.';

    return Column(children: [
      const Spacer(),
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: pr.fraction),
        duration: motion(c, Motion.hero),
        curve: Curves.easeOutCubic,
        builder: (c, v, _) => SizedBox.square(
          dimension: S.x10 * 4,
          child: CustomPaint(
            painter: Ring(v, C.dialStrain, p.line,
                stroke: S.x3, solid: true, softEnds: true),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(value, style: F.homeDial.copyWith(color: p.ink)),
                const SizedBox(height: S.x1),
                Text(target, style: F.cap.copyWith(color: p.ink3)),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: S.x8),
      Text(title,
          textAlign: TextAlign.center,
          style: F.t2.copyWith(color: p.ink)),
      const SizedBox(height: S.x2),
      Text(body,
          textAlign: TextAlign.center,
          style: F.cap.copyWith(color: p.ink3, height: 1.5)),
      const Spacer(),
      if (pr.met)
        BigButton('Open $name', onTap: onOpen)
      else ...[
        BigButton('Close', onTap: onClose),
        const SizedBox(height: S.x3),
        Opacity(
          opacity: passesLeft > 0 ? 1 : .35,
          child: BigButton('+$kBlockPassMinutes minutes',
              outline: true, onTap: passesLeft > 0 ? onPass : null),
        ),
        const SizedBox(height: S.x2),
        Text(
          passesLeft > 0
              ? '$passesLeft of $kBlockPassesPerDay left today'
              : 'No extra minutes left today',
          textAlign: TextAlign.center,
          style: F.cap.copyWith(color: p.ink3),
        ),
      ],
    ]);
  }
}

String _thousands(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}
