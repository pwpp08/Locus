// MY JOURNAL on Home: this week's seven days as circles, filled mint with a
// tick where the journal holds something, and a way into Behavior Insights.
// Measured off the user's reference (2026-12-05); tokens are `HJ`.

import 'package:flutter/material.dart';

import '../../../data/day_label.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/display_text.dart';
import '../../../theme/theme_switcher.dart' show themedRoute;
import '../../grammar.dart' show Pressable, Surface;
import '../../theme.dart' show F, HJ, I, P, S;
import '../../ui2.dart' show LucideIcons;
import '../behavior_insights.dart' show BehaviorInsightsScreen;
import '../home_screen.dart' show go, repoOf, weekdayShortName;
import '../journal_compose.dart' show JournalCompose, journalLoggedDays;
import 'home_my_day.dart' show homeDayButton;

/// The seven day labels of the week [today] falls in, Sunday first (the
/// reference's order).
List<String> homeJournalWeek(DateTime today) {
  final sunday = DateTime(today.year, today.month, today.day - today.weekday % 7);
  return [
    for (var i = 0; i < 7; i++)
      dayLabelOf(DateTime(sunday.year, sunday.month, sunday.day + i)),
  ];
}

/// The card with its data: reads which days are logged and opens the journal.
class HomeJournal extends StatefulWidget {
  const HomeJournal({super.key, this.insightsDay});

  /// The day Behavior Insights runs up to (null = today).
  final String? insightsDay;

  @override
  State<HomeJournal> createState() => _HomeJournalState();
}

class _HomeJournalState extends State<HomeJournal> {
  late List<String> _week = homeJournalWeek(DateTime.now());
  Set<String> _logged = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) return;
    final week = homeJournalWeek(DateTime.now());
    try {
      final logged = await journalLoggedDays(repo, week);
      if (mounted) {
        setState(() {
          _week = week;
          _logged = logged;
        });
      }
    } catch (_) {
      /* the circles stay as they were */
    }
  }

  Future<void> _open([String? day]) async {
    await Navigator.of(context).push<bool>(themedRoute(
        (_) => JournalCompose(date: day),
        name: 'JournalCompose'));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext c) => HomeJournalCard(
        week: _week,
        today: todayLabel(),
        logged: _logged,
        onOpen: () => _open(),
        onDay: (d) => _open(d),
        onInsights: () => go(c, BehaviorInsightsScreen(day: widget.insightsDay)),
      );
}

/// The card itself: no data access, so it can be drawn from a test.
class HomeJournalCard extends StatelessWidget {
  const HomeJournalCard({
    super.key,
    required this.week,
    required this.today,
    required this.logged,
    required this.onOpen,
    required this.onDay,
    required this.onInsights,
  });

  /// Seven day labels, Sunday first.
  final List<String> week;
  final String today;
  final Set<String> logged;
  final VoidCallback onOpen, onInsights;
  final ValueChanged<String> onDay;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return Surface(
      pad: const EdgeInsets.fromLTRB(S.x4, S.x1 + S.half, S.x4, S.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Pressable(
          onTap: onOpen,
          semanticLabel: uiText(c, 'Open my journal'),
          child: SizedBox(
            height: S.tap,
            child: Row(children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: S.x1),
                  child: Text(uiText(c, 'MY JOURNAL'),
                      style: F.caps.copyWith(color: p.ink, letterSpacing: .6)),
                ),
              ),
              Icon(LucideIcons.chevronRight, size: I.md, color: p.ink3),
            ]),
          ),
        ),
        const SizedBox(height: S.x3 + S.half),
        Row(children: [
          for (final day in week)
            Expanded(
              child: _DayColumn(
                weekday: weekdayShortName(DateTime.parse(day).weekday, l)
                    .toUpperCase(),
                isToday: day == today,
                logged: logged.contains(day),
                onTap: () => onDay(day),
              ),
            ),
        ]),
        const SizedBox(height: S.x6 + S.x1),
        homeDayButton(p, LucideIcons.lightbulb,
            uiText(c, 'BEHAVIOR INSIGHTS'), onInsights),
      ]),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.weekday,
    required this.isToday,
    required this.logged,
    required this.onTap,
  });
  final String weekday;
  final bool isToday, logged;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: weekday,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // Large text shrinks to its column rather than spill into the next.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(weekday,
                style: HJ.label
                    .copyWith(color: isToday ? HJ.dayToday : HJ.dayDim)),
          ),
          const SizedBox(height: HJ.labelGap),
          Container(
            width: HJ.circle,
            height: HJ.circle,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: logged ? HJ.mint : null,
              border: logged
                  ? null
                  : Border.all(color: HJ.ring, width: HJ.ringStroke),
            ),
            child: logged
                ? const Icon(LucideIcons.checkBold,
                    size: HJ.tickSize, color: HJ.tick)
                : null,
          ),
        ]),
      );
}
