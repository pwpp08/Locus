// The nutrition tab's own camera: a tall sheet with a live preview with one shutter
// and four modes, so logging food never hands the phone to the system camera.
//
//   Scan food   a still of the plate (a product barcode in the picture is
//               still recognised and answered as a barcode)
//   Barcode     live scanning, answers the moment a code is read
//   Food label  a still of a nutrition label, for the AI to read
//   Gallery     a picture that is already on the phone
//
// Nothing is kept. A still is read on the device, shrunk, and its file is
// deleted; only a photo that goes to the AI leaves the page, as bytes.

import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../scan/barcode_reader.dart';
import '../../state/prefs.dart';
import '../ui2.dart';

/// The formats printed on packaged food. `all` would also read QR codes,
/// which are not products, and reading one would send whatever a stranger's
/// sticker says to a food database.
const kProductFormats = [
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.dataBar,
  BarcodeFormat.dataBarExpanded,
];

/// The camera's four modes, in chip order. [gallery] is an action more than a
/// mode: choosing it opens the picker and the camera stays where it was.
enum FoodCameraMode { food, barcode, label, gallery }

/// What the camera saw.
enum FoodShotKind { barcode, photo }

class FoodShot {
  const FoodShot.barcode(String this.code)
      : kind = FoodShotKind.barcode,
        photo = null,
        label = false;

  /// [label] is true for a photo of a nutrition label (the AI reads the
  /// numbers off it) rather than of a plate.
  const FoodShot.photo(Uint8List this.photo, {this.label = false})
      : kind = FoodShotKind.photo,
        code = null;

  final FoodShotKind kind;
  final String? code;
  final Uint8List? photo;
  final bool label;
}

/// The longest side a photo keeps before it is sent anywhere, and the JPEG
/// quality.
const kFoodPhotoEdge = 1024;
const kFoodPhotoQuality = 80;

/// A camera still (several MB, rotated by EXIF) as a small upright JPEG. Pure
/// and top-level so it can run in an isolate.
Uint8List shrinkPhoto(Uint8List bytes) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return bytes;
  }
  if (decoded == null) return bytes;
  var im = img.bakeOrientation(decoded);
  final long = im.width > im.height ? im.width : im.height;
  if (long > kFoodPhotoEdge) {
    im = im.width >= im.height
        ? img.copyResize(im, width: kFoodPhotoEdge)
        : img.copyResize(im, height: kFoodPhotoEdge);
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: kFoodPhotoQuality));
}

/// The cameras the device has. A seam so a test can answer "none".
@visibleForTesting
Future<List<CameraDescription>> Function() foodCameraList = availableCameras;

/// A stand-in for the live picture, so a test (which has no camera) can see the
/// whole sheet. When set the camera counts as ready and nothing is opened.
@visibleForTesting
Widget? foodCameraStub;

/// Prefs keys: the tips pager and the two mode intros are shown once each.
const kCamTipsSeen = 'food_cam_tips_seen';
const kCamBarcodeSeen = 'food_cam_barcode_seen';
const kCamLabelSeen = 'food_cam_label_seen';

/// Opens the camera as a tall sheet that rises over the page (the page stays
/// visible, dimmed, above it). Resolves what it saw, or null when it was
/// closed. [initial] is the mode it opens in; [FoodCameraMode.gallery] opens
/// the picker straight away.
Future<FoodShot?> openFoodCamera(
  BuildContext c, {
  FoodCameraMode initial = FoodCameraMode.food,
}) {
  final d = motion(c, Motion.slow);
  return Navigator.of(c).push<FoodShot>(PageRouteBuilder<FoodShot>(
    opaque: false,
    barrierColor: NC.dim,
    transitionDuration: d,
    reverseTransitionDuration: d,
    pageBuilder: (_, _, _) => _FoodCameraPage(initial: initial),
    transitionsBuilder: (_, a, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero)
          .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
      child: child,
    ),
  ));
}

class _FoodCameraPage extends StatefulWidget {
  const _FoodCameraPage({required this.initial});
  final FoodCameraMode initial;

  @override
  State<_FoodCameraPage> createState() => _FoodCameraPageState();
}

class _FoodCameraPageState extends State<_FoodCameraPage>
    with WidgetsBindingObserver {
  CameraController? _cam;
  late FoodCameraMode _mode =
      widget.initial == FoodCameraMode.gallery ? FoodCameraMode.food : widget.initial;

  /// Set when the camera could not start; [_denied] says why.
  bool _failed = false;
  bool _denied = false;
  bool _busy = false;
  bool _starting = false;
  bool _flash = false;
  bool _done = false;

  /// A barcode has just been read: the frame confirms before the answer goes.
  bool _hit = false;

  /// The white flash over the picture at the moment a shot is taken.
  bool _snap = false;

  /// The tips pager is up (first time, or after the ? button).
  late bool _tips = Prefs.loaded && !Prefs.getBool(kCamTipsSeen, false);

  /// The mode whose first-time intro is showing, if any.
  FoodCameraMode? _intro;

  /// 0.5 or 1.
  double _zoom = 1;
  String? _note;

  /// How far the handle has pulled the sheet down, and whether a finger is
  /// still on it (then the sheet follows without easing).
  double _pull = 0;
  bool _pulling = false;

  bool get _live => _mode == FoodCameraMode.barcode;
  bool get _ready => foodCameraStub != null || _cam != null;

  static String? _seenKey(FoodCameraMode m) => switch (m) {
        FoodCameraMode.barcode => kCamBarcodeSeen,
        FoodCameraMode.label => kCamLabelSeen,
        _ => null,
      };

  /// The mode's intro, when it has one that has not been seen.
  FoodCameraMode? _introFor(FoodCameraMode m) {
    final k = _seenKey(m);
    return k != null && Prefs.loaded && !Prefs.getBool(k, false) ? m : null;
  }

  void _gotIt() {
    final k = _seenKey(_mode);
    if (k != null) Prefs.setBool(k, true);
    setState(() => _intro = null);
  }

  void _closeTips() {
    Prefs.setBool(kCamTipsSeen, true);
    setState(() => _tips = false);
  }

  @override
  void initState() {
    super.initState();
    _intro = _introFor(_mode);
    WidgetsBinding.instance.addObserver(this);
    if (!_live) _start();
    if (widget.initial == FoodCameraMode.gallery) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _gallery();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam?.dispose();
    super.dispose();
  }

  /// A camera held while the app is in the background is a camera nobody else
  /// can open, so it is let go and taken again on return.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.inactive || s == AppLifecycleState.paused) {
      final cam = _cam;
      _cam = null;
      cam?.dispose();
      if (mounted) setState(() {});
    } else if (s == AppLifecycleState.resumed &&
        _cam == null &&
        !_failed &&
        !_live) {
      _start();
    }
  }

  /// Opens the photo camera. Coming back from the barcode scanner, its camera
  /// is still being let go for a moment, so a refused open is tried again a
  /// few times (a little later each time) before the page says it failed.
  /// A denied permission is never retried.
  Future<void> _start({bool afterScanner = false}) async {
    if (_starting || foodCameraStub != null) return;
    _starting = true;
    try {
      if (afterScanner) await Future<void>.delayed(Motion.slow);
      for (var attempt = 1;; attempt++) {
        try {
          await _open();
          return;
        } on CameraException catch (e) {
          final denied = e.code.startsWith('CameraAccessDenied') ||
              e.code == 'CameraAccessRestricted';
          if (denied || attempt >= 4 || !mounted || _live) rethrow;
          await Future<void>.delayed(Motion.slow * attempt);
          if (!mounted || _live) return;
        }
      }
    } on CameraException catch (e) {
      if (mounted && !_live) {
        setState(() {
          _failed = true;
          _denied = e.code.startsWith('CameraAccessDenied') ||
              e.code == 'CameraAccessRestricted';
        });
      }
    } catch (_) {
      if (mounted && !_live) setState(() => _failed = true);
    } finally {
      _starting = false;
    }
  }

  Future<void> _open() async {
    final cams = await foodCameraList();
    if (cams.isEmpty) throw StateError('no camera');
    final back =
        cams.where((d) => d.lensDirection == CameraLensDirection.back);
    final cam = CameraController(
      back.isNotEmpty ? back.first : cams.first,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    try {
      await cam.initialize();
    } catch (_) {
      // Let a half-opened camera go before the next try.
      await cam.dispose();
      rethrow;
    }
    // The person may have moved to the live scanner (its own camera) or
    // left while this one was starting.
    if (!mounted || _live) {
      await cam.dispose();
      return;
    }
    setState(() {
      _cam = cam;
      _zoom = 1;
    });
  }

  void _pickMode(FoodCameraMode m) {
    if (_busy) return;
    if (m == FoodCameraMode.gallery) {
      _gallery();
      return;
    }
    if (m == _mode) return;
    final wasLive = _live;
    final cam = _cam;
    setState(() {
      _mode = m;
      _intro = _introFor(m);
      _note = null;
      if (_live) {
        // mobile_scanner opens its own camera; two cannot be open at once.
        _cam = null;
        _flash = false;
      }
      // A camera that failed to open (not a refused permission) gets another
      // go on every mode change.
      if (!_live && _failed && !_denied) _failed = false;
    });
    if (_live) {
      cam?.dispose();
    } else if (_cam == null && !_failed) {
      _start(afterScanner: wasLive);
    }
  }

  Future<void> _toggleFlash() async {
    final cam = _cam;
    if (cam == null || !cam.value.isInitialized) return;
    final next = !_flash;
    try {
      await cam.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flash = next);
    } catch (_) {
      // A camera with no torch stays dark; the button just does nothing.
    }
  }

  /// 0.5x or 1x; a camera that cannot go that wide goes as wide as it can.
  Future<void> _setZoom(double z) async {
    final cam = _cam;
    if (cam == null || !cam.value.isInitialized) {
      if (foodCameraStub != null) setState(() => _zoom = z);
      return;
    }
    try {
      final lo = await cam.getMinZoomLevel();
      final hi = await cam.getMaxZoomLevel();
      await cam.setZoomLevel(z.clamp(lo, hi));
      if (mounted) setState(() => _zoom = z);
    } catch (_) {
      // No zoom on this camera; the chips just do nothing.
    }
  }

  void _finish(FoodShot shot) {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(shot);
  }

  void _close() {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop();
  }

  void _onCode(String code) {
    if (_done || _hit || _intro != null || _tips) return;
    HapticFeedback.mediumImpact();
    setState(() => _hit = true);
    Future<void>.delayed(motion(context, Motion.slow), () {
      if (mounted) _finish(FoodShot.barcode(code));
    });
  }

  Future<void> _shoot() async {
    final cam = _cam;
    if (cam == null || _busy || _intro != null || !cam.value.isInitialized) {
      return;
    }
    setState(() {
      _busy = true;
      _snap = true;
      _note = null;
    });
    HapticFeedback.lightImpact();
    Future<void>.delayed(motion(context, Motion.fast), () {
      if (mounted) setState(() => _snap = false);
    });
    try {
      final shot = await cam.takePicture();
      await _decide(shot.path, delete: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = 'That did not work. Try again.';
        });
      }
    }
  }

  Future<void> _gallery() async {
    if (_busy) return;
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (f == null || !mounted) return;
      setState(() {
        _busy = true;
        _note = null;
      });
      await _decide(f.path, delete: true, fromGallery: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = 'The gallery could not be opened.';
        });
      }
    }
  }

  /// A product barcode in a plate photo is a barcode; anything else is a
  /// photo, shrunk off the UI thread. A label photo is never read for a code:
  /// the printed code on it is not what was asked for.
  Future<void> _decide(String path,
      {bool delete = false, bool fromGallery = false}) async {
    FoodShot? out;
    final asLabel = !fromGallery && _mode == FoodCameraMode.label;
    if (!asLabel) {
      final code = await readBarcodeInImage(path, kProductFormats);
      if (code != null) out = FoodShot.barcode(code);
    }
    if (out == null) {
      final bytes = await File(path).readAsBytes();
      out = FoodShot.photo(await compute(shrinkPhoto, bytes), label: asLabel);
    }
    if (delete) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    _finish(out);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final size = MediaQuery.sizeOf(c);
    final pad = MediaQuery.paddingOf(c);
    // Tall, but the page behind still shows above it.
    final h = size.height - pad.top - S.x16 - S.x4;
    final frame = _FramePainter.rect(Size(size.width, h), _live);
    return Material(
      type: MaterialType.transparency,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: AnimatedSlide(
          offset: Offset(0, _pull / h),
          duration: _pulling ? Duration.zero : motion(c, Motion.base),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            height: h,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: R.rCamSheet,
              child: ColoredBox(
                color: NC.camGround,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(child: _preview(c, p)),
                    if (_intro != null)
                      const Positioned.fill(
                          child: ColoredBox(color: NC.introScrim)),
                    if (!_failed && !_tips)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: AnimatedScale(
                            scale: _hit ? 1.05 : 1,
                            alignment: const Alignment(
                                0, _FramePainter.centreY * 2 - 1),
                            duration: motion(c, Motion.base),
                            curve: Curves.easeOutBack,
                            child: CustomPaint(
                              painter: _FramePainter(wide: _live, hit: _hit),
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: _snap ? .85 : 0,
                          duration: motion(c, Motion.fast),
                          child: const ColoredBox(color: NC.shutterDisc),
                        ),
                      ),
                    ),
                    if (!_tips) ...[
                      if (_live && !_failed && _intro == null)
                        Positioned(
                          left: S.x4,
                          right: S.x4,
                          top: frame.top - S.x8,
                          child: Text('Scan a barcode',
                              textAlign: TextAlign.center,
                              style: F.cap.copyWith(
                                  color: p.ink, fontWeight: FontWeight.w700)),
                        ),
                      Positioned(
                        left: S.x4,
                        right: S.x4,
                        top: S.x16,
                        bottom: pad.bottom + S.x4,
                        child: Column(
                          children: [
                            // The first-time intro lives above the controls,
                            // so big text scrolls it instead of crossing them.
                            Expanded(
                              child: _intro == null
                                  ? const SizedBox.shrink()
                                  : LayoutBuilder(
                                      builder: (ctx, box) {
                                        final want = (_intro ==
                                                    FoodCameraMode.barcode
                                                ? frame.bottom + S.x6
                                                : frame.top + S.x4) -
                                            S.x16;
                                        return SingleChildScrollView(
                                          padding: EdgeInsets.only(
                                              left: S.x2,
                                              right: S.x2,
                                              top: want.clamp(0.0,
                                                  box.maxHeight - S.x16 * 2)),
                                          child: _Intro(_intro!,
                                              onGotIt: _gotIt),
                                        );
                                      },
                                    ),
                            ),
                            _controls(c, p),
                          ],
                        ),
                      ),
                    ],
                    if (_tips)
                      Positioned.fill(child: _Tips(onDone: _closeTips)),
                    Positioned(
                      top: S.x8,
                      left: S.x4,
                      right: S.x4,
                      child: Row(
                        children: [
                          _RoundBtn(LucideIcons.x, 'Close', _close),
                          const Spacer(),
                          if (!_tips)
                            _RoundBtn(LucideIcons.circleHelp, 'Scanning tips',
                                () => setState(() => _tips = true)),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: S.x16,
                      right: S.x16,
                      child: PullDrag(
                        onStart: () => setState(() => _pulling = true),
                        onDrag: (t) => setState(() => _pull = t < 0 ? 0 : t),
                        onRelease: (v) {
                          if (_pull > h * .25 || v > 700) {
                            setState(() => _pulling = false);
                            _close();
                          } else {
                            setState(() {
                              _pulling = false;
                              _pull = 0;
                            });
                          }
                        },
                        onTap: _close,
                        semanticLabel: 'Pull down to close',
                        child: Container(
                          width: double.infinity,
                          height: S.x8,
                          alignment: Alignment.center,
                          child: Container(
                            width: S.x10 + S.x6,
                            height: S.x1,
                            decoration: const BoxDecoration(
                                color: NC.grabber, borderRadius: R.rPill),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext c, P p) {
    final showFlash = !_live && !_failed;
    final showZoom = !_live && !_failed;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_note != null) ...[
          Text(_note!,
              textAlign: TextAlign.center,
              style: F.cap.copyWith(color: p.ink)),
          const SizedBox(height: S.x3),
        ],
        if (showZoom) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ZoomChip('.5x', selected: _zoom < 1, onTap: () => _setZoom(.5)),
              const SizedBox(width: S.x2),
              _ZoomChip('1x', selected: _zoom >= 1, onTap: () => _setZoom(1)),
            ],
          ),
          const SizedBox(height: S.x2),
        ],
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final m in const [
                FoodCameraMode.food,
                FoodCameraMode.barcode,
                FoodCameraMode.label,
              ]) ...[
                if (m != FoodCameraMode.food) const SizedBox(width: S.x2),
                Expanded(
                  child: _ModeTile(
                    _modeLabel(m),
                    _modeIcon(m),
                    selected: m == _mode,
                    onTap: () => _pickMode(m),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: S.x3),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            showFlash
                ? _RoundBtn(LucideIcons.zap, _flash ? 'Flash on' : 'Flash off',
                    _cam == null ? null : _toggleFlash,
                    lit: _flash)
                : const SizedBox(width: S.x12, height: S.x12),
            // Barcode mode reads on its own, so there is nothing to press;
            // the space stays so the row does not jump between modes.
            _live
                ? const SizedBox(width: S.x16 + S.x4, height: S.x16 + S.x4)
                : _Shutter(
                    busy: _busy,
                    onTap: !_ready || _failed || _intro != null ? null : _shoot),
            _RoundBtn(LucideIcons.image, 'Open gallery', _gallery),
          ],
        ),
      ],
    );
  }

  static String _modeLabel(FoodCameraMode m) => switch (m) {
        FoodCameraMode.food => 'Scan food',
        FoodCameraMode.barcode => 'Barcode',
        FoodCameraMode.label => 'Food label',
        FoodCameraMode.gallery => 'Gallery',
      };

  static IconData _modeIcon(FoodCameraMode m) => switch (m) {
        FoodCameraMode.food => LucideIcons.utensils,
        FoodCameraMode.barcode => LucideIcons.scanBarcode,
        FoodCameraMode.label => LucideIcons.fileText,
        FoodCameraMode.gallery => LucideIcons.image,
      };

  Widget _preview(BuildContext c, P p) {
    if (_failed) return _unavailable(c, p, denied: _denied);
    final stub = foodCameraStub;
    if (stub != null) return stub;
    if (_live) {
      return BarcodeReaderWidget(
        formats: kProductFormats,
        onDetect: _onCode,
        errorBuilder: (ctx, e) =>
            _unavailable(ctx, P.of(ctx), denied: e.permissionDenied),
      );
    }
    final cam = _cam;
    final size = cam?.value.previewSize;
    if (cam == null || size == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    // The preview reports its size sideways (landscape); the phone is upright.
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: size.height,
        height: size.width,
        child: CameraPreview(cam),
      ),
    );
  }

  /// No camera access, or no camera: plain words and the way out.
  Widget _unavailable(BuildContext c, P p, {required bool denied}) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(S.x6, S.x10, S.x6, S.x16 * 3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.cameraOff, size: I.xl, color: p.ink3),
            const SizedBox(height: S.x4),
            Text(denied ? 'No camera access' : 'The camera did not start',
                textAlign: TextAlign.center,
                style: F.t2.copyWith(color: p.ink)),
            const SizedBox(height: S.x2),
            Text(
              denied
                  ? 'Logging with the camera needs it, and this app has not '
                      'been given it. You can still pick a photo.'
                  : 'This device would not open its camera. You can still '
                      'pick a photo.',
              textAlign: TextAlign.center,
              style: F.cap.copyWith(color: p.ink3),
            ),
            const SizedBox(height: S.x5),
            BigButton('Choose from gallery',
                icon: LucideIcons.image, compact: true, onTap: _gallery),
          ],
        ),
      ),
    );
  }
}

/// A round dark-glass button over the picture: close, tips, flash, gallery.
class _RoundBtn extends StatelessWidget {
  const _RoundBtn(this.icon, this.label, this.onTap, {this.lit = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool lit;

  @override
  Widget build(BuildContext c) {
    return Pressable(
      semanticLabel: label,
      onTap: onTap,
      child: Container(
        width: S.x12,
        height: S.x12,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            shape: BoxShape.circle, color: lit ? NC.chipOn : NC.camShade),
        child: Icon(icon, size: I.md, color: lit ? NC.chipOnInk : P.of(c).ink),
      ),
    );
  }
}

/// The .5x / 1x chip above the modes.
class _ZoomChip extends StatelessWidget {
  const _ZoomChip(this.label, {required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    return Pressable(
      semanticLabel: 'Zoom $label',
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x1),
        decoration: BoxDecoration(
          borderRadius: R.rPill,
          color: selected ? NC.chipOn : NC.chipOff,
        ),
        child: Text(
          label,
          maxLines: 1,
          style: F.cap.copyWith(
            color: selected ? NC.chipOnInk : P.of(c).ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// One of the three equal mode tiles: icon over label, the selected one a
/// solid light tile, the rest dark glass.
class _ModeTile extends StatelessWidget {
  const _ModeTile(this.label, this.icon,
      {required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final ink = selected ? NC.chipOnInk : P.of(c).ink;
    return Pressable(
      semanticLabel: label,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: S.x1, vertical: S.x2),
        decoration: BoxDecoration(
          borderRadius: R.rLg,
          color: selected ? NC.chipOn : NC.chipOff,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: I.md, color: ink),
            const SizedBox(height: S.x1),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: F.cap.copyWith(color: ink, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The first-time words over a dimmed preview: what the mode wants, and the
/// "Got it" that lets the shutter work.
class _Intro extends StatelessWidget {
  const _Intro(this.mode, {required this.onGotIt});
  final FoodCameraMode mode;
  final VoidCallback onGotIt;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final barcode = mode == FoodCameraMode.barcode;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!barcode) ...[
          const _LabelSketch(),
          const SizedBox(height: S.x5),
        ],
        Text(barcode ? 'Scan a barcode' : 'Scan a food label',
            textAlign: TextAlign.center, style: F.t2.copyWith(color: p.ink)),
        const SizedBox(height: S.x2),
        Text(
          barcode
              ? 'Line up the barcode inside the frame'
              : 'Reads the numbers from any nutrition label',
          textAlign: TextAlign.center,
          style: F.cap.copyWith(color: p.ink3),
        ),
        const SizedBox(height: S.x5),
        Pressable(
          semanticLabel: 'Got it',
          onTap: onGotIt,
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: S.x8, vertical: S.x3),
            decoration:
                const BoxDecoration(color: NC.chipOn, borderRadius: R.rPill),
            child: Text('Got it',
                style: F.cap.copyWith(
                    color: NC.chipOnInk, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }
}

/// A small drawing of a nutrition label: a light card with ruled lines.
class _LabelSketch extends StatelessWidget {
  const _LabelSketch();

  @override
  Widget build(BuildContext c) {
    Widget bar(double w, {double t = S.x1}) => Container(
          width: w,
          height: t,
          margin: const EdgeInsets.only(bottom: S.x1),
          color: NC.chipOnInk,
        );
    return Container(
      width: S.x16 + S.x10,
      padding: const EdgeInsets.all(S.x2),
      decoration:
          const BoxDecoration(color: NC.chipOn, borderRadius: R.rMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(S.x16, t: S.x2),
          bar(S.x16 + S.x8),
          bar(S.x16 + S.x4, t: S.x2),
          bar(S.x16 + S.x8),
          bar(S.x16),
          bar(S.x16 + S.x6),
        ],
      ),
    );
  }
}

/// The two-page tips pager: how to get a good scan, then what is most
/// accurate. Shown the first time, and again from the ? button.
class _Tips extends StatefulWidget {
  const _Tips({required this.onDone});
  final VoidCallback onDone;

  @override
  State<_Tips> createState() => _TipsState();
}

class _TipsState extends State<_Tips> {
  final _pages = PageController();
  int _i = 0;

  static const _content = [
    (
      LucideIcons.camera,
      'Get the best scan',
      [
        (LucideIcons.hand, 'Hold still'),
        (LucideIcons.sun, 'Use lots of light'),
        (LucideIcons.eye, 'Make sure every ingredient is visible'),
      ],
    ),
    (
      LucideIcons.scanBarcode,
      'For highest accuracy',
      [
        (LucideIcons.scanBarcode, 'Scan the barcode'),
        (LucideIcons.fileText, 'Or photograph the food label'),
        (LucideIcons.search, 'Or search the database'),
      ],
    ),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next(BuildContext c) {
    if (_i == _content.length - 1) {
      widget.onDone();
    } else {
      _pages.nextPage(
          duration: motion(c, Motion.base), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ColoredBox(
      color: NC.camGround,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            S.gutter, S.x16 + S.x6, S.gutter, MediaQuery.paddingOf(c).bottom + S.x4),
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) => setState(() => _i = i),
                children: [
                  for (final (icon, title, rows) in _content)
                    SingleChildScrollView(
                      child: Column(
                        children: [
                          Container(
                            height: S.x16 * 2,
                            width: double.infinity,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                                color: NC.chipOff, borderRadius: R.rXxl),
                            child:
                                Icon(icon, size: I.hero, color: p.ink3),
                          ),
                          const SizedBox(height: S.x6),
                          Text(title,
                              textAlign: TextAlign.center,
                              style: F.t2.copyWith(color: p.ink)),
                          const SizedBox(height: S.x4),
                          for (final (ri, rt) in rows)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: S.x2, horizontal: S.x4),
                              child: Row(
                                children: [
                                  Icon(ri, size: I.md, color: p.ink2),
                                  const SizedBox(width: S.x3),
                                  Expanded(
                                    child: Text(rt,
                                        style: F.body
                                            .copyWith(color: p.ink)),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _content.length; i++)
                  AnimatedContainer(
                    duration: motion(c, Motion.base),
                    margin: const EdgeInsets.all(S.x1),
                    width: S.x2,
                    height: S.x2,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _i ? NC.chipOn : NC.shutterRing,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: S.x4),
            BigButton(_i == _content.length - 1 ? 'Scan now' : 'Next',
                onTap: () => _next(c)),
          ],
        ),
      ),
    );
  }
}

/// The big shutter: a solid white disc inside a translucent grey ring with a
/// gap between. It sinks under the finger.
class _Shutter extends StatelessWidget {
  const _Shutter({required this.busy, required this.onTap});
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      semanticLabel: 'Take a picture',
      onTap: busy ? null : onTap,
      pressScale: .88,
      child: Opacity(
        opacity: onTap == null ? .4 : 1,
        child: Container(
          width: S.x16 + S.x4,
          height: S.x16 + S.x4,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: NC.shutterRing, width: S.x1),
          ),
          child: Container(
            width: S.x16,
            height: S.x16,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
                shape: BoxShape.circle, color: NC.shutterDisc),
            child: busy
                ? SizedBox.square(
                    dimension: I.md,
                    child:
                        CircularProgressIndicator(strokeWidth: 2, color: p.bg))
                : null,
          ),
        ),
      ),
    );
  }
}

/// A barcode gets one complete rounded frame with the outside dimmed; the
/// plate and the label get corner brackets only. [hit] is the confirm state.
class _FramePainter extends CustomPainter {
  const _FramePainter({required this.wide, this.hit = false});
  final bool wide;
  final bool hit;

  /// Where the frame's centre sits, as a fraction of the height.
  static const centreY = .38;

  static Rect rect(Size size, bool wide) {
    final w = size.width * .78;
    final h = wide ? w / 1.35 : w;
    return Rect.fromCenter(
        center: Offset(size.width / 2, size.height * centreY),
        width: w,
        height: h);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = _FramePainter.rect(size, wide);
    if (wide) {
      final rr = RRect.fromRectAndRadius(
          rect, const Radius.circular(R.xxl + S.x2));
      final dim = Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(rr),
      );
      canvas.drawPath(dim, Paint()..color = NC.dim);
      canvas.drawRRect(
          rr,
          Paint()
            ..color = hit ? C.optimal : NC.shutterDisc
            ..style = PaintingStyle.stroke
            ..strokeWidth = hit ? S.x1 : S.half + S.hair / 2);
      return;
    }

    final arm = S.x8;
    final r = R.xxl;
    final stroke = Paint()
      ..color = NC.grabber
      ..style = PaintingStyle.stroke
      ..strokeWidth = S.half
      ..strokeCap = StrokeCap.round;
    void corner(double x, double y, double dx, double dy) {
      // From the end of one arm, round the corner, to the end of the other.
      final path = Path()
        ..moveTo(x + dx * arm, y)
        ..lineTo(x + dx * r, y)
        ..arcToPoint(Offset(x, y + dy * r),
            radius: Radius.circular(r), clockwise: dx * dy < 0)
        ..lineTo(x, y + dy * arm);
      canvas.drawPath(path, stroke);
    }

    corner(rect.left, rect.top, 1, 1);
    corner(rect.right, rect.top, -1, 1);
    corner(rect.left, rect.bottom, 1, -1);
    corner(rect.right, rect.bottom, -1, -1);
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.wide != wide || old.hit != hit;
}
