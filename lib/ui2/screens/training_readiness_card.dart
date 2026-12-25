// TRAINING READINESS — the strain screen's card: one 0–100 score for how ready
// today is for hard training, and every factor it is made of on a row of its
// own, so the score can always be read back to what moved it. The arithmetic
// is `compute/training_readiness.dart`; this reads the stored inputs and lays
// them out, sized off the reference (DESIGN.md §14.1).

import '../../state/duration_format.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../compute/training_readiness.dart';
import '../../data/local_repository.dart';
import '../ui2.dart';
import 'dial_parts.dart' show dialSeries;
import 'home_screen.dart' show repoOf;
import 'stress_monitor.dart' show StressSource;
import 'trend_view.dart' show shiftDay;

/// What a factor is called on its row, its glyph, and how the sentence names
/// it when it is the one holding the day back.
const _factorRows = <ReadinessFactor, (String, IconData, String)>{
  ReadinessFactor.recoveryTime: ('Recovery time', ActIcons.mTimeInBed, 'your recovery time'),
  ReadinessFactor.sleep: ('Last night’s sleep', ActIcons.mSleepPerf, 'last night’s sleep'),
  ReadinessFactor.recovery: ('Recovery', ActIcons.mRecovery, 'your recovery'),
  ReadinessFactor.hrv: ('HRV status', ActIcons.mHrv, 'your HRV status'),
  ReadinessFactor.load: ('Load ratio', ActIcons.mStrain, 'your load ratio'),
  ReadinessFactor.sleepHistory: ('Sleep, last 3 nights', ActIcons.mConsistency, 'your sleep over the last three nights'),
  ReadinessFactor.stressHistory: ('Stress, last 3 days', ActIcons.mStress, 'your stress over the last three days'),
};

String _levelWord(ReadinessLevel l) => switch (l) {
      ReadinessLevel.prime => 'PRIME',
      ReadinessLevel.high => 'HIGH',
      ReadinessLevel.moderate => 'MODERATE',
      ReadinessLevel.low => 'LOW',
      ReadinessLevel.poor => 'POOR',
    };

/// `3h 30m`, `45m`, `0m`.
String recoveryTimeText(double hours) => durationText(hours * 60);

/// Reads [day]'s inputs off the repo. [now] is the moment recovery time is
/// counted to.
///
/// The last 7 days' mean HRV up to [day], and the 30 days before them as a
/// mean and spread (null with under 14 of those days stored).
({double? week, ({double mean, double sd})? base}) hrvWeekAndBase(
    Map<String, double> hrv, String day) {
  double? mean(Iterable<double> xs) =>
      xs.isEmpty ? null : xs.reduce((a, b) => a + b) / xs.length;
  final week = mean([for (var i = 0; i < 7; i++) ?hrv[shiftDay(day, -i)]]);
  final past = [for (var i = 7; i < 37; i++) ?hrv[shiftDay(day, -i)]];
  if (past.length < 14) return (week: week, base: null);
  final m = mean(past)!;
  final sd = math.sqrt(
      past.fold<double>(0, (a, v) => a + (v - m) * (v - m)) / past.length);
  return (week: week, base: (mean: m, sd: sd));
}

/// The acute and chronic load stored for [day], each null when absent.
/// [weekAgo] reads the pair as it stood seven days before the latest one.
Future<({double? acute, double? chronic})> storedLoads(
    LocalRepository repo, String day,
    {bool weekAgo = false}) async {
  try {
    final load = (await repo.getDayStrain(day))['load'];
    final v = weekAgo
        ? (load is Map ? load['week_ago'] : null)
        : load is Map && load['value'] is Map
            ? load['value'] as Map
            : load;
    if (v is Map) {
      return (
        acute: (v['atl'] as num?)?.toDouble(),
        chronic: (v['ctl'] as num?)?.toDouble(),
      );
    }
  } catch (_) {}
  return (acute: null, chronic: null);
}

Future<TrainingReadiness> loadTrainingReadiness(
    LocalRepository repo, String day, DateTime now) async {
  final rec = await dialSeries(repo, 'recovery');
  final perf = await dialSeries(repo, 'sleep_performance');
  final hrv = await dialSeries(repo, 'hrv');

  final (week: hrv7, base: hrvBase) = hrvWeekAndBase(hrv, day);
  final (:acute, :chronic) = await storedLoads(repo, day);

  var stress3 = const <double>[];
  try {
    final days = [for (var i = 1; i <= 3; i++) shiftDay(day, -i)];
    final got = await StressSource(repo).avgByDay(days);
    stress3 = [for (final d in days) ?got[d]];
  } catch (_) {}

  List<(int, double)>? sessions;
  final nowSec = now.millisecondsSinceEpoch ~/ 1000;
  try {
    final rows = await repo.getSessions(
        from: nowSec - 72 * 3600, to: nowSec, includeDetected: false);
    sessions = [
      for (final r in rows)
        if (r['end_ts'] is num && r['strain'] is num)
          ((r['end_ts'] as num).toInt(), (r['strain'] as num).toDouble()),
    ];
  } catch (_) {}

  return trainingReadiness(
    sleepPerf: perf[day],
    recovery: rec[day],
    hrv7: hrv7,
    hrvBase: hrvBase,
    acute: acute,
    chronic: chronic,
    sleep3: [for (var i = 0; i < 3; i++) ?perf[shiftDay(day, -i)]],
    stress3: stress3,
    sessions: sessions,
    now: nowSec,
  );
}

class TrainingReadinessCard extends StatefulWidget {
  final String day;

  /// Injected by tests; production reads the repo.
  final Future<TrainingReadiness> Function()? load;
  const TrainingReadinessCard({super.key, required this.day, this.load});

  @override
  State<TrainingReadinessCard> createState() => _TrainingReadinessCardState();
}

class _TrainingReadinessCardState extends State<TrainingReadinessCard> {
  /// The last answer per day. The strain page's list drops this card
  /// when it scrolls out of sight and builds it again on the way back: with
  /// nothing to show while it reloaded it came back zero-high, so the card
  /// vanished and the page jumped. Now it comes back at once, at full height.
  static final Map<String, TrainingReadiness> _last = {};

  Future<TrainingReadiness>? _f;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _f ??= (widget.load?.call() ??
        () {
          LocalRepository? repo;
          try {
            repo = repoOf(context);
          } catch (_) {}
          return repo == null
              ? Future.value(
                  const TrainingReadiness(score: null, factors: {}))
              : loadTrainingReadiness(repo, widget.day, DateTime.now());
        }())
        .then((r) {
      if (_last.length > 7) _last.clear();
      return _last[widget.day] = r;
    });
  }

  @override
  Widget build(BuildContext c) => FutureBuilder<TrainingReadiness>(
        future: _f,
        initialData: _last[widget.day],
        builder: (c, snap) {
          final r = snap.data;
          if (r == null || r.factors.isEmpty) return const SizedBox.shrink();
          return TrainingReadinessView(r);
        },
      );
}

/// The frame both training cards stand in: the ground, title voice and rows of
/// the strain screen's stats panel above them.
class TrainingCard extends StatelessWidget {
  final String title;
  final VoidCallback onInfo;

  /// What sits under the title: the headline and its sentence.
  final List<Widget> head;

  /// One per factor: its metric's icon, its name and its value.
  final List<(IconData, String, String)> rows;
  const TrainingCard({
    super.key,
    required this.title,
    required this.onInfo,
    required this.head,
    required this.rows,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final name = F.caps.copyWith(color: p.ink, fontWeight: FontWeight.w700);
    return Container(
      width: double.infinity,
      decoration: panelDecoration(c, tone: PanelTone.rich),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(S.x5, S.x2, S.x5, 0),
          child: Row(children: [
            Expanded(child: Text(title.toUpperCase(), style: name)),
            Pressable(
              onTap: onInfo,
              semanticLabel: 'About ${title.toLowerCase()}',
              child: SizedBox(
                width: S.tap,
                height: S.tap,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Icon(LucideIcons.info, size: I.lg, color: p.ink2),
                ),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(S.x5, 0, S.x5, S.x4),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: head),
        ),
        for (final (icon, label, value) in rows) ...[
          Divider(
              height: 1,
              thickness: 1,
              color: p.ink.withValues(alpha: .08),
              indent: S.x5,
              endIndent: S.x5),
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: S.x5, vertical: S.x3),
            child: Row(children: [
              Icon(icon, size: I.lg, color: p.ink2),
              const SizedBox(width: S.x4),
              Expanded(
                child: Text(label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: name),
              ),
              const SizedBox(width: S.x2),
              Text(value, style: F.n17.copyWith(color: p.ink)),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// The card itself, for a readiness already worked out.
class TrainingReadinessView extends StatelessWidget {
  final TrainingReadiness r;
  const TrainingReadinessView(this.r, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final level = r.level;
    final weakest = r.weakest;
    final sentence = r.score == null
        ? 'It needs at least $kReadinessMinFactors of these to score.'
        : weakest == null
            ? 'Everything that feeds it is in good shape.'
            : 'Held back most by ${_factorRows[weakest]!.$3}.';

    return TrainingCard(
      title: 'Training readiness',
      onInfo: () => _info(c),
      head: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(r.score?.toString() ?? '--',
                style: F.n34.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            const SizedBox(width: S.x1),
            Text('of 100', style: F.cap.copyWith(color: p.ink2)),
          ],
        ),
        if (level != null) ...[
          const SizedBox(height: S.x1),
          Text(_levelWord(level),
              style: F.caps
                  .copyWith(color: p.ink2, fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: S.x2),
        Text(sentence,
            style: F.body.copyWith(color: p.ink2, fontWeight: FontWeight.w400)),
      ],
      rows: [
        for (final f in ReadinessFactor.values)
          (_factorRows[f]!.$2, _factorRows[f]!.$1, _valueOf(f)),
      ],
    );
  }

  String _valueOf(ReadinessFactor f) {
    if (f == ReadinessFactor.recoveryTime) {
      final h = r.recoveryHours;
      return h == null ? '--' : recoveryTimeText(h);
    }
    // The ratio the row is named for, not its 0–100 share of the score.
    if (f == ReadinessFactor.load) {
      final x = r.loadRatio;
      return x == null ? '--' : x.toStringAsFixed(2);
    }
    return r.factors[f]?.toString() ?? '--';
  }

  void _info(BuildContext c) {
    showInfoSheet(
      c,
      'Training readiness',
      'How ready today is for hard training, 0 to 100. Each row is one '
      'thing that feeds it, scored 0 to 100: last night’s sleep and the '
      'two nights before, your recovery, your HRV against its usual range, '
      'your load ratio (the last week’s load over the last six weeks’; up '
      'to 1.30 is productive, past it the score falls, to 0 at 2.00), your stress '
      'over the last three days, and the recovery time still owed from '
      'recent sessions. The score is their average, pulled toward the '
      'weakest, so one poor input holds the day back. A row with nothing '
      'stored is left out.',
    );
  }
}
