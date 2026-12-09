// THE STRENGTH TRAINER'S PICTURES, behind one lookup.
//
// Every hero, intro and library photo is asked for by id. A file named
// `assets/images/strength/<id>.jpg` is used when it exists; until then a dark
// teal gradient with the lift's glyph stands in, so the screens read the same
// and a real picture is only a dropped file (refs/strength/picture_requests.md
// lists the ids, sizes and what each shows).

import 'package:flutter/material.dart';

import '../ui2.dart';

class StrengthArt extends StatelessWidget {
  /// The picture's file name without its extension.
  final String id;

  /// The mark shown on the stand-in.
  final IconData icon;

  /// How far the stand-in's glyph is drawn: a fraction of the shorter side.
  final double glyph;

  const StrengthArt(this.id,
      {super.key, this.icon = LucideIcons.dumbbell, this.glyph = .34});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: Image(
          image: AssetImage('assets/images/strength/$id.jpg'),
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, _, _) => _Stand(icon: icon, glyph: glyph),
        ),
      );
}

/// The stand-in: a dark teal wash with a soft light from the top corner and
/// the lift's glyph, big and faint.
class _Stand extends StatelessWidget {
  final IconData icon;
  final double glyph;
  const _Stand({required this.icon, required this.glyph});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Color.alphaBlend(C.coachEdgeB.withValues(alpha: .34), p.card),
            Color.alphaBlend(C.coachEdgeB.withValues(alpha: .12), p.bg),
          ],
        ),
      ),
      child: LayoutBuilder(
        builder: (_, box) => Center(
          child: Icon(icon,
              size: (box.biggest.shortestSide * glyph).clamp(S.x6, 160.0),
              color: p.ink.withValues(alpha: .16)),
        ),
      ),
    );
  }
}

/// The dumbbell on the empty states: two ringed plates on a bar, drawn flat
/// with a little shading. [ring] is the colour of the rim on each plate.
class StrengthDumbbell extends StatelessWidget {
  final Color ring;
  final double width;
  const StrengthDumbbell({super.key, required this.ring, this.width = 96});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: CustomPaint(
          size: Size(width, width * .7),
          painter: _DumbbellPainter(P.of(c), ring),
        ),
      );
}

class _DumbbellPainter extends CustomPainter {
  final P p;
  final Color ring;
  _DumbbellPainter(this.p, this.ring);

  // A plate: a short dark cylinder seen at an angle, a ring of colour round
  // its face and a hub in the middle.
  void _plate(Canvas cv, Offset c, double r) {
    final face = Rect.fromCenter(center: c, width: r * 1.75, height: r * 2);
    // Its thickness, behind the face.
    cv.drawOval(face.shift(Offset(-r * .3, 0)),
        Paint()..color = Color.alphaBlend(p.ink.withValues(alpha: .08), p.bg));
    cv.drawOval(
        face,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.alphaBlend(p.ink.withValues(alpha: .24), p.card2), p.card],
          ).createShader(face));
    cv.drawOval(
        Rect.fromCenter(center: c, width: r * 1.4, height: r * 1.62),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .16
          ..color = ring);
    cv.drawOval(Rect.fromCenter(center: c, width: r * .6, height: r * .66),
        Paint()..color = p.ink.withValues(alpha: .22));
  }

  @override
  void paint(Canvas cv, Size s) {
    final w = s.width;
    final big = w * .28, small = w * .25;
    final a = Offset(w * .27, s.height * .4);
    final b = Offset(w * .75, s.height * .63);
    // The bar between the plates.
    cv.drawLine(
        a,
        b,
        Paint()
          ..strokeWidth = w * .06
          ..strokeCap = StrokeCap.round
          ..color = Color.alphaBlend(p.ink.withValues(alpha: .3), p.card));
    _plate(cv, a, big);
    _plate(cv, b, small);
  }

  @override
  bool shouldRepaint(_DumbbellPainter old) => old.ring != ring;
}
