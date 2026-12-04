// WEIGHT OVER TIME — the weight chart is Trend View's own (`kWeightTrend`):
// the same columns of time, axes, readout, finger and 1W / 1M / 6M ranges as
// every other metric (the user, 2026-12-04: "should match our other charts").
// It draws the smoothed trend (`weightTrendEwma`) on the days a weight was
// logged, in the user's unit.

import 'package:flutter/material.dart';

import 'trend_view.dart' show TrendViewScreen, kWeightTrend;

class WeightTrendScreen extends StatelessWidget {
  const WeightTrendScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      TrendViewScreen(initial: kWeightTrend.id);
}
