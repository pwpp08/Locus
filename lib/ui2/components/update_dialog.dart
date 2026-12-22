// update_dialog.dart — the sheet that offers a new build and installs it.
//
// "Update now" downloads the APK inside the app and opens Android's installer;
// the phone asks for its usual confirmation, and the new build deletes the
// download when it starts. Where that cannot work (the install permission
// refused, no network) the sheet says why and offers the browser instead.
//
// On an iPhone "Update" opens the build in AltStore or SideStore, or the
// browser when neither is there.
//
// It is a dial-screen sheet: the slate gradient, the grab bar, the title in
// a download icon well, the title, a panel with the installed and new versions,
// the release notes, then "Maybe later" and a filled Update button.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../updater/update_service.dart';
import '../grammar.dart';
import '../lucide.dart';
import '../sheet_parts.dart';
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
    if (Platform.isIOS) {
      UpdateService.startDownload(widget.release);
      Navigator.of(context).pop();
      return;
    }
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
      decoration: sheetGround,
      padding: EdgeInsets.fromLTRB(kDialMargin, S.x4 + S.half + S.hair,
          kDialMargin, S.x5 + MediaQuery.paddingOf(c).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: const SheetHandle(),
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
                      padding: const EdgeInsets.fromLTRB(
                          kDialPad, kDialPad + S.x1, kDialPad, kDialPad + S.x1),
                      decoration: dialCard(DC.well),
                      child: ReleaseNotesView(notes),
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


/// Release notes as the sheet lays them out: the headline, then one item per
/// change. Read from the commit message the build was made from.
typedef ReleaseNotes = ({String? title, List<String> items});

final _emoji = RegExp(
  r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}'
  r'\u{2300}-\u{23FF}\u{FE0E}\u{FE0F}\u{200D}\u{20E3}]',
  unicode: true,
);
final _itemMark = RegExp(r'^\s*(?:\d+[.)]|[-*•])\s+');

/// Splits [notes] into a headline and items. Numbered or bulleted lines each
/// start an item, a plain line after an item carries on that item, and
/// emoji are dropped wherever they are. A first line that is not an item is
/// the headline.
ReleaseNotes parseReleaseNotes(String notes) {
  String? title;
  final items = <String>[];
  var inItems = false;
  for (final raw in notes.split('\n')) {
    final line = raw.replaceAll(_emoji, '').replaceAll(RegExp(r'\s{2,}'), ' ');
    if (line.trim().isEmpty) continue;
    if (_itemMark.hasMatch(line)) {
      items.add(line.replaceFirst(_itemMark, '').trim());
      inItems = true;
    } else if (!inItems && title == null && items.isEmpty) {
      title = line.trim();
    } else if (inItems) {
      items[items.length - 1] = '${items.last} ${line.trim()}';
    } else {
      items.add(line.trim());
    }
  }
  return (title: title, items: items);
}

/// One item's text in spans: `**bold**` where the notes mark it, and
/// otherwise the lead phrase before a colon (a short one, up to six words)
/// in bold as the item's keyword.
List<TextSpan> releaseItemSpans(String item, TextStyle bold) {
  if (item.contains('**')) {
    final parts = item.split('**');
    return [
      for (var i = 0; i < parts.length; i++)
        if (parts[i].isNotEmpty)
          TextSpan(text: parts[i], style: i.isOdd ? bold : null),
    ];
  }
  final colon = item.indexOf(': ');
  if (colon > 0) {
    final lead = item.substring(0, colon + 1);
    if (lead.split(' ').length <= 6) {
      return [
        TextSpan(text: lead, style: bold),
        TextSpan(text: item.substring(colon + 1)),
      ];
    }
  }
  return [TextSpan(text: item)];
}

class ReleaseNotesView extends StatelessWidget {
  final String notes;
  const ReleaseNotesView(this.notes, {super.key});

  @override
  Widget build(BuildContext c) {
    final n = parseReleaseNotes(notes);
    final text = F.dText.copyWith(color: DC.body, height: 1.5);
    final bold = text.copyWith(color: DC.ink, fontWeight: FontWeight.w700);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (n.title != null) ...[
          Text(
            n.title!,
            style: F.dTextHead.copyWith(color: DC.ink),
          ),
          if (n.items.isNotEmpty) const SizedBox(height: S.x4),
        ],
        for (var i = 0; i < n.items.length; i++) ...[
          if (i > 0) const SizedBox(height: S.x4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The dot sits on the first line's middle.
              Padding(
                padding: EdgeInsets.only(
                  top: (text.fontSize ?? 15) * (text.height ?? 1.5) / 2 - 4,
                  right: S.x3,
                ),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: DC.ink,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: text,
                    children: releaseItemSpans(n.items[i], bold),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
