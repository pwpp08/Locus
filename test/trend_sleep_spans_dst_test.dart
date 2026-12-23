// Nights are drawn on a CLOCK: the night the clocks change, wake is where the
// clock said it was, not bed time plus the hours slept. Zone moved with
// setenv+tzset (see day_window_dst_test.dart).

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/ui2/screens/trend_view.dart';

typedef _SetenvNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32);
typedef _SetenvDart = int Function(Pointer<Utf8>, Pointer<Utf8>, int);
typedef _TzsetNative = Void Function();
typedef _TzsetDart = void Function();

void _setProcessTz(String tz) {
  if (Platform.isWindows) return;
  final lib = DynamicLibrary.process();
  final key = 'TZ'.toNativeUtf8();
  final value = tz.toNativeUtf8();
  lib.lookupFunction<_SetenvNative, _SetenvDart>('setenv')(key, value, 1);
  lib.lookupFunction<_TzsetNative, _TzsetDart>('tzset')();
  calloc.free(key);
  calloc.free(value);
}

class _Repo implements LocalRepository {
  final List<Map<String, dynamic>> windows;
  _Repo(this.windows);
  @override
  Future<List<Map<String, dynamic>>> sleepWindows({int days = 30, String? before}) async =>
      windows;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('bed and wake are clock times across a DST change', () async {
    _setProcessTz('Europe/Berlin');
    int at(int m, int d, int h) =>
        DateTime(2026, m, d, h).millisecondsSinceEpoch ~/ 1000;
    final spans = await TrendLoader(_Repo([
      // Clocks go back that night (10 h slept), and forward (8 h).
      {'onset_ts': at(10, 24, 22), 'wake_ts': at(10, 25, 7)},
      {'onset_ts': at(3, 28, 22), 'wake_ts': at(3, 29, 7)},
    ])).sleepSpans();
    // Minutes after noon: 22:00 is 600, 07:00 the next morning 1140.
    expect(spans['2026-10-25'], (bed: 600.0, wake: 1140.0));
    expect(spans['2026-03-29'], (bed: 600.0, wake: 1140.0));
  }, skip: Platform.isWindows);
}
