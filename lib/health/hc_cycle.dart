// Period days from Health Connect: the hormonal-insights setup's "Connect"
// step. Any app that logs a cycle (a period tracker, Samsung Health, Google
// Fit) writes menstruation flow there; this reads up to four months of it and
// marks each day with a light, medium or heavy flow as a period day. Spotting
// and "no flow" are not period days. Nothing is written back.

import 'package:health/health.dart';

import '../data/hormonal_store.dart';
import '../hormonal/cycle_model.dart' show dayKey;
import 'health_read_access.dart';

/// How far back the import reads: four months, as the setup says.
const int kCycleImportDays = 122;

/// Asks for access and imports. Returns the number of period days found, or
/// null when access was refused or Health Connect is not there.
Future<int?> importCycleFromHealthConnect() async {
  final h = Health();
  const types = [HealthDataType.MENSTRUATION_FLOW];
  if (!await requestAnyHealthRead(h, types)) return null;
  final end = DateTime.now();
  final points = await readEachHealthType(h,
      types: types,
      start: end.subtract(const Duration(days: kCycleImportDays)),
      end: end);
  final days = <String>{};
  for (final p in points) {
    final v = p.value;
    if (v is! MenstruationFlowHealthValue) continue;
    final f = v.flow;
    if (f == MenstrualFlow.light ||
        f == MenstrualFlow.medium ||
        f == MenstrualFlow.heavy) {
      days.add(dayKey(p.dateFrom.toLocal()));
    }
  }
  if (days.isEmpty) return 0;
  final now = await CycleStore.days();
  await CycleStore.setPeriodDays({...now.period, ...days});
  return days.length;
}
