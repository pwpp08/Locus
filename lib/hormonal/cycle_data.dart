// Everything the cycle screens draw, loaded once: the settings, the cycle
// model over the logged days, every day's flow / mucus / symptoms, and the
// four biometrics by day for Trends & Patterns.

import '../data/db.dart' show LocalDb;
import '../data/hormonal_store.dart';
import '../data/series_codec.dart';
import 'cycle_model.dart';

/// The biometrics Trends & Patterns can plot.
enum CycleMetric { skinTemp, rhr, hrv, recovery }

extension CycleMetricLabel on CycleMetric {
  String get label => switch (this) {
        CycleMetric.skinTemp => 'Skin Temp',
        CycleMetric.rhr => 'RHR',
        CycleMetric.hrv => 'HRV',
        CycleMetric.recovery => 'Recovery',
      };

  String get scalar => switch (this) {
        CycleMetric.skinTemp => 'skin_temp_dev_c',
        CycleMetric.rhr => 'rhr',
        CycleMetric.hrv => 'rmssd',
        CycleMetric.recovery => 'readiness',
      };
}

class CycleData {
  final HormonalSettings settings;
  final CycleModel model;

  /// Day logs by yyyy-MM-dd.
  final Map<String, DayLog> logs;

  /// Metric → day → value.
  final Map<CycleMetric, Map<String, double>> metrics;

  const CycleData(this.settings, this.model, this.logs, this.metrics);

  static Future<CycleData> load() async {
    final s = HormonalPrefs.settings;
    final days = await CycleStore.days();
    final model = CycleModel.from(
      period: days.period,
      ovulation: days.ovulation,
      hidden: s.hidden.toSet(),
      settingLength: s.cycleLength,
      phases: !contraceptionHormonal(s.contraception),
    );
    final logs = {for (final l in await CycleStore.logs()) l.date: l};
    final metrics = {for (final m in CycleMetric.values) m: <String, double>{}};
    try {
      for (final r in await LocalDb.recentDayResults(120)) {
        final b = SeriesCodec.decodePayloadJson(r['payload_json']);
        final sc = b?['scalars'];
        if (sc is! Map) continue;
        for (final m in CycleMetric.values) {
          final v = sc[m.scalar];
          if (v is num && v.isFinite) {
            metrics[m]!['${r['date']}'] = v.toDouble();
          }
        }
      }
    } catch (_) {}
    return CycleData(s, model, logs, metrics);
  }

  /// Every symptom logged in [cycles] (the current one, or the last three),
  /// with the days it was logged on, most logged first.
  List<(String, List<String>)> symptomCounts(List<Cycle> cycles) {
    final out = <String, List<String>>{};
    for (final c in cycles) {
      final end = c.end ?? DateTime.now();
      for (final l in logs.values) {
        final d = dayOf(l.date);
        if (d.isBefore(c.start) || d.isAfter(end)) continue;
        for (final s in l.symptoms) {
          (out[s] ??= []).add(l.date);
        }
      }
    }
    final list = [for (final e in out.entries) (e.key, e.value)]
      ..sort((a, b) => b.$2.length.compareTo(a.$2.length));
    return list;
  }
}
