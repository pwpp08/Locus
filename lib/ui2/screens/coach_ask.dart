// The coach's multiple-choice question, drawn in the chat, and the chip an
// attached document wears in the composer and in the sent message.
//
// The question is a card in the popup style (the sheet ground, `SheetTile`
// options, the chosen one white, a Confirm) with an "Other…" tile that hands
// the person to the message box. Once answered it stays in the chat, read-only,
// showing what was chosen.

import 'package:flutter/material.dart';

import '../../coach/coach_files.dart';
import '../ui2.dart';

/// One question with two to four options.
///
/// [answer] is null while the question is open; once the person has answered
/// it holds what they chose (empty when they dismissed it) and [other] their
/// own words.
class CoachAskCard extends StatefulWidget {
  final String question;
  final List<String> options;
  final bool multi;
  final List<String>? answer;
  final String? other;

  /// The chosen options, to be sent back.
  final ValueChanged<List<String>>? onConfirm;

  /// "Other…" was chosen: the message box takes their words.
  final VoidCallback? onOther;

  const CoachAskCard({
    super.key,
    required this.question,
    required this.options,
    this.multi = false,
    this.answer,
    this.other,
    this.onConfirm,
    this.onOther,
  });

  @override
  State<CoachAskCard> createState() => _CoachAskCardState();
}

class _CoachAskCardState extends State<CoachAskCard> {
  final _picked = <int>{};
  bool _other = false;

  bool get _open => widget.answer == null && widget.onConfirm != null;

  void _tap(int i) {
    if (!_open) return;
    setState(() {
      _other = false;
      if (widget.multi) {
        _picked.contains(i) ? _picked.remove(i) : _picked.add(i);
      } else {
        _picked
          ..clear()
          ..add(i);
      }
    });
  }

  void _tapOther() {
    if (!_open) return;
    setState(() {
      _other = !_other;
      if (_other) _picked.clear();
    });
    if (_other) widget.onOther?.call();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final done = widget.answer;
    final chosen = <String>{...?done};
    final otherText = widget.other;
    Widget gap() => const SizedBox(height: S.x2);
    return Container(
      padding: const EdgeInsets.all(S.x4),
      decoration: const BoxDecoration(
        borderRadius: R.rXl,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [DC.sheetTop, DC.sheetFoot],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(widget.question,
                style: SH.body.copyWith(
                    color: DC.pure, fontWeight: FontWeight.w600, height: 1.3)),
          ),
          const SizedBox(height: S.x3),
          for (var i = 0; i < widget.options.length; i++) ...[
            SheetTile(
              widget.options[i],
              selected: done == null
                  ? _picked.contains(i)
                  : chosen.contains(widget.options[i]),
              onTap: () => _tap(i),
            ),
            gap(),
          ],
          if (done == null || (otherText ?? '').isNotEmpty)
            SheetTile(
              done != null ? otherText! : 'Other…',
              selected: done != null || _other,
              onTap: _tapOther,
            ),
          if (done != null && done.isEmpty && (otherText ?? '').isEmpty)
            Text('No answer given.',
                style: F.cap.copyWith(color: SH.soft, height: 1.4)),
          if (_open) ...[
            if (_other) ...[
              gap(),
              Text('Type your answer in the message box below.',
                  textAlign: TextAlign.center,
                  style: F.cap.copyWith(color: SH.soft, height: 1.4)),
            ],
            const SizedBox(height: S.x3),
            SheetButton(
              'Confirm',
              onTap: _picked.isEmpty
                  ? null
                  : () => widget.onConfirm!([
                        for (final i in _picked.toList()..sort())
                          widget.options[i],
                      ]),
            ),
          ],
          if (!_open && done == null)
            Padding(
              padding: const EdgeInsets.only(top: S.x2),
              child: Text('This question is no longer open.',
                  style: F.cap.copyWith(color: p.ink3, height: 1.4)),
            ),
        ],
      ),
    );
  }
}

IconData coachFileIcon(CoachFileKind k) => switch (k) {
      CoachFileKind.pdf => LucideIcons.fileText,
      CoachFileKind.word => LucideIcons.fileType,
      CoachFileKind.sheet => LucideIcons.fileSpreadsheet,
      CoachFileKind.text => LucideIcons.file,
    };

/// An attached document: its type's icon, its name and its size. A file that
/// could not be read shows the warning in place of the icon. With [onRemove]
/// it carries a cross (the composer); without, it is the sent message's chip.
class CoachFileChipView extends StatelessWidget {
  final CoachFileChip file;
  final VoidCallback? onRemove;
  const CoachFileChipView({super.key, required this.file, this.onRemove});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final bad = file.problem != null;
    return Container(
      padding: EdgeInsets.only(
          left: S.x3, right: onRemove == null ? S.x3 : 0, top: S.x1, bottom: S.x1),
      constraints: const BoxConstraints(minHeight: S.x8 + S.x1),
      decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(bad ? LucideIcons.fileWarning : coachFileIcon(file.kind),
            size: I.sm, color: bad ? p.on(C.poor) : p.ink2),
        const SizedBox(width: S.x2),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.cap.copyWith(color: p.ink)),
                Text(bad ? 'Could not be read' : fileSizeLabel(file.size),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.over.copyWith(color: p.ink3)),
              ],
            ),
          ),
        ),
        if (onRemove != null) ...[
          const SizedBox(width: S.x1),
          Pressable(
            onTap: onRemove,
            semanticLabel: 'Remove ${file.name}',
            child: SizedBox.square(
              dimension: S.tap,
              child: Icon(LucideIcons.x, size: I.sm, color: p.ink2),
            ),
          ),
        ],
      ]),
    );
  }
}
