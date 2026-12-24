// The Action (+) button's sheet and the coach button.
//
// The (+) is the quickest route to what you log: weight, an activity to start
// or add, the journal, and feeling ill. Each row closes the sheet and pushes
// the screen that already does the work — nothing here records anything.

import 'package:flutter/material.dart';

import '../ui2.dart';
import 'add_activity.dart' show openAddActivity;
import 'coach.dart';
import '../../state/illness_mode.dart';
import 'home/illness_card.dart' show askFeelingIll;
import 'home_screen.dart' show go;
import 'journal_compose.dart' show JournalCompose;
import 'log_weight_sheet.dart' show LogWeightSheet;
import 'start_activity.dart' show StartActivityScreen;

/// The coach's sheet, or its setup when no model is configured yet.
void openCoach(BuildContext c) => openCoachSheet(c);

Future<void> openActionSheet(BuildContext c) {
  return AppSheet.show<void>(
    c,
    title: 'Quick actions',
    child: Builder(builder: (sheet) {
      void then(void Function() open) {
        Navigator.of(sheet).pop();
        open();
      }

      return Column(mainAxisSize: MainAxisSize.min, children: [
        _ActionRow(
          LucideIcons.scale,
          'Log weight',
          'Keep your profile weight current for calorie accuracy',
          () => then(() => LogWeightSheet.show(c)),
        ),
        _ActionRow(
          LucideIcons.dumbbell,
          'Start activity',
          'Track a workout live with strain and heart rate',
          // The same door My Day's + opens, not the bare picker.
          () => then(() => go(c, const StartActivityScreen())),
        ),
        // The other two things Home's + offers for a day already lived.
        _ActionRow(
          LucideIcons.plus,
          'Add activity',
          'Log one you did not track live',
          () => then(() => openAddActivity(c)),
        ),
        _ActionRow(
          LucideIcons.notebookPen,
          'Add to my journal',
          'Note the habits that may move your recovery',
          () => then(() => go(c, const JournalCompose())),
        ),
        // While it runs, Home's card carries the way out; here it reads as
        // already on.
        if (!IllnessMode.instance.active)
          _ActionRow(
            LucideIcons.thermometer,
            'I feel ill',
            'Easy strain target and gentle advice until you feel well',
            () => then(() => askFeelingIll(c)),
          ),
      ]);
    }),
  );
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  const _ActionRow(this.icon, this.title, this.sub, this.onTap);

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: title,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x2),
          child: Row(children: [
            Container(
              width: S.x10,
              height: S.x10,
              decoration: const BoxDecoration(
                  color: DC.card, borderRadius: R.rMd),
              child: Icon(icon, size: I.md, color: DC.ink),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: F.body.copyWith(color: DC.ink)),
                    Text(sub, style: F.cap.copyWith(color: DC.ink2)),
                  ]),
            ),
            const SizedBox(width: S.x2),
            const Icon(LucideIcons.chevronRight, size: I.md, color: DC.ink2),
          ]),
        ),
      );
}
