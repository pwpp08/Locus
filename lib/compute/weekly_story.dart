// weekly_story.dart — last week, in a few sentences of the person's own
// numbers: what changed most against their usual, what likely went with it,
// and one thing to try from their own behavior history.
//
// Templates over measured means, not generated prose: every figure in the
// story is one the patterns or Behavior Insights screens also show, and a
// week without enough days has no story at all.
//
// Pure and isolate-safe.

import 'behavior_impact.dart';
import 'personal_patterns.dart';

typedef WeeklyStory = ({String title, String body});

/// The Sunday that ended the last finished week (Monday to Sunday) before
/// [today]: on a Sunday the week is still running, so the one before.
DateTime lastFinishedSunday(DateTime today) {
  final back = today.weekday == DateTime.sunday ? 7 : today.weekday;
  return DateTime(today.year, today.month, today.day - back);
}

String _v(PatternMetric m, double v) => switch (m) {
      PatternMetric.recovery => '${v.round()}%',
      PatternMetric.sleep =>
        '${v.round() ~/ 60}h ${(v.round() % 60).toString().padLeft(2, '0')}m',
      PatternMetric.strain => v.toStringAsFixed(1),
    };

/// The story, or null with fewer than two of the week's metrics measured.
/// [lever] is the person's strongest unlocked behavior against Recovery.
WeeklyStory? weeklyStory(List<WeekVsUsual> week, {BehaviorImpact? lever}) {
  if (week.length < 2) return null;
  WeekVsUsual? of(PatternMetric m) =>
      week.where((w) => w.metric == m).firstOrNull;
  double size(WeekVsUsual w) => (w.week - w.usual).abs() / w.metric.minGap;
  // Recovery leads whenever it moved: it is the outcome the rest explain.
  final rec = of(PatternMetric.recovery);
  final top = rec != null && size(rec) >= 1
      ? rec
      : week.reduce((a, b) => size(b) > size(a) ? b : a);

  final parts = <String>[];
  String title;
  if (size(top) < 1) {
    title = 'A steady week';
    parts.add('Your Recovery, sleep and strain all sat close to your usual.');
  } else {
    final up = top.week > top.usual;
    title = switch ((top.metric, up)) {
      (PatternMetric.recovery, true) => 'Recovery on the rise',
      (PatternMetric.recovery, false) => 'Recovery dipped',
      (PatternMetric.sleep, true) => 'More sleep this week',
      (PatternMetric.sleep, false) => 'Shorter nights',
      (PatternMetric.strain, true) => 'A harder week',
      (PatternMetric.strain, false) => 'An easier week',
    };
    final name = switch (top.metric) {
      PatternMetric.recovery => 'Recovery',
      PatternMetric.sleep => 'sleep',
      PatternMetric.strain => 'strain',
    };
    parts.add('Your $name averaged ${_v(top.metric, top.week)} against your '
        'usual ${_v(top.metric, top.usual)}.');
    // What went with a change in Recovery, from the other two.
    if (top.metric == PatternMetric.recovery) {
      final strain = of(PatternMetric.strain), sleep = of(PatternMetric.sleep);
      final harder = strain != null &&
          (strain.week - strain.usual) * (up ? -1 : 1) >= strain.metric.minGap;
      final slept = sleep != null &&
          (sleep.week - sleep.usual) * (up ? 1 : -1) >= sleep.metric.minGap;
      if (slept) {
        parts.add('${up ? 'Longer' : 'Shorter'} nights went with it: '
            '${_v(PatternMetric.sleep, sleep.week)} against '
            '${_v(PatternMetric.sleep, sleep.usual)}.');
      } else if (harder) {
        parts.add('It followed ${up ? 'an easier' : 'a harder'} week: strain '
            '${_v(PatternMetric.strain, strain.week)} against '
            '${_v(PatternMetric.strain, strain.usual)}.');
      }
    }
  }
  final v = lever?.impact;
  if (lever != null && v != null && v.abs() >= 3) {
    parts.add(v < 0
        ? 'One thing to try: less of “${lever.title}”. Your Recovery averages '
            '${v.abs().round()} points lower after it.'
        : 'One thing to try: more of “${lever.title}”. Your Recovery averages '
            '${v.round()} points higher after it.');
  }
  return (title: title, body: parts.join(' '));
}
