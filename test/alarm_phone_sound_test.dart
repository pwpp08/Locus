// An alarm's "Phone sound": stored with the alarm, armed only for the next
// ring of an alarm that has it, and never armed again for a ring the wearer
// already answered (an early buzz stopped before the set time).

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/alarm_item.dart';
import 'package:openstrap_edge/notify/alarm_headsup.dart';
import 'package:openstrap_edge/notify/notification_service.dart';

void main() {
  final now = DateTime(2026, 12, 3, 22, 0);

  test('off by default, kept through storage when on', () {
    const a = AlarmItem(id: 'a', hour: 7, minute: 0);
    expect(a.phoneSound, isFalse);
    expect(a.toJson().containsKey('phoneSound'), isFalse);
    final on = a.copyWith(phoneSound: true);
    final back = AlarmItem.decodeList(AlarmItem.encodeList([on])).single;
    expect(back.phoneSound, isTrue);
    expect(back.copyWith(label: 'Gym').phoneSound, isTrue);
  });

  test('armed for the next ring only when that alarm has it', () {
    final everyDay = {1, 2, 3, 4, 5, 6, 7};
    final quiet = AlarmItem(id: 'q', hour: 6, minute: 30, days: everyDay);
    final loud = AlarmItem(
        id: 'l', hour: 7, minute: 0, days: everyDay, phoneSound: true);
    // The 06:30 rings first and is silent: nothing for the phone.
    expect(phoneSoundRing([quiet, loud], now), isNull);
    // Alone, the 07:00 is tomorrow's.
    final r = phoneSoundRing([loud], now)!;
    expect(r.alarm.id, 'l');
    expect(r.at, DateTime(2026, 12, 4, 7, 0));
  });

  test('an answered ring is skipped for the one after it', () {
    final loud = AlarmItem(
        id: 'l',
        hour: 7,
        minute: 0,
        days: const {1, 2, 3, 4, 5, 6, 7},
        phoneSound: true);
    final early = DateTime(2026, 12, 4, 6, 40);
    final answered = DateTime(2026, 12, 4, 7, 0).millisecondsSinceEpoch;
    expect(phoneSoundRing([loud], early, answeredMs: answered)!.at,
        DateTime(2026, 12, 5, 7, 0));
  });

  test('the sound names the alarm and its time', () {
    const a = AlarmItem(id: 'a', hour: 7, minute: 0, label: 'Gym');
    final t = alarmSoundText(a, DateTime(2026, 12, 4, 7, 0));
    expect(t.title, 'Gym');
    expect(alarmSoundText(a.copyWith(label: 'Alarm'), DateTime(2026, 12, 4, 7))
        .title, 'Alarm');
  });

  test('the slot may be scheduled', () {
    expect(NotificationService.maySchedule(NotificationService.idAlarmSound),
        isTrue);
  });
}
