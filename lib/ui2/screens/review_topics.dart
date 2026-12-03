// What the coach is told about each screen it reviews (coach_here.dart): the
// numbers the screen already shows, as plain lines, and nothing else. A line
// is left out when its number is missing, so the review never has a gap to
// fill with a guess.

import '../activity/catalogue.dart' show Activity;
import '../activity/day_strain.dart' show DayStrainData;
import '../activity/load_split.dart' show muscularShare;
import '../activity/summary.dart' show ActivityResult;
import 'coach_here.dart' show ReviewTopic;
import 'nap_detail.dart' show NapDetailData;
import 'sleep_detail.dart' show SleepData;

String _hm(num minutes) {
  final m = minutes.round();
  if (m < 60) return '$m min';
  final r = m % 60;
  return r == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h $r min';
}

String _clock(num epochSec) {
  final t = DateTime.fromMillisecondsSinceEpoch(epochSec.round() * 1000);
  return '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}

/// The night on screen.
ReviewTopic? sleepReviewTopic(SleepData d, String? day) {
  if (!d.hasNight) return null;
  final n = d.night;
  final shown = day ?? d.day;
  num? v(String k) => n[k] is num ? n[k] as num : null;
  final tst = v('duration_min')!;
  final eff = v('efficiency');
  final typical = d.tstHistory.isEmpty
      ? null
      : d.tstHistory.reduce((a, b) => a + b) / d.tstHistory.length;
  final lines = <String>[
    if (shown != null) 'Night ending $shown',
    if (v('onset_ts') != null && v('wake_ts') != null)
      'Slept ${_clock(v('onset_ts')!)} to ${_clock(v('wake_ts')!)}',
    'Time asleep: ${_hm(tst)}',
    if (d.lastNeedMin != null) 'Sleep need that night: ${_hm(d.lastNeedMin!)}',
    if (d.performance != null)
      'Sleep performance: ${d.performance!.round()} of 100',
    if (d.consistency != null)
      'Sleep consistency: ${d.consistency!.round()} of 100',
    if (eff != null) 'Sleep efficiency: ${(eff * 100).round()}%',
    if (v('deep_min') != null) 'Deep sleep: ${_hm(v('deep_min')!)}',
    if (v('rem_min') != null) 'REM sleep: ${_hm(v('rem_min')!)}',
    if (v('light_min') != null) 'Light sleep: ${_hm(v('light_min')!)}',
    if (v('awake_min') != null) 'Awake in bed: ${_hm(v('awake_min')!)}',
    if (typical != null)
      'Their average over the ${d.tstHistory.length} nights before: '
          '${_hm(typical)}',
  ];
  return ReviewTopic(
    key: 'sleep:${shown ?? 'last'}',
    title: 'Sleep review',
    question: 'How did I sleep?',
    facts: lines.join('\n'),
  );
}

/// A nap.
ReviewTopic? napReviewTopic(NapDetailData d) {
  final asleep = d.asleepShown;
  final lines = <String>[
    'Nap on ${d.day}, ${_clock(d.start)} to ${_clock(d.end)}',
    'Time in bed: ${_hm(d.inBedMin)}',
    if (asleep != null) 'Time asleep: ${_hm(asleep)}',
    if (d.avgHr != null) 'Average heart rate: ${d.avgHr} bpm',
    if (d.lowHr != null) 'Lowest heart rate: ${d.lowHr} bpm',
  ];
  return ReviewTopic(
    key: 'nap:${d.start}',
    title: 'Nap review',
    question: 'How was my nap?',
    facts: lines.join('\n'),
  );
}

/// A finished activity.
ReviewTopic? activityReviewTopic(ActivityResult r, Activity a) {
  final mins = r.duration.inMinutes;
  final zones = r.zoneMinutes.length == 5 ? r.zoneMinutes : null;
  final active = zones == null ? 0.0 : zones.fold<double>(0, (x, y) => x + y);
  final muscular = muscularShare(
      type: a.typeKey, strain: r.strain, activeMinutes: active);
  final lines = <String>[
    'Activity: ${a.name}',
    'Started ${r.start.year}-${r.start.month.toString().padLeft(2, '0')}-'
        '${r.start.day.toString().padLeft(2, '0')} '
        '${r.start.hour.toString().padLeft(2, '0')}:'
        '${r.start.minute.toString().padLeft(2, '0')}',
    'Length: ${_hm(mins)}',
    if (r.strain != null) 'Strain: ${r.strain!.toStringAsFixed(1)} of 21',
    if (r.avgHr != null) 'Average heart rate: ${r.avgHr} bpm',
    if (r.maxHr != null) 'Peak heart rate: ${r.maxHr} bpm',
    if (r.calories != null) 'Calories: ${r.calories}',
    if (zones != null)
      'Minutes in heart-rate zones 1 to 5: '
          '${[for (final z in zones) z.round()].join(', ')}',
    if (r.hrr60 != null) 'Heart rate fell ${r.hrr60} bpm in the minute after',
    if (muscular != null)
      'Load split: ${100 - (muscular * 100).round()}% cardio, '
          '${(muscular * 100).round()}% muscular',
    if (r.rpe != null) 'Their own effort rating: ${r.rpe} of 10',
  ];
  return ReviewTopic(
    key: 'activity:${r.sessionId ?? r.start.millisecondsSinceEpoch}',
    title: '${a.name} review',
    question: 'How did my ${a.name.toLowerCase()} go?',
    facts: lines.join('\n'),
  );
}

/// A day's strain.
ReviewTopic? strainReviewTopic(DayStrainData d) {
  final strain = d.strain;
  if (strain == null) return null;
  final day = d.day;
  final zones = d.zoneMin;
  final lines = <String>[
    if (day != null)
      'Day: ${day.year}-${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}',
    'Day strain: ${strain.toStringAsFixed(1)} of 21',
    if (d.peakHr != null) 'Peak heart rate: ${d.peakHr} bpm',
    if (d.wornMin != null) 'Worn for ${_hm(d.wornMin!)}',
    if (zones != null)
      'Minutes in heart-rate zones 1 to 5: ${zones.join(', ')}',
  ];
  return ReviewTopic(
    key: 'strain:${day?.millisecondsSinceEpoch ?? 'today'}',
    title: 'Strain review',
    question: 'How was my strain today?',
    facts: lines.join('\n'),
  );
}
