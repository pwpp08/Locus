// `get_intraday`: one or two days of a metric, minute by minute, for the coach.
//
// Stress is the Stress Monitor's own 0–3 score per minute, scored by the same
// `StressSource` the screen uses; heart rate is the day timeline's per-minute
// mean. Both are bucketed (5 minutes by default) so a day is 288 points, not
// 1,440. The rows are kept for `render` (a figure reads them through its
// query_id, never from the model's retelling), and what the model reads back
// is a summary: minutes at each level, the average, the peak and the hourly
// means. A day with nothing behind it says so; it is never filled in.

import 'dart:convert';

import '../compute/stress_monitor.dart' show StressDayInput, stressLevel;
import '../data/day_label.dart';
import '../data/local_repository.dart';
import '../ui2/screens/stress_monitor.dart' show StressSource;

/// What the Stress Monitor's number means, in words the model repeats.
const kStressScaleNote = 'Stress Monitor score per minute, 0 (calm) to 3 '
    '(highest): under 1 is low, 1 to 2 medium, 2 and over high. It compares '
    'heart rate and HRV with this person\'s own two-week baseline and takes '
    'motion out.';

/// A figure's fixed axis, for a query whose scale is not "whatever the data
/// spans".
typedef IntradayAxis = ({double min, double max, int ticks});

class IntradayResult {
  /// What goes back to the model.
  final String text;

  /// The rows a figure may draw (`time` plus one column per date), or null
  /// when there is nothing to draw.
  final List<Map<String, Object?>>? rows;
  final IntradayAxis? axis;
  final String unit;
  const IntradayResult(this.text, {this.rows, this.axis, this.unit = ''});
}

const _steps = [1, 5, 10, 15, 30, 60];
final _dayRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');

String clock(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

double _r(double v, int places) => double.parse(v.toStringAsFixed(places));

IntradayResult _say(String s) => IntradayResult(jsonEncode({'error': s}));

/// Reads [args] (`metric`, `dates`, `step_minutes`) for [repo]. Never throws
/// for a bad request: the reason goes back as the result.
Future<IntradayResult> coachIntraday(
  LocalRepository repo,
  Map<String, dynamic> args, {
  StressSource? stressSource,
  DateTime? now,
}) async {
  final metric = '${args['metric'] ?? ''}'.trim().toLowerCase();
  if (metric != 'stress' && metric != 'heart_rate') {
    return _say('metric must be "stress" (the Stress Monitor) or '
        '"heart_rate".');
  }
  final today = todayLabel(now);
  final raw = args['dates'] is List
      ? [for (final d in args['dates'] as List) '$d'.trim()]
      : args['date'] != null
          ? ['${args['date']}'.trim()]
          : [today];
  final dates = <String>[];
  for (final d in raw) {
    if (!_dayRe.hasMatch(d) || DateTime.tryParse(d) == null) {
      return _say('"$d" is not a day. Use YYYY-MM-DD (today is $today).');
    }
    if (d.compareTo(today) > 0) {
      return _say('$d has not happened yet (today is $today).');
    }
    if (!dates.contains(d)) dates.add(d);
  }
  if (dates.isEmpty || dates.length > 2) {
    return _say('Ask for one or two dates.');
  }
  final asked = (args['step_minutes'] as num?)?.toInt() ?? 5;
  final step = _steps.reduce(
      (a, b) => (a - asked).abs() <= (b - asked).abs() ? a : b);

  final source = stressSource ?? StressSource(repo);
  final days = <Map<String, Object?>>[];
  final columns = <String, List<double?>>{};
  for (final day in dates) {
    List<double?> perMinute;
    final info = <String, Object?>{'date': day};
    if (metric == 'stress') {
      final d = await source.load(day);
      if (d.baseline == null) {
        info['state'] = 'calibrating';
        info['usable_days'] = d.usableDays;
        info['why'] = 'The Stress Monitor needs a few days of recorded '
            'heart rate to learn this person\'s baseline first.';
        days.add(info);
        continue;
      }
      perMinute = d.scores;
      if (perMinute.every((s) => s == null)) {
        info['state'] = 'no_data';
        info['why'] = 'No heart rate was recorded that day.';
        days.add(info);
        continue;
      }
      info['minutes'] = {
        'low': d.minutes.low,
        'medium': d.minutes.medium,
        'high': d.minutes.high,
      };
    } else {
      Map<String, dynamic> t;
      try {
        t = await repo.getDayTimeline(day);
      } catch (_) {
        t = const {};
      }
      perMinute = t['date'] == day
          ? StressDayInput.fromTimeline(day, t).hr
          : List<double?>.filled(1440, null);
      if (perMinute.every((v) => v == null)) {
        info['state'] = 'no_data';
        info['why'] = 'No heart rate was recorded that day.';
        days.add(info);
        continue;
      }
    }

    // Bucket means.
    final places = metric == 'stress' ? 2 : 0;
    final buckets = <double?>[];
    for (var i = 0; i < 1440; i += step) {
      var n = 0;
      var sum = 0.0;
      for (var m = i; m < i + step && m < 1440; m++) {
        final v = perMinute[m];
        if (v == null) continue;
        n++;
        sum += v;
      }
      buckets.add(n == 0 ? null : _r(sum / n, places));
    }
    columns[day] = buckets;

    final scored = [for (final v in perMinute) ?v];
    info['state'] = 'ok';
    info['scored_minutes'] = scored.length;
    info['average'] = _r(scored.reduce((a, b) => a + b) / scored.length, places == 0 ? 0 : 2);
    var peak = 0;
    for (var i = 1; i < 1440; i++) {
      final v = perMinute[i];
      if (v != null && (perMinute[peak] == null || v > perMinute[peak]!)) {
        peak = i;
      }
    }
    info['peak'] = {
      'value': _r(perMinute[peak]!, places),
      'at': clock(peak),
    };
    if (metric == 'stress') {
      info['level_at_peak'] = stressLevel(perMinute[peak]!).name;
    }
    info['hourly_average'] = {
      for (var h = 0; h < 24; h++)
        clock(h * 60): () {
          final xs = [
            for (var m = h * 60; m < h * 60 + 60; m++) ?perMinute[m],
          ];
          return xs.isEmpty
              ? null
              : _r(xs.reduce((a, b) => a + b) / xs.length, places);
        }(),
    };
    days.add(info);
  }

  final drawable = columns.keys.toList();
  final rows = drawable.isEmpty
      ? null
      : [
          for (var i = 0; i < (1440 / step).ceil(); i++)
            {
              'time': clock(i * step),
              for (final d in drawable) d: columns[d]![i],
            },
        ];
  final text = jsonEncode({
    'metric': metric,
    'today': today,
    if (metric == 'stress') 'scale': kStressScaleNote,
    if (metric == 'heart_rate') 'unit': 'bpm, mean per $step-minute bucket',
    'step_minutes': step,
    'days': days,
    'chart': rows == null
        ? 'Nothing to draw: no data for the days asked.'
        : 'To draw it call render type "multi_series" (or "line" for one '
            'day) with data {query: <query_id>, x: "time", y: '
            '${jsonEncode(drawable)}, names: [<a plain name for each day>]}. '
            'The x axis is clock time; do not put the axis in the title.',
  });
  return IntradayResult(
    text,
    rows: rows,
    axis: metric == 'stress' ? (min: 0, max: 3, ticks: 4) : null,
    unit: metric == 'stress' ? '' : 'bpm',
  );
}
