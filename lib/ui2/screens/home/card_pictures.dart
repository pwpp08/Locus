// The daily cards' pictures beyond the slabs: one soft clay object each, with
// one part of it lit in the card's own colour. Each is 76 × 76 and decorative
// (no semantics). Cut from a generated sheet by refs/card_art/cut_sheet.py.

import 'package:flutter/widgets.dart';

/// Which picture a goal or sleep card carries.
enum CardPicture {
  /// A flight of steps, the top one lit gold: the step goal.
  steps,

  /// A peak with a strain-blue flag planted on it: the strain target.
  summit,

  /// A signal, its bottom lens lit green: ready for a big day.
  signal,

  /// A pillow with sleep blue under it: more sleep than needed.
  pillow,

  /// An hourglass, its sand run through: sleep debt paid.
  hourglass,

  /// A cell, its window full of deep and REM: restorative sleep.
  cell,

  /// A metronome, its weight lit: a steady schedule.
  metronome,
}

/// One of the cut pictures in `assets/images/card_art`, by file name: the one
/// place the cards' pictures are loaded.
Widget cardArtImage(String name, {double? width, double? height}) =>
    Image.asset(
      'assets/images/card_art/$name.png',
      width: width,
      height: height,
      filterQuality: FilterQuality.medium,
    );

class CardPictureView extends StatelessWidget {
  final CardPicture picture;
  const CardPictureView(this.picture, {super.key});

  static const size = Size(76, 76);

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
        child: cardArtImage(
          picture.name,
          width: size.width,
          height: size.height,
        ),
      );
}
