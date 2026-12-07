// ACTIVITY GOALS: the editor behind Plan Details' Activities, and the sheet that
// picks them. An activity goal is met on each day something of that kind is
// logged (or a nap is taken), so the choice is a kind and a number of days a
// week. The sheet is the Behaviors one's sibling: search, a tab per group,
// chosen above not chosen.

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../compute/weekly_plan.dart';
import '../activity/catalogue.dart'
    show
        Activity,
        activityByName,
        activityLibrary,
        allActivities,
        kUnknownActivityIcon;
import '../screens/journal_compose.dart' show JournalPillButton;
import '../screens/select_behaviors_sheet.dart' show BehaviorPickRow;
import '../ui2.dart';
import 'plan_data.dart';
import 'plan_details_screen.dart' show PlanAddBox;
import 'plan_parts.dart';

IconData _iconOf(String type) => type == kNapGoal
    ? LucideIcons.bed
    : (activityByName(type)?.icon ?? kUnknownActivityIcon);

class ActivityGoalsScreen extends StatefulWidget {
  const ActivityGoalsScreen({super.key, required this.goals});
  final List<ActivityGoal> goals;

  @override
  State<ActivityGoalsScreen> createState() => _ActivityGoalsScreenState();
}

class _ActivityGoalsScreenState extends State<ActivityGoalsScreen> {
  late final List<ActivityGoal> _goals = [...widget.goals];

  Future<void> _add() async {
    final next = await openSelectActivities(context, [
      for (final g in _goals) g.type,
    ]);
    if (next == null || !mounted) return;
    setState(() {
      _goals.removeWhere((g) => !next.contains(g.type));
      for (final k in next) {
        if (!_goals.any((g) => g.type == k)) _goals.add(ActivityGoal(k));
      }
    });
  }

  @override
  Widget build(BuildContext c) {
    return PlanPage(
      title: 'Activity goals',
      topGap: S.x4 + S.hair,
      footer: PlanButton(
        'Save activities',
        onTap: () => Navigator.of(c).pop(List<ActivityGoal>.of(_goals)),
      ),
      children: [
        const SizedBox(height: S.x1),
        Semantics(
          header: true,
          child: Text(
            'Set Your Weekly Activity Goals',
            style: PL.title.copyWith(color: PL.ink),
          ),
        ),
        const SizedBox(height: S.x2),
        Text(
          'A day counts when you log that activity, or take a nap. Choose '
          'how many days a week to aim for.',
          style: PL.lede.copyWith(color: PL.lead),
        ),
        const SizedBox(height: S.x6),
        for (var i = 0; i < _goals.length; i++) ...[
          _ActivityCard(
            goal: _goals[i],
            onDays: (d) =>
                setState(() => _goals[i] = _goals[i].copyWith(days: d)),
            onRemove: () => setState(() => _goals.removeAt(i)),
          ),
          const SizedBox(height: S.x3),
        ],
        PlanAddBox(label: 'Add activities', onTap: _add),
      ],
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.goal,
    required this.onDays,
    required this.onRemove,
  });
  final ActivityGoal goal;
  final ValueChanged<int> onDays;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext c) {
    final name = planActivityName(goal.type);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(PL.cardPad),
      decoration: const BoxDecoration(
        borderRadius: PL.rCard,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [PL.behTop, PL.behFoot],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_iconOf(goal.type), size: I.md, color: PL.ink),
              const SizedBox(width: S.x3),
              Expanded(
                child: Text(
                  name.toUpperCase(),
                  style: PL.caps.copyWith(color: PL.ink),
                ),
              ),
              Pressable(
                onTap: onRemove,
                semanticLabel: 'Remove $name',
                child: const Icon(LucideIcons.x, size: I.md, color: PL.label),
              ),
            ],
          ),
          const SizedBox(height: S.x4),
          Row(
            children: [
              Expanded(
                child: Text(
                  'DAYS PER WEEK',
                  style: PL.capsSmall.copyWith(color: PL.ink),
                ),
              ),
              Text(
                '${goal.days} ${goal.days == 1 ? 'DAY' : 'DAYS'}',
                style: PL.capsSmall.copyWith(color: PL.doIt),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          Row(
            children: [
              for (var d = 1; d <= kPlanWeekDays; d++) ...[
                if (d > 1) const SizedBox(width: S.x2),
                Expanded(
                  child: Pressable(
                    onTap: () => onDays(d),
                    semanticLabel: '$d days a week',
                    child: Container(
                      constraints: const BoxConstraints(minHeight: PL.dayChipH),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: d == goal.days ? PL.doIt : PL.dayChip,
                        borderRadius: PL.rSlot,
                      ),
                      child: Text(
                        '$d',
                        style: PL.goal.copyWith(
                          color: d == goal.days ? PL.onAccent : PL.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// ── the sheet ──────────────────────────────────────────────────────────────

/// Opens SELECT ACTIVITIES over [selected]; returns the new choice, or null
/// when it was closed without saving.
Future<List<String>?> openSelectActivities(
  BuildContext c,
  List<String> selected,
) => AppSheet.open<List<String>>(
  c,
  scroll: true,
  bare: true,
  scrim: JC.scrim,
  builder: (_) => SelectActivitiesSheet(
    top: MediaQuery.paddingOf(c).top + JC.sheetTop,
    selected: selected,
  ),
);

typedef _Pick = ({String key, String name, String group, IconData icon});

class SelectActivitiesSheet extends StatefulWidget {
  const SelectActivitiesSheet({
    super.key,
    required this.selected,
    this.top = JC.sheetTop,
  });
  final List<String> selected;
  final double top;

  @override
  State<SelectActivitiesSheet> createState() => _SelectActivitiesSheetState();
}

class _SelectActivitiesSheetState extends State<SelectActivitiesSheet> {
  late final List<String> _selected = [...widget.selected];
  final _search = TextEditingController();
  String? _tab;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static List<_Pick> get _all {
    final out = <_Pick>[
      (key: kNapGoal, name: 'Nap', group: 'Sleep', icon: LucideIcons.bed),
    ];
    final seen = <String>{};
    for (final g in activityLibrary) {
      for (final a in g.items) {
        if (seen.add(a.typeKey)) {
          out.add((key: a.typeKey, name: a.name, group: g.name, icon: a.icon));
        }
      }
    }
    for (final Activity a in allActivities) {
      if (seen.add(a.typeKey)) {
        out.add((key: a.typeKey, name: a.name, group: 'Custom', icon: a.icon));
      }
    }
    return out;
  }

  List<String> get _groups => [
    'Sleep',
    for (final g in activityLibrary) g.name,
    if (allActivities.any(
      (a) => !activityLibrary.any(
        (g) => g.items.any((i) => i.typeKey == a.typeKey),
      ),
    ))
      'Custom',
  ];

  List<_Pick> get _shown {
    final q = _search.text.trim().toLowerCase();
    final out = [
      for (final p in _all)
        if (q.isNotEmpty
            ? p.name.toLowerCase().contains(q) ||
                  p.group.toLowerCase().contains(q)
            : _tab == null || p.group == _tab)
          p,
    ];
    return out..sort((a, b) => a.name.compareTo(b.name));
  }

  void _toggle(String k) => setState(
    () => _selected.contains(k) ? _selected.remove(k) : _selected.add(k),
  );

  @override
  Widget build(BuildContext c) {
    final mq = MediaQuery.of(c);
    final shown = _shown;
    final on = [
      for (final p in shown)
        if (_selected.contains(p.key)) p,
    ];
    final off = [
      for (final p in shown)
        if (!_selected.contains(p.key)) p,
    ];
    final searching = _search.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        height: mq.size.height - widget.top,
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: JC.sheetColors,
            stops: JC.sheetStops,
          ),
        ),
        child: Column(
          children: [
            const SizedBox(height: S.x4 + S.x1 / 2 + S.hair),
            Container(
              width: JC.grabW,
              height: JC.grabH,
              decoration: const BoxDecoration(
                color: JC.grab,
                borderRadius: R.rPill,
              ),
            ),
            const SizedBox(height: S.x6 + S.hair / 4),
            Semantics(
              header: true,
              child: Text(
                'SELECT ACTIVITIES',
                style: JC.title.copyWith(color: JC.ink),
              ),
            ),
            const SizedBox(height: S.x6 - S.hair),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: JC.gutter + S.hair,
              ),
              child: Container(
                height: JC.searchH,
                decoration: BoxDecoration(
                  color: JC.search,
                  borderRadius: JC.rSearch,
                  border: Border.all(color: JC.searchEdge, width: S.hair),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: S.x3 + S.x1),
                    const Icon(LucideIcons.search, size: I.lg, color: JC.ink),
                    const SizedBox(width: S.x5),
                    Expanded(
                      child: AppField(
                        controller: _search,
                        bare: true,
                        hint: 'Search for Activities',
                        semanticLabel: 'Search for Activities',
                        textStyle: JC.searchText,
                        textInputAction: TextInputAction.search,
                      ),
                    ),
                    const SizedBox(width: S.x4),
                  ],
                ),
              ),
            ),
            const SizedBox(height: S.x4 + S.half),
            SizedBox(
              height: S.tap,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: JC.gutter),
                children: [
                  for (final t in <String?>[null, ..._groups])
                    Builder(
                      builder: (tc) => Pressable(
                        semanticLabel: t ?? 'All',
                        onTap: () {
                          setState(() {
                            _tab = t;
                            _search.clear();
                          });
                          unawaited(
                            Scrollable.ensureVisible(
                              tc,
                              alignment: .5,
                              duration: motion(c, Motion.base),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: JC.tabPad,
                          ),
                          child: _Tab(
                            label: (t ?? 'All').toUpperCase(),
                            active: !searching && t == _tab,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: JC.gutter),
                children: [
                  const SizedBox(height: S.x8),
                  if (on.isNotEmpty) ...[
                    const _Label('CURRENTLY SELECTED'),
                    const SizedBox(height: S.x5 - S.hair / 2),
                    for (final p in on) _row(p, true),
                    const SizedBox(height: S.x4),
                  ],
                  if (off.isNotEmpty) ...[
                    const _Label('NOT SELECTED'),
                    const SizedBox(height: S.x5 - S.hair / 2),
                    for (final p in off) _row(p, false),
                  ],
                  const SizedBox(height: S.x4),
                ],
              ),
            ),
            const SizedBox(height: JC.listFoot),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: JC.gutter),
              child: JournalPillButton(
                label: 'SAVE ACTIVITIES',
                onTap: () => Navigator.of(c).pop([..._selected]),
              ),
            ),
            const SizedBox(height: JC.doneFoot),
          ],
        ),
      ),
    );
  }

  Widget _row(_Pick p, bool on) => BehaviorPickRow(
    name: p.name,
    question: p.group,
    selected: on,
    onTap: () => _toggle(p.key),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext c) => Row(
    children: [
      Text(text, style: JC.sectionText.copyWith(color: JC.sectionInk)),
      const SizedBox(width: S.x2 + S.half),
      const Expanded(
        child: Divider(height: S.hair, thickness: S.hair, color: JC.hairline),
      ),
    ],
  );
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.active});
  final String label;
  final bool active;

  @override
  Widget build(BuildContext c) => Center(
    widthFactor: 1,
    child: IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: JC.tab.copyWith(color: active ? JC.ink : JC.tabOff),
          ),
          const SizedBox(height: S.x2 - S.hair),
          Container(
            height: JC.tabLine,
            decoration: BoxDecoration(
              color: active ? JC.ink : const Color(0x00000000),
              borderRadius: R.rPill,
            ),
          ),
        ],
      ),
    ),
  );
}
