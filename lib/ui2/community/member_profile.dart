part of 'community.dart';

// A teammate's or a followed person's profile (humans_7/8): the very page your
// own Profile tab is (DataHighlightsScreen over a ProfileHeaderView), filled
// with what they let you see. What they do not share is left out, not shown
// as zeros; Follow stands where your own page has none of its settings.

class MemberProfile extends StatefulWidget {
  final String userId, name;
  final int hue;
  const MemberProfile(
      {super.key, required this.userId, required this.name, this.hue = 0});

  @override
  State<MemberProfile> createState() => _MemberProfileState();
}

class _MemberProfileState extends State<MemberProfile> {
  Human? _h;
  List<DayScore> _days = const [];
  List<SharedActivity> _acts = const [];
  bool _loading = true, _busyFollow = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _svc.ensureReady();
      final h = await _svc.human(widget.userId);
      final m = await _svc.member(widget.userId);
      if (!mounted) return;
      setState(() {
        _h = h;
        _days = m.days;
        _acts = m.activities;
        _loading = false;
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

  Future<void> _follow() async {
    final h = _h;
    if (h == null || _busyFollow) return;
    if (h.following_ || h.requested) {
      final ok = await _confirm(
          context,
          h.requested ? 'CANCEL REQUEST?' : 'UNFOLLOW?',
          h.requested
              ? 'Your request to follow ${h.name} is taken back.'
              : 'You stop seeing ${h.name}\'s numbers.',
          h.requested ? 'Cancel it' : 'Unfollow');
      if (!ok || !mounted) return;
    }
    setState(() => _busyFollow = true);
    try {
      if (h.following_ || h.requested) {
        await _svc.unfollow(h.id);
      } else {
        await _svc.follow(h.id);
      }
      final again = await _svc.human(h.id);
      if (mounted) setState(() => _h = again ?? h);
    } catch (e) {
      if (mounted) _say(context, communityError(e));
    } finally {
      if (mounted) setState(() => _busyFollow = false);
    }
  }

  /// Their days as the profile's series, keyed by day label.
  Map<String, Map<String, double>> get _series {
    final out = <String, Map<String, double>>{};
    void put(String k, DateTime d, double? v) {
      if (v != null) (out[k] ??= {})[dayLabelOf(d)] = v;
    }

    for (final d in _days) {
      put('sleep_performance', d.day, d.sleepPerf);
      put('recovery', d.day, d.recovery);
      put('strain', d.day, d.strain);
      put('resting_hr', d.day, d.rhr);
      put('hrv', d.day, d.hrv);
      put('tst_min', d.day, d.sleepMin);
      put('calories', d.day, d.calories);
      put('hr_max', d.day, d.hrMax);
    }
    return out;
  }

  List<Map<String, dynamic>> get _sessions => [
        for (final a in _acts)
          {
            'start_ts': a.startedAt.millisecondsSinceEpoch ~/ 1000,
            'end_ts': a.startedAt.millisecondsSinceEpoch ~/ 1000,
            'type': a.kind,
            'strain': ?a.strain,
          },
      ];

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    if (_loading || _error != null) {
      return Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: NavBar(widget.name)),
            Expanded(
              child: Center(
                child: _error == null
                    ? const CircularProgressIndicator.adaptive()
                    : Padding(
                        padding: const EdgeInsets.all(S.gutter),
                        child: Text(_error!,
                            textAlign: TextAlign.center,
                            style: F.body.copyWith(color: p.ink2)),
                      ),
              ),
            ),
          ]),
        ),
      );
    }
    final h = _h;
    final mine = widget.userId == _svc.myId;
    final name = h?.name ?? widget.name;
    final photo = h?.avatarPath;
    final now = DateTime.now();
    final recoveries = _days.where((d) => d.recovery != null).length;
    final latestAge = ([..._days]..sort((a, b) => b.day.compareTo(a.day)))
        .where((d) => d.locusAge != null)
        .firstOrNull;
    final locusAge = latestAge?.locusAge;
    final run = _streak(_days);
    final real = h?.birthYear == null ? null : now.year - h!.birthYear!;
    // The blob's colour is the Locus Age against the real age. The shared gap
    // gives that to the fraction of a year, as the own page has it; older rows
    // fall back to the birth year's whole years.
    final gap = latestAge?.locusGap;
    final baseAge = locusAge != null && gap != null
        ? locusAge - gap
        : real?.toDouble();
    final (String follow, bool soft) = h == null
        ? ('Follow', false)
        : h.following_
            ? ('Following', true)
            : h.requested
                ? ('Requested', true)
                : (h.followsMe ? 'Follow back' : 'Follow', false);
    final counts = [
      if (h?.followers != null) '${h!.followers} Followers',
      if (h?.following != null) '${h!.following} Following',
    ].join(' • ');
    return DataHighlightsScreen(
      series: _series,
      sessions: _sessions,
      onlyShared: true,
      emptyNote: mine
          ? 'Nothing shared yet.'
          : '$name shares no numbers with you yet.'
              '${h != null && !h.following_ && !h.requested ? ' Follow to ask for them.' : ''}',
      backdrop: ProfileGround(
          mine: false,
          photo: photo == null ? null : _RemoteImage('avatars', photo)),
      header: [
        ProfileHeaderView(
          avatar: PfAvatar(
            size: PF.memberPhoto,
            mine: false,
            user: {'name': name},
            photo: photo == null ? null : _RemoteImage('avatars', photo),
          ),
          name: name,
          line: [
            if (h?.username != null && h!.username!.isNotEmpty)
              '@${h.username}',
            if (real != null) '$real',
            if (h?.region != null && h!.region!.isNotEmpty) h.region!,
          ].join(' • '),
          extra: counts.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: PF.nameToSub),
                  child: Text(counts,
                      maxLines: 1,
                      style: PF.sub.copyWith(color: PF.soft)),
                ),
          action: mine || h == null
              ? null
              : ProfileAction(
                  label: follow,
                  busy: _busyFollow,
                  icon: soft ? LucideIcons.userCheck : LucideIcons.userRoundPlus,
                  onTap: _follow,
                ),
          joined: h?.memberSince,
          recoveries: recoveries == 0 ? null : recoveries,
          age: locusAge == null
              ? null
              : WhoopAgeResult(
                  whoopAge: locusAge,
                  age: baseAge,
                  pace: latestAge?.locusPace,
                ),
          ageSub: real == null ? '' : null,
          streak: run == 0
              ? null
              : DayStreak(
                  current: run,
                  max: run,
                  started: null,
                  week: List.filled(7, StreakDay.pending),
                ),
        ),
      ],
    );
  }
}

/// Days in a row up to today (or yesterday) with any number at all.
int _streak(List<DayScore> days) {
  final have = {
    for (final d in days)
      if (d.recovery != null || d.strain != null || d.sleepMin != null)
        dayLabelOf(d.day),
  };
  var day = DateTime.now();
  if (!have.contains(dayLabelOf(day))) {
    day = DateTime(day.year, day.month, day.day - 1);
  }
  var n = 0;
  while (have.contains(dayLabelOf(day))) {
    n++;
    day = DateTime(day.year, day.month, day.day - 1);
  }
  return n;
}
