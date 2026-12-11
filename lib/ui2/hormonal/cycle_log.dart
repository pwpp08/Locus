// The cycle's logging pages: SYMPTOMS (flow, cervical mucus, physical and
// mood symptoms for one day), YOUR CYCLES with EDIT CYCLE / HIDE CYCLE,
// SYMPTOM PATTERNS and the cycle information page ("Cycles + Health").

import 'package:flutter/material.dart';

import '../../data/hormonal_store.dart';
import '../../hormonal/cycle_data.dart';
import '../../hormonal/cycle_model.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';
import 'hi_kit.dart';

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// A cycle's days tinted by phase: the strip under each cycle.
Widget cyclePhaseStrip(CycleModel m, Cycle c, {double? width}) {
  final days = c.length ?? daysBetween(c.start, _today()) + 1;
  return SizedBox(
    width: width ?? days * 7.0,
    child: HiTicks(
        days: days,
        height: S.x2 + S.half,
        tint: (i) => phaseColor(m.phaseOn(plusDays(c.start, i)))),
  );
}

// ───────────────────────────── SYMPTOMS ────────────────────────────────────

class CycleSymptomsScreen extends StatefulWidget {
  final DateTime? day;

  /// While pregnant there is no flow or mucus to log.
  final bool pregnancy;
  const CycleSymptomsScreen({super.key, this.day, this.pregnancy = false});

  @override
  State<CycleSymptomsScreen> createState() => _CycleSymptomsScreenState();
}

class _CycleSymptomsScreenState extends State<CycleSymptomsScreen> {
  late final DateTime _day = widget.day ?? _today();
  String? _flow, _mucus;
  final _symptoms = <String>{};
  final _scroll = ScrollController();
  final _keys = List.generate(4, (_) => GlobalKey());
  var _tab = 0;

  List<String> get _tabs => widget.pregnancy
      ? const ['Physical Symptoms', 'Mind & Mood']
      : const ['Flow', 'Cervical Mucus', 'Physical Symptoms', 'Mind & Mood'];

  @override
  void initState() {
    super.initState();
    CycleStore.log(dayKey(_day)).then((l) {
      if (!mounted) return;
      setState(() {
        _flow = l.flow;
        _mucus = l.mucus;
        _symptoms.addAll(l.symptoms);
      });
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jump(int i) {
    setState(() => _tab = i);
    final ctx = _keys[i].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: motion(context, Motion.base), curve: Ease.standard);
    }
  }

  Future<void> _save() async {
    await CycleStore.saveLog(DayLog(dayKey(_day),
        flow: _flow, mucus: _mucus, symptoms: _symptoms.toList()));
    bumpHormonal();
    if (!mounted) return;
    await showHiSaved(context);
    if (mounted) Navigator.of(context).pop(true);
  }

  static IconData _flowIcon(String k) => switch (k) {
        'none' => LucideIcons.droplet,
        'light' => LucideIcons.droplet,
        'spotting' => LucideIcons.dot,
        _ => LucideIcons.droplets,
      };

  static IconData _mucusIcon(String k) => switch (k) {
        'dry' => LucideIcons.minus,
        'egg_white' => LucideIcons.chevronsUpDown,
        'glue' => LucideIcons.layers,
        'creamy' => LucideIcons.waves,
        'watery' => LucideIcons.droplet,
        'pink' => LucideIcons.dot,
        _ => LucideIcons.circleSlash,
      };

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final sections = <Widget>[];
    var k = 0;
    if (!widget.pregnancy) {
      sections.add(Column(key: _keys[k++], children: [
        const HiSection('Period Flow'),
        const SizedBox(height: S.x8),
        for (final (key, name) in kFlows) ...[
          HiOption(name,
              plain: true,
              coral: true,
              lead: Icon(_flowIcon(key),
                  color: _flow == key && key != 'none' ? HI.menstrual : null),
              selected: _flow == key,
              onTap: () =>
                  setState(() => _flow = _flow == key ? null : key)),
          const SizedBox(height: S.x2),
        ],
      ]));
      sections.add(Column(key: _keys[k++], children: [
        const SizedBox(height: S.x8),
        const HiSection('Cervical Mucus'),
        const SizedBox(height: S.x8),
        for (final (key, name, sub) in kMucus) ...[
          HiOption(name,
              sub: sub,
              plain: true,
              lead: Icon(_mucusIcon(key)),
              selected: _mucus == key,
              onTap: () =>
                  setState(() => _mucus = _mucus == key ? null : key)),
          const SizedBox(height: S.x2),
        ],
      ]));
    }
    for (final (label, list) in [
      ('Physical Symptoms', kPhysicalSymptoms),
      ('Mind & Mood', kMoodSymptoms),
    ]) {
      sections.add(Column(key: _keys[k++], children: [
        if (k > 1) const SizedBox(height: S.x8),
        HiSection(label),
        const SizedBox(height: S.x8),
        for (final s in list) ...[
          HiCheckRow(s,
              on: _symptoms.contains(s),
              onChanged: (v) => setState(
                  () => v ? _symptoms.add(s) : _symptoms.remove(s))),
          const SizedBox(height: S.x2),
        ],
      ]));
    }
    return HiPage(
      title: 'Symptoms',
      lead: SwLead.close,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x1, S.x4, S.x4),
            child: Text(
                '${kWeekdays[_day.weekday - 1]}, ${shortMonth(_day.month)} '
                '${_day.day.toString().padLeft(2, '0')}',
                style: HI.h1.copyWith(color: p.ink)),
          ),
          SizedBox(
            height: S.x10 + S.x1,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              itemCount: _tabs.length,
              separatorBuilder: (_, _) => const SizedBox(width: S.x2),
              itemBuilder: (_, i) =>
                  HiChip(_tabs[i], on: _tab == i, onTap: () => _jump(i)),
            ),
          ),
          const SizedBox(height: S.x3),
          Expanded(
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x6),
              child: Column(children: sections),
            ),
          ),
        ],
      ),
      foot: HiButton('Save', filled: true, onTap: _save),
    );
  }
}

// ──────────────────────────── YOUR CYCLES ──────────────────────────────────

class YourCyclesScreen extends StatefulWidget {
  const YourCyclesScreen({super.key});

  @override
  State<YourCyclesScreen> createState() => _YourCyclesScreenState();
}

class _YourCyclesScreenState extends State<YourCyclesScreen> {
  CycleData? _d;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await CycleData.load();
    if (mounted) setState(() => _d = d);
  }

  Future<void> _edit(Cycle cy) async {
    final s = HormonalPrefs.settings;
    final key = dayKey(cy.start);
    final hidden = s.hidden.contains(key);
    final i = await showHiActions(context, rows: [
      (LucideIcons.pencil, 'Edit cycle'),
      (LucideIcons.eyeOff, hidden ? 'Show cycle' : 'Hide cycle'),
    ]);
    if (!mounted || i == null) return;
    if (i == 0) {
      final saved = await Navigator.of(context).push<bool>(themedRoute(
          (_) => EditCycleScreen(month: DateTime(cy.start.year, cy.start.month)),
          name: 'EditCycleScreen'));
      if (saved == true) _load();
      return;
    }
    final next = hidden
        ? [for (final h in s.hidden) if (h != key) h]
        : [...s.hidden, key];
    HormonalPrefs.save(s.copyWith(hidden: next));
    bumpHormonal();
    _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final d = _d;
    final hidden = HormonalPrefs.settings.hidden.toSet();
    final cycles = d == null ? const <Cycle>[] : d.model.cycles.reversed.toList();
    final byYear = <int, List<Cycle>>{};
    for (final cy in cycles) {
      (byYear[cy.start.year] ??= []).add(cy);
    }
    return HiPage(
      title: 'Your Cycles',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, S.x8),
        children: [
          if (d != null && cycles.isEmpty)
            Text('Log a period to see your cycles here.',
                style: HI.body.copyWith(color: p.ink2)),
          for (final e in byYear.entries) ...[
            Text('${e.key}', style: HI.h1.copyWith(color: p.ink)),
            const SizedBox(height: S.x3),
            HiCard(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x2, S.x4),
              child: Column(children: [
                for (final cy in e.value)
                  _CycleRow(
                    model: d!.model,
                    cycle: cy,
                    hidden: hidden.contains(dayKey(cy.start)),
                    onEdit: () => _edit(cy),
                  ),
              ]),
            ),
            const SizedBox(height: S.x6),
          ],
        ],
      ),
    );
  }
}

class _CycleRow extends StatelessWidget {
  final CycleModel model;
  final Cycle cycle;
  final bool hidden;
  final VoidCallback onEdit;
  const _CycleRow(
      {required this.model,
      required this.cycle,
      required this.hidden,
      required this.onEdit});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final cy = cycle;
    final days = cy.length ?? daysBetween(cy.start, _today()) + 1;
    final title = cy.current ? 'Current Cycle: $days Days' : '$days days';
    final sub = cy.current
        ? 'Started ${cy.start.day} ${shortMonth(cy.start.month)}'
        : '${cy.start.day} ${shortMonth(cy.start.month)} - '
            '${cy.end!.day} ${shortMonth(cy.end!.month)}';
    return Padding(
      padding: const EdgeInsets.only(top: S.x3, bottom: S.x3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: hidden
              ? Padding(
                  padding: const EdgeInsets.only(top: S.x2),
                  child: Text('$days days (Cycle hidden)',
                      style: HI.rowSub.copyWith(color: p.ink2)),
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: HI.rowText.copyWith(color: p.ink)),
                  const SizedBox(height: S.x1),
                  Text(sub, style: HI.rowSub.copyWith(color: p.ink2)),
                  const SizedBox(height: S.x2),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: LayoutBuilder(
                      builder: (_, box) => cyclePhaseStrip(model, cy,
                          width: (days * 8.0).clamp(0, box.maxWidth)),
                    ),
                  ),
                ]),
        ),
        Pressable(
          onTap: onEdit,
          semanticLabel: 'Edit cycle',
          child: SizedBox.square(
            dimension: S.tap,
            child: Icon(LucideIcons.pencil, size: I.md, color: p.ink),
          ),
        ),
      ]),
    );
  }
}

// ───────────────────────────── EDIT CYCLE ──────────────────────────────────

class EditCycleScreen extends StatefulWidget {
  final DateTime month;
  const EditCycleScreen({super.key, required this.month});

  @override
  State<EditCycleScreen> createState() => _EditCycleScreenState();
}

class _EditCycleScreenState extends State<EditCycleScreen> {
  late DateTime _month = widget.month;
  Set<String>? _start;
  final _days = <String>{};

  @override
  void initState() {
    super.initState();
    CycleStore.days().then((d) {
      if (!mounted) return;
      setState(() {
        _start = {...d.period};
        _days.addAll(d.period);
      });
    });
  }

  bool get _dirty =>
      _start != null &&
      (_start!.length != _days.length || !_start!.containsAll(_days));

  Future<void> _save() async {
    final yes = await showHiConfirm(context,
        title: 'Confirm cycle edits',
        body: 'Editing this cycle will adjust cycle phasing for this and '
            'possibly other cycles. Tap save to apply these changes.',
        confirm: 'Save',
        cancel: 'Close',
        cancelAsText: true);
    if (!yes) return;
    await CycleStore.setPeriodDays(_days);
    bumpHormonal();
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final now = _today();
    return HiPage(
      title: 'Edit Cycle',
      footSide: S.x10 + S.x1,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(S.x5, S.x2, S.x5, S.x6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Add or remove period data',
                style: HI.h1.copyWith(color: p.ink)),
            const SizedBox(height: S.x2),
            Text(
                'Tap any day to add menstruation. Tap again to remove. Split '
                'one cycle into two by logging menstruation mid-cycle, and '
                'Locus will update your cycle history and predictions.',
                style: F.stNote.copyWith(color: p.ink2)),
            const SizedBox(height: S.x8),
            HiMonth(
              compact: true,
              month: _month,
              last: now,
              marked: {for (final d in _days) dayOf(d)},
              onShift: (s) {
                final m = DateTime(_month.year, _month.month + s);
                if (m.isAfter(DateTime(now.year, now.month))) return;
                setState(() => _month = m);
              },
              onDay: (d) => setState(() {
                final k = dayKey(d);
                _days.contains(k) ? _days.remove(k) : _days.add(k);
              }),
            ),
          ],
        ),
      ),
      foot: HiButton('Save', rim: p.ink, onTap: _dirty ? _save : null),
    );
  }
}

// ─────────────────────────── SYMPTOM PATTERNS ──────────────────────────────

class SymptomPatternsScreen extends StatefulWidget {
  final bool lastThree;
  const SymptomPatternsScreen({super.key, this.lastThree = false});

  @override
  State<SymptomPatternsScreen> createState() => _SymptomPatternsScreenState();
}

class _SymptomPatternsScreenState extends State<SymptomPatternsScreen> {
  CycleData? _d;
  late var _three = widget.lastThree;

  @override
  void initState() {
    super.initState();
    CycleData.load().then((d) {
      if (mounted) setState(() => _d = d);
    });
  }

  @override
  Widget build(BuildContext c) {
    final d = _d;
    return HiPage(
      title: 'Symptom Patterns',
      body: d == null
          ? const SizedBox()
          : ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x8),
              children: [
                HiSegments(
                    labels: const ['Current Cycle', 'Last 3 Cycles'],
                    at: _three ? 1 : 0,
                    onChanged: (i) => setState(() => _three = i == 1)),
                const SizedBox(height: S.x6),
                ...symptomStrips(c, d, _three, header: true),
              ],
            ),
    );
  }
}

/// The span the symptom strips cover: the current cycle (and its expected
/// remainder), or the last three cycles; with the day index of today.
({DateTime start, int days, int today, List<Cycle> cycles}) symptomSpan(
    CycleModel m, bool three) {
  final today = _today();
  final all = m.cycles;
  if (all.isEmpty) {
    final start = plusDays(today, -(m.cycleLength - 1));
    return (start: start, days: m.cycleLength, today: m.cycleLength - 1,
        cycles: const []);
  }
  final take = three ? all.sublist((all.length - 3).clamp(0, all.length)) : [all.last];
  final start = take.first.start;
  final cur = all.last;
  final curLen = cur.length ??
      (daysBetween(cur.start, today) + 1 > m.cycleLength
          ? daysBetween(cur.start, today) + 1
          : m.cycleLength);
  final end = plusDays(cur.start, curLen - 1);
  return (
    start: start,
    days: daysBetween(start, end) + 1,
    today: daysBetween(start, today),
    cycles: take,
  );
}

/// "N Symptoms Logged", the phase strip and one row per symptom.
List<Widget> symptomStrips(BuildContext c, CycleData d, bool three,
    {bool header = false, int? limit}) {
  final p = P.of(c);
  final span = symptomSpan(d.model, three);
  final rows = <String, Set<int>>{};
  for (final l in d.logs.values) {
    final i = daysBetween(span.start, dayOf(l.date));
    if (i < 0 || i >= span.days) continue;
    for (final s in l.symptoms) {
      (rows[s] ??= {}).add(i);
    }
  }
  final list = [for (final e in rows.entries) (e.key, e.value)]
    ..sort((a, b) => b.$2.length.compareTo(a.$2.length));
  final shown = limit == null ? list : list.take(limit).toList();
  return [
    if (header) ...[
      Text('${list.length} ${list.length == 1 ? 'Symptom' : 'Symptoms'} Logged',
          style: HI.h1.copyWith(color: p.ink)),
      const SizedBox(height: S.x3),
    ],
    HiTicks(
      days: span.days,
      marker: span.today,
      height: S.x5,
      tint: (i) => phaseColor(d.model.phaseOn(plusDays(span.start, i))),
    ),
    if (header) ...[
      const SizedBox(height: S.x4),
      Container(height: S.hair, color: HI.rule),
    ],
    HiSymptomRows(days: span.days, marker: span.today, rows: shown),
  ];
}

// ──────────────────────────── CYCLES + HEALTH ──────────────────────────────

class CycleInfoScreen extends StatelessWidget {
  const CycleInfoScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget head(String t) => Padding(
          padding: const EdgeInsets.only(top: S.x8, bottom: S.x3),
          child: Text(t, style: HI.big.copyWith(color: p.ink)),
        );
    Widget body(String t) => Padding(
          padding: const EdgeInsets.only(bottom: S.x3),
          child: Text(t, style: HI.body.copyWith(color: p.ink2)),
        );
    Widget table(List<(String, bool)> rows) => HiCard(
          padding: const EdgeInsets.symmetric(horizontal: S.x5, vertical: S.x1),
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Container(height: S.hair, color: HI.rule),
              SizedBox(
                height: S.x12 + S.x1,
                child: Row(children: [
                  Expanded(
                      child: Text(rows[i].$1,
                          style: HI.rowText.copyWith(color: p.ink))),
                  HiPill(rows[i].$2 ? 'regular' : 'irregular',
                      kind: rows[i].$2 ? HiPillKind.good : HiPillKind.warn),
                ]),
              ),
            ],
          ]),
        );
    CyclePhase phase(int i) => i < 5
        ? CyclePhase.menstrual
        : i < 12
            ? CyclePhase.follicular
            : i < 15
                ? CyclePhase.ovulatory
                : CyclePhase.luteal;
    Widget strip(int days, [int skip = 0]) => SizedBox(
          width: days * 12.0,
          child: HiTicks(
              days: days,
              height: S.x3,
              tint: (i) => phaseColor(phase(i + skip))),
        );
    return HiPage(
      title: '',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(S.x5, S.x8, S.x5, S.x10),
        children: [
          Text('Cycles + Health', style: HI.big.copyWith(color: p.ink)),
          const SizedBox(height: S.x3),
          body('Many factors can influence your cycle, including diet, '
              'exercise, stress levels, and sleep quality. While irregular '
              'cycles can sometimes signal an underlying health condition, '
              'this isn’t always the case.'),
          body('Gaining a deeper understanding of the factors that impact '
              'your cycle is an empowering way to care for your overall '
              'well-being. If you’re curious or have questions about your '
              'cycle patterns, connecting with a healthcare provider can '
              'offer valuable clarity and guidance.'),
          head('Cycle Length'),
          Align(alignment: Alignment.centerLeft, child: strip(30)),
          const SizedBox(height: S.x4),
          body('Your cycle length is the number of days from the first day '
              'of one period to the first day of the next. We track this by '
              'counting from the first day of your period to the day before '
              'the next one begins.'),
          table(const [('21 - 35 days', true), ('<21 days', false),
              ('>35 days', false)]),
          head('Period Length'),
          Align(alignment: Alignment.centerLeft, child: strip(30)),
          const SizedBox(height: S.x4),
          body('Period length is the number of days your menstrual bleeding '
              'lasts, from the first day to the last, including light '
              'spotting.'),
          table(const [('≤7 days', true), ('>7 days', false)]),
          head('Cycle Variability'),
          for (final (n, skip) in const [(24, 1), (30, 0), (27, 1)]) ...[
            Align(alignment: Alignment.centerLeft, child: strip(n, skip)),
            const SizedBox(height: S.x3),
          ],
          const SizedBox(height: S.x2),
          body('Cycle variability is the difference in length between your '
              'menstrual cycles month to month. We measure this as the '
              'spread between your shortest and longest recent cycles.'),
          table(const [('≤7 days', true), ('>7 days', false)]),
        ],
      ),
    );
  }
}
