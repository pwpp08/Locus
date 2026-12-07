part of 'community.dart';

// The Community tab: privacy and search up top, Find your humans, My Teams
// with each team's rank (or its size), Humans, then recommended teams. The
// user's screenshots merged with the reference's rank display (refs 0.6-0.8,
// 10.2-10.4, humans_1, humans_7).

class CommunityScreen extends StatefulWidget {
  /// Shown as a tab of its own: no back arrow.
  final bool tab;
  const CommunityScreen({super.key, this.tab = false});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  Map<String, ({int? rank, int of})> _ranks = const {};
  bool _loadedOnce = false;

  @override
  void initState() {
    super.initState();
    _svc.addListener(_changed);
    unawaited(_svc.ensureReady().then((_) => _reload()));
  }

  @override
  void dispose() {
    _svc.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  BoardMetric get _rankMetric => BoardMetric.values.firstWhere(
      (m) => m.name == Prefs.getString(CommunityService.kRankMetric, 'strain'),
      orElse: () => BoardMetric.strain);
  BoardPeriod get _rankPeriod => BoardPeriod.values.firstWhere(
      (m) => m.name == Prefs.getString(CommunityService.kRankRange, 'day'),
      orElse: () => BoardPeriod.day);

  Future<void> _reload() async {
    if (!mounted) return;
    _attachRepo(context);
    if (!_svc.signedIn) {
      setState(() => _loadedOnce = true);
      return;
    }
    await _svc.refresh();
    try {
      final (from, to) = _rankPeriod.window(DateTime.now());
      final ranks = await _svc.myRanks(_rankMetric, from, to);
      if (!mounted) return;
      setState(() {
        _ranks = ranks;
      });
    } catch (e) {
      debugPrint('community home: $e');
    }
    if (mounted) setState(() => _loadedOnce = true);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    if (_svc.ready && _loadedOnce && !_svc.signedIn) {
      return Scaffold(
        backgroundColor: p.bg,
        body: _CommunityIntro(onDone: _reload, tab: widget.tab),
      );
    }
    // The first open: a username, and a picture if they like.
    if (_svc.signedIn && _svc.profile != null && _svc.profile!.username == null) {
      return Scaffold(
        backgroundColor: p.bg,
        body: _ProfileStart(onDone: _reload, tab: widget.tab),
      );
    }
    // The doors sit [CM.doorInset] further in than everything else, as on
    // the reference.
    Widget door(Widget w) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: CM.doorInset),
        child: w);
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        bottom: false,
        child: !_loadedOnce
            ? const Center(child: CircularProgressIndicator.adaptive())
            : RefreshIndicator.adaptive(
                onRefresh: _reload,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                      CM.page, S.x4, CM.page, S.navClear(c)),
                  children: [
                    _header(c),
                    const SizedBox(height: S.x5),
                    door(_GlowCard(
                      icon: const Glyph.group(size: I.xl, color: AC.onGlow),
                      title: 'Create a Locus team',
                      sub: 'Your people. A little more motivation.',
                      label: 'Create team',
                      onTap: () => go(c, const _CreateTeamFlow()),
                    )),
                    const SizedBox(height: CM.gap),
                    door(_GlowCard(
                      rim: true,
                      icon: Icon(LucideIcons.plus, size: I.lg, color: p.ink2),
                      title: 'Join your friends',
                      sub: 'Enter a team invite code',
                      label: 'Enter code',
                      onTap: () => go(c, const _JoinByCodeScreen()),
                    )),
                    const SizedBox(height: S.x6),
                    Row(children: [
                      Expanded(
                          child: Text('Teams',
                              style: CM.section.copyWith(color: p.ink))),
                      _RoundButton(
                        size: CM.dots,
                        icon: LucideIcons.ellipsis,
                        label: 'More teams',
                        outline: true,
                        onTap: () => go(c, const _ExploreTeamsScreen()),
                      ),
                    ]),
                    ..._myTeams(c),
                    const SizedBox(height: S.x5),
                    door(_GlowCard(
                      rim: true,
                      icon: Glyph.group(size: I.xl, color: p.ink2),
                      title: 'Humans',
                      sub: 'Your followers and who you follow',
                      label: 'Humans',
                      badge: _svc.requests.length + _svc.invites.length,
                      onTap: () => go(c, const _HumansScreen()),
                    )),
                    const SizedBox(height: S.x6),
                    _OutlinePill('Discover more',
                        label: 'Discover more teams',
                        onTap: () => go(c, const _ExploreTeamsScreen())),
                    const SizedBox(height: S.x4 + S.half),
                    _outlineRow(
                      c,
                      height: CM.privacy,
                      label: 'Privacy',
                      onTap: () => go(c, const _PrivacyScreen()),
                      child: Row(children: [
                        Glyph.group(size: I.md, color: p.ink2),
                        const SizedBox(width: S.x3 + S.half),
                        Expanded(
                          child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Public profile & privacy',
                                    style: CM.name.copyWith(color: p.ink)),
                                const SizedBox(height: S.half),
                                Text('Sharing scores with teammates',
                                    style: CM.line.copyWith(color: p.ink3)),
                              ]),
                        ),
                        Icon(LucideIcons.chevronRight,
                            size: I.md, color: p.ink3),
                      ]),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  /// The page's title, a back arrow when pushed, and the round search button.
  Widget _header(BuildContext c) {
    final p = P.of(c);
    return Row(children: [
      if (!widget.tab)
        Pressable(
          onTap: () => Navigator.maybePop(c),
          semanticLabel: 'Back',
          child: SizedBox.square(
              dimension: S.tap,
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(LucideIcons.chevronLeft,
                      size: I.xl, color: p.ink))),
        ),
      Expanded(
        child: Text('Community',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: CM.title.copyWith(color: p.ink)),
      ),
      const SizedBox(width: S.x3),
      Padding(
        padding: const EdgeInsets.only(right: S.half),
        child: _RoundButton(
          size: CM.search,
          icon: LucideIcons.search,
          label: 'Search members',
          onTap: () => go(c, const _SearchMembersScreen()),
        ),
      ),
    ]);
  }

  List<Widget> _myTeams(BuildContext c) {
    final p = P.of(c);
    final teams = _svc.teams;
    return [
      Row(children: [
        Expanded(
            child: Text('MY TEAMS', style: CM.caps.copyWith(color: p.ink3))),
        if (teams.isNotEmpty)
          Pressable(
            onTap: () => _rankSheet(c),
            semanticLabel: 'Choose how ranks show',
            child: Container(
              height: CM.pill,
              padding: const EdgeInsets.symmetric(horizontal: S.x3),
              decoration: BoxDecoration(
                borderRadius: R.rPill,
                border: Border.all(color: _rim(c), width: S.hair),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(_rankTitle.toUpperCase(),
                    style: CM.caps.copyWith(color: p.ink, letterSpacing: .6)),
                const SizedBox(width: S.x2),
                Icon(LucideIcons.chevronDown, size: I.sm, color: p.ink),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: S.x1),
      if (teams.isEmpty)
        Text('Not in a team yet. Create one, or join with a code.',
            style: CM.line.copyWith(color: p.ink3))
      else
        for (final t in teams) ...[
          _TeamRow(t, rank: _ranks[t.id], onTap: () => _open(c, t)),
          if (t != teams.last) const SizedBox(height: CM.gap),
        ],
    ];
  }

  String get _rankTitle {
    final m = switch (_rankMetric) {
      BoardMetric.strain => 'strain',
      BoardMetric.recovery => 'recovery',
      BoardMetric.sleep => 'sleep',
    };
    final r = switch (_rankPeriod) {
      BoardPeriod.day => 'Daily',
      BoardPeriod.week => 'Weekly',
      BoardPeriod.month => 'Monthly',
    };
    return '$r $m rank';
  }

  Future<void> _open(BuildContext c, CommunityTeam t) async {
    await Navigator.of(c).push(themedRoute((_) => TeamScreen(team: t),
        name: 'TeamScreen'));
    if (mounted) unawaited(_reload());
  }

  Future<void> _rankSheet(BuildContext c) async {
    final picked = await AppSheet.open<(BoardMetric, BoardPeriod)>(
      c,
      dragHandle: true,
      builder: (s) => _RankDisplaySheet(metric: _rankMetric, period: _rankPeriod),
    );
    if (picked == null) return;
    Prefs.setString(CommunityService.kRankMetric, picked.$1.name);
    Prefs.setString(CommunityService.kRankRange, picked.$2.name);
    await _reload();
  }

}

/// An action as a card row: an icon (from the set, or one of our glyphs) and
/// its caps label.
Widget _actionRow(BuildContext c, Object icon, String text, VoidCallback onTap) {
  final p = P.of(c);
  return _cardRow(
    c,
    onTap: onTap,
    label: text,
    padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x5),
    child: Row(children: [
      icon is Glyph
          ? Glyph(icon.kind, size: I.lg, color: p.ink3)
          : Icon(icon as IconData, size: I.lg, color: p.ink3),
      const SizedBox(width: S.x4),
      _label(c, text),
    ]),
  );
}

/// The hairline of the rows, pill and buttons: fainter than [P.line], as the
/// reference's is.
Color _rim(BuildContext c) => P.of(c).line.withValues(alpha: .6);

/// A round icon button: filled (search) or in a hairline (more teams).
class _RoundButton extends StatelessWidget {
  final double size;
  final IconData icon;
  final String label;
  final bool outline;
  final VoidCallback onTap;
  const _RoundButton(
      {required this.size,
      required this.icon,
      required this.label,
      required this.onTap,
      this.outline = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: outline ? null : p.card,
              shape: BoxShape.circle,
              border: outline ? Border.all(color: _rim(c), width: S.hair) : null,
            ),
            child: Icon(icon, size: I.md, color: p.ink),
          ),
        ),
      ),
    );
  }
}

/// A door on the pastel band: filled with it (create a team), or [rim] — a
/// dark card inside a thin band of it (join, humans). An icon, a caps title
/// and a line, [CM.door] tall (the reference's create and join cards).
class _GlowCard extends StatelessWidget {
  final Widget icon;
  final String title, sub, label;
  final bool rim;
  final int badge;
  final VoidCallback onTap;
  const _GlowCard(
      {required this.icon,
      required this.title,
      required this.sub,
      required this.label,
      required this.onTap,
      this.rim = false,
      this.badge = 0});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = rim ? p.ink : AC.onGlow;
    final ink2 = rim ? p.ink3 : AC.onGlow2;
    const band = LinearGradient(colors: AC.glow, stops: AC.glowStops);
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: S.x4),
      child: Row(children: [
        SizedBox(width: S.x6 + S.x1, child: Center(child: icon)),
        const SizedBox(width: S.x4 + S.half),
        Expanded(
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CM.doorCaps.copyWith(color: ink)),
                const SizedBox(height: S.half),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CM.line.copyWith(color: ink2)),
              ]),
        ),
        if (badge > 0) Pill('$badge', C.dialStrain),
      ]),
    );
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: CM.door,
        padding: rim ? const EdgeInsets.all(S.half) : EdgeInsets.zero,
        decoration: const BoxDecoration(gradient: band, borderRadius: R.rXl),
        child: rim
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.alphaBlend(p.card.withValues(alpha: .3), p.bg),
                  borderRadius: BorderRadius.circular(R.xl - S.half),
                ),
                child: body,
              )
            : body,
      ),
    );
  }
}

/// A whole-width pill drawn in a hairline (DISCOVER MORE).
class _OutlinePill extends StatelessWidget {
  final String text, label;
  final VoidCallback onTap;
  const _OutlinePill(this.text, {required this.label, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: CM.button,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: R.rButton,
          border: Border.all(color: _rim(c), width: S.hair),
        ),
        child: Text(text.toUpperCase(),
            style: CM.doorCaps.copyWith(color: p.ink, letterSpacing: 1.6)),
      ),
    );
  }
}

/// A row on the page ground inside a hairline: my teams, privacy.
Widget _outlineRow(BuildContext c,
        {required Widget child,
        required String label,
        double height = CM.door,
        VoidCallback? onTap}) =>
    Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        // A floor, not a fixed height: large text grows the row.
        constraints: BoxConstraints(minHeight: height),
        padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
        decoration: BoxDecoration(
          color: Color.alphaBlend(P.of(c).card.withValues(alpha: .3), P.of(c).bg),
          borderRadius: R.rXl,
          border: Border.all(color: _rim(c), width: S.hair),
        ),
        child: child,
      ),
    );

/// "Find your humans": the way into following people (humans_1).
class _FindHumansCard extends StatelessWidget {
  final VoidCallback onSearch;
  const _FindHumansCard({required this.onSearch});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.fromLTRB(S.x6, S.x8, S.x6, S.x8),
      decoration: BoxDecoration(
        borderRadius: R.rXxl,
        border: Border.all(color: p.line, width: S.half),
      ),
      child: Column(children: [
        const _HighFive(),
        const SizedBox(height: S.x5),
        Text('Find your humans', style: F.t2.copyWith(color: p.ink)),
        const SizedBox(height: S.x3),
        Text(
          'See the daily numbers of the people you care about and support '
          'healthier habits together.',
          textAlign: TextAlign.center,
          style: F.body.copyWith(color: p.ink2, height: 1.45),
        ),
        const SizedBox(height: S.x5),
        BigButton('Search members',
            icon: LucideIcons.search, compact: true, fill: true, onTap: onSearch),
      ]),
    );
  }
}

/// Two hands meeting, with a few ticks of joy around them.
class _HighFive extends StatelessWidget {
  const _HighFive();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    const d = S.x16 + S.x8;
    return SizedBox.square(
      dimension: d,
      child: CustomPaint(
        painter: _Sparks(C.rose),
        child: CustomPaint(painter: _Hands(p.ink3.withValues(alpha: .55), p.ink3)),
      ),
    );
  }
}

/// Two gloved hands meeting palm to palm, leaning in from either side.
class _Hands extends CustomPainter {
  final Color fill, seam;
  const _Hands(this.fill, this.seam);

  @override
  void paint(Canvas canvas, Size s) {
    final u = s.width / 100;
    canvas.save();
    canvas.scale(u);
    for (final left in const [true, false]) {
      canvas.save();
      // Mirror for the right hand about the middle, then lean it in.
      if (!left) canvas.transform(Matrix4.diagonal3Values(-1, 1, 1).storage..[12] = 100);
      canvas.translate(50, 78);
      canvas.rotate(-.2);
      canvas.translate(-50, -78);
      final hand = Path()
        // Palm and four fingers as one mitt, its inner edge on the middle.
        ..moveTo(50, 78)
        ..lineTo(50, 32)
        ..quadraticBezierTo(50, 24, 44.5, 24)
        ..quadraticBezierTo(39, 24, 39, 32)
        ..lineTo(39, 52)
        ..lineTo(39, 30)
        ..quadraticBezierTo(39, 22, 33.5, 22)
        ..quadraticBezierTo(28, 22, 28, 30)
        ..lineTo(28, 56)
        // The thumb, out to the side.
        ..quadraticBezierTo(22, 52, 19.5, 57)
        ..quadraticBezierTo(18, 62, 23, 66)
        ..lineTo(32, 76)
        ..close();
      canvas.drawPath(hand, Paint()..color = fill);
      // The cuff.
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              const Rect.fromLTWH(26, 72, 24, 9), const Radius.circular(3)),
          Paint()..color = seam.withValues(alpha: .5));
      canvas.drawLine(
          const Offset(44, 34),
          const Offset(44, 58),
          Paint()
            ..color = seam.withValues(alpha: .35)
            ..strokeWidth = 1
            ..strokeCap = StrokeCap.round);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Hands o) => o.fill != fill || o.seam != seam;
}

class _Sparks extends CustomPainter {
  final Color color;
  const _Sparks(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = color
      ..strokeWidth = S.half
      ..strokeCap = StrokeCap.round;
    for (final a in [-150.0, -120, -90, -60, -30, -170, -10]) {
      final r = a * math.pi / 180;
      final dir = Offset(math.cos(r), math.sin(r));
      canvas.drawLine(c + dir * size.width * .36, c + dir * size.width * .44, p);
    }
  }

  @override
  bool shouldRepaint(_Sparks o) => o.color != color;
}

/// One of my teams: logo, name and size, and my rank in it.
class _TeamRow extends StatelessWidget {
  final CommunityTeam team;
  final ({int? rank, int of})? rank;
  final VoidCallback onTap;
  const _TeamRow(this.team, {this.rank, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final r = rank;
    final ranked = r?.rank != null;
    final members = team.members ?? 0;
    return _outlineRow(
      c,
      onTap: onTap,
      label: team.name,
      child: Row(children: [
        TeamLogo(team.logo, size: CM.avatar),
        const SizedBox(width: S.x3 + S.half),
        Expanded(
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(team.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CM.name.copyWith(color: p.ink)),
                const SizedBox(height: S.half),
                Text(
                    '${groupThousands(members, compact: true)} '
                    '${members == 1 ? 'member' : 'members'}',
                    style: CM.line.copyWith(color: p.ink3)),
              ]),
        ),
        if (team.unread > 0) ...[
          Pill('${team.unread > 99 ? '99+' : team.unread} new', C.dialStrain),
          const SizedBox(width: S.x2),
        ],
        Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(ranked ? ordinal(r!.rank!) : '\u2014',
                  style: CM.name.copyWith(
                      color: p.ink, fontWeight: FontWeight.w800)),
              const SizedBox(height: S.half),
              Text(
                  ranked
                      ? 'of ${groupThousands(r!.of, compact: true)}'
                      : 'Not ranked',
                  style: CM.line.copyWith(color: p.ink3)),
            ]),
      ]),
    );
  }
}

/// A public team as a tall card: its banner, logo, name and size.
class _TeamCard extends StatelessWidget {
  final TeamPreview team;
  final VoidCallback onTap;
  final double width;
  const _TeamCard(this.team, {required this.onTap, this.width = S.x16 * 2.9});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: team.name,
      child: Container(
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: p.card, borderRadius: R.rMd),
        child: Stack(fit: StackFit.expand, children: [
          Opacity(opacity: .55, child: TeamBanner(team.banner)),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [p.bg.withValues(alpha: 0), p.bg.withValues(alpha: .7)],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(S.x3),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              TeamLogo(team.logo, size: S.x16),
              const SizedBox(height: S.x3),
              Text(team.name.toUpperCase(),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: F.head.copyWith(
                      color: p.ink, fontWeight: FontWeight.w800, letterSpacing: 1.6)),
              const SizedBox(height: S.x1),
              Text('${groupThousands(team.members)} members'.toUpperCase(),
                  style: F.over.copyWith(color: p.ink2, letterSpacing: 1)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// DISPLAY RANK AS… and OVER THE COURSE OF…, then Apply (refs 10.2-10.3).
class _RankDisplaySheet extends StatefulWidget {
  final BoardMetric metric;
  final BoardPeriod period;
  const _RankDisplaySheet({required this.metric, required this.period});

  @override
  State<_RankDisplaySheet> createState() => _RankDisplaySheetState();
}

class _RankDisplaySheetState extends State<_RankDisplaySheet> {
  late var _metric = widget.metric;
  late var _period = widget.period;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final now = DateTime.now();
    final (wf, wt) = BoardPeriod.week.window(now);
    String dm(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June', 'July',
      'August', 'September', 'October', 'November', 'December',
    ];
    final options = [
      (BoardPeriod.day, 'Today'),
      (BoardPeriod.week, 'This week (${dm(wf)} – ${dm(wt)})'),
      (BoardPeriod.month, 'This month (${months[now.month - 1]})'),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(S.gutter, 0, S.gutter, S.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(c, 'Display rank as…', color: p.ink3),
            const SizedBox(height: S.x3),
            RangeSegments(
              const ['DAY STRAIN', 'RECOVERY', 'SLEEP'],
              _metric.index,
              (i) => setState(() => _metric = BoardMetric.values[i]),
              width: null,
            ),
            const SizedBox(height: S.x6),
            _label(c, 'Over the course of…', color: p.ink3),
            const SizedBox(height: S.x2),
            for (final (v, text) in options)
              _Radio(text, v == _period, () => setState(() => _period = v)),
            const SizedBox(height: S.x4),
            BigButton('Apply',
                onTap: () => Navigator.of(c).pop((_metric, _period))),
          ],
        ),
      ),
    );
  }
}

/// One choice of a set: a ring that fills when chosen, and its words.
class _Radio extends StatelessWidget {
  final String text;
  final bool on;
  final VoidCallback onTap;
  const _Radio(this.text, this.on, this.onTap);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: text,
      child: SizedBox(
        height: S.x12,
        child: Row(children: [
          Container(
            width: S.x8,
            height: S.x8,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? p.ink : null,
              border: Border.all(color: p.ink, width: S.half),
            ),
            child: on
                ? Container(
                    width: S.x2,
                    height: S.x2,
                    decoration: BoxDecoration(color: p.bg, shape: BoxShape.circle))
                : null,
          ),
          const SizedBox(width: S.x4),
          Expanded(child: _label(c, text, color: on ? p.ink : p.ink2)),
        ]),
      ),
    );
  }
}

/// Every public team, searchable by name (Explore teams).
class _ExploreTeamsScreen extends StatefulWidget {
  const _ExploreTeamsScreen();

  @override
  State<_ExploreTeamsScreen> createState() => _ExploreTeamsScreenState();
}

class _ExploreTeamsScreenState extends State<_ExploreTeamsScreen> {
  final _q = TextEditingController();
  List<TeamPreview>? _teams;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final t = await _svc.publicTeams(query: _q.text, limit: 60);
      if (mounted) setState(() => _teams = t);
    } catch (e) {
      if (mounted) {
        setState(() => _teams = const []);
        _say(context, communityError(e));
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final teams = _teams;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar('Explore teams'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(S.gutter, 0, S.gutter, S.x3),
            child: AppField(
              controller: _q,
              hint: 'Search teams',
              semanticLabel: 'Search teams',
              textInputAction: TextInputAction.search,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(Motion.slow, _load);
              },
            ),
          ),
          Expanded(
            child: teams == null
                ? const Center(child: CircularProgressIndicator.adaptive())
                : teams.isEmpty
                    ? Center(
                        child: Text('No public teams match.',
                            style: F.body.copyWith(color: p.ink3)))
                    : GridView.count(
                        padding: const EdgeInsets.fromLTRB(
                            S.gutter, 0, S.gutter, S.x8),
                        crossAxisCount: 2,
                        mainAxisSpacing: S.x3,
                        crossAxisSpacing: S.x3,
                        childAspectRatio: .86,
                        children: [
                          for (final t in teams)
                            _TeamCard(t,
                                width: double.infinity,
                                onTap: () => go(c, _TeamDetailsScreen(teamId: t.id))),
                        ],
                      ),
          ),
        ]),
      ),
    );
  }
}
