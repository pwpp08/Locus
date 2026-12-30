// Install an image you supply yourself. Reached from the More settings page
// only when the build opted in (`kFirmwareFlashEnabled`), WHOOP 5 only.
//
// Ported from OpenStrap/edge upstream (`add opt-in image update flow for whoop
// 5`) and reskinned to our ui2 kit. English-only on purpose: a dev-gated,
// at-your-own-risk screen carries no store copy, so it needs no ARB keys.
import 'dart:io' show File;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ble/firmware_flash.dart';
import '../../state/app_state.dart';
import '../ui2.dart';

const _warning =
    'Installing an image you supply yourself can permanently damage your '
    'strap, void its warranty and stop it working. It cannot be undone from '
    'this app. OpenStrap does not provide, review or endorse any image, and '
    'OpenStrap and its contributors accept no responsibility or liability for '
    'any loss or damage. You do this entirely at your own risk.';

const _commitUnknown =
    'The commit was sent but the strap did not answer. It may or may not '
    'have been applied. Do not try again. Check the strap\'s firmware '
    'version after it restarts.';

enum _PickProblem { tooLarge, unreadable, badImage }

class FirmwareFlashScreen extends StatefulWidget {
  const FirmwareFlashScreen({super.key});
  @override
  State<FirmwareFlashScreen> createState() => _FirmwareFlashScreenState();
}

class _FirmwareFlashScreenState extends State<FirmwareFlashScreen> {
  FirmwareFlashController? _f;
  bool _accepted = false;
  _PickProblem? _pickProblem;
  String? _pickError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _f ??= FirmwareFlashController(
        EngineFlashLink(context.read<AppState>().engine));
  }

  @override
  void dispose() {
    _f?.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    // Metadata only: the bytes are read after the size is known, so a wrong
    // pick (a video, say) is never pulled into memory.
    final r = await FilePicker.platform.pickFiles(withData: false);
    if (!mounted || r == null || r.files.isEmpty) return;
    final file = r.files.first;
    if (file.size > FirmwareFlashController.maxImageBytes) {
      setState(() => _pickProblem = _PickProblem.tooLarge);
      return;
    }
    final path = file.path;
    if (path == null) {
      setState(() => _pickProblem = _PickProblem.unreadable);
      return;
    }
    try {
      final bytes = await File(path).readAsBytes();
      if (!mounted) return;
      // Unwrap a transport .zbin and verify the image's own checksums before
      // the destructive flow can touch it, so a wrong or wrapped pick fails
      // here with a reason instead of on the strap at verify.
      final image = prepareFirmwareImage(bytes);
      setState(() {
        _pickProblem = null;
        _pickError = null;
      });
      _f!.load(file.name, image);
    } on FirmwareImageError catch (e) {
      if (mounted) {
        setState(() {
          _pickProblem = _PickProblem.badImage;
          _pickError = e.message;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _pickProblem = _PickProblem.unreadable);
    }
  }

  Future<void> _stage() async {
    final f = _f!;
    await f.stage();
    if (!mounted || f.phase != FlashPhase.verified) return;
    final sure = await confirmRemove(
      context,
      title: 'Install this image?',
      body: 'The strap has the file and verified it. Nothing is installed '
          'until you press Sure, and that cannot be undone.\n\n'
          '${f.fileName}\nsha256 ${f.sha}',
      remove: 'Sure',
      keep: 'Cancel',
    );
    if (!mounted) return;
    if (sure) {
      await f.commit();
    } else {
      f.abandon();
    }
  }

  String _blockText(FirmwareFlashController f) {
    switch (f.blocker!) {
      case FlashBlock.noImage:
        return 'Choose an image file first.';
      case FlashBlock.tooLarge:
        return 'That file is too large for an image.';
      case FlashBlock.noLink:
        return 'Connect a WHOOP 5 and wait for any sync to finish.';
      case FlashBlock.batteryUnknown:
        return 'Battery level unknown. Wait for it to be read.';
      case FlashBlock.batteryLow:
        final pct = (f.batteryNow ?? 0).round();
        final min = FirmwareFlashController.minBatteryPct.round();
        return 'Battery is $pct%. Charge to at least $min% first.';
    }
  }

  String _failureText(FirmwareFlashController f) {
    switch (f.failure!) {
      case FlashFailure.takeover:
        return 'Could not take over the connection.';
      case FlashFailure.start:
        return 'The strap did not accept the start of the update.';
      case FlashFailure.data:
        return 'The strap rejected data at byte ${f.failureOffset}. '
            'Nothing was committed.';
      case FlashFailure.verify:
        return 'The strap did not verify the image. Nothing was committed.';
      case FlashFailure.cancelled:
        return 'Cancelled. Nothing was committed.';
      case FlashFailure.commitRejected:
        return 'The strap did not accept the commit.';
      case FlashFailure.commitUnknown:
        return _commitUnknown;
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final f = _f!;
    // Connection, sync and battery state gate the Send button; the controller
    // does not hear about those, the app state does.
    c.watch<AppState>();
    return FlatScaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar('Install an image'),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: f,
              builder: (c, _) => ListView(
                padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
                children: [
                  Surface(
                    child: Text(_warning,
                        style: F.body.copyWith(color: p.ink2, height: 1.4)),
                  ),
                  const SizedBox(height: S.x4),
                  if (!_accepted)
                    BigButton('I understand and accept the risk',
                        color: C.danger,
                        onTap: () => setState(() => _accepted = true))
                  else
                    ..._body(c, f, p),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }

  List<Widget> _body(BuildContext c, FirmwareFlashController f, P p) {
    final done = f.phase == FlashPhase.committed;
    return [
      if (f.fileName != null)
        Surface(
          child: Text(
            '${f.fileName}\n${f.imageBytes} bytes\nsha256 ${f.sha}',
            style: F.cap.copyWith(color: p.ink2, height: 1.5),
          ),
        ),
      const SizedBox(height: S.x3),
      if (!f.busy && !f.settled)
        BigButton(
            f.fileName == null ? 'Choose image file' : 'Choose another',
            soft: true,
            onTap: _pick),
      if (_pickProblem != null) ...[
        const SizedBox(height: S.x2),
        Text(
            switch (_pickProblem!) {
              _PickProblem.tooLarge => 'That file is too large for an image.',
              _PickProblem.badImage =>
                _pickError ?? 'That file is not a usable image.',
              _PickProblem.unreadable => 'That file could not be read.',
            },
            style: F.cap.copyWith(color: C.danger)),
      ],
      const SizedBox(height: S.x3),
      if (f.phase == FlashPhase.idle || f.phase == FlashPhase.failed) ...[
        if (f.blocker != null)
          Text(_blockText(f), style: F.cap.copyWith(color: p.ink2)),
        const SizedBox(height: S.x3),
        BigButton('Send to strap',
            icon: LucideIcons.upload,
            color: C.danger,
            onTap: f.blocker == null ? _stage : null),
      ],
      if (f.phase == FlashPhase.staging) ...[
        LinearProgressIndicator(value: f.progress),
        const SizedBox(height: S.x2),
        Text(
            '${f.chunksDone} of ${f.chunksTotal} blocks sent. '
            'Keep the app open and the strap close.',
            style: F.cap.copyWith(color: p.ink2)),
        const SizedBox(height: S.x3),
        BigButton('Stop', soft: true, onTap: f.cancel),
      ],
      if (f.phase == FlashPhase.committing)
        Text('Sending the commit…', style: F.cap.copyWith(color: p.ink2)),
      if (done)
        Text(
            'The strap accepted the image. That does not confirm it is '
            'running. Check the strap\'s firmware version after it restarts.',
            style: F.body.copyWith(color: p.ink2, height: 1.4)),
      if (f.unresolved) ...[
        const SizedBox(height: S.x3),
        BigButton('I checked the firmware version. Allow another install.',
            soft: true, onTap: f.acknowledgeUnresolved),
      ],
      if (f.failure != null) ...[
        const SizedBox(height: S.x3),
        Text(_failureText(f),
            style: F.cap.copyWith(
                color: f.phase == FlashPhase.commitUnknown ? p.ink : C.danger,
                height: 1.4)),
      ],
    ];
  }
}
