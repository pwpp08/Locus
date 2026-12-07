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

// ══════════════════ shared pieces ══════════════════

/// A full-width button of the profile screens: a rounded rectangle, white with
/// dark type, or [outline]d with white type. With no [onTap] it is dimmed (the
/// reference's disabled Save).
class PfButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool outline;
  const PfButton(this.label, {super.key, this.onTap, this.outline = false});

  @override
  Widget build(BuildContext c) {
    final off = onTap == null;
    final fill = outline
        ? null
        : off
            ? PF.saveOff
            : DC.pure;
    final ink = outline
        ? DC.pure
        : off
            ? PF.saveOffInk
            : DC.scrim;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: PF.saveH),
        padding: const EdgeInsets.symmetric(horizontal: S.x2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: R.rButton,
          border: outline
              ? Border.all(color: PF.outline, width: PF.outlineW)
              : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label.toUpperCase(),
              maxLines: 1, style: PF.button.copyWith(color: ink)),
        ),
      ),
    );
  }
}

/// The sheet's ground and shape: slate fading down to near black, a grab bar,
/// the content padded as the reference has it.
class _SheetFrame extends StatelessWidget {
  final List<Widget> children;
  const _SheetFrame({required this.children});

  @override
  Widget build(BuildContext c) {
    final bottom = math.max(PF.gutter, MediaQuery.paddingOf(c).bottom) +
        MediaQuery.viewInsetsOf(c).bottom;
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .94),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(PF.sheetRadius)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [PF.sheetTop, PF.sheetFoot],
          ),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(PF.gutter, S.x4 + S.hair, PF.gutter, bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: PF.handleW,
                  height: PF.handleH,
                  decoration: const BoxDecoration(
                      color: PF.handle, borderRadius: R.rPill),
                ),
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// A sheet's title and the line under it.
Widget _heading(String title, String? body) => Padding(
      padding: const EdgeInsets.fromLTRB(S.x1, PF.toTitle, S.x1, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: PF.sheetTitle.copyWith(color: DC.pure)),
          ),
          if (body != null) ...[
            const SizedBox(height: PF.titleToBody),
            Text(body, style: PF.sheetBody.copyWith(color: PF.soft)),
          ],
        ],
      ),
    );

/// Cancel and the action beside it, equal halves.
Widget _actions(
        {required String cancel,
        required String go,
        required VoidCallback? onGo,
        required VoidCallback onCancel}) =>
    Row(children: [
      Expanded(child: PfButton(cancel, outline: true, onTap: onCancel)),
      const SizedBox(width: PF.buttonGap),
      Expanded(child: PfButton(go, onTap: onGo)),
    ]);

/// One option: spaced caps on a slate tile, or dark type on white when it is
/// the chosen one.
class _Tile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Tile(this.label, {required this.selected, required this.onTap});

  @override
  Widget build(BuildContext c) => Semantics(
        selected: selected,
        child: Pressable(
          onTap: onTap,
          semanticLabel: label,
          child: Container(
            constraints: const BoxConstraints(minHeight: PF.optionH),
            padding: const EdgeInsets.symmetric(
                horizontal: PF.optionPad, vertical: S.x2),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: selected ? DC.pure : PF.optionFill,
              borderRadius: R.rButton,
            ),
            child: Text(label.toUpperCase(),
                style: PF.button.copyWith(
                    color: selected ? DC.scrim : DC.pure, letterSpacing: 1.6)),
          ),
        ),
      );
}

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
  Widget build(BuildContext c) => _SheetFrame(children: [
        _heading('Set Your Gender',
            'Your gender sets the ranges your numbers are read against.'),
        const SizedBox(height: PF.toOptions),
        for (var i = 0; i < kGenders.length; i++) ...[
          if (i > 0) const SizedBox(height: PF.optionGap),
          _Tile(kGenders[i].$2,
              selected: _pick == kGenders[i].$1,
              onTap: () => setState(() => _pick = kGenders[i].$1)),
        ],
        const SizedBox(height: PF.toButtons),
        _actions(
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
    return _SheetFrame(children: [
      _heading('Country', null),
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
                    style: PF.hint.copyWith(color: PF.soft)))
            : ListView.separated(
                itemCount: shown.length,
                separatorBuilder: (_, _) => const SizedBox(height: S.x2),
                itemBuilder: (_, i) => _Tile(shown[i].$2,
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
  Widget build(BuildContext c) => _SheetFrame(children: [
        _heading('Your Photo', 'Choose a new one, or take this one off.'),
        const SizedBox(height: PF.toOptions),
        _Tile('Choose a new photo',
            selected: false,
            onTap: () => Navigator.of(c).pop(PhotoAct.choose)),
        const SizedBox(height: PF.optionGap),
        _Tile('Remove photo',
            selected: false,
            onTap: () => Navigator.of(c).pop(PhotoAct.remove)),
        const SizedBox(height: PF.toButtons),
        PfButton('Cancel', outline: true, onTap: () => Navigator.of(c).pop()),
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
    return _SheetFrame(children: [
      _heading('Set Your Photo', null),
      const SizedBox(height: PF.toCrop),
      Center(
        child: Semantics(
          label: 'Photo preview. Pinch to zoom, drag to move.',
          image: true,
          child: SizedBox.square(
            dimension: _d,
            child: ClipOval(
              child: ColoredBox(
                color: PF.optionFill,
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
      _actions(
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
  Widget build(BuildContext c) => Scaffold(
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
