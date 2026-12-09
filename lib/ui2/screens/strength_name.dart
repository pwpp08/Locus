// NAME YOUR WORKOUT: one field, prefilled with today's date, and ADD
// EXERCISES under it. Pops the name.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../ui2.dart';
import 'strength_flow_parts.dart';

class NameWorkoutScreen extends StatefulWidget {
  /// Test seam: a name to start with (else today's date).
  final String? initial;

  /// Test seam: start with the field focused.
  final bool focused;
  const NameWorkoutScreen({super.key, this.initial, this.focused = false});

  @override
  State<NameWorkoutScreen> createState() => _NameWorkoutScreenState();
}

class _NameWorkoutScreenState extends State<NameWorkoutScreen> {
  late final _ctrl = TextEditingController(
      text: widget.initial ?? DateFormat('d MMM y').format(DateTime.now()));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    if (widget.focused) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _go() {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return;
    Navigator.of(context).pop(t);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      body: Column(children: [
        const SwBar('Name your workout'),
        const SizedBox(height: S.x6 + S.x2 - 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Container(
            height: S.x10 + S.x1,
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: p.bg.withValues(alpha: .7),
              borderRadius: R.rSm,
              border: Border.all(
                  color: _focus.hasFocus ? p.ink : p.ink.withValues(alpha: .1)),
            ),
            child: AppField(
              bare: true,
              controller: _ctrl,
              focusNode: _focus,
              semanticLabel: 'Workout name',
              hint: 'Name your workout',
              textStyle: F.swField,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _go(),
            ),
          ),
        ),
        const Spacer(),
        SwFoot(
          child: Padding(
            padding: const EdgeInsets.only(bottom: S.x2),
            child: SwButton('Add exercises',
                onTap: _ctrl.text.trim().isEmpty ? null : _go),
          ),
        ),
      ]),
    );
  }
}
