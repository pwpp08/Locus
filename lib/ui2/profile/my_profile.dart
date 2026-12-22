// The top of your own profile, laid out on its reference: a soft wash of the
// profile picture behind the bar, the picture, the name and the line under it
// (@username, age, where), Edit, when you joined, the Level and Locus Age cards
// side by side, the day streak and the memory.
//
// Every figure is read from what the app holds: the profile map, the recovery
// days, the Locus Age reading and the worn days. Nothing is made up to fill a
// card: a missing figure is "no data" or zero.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import '../../compute/day_streak.dart';
import '../../compute/levels.dart';
import '../../compute/profile.dart' show birthDateOf, wholeYearsOn;
import '../../compute/whoop_age.dart' show WhoopAgeResult;
import '../../data/countries.dart' show countryName;
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../state/ai_master.dart';
import '../../state/app_state.dart';
import '../../state/prefs.dart';
import '../onboarding/profile_setup.dart' show namesOf;
import '../screens/ai_sent_screen.dart' show openAiSent;
import '../screens/coach.dart' show openCoachSheet;
import '../screens/coach_memory_screen.dart' show CoachMemoryScreen;
import '../screens/home_screen.dart' show repoOf;
import '../screens/locus_age.dart'
    show LocusAgeScreen, kLocusAgeFloor, locusAgeText, locusRoughness, locusTones;
import '../screens/locus_blob.dart' show BlobSim, LocusBlobPainter;
import '../screens/trend_view.dart' show TrendLoader;
import '../ui2.dart';
import 'day_streak_screen.dart' show DayStreakScreen;
import 'level_badge.dart';
import 'levels_screen.dart' show LevelsScreen, loadRecoveryCount;
import 'profile.dart' show ProfilePhoto, goto;
import 'profile_sheets.dart' show changeProfilePhoto;
import 'streak_flame.dart' show FlameTier, StreakFlame;

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// Up to two capitals for a profile: the first letters of the first and last
/// name; empty when there is no name.
String initialsOf(Map<String, dynamic> user) {
  final n = namesOf(user);
  String first(String s) => s.isEmpty ? '' : s.characters.first;
  return (first(n.first) + first(n.last)).toUpperCase();
}

/// "@user • 18 • City, HU", whatever of it there is.
String profileLine(Map<String, dynamic> user, DateTime today) {
  final n = namesOf(user);
  final birth = birthDateOf(user);
  final age = birth != null
      ? wholeYearsOn(birth, today)
      : (user['age'] as num?)?.round();
  final city = (user['city'] as String?)?.trim() ?? '';
  final country = (user['country'] as String?)?.trim() ?? '';
  // "City, HU"; the country's name alone when there is no city.
  final where = city.isEmpty
      ? (countryName(country) ?? country)
      : [city, country].where((e) => e.isNotEmpty).join(', ');
  return [
    if (n.user.isNotEmpty) '@${n.user}',
    if (age != null && age > 0) '$age',
    if (where.isNotEmpty) where,
  ].join(' • ');
}

/// The profile picture in a circle: the picture, or the initials on the
/// app's blue-to-mint wash (a person glyph with no name at all). [onTap]
/// makes it a button.
class PfAvatar extends StatelessWidget {
  final double size;
  final Map<String, dynamic> user;
  final VoidCallback? onTap;

  /// Someone else's picture, when this is not your own avatar: shown in the
  /// circle instead of yours; null shows their initials.
  final Widget? photo;

  /// False for another person: your own picture is never read.
  final bool mine;
  const PfAvatar(
      {super.key,
      required this.size,
      this.user = const {},
      this.onTap,
      this.photo,
      this.mine = true});

  @override
  Widget build(BuildContext c) {
    final initials = initialsOf(user);
    final circle = ValueListenableBuilder<String?>(
      valueListenable: mine ? ProfilePhoto.path : _noPath,
      builder: (c, path, _) => photo != null
          ? SizedBox.square(dimension: size, child: ClipOval(child: photo))
          : path != null
          ? Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                image: DecorationImage(
                    image: FileImage(File(path)), fit: BoxFit.cover),
              ),
            )
          : Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [PF.avatarA, PF.avatarB],
                ),
              ),
              child: initials.isEmpty
                  ? const Icon(LucideIcons.user,
                      size: I.xl, color: PF.avatarInk)
                  : ExcludeSemantics(
                      child: Text(initials,
                          style: PF.initials.copyWith(color: PF.avatarInk)),
                    ),
            ),
    );
    if (onTap == null) return circle;
    return Pressable(
        onTap: onTap, semanticLabel: 'Change profile photo', child: circle);
  }
}

final ValueNotifier<String?> _noPath = ValueNotifier<String?>(null);

/// What sits behind the whole page and its top bar: the page colour, and a
/// soft wash of the profile picture fading into it (neutral slate when there
/// is no picture). [photo] is another person's picture, for their profile;
/// without [mine] and without a photo it is the neutral slate.
class ProfileGround extends StatelessWidget {
  final Widget? photo;
  final bool mine;
  const ProfileGround({super.key, this.photo, this.mine = true});

  @override
  Widget build(BuildContext c) => Positioned.fill(
        child: PageBleed(
          behind: ColoredBox(
          color: PF.page,
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: PF.washHeight,
              width: double.infinity,
              child: ValueListenableBuilder<String?>(
                valueListenable: mine ? ProfilePhoto.path : _noPath,
                builder: (c, path, _) => !mine
                    ? (photo == null ? const _Slate() : _Wash(photo!))
                    : path == null
                        ? const _Slate()
                        : _Wash(Image.file(File(path),
                            fit: BoxFit.cover,
                            cacheWidth: 160,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => const _Slate())),
              ),
            ),
          ),
          ),
          child: const SizedBox.expand(),
        ),
      );
}

class _Slate extends StatelessWidget {
  const _Slate();

  @override
  Widget build(BuildContext c) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -1),
            radius: 1.15,
            colors: [PF.slateTop, PF.slateMid, PF.washFoot],
            stops: [0, .55, 1],
          ),
        ),
      );
}

class _Wash extends StatelessWidget {
  final Widget picture;
  const _Wash(this.picture);

  @override
  Widget build(BuildContext c) => Stack(fit: StackFit.expand, children: [
        ClipRect(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
                sigmaX: PF.washBlur,
                sigmaY: PF.washBlur,
                tileMode: TileMode.mirror),
            child: picture,
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [PF.washShadeTop, PF.washShadeFoot, PF.page],
              stops: [0, .78, 1],
            ),
          ),
        ),
      ]);
}

// ══════════════════ the header ══════════════════

/// The top of your own profile. Reads the profile from the app state, and the
/// level, Locus Age, streak and join date from the repository; each can be
/// handed in instead, for a test or a picture.
class MyProfileHeader extends StatefulWidget {
  final Map<String, dynamic>? user;
  final int? recoveries;
  final WhoopAgeResult? age;
  final DayStreak? streak;
  final DateTime? since;
  const MyProfileHeader(
      {super.key, this.user, this.recoveries, this.age, this.streak, this.since});

  @override
  State<MyProfileHeader> createState() => _MyProfileHeaderState();
}

class _MyProfileHeaderState extends State<MyProfileHeader> {
  static const _seen = 'profile.first_seen';
  int? _recoveries;
  WhoopAgeResult? _age;
  DayStreak? _streak;
  DateTime? _since;

  @override
  void initState() {
    super.initState();
    _recoveries = widget.recoveries;
    _age = widget.age;
    _streak = widget.streak;
    _since = widget.since;
    // The day this phone first opened the profile, kept for the join date
    // when there is no recorded day older than it.
    if (Prefs.loaded && Prefs.getInt(_seen, 0) == 0) {
      Prefs.setInt(_seen, DateTime.now().millisecondsSinceEpoch);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) return;
    final recoveries = widget.recoveries ?? await _try(() => loadRecoveryCount(repo));
    final age = widget.age ??
        await _try(() => TrendLoader(repo).whoopAge(asOf: todayLabel()));
    final streak = widget.streak ?? await _try(() => loadDayStreak(repo));
    final since = widget.since ?? await _try(() => _firstDay(repo));
    if (!mounted) return;
    setState(() {
      _recoveries = recoveries ?? _recoveries;
      _age = age ?? _age;
      _streak = streak ?? _streak;
      _since = since ?? _since;
    });
  }

  static Future<T?> _try<T>(Future<T?> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return null;
    }
  }

  /// The first day with a worn reading.
  static Future<DateTime?> _firstDay(LocalRepository repo) async {
    final chart = await repo.getChart('worn_min');
    int? first;
    for (final p in (chart['points'] as List?) ?? const []) {
      if (p is! Map) continue;
      final t = p['t'], v = p['v'];
      if (t is! num || v is! num || v <= 0) continue;
      if (first == null || t < first) first = t.toInt();
    }
    return first == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(first * 1000);
  }

  /// When they joined: the first day with data, or the day the profile was
  /// first opened here.
  DateTime? get _joined {
    if (_since != null) return _since;
    final seen = Prefs.loaded ? Prefs.getInt(_seen, 0) : 0;
    return seen == 0 ? null : DateTime.fromMillisecondsSinceEpoch(seen);
  }

  Map<String, dynamic> _user(BuildContext c) {
    if (widget.user != null) return widget.user!;
    try {
      return c.watch<AppState>().user ?? const {};
    } catch (_) {
      return const {};
    }
  }

  void _memory(BuildContext c) {
    final key = (_user(c)['id'] ?? 'local').toString();
    goto(
      c,
      CoachMemoryScreen(
        storageKey: key,
        onOpenChat: (id) => openCoachSheet(c, sessionId: id),
        onSent: () => openAiSent(c),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final user = _user(c);
    final n = namesOf(user);
    final whole = (user['name'] as String?)?.trim().isNotEmpty == true
        ? (user['name'] as String).trim()
        : [n.first, n.last].where((e) => e.isNotEmpty).join(' ');
    final stand = LevelStanding(_recoveries ?? 0);
    return ProfileHeaderView(
      avatar: PfAvatar(
        size: PF.photo,
        user: user,
        onTap: () => changeProfilePhoto(c),
      ),
      name: whole,
      line: profileLine(user, DateTime.now()),
      joined: _joined,
      recoveries: stand.recoveries,
      age: _age ?? const WhoopAgeResult(why: 'no_data'),
      streak: _streak ?? DayStreak.empty,
      onLevel: () => goto(c, LevelsScreen(recoveries: stand.recoveries)),
      onAge: () => goto(c, const LocusAgeScreen(page: true)),
      onStreak: () => goto(c, DayStreakScreen(streak: _streak)),
      onMemory: AiMaster.on ? () => _memory(c) : null,
    );
  }
}

/// The top of a profile, drawn from plain figures: your own (read by
/// [MyProfileHeader]) or another person's (the community's member page). A
/// block whose figure is null is not drawn at all, and a card with no
/// callback is not a button.
class ProfileHeaderView extends StatelessWidget {
  /// The picture, [PF.photo] wide.
  final Widget avatar;
  final String name, line;

  /// Under the name line, e.g. their follower counts.
  final Widget? extra;

  /// At the right of the name: your own page has none (its gear is in the
  /// bar); another person's has Follow.
  final Widget? action;
  final DateTime? joined;

  /// Null hides the Level card; [age] the Locus Age card; [streak] the row.
  final int? recoveries;
  final WhoopAgeResult? age;
  final DayStreak? streak;
  final VoidCallback? onLevel, onAge, onStreak, onMemory;

  /// The line under LOCUS AGE when it should not be the gap to the real age
  /// (another person's birthday may not be shared).
  final String? ageSub;
  const ProfileHeaderView({
    super.key,
    required this.avatar,
    required this.name,
    this.line = '',
    this.extra,
    this.action,
    this.joined,
    this.recoveries,
    this.age,
    this.streak,
    this.onLevel,
    this.onAge,
    this.onStreak,
    this.onMemory,
    this.ageSub,
  });

  @override
  Widget build(BuildContext c) {
    final stand = recoveries == null ? null : LevelStanding(recoveries!);
    final r = age;
    final st = streak;
    final days = st?.current ?? 0;
    final levelCard = stand == null
        ? null
        : _SquareCard(
            title: 'LEVEL ${stand.level}',
            sub: '${stand.recoveries} '
                '${stand.recoveries == 1 ? 'Recovery' : 'Recoveries'}',
            semantic: 'Level ${stand.level}, ${stand.recoveries} recoveries',
            onTap: onLevel,
            art: SizedBox(
              height: PF.badge * 1.54,
              child: OverflowBox(
                maxHeight: PF.badge * LV.box,
                child: LevelBadge(
                  level: stand.level,
                  unlocked: true,
                  current: true,
                  size: PF.badge,
                ),
              ),
            ),
          );
    final ageCard = r == null
        ? null
        : _SquareCard(
            title: 'LOCUS AGE',
            sub: ageSub != null && r.whoopAge != null
                ? ageSub!
                : r.whoopAge != null
                ? _gapWords(r.whoopAge!, r.age)
                : switch (r.why) {
                    'under_18' => 'under 18',
                    'needs_age' => 'add your birthday',
                    _ => 'no data',
                  },
            semantic: r.whoopAge == null
                ? 'Locus Age, no data'
                : 'Locus Age ${locusAgeText(r.whoopAge!)}',
            onTap: onAge,
            art: SizedBox(
              height: PF.badge * 1.54,
              child: Center(
                child: _Orb(
                  result: r,
                  figure:
                      r.whoopAge == null ? null : locusAgeText(r.whoopAge!),
                ),
              ),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: PF.toPhoto),
        Align(alignment: Alignment.centerLeft, child: avatar),
        const SizedBox(height: PF.photoToName),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (name.isNotEmpty)
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PF.name.copyWith(color: DC.pure)),
                  if (line.isNotEmpty) ...[
                    const SizedBox(height: PF.nameToSub),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(line,
                          maxLines: 1,
                          style: PF.sub.copyWith(color: PF.soft)),
                    ),
                  ],
                  ?extra,
                ],
              ),
            ),
            if (action != null) ...[
              const SizedBox(width: PF.editGap),
              action!,
            ],
          ],
        ),
        if (joined != null) ...[
          const SizedBox(height: PF.toSince),
          _Since(joined!),
        ],
        if (levelCard != null || ageCard != null) ...[
          const SizedBox(height: PF.toCards),
          if (ageCard == null && stand != null)
            _LevelRowCard(
              stand: stand,
              onTap: onLevel,
            )
          else
          IntrinsicHeight(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (levelCard != null) Expanded(child: levelCard),
              if (levelCard != null && ageCard != null)
                const SizedBox(width: PF.cardGap),
              if (ageCard != null) Expanded(child: ageCard),
            ]),
          ),
        ],
        if (st != null) ...[
          const SizedBox(height: PF.cardGap),
          _RowCard(
            semantic: 'Day streak, $days ${days == 1 ? 'day' : 'days'}',
            onTap: onStreak,
            children: [
              Expanded(
                child: Text('DAY STREAK',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PF.cardTitle.copyWith(color: DC.pure)),
              ),
              StreakFlame(
                  size: PF.flame,
                  lit: days > 0,
                  tier: FlameTier.of(days, frozen: st.frozen)),
              const SizedBox(width: S.x2),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: S.x16 + S.x10),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('$days ${days == 1 ? 'Day' : 'Days'}',
                      style: PF.streakValue.copyWith(color: DC.pure)),
                ),
              ),
            ],
          ),
        ],
        if (onMemory != null) ...[
          const SizedBox(height: PF.cardGap),
          _RowCard(
            semantic: 'My memory',
            onTap: onMemory,
            gradient: const LinearGradient(
              colors: [PF.memoryA, PF.memoryB, PF.memoryC],
            ),
            children: [
              const Padding(
                padding: EdgeInsets.only(left: S.x1 - S.hair),
                child: ExcludeSemantics(
                  child: CustomPaint(
                    size: Size(PF.bulb * 1.2, PF.bulb),
                    painter: _BulbPainter(),
                  ),
                ),
              ),
              const SizedBox(width: PF.bulbToTitle - S.x1),
              Expanded(
                child: Text('MY MEMORY',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PF.cardTitle.copyWith(color: DC.pure)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The one button beside another person's name: Follow, Requested,
/// Following. A soft pill like the reference's Edit; [busy] ignores taps.
class ProfileAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback? onTap;
  const ProfileAction(
      {super.key,
      required this.label,
      required this.icon,
      this.busy = false,
      this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: busy ? null : onTap,
        semanticLabel: label,
        child: Container(
          constraints: const BoxConstraints(
              minWidth: PF.editW, minHeight: PF.editH),
          padding: const EdgeInsets.symmetric(horizontal: S.x3),
          alignment: Alignment.center,
          decoration: const BoxDecoration(
              color: PF.edit,
              borderRadius: BorderRadius.all(Radius.circular(PF.editRadius))),
          child: ExcludeSemantics(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: I.md, color: DC.pure),
              const SizedBox(width: S.x2),
              Text(label.toUpperCase(),
                  maxLines: 1, style: PF.cardTitle.copyWith(color: DC.pure)),
            ]),
          ),
        ),
      );
}

/// "Member since April 2025", the mark in a ring at the left.
class _Since extends StatelessWidget {
  final DateTime day;
  const _Since(this.day);

  @override
  Widget build(BuildContext c) => Container(
        constraints: const BoxConstraints(minHeight: PF.sinceH),
        padding: const EdgeInsets.symmetric(
            horizontal: PF.sincePadX, vertical: S.x2),
        decoration: const BoxDecoration(
            color: PF.since,
            borderRadius: BorderRadius.all(Radius.circular(PF.sinceRadius))),
        child: Row(children: [
          Container(
            width: PF.sinceMark,
            height: PF.sinceMark,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: PF.sinceRing, width: S.hair + S.hair / 2),
            ),
            child: const LocusMark(size: PF.sinceMark - S.x3),
          ),
          const SizedBox(width: S.x4),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: 'Member since',
                      style: PF.sinceText.copyWith(color: PF.soft)),
                  TextSpan(
                      text: '   ${_months[day.month - 1]} ${day.year}',
                      style: PF.sinceText.copyWith(color: DC.pure)),
                ]),
                maxLines: 1,
              ),
            ),
          ),
        ]),
      );
}

/// The slate ground and rounded shape of a card.
BoxDecoration _cardGround([Gradient? gradient]) => BoxDecoration(
      borderRadius: const BorderRadius.all(Radius.circular(PF.cardRadius)),
      gradient: gradient ??
          const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [PF.cardTop, PF.cardFoot],
          ),
    );

const _chevron = Icon(LucideIcons.chevronRight, size: I.lg, color: PF.chevron);

/// A card with a picture, a title and a line under it, and a chevron at the
/// top right.
class _SquareCard extends StatelessWidget {
  final Widget art;
  final String title, sub, semantic;
  final VoidCallback? onTap;
  const _SquareCard({
    required this.art,
    required this.title,
    required this.sub,
    required this.semantic,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: semantic,
        child: Container(
          constraints: const BoxConstraints(minHeight: PF.cardH),
          decoration: _cardGround(),
          child: Stack(children: [
            if (onTap != null)
              const Positioned(
                  top: PF.chevronTop, right: PF.chevronRight, child: _chevron),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  S.x2, PF.artTop, S.x2, S.x5 - S.half),
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    art,
                    const SizedBox(height: PF.artToTitle),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(title,
                          style: PF.cardTitle.copyWith(color: DC.pure)),
                    ),
                    const SizedBox(height: PF.titleToSub),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(sub,
                          style: PF.cardSub.copyWith(color: PF.soft)),
                    ),
                  ],
                ),
              ),
            ),
          ]),
        ),
      );
}

/// The level on its own, as a member page shows it: the badge on the left,
/// LEVEL n and the recoveries beside it.
class _LevelRowCard extends StatelessWidget {
  final LevelStanding stand;
  final VoidCallback? onTap;
  const _LevelRowCard({required this.stand, required this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: 'Level ${stand.level}, ${stand.recoveries} recoveries',
        child: Container(
          constraints: const BoxConstraints(minHeight: PF.levelRowH),
          padding: const EdgeInsets.symmetric(horizontal: PF.cardPadX),
          decoration: _cardGround(),
          child: ExcludeSemantics(
            child: Row(children: [
              SizedBox(
                width: PF.levelRowBadge,
                height: PF.levelRowBadge,
                child: OverflowBox(
                  maxWidth: PF.levelRowBadge * LV.box,
                  maxHeight: PF.levelRowBadge * LV.box,
                  child: LevelBadge(
                    level: stand.level,
                    unlocked: true,
                    current: true,
                    size: PF.levelRowBadge * .64,
                  ),
                ),
              ),
              const SizedBox(width: PF.editGap),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('LEVEL ${stand.level}',
                        maxLines: 1,
                        style: PF.cardTitle.copyWith(color: DC.pure)),
                    const SizedBox(height: PF.titleToSub),
                    Text(
                        '${stand.recoveries} '
                        '${stand.recoveries == 1 ? 'Recovery' : 'Recoveries'}',
                        maxLines: 1,
                        style: PF.cardSub.copyWith(color: PF.soft)),
                  ],
                ),
              ),
              if (onTap != null) _chevron,
            ]),
          ),
        ),
      );
}

/// A full-width card of one row: [children] and a chevron.
class _RowCard extends StatelessWidget {
  final List<Widget> children;
  final String semantic;
  final VoidCallback? onTap;
  final Gradient? gradient;
  const _RowCard({
    required this.children,
    required this.semantic,
    required this.onTap,
    this.gradient,
  });

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: semantic,
        child: Container(
          constraints: const BoxConstraints(minHeight: PF.rowH),
          padding: const EdgeInsets.fromLTRB(
              PF.cardPadX, S.x2, S.x4, S.x2),
          decoration: _cardGround(gradient),
          child: ExcludeSemantics(
            child: Row(children: [
              ...children,
              if (onTap != null) ...[const SizedBox(width: S.x2), _chevron],
            ]),
          ),
        ),
      );
}

// ══════════════════ the Locus Age orb ══════════════════

/// The Locus Age blob, small: alive while motion is allowed, still otherwise.
class _Orb extends StatefulWidget {
  final WhoopAgeResult result;

  /// The Locus Age written inside the blob; null leaves it empty (no data).
  final String? figure;
  const _Orb({required this.result, this.figure});

  @override
  State<_Orb> createState() => _OrbState();
}

class _OrbState extends State<_Orb> with SingleTickerProviderStateMixin {
  final _sim = BlobSim();
  final _frame = ValueNotifier<int>(0);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  void _tick(Duration now) {
    _sim.step((now - _last).inMicroseconds / Duration.microsecondsPerSecond);
    _last = now;
    _frame.value++;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.enabled(context)) {
      if (!_ticker.isActive) {
        _last = Duration.zero;
        unawaited(_ticker.start());
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    _sim.roughness = locusRoughness(widget.result);
    final (top, bottom, _) = locusTones(widget.result);
    const room = PF.orb * 1.5;
    return SizedBox.square(
      dimension: PF.orb,
      child: OverflowBox(
        maxWidth: room,
        maxHeight: room,
        child: RepaintBoundary(
          child: CustomPaint(
            size: const Size.square(room),
            painter: LocusBlobPainter(
              sim: _sim,
              radius: PF.orb / 2,
              top: top,
              bottom: bottom,
              glow: false,
              repaint: _frame,
            ),
            child: widget.figure == null
                ? null
                : Center(
                    child: SizedBox(
                      width: PF.orb * .78,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(widget.figure!,
                            style: PF.orbNum.copyWith(color: DC.pure)),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The line under the title: how far the Locus Age sits from the real age.
String _gapWords(double age, double? real) {
  if (age < kLocusAgeFloor) return 'younger than $kLocusAgeFloor';
  if (real == null) return 'add your birthday';
  final d = age - real;
  return d.abs() < .05
      ? 'same as your age'
      : '${d.abs().toStringAsFixed(1)} years ${d > 0 ? 'older' : 'younger'}';
}

// ══════════════════ the memory's bulb ══════════════════

/// A lightbulb with a spark where its outline opens, drawn in the violet-to-
/// blue the memory card carries.
class _BulbPainter extends CustomPainter {
  const _BulbPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a 290 tall grid, the bulb's outline from x 90 to 352.
    final k = size.height / 290;
    canvas.save();
    canvas.scale(k);
    canvas.translate(-90, -60);
    final shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [PF.bulbA, PF.bulbB],
      stops: [.15, .75],
    ).createShader(const Rect.fromLTWH(90, 60, 200, 290));
    final line = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final glass = Path()
      ..moveTo(232, 88)
      ..arcToPoint(const Offset(140, 252),
          radius: const Radius.circular(92), clockwise: false, largeArc: true)
      ..lineTo(150, 268)
      ..quadraticBezierTo(160, 286, 190, 286)
      ..lineTo(215, 286)
      ..quadraticBezierTo(235, 286, 246, 262)
      ..lineTo(258, 208);
    canvas.drawPath(glass, line);
    canvas.drawLine(const Offset(155, 314), const Offset(212, 314), line);
    canvas.drawLine(const Offset(172, 340), const Offset(198, 340), line);
    final spark = Path()
      ..moveTo(218, 125)
      ..quadraticBezierTo(272, 120, 285, 58)
      ..quadraticBezierTo(298, 120, 352, 125)
      ..quadraticBezierTo(298, 132, 285, 192)
      ..quadraticBezierTo(272, 132, 218, 125)
      ..close();
    canvas.drawPath(
        spark,
        Paint()
          ..color = PF.spark
          ..style = PaintingStyle.fill);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BulbPainter old) => false;
}
