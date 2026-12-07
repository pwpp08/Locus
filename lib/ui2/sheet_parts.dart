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

/// Cancel outlined and the action solid white beside it, equal halves. With no
/// [cancel] the action is the sheet's one full-width button.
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
  Widget build(BuildContext c) => Row(children: [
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
