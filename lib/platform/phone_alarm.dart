// The iPhone's system alarm (AlarmKit, iOS 26 and up) beside the band's buzz:
// ios/Runner/PhoneAlarm.swift. Everywhere else, and when the person said no to
// alarms, every call answers false and the caller uses a notification.

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

class PhoneAlarm {
  static const _ch = MethodChannel('openstrap/phone_alarm');

  /// [onStopped]: Stop was pressed on the phone's alarm.
  static void listen(Future<void> Function() onStopped) {
    if (!Platform.isIOS) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'stopped') await onStopped();
    });
  }

  static Future<bool> schedule(DateTime at, String title) => _ask(
      'schedule', {'atMs': at.millisecondsSinceEpoch, 'title': title});
  static Future<bool> ringing() => _ask('ringing');
  static Future<bool> cancel() => _ask('cancel');

  static Future<bool> _ask(String method, [Object? args]) async {
    if (!Platform.isIOS) return false;
    try {
      return await _ch.invokeMethod<bool>(method, args) ?? false;
    } catch (_) {
      return false;
    }
  }
}
