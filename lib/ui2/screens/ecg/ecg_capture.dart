// Taking a reading: the steps before it, the live trace with a countdown, and
// every way it can end. [EcgCaptureView] draws one [EcgCaptureState]; the
// screen around it owns the controller, the wrist choice and the repaint
// clock. The band's own phases decide what is shown — nothing here guesses.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:openstrap_protocol/openstrap_protocol.dart'
    show LabradorUnreadableMask;

import '../../../ecg/ecg_controller.dart';
import '../../../ecg/ecg_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/theme_switcher.dart' show themedRoute;
import '../../ui2.dart';
import 'ecg_details.dart';
import 'ecg_kit.dart';

/// A reading is 30 seconds of accepted signal; progress runs 0..100.
const int kEcgReadingSeconds = 30;

class EcgCaptureScreen extends StatefulWidget {
  final EcgController controller;
  final EcgSource source;
  const EcgCaptureScreen({
    super.key,
    required this.controller,
    this.source = const LocalDbEcgSource(),
  });

  @override
  State<EcgCaptureScreen> createState() => _EcgCaptureScreenState();
}

class _EcgCaptureScreenState extends State<EcgCaptureScreen> {
  EcgWrist _wrist = EcgWrist.left;
  bool _started = false;
  double _pulse = 0;
  Timer? _clock;

  EcgController get _ctl => widget.controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_clock != null) return;
    // The screen owns the clock: with reduced motion it only refreshes the
    // trace once in a while and nothing pulses.
    final fast = Motion.enabled(context);
    _clock = Timer.periodic(fast ? Motion.ecgPreviewTick : Motion.roll, (_) {
      _ctl.preview.tick();
      if (!mounted || !_ctl.isCapturing) return;
      setState(() {
        _pulse = fast
            ? (DateTime.now().millisecondsSinceEpoch %
                    Motion.ecgPulse.inMilliseconds) /
                Motion.ecgPulse.inMilliseconds
            : 0;
      });
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    if (_ctl.isCapturing) unawaited(_ctl.cancel());
    super.dispose();
  }

  void _start() {
    setState(() => _started = true);
    unawaited(_ctl.begin(_wrist));
  }

  Future<void> _view(BuildContext c, String id) async {
    final nav = Navigator.of(c);
    List<EcgReading> rs;
    try {
      rs = await widget.source.readings(limit: 5);
    } catch (_) {
      rs = const [];
    }
    final hit = rs.where((r) => r.id == id);
    if (hit.isEmpty) {
      nav.maybePop();
      return;
    }
    final r = hit.first;
    nav.pushReplacement<void, void>(
      themedRoute<void>(
        (_) => EcgDetailsScreen(reading: r, source: widget.source),
        name: 'EcgDetailsScreen',
      ),
    );
  }

  Int16List _trace() {
    final b = _ctl.live;
    final out = Int16List(b.length);
    for (var i = 0; i < b.length; i++) {
      out[i] = b[i];
    }
    return out;
  }

  @override
  Widget build(BuildContext c) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop && _ctl.isCapturing) unawaited(_ctl.cancel());
    },
    child: ListenableBuilder(
      listenable: _ctl,
      builder: (c, _) => EcgCaptureView(
        state: _ctl.state,
        started: _started,
        trace: _trace(),
        wrist: _wrist,
        pulse: _pulse,
        onWrist: (w) => setState(() => _wrist = w),
        onStart: _start,
        onClose: () => Navigator.of(c).maybePop(),
        onView: (id) => _view(c, id),
      ),
    ),
  );
}

/// One state of the capture, drawn. No controller inside: a render or a test
/// hands it any [EcgCaptureState].
class EcgCaptureView extends StatelessWidget {
  final EcgCaptureState state;

  /// False until Start is pressed: the steps show, whatever the controller
  /// still holds from an earlier reading.
  final bool started;
  final Int16List trace;
  final EcgWrist wrist;
  final double pulse;
  final ValueChanged<EcgWrist> onWrist;
  final VoidCallback onStart, onClose;
  final ValueChanged<String> onView;
  const EcgCaptureView({
    super.key,
    required this.state,
    this.started = true,
    required this.trace,
    this.wrist = EcgWrist.left,
    this.pulse = 0,
    required this.onWrist,
    required this.onStart,
    required this.onClose,
    required this.onView,
  });

  @override
  Widget build(BuildContext c) {
    final phase = started ? state.phase : EcgCapturePhase.idle;
    return switch (phase) {
      EcgCapturePhase.idle => _Steps(
        wrist: wrist,
        onWrist: onWrist,
        onStart: onStart,
        onClose: onClose,
      ),
      EcgCapturePhase.recovering ||
      EcgCapturePhase.preparing ||
      EcgCapturePhase.starting ||
      EcgCapturePhase.waiting ||
      EcgCapturePhase.active ||
      EcgCapturePhase.contactLost ||
      EcgCapturePhase.restarting ||
      EcgCapturePhase.saving ||
      EcgCapturePhase.cleaningUp => _Live(
        state: state,
        phase: phase,
        trace: trace,
        pulse: pulse,
        onClose: onClose,
      ),
      _ => _Ended(
        state: state,
        phase: phase,
        onClose: onClose,
        onAgain: onStart,
        onView: onView,
        onRetry: onStart,
      ),
    };
  }
}

// ───────────────────────────── before ─────────────────────────────

class _Steps extends StatelessWidget {
  final EcgWrist wrist;
  final ValueChanged<EcgWrist> onWrist;
  final VoidCallback onStart, onClose;
  const _Steps({
    required this.wrist,
    required this.onWrist,
    required this.onStart,
    required this.onClose,
  });

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c)!;
    final steps = [l.ecgStepSit, l.ecgStepTouch, l.ecgStepStill];
    return EcgPage(
      child: Column(
        children: [
          EcgHeader(l.ecgCaptureTitle, close: true, onBack: onClose),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x4),
              children: [
                Semantics(
                  label: l.ecgIllustration,
                  child: const SizedBox(height: S.x1),
                ),
                for (final (i, t) in steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: S.x3),
                    child: Container(
                      padding: const EdgeInsets.all(S.x4),
                      decoration: const BoxDecoration(
                        color: EG.card,
                        borderRadius: R.rXl,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: S.x6,
                            height: S.x6,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: EG.action,
                              borderRadius: R.rSm,
                            ),
                            child: Text(
                              '${i + 1}',
                              style: EG.rowCaps.copyWith(color: EG.ink),
                            ),
                          ),
                          const SizedBox(width: S.x4),
                          Expanded(
                            child: Text(
                              t,
                              style: EG.rowText.copyWith(color: EG.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: S.x3),
                Text(
                  l.ecgWristPrompt,
                  style: EG.cardSub.copyWith(color: EG.sub),
                ),
                const SizedBox(height: S.x2),
                Row(
                  children: [
                    for (final w in EcgWrist.values) ...[
                      if (w != EcgWrist.left) const SizedBox(width: S.x3),
                      Expanded(
                        child: _WristChoice(
                          label: w == EcgWrist.left
                              ? l.ecgWristLeft
                              : l.ecgWristRight,
                          on: w == wrist,
                          onTap: () => onWrist(w),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: S.x4),
                Center(
                  child: Text(
                    l.ecgNotDiagnosis,
                    textAlign: TextAlign.center,
                    style: EG.note.copyWith(color: EG.sub),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              S.x4,
              S.x2,
              S.x4,
              S.x4 + MediaQuery.viewPaddingOf(c).bottom,
            ),
            child: BigButton(l.ecgStart, onTap: onStart),
          ),
        ],
      ),
    );
  }
}

class _WristChoice extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _WristChoice({
    required this.label,
    required this.on,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) => Pressable(
    semanticLabel: label,
    onTap: onTap,
    child: Container(
      height: S.x12,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? EG.action : EG.card,
        borderRadius: R.rButton,
        border: Border.all(color: on ? EG.purple : EG.card, width: 1.5),
      ),
      child: Text(label, style: EG.rowCaps.copyWith(color: EG.ink)),
    ),
  );
}

// ───────────────────────────── during ─────────────────────────────

class _Live extends StatelessWidget {
  final EcgCaptureState state;
  final EcgCapturePhase phase;
  final Int16List trace;
  final double pulse;
  final VoidCallback onClose;
  const _Live({
    required this.state,
    required this.phase,
    required this.trace,
    required this.pulse,
    required this.onClose,
  });

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c)!;
    final contactLost = phase == EcgCapturePhase.contactLost;
    final measuring =
        phase == EcgCapturePhase.active ||
        phase == EcgCapturePhase.contactLost ||
        phase == EcgCapturePhase.restarting ||
        phase == EcgCapturePhase.saving;
    final left = measuring
        ? (kEcgReadingSeconds * (100 - state.progress.clamp(0, 100)) / 100)
              .ceil()
        : kEcgReadingSeconds;
    final status = switch (phase) {
      EcgCapturePhase.recovering => l.ecgRecovering,
      EcgCapturePhase.preparing || EcgCapturePhase.starting => l.ecgPreparing,
      EcgCapturePhase.waiting => l.ecgWaiting,
      EcgCapturePhase.contactLost => l.ecgContactLost,
      EcgCapturePhase.restarting => l.ecgRestarting,
      EcgCapturePhase.saving => l.ecgSaving,
      EcgCapturePhase.cleaningUp => l.ecgCleaningUp,
      _ => l.ecgInProgress,
    };
    // The last 2.4 seconds: about two beats across the screen.
    final shown = trace.length > 240
        ? Int16List.sublistView(trace, trace.length - 240)
        : trace;
    final fit = ecgFit(shown, floor: 200);
    final hr = state.liveHr;
    return Scaffold(
      backgroundColor: EG.captureBg,
      body: Stack(
        children: [
          const Positioned.fill(
            child: PageBleed(
              behind: CustomPaint(
                painter: EcgPaperPainter(
                  cell: S.x3 + S.half,
                  majorEvery: 4,
                  minor: EG.gridMinor,
                  major: EG.gridMajor,
                ),
              ),
              child: SizedBox.expand(),
            ),
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EcgHeader('', close: true, onBack: onClose),
                const Spacer(flex: 3),
                SizedBox(
                  height: S.x16 * 3,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (r) => const LinearGradient(
                            colors: [EG.fade, EG.ink],
                            stops: [0, .12],
                          ).createShader(r),
                          child: LayoutBuilder(
                            builder: (c, box) => CustomPaint(
                              painter: EcgTracePainter(
                                samples: shown,
                                pxPerSample: box.maxWidth / 240,
                                mid: fit.mid,
                                half: fit.half,
                                fill: .9,
                                stroke: 3,
                                pinRight: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: S.x10 + S.x2,
                        top: S.x2,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Transform.scale(
                              scale: 1 + .14 * (1 - (2 * pulse - 1).abs()),
                              child: const Icon(
                                LucideIcons.heart,
                                size: I.md,
                                color: EG.purple,
                              ),
                            ),
                            const SizedBox(width: S.x2),
                            Text(
                              hr == null ? '--' : '$hr',
                              style: EG.bpm.copyWith(color: EG.ink),
                            ),
                            const SizedBox(width: S.x1 + S.half),
                            Text(
                              'bpm',
                              style: EG.cardSub.copyWith(color: EG.sub),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(flex: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: S.x10 + S.x2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            measuring ? '$left' : '--',
                            style: EG.count.copyWith(color: EG.ink),
                          ),
                          const SizedBox(width: S.x2),
                          Padding(
                            padding: const EdgeInsets.only(bottom: S.x1),
                            child: Text(
                              l.ecgSecUnit,
                              style: EG.unit.copyWith(color: EG.sub),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: S.x3),
                      ClipRRect(
                        borderRadius: R.rPill,
                        child: Container(
                          height: S.x2,
                          color: EG.track,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: measuring
                                ? state.progress.clamp(0, 100) / 100
                                : 0,
                            child: Container(
                              color: contactLost ? EG.warn : EG.purple,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: S.x4),
                      Text(
                        status,
                        style: EG.rowText.copyWith(
                          color: EG.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (phase == EcgCapturePhase.waiting) ...[
                        const SizedBox(height: S.x2),
                        Text(
                          l.ecgInstruction,
                          style: EG.cardSub.copyWith(color: EG.sub),
                        ),
                      ],
                    ],
                  ),
                ),
                const Spacer(flex: 3),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────── after ─────────────────────────────

class _Ended extends StatelessWidget {
  final EcgCaptureState state;
  final EcgCapturePhase phase;
  final VoidCallback onClose, onAgain, onRetry;
  final ValueChanged<String> onView;
  const _Ended({
    required this.state,
    required this.phase,
    required this.onClose,
    required this.onAgain,
    required this.onRetry,
    required this.onView,
  });

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c)!;
    final reason = state.reason ?? '';
    final (tone, title, body) = switch (phase) {
      EcgCapturePhase.completed => (EcgTone.ok, l.ecgCompleted, l.ecgNotDiagnosis),
      EcgCapturePhase.unreadable => (
        EcgTone.warn,
        l.ecgUnreadableTitle,
        l.ecgExplainUnreadable,
      ),
      EcgCapturePhase.inconclusiveRetry => (
        EcgTone.none,
        l.ecgInconclusiveTitle,
        l.ecgInconclusiveRetryHint,
      ),
      EcgCapturePhase.cancelled => (EcgTone.none, l.ecgCancelledTitle, ''),
      EcgCapturePhase.busy => (
        EcgTone.none,
        l.ecgBusy,
        switch (reason) {
          'workout' => l.ecgBusyBody(l.ecgBusyWorkout),
          'breathing' => l.ecgBusyBody(l.ecgBusyBreathing),
          _ => '',
        },
      ),
      EcgCapturePhase.disconnected => (EcgTone.none, l.ecgNeedsBand, ''),
      EcgCapturePhase.incompatible => (EcgTone.none, l.ecgNotMgBand, ''),
      _ => (
        EcgTone.warn,
        l.ecgFailedTitle,
        switch (reason) {
          'disconnected' => l.ecgFailedDisconnected,
          'timeout' => l.ecgFailedTimeout,
          _ => l.ecgFailedGeneric(reason),
        },
      ),
    };
    final mask = LabradorUnreadableMask(state.unreadableMask);
    final reasons = phase == EcgCapturePhase.unreadable
        ? [
            if (mask.lowAmplitude) l.ecgReasonLowAmplitude,
            if (mask.significantNoise) l.ecgReasonNoise,
            if (mask.unstableSignal) l.ecgReasonUnstable,
            if (mask.notEnoughData) l.ecgReasonNotEnoughData,
          ]
        : const <String>[];
    final done = phase == EcgCapturePhase.completed;
    final retry = phase == EcgCapturePhase.inconclusiveRetry;
    final blocked =
        phase == EcgCapturePhase.busy ||
        phase == EcgCapturePhase.disconnected ||
        phase == EcgCapturePhase.incompatible;
    return EcgPage(
      child: Column(
        children: [
          EcgHeader(l.ecgHeartScreener, close: true, onBack: onClose),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x6, S.x10, S.x6, S.x4),
              children: [
                Center(child: EcgTile(tone, size: S.x12 + S.x4)),
                const SizedBox(height: S.x5),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: EG.heading.copyWith(color: EG.ink),
                ),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: S.x3),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: EG.bodyText.copyWith(color: EG.body),
                  ),
                ],
                if (reasons.isNotEmpty) ...[
                  const SizedBox(height: S.x5),
                  Container(
                    padding: const EdgeInsets.all(S.x4),
                    decoration: const BoxDecoration(
                      color: EG.card,
                      borderRadius: R.rXl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.ecgReasonsTitle.toUpperCase(),
                          style: EG.kicker.copyWith(color: EG.sub),
                        ),
                        const SizedBox(height: S.x3),
                        for (final r in reasons)
                          Padding(
                            padding: const EdgeInsets.only(bottom: S.x2),
                            child: Text(
                              r,
                              style: EG.rowText.copyWith(color: EG.ink),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (state.cleanupIncomplete) ...[
                  const SizedBox(height: S.x5),
                  Text(
                    l.ecgCleanupIncomplete,
                    textAlign: TextAlign.center,
                    style: EG.note.copyWith(color: EG.sub),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              S.x4,
              S.x2,
              S.x4,
              S.x4 + MediaQuery.viewPaddingOf(c).bottom,
            ),
            child: Column(
              children: [
                if (done && state.readingId != null)
                  BigButton(l.ecgViewReading, onTap: () => onView(state.readingId!))
                else if (retry)
                  BigButton(l.ecgTryOnceMore, onTap: onRetry)
                else if (!blocked)
                  BigButton(l.ecgTryAgain, onTap: onAgain),
                if (!blocked || done) const SizedBox(height: S.x3),
                BigButton(
                  done ? l.ecgDone : l.ecgClose,
                  outline: true,
                  onTap: onClose,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
