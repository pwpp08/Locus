// Find my band: how near the band is, from its Bluetooth signal, and a buzz
// to hear it by.
//
// The signal is read off the live link once a second and smoothed: one read
// swings by 10 dB as a hand or a cushion passes, so the ring follows the
// trend, not the jitter. It needs the link; a band out of range or switched
// off has no signal to read, and the page says so.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/display_text.dart';
import '../../state/app_state.dart';
import '../ui2.dart';
import 'device_settings.dart' show BandArt;
import 'settings.dart' show settingsGround;

/// Signal at which the ring is empty, and at which it is full (dBm).
const double kFindFarDbm = -95, kFindNearDbm = -45;

/// How near [dbm] is, 0 (as far as the band can still be heard) to 1 (in the
/// same hand).
double findProximity(double dbm) =>
    ((dbm - kFindFarDbm) / (kFindNearDbm - kFindFarDbm)).clamp(0.0, 1.0);

/// [proximity] in words.
String findWords(double proximity) => proximity >= .75
    ? 'Right next to you'
    : proximity >= .5
        ? 'Close'
        : proximity >= .25
            ? 'Getting closer'
            : 'Far away';

/// Each new read's share of the smoothed signal.
const double _smooth = .35;

class FindBandScreen extends StatefulWidget {
  const FindBandScreen({super.key});

  @override
  State<FindBandScreen> createState() => _FindBandScreenState();
}

class _FindBandScreenState extends State<FindBandScreen> {
  Timer? _poll;
  double? _dbm;
  var _buzzing = false;

  @override
  void initState() {
    super.initState();
    _read();
    _poll = Timer.periodic(Motion.tick, (_) => _read());
  }

  Future<void> _read() async {
    final got = await context.read<AppState>().bandRssi();
    if (!mounted) return;
    setState(() {
      _dbm = got == null
          ? null
          : (_dbm == null ? got.toDouble() : _dbm! + _smooth * (got - _dbm!));
    });
  }

  Future<void> _buzz() async {
    if (_buzzing) return;
    setState(() => _buzzing = true);
    await context.read<AppState>().buzzBand();
    if (mounted) setState(() => _buzzing = false);
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final connected = context.select<AppState, bool>((a) => a.isConnected);
    return FindBandView(
      dbm: connected ? _dbm : null,
      connected: connected,
      onBuzz: connected && !_buzzing ? _buzz : null,
    );
  }
}

/// The page itself: the ring, the words, the buzz.
class FindBandView extends StatelessWidget {
  final double? dbm;
  final bool connected;
  final VoidCallback? onBuzz;
  const FindBandView(
      {super.key, this.dbm, this.connected = true, this.onBuzz});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final near = dbm == null ? null : findProximity(dbm!);
    final title = !connected
        ? uiText(c, 'Not in range')
        : near == null
            ? uiText(c, 'Listening for your band')
            : uiText(c, findWords(near));
    final about = !connected
        ? uiText(c,
            'Your band is out of range, switched off or flat. It connects again '
            'on its own once it is near: walk around with this page open.')
        : uiText(c,
            'Walk around with your phone. The ring fills as the band gets '
            'nearer. Buzz it to hear where it is.');
    // The ring and its words in the middle of the room under the title, the
    // button pinned at the foot, where a thumb finds it.
    return settingsGround(
      c,
      Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: NavBar(uiText(c, 'Find my band')),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: ST.margin),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
      Center(
        child: SizedBox.square(
          dimension: S.x16 * 3,
          child: Stack(alignment: Alignment.center, children: [
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: near ?? 0),
                duration: Motion.slow,
                builder: (_, v, _) => CustomPaint(
                  painter: Ring(v, C.dialStrain, p.track,
                      stroke: S.x3, solid: true),
                ),
              ),
            ),
            SizedBox.square(
              dimension: S.x16 + S.x10,
              child: Opacity(
                opacity: connected ? 1 : .35,
                child: const BandArt(),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: S.x6),
      Text(title,
          textAlign: TextAlign.center,
          style: F.t2.copyWith(color: p.ink)),
      const SizedBox(height: S.x1),
      Text(
        dbm == null ? ' ' : '${dbm!.round()} dBm',
        textAlign: TextAlign.center,
        style: F.num(F.cap).copyWith(color: p.ink3),
      ),
      const SizedBox(height: S.x4),
      Text(about,
          textAlign: TextAlign.center,
          style: F.body.copyWith(color: p.ink2, height: 1.4)),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              ST.margin, S.x4, ST.margin, S.x6),
          child: BigButton(uiText(c, 'Buzz my band'),
              icon: LucideIcons.vibrate, onTap: onBuzz),
        ),
      ]),
    );
  }
}
