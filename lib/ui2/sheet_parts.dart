// The shared pieces of every popup, taken from the Set your gender reference:
// the slate ground with its big top corners and grab handle ([SheetFrame]),
// the title and grey line under it ([SheetHeading]), an option row that turns
// white when chosen ([SheetTile]), a full-width button ([SheetButton]) and the
// Cancel + Confirm pair ([SheetActions]). `AppSheet`, the confirm sheets, the
// text-entry sheets and the choice menus are all built from these, so a new
// popup uses them too and never paints a ground of its own.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'grammar.dart';
import 'theme.dart';

/// The ground every sheet stands on: [DC.sheetTop] fading to [DC.sheetFoot],
/// [R.sheet] top corners.
const sheetGround = BoxDecoration(
  borderRadius: R.rSheetTop,
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [DC.sheetTop, DC.sheetFoot],
  ),
);

/// A sheet never fills the screen: 94% of it at most (a view that reports no
/// size is left unconstrained).
BoxConstraints _tallest(BuildContext c) {
  final h = MediaQuery.sizeOf(c).height;
  return h > 0 ? BoxConstraints(maxHeight: h * .94) : const BoxConstraints();
}

/// The grab handle.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext c) => Center(
        child: Container(
          width: SH.handleW,
          height: SH.handleH,
          decoration:
              const BoxDecoration(color: SH.handle, borderRadius: R.rPill),
        ),
      );
}

/// Marks that a [SheetGround] is already around: a [SheetFrame] inside it adds
/// its padding and content only, so the ground and handle are never doubled.
class _GroundScope extends InheritedWidget {
  const _GroundScope({required super.child});

  @override
  bool updateShouldNotify(_GroundScope old) => false;
}

/// The ground and the handle around a sheet that lays out its own content
/// (a list, a picker, a form). No padding is added around [child] except the
/// handle's. This is what `AppSheet.open` wraps every builder in.
class SheetGround extends StatelessWidget {
  final Widget child;
  const SheetGround({super.key, required this.child});

  @override
  Widget build(BuildContext c) => ConstrainedBox(
        constraints:
            _tallest(c),
        child: DecoratedBox(
          decoration: sheetGround,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                  padding: EdgeInsets.only(top: SH.toHandle - S.x1),
                  child: SheetHandle()),
              Flexible(child: _GroundScope(child: child)),
            ],
          ),
        ),
      );
}

/// The ground, the handle and the padded, scrolling content: the whole shell
/// of a sheet that is a title, some rows and buttons. Rises above the keyboard.
class SheetFrame extends StatelessWidget {
  final List<Widget> children;
  const SheetFrame({super.key, required this.children});

  @override
  Widget build(BuildContext c) {
    final bottom = math.max(S.x5, MediaQuery.paddingOf(c).bottom) +
        MediaQuery.viewInsetsOf(c).bottom;
    if (c.getInheritedWidgetOfExactType<_GroundScope>() != null) {
      // Already on a ground, with its handle: just the padded content.
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(S.gutter, 0, S.gutter, bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }
    return ConstrainedBox(
      constraints:
          _tallest(c),
      child: DecoratedBox(
        decoration: sheetGround,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              S.gutter, SH.toHandle - S.x1, S.gutter, bottom),
          child: MediaQuery.removeViewInsets(
            context: c,
            removeBottom: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [const SheetHandle(), ...children],
            ),
          ),
        ),
      ),
    );
  }
}

/// A sheet's title (white, sentence case) and the grey line under it.
class SheetHeading extends StatelessWidget {
  final String title;
  final String? body;
  const SheetHeading(this.title, {super.key, this.body});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.fromLTRB(S.x1, SH.toTitle, S.x1, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(AppSheet.sentence(title),
                  style: SH.title.copyWith(color: DC.pure)),
            ),
            if (body != null && body!.isNotEmpty) ...[
              const SizedBox(height: SH.titleToBody),
              Text(body!, style: SH.body.copyWith(color: SH.soft)),
            ],
          ],
        ),
      );
}

/// One option: spaced caps on a slate tile, or dark type on white when it is
/// the chosen one.
class SheetTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const SheetTile(this.label,
      {super.key, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext c) => Semantics(
        selected: selected,
        child: Pressable(
          onTap: onTap,
          semanticLabel: label,
          child: Container(
            constraints: const BoxConstraints(minHeight: SH.optionH),
            padding: const EdgeInsets.symmetric(
                horizontal: SH.optionPad, vertical: S.x2),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: selected ? DC.pure : SH.optionFill,
              borderRadius: R.rButton,
            ),
            child: Text(label.toUpperCase(),
                style: SH.button.copyWith(
                    color: selected ? DC.scrim : DC.pure, letterSpacing: 1.6)),
          ),
        ),
      );
}

/// A full-width button of a sheet: a rounded rectangle, white with dark type,
/// or [outline]d with white type. With no [onTap] it is dimmed. [destructive]
/// gives the label the app's destructive colour.
class SheetButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool outline, destructive;
  const SheetButton(this.label,
      {super.key, this.onTap, this.outline = false, this.destructive = false});

  @override
  Widget build(BuildContext c) {
    final off = onTap == null;
    final fill = outline
        ? null
        : off
            ? SH.offFill
            : DC.pure;
    final ink = outline
        ? DC.pure
        : off
            ? SH.offInk
            : destructive
                ? C.danger
                : DC.scrim;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: SH.buttonH),
        padding: const EdgeInsets.symmetric(horizontal: S.x2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: R.rButton,
          border: outline
              ? Border.all(color: SH.outline, width: SH.outlineW)
              : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label.toUpperCase(),
              maxLines: 1, style: SH.button.copyWith(color: ink)),
        ),
      ),
    );
  }
}

/// Cancel outlined and the action solid white beside it, equal halves in a
/// bottom sheet — or stacked full-width [CardButton]s (action first, Cancel
/// outlined below) inside a [CardDialog]. With no [cancel] the action is the
/// popup's one full-width button.
class SheetActions extends StatelessWidget {
  final String? cancel;
  final String go;
  final VoidCallback? onGo;
  final VoidCallback? onCancel;
  final bool destructive;
  const SheetActions(
      {super.key,
      this.cancel,
      required this.go,
      required this.onGo,
      this.onCancel,
      this.destructive = false});

  @override
  Widget build(BuildContext c) {
    if (c.getInheritedWidgetOfExactType<_CardDialogScope>() != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardButton(go, onTap: onGo),
          if (cancel != null) ...[
            const SizedBox(height: PC.buttonGap),
            CardButton(cancel!,
                outline: true,
                onTap: onCancel ?? () => Navigator.of(c).maybePop()),
          ],
        ],
      );
    }
    return Row(children: [
      if (cancel != null) ...[
        Expanded(
            child: SheetButton(cancel!,
                outline: true,
                onTap: onCancel ?? () => Navigator.of(c).maybePop())),
        const SizedBox(width: SH.buttonGap),
      ],
      Expanded(child: SheetButton(go, onTap: onGo, destructive: destructive)),
    ]);
  }
}

/// A sheet of actions (the menu behind a three-dot button): one tile each,
/// then Cancel. Returns the value of the one tapped, or null.
Future<T?> showSheetActions<T>(BuildContext context,
        {String? title, required List<(T, String)> actions}) =>
    AppSheet.open<T>(
      context,
      bare: true,
      scroll: true,
      builder: (c) => SheetFrame(children: [
        if (title != null) SheetHeading(title),
        const SizedBox(height: SH.toOptions),
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(height: SH.optionGap),
          SheetTile(actions[i].$2,
              selected: false,
              onTap: () => Navigator.of(c).pop(actions[i].$1)),
        ],
        const SizedBox(height: SH.toButtons),
        SheetButton('Cancel',
            outline: true, onTap: () => Navigator.of(c).pop()),
      ]),
    );

// ══════════════════ POPUP CARDS ══════════════════
// The two popups of a running session, from the strength trainer reference:
// the action sheet behind a ••• button (an icon and spaced caps on each
// gradient tile) and the centred question card. Sizes and colours are [PC].

/// The action sheet behind a ••• button: a diagonal slate ground, a slim
/// handle, then one gradient tile per action with a dim icon and white caps.
/// Returns the value of the tile tapped, or null.
Future<T?> showIconActions<T>(
        BuildContext context, List<(T, IconData, String)> actions) =>
    AppSheet.open<T>(
      context,
      bare: true,
      scroll: true,
      builder: (c) => IconActionSheet(
        actions: [
          for (final a in actions)
            (a.$2, a.$3, () => Navigator.of(c).pop(a.$1)),
        ],
      ),
    );

class IconActionSheet extends StatelessWidget {
  final List<(IconData, String, VoidCallback)> actions;
  const IconActionSheet({super.key, required this.actions});

  @override
  Widget build(BuildContext c) {
    final foot = MediaQuery.paddingOf(c).bottom;
    return Container(
      decoration: const BoxDecoration(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(PC.sheetRadius)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [PC.sheetA, PC.sheetB],
        ),
      ),
      padding: EdgeInsets.fromLTRB(
          PC.padX, PC.toHandle, PC.padX, PC.foot + foot),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: PC.handleW,
              height: PC.handleH,
              decoration: const BoxDecoration(
                  color: PC.handle, borderRadius: R.rPill),
            ),
          ),
          const SizedBox(height: PC.handleToTiles),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(height: PC.tileGap),
            Pressable(
              onTap: actions[i].$3,
              semanticLabel: actions[i].$2,
              child: Container(
                height: PC.tileH,
                padding: const EdgeInsets.symmetric(horizontal: PC.tilePad),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(PC.tileRadius),
                  gradient: const LinearGradient(
                      colors: [PC.tileA, PC.tileB]),
                ),
                child: Row(children: [
                  Icon(actions[i].$1, size: I.md, color: PC.icon),
                  const SizedBox(width: PC.iconToLabel),
                  Expanded(
                    child: Text(actions[i].$2.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PC.label.copyWith(color: DC.pure)),
                  ),
                ]),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens [builder] (usually a [CardDialog]) as a card in the middle of the
/// screen over a near-black scrim, and hands back what it pops.
Future<T?> showCardDialog<T>(BuildContext context,
        {required WidgetBuilder builder, bool dismissible = true}) =>
    Navigator.of(context).push<T>(PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: dismissible,
      barrierColor: PC.scrim,
      barrierLabel: 'Close',
      transitionDuration: Motion.base,
      reverseTransitionDuration: Motion.base,
      pageBuilder: (c, _, _) => builder(c),
      transitionsBuilder: (c, a, _, child) {
        final e = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: e,
          child: Motion.enabled(c)
              ? ScaleTransition(
                  scale: Tween(begin: .96, end: 1.0).animate(e), child: child)
              : child,
        );
      },
    ));

/// Marks that we are inside a [CardDialog], so [SheetActions] stacks as full-
/// width [CardButton]s instead of a side-by-side bottom-sheet row.
class _CardDialogScope extends InheritedWidget {
  const _CardDialogScope({required super.child});

  @override
  bool updateShouldNotify(_CardDialogScope old) => false;
}

/// The centred question card: a spaced-caps [title], a centred grey [body], any
/// [content], then [actions] stacked full width (a [CardButton] each, the
/// white one first and Cancel outlined under it).
class CardDialog extends StatelessWidget {
  final String title, body;
  final Widget? content;
  final List<Widget> actions;
  const CardDialog({
    super.key,
    required this.title,
    this.body = '',
    this.content,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext c) => Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: AnimatedPadding(
            duration: motion(c, Motion.fast),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: PC.cardW),
                  padding: const EdgeInsets.fromLTRB(PC.cardPadX, PC.cardPadTop,
                      PC.cardPadX, PC.cardPadFoot),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(PC.cardRadius),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [PC.cardA, PC.cardB],
                    ),
                  ),
                  child: _CardDialogScope(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(title.toUpperCase(),
                              textAlign: TextAlign.center,
                              style: PC.title.copyWith(color: DC.pure)),
                        ),
                        if (body.isNotEmpty) ...[
                          const SizedBox(height: PC.titleToBody),
                          Text(body,
                              textAlign: TextAlign.center,
                              style: PC.body.copyWith(color: SH.soft)),
                        ],
                        if (content != null) ...[
                          const SizedBox(height: PC.titleToBody),
                          content!,
                        ],
                        if (actions.isNotEmpty) ...[
                          const SizedBox(height: PC.toButtons),
                          for (var i = 0; i < actions.length; i++) ...[
                            if (i > 0) const SizedBox(height: PC.buttonGap),
                            actions[i],
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// A [CardDialog]'s button: white with dark caps, or [outline]d.
class CardButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool outline;
  const CardButton(this.label, {super.key, this.onTap, this.outline = false});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: Container(
          height: PC.buttonH,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: outline ? null : DC.pure,
            borderRadius: R.rLg,
            border: outline
                ? Border.all(color: PC.outline, width: SH.outlineW)
                : null,
          ),
          child: Text(label.toUpperCase(),
              maxLines: 1,
              style: PC.button.copyWith(color: outline ? DC.pure : DC.scrim)),
        ),
      );
}
