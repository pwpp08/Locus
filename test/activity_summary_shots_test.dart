// The summary a session lands on when it ends, rendered for a look: a lift,
// a run and a plain session. Renders only when SHOTS_OUT names a folder.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart';

import 'support/strength_shots.dart';

final _start = DateTime(2026, 12, 15, 15, 44);

List<double> _hr(int n, double base, double amp) =>
    [for (var i = 0; i < n; i++) base + (i * 37 % 23) - (i % 5) * amp];

ActivityResult _of(Arch arch) {
  final a = allActivities.firstWhere((x) => archOf(x) == arch);
  return ActivityResult(
    a,
    start: _start,
    duration: const Duration(hours: 1, minutes: 29, seconds: 55),
    avgHr: 120,
    maxHr: 160,
    calories: 670,
    strain: 14.7,
    hr: _hr(90, 118, 3),
    zoneMinutes: const [41, 22, 4, 0, 0],
    zoneLowerBpm: const [101, 121, 141, 162, 182],
    distanceKm: arch == Arch.route ? 8.72 : null,
    route: arch == Arch.route
        ? [for (var i = 0; i < 60; i++) Offset(.1 + i / 75, .5 + (i % 9) / 30)]
        : const [],
    strength: arch == Arch.strength
        ? StrengthLog([
            LoggedSet('bench_press', 8,
                loadKg: 80, at: _start.add(const Duration(minutes: 3))),
            LoggedSet('bench_press', 7,
                loadKg: 85, at: _start.add(const Duration(minutes: 8))),
            LoggedSet('bench_press', 8,
                loadKg: 80, at: _start.add(const Duration(minutes: 13))),
          ])
        : StrengthLog.empty,
  );
}

void main() {
  testWidgets('renders (SHOTS_OUT only)', (t) async {
    if (shotsOut == null) return;
    for (final (name, arch) in [
      ('summary_strength', Arch.strength),
      ('summary_route', Arch.route),
      ('summary_basic', Arch.basic),
    ]) {
      await shot(t, name, ActivitySummary(_of(arch), weightKg: 72),
          height: 1900);
    }
  });
}
