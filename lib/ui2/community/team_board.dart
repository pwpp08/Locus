part of 'community.dart';

// A board: the filter, DAILY / MON - SUN / MONTHLY (or BACK TO TODAY once a
// past window is picked), the board's average and when it last moved, then
// the ranked members with your own place pinned when it is out of sight
// (refs 1.7-1.9, 3.1-3.4, 6.13-6.14, humans_4-5).

class _BoardTab extends StatefulWidget {
  final CommunityTeam team;
  final List<TeamPerson> people;
  final BoardMetric metric;

  /// Told the board's colour, for the bar's underline.
  final ValueChanged<Color>? onInk;
  const _BoardTab(
      {super.key,
      required this.team,
      required this.people,
      required this.metric,
      this.onInk});

  @override
  State<_BoardTab> createState() => _BoardTabState();
}

class _BoardTabState extends State<_BoardTab> {
  DateTime _anchor = DateTime.now();
  BoardPeriod _period = BoardPeriod.day;
  late BoardSort _sort = BoardSort.of(widget.metric).first;
  List<DayScore> _scores = const [];
  List<SharedActivity> _acts = const [];
  bool _loading = true;
  String? _error;

  bool get _isToday {
    final (f, t) = _period.window(DateTime.now());
    final (af, at) = _period.window(_anchor);
    return f == af && t == at;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final (from, to) = _period.window(_anchor);
    try {
      final scores = await _svc.scores(widget.team.id, from, to);
      final acts = widget.metric == BoardMetric.strain
          ? await _svc.activities(widget.team.id, from, to)
          : const <SharedActivity>[];
      if (!mounted) return;
      setState(() {
        _scores = scores;
        _acts = acts;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = communityError(e);
        });
      }
    }
  }

  String get _metricName => switch (widget.metric) {
        BoardMetric.strain => 'Day Strain',
        BoardMetric.recovery => 'Recovery',
        BoardMetric.sleep => 'Sleep Performance',
      };

  static const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December',
  ];

  String _dm(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  String get _windowText {
    if (_isToday && _period == BoardPeriod.day) return 'Today';
    final (f, t) = _period.window(_anchor);
    return switch (_period) {
      BoardPeriod.day => '${_wd[f.weekday - 1]}, ${_dm(f)}',
      BoardPeriod.week =>
        '${_wd[f.weekday - 1]}, ${_dm(f)} - ${_wd[t.weekday - 1]}, ${_dm(t)}',
      BoardPeriod.month => '${_months[f.month - 1]} ${f.year}',
    };
  }

  String _clock(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';
  }

  Future<void> _filter() async {
    final r = await AppSheet.open<(BoardPeriod, DateTime, BoardSort)>(
      context,
      scroll: true,
      builder: (s) => _FilterSheet(
          metric: widget.metric, period: _period, anchor: _anchor, sort: _sort),
    );
    if (r == null || !mounted) return;
    setState(() {
      _period = r.$1;
      _anchor = r.$2;
      _sort = r.$3;
    });
    await _load();
  }

  /// The board's colour: the bar's underline, its name and average, and
  /// the rows' rings and figures. Recovery takes its average's colour.
  Color _inkFor(double? avg) => switch (widget.metric) {
        BoardMetric.strain => C.dialStrain,
        BoardMetric.recovery => avg == null ? C.recYellow : _recoveryInk(avg),
        BoardMetric.sleep => TB.sleep,
      };

  Color? _told;
  void _tell(Color ink) {
    if (_told == ink) return;
    _told = ink;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onInk?.call(ink);
    });
  }

  /// The banner with the filter, the window pills and the board's name and
  /// average over its foot.
  Widget _top(BuildContext c, double? avg, DateTime? updated, Color ink) {
    return Stack(children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: TB.banner,
        child: Stack(fit: StackFit.expand, children: [
          TeamBanner(widget.team.banner),
          const ColoredBox(color: TB.bannerDim),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [TB.barShade, TB.pageClear, TB.pageClear, TB.page],
                stops: [0, .08, .55, 1],
              ),
            ),
          ),
        ]),
      ),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: TB.toFilter),
        Padding(
          padding: const EdgeInsets.only(left: TB.filterLeft, right: TB.pillsRight),
          child: Row(children: [
            _FilterRing(onTap: _filter),
            const SizedBox(width: TB.filterGap),
            Expanded(
              child: _isToday
                  ? _BoardPills(
                      [for (final x in BoardPeriod.values) x.label],
                      _period.index,
                      (i) {
                        setState(() => _period = BoardPeriod.values[i]);
                        _load();
                      },
                    )
                  : _BoardPills(const ['BACK TO TODAY'], 0, (_) {
                      setState(() => _anchor = DateTime.now());
                      _load();
                    }),
            ),
          ]),
        ),
        const SizedBox(height: TB.toHead),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TB.headX),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_metricName, style: TB.head.copyWith(color: ink)),
                if (avg != null)
                  Text('${boardValue(widget.metric, avg)} avg',
                      style: TB.sub.copyWith(color: ink.withValues(alpha: .72))),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_windowText, style: TB.head.copyWith(color: DC.pure)),
              if (updated != null)
                Text('Last updated: ${_clock(updated)}',
                    style: TB.sub.copyWith(color: TB.updatedInk)),
            ]),
          ]),
        ),
        const SizedBox(height: TB.toRows),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final (from, to) = _period.window(_anchor);
    final rows = rankBoard(_scores, widget.metric, from, to,
        sort: _sort,
        activities: [
          for (final a in _acts)
            BoardActivity(a.userId, a.day, a.kind, strain: a.strain, calories: a.calories),
        ]);
    final avg = boardAverage(rows);
    final ink = _inkFor(avg);
    _tell(ink);
    final updated = _scores
        .map((s) => s.updatedAt)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final people = {for (final m in widget.people) m.id: m};
    final me = _svc.myId;
    final myIndex = rows.indexWhere((r) => r.userId == me);
    final top = _top(c, avg, updated, ink);
    final Widget? note = _loading
        ? const Padding(
            padding: EdgeInsets.only(top: S.x8),
            child: Center(child: CircularProgressIndicator.adaptive()))
        : _error != null
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.gutter),
                child: StatusCard('The board did not load', _error!,
                    fix: 'Try again', icon: LucideIcons.cloudOff, onFix: _load),
              )
            : rows.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(S.gutter, S.x8, S.gutter, 0),
                    child: Text(
                      'Nobody has a ${_metricName.toLowerCase()} figure for '
                      '${_isToday && _period == BoardPeriod.day ? 'today' : 'this window'} yet.',
                      textAlign: TextAlign.center,
                      style: F.body.copyWith(color: p.ink3),
                    ),
                  )
                : null;
    final pinned = note == null && myIndex >= 5;
    return ColoredBox(
      color: TB.page,
      child: Stack(children: [
        RefreshIndicator.adaptive(
          onRefresh: _load,
          child: ListView.builder(
            padding: EdgeInsets.only(
                bottom: (pinned ? TB.row : 0) + S.x10 + MediaQuery.paddingOf(c).bottom),
            itemCount: 1 + (note != null ? 1 : rows.length),
            itemBuilder: (c, i) {
              if (i == 0) return top;
              if (note != null) return note;
              final r = rows[i - 1];
              return _BoardRowView(
                rank: i,
                row: r,
                person: people[r.userId],
                metric: widget.metric,
                period: _period,
                ink: ink,
              );
            },
          ),
        ),
        if (pinned)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: TB.bar,
              padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(c).bottom),
              child: _BoardRowView(
                rank: myIndex + 1,
                row: rows[myIndex],
                person: people[me],
                metric: widget.metric,
                period: _period,
                ink: ink,
              ),
            ),
          ),
      ]),
    );
  }
}

/// "1. JOSH ATKINS 20.6 / Running 20.6 / 3,720 Calories": a fixed-height row,
/// the ringed picture on the left.
class _BoardRowView extends StatelessWidget {
  final int rank;
  final BoardRow row;
  final TeamPerson? person;
  final BoardMetric metric;
  final BoardPeriod period;

  /// The board's colour; recovery rows take their own score's.
  final Color ink;
  const _BoardRowView({
    required this.rank,
    required this.row,
    required this.person,
    required this.metric,
    required this.period,
    required this.ink,
  });

  @override
  Widget build(BuildContext c) {
    final name = person?.name ?? 'Member';
    String actName(String kind) =>
        activityByName(kind)?.displayName(c) ?? kind;
    String one(double? v) => v == null ? '--' : v.toStringAsFixed(1);
    final lines = <String>[];
    switch (metric) {
      case BoardMetric.strain:
        if (period == BoardPeriod.day) {
          if (row.activities.isNotEmpty) {
            lines.add(row.activities
                .map((a) => '${actName(a.kind)} ${one(a.strain)}')
                .join(', '));
          }
        } else if (row.activities.isNotEmpty) {
          final a = row.activities.first;
          lines.add('${actName(a.kind)} ${one(a.strain)} on '
              '${a.day.day.toString().padLeft(2, '0')}/${a.day.month.toString().padLeft(2, '0')}');
        }
        if (row.calories != null) {
          lines.add('${groupThousands(row.calories!.round())} Calories');
        }
      case BoardMetric.recovery:
        final parts = [
          if (row.hrv != null) 'HRV: ${row.hrv!.round()}',
          if (row.rhr != null) 'RHR: ${row.rhr!.round()}',
        ];
        if (parts.isNotEmpty) lines.add(parts.join(', '));
      case BoardMetric.sleep:
        if (row.sleepMin != null) {
          lines.add('${hoursClock(row.sleepMin!)} hours of sleep');
        }
    }
    final fill = switch (metric) {
      BoardMetric.strain => row.headline / 21,
      _ => row.headline / 100,
    };
    final rowInk =
        metric == BoardMetric.recovery ? _recoveryInk(row.headline) : ink;
    return Pressable(
      onTap: person == null
          ? null
          : () => go(c, MemberProfile(userId: row.userId, name: name, hue: person!.hue)),
      semanticLabel: '$rank. $name ${boardValue(metric, row.headline)}',
      child: SizedBox(
        height: TB.row,
        child: Stack(children: [
          Positioned(
            left: TB.avatarLeft,
            top: 0,
            child: CommunityAvatar(name, person?.hue ?? 0,
                size: TB.avatar,
                photo: person?.avatarPath,
                ring: rowInk,
                fill: fill),
          ),
          Positioned(
            left: TB.textLeft,
            right: S.x4,
            top: 0,
            height: TB.avatar,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: '$rank. ${name.toUpperCase()}    ',
                      style: TB.name.copyWith(color: DC.pure)),
                  TextSpan(
                      text: boardValue(metric, row.headline),
                      style: TB.name.copyWith(color: rowInk, letterSpacing: .4)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              for (final l in lines.take(2))
                Text(l,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TB.line.copyWith(color: TB.lineInk)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The ringed filter button over the banner.
class _FilterRing extends StatelessWidget {
  final VoidCallback onTap;
  const _FilterRing({required this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: 'Filter',
        child: Container(
          width: TB.filter,
          height: TB.filter,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: TB.ringInk, width: TB.ringW),
          ),
          child: const CustomPaint(
              size: Size(TB.icon, TB.icon), painter: _FilterBars()),
        ),
      );
}

/// The filter's three round-ended bars, long to short, as the reference
/// draws them (thicker than any icon font's stroke).
class _FilterBars extends CustomPainter {
  const _FilterBars();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = DC.pure
      ..strokeWidth = TB.filterBar
      ..strokeCap = StrokeCap.round;
    final cx = size.width / 2;
    for (final (i, w) in TB.filterBars.indexed) {
      final y = size.height / 2 + (i - 1) * TB.filterBarGap;
      final half = (w - TB.filterBar) / 2;
      canvas.drawLine(Offset(cx - half, y), Offset(cx + half, y), paint);
    }
  }

  @override
  bool shouldRepaint(_FilterBars old) => false;
}

/// DAILY / MON - SUN / MONTHLY over the banner: a grey rim with the chosen
/// one ringed in white.
class _BoardPills extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const _BoardPills(this.labels, this.index, this.onChanged);

  @override
  Widget build(BuildContext c) {
    final one = labels.length == 1;
    return SizedBox(
      height: TB.filter,
      child: LayoutBuilder(builder: (c, box) {
        final w = one ? box.maxWidth : box.maxWidth / labels.length;
        return Stack(children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: R.rPill,
                border: Border.all(color: TB.pillEdge, width: TB.pillEdgeW),
              ),
            ),
          ),
          Row(children: [
            for (final (i, l) in labels.indexed)
              SizedBox(
                width: w,
                child: Pressable(
                  onTap: () => onChanged(i),
                  semanticLabel: l,
                  child: Container(
                    alignment: Alignment.center,
                    decoration: i == index
                        ? BoxDecoration(
                            borderRadius: R.rPill,
                            border: Border.all(
                                color: DC.pure, width: TB.ringW))
                        : null,
                    padding: const EdgeInsets.symmetric(horizontal: TB.pillPad),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(l,
                          maxLines: 1,
                          style: TB.pill.copyWith(
                              color: i == index ? DC.pure : TB.pillOff)),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// The filter: the window kind, a month calendar to pick the day, week or
/// month, and what the board is sorted by (3.2-3.3).
class _FilterSheet extends StatefulWidget {
  final BoardMetric metric;
  final BoardPeriod period;
  final DateTime anchor;
  final BoardSort sort;
  const _FilterSheet(
      {required this.metric,
      required this.period,
      required this.anchor,
      required this.sort});

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late var _period = widget.period;
  late var _anchor = widget.anchor;
  late var _sort = widget.sort;
  late var _month = DateTime(widget.anchor.year, widget.anchor.month);

  bool _picked(DateTime d) {
    final (f, t) = _period.window(_anchor);
    return !d.isBefore(f) && !d.isAfter(t);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final today = DateTime.now();
    final last = DateTime(today.year, today.month, today.day);
    final sorts = BoardSort.of(widget.metric);
    final first = DateTime(_month.year, _month.month, 1);
    final lead = first.weekday - 1;
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final cells = [
      for (var i = 0; i < lead; i++) DateTime(_month.year, _month.month, 1 - lead + i),
      for (var d = 1; d <= days; d++) DateTime(_month.year, _month.month, d),
    ];
    for (var k = 1; cells.length % 7 != 0; k++) {
      cells.add(DateTime(_month.year, _month.month, days + k));
    }
    final rows = [for (var i = 0; i < cells.length; i += 7) cells.sublist(i, i + 7)];
    final nextMonth = DateTime(_month.year, _month.month + 1);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(S.gutter, 0, S.gutter, S.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RangeSegments([for (final x in BoardPeriod.values) x.label], _period.index,
                (i) => setState(() => _period = BoardPeriod.values[i]),
                width: null),
            const SizedBox(height: S.x3),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Pressable(
                onTap: () => setState(
                    () => _month = DateTime(_month.year, _month.month - 1)),
                semanticLabel: 'Earlier month',
                child: SizedBox.square(
                    dimension: S.tap,
                    child: Icon(LucideIcons.chevronLeft, size: I.md, color: p.ink)),
              ),
              SizedBox(
                width: S.x16 * 2.4,
                child: Text(
                    '${_FilterSheetState._monthNames[_month.month - 1]} ${_month.year}',
                    textAlign: TextAlign.center,
                    style: F.head.copyWith(color: p.ink)),
              ),
              Pressable(
                onTap: nextMonth.isAfter(last)
                    ? null
                    : () => setState(() => _month = nextMonth),
                semanticLabel: 'Later month',
                child: SizedBox.square(
                    dimension: S.tap,
                    child: Icon(LucideIcons.chevronRight,
                        size: I.md,
                        color: nextMonth.isAfter(last) ? p.ink3 : p.ink)),
              ),
            ]),
            const SizedBox(height: S.x2),
            Row(children: [
              for (final w in _BoardTabState._wd)
                Expanded(
                  child: Text(w,
                      textAlign: TextAlign.center,
                      style: F.over.copyWith(color: p.ink3)),
                ),
            ]),
            const SizedBox(height: S.x2),
            for (final week in rows)
              Container(
                height: S.tap,
                decoration: _period == BoardPeriod.week && week.any(_picked)
                    ? BoxDecoration(
                        borderRadius: R.rPill,
                        border: Border.all(color: C.dialStrain, width: S.half))
                    : null,
                child: Row(children: [
                  for (final d in week)
                    Expanded(
                      child: Pressable(
                        onTap: d.isAfter(last) ? null : () => setState(() => _anchor = d),
                        semanticLabel: '${d.day}',
                        child: Center(
                          child: Container(
                            width: S.x10 - S.x1,
                            height: S.x10 - S.x1,
                            alignment: Alignment.center,
                            decoration: _period == BoardPeriod.day && _picked(d)
                                ? BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: C.dialStrain, width: S.half))
                                : _period == BoardPeriod.month &&
                                        _picked(d) &&
                                        d.month == _month.month
                                    ? BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: C.dialStrain.withValues(alpha: .25))
                                    : null,
                            child: Text(d.day.toString().padLeft(2, '0'),
                                style: F.body.copyWith(
                                    color: d.month != _month.month || d.isAfter(last)
                                        ? p.ink3.withValues(alpha: .5)
                                        : p.ink)),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            const SizedBox(height: S.x4),
            Divider(color: p.line, height: S.hair),
            const SizedBox(height: S.x4),
            _label(c, 'Sort by', color: p.ink3),
            const SizedBox(height: S.x3),
            RangeSegments([for (final s in sorts) s.label], sorts.indexOf(_sort),
                (i) => setState(() => _sort = sorts[i]),
                width: null),
            const SizedBox(height: S.x6),
            BigButton('Apply',
                onTap: () => Navigator.of(c).pop((_period, _anchor, _sort))),
          ],
        ),
      ),
    );
  }

  static const _monthNames = _BoardTabState._months;
}
