// Setting up hormonal insights: the intro, the privacy page, "Are you
// pregnant?", then the seven menstrual-cycle steps (why, the story, the
// contraception, Health Connect, the last period, the typical length, the
// usual symptoms) and the done page. Answering YES hands over to the
// pregnancy setup.

import 'package:flutter/material.dart';

import '../../health/health_import_state.dart' show storeName;
import '../../data/hormonal_store.dart';
import '../../health/hc_cycle.dart';
import '../../health/health_read_access.dart' show healthSigned;
import '../../hormonal/cycle_model.dart' show dayKey;
import '../onboarding/setup_parts.dart' show SetupWheel, SetupWheels;
import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';
import 'hi_kit.dart';
import 'pregnancy.dart' show PregnancySetupScreen;

/// Pushes the setup; resolves true when it was finished.
Future<bool> openHormonalSetup(BuildContext c) async =>
    await Navigator.of(c).push<bool>(themedRoute(
        (_) => const HormonalSetupScreen(),
        name: 'HormonalSetupScreen')) ==
    true;

class HormonalSetupScreen extends StatefulWidget {
  /// The page to open on (the renders open each one).
  final int start;
  const HormonalSetupScreen({super.key, this.start = 1});

  @override
  State<HormonalSetupScreen> createState() => _HormonalSetupScreenState();
}

class _HormonalSetupScreenState extends State<HormonalSetupScreen> {
  // 0 intro, 1 data, 2 pregnant?, 3..9 steps 1..7, 10 done.
  late int _at = widget.start;
  String? _pregnant;
  String? _goal;
  String? _contraception;
  final _period = <DateTime>{};
  late DateTime _month =
      DateTime(DateTime.now().year, DateTime.now().month);
  int _length = 28;
  final _symptoms = <String>[];
  String? _imported;

  void _back() {
    if (_at <= 1) {
      Navigator.of(context).pop(false);
    } else {
      setState(() => _at -= _at == 7 && !healthSigned ? 2 : 1);
    }
  }

  void _next() => setState(() => _at += _at == 5 && !healthSigned ? 2 : 1);

  Future<void> _finish() async {
    final s = HormonalPrefs.settings.copyWith(
      on: true,
      setUp: true,
      mode: 'menstruating',
      goal: _goal ?? 'understand',
      contraception: _contraception ?? 'none',
      cycleLength: _length,
      typicalSymptoms: List.of(_symptoms),
    );
    if (_period.isNotEmpty) {
      final now = await CycleStore.days();
      await CycleStore.setPeriodDays(
          {...now.period, for (final d in _period) dayKey(d)});
    }
    if (!mounted) return;
    await applyHormonal(context, s);
    if (!mounted) return;
    await showHiSaved(context);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _connect() async {
    final n = await importCycleFromHealthConnect();
    if (!mounted) return;
    setState(() => _imported = n == null
        ? 'Locus may not read cycle data from $storeName yet. Allow it '
            'there, then try again.'
        : n == 0
            ? 'Connected. No period days were found in the last four months.'
            : 'Connected. $n period days were added from the last four '
                'months.');
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    const cycleTitle = 'Menstrual Cycle Insights';
    // Without a health store to connect to, step 4 is not there.
    String step(int n) => healthSigned
        ? 'Step $n of 7'
        : 'Step ${n > 4 ? n - 1 : n} of 6';
    Widget question(String q, String sub, List<Widget> options,
        {bool bottom = true}) {
      return LayoutBuilder(
        builder: (_, box) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              mainAxisAlignment:
                  bottom ? MainAxisAlignment.end : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: S.x4),
                Text(q, style: HI.q.copyWith(color: p.ink)),
                const SizedBox(height: S.x2),
                Text(sub, style: HI.body.copyWith(color: p.ink2)),
                const SizedBox(height: S.x6 + S.x1),
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) const SizedBox(height: S.x3),
                  options[i],
                ],
                const SizedBox(height: S.x8),
              ],
            ),
          ),
        ),
      );
    }

    Widget story(HiArtKind art, String title, String body) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(S.x8),
                child: ClipRRect(
                    borderRadius: R.rXxl, child: HiArt(art)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: HI.q.copyWith(color: p.ink)),
                  const SizedBox(height: S.x3),
                  Text(body, style: HI.body.copyWith(color: p.ink2)),
                  const SizedBox(height: S.x4),
                ],
              ),
            ),
          ],
        );

    Widget skip(VoidCallback go) => Column(children: [
          const SizedBox(height: S.x2),
          HiLink('Skip this', onTap: go),
        ]);

    switch (_at) {
      case 1:
        return HiPage(
          title: 'Hormonal Insights',
          onLead: _back,
          body: story(
              HiArtKind.privacy,
              'You Control Your Data',
              'We deeply care about your health—and that includes your '
                  'privacy. Your cycle data stays on this phone: you can '
                  'access or erase it anytime, ensuring you have control '
                  'over your information.'),
          foot: HiButton('Next',              filled: true, fill: HI.lavender, onTap: _next),
        );
      case 2:
        return HiPage(
          title: 'Hormonal Insights',
          onLead: _back,
          body: question(
            'Are you pregnant?',
            'Your response helps improve the accuracy of your menstrual '
                'data and insights.',
            [
              for (final (k, label, icon) in const [
                ('yes', 'Yes', LucideIcons.baby),
                ('no', 'No', LucideIcons.x),
                ('unsure', "I'm not sure", LucideIcons.minus),
              ])
                HiOption(label,
                    lead: Icon(icon),
                    selected: _pregnant == k,
                    onTap: () => setState(() => _pregnant = k)),
            ],
          ),
          foot: HiButton('Next',
              onTap: _pregnant == null
                  ? null
                  : () async {
                      if (_pregnant == 'yes') {
                        final done = await Navigator.of(c).push<bool>(
                            themedRoute((_) => const PregnancySetupScreen(),
                                name: 'PregnancySetupScreen'));
                        if (done == true && mounted) {
                          Navigator.of(context).pop(true);
                        }
                      } else {
                        _next();
                      }
                    }),
        );
      case 3:
        return HiPage(
          title: cycleTitle,
          step: step(1),
          onLead: _back,
          body: question(
            'Why are you interested in tracking your cycle?',
            'Tailor your experience based on your motivation.',
            [
              for (final (k, label) in kCycleGoals)
                HiOption(label,
                    selected: _goal == k,
                    onTap: () => setState(() => _goal = k)),
            ],
          ),
          foot: HiButton('Next', onTap: _goal == null ? null : _next),
        );
      case 4:
        return HiPage(
          title: cycleTitle,
          step: step(2),
          onLead: _back,
          body: story(
              HiArtKind.calendar,
              'Your cycle tells a story',
              'Uncover the connections between your symptoms, cycle, and '
                  'physiological data. Use it to feel in control of your '
                  'hormonal and reproductive health.'),
          foot: HiButton('Next', onTap: _next),
        );
      case 5:
        return HiPage(
          title: cycleTitle,
          step: step(3),
          onLead: _back,
          body: question(
            'What form of contraception are you using?',
            'Your response helps improve the accuracy of your menstrual '
                'data and insights.',
            [
              for (final (k, label) in kContraception)
                HiOption(label,
                    selected: _contraception == k,
                    onTap: () => setState(() => _contraception = k)),
            ],
            bottom: false,
          ),
          foot: HiButton('Next',
              filled: _contraception != null,
              onTap: _contraception == null ? null : _next),
        );
      case 6:
        return HiPage(
          title: cycleTitle,
          step: step(4),
          onLead: _back,
          footSide: S.x8 + S.x1,
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(),
                Text('Connect to $storeName',
                    style: HI.q.copyWith(color: p.ink)),
                const SizedBox(height: S.x2),
                Text(
                    'Connect your cycle tracking data from $storeName to '
                    'enhance your menstrual cycle insights.',
                    style: HI.body.copyWith(color: p.ink2)),
                const SizedBox(height: S.x12 + S.x2),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(
                      S.x4, S.x4, S.x4, S.x1),
                  decoration: const BoxDecoration(
                      color: HI.connect, borderRadius: R.rLg),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(LucideIcons.link,
                          size: I.sm, color: HI.ovulatory),
                      const SizedBox(width: S.x3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                _imported ??
                                    'Sync up to four months of historical '
                                        'data and any future entries.',
                                style: F.stNote
                                    .copyWith(color: HI.ovulatory)),
                            HiLink('Connect now', small: true, onTap: _connect),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: S.x4),
              ],
            ),
          ),
          foot: HiButton('Next', onTap: _next),
        );
      case 7:
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        return HiPage(
          title: cycleTitle,
          step: step(5),
          onLead: _back,
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('When was your last period?',
                    style: HI.q.copyWith(color: p.ink)),
                const SizedBox(height: S.x2),
                Text('Tap the days of your last period to log it.',
                    style: HI.body.copyWith(color: p.ink2)),
                const SizedBox(height: S.x6),
                HiMonth(
                  month: _month,
                  withYear: true,
                  last: today,
                  marked: _period,
                  onShift: (d) {
                    final m = DateTime(_month.year, _month.month + d);
                    if (m.isAfter(DateTime(now.year, now.month))) return;
                    setState(() => _month = m);
                  },
                  onDay: (d) => setState(() =>
                      _period.contains(d) ? _period.remove(d) : _period.add(d)),
                ),
              ],
            ),
          ),
          footGap: 0,
          foot: Column(mainAxisSize: MainAxisSize.min, children: [
            HiButton('Next', onTap: _next),
            skip(() {
              _period.clear();
              _next();
            }),
          ]),
        );
      case 8:
        return HiPage(
          title: cycleTitle,
          step: step(6),
          onLead: _back,
          footSide: S.x8 + S.x1,
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: S.x16 + S.x4),
                Text("What's your typical cycle length?",
                    style: HI.q.copyWith(color: p.ink)),
                const SizedBox(height: S.x2),
                Text(
                    'Your cycle length is the first day of your last period '
                    'to the first day of your next one.',
                    style: HI.body.copyWith(color: p.ink2)),
                const SizedBox(height: S.x4),
                Text(
                    "We use this to predict your next period. If you're not "
                    'sure, skip it and we will use clinical standards and '
                    'the periods you log to predict this for you.',
                    style: HI.body.copyWith(color: p.ink2)),
                const Spacer(),
                LayoutBuilder(
                  builder: (_, box) => SetupWheels(
                    height: 210,
                    bandHeight: S.x10 + S.x2,
                    bandRadius: R.rSm,
                    wheels: [
                      SetupWheel(
                        count: 25,
                        initial: _length - 21,
                        width: box.maxWidth,
                        rowHeight: S.x10 + S.x1,
                        label: (i) => '${i + 21} Days',
                        onChanged: (i) => _length = i + 21,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
              ],
            ),
          ),
          footGap: 0,
          foot: Column(mainAxisSize: MainAxisSize.min, children: [
            HiButton('Next', onTap: _next),
            skip(() {
              _length = 28;
              _next();
            }),
          ]),
        );
      default:
        return HiPage(
          title: cycleTitle,
          step: step(7),
          onLead: _back,
          footSide: S.x8 + S.x1,
          body: LayoutBuilder(
            builder: (_, box) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Which cycle symptoms do you typically experience?',
                        style: HI.q.copyWith(color: p.ink)),
                    const SizedBox(height: S.x2),
                    Text(
                        'Select up to five symptoms to automatically add to '
                        'your journal.',
                        style: HI.body.copyWith(color: p.ink2)),
                    const SizedBox(height: S.x5),
                    Wrap(spacing: S.x3, runSpacing: S.x3, children: [
                      for (final s in kSetupSymptoms)
                        HiChip(s,
                            on: _symptoms.contains(s),
                            fill: HI.lavender,
                            onTap: () => setState(() {
                                  if (_symptoms.contains(s)) {
                                    _symptoms.remove(s);
                                  } else if (_symptoms.length < 5) {
                                    _symptoms.add(s);
                                  }
                                })),
                    ]),
                    const SizedBox(height: S.x4),
                  ],
                ),
              ),
            ),
          ),
          footGap: 0,
          foot: Column(mainAxisSize: MainAxisSize.min, children: [
            HiButton('Next', onTap: _symptoms.isEmpty ? null : _finish),
            skip(() {
              _symptoms.clear();
              _finish();
            }),
          ]),
        );
    }
  }
}
