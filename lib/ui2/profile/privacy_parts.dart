// The two privacy pages' shared pieces, laid out after the reference's
// Privacy page: a centred small-caps bar, a big heading over grey paragraphs,
// one rounded row card per setting (the name on the left, its value on the
// right, no icons), a hairline between sections. Measured in [PV].

import 'package:flutter/material.dart';

import '../ui2.dart';

/// One privacy row: the name on the left, its value (or a switch, or a
/// chevron when it opens something) flush right. [below] is a second line in
/// grey under the name. A row without [onTap] is plain text on its card.
class PrivacyRow extends StatelessWidget {
  final String title;
  final String value;

  /// A second line under the title (a [Text] in [PV.rowSub]).
  final Widget? below;

  /// Replaces the value (a switch).
  final Widget? trailing;
  final bool chevron;

  /// A solid red card under white ink, for the one destructive row.
  final bool danger;
  final VoidCallback? onTap;

  const PrivacyRow(
    this.title, {
    super.key,
    this.value = '',
    this.below,
    this.trailing,
    this.chevron = false,
    this.danger = false,
    this.onTap,
  });

  /// The widest a value may be before it wraps.
  static const valueMax = 170.0;

  @override
  Widget build(BuildContext c) {
    final card = Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: PV.rowH),
      padding: const EdgeInsets.symmetric(
          horizontal: PV.inset, vertical: S.x4),
      decoration: BoxDecoration(
        color: danger ? C.danger : PV.card,
        borderRadius: PV.rRow,
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: PV.rowTitle),
              if (below != null) ...[
                const SizedBox(height: S.x1),
                below!,
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: S.x3),
          trailing!,
        ] else if (value.isNotEmpty) ...[
          const SizedBox(width: S.x3),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: valueMax),
            child: Text(value,
                textAlign: TextAlign.right,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: PV.rowValue),
          ),
        ],
        if (chevron) ...[
          const SizedBox(width: S.x2),
          const Icon(LucideIcons.chevronRight,
              size: I.md, color: PV.chevron),
        ],
      ]),
    );
    if (onTap == null) return card;
    return Pressable(
      onTap: onTap,
      semanticLabel: value.isEmpty ? title : '$title, $value',
      child: card,
    );
  }
}

/// The page: the reference's slate ground, its bar, then [children] on the
/// page margin.
Widget privacyPage(BuildContext c, String title, List<Widget> children) {
  return Scaffold(
    backgroundColor: P.of(c).bg,
    body: Stack(children: [
      const Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: PV.pageColors,
              stops: PV.pageStops,
            ),
          ),
        ),
      ),
      SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PV.margin),
            child: NavBar(title),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                  PV.margin, S.x4, PV.margin, PV.bottom),
              children: children,
            ),
          ),
        ]),
      ),
    ]),
  );
}

/// A big heading with its grey paragraphs under it.
List<Widget> privacyIntro(String heading, List<String> paragraphs) => [
      Semantics(header: true, child: Text(heading, style: PV.heading)),
      const SizedBox(height: PV.headToBody),
      for (final (i, t) in paragraphs.indexed) ...[
        if (i > 0) const SizedBox(height: PV.paraGap),
        Text(t, style: PV.body),
      ],
    ];

/// The hairline between sections, and the room around it.
List<Widget> privacyRule() => [
      const SizedBox(height: PV.ruleAbove),
      const SizedBox(
        height: PV.ruleH,
        child: DecoratedBox(decoration: BoxDecoration(color: PV.rule)),
      ),
      const SizedBox(height: PV.ruleBelow),
    ];

/// Row cards, one gap apart, the first [top] under the paragraph above.
List<Widget> privacyCards(List<Widget> rows, {double top = PV.toCards}) => [
      SizedBox(height: top),
      for (final (i, r) in rows.indexed) ...[
        if (i > 0) const SizedBox(height: PV.gap),
        r,
      ],
    ];
