// The sheet that makes a custom activity type: a name, an icon from the
// catalogue's set, and how it is tracked. Opened from the activity chooser.

import 'package:flutter/material.dart';

import '../activity/catalogue.dart';
import '../activity/custom_activities.dart';
import '../ui2.dart';

/// Asks for a new type and stores it. The new entry, or null when left.
Future<Activity?> createCustomActivity(BuildContext c) =>
    AppSheet.open<Activity>(c,
        scroll: true, builder: (_) => const CustomActivitySheet());

class CustomActivitySheet extends StatefulWidget {
  const CustomActivitySheet({super.key});

  @override
  State<CustomActivitySheet> createState() => _CustomActivitySheetState();
}

class _CustomActivitySheetState extends State<CustomActivitySheet> {
  final _name = TextEditingController();
  String _icon = 'exercise';
  int _track = 0;
  String? _error;

  static const _tracks = ['duration', 'sets', 'distance', 'stillness'];
  static const _trackLabels = ['Time', 'Sets', 'Distance', 'Calm'];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final problem = customActivityNameProblem(_name.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(addCustomActivity(
        (name: _name.text.trim(), icon: _icon, track: _tracks[_track])));
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            S.x5, S.x5, S.x5, S.x5 + MediaQuery.viewInsetsOf(c).bottom),
        child: SingleChildScrollView(
         child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('New activity type', style: F.t2.copyWith(color: p.ink)),
            const SizedBox(height: S.x1),
            Text(
                'It joins the list everywhere. Log it a few times and '
                'detection starts suggesting it by name.',
                style: F.cap.copyWith(color: p.ink3)),
            const SizedBox(height: S.x5),
            AppField(
              label: 'Name',
              controller: _name,
              hint: 'Climbing gym',
              autofocus: true,
              maxLength: 32,
              errorText: _error,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _create(),
            ),
            const SizedBox(height: S.x5),
            Text('ICON', style: F.caps.copyWith(color: p.ink2)),
            const SizedBox(height: S.x2),
            Wrap(
              spacing: S.x2,
              runSpacing: S.x2,
              children: [
                for (final e in kCustomActivityIcons.entries)
                  Pressable(
                    onTap: () => setState(() => _icon = e.key),
                    semanticLabel: e.key,
                    child: Container(
                      width: S.tap,
                      height: S.tap,
                      decoration: BoxDecoration(
                        color: p.ink.withValues(alpha: .06),
                        borderRadius: R.rMd,
                        border: Border.all(
                          color: _icon == e.key ? p.ink : const Color(0x00000000),
                          width: S.half,
                        ),
                      ),
                      child: Icon(e.value,
                          size: I.md,
                          color: _icon == e.key ? p.ink : p.ink3),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: S.x5),
            Text('TRACKED BY', style: F.caps.copyWith(color: p.ink2)),
            const SizedBox(height: S.x2),
            RangeSegments(_trackLabels, _track, (i) => setState(() => _track = i),
                width: null),
            const SizedBox(height: S.x6),
            BigButton('Create', onTap: _create),
          ],
         ),
        ),
      ),
    );
  }
}
