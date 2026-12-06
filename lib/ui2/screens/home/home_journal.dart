// MY JOURNAL on Home: this week's seven days as circles, filled mint with a
// tick where the journal holds something, and a way into Behavior Insights.
// Measured off the user's reference (2026-12-05); tokens are `HJ`.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/day_label.dart';
import '../../../data/db.dart' show LocalDb;
import '../../../data/local_repository.dart' show LocalRepository;
import '../../../l10n/app_localizations.dart';
import '../../../l10n/display_text.dart';
import '../../../state/app_state.dart' show AppState;
import '../../../theme/theme_switcher.dart' show themedRoute;
import '../../grammar.dart' show Pressable, Surface;
import '../../theme.dart' show F, HJ, I, P, S;
import '../../ui2.dart' show LucideIcons;
import '../behavior_insights.dart' show BehaviorInsightsScreen;
import '../home_screen.dart' show go, repoOf, weekdayShortName;
import '../journal_compose.dart' show JournalCompose, journalLoggedDays;
import 'home_my_day.dart' show homeDayButton;

/// The seven day labels ending on [today], today last: the reference's row
/// on its Saturday. A fixed Sunday-first week would leave a Sunday with
/// nothing behind it, every day just filled out gone from the card.
List<String> homeJournalWeek(DateTime today) => [
      for (var i = 6; i >= 0; i--)
        dayLabelOf(DateTime(today.year, today.month, today.day - i)),
    ];

/// The card with its data: reads which days are logged and opens the journal.
class HomeJournal extends StatefulWidget {
  const HomeJournal({super.key, this.insightsDay});

  /// The day Behavior Insights runs up to (null = today).
  final String? insightsDay;

  @override
  State<HomeJournal> createState() => _HomeJournalState();
}

class _HomeJournalState extends State<HomeJournal>
    with WidgetsBindingObserver {
  late List<String> _week = homeJournalWeek(DateTime.now());
  Set<String> _logged = const {};
  LocalRepository? _repo;
  bool _loadQueued = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Any journal write, from the journal screen, the strap's double-tap, the
    // coach or an import, moves this counter.
    LocalDb.journalRevision.addListener(_queueLoad);
    _queueLoad();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LocalDb.journalRevision.removeListener(_queueLoad);
    super.dispose();
  }

  /// Back from the background: it may be a new day, or the journal changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _queueLoad();
  }

  void _queueLoad() {
    if (_loadQueued || !mounted) return;
    _loadQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadQueued = false;
      if (mounted) _load();
    });
    // A write from elsewhere comes with no frame of its own to wait for.
    WidgetsBinding.instance.ensureVisualUpdate();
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
  Widget build(BuildContext c) {
    // The repository arrives after the first frame on a cold start, and the
    // week rolls over at midnight: either one asks for a fresh read.
    LocalRepository? repo;
    try {
      repo = c.select<AppState, LocalRepository?>((a) => a.repo);
    } catch (_) {
      repo = null;
    }
    if (repo != _repo || _week.first != homeJournalWeek(DateTime.now()).first) {
      _repo = repo;
      _queueLoad();
    }
    return HomeJournalCard(
      week: _week,
      today: todayLabel(),
      logged: _logged,
      onOpen: () => _open(),
      onDay: (d) => _open(d),
      onInsights: () => go(c, BehaviorInsightsScreen(day: widget.insightsDay)),
    );
  }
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

  /// Seven day labels, today last.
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
