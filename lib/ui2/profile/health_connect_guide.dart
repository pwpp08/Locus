// A device read through Health Connect (the Fitbit Air first): no Bluetooth step. Google Health
// owns the Air and writes what it measures to Health Connect; Locus reads that
// back as a wearable of its own (`health/hc_wearable.dart`).

import 'package:flutter/material.dart';

import '../../health/health_import_state.dart' show storeName;
import '../../l10n/display_text.dart';
import '../screens/watch_compare_screen.dart' show WatchCompareScreen;
import '../ui2.dart';
import 'hc_connect.dart';
import 'profile.dart';

/// The package the Air's app writes to Health Connect under.
const String kFitbitAirPackage = 'com.fitbit.FitbitMobile';

class HealthConnectGuideScreen extends StatelessWidget {
  /// The device as people call it, and the package its app writes under.
  final String name, package;
  const HealthConnectGuideScreen(
      {super.key, this.name = 'Fitbit Air', this.package = kFitbitAirPackage});

  @override
  Widget build(BuildContext c) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(uiText(c, name),
                sub: uiText(c, 'Through $storeName')),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
              children: [
                HcConnectCard(package),
                const SizedBox(height: S.x4),
                BigButton(uiText(c, 'Open watch comparison'),
                    soft: true,
                    icon: LucideIcons.chartLine,
                    onTap: () => goto(c, const WatchCompareScreen())),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
