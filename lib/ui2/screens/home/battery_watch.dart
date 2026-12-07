// Asks the question the "charge before bed" marks share: will the band last
// until [wakeMin]? Reads the band's battery off the app state and its recent
// readings off the database, once per wake time; nothing known, nothing shown.

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../compute/battery_outlook.dart';
import '../../../data/db.dart' show LocalDb;
import '../../../notify/battery_forecast.dart';
import '../../../state/app_state.dart';

class BatteryWatch extends StatefulWidget {
  /// The wake time, minute of day. Null: no night to plan for.
  final int? wakeMin;
  final Widget Function(BuildContext context, bool wontLast) builder;

  const BatteryWatch({super.key, required this.wakeMin, required this.builder});

  @override
  State<BatteryWatch> createState() => _BatteryWatchState();
}

class _BatteryWatchState extends State<BatteryWatch> {
  bool _low = false;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(BatteryWatch old) {
    super.didUpdateWidget(old);
    if (old.wakeMin != widget.wakeMin) _ask();
  }

  Future<void> _ask() async {
    final wake = widget.wakeMin;
    var low = false;
    if (wake != null) {
      try {
        final dev = context.read<AppState>().device;
        final now = DateTime.now();
        final rows = await LocalDb.recentBandBatterySamples(limit: 400);
        low = batteryWontLastUntil(
          pct: dev.batteryPct,
          charging: dev.charging == true,
          now: now,
          wakeAt: BatteryForecaster.nextWakeTime(now, wake),
          samples: [
            for (final r in rows)
              if (r['battery_pct'] != null && r['ts'] != null)
                BatterySample(
                  tsSec: (r['ts'] as num).toInt(),
                  pct: (r['battery_pct'] as num).toDouble(),
                  charging: (r['charging'] as num?)?.toInt() == 1,
                ),
          ],
        );
      } catch (_) {
        // No app state or database (a gallery, a test): nothing to warn of.
      }
    }
    if (mounted && low != _low) setState(() => _low = low);
  }

  @override
  Widget build(BuildContext c) => widget.builder(c, _low);
}
