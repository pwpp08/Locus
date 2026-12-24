import 'package:flutter/material.dart';

import '../../../state/prefs.dart';

import '../../../data/day_label.dart' show dayLabelOf;
import '../../../l10n/app_localizations.dart';
import '../../../models/activity_suggestion.dart';
import '../../../state/clock_format.dart' show formatClockOf;
import '../../grammar.dart' show Pressable, Surface;
import '../../theme.dart' show C, DC, F, I, P, R, S;
import '../../ui2.dart' show ActIcons, LucideIcons;
import '../../activity/catalogue.dart' show activityByName, kUnknownActivityIcon;
import 'home_data.dart';

class HomeSectionHead extends StatelessWidget {
  final String title;
  final Widget? trailing;

  /// The space above, the title's inset from the left, and how far the
  /// trailing widget is moved right (a button's own tap margin).
  final double top, inset, shift;
  final TextStyle? style;
  const HomeSectionHead(this.title,
      {super.key,
      this.trailing,
      this.top = S.x6,
      this.inset = 0,
      this.shift = 0,
      this.style});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: S.x3),
      child: Row(children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Padding(
              padding: EdgeInsets.only(left: inset),
              child: Text(title,
                  style: (style ?? F.t1).copyWith(color: p.ink)),
            ),
          ),
        ),
        if (trailing != null)
          Transform.translate(offset: Offset(shift, 0), child: trailing),
      ]),
    );
  }
}

/// One of the My Day strips: full width, 48 tall, a ground of purple-navy
/// going to teal-navy under a thin rim running violet to ice blue (the
/// user's reference, 2026-12-03). A glyph at the left, the words, and a blue
/// chevron at the right.
class MyDayStrip extends StatelessWidget {
  final IconData icon;
  final String title;

  /// The grounds (three stops, left to right): the outlook's or the review's.
  final List<Color> fill;
  final VoidCallback onTap;

  /// Tracked capitals (the outlook) or sentence case (the review).
  final bool caps;

  /// The plain coach strip: the beige-to-slate ground, no rim.
  final bool coach;
  const MyDayStrip({
    super.key,
    required this.icon,
    required this.title,
    required this.fill,
    required this.onTap,
    this.caps = false,
    this.coach = false,
  });

  static const height = S.x12;
  static const rim = LinearGradient(
    colors: [DC.stripRimA, DC.stripRimB, DC.stripRimC],
  );

  @override
  Widget build(BuildContext c) {
    final inner = BorderRadius.all(Radius.circular(R.lg - S.half + S.hair));
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x3),
      child: Pressable(
        onTap: onTap,
        semanticLabel: title,
        child: Container(
          height: height,
          padding: const EdgeInsets.all(S.hair + S.hair / 2),
          decoration: BoxDecoration(
              gradient: coach ? null : rim, borderRadius: R.rLg),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                  colors: coach
                      ? const [DC.coachWarm, DC.coachMid, DC.coachSlate]
                      : fill,
                  stops: coach ? const [0, .4, 1] : const [0, .5, 1]),
              borderRadius: inner,
            ),
            child: Row(children: [
              Icon(icon, size: I.md, color: DC.outlookGlyph),
              const SizedBox(width: S.x3),
              Expanded(
                child: Text(caps ? title.toUpperCase() : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: caps
                        ? F.caps.copyWith(color: C.white, letterSpacing: 1.4)
                        : F.dOutlook.copyWith(color: C.white)),
              ),
              Icon(LucideIcons.chevronRight,
                  size: I.md + S.hair + S.hair,
                  color: coach ? DC.coachChevron : DC.outlookChevron),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Under the My Day title: the day's briefing as one full-width purple strip,
/// "DAILY OUTLOOK", no coach button beside it. After it has been read it
/// reads "LOCUS COACH" and opens the coach.
class DailyOutlookRow extends StatelessWidget {
  final bool evening;
  final VoidCallback onOutlook;

  /// Today's outlook has been read: the strip is now the way into the coach
  /// and says so.
  final bool read;

  /// No coach is set up yet, so the tap leads to its setup, and says so.
  final bool needsSetup;
  const DailyOutlookRow({
    super.key,
    required this.evening,
    required this.onOutlook,
    this.read = false,
    this.needsSetup = false,
  });

  /// The day whose outlook was last opened, as a day label.
  static const readPref = 'outlook.read_day';

  static const height = MyDayStrip.height;

  @override
  Widget build(BuildContext c) => MyDayStrip(
        icon: evening ? LucideIcons.sunset : LucideIcons.sunrise,
        title: needsSetup
            ? 'Set Up AI Coach'
            : read
                ? 'Locus Coach'
                : 'Daily Outlook',
        fill: const [DC.outlookFillA, DC.outlookFillB, DC.outlookFillC],
        onTap: onOutlook,
        caps: true,
        coach: read && !needsSetup,
      );
}

/// "Your Day In Review": the evening strip, with the outlook's rim. Shown
/// from about an hour and a half before the usual bedtime.
class DayReviewRow extends StatelessWidget {
  final VoidCallback onOpen;
  const DayReviewRow({super.key, required this.onOpen});

  /// True while the recap is being written in the background: the strip says
  /// "Analyzing…" and ignores taps.
  static final analyzing = ValueNotifier<bool>(false);

  /// The day whose review was last opened, as a day label.
  static const readPref = 'review.read_day';

  /// Bumped when a review is opened, so the Home strip can swap back to the
  /// plain coach bar.
  static final seen = ValueNotifier<int>(0);

  static bool seenToday(String day) => Prefs.getString(readPref, '') == day;

  static void markSeen(String day) {
    Prefs.setString(readPref, day);
    seen.value++;
  }

  /// How long before the usual bedtime the strip appears.
  static const leadMin = 90;

  /// Whether it is time to show it: [nowMin] is the minute of the day and
  /// [bedMin] the usual bedtime's, both counted from midnight. Shown from
  /// [leadMin] before bed until 04:00; null while the usual bedtime is not
  /// known (nothing is guessed).
  static bool due(int nowMin, int? bedMin) {
    if (bedMin == null) return false;
    // A bedtime after midnight is the evening's too: count from 12:00.
    int shift(int m) => (m - 12 * 60) % 1440;
    final start = shift(bedMin - leadMin);
    final now = shift(nowMin);
    return now >= start && now < shift(4 * 60);
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder<bool>(
        valueListenable: analyzing,
        builder: (c, busy, _) => MyDayStrip(
          icon: LucideIcons.moon,
          title: busy ? 'Analyzing…' : 'Your Day In Review',
          fill: const [DC.reviewFillA, DC.reviewFillB, DC.reviewFillC],
          onTap: busy ? () {} : onOpen,
        ),
      );
}

class HomeMyDay extends StatelessWidget {
  final String day;
  final Map<String, dynamic> night;
  final List<Map<String, dynamic>> sessions;
  final List<Map<String, dynamic>> naps;
  final VoidCallback onExpand, onSleep, onAdd;
  final void Function(Map<String, dynamic> session) onSession;
  final void Function(Map<String, dynamic> nap)? onNap;
  final VoidCallback? onStart;

  /// Workouts the band found and nobody has named yet, and what tapping one
  /// does.
  final List<ActivitySuggestion> detected;
  final void Function(ActivitySuggestion s)? onDetected;

  /// No night on the record for the day: a NO SLEEP row leads the list, and
  /// its ADD SLEEP does this. Null shows no such row.
  final VoidCallback? onAddSleep;

  const HomeMyDay({
    super.key,
    required this.day,
    required this.night,
    required this.sessions,
    this.naps = const [],
    required this.onExpand,
    required this.onSleep,
    required this.onSession,
    this.onNap,
    required this.onAdd,
    this.onStart,
    this.detected = const [],
    this.onDetected,
    this.onAddSleep,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final items = <({num start, Widget widget})>[];
    final tst = night['duration_min'] as num?;
    if (tst != null) {
      final start = (night['onset_ts'] as num?) ?? 0;
      items.add((
        start: start,
        widget: HomeActivityRow(
          color: C.blockSleep,
          icon: ActIcons.sleep,
          value: hMinutes(tst),
          name: l?.homeRingSleep ?? 'Sleep',
          start: night['onset_ts'] as num?,
          end: night['wake_ts'] as num?,
          day: day,
          onTap: onSleep,
        ),
      ));
    }
    for (final s in sessions) {
      final a = activityByName(s['type']?.toString());
      final strain = s['strain'] as num?;
      final mins = s['duration_min'] as num?;
      final start = (s['start_ts'] as num?) ?? 0;
      items.add((
        start: start,
        widget: HomeActivityRow(
          color: C.blockSession,
          icon: a?.icon ?? kUnknownActivityIcon,
          value: strain != null
              ? strain.toStringAsFixed(1)
              : (mins == null ? '--' : hMinutes(mins)),
          name: a?.name ?? (s['title']?.toString() ?? 'Activity'),
          start: s['start_ts'] as num?,
          end: s['end_ts'] as num?,
          day: day,
          onTap: () => onSession(s),
        ),
      ));
    }
    // A proposed nap inside a sleep or nap already on the record is that
    // record seen twice (an older proposal the night later grew over): one row.
    bool recorded(num a, num b) {
      bool hit(Object? s0, Object? e0) =>
          s0 is num && e0 is num && a < e0 && b > s0;
      return hit(night['onset_ts'], night['wake_ts']) ||
          naps.any((n) => hit(n['start'] ?? n['start_ts'], n['end'] ?? n['end_ts']));
    }
    for (final s in detected) {
      // The detector's guess, asked rather than told: "Running?", "Nap?".
      final nap = s.kind == ActivityKind.nap;
      if (nap && recorded(s.startTs, s.endTs)) continue;
      final guess = nap ? null : activityByName(s.sport);
      items.add((
        start: s.startTs,
        widget: HomeActivityRow(
          color: nap ? C.dialSleep : C.blockSession,
          icon: nap ? ActIcons.nap : guess?.icon ?? kUnknownActivityIcon,
          // No strain yet: that is scored when it is named. Its length is
          // what is known.
          value: hMinutes(s.durationMin),
          name: nap
              ? 'Nap?'
              : guess == null
                  ? 'Activity'
                  : '${guess.name}?',
          start: s.startTs,
          end: s.endTs,
          day: day,
          onTap: () => onDetected?.call(s),
        ),
      ));
    }
    for (final nap in naps) {
      final start = (nap['start'] ?? nap['start_ts']) as num?;
      final end = (nap['end'] ?? nap['end_ts']) as num?;
      final mins = (nap['duration_min'] as num?) ??
          (start != null && end != null ? ((end - start) / 60).round() : null);
      if (mins != null && mins > 0) {
        items.add((
          start: start ?? 0,
          widget: HomeActivityRow(
            color: C.dialSleep,
            icon: ActIcons.nap,
            value: hMinutes(mins),
            name: 'Nap',
            start: start,
            end: end,
            day: day,
            onTap: () => onNap != null ? onNap!(nap) : onSleep(),
          ),
        ));
      }
    }
    items.sort((a, b) => a.start.compareTo(b.start));
    final rows = [
      // Where the night would be: first.
      if (tst == null && onAddSleep != null) HomeNoSleepRow(onAdd: onAddSleep!),
      for (final it in items) it.widget,
    ];
    return Surface(
      pad: const EdgeInsets.fromLTRB(S.x4, S.x1, S.x4, S.x3 + S.half),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Padding(
            padding: const EdgeInsets.only(left: S.x1),
            child: Text('ACTIVITIES',
                style: F.caps.copyWith(color: p.ink, letterSpacing: .6)),
          )),
          Pressable(
            onTap: onExpand,
            semanticLabel: l?.homeBreakdownTitle ?? 'Breakdown of your day',
            child: SizedBox(
              width: S.x6,
              height: S.tap,
              child: Icon(LucideIcons.maximize2, size: I.md, color: p.ink3),
            ),
          ),
        ]),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Text('Nothing recorded for this day yet.',
                style: F.body.copyWith(color: p.ink3)),
          )
        else
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: S.x3),
            rows[i],
          ],
        const SizedBox(height: S.x4 + S.half),
        Row(children: [
          Expanded(
              child: homeDayButton(p, LucideIcons.plus, 'ADD ACTIVITY', onAdd)),
          if (onStart != null) ...[
            const SizedBox(width: S.x2),
            Expanded(
                child: homeDayButton(
                    p, LucideIcons.timer, 'START ACTIVITY', onStart!)),
          ],
        ]),
      ]),
    );
  }
}

Widget homeDayButton(P p, IconData icon, String label, VoidCallback onTap) =>
    Pressable(
      onTap: onTap,
      semanticLabel: label[0] + label.substring(1).toLowerCase(),
      child: Container(
        // Measured off the reference: 40 tall.
        height: S.x10,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: S.x2),
        decoration: BoxDecoration(
          color: p.ink.withValues(alpha: .09),
          borderRadius: R.rMd,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: I.sm, color: p.ink),
            const SizedBox(width: S.x2),
            Text(label,
                textScaler: const TextScaler.linear(.85),
                style: F.caps.copyWith(color: p.ink, letterSpacing: .6)),
          ]),
        ),
      ),
    );

/// The night's row when there is no night: the sleep block with only its
/// moon, NO SLEEP, and an outlined ADD SLEEP at the end. Same row ground and
/// block as [HomeActivityRow], so the list keeps one rhythm.
class HomeNoSleepRow extends StatelessWidget {
  final VoidCallback onAdd;
  const HomeNoSleepRow({super.key, required this.onAdd});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.all(S.x2),
      decoration: BoxDecoration(
        color: Color.alphaBlend(p.ink.withValues(alpha: .08), p.card),
        borderRadius: R.rXl,
      ),
      child: Row(children: [
        // A quarter narrower than an activity row's block: with no time in
        // it, the moon alone needs less room (the user, 2026-12-11).
        Container(
          width: 75.0,
          height: S.x10,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: C.blockSleep,
              borderRadius: BorderRadius.circular(R.md + S.half)),
          child: const Icon(ActIcons.sleep, size: I.md, color: C.white),
        ),
        const SizedBox(width: S.x4),
        // One flex pair: the label and the button share what the moon leaves,
        // each shrinking to its slot, so they can never run into each other.
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('NO SLEEP',
                  maxLines: 1,
                  style: F.caps.copyWith(color: p.ink, letterSpacing: 1.2)),
            ),
          ),
        ),
        const SizedBox(width: S.x2),
        // A short ADD, sized to its word: the row already says what it adds.
        Pressable(
          onTap: onAdd,
          semanticLabel: 'Add sleep',
          child: Container(
            height: 38.0,
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: R.rMd,
              border: Border.all(color: p.ink, width: 1.5),
            ),
            child: Text('ADD',
                maxLines: 1,
                textScaler: const TextScaler.linear(.85),
                style: F.caps.copyWith(color: p.ink, letterSpacing: 1)),
          ),
        ),
      ]),
    );
  }
}

/// The times on an activity row: 11 pt, a 16 pt line, as the reference's.
final _stamp = F.homeStamp;

class HomeActivityRow extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String value, name, day;
  final num? start, end;
  final VoidCallback onTap;

  const HomeActivityRow({
    super.key,
    required this.color,
    required this.icon,
    required this.value,
    required this.name,
    required this.start,
    required this.end,
    required this.day,
    required this.onTap,
  });

  String _when(BuildContext c, num? ts) {
    if (ts == null) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(ts.round() * 1000);
    final clock = formatClockOf(t);
    return dayLabelOf(t) == day
        ? clock
        : '[${weekdayShortName(t.weekday, AppLocalizations.of(c))}] $clock';
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$name, $value, ${_when(c, start)} to ${_when(c, end)}',
      child: Container(
        padding: const EdgeInsets.all(S.x2),
        decoration: BoxDecoration(
          color: Color.alphaBlend(p.ink.withValues(alpha: .08), p.card),
          borderRadius: R.rXl,
        ),
        child: Row(children: [
          // The block hugs its figure: every icon sits the same distance in
          // from the left edge and from its number, so the moon and each
          // activity's icon line up down the list (the user, 2026-12-18).
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130.0),
            child: Container(
              height: S.x10,
              padding: const EdgeInsets.symmetric(horizontal: S.x3),
              decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(R.md + S.half)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: I.lg, color: C.white),
                const SizedBox(width: S.x2),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(value,
                        style: F.n17.copyWith(
                            color: C.white, fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(width: S.x4),
          Expanded(
            child: Text(name.toUpperCase(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: F.caps.copyWith(color: p.ink, letterSpacing: .6)),
          ),
          const SizedBox(width: S.x2),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_when(c, start),
                style: _stamp.copyWith(color: p.ink3)),
            Text(_when(c, end),
                style: _stamp.copyWith(color: p.ink3)),
          ]),
          const SizedBox(width: S.x1 + S.hair),
          SizedBox(
            width: S.x2,
            height: S.x5 + S.half,
            child: CustomPaint(painter: HomeSpanPainter(color)),
          ),
        ]),
      ),
    );
  }
}

class HomeSpanPainter extends CustomPainter {
  final Color color;
  HomeSpanPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    canvas.drawLine(
        Offset(x, 2),
        Offset(x, size.height - 2),
        Paint()
          ..color = color
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round);
    for (final y in [2.0, size.height - 2]) {
      canvas.drawCircle(Offset(x, y), 1.25, Paint()..color = C.white);
    }
  }

  @override
  bool shouldRepaint(HomeSpanPainter old) => old.color != color;
}
