// MY DASHBOARD, edited where it stands, as a phone's home-screen widgets are:
// a long press on any card puts the dashboard in edit mode. Each card then
// wears a red minus to take it off, a long press on a metric brings up
// Enlarge / Shrink, and a card dragged from that press follows the finger
// while the others slide out of its way; let go and it settles into the gap.
// The + over the dashboard adds a card that is not on it.
//
// Layout is DashboardRows' own: rows and full-width cards one to a line,
// 1×1 tiles two to a line in order.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../grammar.dart'
    show HoldDrag, PanelScope, PanelTone, Pressable, TapAway;
import '../../theme.dart' show C, F, HS, I, Motion, P, PH, R, S, motion;
import '../../ui2.dart' show LucideIcons;

/// How big a metric sits on My Dashboard, smallest first: a slim row, a
/// half-width tile (1×1), a full-width tile with the week (2×1), the week's
/// chart (2×2).
enum DashSize { row, small, wide, large }

/// One card on the dashboard.
class DashItem {
  final String id;
  final Widget child;

  /// A 1×1 tile: half the width, paired with the next one.
  final bool half;

  /// Its size, for a metric that can be resized; null for a card that comes
  /// in one size only (Stress Monitor, Strain & Recovery, Compare).
  final DashSize? size;
  const DashItem(this.id, this.child, {this.half = false, this.size});
}

/// The dashboard's cards, laid out and, while [editing], rearranged.
class DashboardGrid extends StatefulWidget {
  final List<DashItem> items;
  final bool editing;

  /// A long press outside edit mode: the parent turns [editing] on.
  final VoidCallback? onStartEdit;
  final ValueChanged<List<String>>? onReorder;
  final ValueChanged<String>? onRemove;
  final void Function(String id, DashSize size)? onResize;

  /// Between cards, both ways.
  final double gap;

  const DashboardGrid({
    super.key,
    required this.items,
    this.editing = false,
    this.onStartEdit,
    this.onReorder,
    this.onRemove,
    this.onResize,
    this.gap = S.x3,
  });

  @override
  State<DashboardGrid> createState() => DashboardGridState();
}

class DashboardGridState extends State<DashboardGrid>
    with TickerProviderStateMixin {
  final _keys = <String, GlobalKey>{};

  /// Where each card sits in this widget, as last laid out.
  Map<String, Rect> _rects = const {};

  /// The order while a card is held, ahead of the parent's.
  List<String>? _order;

  /// The card being dragged, where it was taken by, and the finger now
  /// (all in this widget's coordinates).
  String? _drag;
  Offset _grab = Offset.zero;
  Offset? _finger;
  Offset? _fingerGlobal;
  Offset? _pressAt;

  /// Every frame while a card is held: scroll the page when it is near an
  /// edge.
  late final _edgeScroll = createTicker((_) => _scrollEdge());

  /// The card the Enlarge / Shrink bubble is over.
  String? _bubble;

  /// Slide-into-place: each card starts [_from] away from where it is laid
  /// out and eases to it.
  final _from = <String, Offset>{};
  late final AnimationController _slide =
      AnimationController(vsync: this, duration: Motion.base);
  bool _slideNext = false;

  /// The bubble's card, for tests.
  String? get bubbleOver => _bubble;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion: the cards jump to their places.
    _slide.duration = motion(context, Motion.base);
  }

  @override
  void dispose() {
    _edgeScroll.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(DashboardGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    final ids = [for (final i in widget.items) i.id];
    // The parent has caught up with a drop: its order is ours now.
    if (_order != null && _drag == null && _sameOrder(_order!, ids)) {
      _order = null;
    }
    if (!widget.editing) {
      _bubble = null;
      _drag = null;
      _order = null;
    }
    // A card resized, removed or added: the rest slide to their new places.
    if (old.items.length != widget.items.length ||
        !_sameOrder([for (final i in old.items) i.id], ids) ||
        [for (final i in old.items) i.size].join() !=
            [for (final i in widget.items) i.size].join()) {
      _slideNext = true;
    }
  }

  static bool _sameOrder(List<String> a, List<String> b) =>
      a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  List<String> get _ids =>
      _order ?? [for (final i in widget.items) i.id];

  double _ease() => Curves.easeOutCubic.transform(_slide.value);

  /// Measure every card; after a change, start each from where it was.
  void _measure() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final next = <String, Rect>{};
    for (final MapEntry(key: id, value: k) in _keys.entries) {
      final r = k.currentContext?.findRenderObject();
      if (r is! RenderBox || !r.attached || !r.hasSize) continue;
      next[id] = r.localToGlobal(Offset.zero, ancestor: box) & r.size;
    }
    if (_slideNext) {
      _slideNext = false;
      final t = _ease();
      var any = false;
      for (final MapEntry(key: id, value: now) in next.entries) {
        final was = _rects[id];
        if (was == null || id == _drag) continue;
        // Carry on from where the card is drawn now, mid-slide included.
        final drawn = was.topLeft + (_from[id] ?? Offset.zero) * (1 - t);
        final d = drawn - now.topLeft;
        _from[id] = d;
        if (d.distanceSquared > .25) any = true;
      }
      _rects = next;
      if (any) {
        setState(() {});
        _slide.forward(from: 0);
      }
      return;
    }
    _rects = next;
  }

  Offset _toLocal(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    return box == null ? global : box.globalToLocal(global);
  }

  void _pressStart(String id, Offset at) {
    if (!widget.editing) widget.onStartEdit?.call();
    HapticFeedback.mediumImpact();
    final item = widget.items.where((i) => i.id == id).firstOrNull;
    setState(() {
      _pressAt = at;
      _bubble = item?.size == null ? null : id;
    });
  }

  void _pressMove(String id, Offset at) {
    final start = _pressAt;
    if (_drag == null) {
      if (start == null || (at - start).distance < S.x2) return;
      final rect = _rects[id];
      if (rect == null) return;
      _order = [..._ids];
      _drag = id;
      _bubble = null;
      _grab = _toLocal(start) - rect.topLeft;
      if (!_edgeScroll.isActive) _edgeScroll.start();
    }
    _fingerGlobal = at;
    _finger = _toLocal(at);
    _swapAt(_finger!);
    setState(() {});
  }

  void _pressEnd() {
    _pressAt = null;
    final id = _drag;
    if (id == null) return;
    if (_edgeScroll.isActive) _edgeScroll.stop();
    final slot = _rects[id];
    final finger = _finger;
    final order = [..._ids];
    setState(() {
      // Settle into the gap from where the card was let go.
      if (slot != null && finger != null) {
        _slide.value = 1;
        for (final k in _from.keys) {
          _from[k] = Offset.zero;
        }
        _from[id] = finger - _grab - slot.topLeft;
        _slide.forward(from: 0);
      }
      _drag = null;
      _finger = null;
    });
    HapticFeedback.selectionClick();
    widget.onReorder?.call(order);
  }

  /// Under the finger, past the middle of another card: the held one takes
  /// its place and the cards between slide along.
  void _swapAt(Offset at) {
    final drag = _drag;
    if (drag == null) return;
    // Not again until the last swap's cards have mostly settled: a card
    // still sliding is not where the finger sees it.
    if (_slideNext || (_slide.isAnimating && _slide.value < .6)) return;
    final ids = _order!;
    final from = ids.indexOf(drag);
    for (final MapEntry(key: id, value: r) in _rects.entries) {
      if (id == drag || !r.contains(at)) continue;
      final to = ids.indexOf(id);
      if (to < 0) continue;
      final mine = _rects[drag];
      final sameLine = mine != null && (mine.top - r.top).abs() < 1;
      final past = to > from
          ? (sameLine ? at.dx > r.center.dx : at.dy > r.center.dy)
          : (sameLine ? at.dx < r.center.dx : at.dy < r.center.dy);
      if (!past) return;
      ids.insert(to, ids.removeAt(from));
      _slideNext = true;
      HapticFeedback.selectionClick();
      return;
    }
  }

  /// Near the screen's top or bottom while holding a card: the page scrolls.
  void _scrollEdge() {
    final g = _fingerGlobal;
    if (_drag == null || g == null || !mounted) return;
    final scroll = Scrollable.maybeOf(context);
    final view = scroll?.context.findRenderObject();
    if (scroll == null || view is! RenderBox) return;
    final top = view.localToGlobal(Offset.zero).dy;
    final bottom = top + view.size.height;
    const edge = S.x16 + S.x4;
    final pos = scroll.position;
    double step = 0;
    if (g.dy < top + edge) step = -(top + edge - g.dy) / edge * S.x3;
    if (g.dy > bottom - edge) step = (g.dy - bottom + edge) / edge * S.x3;
    if (step == 0) return;
    final to = (pos.pixels + step).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (to == pos.pixels) return;
    pos.jumpTo(to);
    _finger = _toLocal(g);
    _swapAt(_finger!);
    setState(() {});
  }

  void _resize(String id, DashSize to) {
    HapticFeedback.selectionClick();
    widget.onResize?.call(id, to);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final byId = {for (final i in widget.items) i.id: i};
    final order = [
      for (final id in _ids)
        if (byId[id] != null) byId[id]!,
    ];
    _keys.removeWhere((k, _) => !byId.containsKey(k));

    // Lines: a full-width card alone, 1×1 tiles two at a time.
    final lines = <List<DashItem>>[];
    for (final it in order) {
      final last = lines.isEmpty ? null : lines.last;
      if (it.half && last != null && last.length == 1 && last.first.half) {
        last.add(it);
      } else {
        lines.add([it]);
      }
    }

    Widget cell(DashItem it) {
      final held = it.id == _drag;
      final body = AnimatedBuilder(
        animation: _slide,
        builder: (_, child) => Transform.translate(
          offset: held ? Offset.zero : (_from[it.id] ?? Offset.zero) * (1 - _ease()),
          child: child,
        ),
        child: Stack(clipBehavior: Clip.none, children: [
          // The held card leaves an outline where it will land.
          Opacity(
            opacity: held ? 0 : 1,
            child: IgnorePointer(ignoring: widget.editing, child: it.child),
          ),
          if (held)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: R.rCard,
                  border: Border.all(color: p.ink.withValues(alpha: .25), width: 1.5),
                ),
              ),
            ),
          // On the top-left corner, a little over its edge: over the card's
          // icon, never its title or value. Mostly inside, so the whole
          // badge stays tappable.
          if (widget.editing && !held)
            Positioned(
              top: -S.x1,
              left: -S.x1,
              child: _RemoveBadge(() => widget.onRemove?.call(it.id)),
            ),
        ]),
      );
      return HoldDrag(
        key: _keys.putIfAbsent(it.id, GlobalKey.new),
        onHold: (at) => _pressStart(it.id, at),
        onMove: (at) => _pressMove(it.id, at),
        onEnd: _pressEnd,
        child: body,
      );
    }

    final column = Column(children: [
      for (var i = 0; i < lines.length; i++) ...[
        if (i > 0) SizedBox(height: widget.gap),
        lines[i].length == 1 && !lines[i].first.half
            ? cell(lines[i].first)
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: cell(lines[i].first)),
                SizedBox(width: widget.gap),
                Expanded(
                  child: lines[i].length > 1
                      ? cell(lines[i][1])
                      : const SizedBox.shrink(),
                ),
              ]),
      ],
    ]);

    final drag = _drag, finger = _finger, held = _rects[drag];
    final bubble = _bubble == null ? null : byId[_bubble];
    final bubbleRect = bubble == null ? null : _rects[bubble.id];
    // The reference's dashboard cards are a flat 10 % white veil, no grading.
    return PanelScope(
      tone: PanelTone.lift,
      child: TapAway(
      // A tap anywhere else puts the bubble away.
      onTap: _bubble == null ? null : () => setState(() => _bubble = null),
      child: Stack(clipBehavior: Clip.none, children: [
        column,
        if (bubble != null && bubbleRect != null)
          Positioned(
            top: math.max(0, bubbleRect.top - _SizeBubble.height / 2),
            left: 0,
            right: 0,
            child: Align(
              // Over its own card: a 1×1 on the right gets it on the right.
              alignment: Alignment(
                  _rects.values.isEmpty
                      ? 0
                      : bubbleRect.center.dx /
                              _rects.values.map((r) => r.right).reduce(math.max) *
                              2 -
                          1,
                  0),
              child: _SizeBubble(
                size: bubble.size!,
                onPick: (z) => _resize(bubble.id, z),
              ),
            ),
          ),
        // The held card, under the finger, a little lifted.
        if (drag != null && finger != null && held != null)
          Positioned(
            left: finger.dx - _grab.dx,
            top: finger.dy - _grab.dy,
            width: held.width,
            height: held.height,
            child: IgnorePointer(
              child: Transform.scale(
                scale: 1.03,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: R.rXl,
                    boxShadow: [
                      BoxShadow(
                          color: C.char.withValues(alpha: .5),
                          blurRadius: S.x6,
                          offset: const Offset(0, S.x2)),
                    ],
                  ),
                  child: byId[drag]!.child,
                ),
              ),
            ),
          ),
      ]),
    ));
  }
}

/// The red minus that takes a card off the dashboard.
class _RemoveBadge extends StatelessWidget {
  final VoidCallback onTap;
  const _RemoveBadge(this.onTap);

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: 'Remove from dashboard',
        child: Container(
          width: S.x8,
          height: S.x8,
          decoration: const BoxDecoration(color: C.char, shape: BoxShape.circle),
          child: const Icon(LucideIcons.minusBold, size: I.sm, color: C.danger),
        ),
      );
}

/// Enlarge / Shrink over a held metric: a dark pill, one step either way.
class _SizeBubble extends StatelessWidget {
  final DashSize size;
  final ValueChanged<DashSize> onPick;
  const _SizeBubble({required this.size, required this.onPick});

  static const height = S.x16;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final up = size.index < DashSize.values.length - 1
        ? DashSize.values[size.index + 1]
        : null;
    final down = size.index > 0 ? DashSize.values[size.index - 1] : null;
    Widget button(IconData icon, String word, DashSize to) => Pressable(
          onTap: () => onPick(to),
          semanticLabel: word,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: PH.metricIcon, color: PH.metricInk),
              const SizedBox(height: S.x1),
              Text(word, style: F.cap.copyWith(color: p.ink)),
            ]),
          ),
        );
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: S.x1),
      decoration: BoxDecoration(
        color: Color.alphaBlend(p.ink.withValues(alpha: .14), p.card),
        borderRadius: R.rXl,
        boxShadow: [
          BoxShadow(color: C.char.withValues(alpha: .45), blurRadius: S.x4),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (up != null) button(LucideIcons.maximize2, 'Enlarge', up),
        if (up != null && down != null)
          Container(width: S.hair, height: S.x8, color: p.ink.withValues(alpha: .2)),
        if (down != null) button(LucideIcons.minimize2, 'Shrink', down),
      ]),
    );
  }
}

/// CUSTOMIZE DASHBOARD (the user's reference, 2026-12-03): a page under an X,
/// the cards not on the dashboard as dark rows (line icon, tracked caps name,
/// a + on the right) under ADD TO MY DASHBOARD, and a blue-rimmed SAVE. A tap
/// marks a row (its + turns into a check); SAVE pops the marked ids, in the
/// order they were marked, and the X pops nothing.
class DashboardAddScreen extends StatefulWidget {
  final List<(String, String, IconData)> hidden;
  const DashboardAddScreen(this.hidden, {super.key});

  @override
  State<DashboardAddScreen> createState() => _DashboardAddScreenState();
}

class _DashboardAddScreenState extends State<DashboardAddScreen> {
  final List<String> _picked = [];

  void _toggle(String id) => setState(
      () => _picked.contains(id) ? _picked.remove(id) : _picked.add(id));

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x3, S.x2, S.x3, 0),
            child: SizedBox(
              height: S.tap,
              child: Stack(alignment: Alignment.center, children: [
                Semantics(
                  header: true,
                  child: Text('CUSTOMIZE DASHBOARD',
                      style: F.caps.copyWith(color: p.ink, letterSpacing: 1.6)),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Pressable(
                    onTap: () => Navigator.of(c).pop(),
                    semanticLabel: 'Close',
                    child: SizedBox.square(
                      dimension: S.tap,
                      child: Icon(LucideIcons.x, size: I.lg, color: p.ink),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.gutter, S.x5, S.gutter, S.x4),
              children: [
                Row(children: [
                  Text('ADD TO MY DASHBOARD',
                      style: F.over.copyWith(color: p.ink2)),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Container(
                      height: S.hair,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          p.ink.withValues(alpha: .25),
                          p.ink.withValues(alpha: 0),
                        ]),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: S.x3),
                if (widget.hidden.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: S.x4),
                    child: Text('Everything is on your dashboard already.',
                        textAlign: TextAlign.center,
                        style: F.body.copyWith(color: p.ink3)),
                  )
                else
                  for (final (id, title, icon) in widget.hidden)
                    Padding(
                      padding: const EdgeInsets.only(bottom: S.x2),
                      child: _AddRow(
                        icon: icon,
                        title: title,
                        picked: _picked.contains(id),
                        onTap: () => _toggle(id),
                      ),
                    ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(S.gutter, S.x2, S.gutter, S.x4),
            child: Pressable(
              onTap: () => Navigator.of(c).pop(List<String>.of(_picked)),
              semanticLabel: 'Save',
              child: Container(
                height: S.x12,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: R.rButton,
                  border: Border.all(color: HS.link, width: S.half),
                ),
                child: Text('SAVE',
                    style: F.body.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _AddRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool picked;
  final VoidCallback onTap;
  const _AddRow({
    required this.icon,
    required this.title,
    required this.picked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '${picked ? 'Remove' : 'Add'} $title',
      child: Container(
        height: S.x12 + S.x2,
        padding: const EdgeInsets.symmetric(horizontal: S.x4),
        decoration: BoxDecoration(
          color: Color.alphaBlend(p.ink.withValues(alpha: .06), p.card),
          borderRadius: R.rXxl,
          border: picked ? Border.all(color: HS.link, width: S.half) : null,
        ),
        child: Row(children: [
          Icon(icon, size: PH.metricIcon, color: PH.metricInk),
          const SizedBox(width: S.x4),
          Expanded(
            child: Text(title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PH.metricLabel.copyWith(color: p.ink)),
          ),
          Icon(picked ? LucideIcons.check : LucideIcons.plus,
              size: I.md, color: picked ? HS.link : p.ink),
        ]),
      ),
    );
  }
}
