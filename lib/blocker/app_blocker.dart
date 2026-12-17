// app_blocker.dart — the goal app blocker (Android only, opt-in, off by
// default). The user picks apps that stay closed until today's ONE goal is
// reached, steps or strain (their pick), and three five-minute passes a day.
//
// Dart decides the goal; `AppBlocker.kt` only acts on what this writes to it
// (on/off, the list, the day the goal was met, a pass for one app), because
// the accessibility service runs while Dart may not.

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../compute/whoop_scores.dart' show whoopStrainTarget;
import '../data/day_label.dart' show todayLabel;
import '../data/db.dart';
import '../state/illness_mode.dart' show IllnessMode;

enum BlockGoal { steps, strain }

/// Passes a day, and how long each one lasts.
const int kBlockPassesPerDay = 3;
const int kBlockPassMinutes = 5;

/// Recovery assumed for the strain target before today's is known.
const double kBlockFallbackRecovery = 50;

/// Where today stands against the chosen goal.
@immutable
class BlockProgress {
  final BlockGoal goal;
  final double now;
  final double target;
  const BlockProgress(this.goal, this.now, this.target);

  bool get met => now >= target;
  double get fraction => target <= 0 ? 1 : (now / target).clamp(0.0, 1.0);
}

/// The pure rule. Steps: today's estimate against the step goal. Strain:
/// today's strain against the LOW edge of today's target zone — reaching the
/// zone is reaching the target, as the strain dial draws it.
BlockProgress blockProgress(
  BlockGoal goal, {
  double? steps,
  required int stepGoal,
  double? strain,
  double? recovery,
}) =>
    switch (goal) {
      BlockGoal.steps =>
        BlockProgress(goal, steps ?? 0, stepGoal.toDouble()),
      BlockGoal.strain => BlockProgress(
          goal,
          strain ?? 0,
          whoopStrainTarget(recovery ?? kBlockFallbackRecovery)!.lo,
        ),
    };

class AppBlocker extends ChangeNotifier {
  AppBlocker._();
  static final AppBlocker instance = AppBlocker._();

  static const _ch = MethodChannel('openstrap/app_block');
  static const _kOn = 'app_block_on';
  static const _kGoal = 'app_block_goal';
  static const _kApps = 'app_block_apps';
  static const _kPassDay = 'app_block_pass_day';
  static const _kPassCount = 'app_block_pass_count';

  static bool get supported => !kIsWeb && Platform.isAndroid;

  bool enabled = false;
  BlockGoal goal = BlockGoal.steps;
  Set<String> apps = {};
  int _passDayCount = 0;
  String? _passDay;
  bool _loaded = false;

  /// The step goal the blocker measures against; AppState keeps it current.
  int stepGoal = 8000;

  int get passesLeft =>
      _passDay == todayLabel() ? kBlockPassesPerDay - _passDayCount : kBlockPassesPerDay;

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    enabled = p.getBool(_kOn) ?? false;
    goal = p.getString(_kGoal) == 'strain' ? BlockGoal.strain : BlockGoal.steps;
    apps = (p.getStringList(_kApps) ?? const []).toSet();
    _passDay = p.getString(_kPassDay);
    _passDayCount = p.getInt(_kPassCount) ?? 0;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setEnabled(bool on) async {
    enabled = on;
    await (await SharedPreferences.getInstance()).setBool(_kOn, on);
    notifyListeners();
    await refresh();
  }

  Future<void> setGoal(BlockGoal g) async {
    goal = g;
    await (await SharedPreferences.getInstance()).setString(_kGoal, g.name);
    notifyListeners();
    await refresh();
  }

  Future<void> setApp(String pkg, bool blocked) async {
    blocked ? apps.add(pkg) : apps.remove(pkg);
    await (await SharedPreferences.getInstance())
        .setStringList(_kApps, apps.toList()..sort());
    notifyListeners();
    await refresh();
  }

  /// Today's progress from the stored day values.
  Future<BlockProgress> progress() async {
    final day = todayLabel();
    return blockProgress(
      goal,
      steps: await LocalDb.metricValueOn(day, 'steps'),
      stepGoal: stepGoal,
      strain: await LocalDb.metricValueOn(day, 'strain'),
      recovery: await LocalDb.metricValueOn(day, 'readiness'),
    );
  }

  /// Read today's progress and tell the service. Cheap; called on every
  /// foreground cadence pass and whenever a setting or the blocked screen
  /// changes.
  Future<BlockProgress?> refresh() async {
    if (!supported) return null;
    await load();
    try {
      final pr = await progress();
      // While the user feels ill every app opens (IllnessMode).
      await IllnessMode.instance.load();
      final open = pr.met || IllnessMode.instance.active;
      await _ch.invokeMethod('configure', {
        'enabled': enabled,
        'packages': apps.toList(),
        'metDay': open ? todayLabel() : null,
      });
      return pr;
    } catch (e) {
      debugPrint('[app-block] refresh failed: $e');
      return null;
    }
  }

  /// Spend one of today's passes on [pkg] and open it. False with none left.
  Future<bool> takePass(String pkg) async {
    await load();
    if (passesLeft <= 0) return false;
    final day = todayLabel();
    _passDayCount = (_passDay == day ? _passDayCount : 0) + 1;
    _passDay = day;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kPassDay, day);
    await p.setInt(_kPassCount, _passDayCount);
    notifyListeners();
    try {
      await _ch.invokeMethod('grantPass',
          {'package': pkg, 'minutes': kBlockPassMinutes});
    } catch (e) {
      debugPrint('[app-block] pass failed: $e');
    }
    return true;
  }

  static Future<void> open(String pkg) async {
    try {
      await _ch.invokeMethod('open', {'package': pkg});
    } catch (_) {}
  }

  static Future<void> goHome() async {
    try {
      await _ch.invokeMethod('goHome');
    } catch (_) {}
  }

  static Future<bool> serviceEnabled() async {
    if (!supported) return false;
    try {
      return await _ch.invokeMethod<bool>('serviceEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAccessibilitySettings() async {
    try {
      await _ch.invokeMethod('openAccessibilitySettings');
    } catch (_) {}
  }
}
