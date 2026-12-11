// HORMONAL INSIGHTS settings: the master switch, the MODE (menstruating,
// pregnant, postpartum) with its confirm, GOAL, CONTRACEPTION TYPE, the cycle
// overlay switch, hiding scores after birth, privacy and previous
// pregnancies.

import 'package:flutter/material.dart';

import '../../data/hormonal_store.dart';
import '../profile/data.dart' show DataScreen;
import '../../theme/theme_switcher.dart' show themedRoute;
import '../screens/home_screen.dart' show go;
import '../ui2.dart';
import 'hi_kit.dart';
import 'hormonal_setup.dart' show openHormonalSetup;
import 'pregnancy.dart' show PregnancySetupScreen, PreviousPregnanciesScreen;

class HormonalSettingsScreen extends StatefulWidget {
  const HormonalSettingsScreen({super.key});

  @override
  State<HormonalSettingsScreen> createState() => _HormonalSettingsScreenState();
}

class _HormonalSettingsScreenState extends State<HormonalSettingsScreen> {
  late HormonalSettings _s = HormonalPrefs.settings;
  Pregnancy? _preg;

  @override
  void initState() {
    super.initState();
    HormonalStore.current().then((p) {
      if (mounted) setState(() => _preg = p);
    });
  }

  Future<void> _apply(HormonalSettings s) async {
    setState(() => _s = s);
    await applyHormonal(context, s);
  }

  static const _modeNames = {
    'menstruating': 'Menstruating',
    'pregnant': 'Pregnant',
    'postpartum': 'Postpartum',
  };

  static IconData _modeIcon(String m) => switch (m) {
        'menstruating' => LucideIcons.droplet,
        'pregnant' => LucideIcons.personStanding,
        _ => LucideIcons.baby,
      };

  Future<void> _mode() async {
    final options = [
      for (final m in _s.mode == 'postpartum'
          ? const ['postpartum', 'menstruating']
          : const ['menstruating', 'pregnant'])
        (m, _modeNames[m]!, _modeIcon(m)),
    ];
    final next =
        await showHiPick(context, title: 'Mode', options: options, current: _s.mode);
    if (next == null || !mounted) return;
    final yes = await showHiConfirm(context,
        title: 'Are you sure you want to switch to '
            '${_modeNames[next]!.toLowerCase()} mode?',
        body: next == 'pregnant'
            ? 'Switching modes will pause cycle insights until you switch '
                'back.'
            : 'Switching modes will end the current mode. Its record moves '
                'to Previous Pregnancies.',
        confirm: 'Switch mode',
        closeMark: true);
    if (!yes || !mounted) return;
    if (next == 'pregnant') {
      await Navigator.of(context).push<bool>(themedRoute(
          (_) => const PregnancySetupScreen(),
          name: 'PregnancySetupScreen'));
      if (!mounted) return;
      setState(() => _s = HormonalPrefs.settings);
      _preg = await HormonalStore.current();
      if (mounted) setState(() {});
      return;
    }
    // Back to a cycle: the pregnancy is kept, as a previous one.
    final p = await HormonalStore.current();
    if (p != null) {
      await HormonalStore.savePregnancy(p.copyWith(archived: true));
    }
    if (!mounted) return;
    await _apply(_s.copyWith(mode: 'menstruating'));
    if (mounted) setState(() => _preg = null);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final s = _s;
    Widget text(String t) => Padding(
          padding: const EdgeInsets.only(top: S.x3),
          child: Text(t, style: HI.body.copyWith(color: p.ink2)),
        );
    Widget toggle(String label, bool on, ValueChanged<bool> onChanged) => Row(
          children: [
            Expanded(
                child: Text(label.toUpperCase(),
                    style: HI.toggle.copyWith(color: p.ink))),
            HiSwitch(on: on, label: label, onChanged: onChanged),
          ],
        );
    return HiPage(
      title: 'Hormonal Insights',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, S.x10),
        children: [
          toggle('Hormonal Insights', s.on, (v) async {
            if (v && !s.setUp) {
              await openHormonalSetup(c);
              if (mounted) setState(() => _s = HormonalPrefs.settings);
              return;
            }
            _apply(s.copyWith(on: v));
          }),
          text('Learn how your body is impacted by your hormonal cycles with '
              'Hormonal Insights. Enable to receive tailored coaching based on '
              'your current life stage.'),
          if (s.on) ...[
            const SizedBox(height: S.x6 + S.x1),
            const HiSection('Mode'),
            const SizedBox(height: S.x4),
            HiOption(_modeNames[s.mode] ?? 'Menstruating',
                lead: Icon(_modeIcon(s.mode)), chevron: true, onTap: _mode),
            if (s.mode == 'menstruating') ...[
              const SizedBox(height: S.x8),
              const HiSection('Goal'),
              const SizedBox(height: S.x4),
              HiOption(goalLabel(s.goal), chevron: true, onTap: () async {
                final g = await showHiPick(c,
                    title: 'Goal',
                    options: [for (final (k, l) in kCycleGoals) (k, l, null)],
                    current: s.goal);
                if (g != null) _apply(_s.copyWith(goal: g));
              }),
              const SizedBox(height: S.x8),
              const HiSection('Contraception Type'),
              const SizedBox(height: S.x4),
              HiOption(contraceptionLabel(s.contraception),
                  chevron: true, onTap: () async {
                final k = await showHiPick(c,
                    title: 'Contraception Type',
                    options: [
                      for (final (k, l) in kContraception) (k, l, null)
                    ],
                    current: s.contraception);
                if (k != null) _apply(_s.copyWith(contraception: k));
              }),
              const SizedBox(height: S.x6 + S.x1),
              toggle('Show cycle overlay on trends', s.overlay,
                  (v) => _apply(s.copyWith(overlay: v))),
              text('See how your Locus data is impacted by your menstrual '
                  'cycle phase. Disable to remove cycle data from trend '
                  'graphs.'),
            ],
            if (s.mode == 'postpartum' && _preg != null) ...[
              const SizedBox(height: S.x8),
              toggle('Hide metrics', _preg!.hideMetrics, (v) async {
                final next = _preg!.copyWith(hideMetrics: v);
                await HormonalStore.savePregnancy(next);
                bumpHormonal();
                if (mounted) setState(() => _preg = next);
              }),
              text('Remove your sleep and recovery scores from Home while '
                  'you heal. Turn this off at any time.'),
            ],
          ],
          const SizedBox(height: S.x8),
          HiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Privacy', style: HI.rowText.copyWith(color: p.ink)),
                const SizedBox(height: S.x3),
                Text(
                    'We deeply care about your health—and that includes your '
                    'privacy. Your cycle and pregnancy data stays on this '
                    'phone. You can access or erase your data anytime, '
                    'ensuring you have control over your information.',
                    style: F.stNote.copyWith(color: p.ink2)),
                const SizedBox(height: S.x5),
                HiLink('Learn more', onTap: () => go(c, const DataScreen())),
              ],
            ),
          ),
          const SizedBox(height: S.x4),
          HiOption('Previous Pregnancies',
              chevron: true,
              onTap: () => go(c, const PreviousPregnanciesScreen())),
        ],
      ),
    );
  }
}
