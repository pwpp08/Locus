// NOTICES AND LICENCES: what Locus is, who it is not, when anything leaves
// the phone, whose data and code it is built with, and the licence it is
// under. The full text of every open-source package's licence is one tap
// further, read from the licences Flutter bundles with the app.

import 'package:flutter/foundation.dart' show LicenseEntry, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';
import 'profile.dart' show SetRow, settingsGroup;

/// Where Locus's own source code is published, as its licence asks.
const kLocusSourceUrl = 'https://github.com/pwpp08/Locus';

class NoticesScreen extends StatelessWidget {
  const NoticesScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget para(String s) => Padding(
          padding: const EdgeInsets.only(bottom: S.x3),
          child: Text(s, style: F.body.copyWith(color: p.ink2, height: 1.5)),
        );
    Widget block(String title, List<String> lines) => Padding(
          padding: const EdgeInsets.only(bottom: S.x5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: F.caps.copyWith(color: p.ink3, letterSpacing: 1.2)),
            const SizedBox(height: S.x3),
            for (final l in lines) para(l),
          ]),
        );
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(S.gutter, 0, S.gutter, S.x16),
          children: [
            const NavBar('Notices and licences'),
            const SizedBox(height: S.x4),
            block('LOCUS', [
              'Locus turns what your wearable records into sleep, recovery, '
                  'strain and stress, on your phone. The band\'s data comes '
                  'over Bluetooth and is stored and worked out on this device. '
                  'You do not need an account to use it.',
            ]),
            block('NOT AFFILIATED', [
              'Locus is an independent app. It is not affiliated with, '
                  'sponsored by or endorsed by WHOOP, Inc. or by the maker of '
                  'any other device it can read. Their names are used only to '
                  'say which devices work with it, and no code, firmware or '
                  'artwork of theirs is part of it.',
            ]),
            block('WHEN DATA LEAVES YOUR PHONE', [
              'Only for something you turn on or ask for: the coach sends your '
                  'question and the figures it needs to the AI provider you set '
                  'up; a Locus account and the community share what you choose '
                  'to post; a route\'s map asks the map server for the tiles '
                  'around it; update checks and crash reports, when on, reach '
                  'their own servers. Each of these can be switched off in '
                  'Settings.',
            ]),
            block('DATA AND CONTENT', [
              'Exercise names, muscles and equipment: wger (wger.de), under '
                  'CC BY-SA 3.0, CC BY-SA 4.0 or CC0, each entry with its own '
                  'credits.',
              'Exercise photos and instructions: free-exercise-db, public '
                  'domain (Unlicense).',
              'Map data © OpenStreetMap contributors, under the Open Database '
                  'Licence. Map tiles by OpenFreeMap, in the OpenMapTiles '
                  'schema (© OpenMapTiles, CC BY 4.0).',
            ]),
            block('SOURCE CODE', [
              'Locus is free software under the GNU Affero General Public '
                  'License, version 3. Its source code is published, and it '
                  'builds on the open-source OpenStrap project.',
            ]),
            settingsGroup(c, 'More', [
              SetRow(LucideIcons.code, C.dialStrain, 'Source code',
                  value: 'GitHub',
                  onTap: () => launchUrl(Uri.parse(kLocusSourceUrl),
                      mode: LaunchMode.externalApplication)),
              SetRow(LucideIcons.scale, C.dialStrain, 'Open-source licences',
                  onTap: () => Navigator.of(c).push(themedRoute(
                      (_) => const OpenSourceLicences(),
                      name: 'OpenSourceLicences'))),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Every package the app is built with, by name; one opens its licence.
class OpenSourceLicences extends StatefulWidget {
  const OpenSourceLicences({super.key});

  @override
  State<OpenSourceLicences> createState() => _OpenSourceLicencesState();
}

class _OpenSourceLicencesState extends State<OpenSourceLicences> {
  /// Package → the text of each licence that names it.
  Map<String, List<String>>? _byPackage;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final out = <String, List<String>>{};
    await for (final LicenseEntry e in LicenseRegistry.licenses) {
      final text = e.paragraphs.map((p) => p.text).join('\n\n');
      for (final pkg in e.packages) {
        out.putIfAbsent(pkg, () => []).add(text);
      }
    }
    if (!mounted) return;
    setState(() => _byPackage = out);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final all = _byPackage;
    final names = all == null ? const <String>[] : (all.keys.toList()..sort());
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(S.gutter, 0, S.gutter, S.x16),
          children: [
            const NavBar('Open-source licences'),
            const SizedBox(height: S.x3),
            if (all == null)
              Padding(
                padding: const EdgeInsets.all(S.x6),
                child: Text('Reading…', style: F.body.copyWith(color: p.ink3)),
              )
            else ...[
              Text(
                  'Locus is built with ${names.length} open-source packages. '
                  'Their licences, in full:',
                  style: F.cap.copyWith(color: p.ink3, height: 1.4)),
              const SizedBox(height: S.x3),
              settingsGroup(c, 'Packages', [
                for (final n in names)
                  SetRow(LucideIcons.fileText, C.dialStrain, n,
                      keepCase: true,
                      value: '${all[n]!.length}',
                      onTap: () => Navigator.of(c).push(themedRoute(
                          (_) => _LicenceText(n, all[n]!),
                          name: 'LicenceText'))),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

class _LicenceText extends StatelessWidget {
  final String package;
  final List<String> texts;
  const _LicenceText(this.package, this.texts);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(S.gutter, 0, S.gutter, S.x16),
          children: [
            NavBar(package),
            const SizedBox(height: S.x3),
            for (var i = 0; i < texts.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: S.x4),
                  child: Container(height: S.hair, color: p.line),
                ),
              SelectableText(texts[i],
                  style: F.cap.copyWith(color: p.ink2, height: 1.5)),
            ],
          ],
        ),
      ),
    );
  }
}
