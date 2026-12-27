// One alarm's editor, laid out on the phone clock's: Cancel, the title and
// Done across the top, how long until it rings, the time on a drum, how
// often it repeats as a row of chips (Custom opens the day keys), then its
// name, what it waits for and smart wake in one group. Delete sits quietly
// under all of it on an alarm that already exists.
//
// Nothing is stored until Done: a new alarm that is cancelled never existed,
// and the band is never armed for a draft.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/alarm_item.dart';
import '../../state/alarm_manager.dart';
import '../../state/alarm_mode.dart';
import '../../state/clock_format.dart' show use24HourClock;
import '../screens/alarm_mode_sheet.dart' show openAlarmModeSheet;
import '../screens/journal_compose.dart' show OsTextField;
import '../ui2.dart';
import 'profile.dart' show SetRow;

/// "Next alarm in 7 hours 23 minutes" (or "1 day 6 hours"), rounded up to
/// the minute.
String nextAlarmText(DateTime at, DateTime now) {
  final secs = at.difference(now).inSeconds;
  if (secs <= 0) return 'Ringing now';
  final m = (secs / 60).ceil();
  String unit(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
  final d = m ~/ 1440, h = m % 1440 ~/ 60, r = m % 60;
  // A day or more away, minutes are noise: "1 day 6 hours".
  final parts = [
    if (d > 0) unit(d, 'day'),
    if (h > 0) unit(h, 'hour'),
    if (d == 0 && (r > 0 || h == 0)) unit(r, 'minute'),
  ];
  return 'Next alarm in ${parts.join(' ')}';
}

/// Opens the editor for [alarm], or for a new one when null, and stores what
/// comes back. A new alarm starts at the next whole hour, ringing once.
Future<void> openAlarmEditor(BuildContext c, AlarmManager mgr,
    {AlarmItem? alarm}) async {
  final now = clock.now();
  final isNew = alarm == null;
  final start = alarm ??
      AlarmItem(
        id: now.millisecondsSinceEpoch.toString(),
        hour: (now.hour + 1) % 24,
        minute: 0,
      );
  final out = await AppSheet.open<AlarmEdit>(
    c,
    scroll: true,
    builder: (_) => AlarmEditorSheet(alarm: start, isNew: isNew),
  );
  if (out == null) return;
  if (out.delete) {
    await mgr.deleteAlarm(start.id);
  } else if (isNew) {
    await mgr.addAlarm(out.item!);
  } else {
    await mgr.updateAlarm(out.item!);
  }
}

/// What the editor hands back: the alarm to store, or that it goes.
typedef AlarmEdit = ({AlarmItem? item, bool delete});

class AlarmEditorSheet extends StatefulWidget {
  final AlarmItem alarm;
  final bool isNew;
  const AlarmEditorSheet({super.key, required this.alarm, this.isNew = false});

  @override
  State<AlarmEditorSheet> createState() => _AlarmEditorSheetState();
}

enum _Repeat { once, weekdays, everyday, custom }

class _AlarmEditorSheetState extends State<AlarmEditorSheet> {
  late var _time =
      TimeOfDay(hour: widget.alarm.hour, minute: widget.alarm.minute);
  late final _days = Set<int>.from(widget.alarm.days);
  late final _name = TextEditingController(
      text: widget.alarm.label == 'Alarm' ? '' : widget.alarm.label);
  late var _smart = widget.alarm.smartWindowMinutes;
  late var _mode = widget.alarm.mode;
  late var _sound = widget.alarm.phoneSound;
  late var _repeat = _repeatOf(widget.alarm.days);

  static _Repeat _repeatOf(Set<int> d) => d.isEmpty
      ? _Repeat.once
      : d.length == 7
          ? _Repeat.everyday
          : d.length == 5 && !d.contains(6) && !d.contains(7)
              ? _Repeat.weekdays
              : _Repeat.custom;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _pickRepeat(_Repeat r) => setState(() {
        _repeat = r;
        switch (r) {
          case _Repeat.once:
            _days.clear();
          case _Repeat.weekdays:
            _days
              ..clear()
              ..addAll({1, 2, 3, 4, 5});
          case _Repeat.everyday:
            _days
              ..clear()
              ..addAll({1, 2, 3, 4, 5, 6, 7});
          // Custom keeps what is picked and opens the day keys.
          case _Repeat.custom:
        }
      });

  void _done() {
    final a = widget.alarm;
    final moved = _time.hour != a.hour ||
        _time.minute != a.minute ||
        _days.length != a.days.length ||
        !_days.containsAll(a.days);
    final name = _name.text.trim();
    Navigator.of(context).pop<AlarmEdit>((
      item: a.copyWith(
        hour: _time.hour,
        minute: _time.minute,
        label: name.isEmpty ? 'Alarm' : name,
        days: {..._days},
        smartWindowMinutes: _smart,
        mode: _mode,
        phoneSound: _sound,
        // Done means "wake me then": an edited alarm is on.
        enabled: true,
        // A skip was for the alarm as it stood.
        clearSkip: moved,
      ),
      delete: false,
    ));
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final next = AlarmItem(
      id: widget.alarm.id,
      hour: _time.hour,
      minute: _time.minute,
      days: _days,
    ).nextOccurrence(clock.now());
    return Padding(
      padding: EdgeInsets.fromLTRB(
        S.gutter,
        S.x3,
        S.gutter,
        MediaQuery.viewInsetsOf(c).bottom +
            MediaQuery.paddingOf(c).bottom +
            S.x5,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            _HeaderButton('Cancel', () => Navigator.of(c).pop()),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  widget.isNew ? 'New alarm' : 'Edit alarm',
                  textAlign: TextAlign.center,
                  style: F.head.copyWith(color: p.ink),
                ),
              ),
            ),
            _HeaderButton('Done', _done, strong: true),
          ]),
          const SizedBox(height: S.x3),
          Text(
            next == null ? 'Not scheduled' : nextAlarmText(next, clock.now()),
            textAlign: TextAlign.center,
            style: F.cap.copyWith(color: p.ink2),
          ),
          const SizedBox(height: S.x4),
          Container(
            padding: const EdgeInsets.symmetric(vertical: S.x2),
            decoration: BoxDecoration(color: p.card2, borderRadius: R.rXl),
            child: WakeTimeDrum(
              initial: _time,
              onChanged: (t) => setState(() => _time = t),
            ),
          ),
          const SizedBox(height: S.x4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final (r, text) in const [
                (_Repeat.once, 'Ring once'),
                (_Repeat.weekdays, 'Weekdays'),
                (_Repeat.everyday, 'Every day'),
                (_Repeat.custom, 'Custom'),
              ]) ...[
                _RepeatChip(text, _repeat == r, () => _pickRepeat(r)),
                const SizedBox(width: S.x2),
              ],
            ]),
          ),
          if (_repeat == _Repeat.custom) ...[
            const SizedBox(height: S.x3),
            _DayKeys(_days, (d) => setState(() {
                  _days.contains(d) ? _days.remove(d) : _days.add(d);
                })),
          ],
          const SizedBox(height: S.x4),
          OsTextField(controller: _name, label: 'Alarm name', hint: 'Wake up'),
          const SizedBox(height: S.x3),
          Surface(
            pad: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(children: [
              SetRow(
                LucideIcons.alarmClock,
                C.dialStrain,
                'Alarm mode',
                value: _mode.title,
                onTap: () async {
                  final m = await openAlarmModeSheet(c, current: _mode);
                  if (m != null && mounted) setState(() => _mode = m);
                },
              ),
              // Smart wake is for an exact alarm; the goal modes have a
              // window of their own.
              if (_mode == AlarmMode.exact)
                SetRow(
                  LucideIcons.waves,
                  C.dialStrain,
                  'Smart wake',
                  value: _smart == 0 ? 'Off' : '$_smart min',
                  onTap: () async {
                    final m = await _pickSmartWake(c, _smart);
                    if (m != null && mounted) setState(() => _smart = m);
                  },
                ),
              // The band's buzz is always the alarm; this adds the phone's
              // own alarm sound beside it.
              SetRow(
                LucideIcons.volume2,
                C.dialStrain,
                'Phone sound',
                sub: "Your phone's alarm sound with the buzz",
                switchValue: _sound,
                onTap: () => setState(() => _sound = !_sound),
              ),
            ]),
          ),
          if (!widget.isNew) ...[
            const SizedBox(height: S.x3),
            Center(
              child: TextAction(
                'Delete alarm',
                () => Navigator.of(c)
                    .pop<AlarmEdit>((item: null, delete: true)),
                icon: LucideIcons.trash2,
                tone: ButtonTone.danger,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// How early smart wake may buzz.
Future<int?> _pickSmartWake(BuildContext c, int current) {
  final p = P.of(c);
  return AppSheet.show<int>(
    c,
    title: 'SMART WAKE',
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Buzzes during light sleep, up to this long before the time.',
          style: F.cap.copyWith(color: p.ink3, height: 1.4)),
      const SizedBox(height: S.x2),
      for (final m in const [0, 15, 30, 45])
        Pressable(
          onTap: () => Navigator.of(c).pop(m),
          semanticLabel: m == 0 ? 'Off' : '$m minutes',
          child: SizedBox(
            height: S.x12,
            child: Row(children: [
              Expanded(
                child: Text(m == 0 ? 'Off' : '$m min',
                    style: F.body.copyWith(color: p.ink)),
              ),
              if (m == current)
                Icon(LucideIcons.check, size: I.md, color: p.ink),
            ]),
          ),
        ),
    ]),
  );
}

/// Cancel and Done: small pills either side of the title.
class _HeaderButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final bool strong;
  const _HeaderButton(this.text, this.onTap, {this.strong = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: text,
      child: Container(
        constraints: const BoxConstraints(minHeight: S.tap),
        padding: const EdgeInsets.symmetric(horizontal: S.x4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: p.card2, borderRadius: R.rPill),
        child: Text(text,
            style: F.body.copyWith(
                color: p.ink,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500)),
      ),
    );
  }
}

/// One repeat choice; the picked one filled with the alarm's blue.
class _RepeatChip extends StatelessWidget {
  final String text;
  final bool on;
  final VoidCallback onTap;
  const _RepeatChip(this.text, this.on, this.onTap);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final bg = on ? p.fill(C.dialStrain) : p.card2;
    return Pressable(
      onTap: onTap,
      semanticLabel: '$text${on ? ', selected' : ''}',
      child: Container(
        constraints: const BoxConstraints(minHeight: S.tap),
        padding: const EdgeInsets.symmetric(horizontal: S.x4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, borderRadius: R.rPill),
        child: Text(text,
            style: F.body.copyWith(
                color: on ? p.inkOn(bg) : p.ink,
                fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// The seven day keys, Sunday first, for a custom repeat.
class _DayKeys extends StatelessWidget {
  final Set<int> days;
  final ValueChanged<int> onTap;
  const _DayKeys(this.days, this.onTap);

  static const _names = {
    1: 'Monday',
    2: 'Tuesday',
    3: 'Wednesday',
    4: 'Thursday',
    5: 'Friday',
    6: 'Saturday',
    7: 'Sunday',
  };

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(children: [
      for (final (n, d) in const [
        (7, 'S'),
        (1, 'M'),
        (2, 'T'),
        (3, 'W'),
        (4, 'T'),
        (5, 'F'),
        (6, 'S'),
      ])
        Expanded(
          child: Pressable(
            semanticLabel: _names[n]!,
            onTap: () => onTap(n),
            child: Center(
              child: Container(
                width: S.x10,
                height: S.x10,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: days.contains(n) ? p.fill(C.dialStrain) : p.card2,
                ),
                child: Text(
                  d,
                  style: F.cap.copyWith(
                    color: days.contains(n)
                        ? p.inkOn(p.fill(C.dialStrain))
                        : p.ink2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// The time on a drum: hours, minutes and, on a 12-hour clock, AM/PM, under
/// one rounded band. The row in the band is white and larger; the rest grey,
/// curving away.
class WakeTimeDrum extends StatefulWidget {
  final TimeOfDay initial;
  final ValueChanged<TimeOfDay> onChanged;
  const WakeTimeDrum(
      {super.key, required this.initial, required this.onChanged});

  @override
  State<WakeTimeDrum> createState() => _WakeTimeDrumState();
}

class _WakeTimeDrumState extends State<WakeTimeDrum> {
  late int _h = widget.initial.hour, _m = widget.initial.minute;

  void _set({int? h, int? m}) {
    _h = h ?? _h;
    _m = m ?? _m;
    widget.onChanged(TimeOfDay(hour: _h, minute: _m));
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final h24 = use24HourClock;
    return SizedBox(
      height: _DrumColumn.extent * 5,
      child: Stack(alignment: Alignment.center, children: [
        IgnorePointer(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: S.x8),
            height: _DrumColumn.extent + S.x2,
            decoration: BoxDecoration(
                color: p.ink.withValues(alpha: .1), borderRadius: R.rXl),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _DrumColumn(
            label: 'Hours',
            count: h24 ? 24 : 12,
            initial: h24 ? _h : (_h % 12 == 0 ? 11 : _h % 12 - 1),
            text: (i) => h24 ? i.toString().padLeft(2, '0') : '${i + 1}',
            onChanged: (i) =>
                _set(h: h24 ? i : ((i + 1) % 12) + (_h >= 12 ? 12 : 0)),
          ),
          _DrumColumn(
            label: 'Minutes',
            count: 60,
            initial: _m,
            text: (i) => i.toString().padLeft(2, '0'),
            onChanged: (i) => _set(m: i),
          ),
          if (!h24)
            _DrumColumn(
              label: 'AM or PM',
              count: 2,
              loop: false,
              initial: _h >= 12 ? 1 : 0,
              text: (i) => i == 0 ? 'AM' : 'PM',
              onChanged: (i) => _set(h: _h % 12 + (i == 1 ? 12 : 0)),
            ),
        ]),
      ]),
    );
  }
}

class _DrumColumn extends StatefulWidget {
  static const extent = S.x8 - S.x1 + S.half;

  final String label;
  final int count, initial;
  final bool loop;
  final String Function(int) text;
  final ValueChanged<int> onChanged;
  const _DrumColumn({
    required this.label,
    required this.count,
    required this.initial,
    required this.text,
    required this.onChanged,
    this.loop = true,
  });

  @override
  State<_DrumColumn> createState() => _DrumColumnState();
}

class _DrumColumnState extends State<_DrumColumn> {
  late final FixedExtentScrollController _ctl =
      FixedExtentScrollController(initialItem: widget.initial);
  late int _at = widget.initial;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final rows = [
      for (var i = 0; i < widget.count; i++)
        Center(
          child: Text(widget.text(i),
              style: F.num(F.t2).copyWith(
                  color: i == _at ? p.ink : p.ink2,
                  fontWeight: i == _at ? FontWeight.w700 : FontWeight.w400)),
        ),
    ];
    return SizedBox(
      width: S.x16,
      child: Semantics(
        label: widget.label,
        value: widget.text(_at),
        child: ListWheelScrollView.useDelegate(
          controller: _ctl,
          itemExtent: _DrumColumn.extent,
          diameterRatio: 1.25,
          perspective: .004,
          useMagnifier: true,
          magnification: 1.22,
          overAndUnderCenterOpacity: .62,
          physics: const FixedExtentScrollPhysics(),
          onSelectedItemChanged: (i) {
            final v = i % widget.count;
            if (v == _at) return;
            HapticFeedback.selectionClick();
            setState(() => _at = v);
            widget.onChanged(v);
          },
          childDelegate: widget.loop
              ? ListWheelChildLoopingListDelegate(children: rows)
              : ListWheelChildListDelegate(children: rows),
        ),
      ),
    );
  }
}
