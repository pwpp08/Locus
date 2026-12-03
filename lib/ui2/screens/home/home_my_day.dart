import 'package:flutter/material.dart';

import '../../../data/day_label.dart' show dayLabelOf;
import '../../../l10n/app_localizations.dart';
import '../../../models/activity_suggestion.dart';
import '../../../state/clock_format.dart' show formatClockOf;
import '../../grammar.dart' show Pressable, Surface;
import '../../theme.dart' show C, DC, F, I, P, R, S;
import '../../ui2.dart' show LucideIcons;
import '../../activity/catalogue.dart' show activityByName, kUnknownActivityIcon;
import 'home_data.dart';

class HomeSectionHead extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const HomeSectionHead(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.only(top: S.x6, bottom: S.x3),
      child: Row(children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: F.t1.copyWith(color: p.ink)),
          ),
        ),
        ?trailing,
      ]),
    );
  }
}

/// Under the My Day title: one full-width strip that opens the day's
/// briefing, "{first name}'s Daily Outlook" on a warm-to-slate ground.
/// Measured off the reference: 44 tall, a 20 pt sun 9 in, the words 14 pt
/// medium, slightly tight, a 22 pt chevron 10 from the right.
class DailyOutlookRow extends StatelessWidget {
  final bool evening;
  final VoidCallback onOutlook;

  /// The user's name from their profile; only its first word is used.
  final String? name;

  /// Today's outlook has been read: the strip is now the way into the coach
  /// and says so.
  final bool read;
  const DailyOutlookRow({
    super.key,
    required this.evening,
    required this.onOutlook,
    this.name,
    this.read = false,
  });

  /// The day whose outlook was last opened, as a day label.
  static const readPref = 'outlook.read_day';

  static const height = S.x12;
  static const ground = LinearGradient(
    colors: [DC.outlookWarm, DC.outlookMid, DC.outlookSlate],
    stops: [0, .4, 1],
  );

  @override
  Widget build(BuildContext c) {
    final first = name?.trim().split(RegExp(r'\s+')).first ?? '';
    final title = read
        ? 'Locus Coach'
        : first.isEmpty
            ? 'Daily Outlook'
            : "$first's Daily Outlook";
    const ink = DC.outlookGlyph;
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x3),
      child: Pressable(
        onTap: onOutlook,
        semanticLabel: title,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          decoration: const BoxDecoration(gradient: ground, borderRadius: R.rLg),
          child: Row(children: [
            Icon(evening ? LucideIcons.sunset : LucideIcons.sun,
                size: I.md, color: ink),
            const SizedBox(width: S.x3),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.dOutlook.copyWith(color: C.white)),
            ),
            const Icon(LucideIcons.chevronRight, size: I.md + S.hair + S.hair,
                color: DC.outlookChevron),
          ]),
        ),
      ),
    );
  }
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
          icon: LucideIcons.moon,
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
          icon: nap ? LucideIcons.sun : guess?.icon ?? kUnknownActivityIcon,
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
            icon: LucideIcons.sun,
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
      pad: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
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
              width: S.tap,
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
            if (i > 0) const SizedBox(height: S.x2),
            rows[i],
          ],
        const SizedBox(height: S.x4),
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
        // 20% under the 40 it was: a pair of quiet buttons, not a banner.
        height: 32.0,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: S.x2),
        decoration: BoxDecoration(
          color: p.ink.withValues(alpha: .09),
          borderRadius: R.rMd,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: I.sm * .8, color: p.ink),
            const SizedBox(width: S.x2),
            Text(label,
                textScaler: const TextScaler.linear(.8),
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
      padding:
          const EdgeInsets.fromLTRB(S.x2, S.x1 + S.half, S.x2, S.x1 + S.half),
      decoration: BoxDecoration(
        color: Color.alphaBlend(p.ink.withValues(alpha: .08), p.card),
        borderRadius: R.rXxl,
      ),
      child: Row(children: [
        Container(
          width: 82.0,
          height: 38.0,
          decoration: const BoxDecoration(
              color: C.blockSleep,
              borderRadius: BorderRadius.all(Radius.circular(R.md + S.hair))),
          child: const Icon(LucideIcons.moon, size: I.md, color: C.white),
        ),
        const SizedBox(width: S.x4),
        Expanded(
          child: Text('NO SLEEP',
              style: F.caps.copyWith(color: p.ink, letterSpacing: 1.2)),
        ),
        Pressable(
          onTap: onAdd,
          semanticLabel: 'Add sleep',
          child: Container(
            height: 38.0,
            padding: const EdgeInsets.symmetric(horizontal: S.x3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: R.rMd,
              border: Border.all(color: p.ink, width: 1.5),
            ),
            child: Text('ADD SLEEP',
                textScaler: const TextScaler.linear(.85),
                style: F.caps.copyWith(color: p.ink, letterSpacing: 1)),
          ),
        ),
      ]),
    );
  }
}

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
        padding: const EdgeInsets.fromLTRB(S.x2, S.x1 + S.half, S.x3, S.x1 + S.half),
        decoration: BoxDecoration(
          color: Color.alphaBlend(p.ink.withValues(alpha: .08), p.card),
          borderRadius: R.rXxl,
        ),
        child: Row(children: [
          Container(
            constraints: const BoxConstraints(minWidth: 82.0),
            height: 38.0,
            padding: const EdgeInsets.symmetric(horizontal: S.x3),
            decoration: BoxDecoration(
                color: color,
                borderRadius:
                    const BorderRadius.all(Radius.circular(R.md + S.hair))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: I.sm, color: C.white),
              const SizedBox(width: S.x2),
              Text(value,
                  style: F.n17.copyWith(
                      color: C.white, fontWeight: FontWeight.w700)),
            ]),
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
                style: F.num(F.cap).copyWith(color: p.ink3, fontWeight: FontWeight.w600)),
            const SizedBox(height: S.half),
            Text(_when(c, end),
                style: F.num(F.cap).copyWith(color: p.ink3, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(width: S.x2 + S.half),
          SizedBox(
            width: S.x2,
            height: S.x8,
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
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round);
    for (final y in [2.0, size.height - 2]) {
      canvas.drawCircle(Offset(x, y), 3, Paint()..color = C.white);
    }
  }

  @override
  bool shouldRepaint(HomeSpanPainter old) => old.color != color;
}
