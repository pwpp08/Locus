// A flame that is alive: owns the clock that [FlamePainter] reads, so the fire
// sways, breathes and glints. Stopped (drawn still) under reduced motion.

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../theme.dart';
import 'streak_flame.dart';

class FlameLife extends StatefulWidget {
  const FlameLife({
    super.key,
    required this.tier,
    required this.height,
    this.lit = true,
    this.glow = true,
  });

  final FlameTier tier;
  final double height;
  final bool lit;
  final bool glow;

  @override
  State<FlameLife> createState() => _FlameLifeState();
}

class _FlameLifeState extends State<FlameLife>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((t) => _t.value =
      t.inMicroseconds / Duration.microsecondsPerSecond);
  final _t = ValueNotifier<double>(0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final run = Motion.enabled(context) && widget.lit;
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didUpdateWidget(FlameLife old) {
    super.didUpdateWidget(old);
    didChangeDependencies();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(widget.height * widget.tier.aspect, widget.height),
      painter: FlamePainter(
        tier: widget.tier,
        lit: widget.lit,
        glow: widget.glow,
        phase: Motion.enabled(c) ? _t : null,
      ),
    ),
  );
}
