// TRAVEL PLAN — moving the body clock to another time zone, from the Sleep
// planner. The plan itself is [buildTravelPlan] (compute/travel_plan.dart),
// rebuilt from the real nights each time the page opens; this page shows
// today's part of it, lets the light tasks be ticked, scores the days gone,
// and says when the nights show the user has adapted.

import 'package:flutter/material.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../compute/travel_plan.dart';
import '../../data/day_label.dart' show calendarDaysBetween;
import '../../data/db.dart';
import '../../state/clock_format.dart' show formatClockMinute;
import '../../state/travel_store.dart';
import '../profile/profile.dart' show SetRow, settingsGroup;
import '../profile/settings.dart' show settingsPage;
import '../ui2.dart';
import 'home_screen.dart' show go, repoOf;

/// The Sleep planner's way in: "Travelling?" or the trip under way.
class TravelLink extends StatelessWidget {
  const TravelLink({super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final trip = TravelStore.trip();
    final label = trip == null ? 'Travelling? Plan the time change' : '${trip.place} trip plan';
    return Pressable(
      onTap: () => openTravel(c),
      semanticLabel: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: S.tap),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(LucideIcons.plane, size: I.sm, color: p.ink2),
          const SizedBox(width: S.x2),
          Flexible(child: Text(label, style: F.body.copyWith(color: p.ink2))),
          const SizedBox(width: S.x1),
          Icon(LucideIcons.chevronRight, size: I.sm, color: p.ink3),
        ]),
      ),
    );
  }
}

/// Days from the landing day to the adapted one; null without both.
int? travelDaysToAdapt(String? landedLabel, String? adaptedLabel) {
  final landed = DateTime.tryParse(landedLabel ?? '');
  final adapted = DateTime.tryParse(adaptedLabel ?? '');
  // Calendar days: a 23 h day in between must not cost one.
  return landed == null || adapted == null
      ? null
      : calendarDaysBetween(landed, adapted);
}

/// The trip's page, or the setup sheet when there is no trip.
Future<void> openTravel(BuildContext c) async {
  if (TravelStore.trip() == null) {
    final made = await showTravelSetup(c);
    if (made != true || !c.mounted) return;
  }
  go(c, const TravelPlanScreen());
}

void _ensureZones() {
  try {
    tz.getLocation('UTC');
  } catch (_) {
    tzdata.initializeTimeZones();
  }
}

/// "Asia/Ho_Chi_Minh" → "Ho Chi Minh".
String placeOf(String zone) => zone.split('/').last.replaceAll('_', ' ');

String _offset(int min) {
  final sign = min < 0 ? '−' : '+';
  final a = min.abs();
  return 'UTC$sign${a ~/ 60}${a % 60 == 0 ? '' : ':${(a % 60).toString().padLeft(2, '0')}'}';
}

String _hours(int min) =>
    min % 60 == 0 ? '${min ~/ 60} h' : '${min ~/ 60} h ${min % 60} min';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Tue 17 Dec" from a `yyyy-MM-dd`.
String _day(String label) {
  final d = DateTime.tryParse(label);
  if (d == null) return label;
  return '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

String _at(int sec, int offsetMin) =>
    formatClockMinute((((sec ~/ 60) + offsetMin) % 1440 + 1440) % 1440);

String _span(TimeWindow w, int offsetMin) =>
    '${_at(w.fromSec, offsetMin)} – ${_at(w.toSec, offsetMin)}';

// ══════════════════ SETUP ══════════════════

/// Asks where and when; true once a trip is saved.
Future<bool?> showTravelSetup(BuildContext c) {
  _ensureZones();
  return AppSheet.show<bool>(c,
      title: 'Plan a trip', child: const _TravelSetup());
}

class _TravelSetup extends StatefulWidget {
  const _TravelSetup();

  @override
  State<_TravelSetup> createState() => _TravelSetupState();
}

class _TravelSetupState extends State<_TravelSetup> {
  late final List<String> _zones = [
    for (final z in tz.timeZoneDatabase.locations.keys)
      if (z.contains('/') && !z.startsWith('Etc/')) z,
  ]..sort((a, b) => placeOf(a).compareTo(placeOf(b)));
  String _query = '';
  String? _zone;
  DateTime? _depart, _arrive; // wall clock: home for departure, there for landing

  int? _destOffset(DateTime at) {
    final z = _zone;
    if (z == null) return null;
    return tz.TZDateTime.from(at, tz.getLocation(z)).timeZoneOffset.inMinutes;
  }

  int? get _departSec => _depart == null ? null : _depart!.millisecondsSinceEpoch ~/ 1000;

  int? get _arriveSec {
    final a = _arrive, z = _zone;
    if (a == null || z == null) return null;
    return tz.TZDateTime(tz.getLocation(z), a.year, a.month, a.day, a.hour, a.minute)
            .millisecondsSinceEpoch ~/
        1000;
  }

  Future<DateTime?> _pick(DateTime? was, String title) async {
    final now = DateTime.now();
    final day = await pickDate(context,
        initial: was ?? now,
        first: DateTime(now.year, now.month, now.day),
        last: DateTime(now.year + 1, now.month, now.day),
        title: title);
    if (day == null || !mounted) return null;
    final t = await pickTime(context,
        initial: was == null
            ? const TimeOfDay(hour: 10, minute: 0)
            : TimeOfDay.fromDateTime(was),
        title: title);
    if (t == null) return null;
    return DateTime(day.year, day.month, day.day, t.hour, t.minute);
  }

  void _save() {
    final z = _zone, d = _departSec, a = _arriveSec;
    if (z == null || d == null || a == null || a <= d) return;
    final home = DateTime.now().timeZoneOffset.inMinutes;
    final dest = _destOffset(_depart!)!;
    TravelStore.save(Trip(
      zone: z,
      place: placeOf(z),
      homeOffsetMin: home,
      destOffsetMin: dest,
      departSec: d,
      arriveSec: a,
      protectFrom: travelLabel(d - kPreShiftDays * 86400, home),
      protectTo: travelLabel(a + 10 * 86400, dest),
    ));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final q = _query.trim().toLowerCase();
    final hits = q.isEmpty
        ? const <String>[]
        : [
            for (final z in _zones)
              if (z.toLowerCase().replaceAll('_', ' ').contains(q)) z,
          ].take(6).toList();
    final now = DateTime.now();
    final d = _departSec, a = _arriveSec;
    final ok = _zone != null && d != null && a != null && a > d;
    String when(DateTime? t) => t == null
        ? 'Choose'
        : '${_day('${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}')} · ${formatClockMinute(t.hour * 60 + t.minute)}';
    final shift = _zone == null
        ? null
        : travelShift(now.timeZoneOffset.inMinutes, _destOffset(_depart ?? now)!);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_zone == null) ...[
          AppField(
            label: 'Destination',
            hint: 'A city or time zone',
            autofocus: true,
            onChanged: (v) => setState(() => _query = v),
          ),
          for (final z in hits)
            Pressable(
              onTap: () => setState(() => _zone = z),
              semanticLabel: placeOf(z),
              child: SizedBox(
                height: S.tap,
                child: Row(children: [
                  Icon(LucideIcons.mapPin, size: I.sm, color: p.ink3),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Text(placeOf(z),
                        style: F.body.copyWith(color: p.ink)),
                  ),
                  Text(_offset(_destOffsetOf(z, now)),
                      style: F.cap.copyWith(color: p.ink3)),
                ]),
              ),
            ),
        ] else
          SetRow(LucideIcons.mapPin, C.dialSleep, placeOf(_zone!),
              sub: shift == null
                  ? ''
                  : shift.$2 == 0
                      ? 'Same time as home'
                      : 'Your clock moves ${_hours(shift.$2)} '
                          '${shift.$1 == ShiftWay.earlier ? 'earlier' : 'later'}',
              value: 'Change',
              onTap: () => setState(() {
                    _zone = null;
                    _query = '';
                  })),
        const SizedBox(height: S.x2),
        SetRow(LucideIcons.plane, C.dialSleep, 'Departs',
            sub: 'Home time',
            value: when(_depart), onTap: () async {
          final t = await _pick(_depart, 'Departs');
          if (t != null && mounted) setState(() => _depart = t);
        }),
        SetRow(LucideIcons.mapPin, C.dialSleep, 'Lands',
            sub: _zone == null ? 'Local time there' : '${placeOf(_zone!)} time',
            value: when(_arrive), onTap: _zone == null
                ? null
                : () async {
                    final t = await _pick(_arrive ?? _depart, 'Lands');
                    if (t != null && mounted) setState(() => _arrive = t);
                  }),
        if (d != null && a != null && a <= d)
          Padding(
            padding: const EdgeInsets.only(top: S.x2),
            child: Text('The flight has to land after it leaves.',
                style: F.cap.copyWith(color: p.ink3)),
          ),
        const SizedBox(height: S.x6),
        Opacity(
          opacity: ok ? 1 : .4,
          child: BigButton('Make my plan', onTap: ok ? _save : null),
        ),
      ],
    );
  }

  static int _destOffsetOf(String zone, DateTime at) =>
      tz.TZDateTime.from(at, tz.getLocation(zone)).timeZoneOffset.inMinutes;
}

// ══════════════════ THE PLAN ══════════════════

class TravelPlanScreen extends StatefulWidget {
  const TravelPlanScreen({super.key});

  @override
  State<TravelPlanScreen> createState() => _TravelPlanScreenState();
}

class _TravelPlanScreenState extends State<TravelPlanScreen> {
  Trip? _trip = TravelStore.trip();
  TravelPlan? _plan;
  List<TravelNight> _since = const [];
  String? _adapted;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final trip = _trip;
    final repo = repoOf(context);
    if (trip == null || repo == null) {
      setState(() => _loaded = true);
      return;
    }
    final windows = await repo.sleepWindows(days: 60);
    final effs = <String, double>{
      for (final r in await LocalDb.metricSeries('efficiency'))
        if (r['date'] is String && r['value'] is num)
          r['date'] as String: (r['value'] as num).toDouble(),
    };
    if (!mounted) return;
    final nights = <TravelNight>[
      for (final w in windows)
        if (w['onset_ts'] is num && w['wake_ts'] is num)
          TravelNight((w['onset_ts'] as num).toInt(), (w['wake_ts'] as num).toInt(),
              efficiency: effs[w['date']]),
    ]..sort((a, b) => a.wakeSec.compareTo(b.wakeSec));
    // The plan's first morning is [kPreShiftDays] before the flight.
    final start = trip.departSec - kPreShiftDays * 86400 - 12 * 3600;
    final before = [for (final n in nights) if (n.wakeSec < start) n];
    final usual = before.length > kTravelUsualNights
        ? before.sublist(before.length - kTravelUsualNights)
        : before;
    final since = [for (final n in nights) if (n.wakeSec >= start) n];
    final plan = buildTravelPlan(
      usual: usual,
      since: since,
      ticks: trip.ticks,
      homeOffsetMin: trip.homeOffsetMin,
      destOffsetMin: trip.destOffsetMin,
      departSec: trip.departSec,
      arriveSec: trip.arriveSec,
    );
    final adapted = plan == null
        ? null
        : adaptedOn(plan, since, trip.arriveSec, trip.destOffsetMin);
    // The nights Sleep Consistency leaves out: the plan's, to the adapted day.
    if (plan != null && plan.days.isNotEmpty) {
      final updated = trip.copyWith(
        protectFrom: plan.days.first.label,
        protectTo: adapted ?? plan.days.last.label,
        adaptedOn: adapted,
      );
      if (updated.protectFrom != trip.protectFrom ||
          updated.protectTo != trip.protectTo ||
          updated.adaptedOn != trip.adaptedOn) {
        TravelStore.save(updated);
        _trip = updated;
      }
    }
    setState(() {
      _plan = plan;
      _since = since;
      _adapted = adapted;
      _loaded = true;
    });
  }

  void _tick(TravelDay d, {bool? sought, bool? avoided}) {
    final trip = _trip;
    if (trip == null) return;
    final was = trip.ticks[d.label] ?? const TravelTicks();
    final next = trip.copyWith(ticks: {
      ...trip.ticks,
      d.label: TravelTicks(
          sought: sought ?? was.sought, avoided: avoided ?? was.avoided),
    });
    TravelStore.save(next);
    setState(() => _trip = next);
  }

  void _finish() {
    final trip = _trip, plan = _plan;
    if (trip == null) return;
    final scored = [
      if (plan != null)
        for (var i = 0; i < plan.days.length; i++)
          if (plan.days[i].wakeSec < DateTime.now().millisecondsSinceEpoch ~/ 1000)
            ?travelDayAdherence(plan, trip, _since, i),
    ];
    final today = travelLabel(
        DateTime.now().millisecondsSinceEpoch ~/ 1000, trip.destOffsetMin);
    TravelStore.finish(TripReport(
      place: trip.place,
      from: trip.protectFrom,
      // Ended early: protect only what has happened.
      to: _adapted ?? (today.compareTo(trip.protectTo) < 0 ? today : trip.protectTo),
      adaptedOn: _adapted,
      daysToAdapt: travelDaysToAdapt(
          travelLabel(trip.arriveSec, trip.destOffsetMin), _adapted),
      adherence: scored.isEmpty
          ? null
          : (scored.reduce((a, b) => a + b) / scored.length).round(),
      shiftMin: plan?.shiftMin ?? 0,
      earlier: plan?.way == ShiftWay.earlier,
    ));
    Navigator.of(context).maybePop();
  }

  void _cancel() {
    TravelStore.cancel();
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext c) {
    final trip = _trip;
    if (trip == null) return settingsPage(c, 'Travel plan', const []);
    if (!_loaded) {
      return settingsPage(c, 'Travel plan', const [
        Padding(
          padding: EdgeInsets.only(top: S.x16),
          child: Center(child: CircularProgressIndicator.adaptive()),
        ),
      ]);
    }
    return TravelPlanView(
      trip: trip,
      plan: _plan,
      since: _since,
      adapted: _adapted,
      nowSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      onTick: _tick,
      onFinish: _finish,
      onCancel: _cancel,
    );
  }
}

/// A day's adherence ([travelAdherence]) against the night that ended it.
int? travelDayAdherence(
    TravelPlan? plan, Trip trip, List<TravelNight> since, int i) {
  if (plan == null) return null;
  final d = plan.days[i];
  return travelAdherence(d, i == 0 ? null : plan.days[i - 1], nightOf(d, since),
      trip.ticks[d.label] ?? const TravelTicks());
}

/// The trip's page as drawn: today's part of [plan], the days gone scored,
/// the adapted card, and the way out.
class TravelPlanView extends StatelessWidget {
  final Trip trip;

  /// Null with too few nights from before the trip.
  final TravelPlan? plan;
  final List<TravelNight> since;
  final String? adapted;
  final int nowSec;
  final void Function(TravelDay day, {bool? sought, bool? avoided}) onTick;
  final VoidCallback onFinish, onCancel;
  const TravelPlanView({
    super.key,
    required this.trip,
    required this.plan,
    this.since = const [],
    this.adapted,
    required this.nowSec,
    required this.onTick,
    required this.onFinish,
    required this.onCancel,
  });

  int? _adherence(int i) => travelDayAdherence(plan, trip, since, i);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final plan = this.plan;
    final note = Padding(
      padding: const EdgeInsets.only(top: S.x6),
      child: Text(
          'Times are home time before the flight and ${trip.place} time from '
          'it on. The body clock is the published model of Hannay, Booth & '
          'Forger (2019), run on your own nights and redone each morning. '
          'Nights the plan moves do not count against Sleep Consistency.',
          style: F.cap.copyWith(color: p.ink3, height: 1.4)),
    );
    final actions = Padding(
      padding: const EdgeInsets.only(top: S.x8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        BigButton(adapted != null ? 'Finish trip' : 'End trip',
            soft: adapted == null, onTap: onFinish),
        const SizedBox(height: S.x2),
        Center(
          child: Pressable(
            onTap: onCancel,
            semanticLabel: 'Delete this trip',
            child: SizedBox(
              height: S.tap,
              child: Center(
                child: Text('Delete this trip',
                    style: F.body.copyWith(color: p.ink3)),
              ),
            ),
          ),
        ),
      ]),
    );
    if (plan == null || plan.days.isEmpty) {
      return settingsPage(c, 'Travel plan', [
        const SizedBox(height: S.x6),
        StatusCard(
          'No plan yet',
          'The plan needs at least $kTravelMinNights nights of sleep from '
              'before the trip to know your usual night.',
          icon: LucideIcons.plane,
        ),
        actions,
      ]);
    }

    final now = nowSec;
    var today = 0;
    for (var i = 0; i < plan.days.length; i++) {
      if (plan.days[i].wakeSec <= now + 3 * 3600) today = i;
    }
    final d = plan.days[today];
    final off = d.beforeFlight ? trip.homeOffsetMin : trip.destOffsetMin;
    final ticks = trip.ticks[d.label] ?? const TravelTicks();
    final yesterday = today > 0 ? _adherence(today - 1) : null;

    return settingsPage(c, 'Travel plan', [
      const SizedBox(height: S.x4),
      Surface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(trip.place, style: F.t2.copyWith(color: p.ink)),
          const SizedBox(height: S.x1),
          Text(
              plan.shiftMin == 0
                  ? 'Same time as home'
                  : 'Moving your body clock ${_hours(plan.shiftMin)} '
                      '${plan.way == ShiftWay.earlier ? 'earlier' : 'later'} · '
                      'day ${today + 1} of ${plan.days.length}',
              style: F.body.copyWith(color: p.ink2)),
        ]),
      ),
      if (adapted case final on?) ...[
        const SizedBox(height: S.x4),
        InsightCard(
          'You have adapted to ${trip.place} time',
          'Two nights in a row on the local clock, at your usual length and '
              'efficiency, by ${_day(on)}.',
          icon: LucideIcons.circleCheck,
          color: C.dialSleep,
        ),
      ],
      settingsGroup(c, d.beforeFlight ? 'Today, home time' : 'Today', [
        SetRow(LucideIcons.sunrise, C.dialSleep, 'Wake up',
            value: _at(d.wakeSec, off)),
        if (d.flying)
          SetRow(LucideIcons.plane, C.dialSleep, 'Flight',
              sub: 'Sleep on board if your bedtime falls in it',
              value: '${_at(trip.departSec, trip.homeOffsetMin)} – '
                  '${_at(trip.arriveSec, trip.destOffsetMin)}'),
        if (d.seek case final w?)
          SetRow(LucideIcons.sun, C.dialSleep, 'Get bright light',
              sub: '${_span(w, off)} · outdoors if you can',
              switchValue: ticks.sought,
              onTap: () => onTick(d, sought: !ticks.sought)),
        if (d.avoid case final w?)
          SetRow(LucideIcons.glasses, C.dialSleep, 'Keep light low',
              sub: '${_span(w, off)} · sunglasses, indoors',
              switchValue: ticks.avoided,
              onTap: () => onTick(d, avoided: !ticks.avoided)),
        SetRow(LucideIcons.coffee, C.dialSleep, 'Last caffeine',
            value: _at(d.caffeineCutSec, off)),
        SetRow(LucideIcons.utensils, C.dialSleep, 'Last meal',
            value: _at(d.lastMealSec, off)),
        SetRow(LucideIcons.moon, C.dialSleep, 'Bed',
            // The flight's night is the destination's.
            sub: d.flying ? '${trip.place} time' : '',
            value: _at(d.bedSec, d.flying ? trip.destOffsetMin : off)),
      ]),
      if (yesterday != null)
        settingsGroup(c, '', [
          SetRow(LucideIcons.circleCheck, C.dialSleep, "Yesterday's adherence",
              sub: 'Sleep timing 75, light tasks 25',
              value: '$yesterday'),
        ]),
      settingsGroup(c, 'The plan', [
        for (var i = 0; i < plan.days.length; i++)
          () {
            final e = plan.days[i];
            final o = e.beforeFlight ? trip.homeOffsetMin : trip.destOffsetMin;
            final light = e.seek == null ? 'No light task' : 'Light ${_span(e.seek!, o)}';
            final score = i < today ? _adherence(i) : null;
            return SetRow(e.flying ? LucideIcons.plane : LucideIcons.moon,
                C.dialSleep, i == today ? 'Today' : _day(e.label),
                sub: '$light${score == null ? '' : ' · adherence $score'}',
                value: '${_at(e.bedSec, e.flying ? trip.destOffsetMin : o)} bed');
          }(),
      ]),
      note,
      actions,
    ]);
  }
}
