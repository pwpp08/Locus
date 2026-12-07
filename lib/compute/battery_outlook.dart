// battery_outlook.dart — will the band's battery last until the wake time?
//
// One yes/no for the Home card and the Sleep Planner ("charge before bed").
// The estimator is the notify/ one ([BatteryForecaster]: Theil-Sen over the
// current uninterrupted discharge run); this only decides what to do when it
// abstains and how much safety to ask for.

import '../notify/battery_forecast.dart';

/// ponytail: assumption. A WHOOP 4.0 is sold at about 4-5 days a charge, which
/// is roughly 0.9 %/h. 1.2 %/h (about 3.5 days) is used when the band has not
/// shown its own rate yet, so a guess errs towards a reminder, not a dead band.
const double kDefaultBandDrainPctPerHour = 1.2;

/// Land under this much at wake time and the night is called at risk (the
/// reading is a whole percent and the rate an estimate).
const double kBatteryMarginPct = 10.0;

/// True when the band is likely to be empty (or within [marginPct]) before
/// [wakeAt].
///
/// [pct] null (no reading yet) or [charging] ⇒ false: nothing is guessed, and
/// a band on the charger is the answer to the warning. The band's observed
/// rate ([samples], newest or oldest first) is used when the current
/// discharge run is long enough to give one; otherwise
/// [kDefaultBandDrainPctPerHour].
bool batteryWontLastUntil({
  required double? pct,
  required bool charging,
  required DateTime now,
  required DateTime wakeAt,
  List<BatterySample> samples = const [],
  double defaultDrain = kDefaultBandDrainPctPerHour,
  double marginPct = kBatteryMarginPct,
}) {
  if (pct == null || charging) return false;
  if (!wakeAt.isAfter(now)) return false;
  final f = const BatteryForecaster().forecast(
    samples: samples,
    now: now,
    wakeAt: wakeAt,
  );
  final rate = f.isUsable ? f.drainPctPerHour! : defaultDrain;
  final hours = wakeAt.difference(now).inSeconds / 3600.0;
  return pct - rate * hours <= marginPct;
}
