// The live workout's notification: on Android the card on the lock screen and
// in the shade, promoted to a Live Update (the status bar chip) on Android 16
// and up. The native side is LiveActivityNotifier.kt. Where no native side
// answers, every call is a no-op (MissingPluginException, swallowed).

import 'dart:async';

import 'package:flutter/services.dart';

import '../notify/notification_service.dart';
import '../state/prefs.dart';

/// The phone's Live Updates switch for this app.
enum PromotedStatus { unsupported, on, off }

/// A strength session's set on the card: the exercise, "Set 1/4 – 40 kg ×
/// 3 reps", the exercise's bundled picture (an asset path), and the numbers
/// the card's − and + change: "Set 1/4", the reps, the load (null without
/// one) and whether it is shown in pounds.
typedef StrengthNotice = ({
  String name,
  String line,
  String? image,
  String set,
  int reps,
  double? kg,
  bool imperial,

  /// The same set a week ago, "Last week 80 kg × 8"; null when that day had
  /// no such set.
  String? ref,
});

class LiveActivity {
  static const MethodChannel _ch = MethodChannel('openstrap/live_activity');
  static bool _active = false;

  static bool get isActive => _active;

  /// Complete Set on the card. Set by the strength session: its screen while
  /// open, the draft while it is minimised. Null outside a strength session.
  static void Function()? onCompleteSet;

  /// The card's − and +: the set the session is on is now [reps] at [kg].
  /// Set and cleared with [onCompleteSet].
  static void Function(int reps, double? kg)? onAdjustSet;

  static bool _listening = false;
  static void _listen() {
    if (_listening) return;
    _listening = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'completeSet') onCompleteSet?.call();
      if (call.method == 'adjustSet' && call.arguments is Map) {
        final a = call.arguments as Map;
        final reps = (a['reps'] as num?)?.toInt();
        if (reps != null) {
          onAdjustSet?.call(reps, (a['kg'] as num?)?.toDouble());
        }
      }
      return null;
    });
  }

  static StrengthNotice? _strength;
  static bool _strengthSent = false;

  /// The set a strength session is on: the card shows it, with a Complete
  /// Set button that works over the lock screen (a broadcast, so the phone
  /// does not ask to be unlocked). Null puts the heart-rate card back.
  static Future<void> strengthSet(StrengthNotice? n) async {
    if (_strengthSent && n == _strength) return;
    _strength = n;
    if (!_active) {
      _strengthSent = false;
      return;
    }
    _listen();
    try {
      await _ch.invokeMethod('strength', n == null
          ? null
          : {
              'name': n.name,
              'line': n.line,
              'set': n.set,
              'reps': n.reps,
              'kg': n.kg,
              'imperial': n.imperial,
              'ref': n.ref,
            });
      if (_strength == n && _active) _strengthSent = true;
    } catch (_) {
      if (_strength == n) _strengthSent = false;
    }
  }

  static const _kOn = 'live_activity.on';
  // A new key: the drawn card became the default, and the old key's stored
  // "on" was only ever the old default.
  static const _kChip = 'live_activity.chip.v2';

  /// The card at all. On by default: a workout is what the lock screen is
  /// for while it runs.
  static bool get enabled => Prefs.getBool(_kOn, true);
  static set enabled(bool v) => Prefs.setBool(_kOn, v);

  /// Android 16+: a promoted Live Update with its status bar chip, in place
  /// of the drawn card. The system draws it, so the two cannot be one. Off
  /// by default: the drawn card is the Live Activity look.
  static bool get chip => Prefs.getBool(_kChip, false);
  static set chip(bool v) => Prefs.setBool(_kChip, v);

  /// Start the activity for a session. [startedAt] drives the live timer.
  static Future<void> start({
    required DateTime startedAt,
    required int targetKcal,
    required int maxHr,
    required int rhr,
    String name = 'Live session',
    bool keep = false,
  }) async {
    if (!enabled) return;
    // Android 13+ drops every notification until the permission is granted;
    // a person who skipped the prompt at pairing would otherwise see no card
    // at all. A no-op once decided; never blocks the start.
    unawaited(NotificationService.instance.ensurePermission().catchError((_) => false));
    try {
      await _ch.invokeMethod('start', {
        'name': name,
        // Only make the card if none is up (iOS).
        'keep': keep,
        'startedAtMs': startedAt.millisecondsSinceEpoch,
        'targetKcal': targetKcal,
        'maxHr': maxHr,
        'rhr': rhr,
        'promote': chip,
        'imperial': Prefs.getString('units_system', '') == 'imperial',
      });
      _active = true;
      // A strength session told the card its set before the card existed.
      if (_strength != null) {
        _strengthSent = false;
        unawaited(strengthSet(_strength));
      }
    } catch (_) {/* no native side */}
  }

  /// Push a new frame. Caller should throttle (~every 3–5s).
  ///
  /// [strain], [calories], [distanceKm] and [paceSecPerKm] are NULLABLE and
  /// pass through as null when unmeasured: the card shows "–", never a
  /// confident 0, and [hr] is null while no heart rate is arriving. [zonePos] places the heart rate on the zone track, 0..6
  /// (zone n's segment spans n to n + 1).
  static Future<void> update({
    required int? hr,
    required int zone,
    required double zonePos,
    required double? strain,
    required int? calories,
    required int maxHr,
    required int rhr,
    double? distanceKm,
    double? paceSecPerKm,
    int? elapsedSec,
    bool paused = false,
  }) async {
    if (!_active) return;
    try {
      await _ch.invokeMethod('update', {
        'hr': hr, 'zone': zone, 'zonePos': zonePos,
        'strain': strain, 'calories': calories,
        'maxHr': maxHr, 'rhr': rhr,
        'distanceKm': distanceKm, 'paceSecPerKm': paceSecPerKm,
        'elapsedSec': elapsedSec, 'paused': paused,
      });
    } catch (_) {}
  }

  /// Whether the phone lets us open a screen over the lock screen (Android
  /// 14+ can switch this off per app). True where there is nothing to ask.
  static Future<bool> canUseFullScreenIntent() async {
    try {
      return await _ch.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens the phone's "full screen notifications" page for this app.
  static Future<void> openFullScreenSettings() async {
    try {
      await _ch.invokeMethod('openFullScreenSettings');
    } catch (_) {}
  }

  /// Android 16+ Live Updates ("Live Alerts" on some phones): whether this
  /// phone has them at all, and if so whether they are on for this app.
  static Future<PromotedStatus> promotedStatus() async {
    try {
      return switch (await _ch.invokeMethod<String>('promotedStatus')) {
        'on' => PromotedStatus.on,
        'off' => PromotedStatus.off,
        _ => PromotedStatus.unsupported,
      };
    } catch (_) {
      return PromotedStatus.unsupported;
    }
  }

  /// Opens the phone's Live Updates switch for this app.
  static Future<void> openPromotionSettings() async {
    try {
      await _ch.invokeMethod('openPromotionSettings');
    } catch (_) {}
  }

  static const _kPromoAsked = 'live_activity.promo_asked';

  /// Whether the one-time "turn on live alerts" prompt was already shown.
  static bool get promoAsked => Prefs.getBool(_kPromoAsked, false);
  static set promoAsked(bool v) => Prefs.setBool(_kPromoAsked, v);

  static Future<void> end() async {
    try {
      await _ch.invokeMethod('end');
    } catch (_) {}
    _active = false;
    // The workout is over: its set and its Complete Set go with it.
    _strength = null;
    _strengthSent = false;
    onCompleteSet = null;
    onAdjustSet = null;
  }
}
