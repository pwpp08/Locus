// The profile's sheets and the picture flow, laid out on their references: the
// gender sheet (a title, a line, option tiles, Cancel and Confirm), the "Set
// your photo" sheet (a round preview to zoom and move, Cancel and Upload) and
// the screen that says the picture is saved.
//
// Picking a picture is three steps: choose the file ([ProfilePhoto.chooseFile]),
// frame it in the sheet, and on Upload cut out what is inside the circle and
// keep that ([ProfilePhoto.saveBytes]). Nothing here reaches the network.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:image/image.dart' as img;

import '../../data/countries.dart';
import '../ui2.dart';
import 'profile.dart' show ProfilePhoto;

// ══════════════════ gender ══════════════════

/// The two answers the sheet offers and the codes the profile keeps.
const kGenders = <(String, String)>[('f', 'Woman'), ('m', 'Man')];

/// The word for a stored sex code, or '' when there is none.
String genderWord(String? code) {
  for (final (k, w) in kGenders) {
    if (k == code) return w;
  }
  return code == 'other' ? 'Other' : '';
}

/// Opens the gender sheet; the code chosen ('m' or 'f'), or null when it was
/// cancelled.
Future<String?> pickGender(BuildContext c, {String? current}) =>
    AppSheet.open<String>(c,
        bare: true,
        scroll: true,
        builder: (_) => GenderSheet(current: current));

class GenderSheet extends StatefulWidget {
  final String? current;
  const GenderSheet({super.key, this.current});

  @override
  State<GenderSheet> createState() => _GenderSheetState();
}

class _GenderSheetState extends State<GenderSheet> {
  late String? _pick = kGenders.any((g) => g.$1 == widget.current)
      ? widget.current
      : null;

  @override
  Widget build(BuildContext c) => SheetFrame(children: [
        SheetHeading('Set your gender', body: 'Your gender sets the ranges your numbers are read against.'),
        const SizedBox(height: SH.toOptions),
        for (var i = 0; i < kGenders.length; i++) ...[
          if (i > 0) const SizedBox(height: SH.optionGap),
          SheetTile(kGenders[i].$2,
              selected: _pick == kGenders[i].$1,
              onTap: () => setState(() => _pick = kGenders[i].$1)),
        ],
        const SizedBox(height: SH.toButtons),
        SheetActions(
          cancel: 'Cancel',
          go: 'Confirm',
          onCancel: () => Navigator.of(c).pop(),
          onGo: _pick == null ? null : () => Navigator.of(c).pop(_pick),
        ),
      ]);
}

// ══════════════════ country ══════════════════

/// Opens the country list; the ISO code chosen, or null when it was closed.
Future<String?> pickCountry(BuildContext c, {String? current}) =>
    AppSheet.open<String>(c,
        bare: true,
        scroll: true,
        builder: (_) => CountrySheet(current: current));

/// Every country, with a search box over it.
class CountrySheet extends StatefulWidget {
  final String? current;
  const CountrySheet({super.key, this.current});

  @override
  State<CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<CountrySheet> {
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final q = _query.text.trim().toLowerCase();
    final shown = [
      for (final k in kCountries)
        if (q.isEmpty || k.$2.toLowerCase().contains(q) || k.$1.toLowerCase() == q)
          k,
    ];
    return SheetFrame(children: [
      SheetHeading('Country'),
      const SizedBox(height: S.x4),
      Container(
        constraints: const BoxConstraints(minHeight: PF.fieldH),
        padding: const EdgeInsets.symmetric(horizontal: PF.fieldPad),
        decoration: BoxDecoration(
          color: PF.fieldFill,
          borderRadius: R.rButton,
          border: Border.all(color: PF.fieldEdge, width: PF.fieldBorder),
        ),
        child: Row(children: [
          const Icon(LucideIcons.search, size: I.md, color: PF.unit),
          const SizedBox(width: S.x3),
          Expanded(
            child: AppField(
              bare: true,
              controller: _query,
              semanticLabel: 'Search countries',
              hint: 'Search',
              textStyle: PF.fieldText,
            ),
          ),
        ]),
      ),
      const SizedBox(height: S.x3),
      SizedBox(
        height: MediaQuery.sizeOf(c).height * .42,
        child: shown.isEmpty
            ? Center(
                child: Text('No country by that name',
                    style: PF.hint.copyWith(color: SH.soft)))
            : ListView.separated(
                itemCount: shown.length,
                separatorBuilder: (_, _) => const SizedBox(height: S.x2),
                itemBuilder: (_, i) => SheetTile(shown[i].$2,
                    selected: shown[i].$1 == widget.current,
                    onTap: () => Navigator.of(c).pop(shown[i].$1)),
              ),
      ),
    ]);
  }
}

// ══════════════════ the photo ══════════════════

/// What the person does with the picture they have.
enum PhotoAct { choose, remove }

/// The first step when there is a picture already: pick another or take it
/// off.
class _PhotoChoice extends StatelessWidget {
  const _PhotoChoice();

  @override
  Widget build(BuildContext c) => SheetFrame(children: [
        SheetHeading('Your photo', body: 'Choose a new one, or take this one off.'),
        const SizedBox(height: SH.toOptions),
        SheetTile('Choose a new photo',
            selected: false,
            onTap: () => Navigator.of(c).pop(PhotoAct.choose)),
        const SizedBox(height: SH.optionGap),
        SheetTile('Remove photo',
            selected: false,
            onTap: () => Navigator.of(c).pop(PhotoAct.remove)),
        const SizedBox(height: SH.toButtons),
        SheetButton('Cancel', outline: true, onTap: () => Navigator.of(c).pop()),
      ]);
}

/// The whole flow, from a tap on the picture: another picture or none when
/// there is one already, then the file, the sheet that frames it and the saved
/// screen.
Future<void> changeProfilePhoto(BuildContext c) async {
  if (ProfilePhoto.path.value != null) {
    final act = await AppSheet.open<PhotoAct>(c,
        bare: true, scroll: true, builder: (_) => const _PhotoChoice());
    if (act == null) return;
    if (act == PhotoAct.remove) {
      await ProfilePhoto.remove();
      return;
    }
  }
  final path = await ProfilePhoto.chooseFile();
  if (path == null || !c.mounted) return;
  final bytes = await File(path).readAsBytes();
  if (!c.mounted) return;
  await framePhoto(c, bytes);
}

/// Frames [bytes] (an encoded image) in the sheet and, on Upload, keeps what
/// is inside the circle.
Future<void> framePhoto(BuildContext c, Uint8List bytes) async {
  final cut = await AppSheet.open<Uint8List>(c,
      bare: true, scroll: true, builder: (_) => SetPhotoSheet(bytes: bytes));
  if (cut == null || !c.mounted) return;
  await Navigator.of(c).push(MaterialPageRoute<void>(
      builder: (_) => PhotoSavedScreen(bytes: cut)));
}

/// "Set your photo": the picture in a circle that can be pinched larger and
/// dragged about, and Cancel and Upload under it.
class SetPhotoSheet extends StatefulWidget {
  /// The picked picture, encoded.
  final Uint8List bytes;
  const SetPhotoSheet({super.key, required this.bytes});

  @override
  State<SetPhotoSheet> createState() => _SetPhotoSheetState();
}

class _SetPhotoSheetState extends State<SetPhotoSheet> {
  final _frame = GlobalKey();
  final _view = TransformationController();
  Size? _size;
  double _d = 0;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  Future<void> _measure() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final f = (await codec.getNextFrame()).image;
      final s = Size(f.width.toDouble(), f.height.toDouble());
      f.dispose();
      codec.dispose();
      if (mounted) setState(() => _size = s);
    } catch (_) {
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  /// The picture's size when its shorter side fills the circle.
  Size _fit(Size s, double d) {
    final k = d / math.min(s.width, s.height);
    return Size(s.width * k, s.height * k);
  }

  /// Centres the picture in the circle the first time the size is known.
  void _centre(Size child) {
    _view.value = Matrix4.translationValues(
        -(child.width - _d) / 2, -(child.height - _d) / 2, 0);
  }

  Future<void> _upload() async {
    if (_busy) return;
    final box = _frame.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return;
    setState(() => _busy = true);
    try {
      final shot = await box.toImage(pixelRatio: PF.cropOut / _d);
      final raw = await shot.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = shot.width, h = shot.height;
      shot.dispose();
      if (raw == null) throw StateError('no pixels');
      final frame = img.Image.fromBytes(
          width: w,
          height: h,
          bytes: raw.buffer,
          numChannels: 4,
          order: img.ChannelOrder.rgba);
      final jpg = Uint8List.fromList(img.encodeJpg(frame, quality: 90));
      if (mounted) Navigator.of(context).pop(jpg);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final screen = MediaQuery.sizeOf(c);
    _d = math.min(math.min(screen.width * PF.cropRatio, PF.cropMax),
        screen.height * .38);
    final size = _size;
    final child = size == null ? null : _fit(size, _d);
    if (child != null && _view.value.isIdentity()) _centre(child);
    return SheetFrame(children: [
      SheetHeading('Set your photo'),
      const SizedBox(height: PF.toCrop),
      Center(
        child: Semantics(
          label: 'Photo preview. Pinch to zoom, drag to move.',
          image: true,
          child: SizedBox.square(
            dimension: _d,
            child: ClipOval(
              child: ColoredBox(
                color: SH.optionFill,
                child: child == null
                    ? null
                    : RepaintBoundary(
                        key: _frame,
                        child: InteractiveViewer(
                          transformationController: _view,
                          constrained: false,
                          minScale: 1,
                          maxScale: PF.cropZoom,
                          child: Image.memory(
                            widget.bytes,
                            width: child.width,
                            height: child.height,
                            fit: BoxFit.cover,
                            cacheWidth: size!.width >= size.height
                                ? math.min(size.width.round(), 2400)
                                : null,
                            cacheHeight: size.width < size.height
                                ? math.min(size.height.round(), 2400)
                                : null,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: PF.toHint),
      Container(
        constraints: const BoxConstraints(minHeight: PF.hintH),
        padding: const EdgeInsets.symmetric(
            horizontal: S.x4, vertical: S.x3),
        decoration: BoxDecoration(
            color: PF.hintFill,
            borderRadius: BorderRadius.circular(PF.hintRadius)),
        child: Row(children: [
          const Icon(LucideIcons.hand, size: I.md, color: PF.hintInk),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text('Zoom and move the photo to frame it.',
                style: PF.hint.copyWith(color: PF.hintInk)),
          ),
        ]),
      ),
      const SizedBox(height: PF.toActions),
      SheetActions(
        cancel: 'Cancel',
        go: 'Upload',
        onCancel: () => Navigator.of(c).pop(),
        onGo: child == null || _busy ? null : _upload,
      ),
    ]);
  }
}

// ══════════════════ saved ══════════════════

/// The black screen after Upload: the mark while the picture is kept, then a
/// ring with a tick and the words, and back.
class PhotoSavedScreen extends StatefulWidget {
  /// The cut picture, encoded.
  final Uint8List bytes;

  /// Keeps it; the profile photo by default.
  final Future<void> Function(Uint8List bytes)? save;
  const PhotoSavedScreen({super.key, required this.bytes, this.save});

  @override
  State<PhotoSavedScreen> createState() => _PhotoSavedScreenState();
}

class _PhotoSavedScreenState extends State<PhotoSavedScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(vsync: this);
  var _done = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      await Future.wait([
        (widget.save ?? ProfilePhoto.saveBytes)(widget.bytes),
        Future<void>.delayed(Motion.hero),
      ]);
    } catch (_) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    if (!mounted) return;
    setState(() => _done = true);
    _draw.duration = motion(context, Motion.hero);
    unawaited(_draw.forward());
    await Future<void>.delayed(Motion.hero * 3);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => FlatScaffold(
        backgroundColor: PF.savedGround,
        body: Center(
          child: _done
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedBuilder(
                    animation: _draw,
                    builder: (_, _) => CustomPaint(
                      size: const Size.square(PF.savedRing),
                      painter: _TickRing(_draw.isAnimating || _draw.isCompleted
                          ? Curves.easeOut.transform(_draw.value)
                          : 1),
                    ),
                  ),
                  const SizedBox(height: PF.savedToTitle),
                  Semantics(
                    liveRegion: true,
                    child: Text('DONE',
                        style: PF.saved.copyWith(color: DC.pure)),
                  ),
                  const SizedBox(height: PF.savedGap),
                  Text('Profile photo saved',
                      style: PF.savedLine.copyWith(color: PF.savedSub)),
                ])
              : Semantics(
                  label: 'Saving your photo',
                  child: Container(
                    width: PF.savedRing,
                    height: PF.savedRing,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: DC.pure, width: PF.savedStroke),
                    ),
                    child: const LocusMark(size: PF.savedMark),
                  ),
                ),
        ),
      );
}

/// The accent ring and its tick, drawn up to [t] (0 to 1).
class _TickRing extends CustomPainter {
  final double t;
  const _TickRing(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final r = (size.width - PF.savedStroke) / 2;
    final ring = Paint()
      ..color = C.optimal
      ..style = PaintingStyle.stroke
      ..strokeWidth = PF.savedStroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: size.center(Offset.zero), radius: r),
        -math.pi / 2, 2 * math.pi * t, false, ring);
    final u = size.width / 100;
    final tick = Path()
      ..moveTo(30 * u, 52 * u)
      ..lineTo(44 * u, 66 * u)
      ..lineTo(70 * u, 36 * u);
    final m = tick.computeMetrics().first;
    canvas.drawPath(
        m.extractPath(0, m.length * ((t - .35) / .65).clamp(0.0, 1.0)),
        ring
          ..strokeWidth = PF.savedStroke * 1.3
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_TickRing old) => old.t != t;
}
