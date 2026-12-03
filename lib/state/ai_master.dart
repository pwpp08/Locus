// The AI master switch (the user, 2026-12-03): not everybody wants AI, so one
// switch in AI settings turns every part of it off, the coach, the floating
// button, the reviews, the briefings, and the app carries on without it.
// Everything that talks to a model asks here first.

import 'package:flutter/foundation.dart';

import 'prefs.dart';

class AiMaster {
  static const String kOn = 'ai.master';
  static const String kAuto = 'ai.auto_reviews';

  /// Bumped on every change, so screens showing AI redraw at once.
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);

  /// AI at all. On until the user turns it off.
  static bool get on => Prefs.getBool(kOn, true);

  /// A small review of an opened activity, sleep or nap, written without being
  /// asked. Needs [on]; its own switch beside it.
  static bool get autoReviews => on && Prefs.getBool(kAuto, true);

  static void setOn(bool v) {
    Prefs.setBool(kOn, v);
    changed.value++;
  }

  static void setAutoReviews(bool v) {
    Prefs.setBool(kAuto, v);
    changed.value++;
  }
}
