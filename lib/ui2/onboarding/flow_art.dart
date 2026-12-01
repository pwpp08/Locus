// The new setup's two drawings, painted here rather than shipped as art: a
// steel envelope over the account pages, and a phone with a Locus
// notification lifting off it at the end.
//
// Each face is drawn flat and then mapped onto four corners measured off the
// recorded reference (a quad-to-quad projection), so every face sits in one
// consistent view. A slab's thickness is the same outline swept from its back
// corners to its front ones in screen space, so the side always shows on the
// side the view agrees on.

import 'package:flutter/material.dart';

import '../ui2.dart';

/// The projection that takes a [w]×[h] rectangle onto the quad p0 (top left),
/// p1 (top right), p2 (bottom right), p3 (bottom left).
Matrix4 quadMatrix(
    double w, double h, Offset p0, Offset p1, Offset p2, Offset p3) {
  final dx1 = p1.dx - p2.dx, dx2 = p3.dx - p2.dx;
  final dx3 = p0.dx - p1.dx + p2.dx - p3.dx;
  final dy1 = p1.dy - p2.dy, dy2 = p3.dy - p2.dy;
  final dy3 = p0.dy - p1.dy + p2.dy - p3.dy;
  final den = dx1 * dy2 - dx2 * dy1;
  final g = (dx3 * dy2 - dx2 * dy3) / den;
  final hh = (dx1 * dy3 - dx3 * dy1) / den;
  final a = p1.dx - p0.dx + g * p1.dx, b = p3.dx - p0.dx + hh * p3.dx;
  final d = p1.dy - p0.dy + g * p1.dy, e = p3.dy - p0.dy + hh * p3.dy;
  // Column-major: u's column, v's column, z, then the translation.
  final m = Matrix4(a, d, 0, g, b, e, 0, hh, 0, 0, 1, 0, p0.dx, p0.dy, 0, 1);
  return m..multiply(Matrix4.diagonal3Values(1 / w, 1 / h, 1));
}

/// A slab's thickness: [face] mapped by [m], swept from [back] up to the
/// front in [side].
void _slab(Canvas canvas, Matrix4 m, Offset back, RRect face, Color side,
    {int steps = 14}) {
  final p = Paint()..color = side;
  for (var i = steps; i >= 1; i--) {
    canvas.save();
    canvas.translate(back.dx * i / steps, back.dy * i / steps);
    canvas.transform(m.storage);
    canvas.drawRRect(face, p);
    canvas.restore();
  }
}

// ══════════════════ THE ENVELOPE ══════════════════

/// A closed steel envelope seen a little from the left, its left side lit
/// blue.
class EnvelopeArt extends StatelessWidget {
  final double width;
  const EnvelopeArt({super.key, this.width = S.x16 + S.x10});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: width * _EnvelopePainter.h / _EnvelopePainter.w,
          child: const CustomPaint(painter: _EnvelopePainter()),
        ),
      );
}

class _EnvelopePainter extends CustomPainter {
  const _EnvelopePainter();

  /// The drawing's own space: the reference measured at 5×.
  static const w = 690.0, h = 500.0;

  /// The face, flat, before it is mapped.
  static const fw = 610.0, fh = 430.0;

  static const _tl = Offset(66, 66), _tr = Offset(676, 8);
  static const _br = Offset(640, 470), _bl = Offset(50, 440);

  /// Where the back corners sit: down and to the left.
  static const _back = Offset(-16, 14);

  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / w);
    final m = quadMatrix(fw, fh, _tl, _tr, _br, _bl);
    final face = RRect.fromLTRBR(0, 0, fw, fh, const Radius.circular(6));

    // Its shadow on the page.
    canvas.drawPath(
      Path()
        ..addPolygon(
            [_tl, _tr, _br, _bl]
                .map((o) => o + const Offset(-10, 34))
                .toList(),
            true),
      Paint()
        ..color = OV.shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
    );

    // The left side, lit blue; the foot in steel shadow, blue at its left.
    _slab(canvas, m, _back, face, OV.blue);
    canvas.drawPath(
      Path()..addPolygon([_bl, _br, _br + _back, _bl + _back], true),
      Paint()..color = OV.steelDark,
    );
    final lit = _bl + (_br - _bl) * .2;
    canvas.drawPath(
      Path()..addPolygon([_bl, lit, lit + _back, _bl + _back], true),
      Paint()
        ..shader = LinearGradient(
          colors: [OV.blue, OV.blue.withValues(alpha: 0)],
        ).createShader(Rect.fromPoints(_bl + _back, lit)),
    );

    // The face.
    canvas.save();
    canvas.transform(m.storage);
    canvas.drawRRect(
      face,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [OV.envTop, OV.envFoot],
        ).createShader(Offset.zero & const Size(fw, fh)),
    );
    canvas.clipRRect(face);

    // The two lower folds, from the bottom corners in toward the middle.
    final fold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = OV.crease;
    canvas.drawLine(const Offset(0, fh), const Offset(250, 255), fold);
    canvas.drawLine(const Offset(fw, fh), const Offset(360, 255), fold);

    // The flap, folded down to a soft point, its shadow under it.
    final flap = Path()
      ..moveTo(0, 0)
      ..lineTo(fw * .37, fh * .66)
      ..quadraticBezierTo(fw * .41, fh * .72, fw * .45, fh * .66)
      ..lineTo(fw, 0)
      ..close();
    canvas.drawPath(
      flap.shift(const Offset(4, 16)),
      Paint()
        ..color = OV.softShadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawPath(
      flap,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [OV.flapLit, OV.flap],
        ).createShader(Offset.zero & const Size(fw, fh)),
    );
    // The flap's left edge catches the same blue as the side.
    canvas.drawLine(
        const Offset(6, 4),
        Offset(fw * .34, fh * .62),
        Paint()
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            colors: [OV.blue, OV.blue.withValues(alpha: .15)],
          ).createShader(Rect.fromLTWH(0, 0, fw * .34, fh * .62)));
    // A hairline lit along the top.
    canvas.drawLine(Offset.zero, const Offset(fw, 0),
        Paint()
          ..strokeWidth = 4
          ..color = OV.sheen);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EnvelopePainter o) => false;
}

// ══════════════════ THE PHONE ══════════════════

/// A phone leaning back to the right, a stack of notifications in front of
/// it, the top one Locus's.
class PhoneNoticeArt extends StatelessWidget {
  final double height;
  const PhoneNoticeArt({super.key, this.height = 260});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: SizedBox(
          width: height * _PhonePainter.w / _PhonePainter.h,
          height: height,
          child: const CustomPaint(painter: _PhonePainter()),
        ),
      );
}

class _PhonePainter extends CustomPainter {
  const _PhonePainter();

  /// The drawing's own space: the reference measured at 2×.
  static const w = 680.0, h = 800.0;

  /// The phone's face, flat.
  static const pw = 300.0, ph = 620.0;

  /// The phone's front corners, and where its back ones sit.
  static const _ptl = Offset(300, 12), _ptr = Offset(620, 50);
  static const _pbr = Offset(435, 755), _pbl = Offset(115, 700);
  static const _pback = Offset(30, 34);

  /// A notification, flat, and the top one's corners.
  static const cw = 460.0, ch = 150.0;
  static const _ctl = Offset(35, 280), _ctr = Offset(490, 340);
  static const _cbr = Offset(470, 500), _cbl = Offset(10, 435);

  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(s.width / w);
    final pm = quadMatrix(pw, ph, _ptl, _ptr, _pbr, _pbl);
    final body = RRect.fromLTRBR(0, 0, pw, ph, const Radius.circular(40));

    // Its shadow, then its thickness down the right and along the foot.
    canvas.drawPath(
      Path()
        ..addPolygon(
            [_ptl, _ptr, _pbr, _pbl]
                .map((o) => o + const Offset(40, 60))
                .toList(),
            true),
      Paint()
        ..color = OV.shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 40),
    );
    _slab(canvas, pm, _pback, body, OV.phoneSide);

    // The side keys, on the thickness.
    canvas.save();
    canvas.translate(_pback.dx * .55, _pback.dy * .55);
    canvas.transform(pm.storage);
    canvas.drawRRect(
        RRect.fromLTRBR(pw - 4, 150, pw + 6, 245, const Radius.circular(6)),
        Paint()..color = OV.phoneKey);
    canvas.restore();

    // The face, a lit rim along its top and left.
    canvas.save();
    canvas.transform(pm.storage);
    canvas.drawRRect(body, Paint()..color = OV.phone);
    canvas.drawRRect(
      body.deflate(3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [OV.phoneRim, OV.phone],
          stops: [0, .5],
        ).createShader(Offset.zero & const Size(pw, ph)),
    );
    canvas.restore();

    // The stack: two notifications behind, set up and to the right, then
    // Locus's on top.
    final cm = quadMatrix(cw, ch, _ctl, _ctr, _cbr, _cbl);
    final card = RRect.fromLTRBR(0, 0, cw, ch, const Radius.circular(26));
    void ghost(Offset by, double scale, Color c) {
      canvas.save();
      canvas.translate(by.dx, by.dy);
      canvas.transform(cm.storage);
      canvas.translate(cw / 2, ch / 2);
      canvas.scale(scale);
      canvas.translate(-cw / 2, -ch / 2);
      canvas.drawRRect(card, Paint()..color = c);
      canvas.restore();
    }

    ghost(const Offset(115, -118), .78, OV.ghostBack);
    ghost(const Offset(62, -60), .9, OV.ghostMid);

    canvas.save();
    canvas.transform(cm.storage);
    canvas.drawRRect(
      card.shift(const Offset(0, 10)),
      Paint()
        ..color = OV.softShadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawRRect(
      card,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [OV.noticeLit, OV.notice],
        ).createShader(Offset.zero & const Size(cw, ch)),
    );

    // The Locus mark in its mint ring.
    const ring = Offset(88, 75);
    canvas.drawCircle(ring, 44, Paint()..color = OV.notice);
    canvas.drawCircle(
        ring,
        44,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = C.optimal);
    canvas.save();
    canvas.translate(ring.dx - 26, ring.dy - 26);
    const LocusMarkPainter().paint(canvas, const Size(52, 52));
    canvas.restore();

    // The message's lines.
    void bar(double l, double t, double r, double th, Color c) =>
        canvas.drawRRect(
            RRect.fromLTRBR(l, t, r, t + th, Radius.circular(th / 2)),
            Paint()..color = c);
    bar(180, 48, 272, 14, OV.noticeHead);
    bar(398, 66, 440, 7, OV.noticeFaint);
    bar(176, 88, 432, 7, OV.noticeLine);
    bar(172, 110, 330, 7, OV.noticeDim);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PhonePainter o) => false;
}
