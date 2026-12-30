// app_blocker.dart — the goal app blocker (opt-in, off by default). The user picks apps that stay closed until today's ONE goal is
// reached, steps or strain (their pick), and three five-minute passes a day.
//
// Dart decides the goal; `AppBlocker.kt` only acts on what this writes to it
// (on/off, the list, the day the goal was met, a pass for one app), because
// the accessibility service runs while Dart may not.
//
// On iPhone the same rule runs through Screen Time (ios/Shared/AppBlock.swift):
// the system never says which apps were picked, so the list and the passes live
// on that side, and Dart sends the goal plus the words for the blocked screen.

import 'dart:io' show Platform;
import 'dart:math' as math;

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

/// Recovery the strain target is drawn from before today's is known, so an
/// unscored day (the first nights, a band left off) can still be met.
const double kBlockFallbackRecovery = 50;

/// Where today stands against the chosen goal.
@immutable
class BlockProgress {
  final BlockGoal goal;
  final double now;
  final double target;

  /// Today's recovery is not in yet, so [target] is the middle day's, and the
  /// words say so.
  final bool provisional;

  const BlockProgress(this.goal, this.now, this.target,
      {this.provisional = false});

  bool get met => now >= target;
  double get fraction => target <= 0 ? 1 : (now / target).clamp(0.0, 1.0);

  /// The blocked screen's words on iPhone, which Screen Time draws: "Instagram
  /// opens [needs]" and how far today is.
  String get needs => switch (goal) {
        BlockGoal.steps => "once you reach today's step goal",
        BlockGoal.strain => "once your strain reaches today's target",
      };
  String get words => switch (goal) {
        BlockGoal.steps =>
          '${_thousands(now.round())} of ${_thousands(target.round())} steps',
        BlockGoal.strain =>
          'Strain ${now.toStringAsFixed(1)} of ${target.toStringAsFixed(1)}'
              '${provisional ? ' (a middle day’s target until your recovery is in)' : ''}',
      };

  static String _thousands(int n) => '$n'
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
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
      BlockGoal.strain => () {
          final r = recovery != null && recovery.isFinite
              ? recovery
              : kBlockFallbackRecovery;
          return BlockProgress(
            goal,
            strain != null && strain.isFinite ? strain : 0,
            whoopStrainTarget(r)!.lo,
            provisional: recovery == null || !recovery.isFinite,
          );
        }(),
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

  static bool get supported => !kIsWeb && (Platform.isAndroid || _screenTime);

  /// An iPhone build that carries Apple's Family Controls entitlement.
  static bool _screenTime = false;

  /// Asks the iPhone side once, at start.
  static Future<void> init() async {
    if (kIsWeb || !Platform.isIOS) return;
    try {
      _screenTime = await _ch.invokeMethod<bool>('available') ?? false;
    } catch (_) {}
  }

  /// iPhone: Apple's own app picker. How many apps, groups and sites are
  /// picked afterwards.
  static Future<int> pickApps() async =>
      await _ch.invokeMethod<int>('pickApps') ?? 0;
  static Future<int> pickedCount() async =>
      await _ch.invokeMethod<int>('pickedCount') ?? 0;

  /// iPhone: the Screen Time question. True when it is allowed afterwards.
  static Future<bool> requestAccess() async =>
      await _ch.invokeMethod<bool>('requestAccess') ?? false;

  bool enabled = false;
  BlockGoal goal = BlockGoal.steps;
  Set<String> apps = {};
  int _passDayCount = 0;
  String? _passDay;
  bool _loaded = false;

  /// The step goal the blocker measures against; AppState keeps it current.
  int stepGoal = 8000;

  int get passesLeft => _passDay == todayLabel()
      ? math.max(0, kBlockPassesPerDay - _passDayCount)
      : kBlockPassesPerDay;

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
    await load();
    enabled = on;
    await (await SharedPreferences.getInstance()).setBool(_kOn, on);
    notifyListeners();
    await refresh();
  }

  Future<void> setGoal(BlockGoal g) async {
    await load();
    goal = g;
    await (await SharedPreferences.getInstance()).setString(_kGoal, g.name);
    notifyListeners();
    await refresh();
  }

  Future<void> setApp(String pkg, bool blocked) async {
    await load();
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
        'needs': pr.needs,
        'progress': pr.words,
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
