// update_dialog.dart — the sheet that offers a new build and installs it.
//
// "Update now" downloads the APK inside the app and opens Android's installer;
// the phone asks for its usual confirmation, and the new build deletes the
// download when it starts. Where that cannot work (the install permission
// refused, no network) the sheet says why and offers the browser instead.
//
// It is a dial-screen sheet: the slate gradient, the grab bar, the title in
// a download icon well, the title, a panel with the installed and new versions,
// the release notes, then "Maybe later" and a filled Update button.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../updater/update_service.dart';
import '../grammar.dart';
import '../lucide.dart';
import '../screens/dial_parts.dart' show dialCard, kDialMargin, kDialPad;
import '../theme.dart';

class UpdateDialog extends StatefulWidget {
  final ReleaseInfo release;

  const UpdateDialog({super.key, required this.release});

  static Future<void> show(BuildContext context,
          {required ReleaseInfo release}) =>
      AppSheet.open<void>(
        context,
        scroll: true,
        bare: true,
        builder: (_) => UpdateDialog(release: release),
      );

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  StreamSubscription<UpdateProgress>? _sub;
  UpdateProgress? _progress;

  bool get _busy => _progress != null && _progress!.phase != 'error';

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _start() {
    _sub?.cancel();
    setState(() => _progress = const UpdateProgress('downloading'));
    _sub = UpdateService.instance.install(widget.release).listen((e) {
      if (mounted) setState(() => _progress = e);
    });
  }

  void _later(BuildContext c) {
    UpdateService.instance.decline(widget.release);
    Navigator.of(c).pop();
  }

  @override
  Widget build(BuildContext c) {
    final r = widget.release;
    final svc = UpdateService.instance;
    final prog = _progress;
    final failed = prog?.phase == 'error';
    final canInstall = r.apkUrl != null;
    final notes = r.whatsNew;
    final size = r.formattedSize;
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .92),
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [DC.sheetTop, DC.sheetFoot],
        ),
      ),
      padding: EdgeInsets.fromLTRB(kDialMargin, S.x4 + S.half + S.hair,
          kDialMargin, S.x5 + MediaQuery.paddingOf(c).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: S.x16 + S.x2,
              height: S.x1 + S.hair,
              decoration:
                  const BoxDecoration(color: DC.grab, borderRadius: R.rPill),
            ),
          ),
          const SizedBox(height: S.x5),
          Center(
            child: Container(
              width: S.x16,
              height: S.x16,
              decoration:
                  const BoxDecoration(color: DC.track, shape: BoxShape.circle),
              child:
                  const Icon(LucideIcons.download, size: S.x6, color: DC.ink),
            ),
          ),
          const SizedBox(height: S.x4),
          Semantics(
            header: true,
            child: Text('New update available',
                textAlign: TextAlign.center,
                style: F.dHead.copyWith(color: DC.ink)),
          ),
          const SizedBox(height: S.x2),
          Text(
              size.isEmpty
                  ? 'A new version of the app is ready.'
                  : 'A new version of the app is ready ($size).',
              textAlign: TextAlign.center,
              style: F.dText.copyWith(color: DC.ink2)),
          const SizedBox(height: S.x5),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: kDialPad, vertical: S.x4),
                    decoration: dialCard(),
                    child: Row(children: [
                      Expanded(
                          child: _Version('Current version',
                              svc.currentBuild.isEmpty ? '--' : svc.currentBuild)),
                      const Icon(LucideIcons.arrowRight,
                          size: S.x5, color: DC.ink2),
                      Expanded(child: _Version('New version', r.label)),
                    ]),
                  ),
                  if (notes.isNotEmpty && !_busy) ...[
                    const SizedBox(height: S.x5),
                    Text('Release notes',
                        style: F.dText.copyWith(
                            color: DC.ink, fontWeight: FontWeight.w600)),
                    const SizedBox(height: S.x3),
                    Container(
                      padding: const EdgeInsets.all(kDialPad),
                      decoration: dialCard(DC.well),
                      child: Text(notes,
                          style:
                              F.dText.copyWith(color: DC.body, height: 1.45)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: S.x5),
          if (_busy) ...[
            _Bar(
                value: prog!.phase == 'installing' ? 1 : prog.percent / 100),
            const SizedBox(height: S.x3),
            Text(
              prog.phase == 'installing'
                  ? 'Opening the installer'
                  : 'Downloading ${prog.percent}%',
              textAlign: TextAlign.center,
              style: F.dText.copyWith(color: DC.ink2),
            ),
          ] else ...[
            if (failed) ...[
              Text(prog!.message ?? 'The update did not install.',
                  textAlign: TextAlign.center,
                  style: F.dText.copyWith(color: C.strainDown, height: 1.4)),
              const SizedBox(height: S.x4),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (failed || !canInstall)
                  _TextAction('Open in browser', onTap: () {
                    UpdateService.startDownload(r);
                    Navigator.of(c).pop();
                  }),
                _TextAction('Maybe later', onTap: () => _later(c)),
                if (canInstall) ...[
                  const SizedBox(width: S.x2),
                  _FilledAction(failed ? 'Try again' : 'Update',
                      onTap: _start),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One side of the version panel: a small caption over the version, centred.
class _Version extends StatelessWidget {
  final String label, value;
  const _Version(this.label, this.value);

  @override
  Widget build(BuildContext c) => Column(children: [
        Text(label, style: F.dText.copyWith(color: DC.ink2)),
        const SizedBox(height: S.x1),
        Text(value,
            textAlign: TextAlign.center,
            style: F.dBody.copyWith(
                color: DC.ink, fontWeight: FontWeight.w700)),
      ]);
}

class _TextAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _TextAction(this.label, {required this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: S.x12),
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          alignment: Alignment.center,
          child: Text(label,
              style: F.dText
                  .copyWith(color: DC.ink, fontWeight: FontWeight.w600)),
        ),
      );
}

class _FilledAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _FilledAction(this.label, {required this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: S.x12),
          padding: const EdgeInsets.symmetric(horizontal: S.x6),
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: DC.ink, borderRadius: R.rButton),
          child: Text(label,
              style: F.dText
                  .copyWith(color: DC.well, fontWeight: FontWeight.w700)),
        ),
      );
}

/// The download's progress: a wavy line that drifts along the part done, in
/// the strain blue, then a straight track for what remains.
class _Bar extends StatefulWidget {
  final double value;
  const _Bar({required this.value});

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Motion.ecgPulse);
  bool _started = false;

  @override
  void initState() {
    super.initState();
    // The phase is looped by hand (no `.repeat`): each cycle restarts the next.
    _c.addStatusListener((st) {
      if (st == AnimationStatus.completed && mounted) _c.forward(from: 0);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion: the line stays still.
    if (!_started && Motion.enabled(context)) {
      _started = true;
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    return super.dispose();
  }

  @override
  Widget build(BuildContext c) => SizedBox(
        height: S.x4,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _WavePainter(
              value: widget.value.clamp(0.0, 1.0),
              phase: _c.value,
              done: C.dialStrain,
              track: DC.track,
            ),
          ),
        ),
      );
}

class _WavePainter extends CustomPainter {
  final double value, phase;
  final Color done, track;
  _WavePainter(
      {required this.value,
      required this.phase,
      required this.done,
      required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.0, amp = 3.5, wave = 22.0;
    final y = size.height / 2;
    final w = size.width * value;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    if (w < size.width) {
      canvas.drawLine(Offset(w, y), Offset(size.width, y), line..color = track);
    }
    if (w <= 0) return;
    final path = Path();
    for (var x = 0.0; x <= w; x += 1) {
      // The wave flattens into the track end so the two meet on one level.
      final fade = ((w - x) / wave).clamp(0.0, 1.0);
      final yy = y +
          amp * fade * math.sin((x / wave - phase) * 2 * math.pi);
      x == 0 ? path.moveTo(x, yy) : path.lineTo(x, yy);
    }
    canvas.drawPath(path, line..color = done);
  }

  @override
  bool shouldRepaint(_WavePainter o) => o.value != value || o.phase != phase;
}
