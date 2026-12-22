// Tablets, unfolded foldables and phones on their side.
//
// Every page was drawn for a phone's width. On a wider window it keeps that
// shape: a column of at most [kPageWidth], centred, over a ground that still
// runs edge to edge. The page's own `MediaQuery` size is the column's, so a
// figure sized off "the screen's width" is sized off what it really has.
//
// Home and Health have enough on them to use the room: from [kTwoPane] up
// they stand in two columns ([panes]).
//
// A hinge: a foldable half open like a book, or two screens with a gap, never
// gets a page across it. The page takes one side; two columns take one each.
//
// Everything here builds the SAME tree at every width. Folding or turning the
// device mid-page must not drop what is typed, scrolled or running on it.

import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureState;

import 'package:flutter/material.dart';

/// The widest a page, a sheet or a panel gets.
const double kPageWidth = 600;

/// The widest a two-column page gets.
const double kPanesWidth = 1080;

/// The page width from which Home and Health stand in two columns.
const double kTwoPane = 720;

/// The widest a card in the middle of the screen gets.
const double kCardWidth = 420;

/// A device big enough to hold either way up: nothing is locked to one
/// orientation on it.
bool bigScreen(BuildContext c) => MediaQuery.sizeOf(c).shortestSide >= 600;

/// The vertical hinge that divides the window in two, or null. A fold lying
/// flat divides nothing.
DisplayFeature? _hinge(MediaQueryData q) {
  for (final f in q.displayFeatures) {
    final b = f.bounds;
    final splits =
        b.width > 0 || f.state == DisplayFeatureState.postureHalfOpened;
    if (splits &&
        b.height >= q.size.height &&
        b.left > 0 &&
        b.right < q.size.width) {
      return f;
    }
  }
  return null;
}

/// The room left and right of a column of at most [max], centred in the
/// window, or in the larger side of a hinge (the left one when equal).
({double left, double right}) columnMargins(MediaQueryData q,
    {double max = kPageWidth, bool across = false}) {
  final w = q.size.width;
  var from = 0.0, to = w;
  if (!across) {
    if (_hinge(q)?.bounds case final b?) {
      if (b.left >= w - b.right) {
        to = b.left;
      } else {
        from = b.right;
      }
    }
  }
  final width = math.min(max, to - from);
  final left = from + (to - from - width) / 2;
  return (left: left, right: w - left - width);
}

/// How far the window goes past the column a widget stands in.
class _Margins extends InheritedWidget {
  final double left, right;
  const _Margins(
      {required this.left, required this.right, required super.child});

  static ({double left, double right}) of(BuildContext c) {
    final m = c.dependOnInheritedWidgetOfExactType<_Margins>();
    return (left: m?.left ?? 0, right: m?.right ?? 0);
  }

  @override
  bool updateShouldNotify(_Margins old) =>
      old.left != left || old.right != right;
}

/// Whether the window goes on past the sides of what [c] stands in, so a mark
/// drawn to the page's edge would be seen to stop there.
bool insetPage(BuildContext c) {
  final m = _Margins.of(c);
  return m.left > 0 || m.right > 0;
}

/// [child] as a centred column. The theme puts one round every pushed page;
/// [panes] is for the pages that can stand in two.
class PageColumn extends StatelessWidget {
  final bool panes;
  final Widget child;
  const PageColumn({super.key, this.panes = false, required this.child});

  @override
  Widget build(BuildContext c) {
    final q = MediaQuery.of(c);
    final two = panes && q.size.width >= kTwoPane;
    final m =
        columnMargins(q, max: two ? kPanesWidth : kPageWidth, across: two);
    final out = _Margins.of(c);
    // What of the window's inset (a notch on its side) still reaches in.
    EdgeInsets inset(EdgeInsets e) => e.copyWith(
        left: math.max(0, e.left - m.left),
        right: math.max(0, e.right - m.right));
    return Padding(
      padding: EdgeInsets.only(left: m.left, right: m.right),
      child: MediaQuery(
        data: q.copyWith(
          size: Size(q.size.width - m.left - m.right, q.size.height),
          padding: inset(q.padding),
          viewPadding: inset(q.viewPadding),
          displayFeatures: [
            for (final f in q.displayFeatures)
              DisplayFeature(
                  bounds: f.bounds.shift(Offset(-m.left, 0)),
                  type: f.type,
                  state: f.state),
          ],
        ),
        child: _Margins(
          left: out.left + m.left,
          right: out.right + m.right,
          child: child,
        ),
      ),
    );
  }
}

/// A page's ground: [decoration] behind [child], out to the window's edges
/// even where the page itself is a column.
class PageGround extends StatelessWidget {
  final Decoration decoration;
  final Widget? child;

  /// Set, a changed [decoration] fades in over this long.
  final Duration? duration;
  const PageGround(
      {super.key, required this.decoration, this.duration, this.child});

  /// One flat colour.
  PageGround.flat(Color color, {super.key, this.child})
      : decoration = BoxDecoration(color: color),
        duration = null;

  @override
  Widget build(BuildContext c) => PageBleed(
        behind: switch (duration) {
          null => DecoratedBox(decoration: decoration),
          final d => AnimatedContainer(
              duration: d, curve: Curves.easeInOut, decoration: decoration),
        },
        child: child ?? const SizedBox.expand(),
      );
}

/// [behind] drawn out to the window's edges, with [child] over it in the
/// column. What is outside the column is only looked at: it takes no touch.
class PageBleed extends StatelessWidget {
  final Widget behind, child;
  const PageBleed({super.key, required this.behind, required this.child});

  @override
  Widget build(BuildContext c) {
    final m = _Margins.of(c);
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -m.left,
          right: -m.right,
          top: 0,
          bottom: 0,
          child: behind,
        ),
        child,
      ],
    );
  }
}

/// A route whose page takes the whole window (a chart held on its side).
class WidePageRoute<T> extends MaterialPageRoute<T> {
  WidePageRoute({required super.builder, super.settings});
}

/// Whether a page this wide stands in two columns.
bool twoPane(BuildContext c) => MediaQuery.sizeOf(c).width >= kTwoPane;

/// Where the two columns of [panes] begin ([start]) and divide ([split]) in a
/// page's list of children. Draws nothing.
class PaneMark extends StatelessWidget {
  final bool _start;
  const PaneMark.start({super.key}) : _start = true;
  const PaneMark.split({super.key}) : _start = false;

  @override
  Widget build(BuildContext c) => const SizedBox.shrink();
}

/// A page's [children] for its width: as they are, or with everything after
/// [PaneMark.start] in two columns, [gap] apart (the hinge's width when that
/// is more), divided at [PaneMark.split].
List<Widget> panes(BuildContext c, List<Widget> children, {double gap = 24}) {
  final start = children.indexWhere((w) => w is PaneMark && w._start);
  final split = children.indexWhere((w) => w is PaneMark && !w._start);
  if (start < 0 || split < start || !twoPane(c)) {
    return [
      for (final w in children)
        if (w is! PaneMark) w,
    ];
  }
  final hinge = _hinge(MediaQuery.of(c))?.bounds.width ?? 0;
  Widget pane(int from, int to) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children.sublist(from, to),
        ),
      );
  return [
    ...children.take(start),
    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      pane(start + 1, split),
      SizedBox(width: math.max(gap, hinge)),
      pane(split + 1, children.length),
    ]),
  ];
}

/// A [Scaffold] on one flat colour of its own, which runs to the window's
/// edges. (On the theme's backdrop, or over a [PageGround], a plain
/// [Scaffold] is enough.)
class FlatScaffold extends StatelessWidget {
  final Color backgroundColor;
  final Widget body;
  const FlatScaffold(
      {super.key, required this.backgroundColor, required this.body});

  @override
  Widget build(BuildContext c) => PageGround(
        decoration: BoxDecoration(color: backgroundColor),
        child: Scaffold(backgroundColor: backgroundColor, body: body),
      );
}

/// A window-filling layer (a dialog, a panel) kept to a centred card of at
/// most [max], on one side of a hinge.
class CardColumn extends StatelessWidget {
  final double max;
  final Widget child;
  const CardColumn({super.key, this.max = kCardWidth, required this.child});

  @override
  Widget build(BuildContext c) {
    final m = columnMargins(MediaQuery.of(c), max: max);
    return Padding(
      padding: EdgeInsets.only(left: m.left, right: m.right),
      child: child,
    );
  }
}
