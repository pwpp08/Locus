// Home's first card while nothing is paired: the way to a device, in the
// timeline card's look (a caps title, two lines, a way in), not a dashed
// status card. Once anything is paired it is gone; the calibration card
// below says what to do next.

import 'package:flutter/material.dart';

import '../../pairing/device_picker.dart' show DevicePickerScreen;
import '../../ui2.dart';
import '../home_screen.dart' show go;

class ConnectDeviceCard extends StatelessWidget {
  const ConnectDeviceCard({super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    void open() => go(c, const DevicePickerScreen());
    return Surface(
      pad: const EdgeInsets.all(S.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CONNECT A DEVICE',
                  style: F.caps
                      .copyWith(color: p.ink, fontWeight: FontWeight.w800)),
              const SizedBox(height: S.x2),
              Text(
                  'Pair your band, or a ring, watch or strap you already '
                  'wear, and Locus starts measuring tonight.',
                  style: F.cap.copyWith(color: p.ink2)),
            ]),
          ),
          const SizedBox(width: S.x4),
          Container(
            width: S.x12,
            height: S.x12,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.card2, shape: BoxShape.circle),
            child: DeviceIcon(DeviceKind.band, size: I.lg, color: p.ink),
          ),
        ]),
        const SizedBox(height: S.x4),
        BigButton('Get started',
            icon: LucideIcons.bluetooth, compact: true, fill: true, onTap: open),
      ]),
    );
  }
}
