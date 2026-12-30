// alarm_dismiss_screen.dart — full-screen dismissal challenge that prevents
// accidental or half-asleep alarm dismissal. Requires solving 3 two-digit
// arithmetic problems AND holding the confirm button to stop/clear the alarm.

import 'dart:async';

import 'package:flutter/material.dart';

import '../../state/alarm_wake_guard.dart';
import '../ui2.dart';

/// Opens the hard dismiss challenge. Resolves `true` only when the user
/// completes every challenge and holds the confirm button; `false`/null if
/// backed out.
Future<bool?> openAlarmDismissChallenge(
  BuildContext context, {
  Future<void> Function()? onCompleted,
}) =>
    Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => AlarmDismissScreen(onCompleted: onCompleted),
      ),
    );

class AlarmDismissScreen extends StatefulWidget {
  final Future<void> Function()? onCompleted;
  const AlarmDismissScreen({super.key, this.onCompleted});

  @override
  State<AlarmDismissScreen> createState() => _AlarmDismissScreenState();
}

class _AlarmDismissScreenState extends State<AlarmDismissScreen> {
  late final List<WakeMathProblem> _problems = generateWakeChallenges();
  final _ctrl = TextEditingController();
  int _index = 0;
  String? _error;
  bool _unlocked = false;
  bool _holding = false;
  double _holdProgress = 0;
  Timer? _holdTimer;
  bool _finishing = false;

  @override
  void dispose() {
    _holdTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_unlocked) return;
    final typed = int.tryParse(_ctrl.text.trim());
    final current = _problems[_index];
    if (typed != current.answer) {
      setState(() => _error = 'Not quite — try again.');
      _ctrl.clear();
      return;
    }
    _ctrl.clear();
    if (_index + 1 >= _problems.length) {
      FocusScope.of(context).unfocus();
      setState(() {
        _error = null;
        _unlocked = true;
      });
    } else {
      setState(() {
        _error = null;
        _index++;
      });
    }
  }

  void _startHold() {
    if (!_unlocked || _finishing) return;
    _holdTimer?.cancel();
    final started = DateTime.now();
    setState(() {
      _holding = true;
      _holdProgress = 0;
    });
    _holdTimer = Timer.periodic(Motion.fast ~/ 4, (t) {
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      final frac = (elapsed / kWakeHoldDuration.inMilliseconds).clamp(0.0, 1.0);
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _holdProgress = frac);
      if (frac >= 1.0) {
        t.cancel();
        unawaited(_finish());
      }
    });
  }

  void _cancelHold() {
    if (_finishing) return;
    _holdTimer?.cancel();
    _holdTimer = null;
    if (mounted) {
      setState(() {
        _holding = false;
        _holdProgress = 0;
      });
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await widget.onCompleted?.call();
    } finally {
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final problem = _problems[_index];
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.bgTop, p.bg],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(S.gutter, S.x4, S.gutter, S.x8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Pressable(
                      onTap: () => Navigator.of(c).pop(false),
                      semanticLabel: 'Back',
                      child: SizedBox(
                        width: S.tap,
                        height: S.tap,
                        child: Center(
                          child: Icon(LucideIcons.x, size: I.lg, color: p.ink2),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _unlocked
                          ? 'STEP ${_problems.length}/${_problems.length}'
                          : 'STEP ${_index + 1}/${_problems.length}',
                      style: F.over.copyWith(color: p.ink3),
                    ),
                  ],
                ),
                const Spacer(),
                Icon(
                  _unlocked ? LucideIcons.circleCheck : LucideIcons.alarmClock,
                  size: S.x12,
                  color: _unlocked ? C.optimal : C.dialStrain,
                ),
                const SizedBox(height: S.x5),
                Text(
                  _unlocked ? 'Hold to confirm awake' : 'Prove you\'re awake',
                  textAlign: TextAlign.center,
                  style: F.t1.copyWith(color: p.ink),
                ),
                const SizedBox(height: S.x2),
                Text(
                  _unlocked
                      ? 'Press and hold for 1.5 seconds to dismiss the alarm and stop the 5-minute re-check.'
                      : 'Solve all ${_problems.length} problems to unlock alarm dismissal.',
                  textAlign: TextAlign.center,
                  style: F.body.copyWith(color: p.ink2),
                ),
                const SizedBox(height: S.x8),
                if (!_unlocked) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: S.x6,
                      vertical: S.x8,
                    ),
                    decoration: BoxDecoration(
                      color: p.card,
                      borderRadius: R.rLg,
                    ),
                    child: Column(
                      children: [
                        Text(
                          problem.prompt,
                          style: F.display.copyWith(color: p.ink),
                        ),
                        const SizedBox(height: S.x5),
                        AppField(
                          controller: _ctrl,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          label: 'Answer',
                          hint: 'Answer',
                          bare: true,
                          textStyle: F.t1.copyWith(color: p.ink),
                          onSubmitted: (_) => _submit(),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: S.x3),
                          Text(
                            _error!,
                            style: F.cap.copyWith(color: C.foodRed),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: S.x5),
                  BigButton(
                    'Check answer',
                    color: C.dialStrain,
                    onTap: _submit,
                  ),
                ] else ...[
                  PointerPad(
                    button: true,
                    semanticLabel: 'Hold for 1.5 seconds to dismiss alarm',
                    onDown: (_) => _startHold(),
                    onUp: (_) => _cancelHold(),
                    onCancel: (_) => _cancelHold(),
                    child: Container(
                      height: 72,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: p.card,
                        borderRadius: R.rLg,
                        border: Border.all(
                          color: _holding ? C.optimal : p.line,
                          width: 1.5,
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: _holdProgress,
                            child: Container(
                              color: C.optimal.withValues(alpha: 0.35),
                            ),
                          ),
                          Center(
                            child: Text(
                              _finishing
                                  ? 'DISMISSED'
                                  : _holding
                                      ? 'KEEP HOLDING…'
                                      : 'HOLD TO DISMISS',
                              style: F.caps.copyWith(
                                color: p.ink,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const Spacer(flex: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
