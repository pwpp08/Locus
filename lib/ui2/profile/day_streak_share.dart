// The "Share your streak" sheet: a preview card (flame, count, start date), a
// switch that takes the warm glow off it, and four ways out: copy a line,
// save the picture, send it in a message, or open the system share sheet.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:share_plus/share_plus.dart';

import '../../compute/day_streak.dart';
import '../activity/share.dart' show shareOrigin;
import '../ui2.dart';
import 'day_streak_screen.dart' show streakDateLabel;
import 'streak_flame.dart';

/// Opens the share sheet for [streak].
Future<void> showDayStreakShare(BuildContext context, DayStreak streak) {
  final top = MediaQuery.paddingOf(context).top;
  return AppSheet.open<void>(
    context,
    scroll: true,
    builder: (_) => _ShareSheet(streak: streak, top: top),
  );
}

String _line(DayStreak s) =>
    'I am on a ${s.current}-day streak: my band has been on every day '
    'since ${s.started == null ? 'today' : streakDateLabel(s.started!)}.';

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.streak, required this.top});

  final DayStreak streak;

  /// The status bar's height, which the sheet stops short of.
  final double top;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  final _card = GlobalKey();
  bool _plain = false;
  bool _toast = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _showCopied() {
    _timer?.cancel();
    setState(() => _toast = true);
    _timer = Timer(Motion.copied, () {
      if (mounted) setState(() => _toast = false);
    });
  }

  Future<Uint8List?> _png() async {
    final box = _card.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return null;
    final image = await box.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _line(widget.streak)));
    if (mounted) _showCopied();
  }

  Future<void> _download() async {
    final bytes = await _png();
    if (bytes == null) return;
    try {
      await FilePicker.platform.saveFile(
        dialogTitle: 'Save your streak',
        fileName: 'day-streak.png',
        type: FileType.image,
        bytes: bytes,
      );
    } catch (_) {
      if (mounted) await _send(bytes, withText: false);
    }
  }

  Future<void> _send(Uint8List? bytes, {required bool withText}) async {
    final origin = shareOrigin(context);
    final data = bytes ?? await _png();
    if (data == null) return;
    try {
      await Share.shareXFiles(
        [XFile.fromData(data, mimeType: 'image/png', name: 'day-streak.png')],
        text: withText ? _line(widget.streak) : null,
        sharePositionOrigin: origin,
      );
    } catch (_) {
      // No share target: nothing more to offer.
    }
  }

  @override
  Widget build(BuildContext c) {
    final bottom = MediaQuery.paddingOf(c).bottom;
    final room = MediaQuery.sizeOf(c).height - widget.top - S.x10;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, bottom + S.x8),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: room - S.x4 - S.x8 - bottom),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: SK.grabW,
              height: S.x1 + S.hair,
              decoration: const BoxDecoration(
                color: DC.grab,
                borderRadius: R.rPill,
              ),
            ),
          ),
          const SizedBox(height: S.x8),
          Semantics(
            header: true,
            child: Text('Share your streak',
                style: SK.sheetTitle.copyWith(color: SK.ink)),
          ),
          const SizedBox(height: S.x4 + S.x2),
          Center(
            child: RepaintBoundary(
              key: _card,
              child: _PreviewCard(streak: widget.streak, plain: _plain),
            ),
          ),
          const SizedBox(height: S.x2),
          Stack(
            alignment: Alignment.center,
            children: [
              Row(
                children: [
                  AppSwitch(
                    _plain,
                    (v) => setState(() => _plain = v),
                    semanticLabel: 'Remove background from image',
                  ),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Text(
                      'Remove background from image',
                      style: SK.toggleLabel.copyWith(color: SK.ink),
                    ),
                  ),
                ],
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _toast ? 1 : 0,
                    duration: motion(c, Motion.base),
                    child: const Center(child: _Toast()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x6),
          Row(
            children: [
              Text('SHARE VIA', style: SK.via.copyWith(color: SK.label)),
              const SizedBox(width: S.x3),
              const Expanded(
                child: Divider(
                  height: S.hair,
                  thickness: S.hair,
                  color: SK.rule,
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x5),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: S.x4,
              children: [
                _Way(LucideIcons.copy, 'Copy', onTap: _copy),
                _Way(LucideIcons.download, 'Download', onTap: _download),
                _Way(
                  LucideIcons.send,
                  'Message',
                  onTap: () => _send(null, withText: true),
                ),
                _Way(
                  LucideIcons.share,
                  'More',
                  dark: true,
                  onTap: () => _send(null, withText: false),
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _Toast extends StatelessWidget {
  const _Toast();

  @override
  Widget build(BuildContext c) => Container(
    constraints: const BoxConstraints(minHeight: SK.toastH),
    padding: const EdgeInsets.symmetric(horizontal: S.x5, vertical: S.x2),
    decoration: const BoxDecoration(color: SK.toast, borderRadius: R.rLg),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(LucideIcons.check, size: I.md, color: SK.check),
        const SizedBox(width: S.x3),
        Text('Copied', style: SK.toastText.copyWith(color: SK.ink)),
      ],
    ),
  );
}

class _Way extends StatelessWidget {
  const _Way(this.icon, this.label, {required this.onTap, this.dark = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool dark;

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: label,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: SK.tileSide,
          height: SK.tileSide,
          decoration: BoxDecoration(
            color: dark ? SK.tileDark : SK.tile,
            borderRadius: BorderRadius.circular(SK.tileR),
          ),
          child: Icon(
            icon,
            size: I.md,
            color: dark ? SK.tileDarkInk : SK.tileInk,
          ),
        ),
        const SizedBox(height: S.x3),
        Text(label, style: SK.tileLabel.copyWith(color: SK.ink)),
      ],
    ),
  );
}

/// What goes out: the flame, the count, and when it started.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.streak, required this.plain});

  final DayStreak streak;
  final bool plain;

  @override
  Widget build(BuildContext c) {
    final tier = FlameTier.of(streak.current);
    final h = SK.shareFlameH;
    return Container(
      width: SK.sheetCardW,
      height: SK.sheetCardH,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: plain ? SK.cardFlat : null,
        borderRadius: BorderRadius.circular(SK.sheetCardR),
        gradient: plain
            ? null
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  SK.warmTop,
                  SK.warmMid,
                  SK.warmLow,
                  SK.warmFade,
                  SK.ground,
                ],
                stops: [0, .21, .31, .5, .72],
              ),
      ),
      child: MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.noScaling),
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: SK.shareFlameTop,
              child: SizedBox(
                height: h,
                width: h,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  clipBehavior: Clip.none,
                  children: [
                    CustomPaint(
                      size: Size(h * tier.aspect, h),
                      painter: FlamePainter(
                        tier: tier,
                        lit: streak.current > 0,
                        glow: true,
                      ),
                    ),
                    Positioned(
                      bottom: -S.x2,
                      child: Text(
                        '${streak.current}',
                        style: SK.shareNum.copyWith(
                          color: SK.ink,
                          shadows: const [
                            Shadow(color: SK.shadow, blurRadius: S.x2),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: SK.shareTitleTop,
              child: Text('Day Streak',
                  style: SK.shareTitle.copyWith(color: SK.ink)),
            ),
            Positioned(
              top: SK.shareDateTop,
              child: Text(
                streak.started == null ? '-' : streakDateLabel(streak.started!),
                style: SK.shareDate.copyWith(color: SK.ink),
              ),
            ),
            Positioned(
              top: SK.shareSubTop,
              child: Text('Streak started',
                  style: SK.shareSub.copyWith(color: SK.label)),
            ),
          ],
        ),
      ),
    );
  }
}
