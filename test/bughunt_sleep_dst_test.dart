// Sleep-side clock arithmetic across DST: the ring-once and repeating alarm,
// sleep regularity on the fall-back night, the trip report's day count and the
// "Yesterday" chip of the Add sleep sheet.
//
// America/New_York, set on the process with setenv+tzset (see
// day_window_dst_test.dart): 2027-03-14 springs forward, 2027-11-07 falls back.

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/crossday_pipeline.dart';
import 'package:openstrap_edge/models/alarm_item.dart';
import 'package:openstrap_edge/ui2/screens/time_in_bed_sheet.dart';
import 'package:openstrap_edge/ui2/screens/travel_plan_screen.dart'
    show travelDaysToAdapt;

typedef _SetenvNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32);
typedef _SetenvDart = int Function(Pointer<Utf8>, Pointer<Utf8>, int);
typedef _UnsetenvNative = Int32 Function(Pointer<Utf8>);
typedef _UnsetenvDart = int Function(Pointer<Utf8>);
typedef _TzsetNative = Void Function();
typedef _TzsetDart = void Function();

void _setProcessTz(String? tz) {
  if (Platform.isWindows) return;
  final lib = DynamicLibrary.process();
  final key = 'TZ'.toNativeUtf8();
  try {
    if (tz == null) {
      lib.lookupFunction<_UnsetenvNative, _UnsetenvDart>('unsetenv')(key);
    } else {
      final value = tz.toNativeUtf8();
      lib.lookupFunction<_SetenvNative, _SetenvDart>('setenv')(key, value, 1);
      calloc.free(value);
    }
    lib.lookupFunction<_TzsetNative, _TzsetDart>('tzset')();
  } finally {
    calloc.free(key);
  }
}

int _utc(int y, int mo, int d, int h, [int m = 0]) =>
    DateTime.utc(y, mo, d, h, m).millisecondsSinceEpoch ~/ 1000;

void main() {
  final originalTz = Platform.environment['TZ'];
  setUpAll(() => _setProcessTz('America/New_York'));
  tearDownAll(() => _setProcessTz(originalTz));
  final skip = Platform.isWindows ? 'POSIX setenv/tzset only' : null;

  test('the fixture zone applied', () {
    expect(DateTime(2027, 1, 1).timeZoneOffset, const Duration(hours: -5));
  }, skip: skip);

  group('alarm next ring across DST', () {
    const once = AlarmItem(id: 'planner', hour: 7, minute: 0);

    test('ring once, set the evening before spring forward, rings at 07:00', () {
      final now = DateTime(2027, 3, 13, 22);
      expect(once.nextOccurrence(now), DateTime(2027, 3, 14, 7));
      expect(once.stampedAt(now).onceAt,
          DateTime(2027, 3, 14, 7).millisecondsSinceEpoch);
    }, skip: skip);

    test('ring once, set the evening before fall back, rings at 07:00', () {
      expect(once.nextOccurrence(DateTime(2027, 11, 6, 22)),
          DateTime(2027, 11, 7, 7));
    }, skip: skip);

    test('a Sunday alarm asked about late Saturday does not skip Sunday', () {
      const sunday =
          AlarmItem(id: 's', hour: 7, minute: 0, days: {DateTime.sunday});
      expect(sunday.nextOccurrence(DateTime(2027, 3, 13, 23, 30)),
          DateTime(2027, 3, 14, 7));
    }, skip: skip);
  });

  test('the repeated hour of the fall-back night is not a whole day asleep',
      () {
    Map<String, dynamic> seg(int a, int b, String stage) =>
        {'start': a, 'end': b, 'stage': stage};
    // Both nights: asleep 23:00-07:00 on the wall clock, awake 03:00-03:30.
    final before = {
      'date': '2027-11-06',
      'hypnogram': [
        seg(_utc(2027, 11, 6, 3), _utc(2027, 11, 6, 7), 'light'), // 23:00-03:00
        seg(_utc(2027, 11, 6, 7), _utc(2027, 11, 6, 7, 30), 'wake'),
        seg(_utc(2027, 11, 6, 7, 30), _utc(2027, 11, 6, 11), 'light'),
      ],
    };
    final fallBack = {
      'date': '2027-11-07',
      'hypnogram': [
        seg(_utc(2027, 11, 7, 3), _utc(2027, 11, 7, 5, 50), 'light'), // →01:50
        // 01:50 EDT to 01:10 EST: twenty minutes.
        seg(_utc(2027, 11, 7, 5, 50), _utc(2027, 11, 7, 6, 10), 'rem'),
        seg(_utc(2027, 11, 7, 6, 10), _utc(2027, 11, 7, 8), 'light'), // →03:00
        seg(_utc(2027, 11, 7, 8), _utc(2027, 11, 7, 8, 30), 'wake'),
        seg(_utc(2027, 11, 7, 8, 30), _utc(2027, 11, 7, 12), 'light'),
      ],
    };
    final out = buildCrossDayBundle([before, fallBack], const {});
    expect(((out['regularity'] as Map)['value'] as Map)['sri'], 100);
  }, skip: skip);

  test('days to adapt counts calendar days over a spring forward', () {
    expect(travelDaysToAdapt('2027-03-12', '2027-03-16'), 4);
    expect(travelDaysToAdapt('2027-03-12', null), isNull);
  }, skip: skip);

  testWidgets('Add sleep calls the 23 h day before "Yesterday", not "Today"',
      (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TimeInBedSheet(
          bed: DateTime(2027, 3, 14, 0, 30),
          wake: DateTime(2027, 3, 14, 8),
          now: DateTime(2027, 3, 15, 9),
          hr: (_, _) async => const [],
          movement: (_, _) async => const [],
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Today'), findsNothing);
    expect(find.text('Yesterday'), findsNWidgets(2));
  }, skip: Platform.isWindows);
}
