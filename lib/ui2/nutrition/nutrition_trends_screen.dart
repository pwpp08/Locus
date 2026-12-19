// NUTRITION TRENDS — calories eaten per day against the target, the averages
// over complete days, the weight trend, burned against eaten, and the
// expenditure estimate (with which source it came from).
//
// Honest by construction: an average counts only the days the store calls
// complete, "logged days" says how many of the range had any entry, a figure
// with no source reads "—", and the expenditure card names how it was worked
// out. Every chart is the shared scrub system (DESIGN.md §12).

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../compute/expenditure.dart';
import '../../compute/nutrition_trends.dart';
import '../../data/day_label.dart';
import '../../data/db.dart';
import '../../data/nutrition_goals.dart';
import '../../data/nutrition_store.dart';
import '../../state/units_controller.dart';
import '../../theme/theme_switcher.dart' show themedRoute;
import '../ui2.dart';

/// Opens the Trends page.
Future<void> openNutritionTrends(BuildContext c) => Navigator.of(c).push(
      themedRoute((_) => const NutritionTrendsScreen(),
          name: 'NutritionTrendsScreen'),
    );

/// Whether weights are shown in pounds. False when no unit setting is above.
bool nutritionImperial(BuildContext c) {
  try {
    return Provider.of<UnitsController>(c, listen: false).isImperial;
  } catch (_) {
    return false;
  }
}

const double _kgPerLb = 0.45359237;

/// The page every nutrition screen stands on: the Health tab's ground, slate
/// under the header darkening to near-black, at fixed depths.
Widget nutritionPage(BuildContext c, Widget child) {
  final h = MediaQuery.sizeOf(c).height;
  return Scaffold(
    backgroundColor: HT.foot,
    body: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [...HT.page, HT.foot],
          stops: [
            for (final dp in HT.pageDepths) (dp / h).clamp(0.0, 1.0),
            1,
          ],
        ),
      ),
      child: SafeArea(child: child),
    ),
  );
}

/// A nutrition card: the app's dark card gradient ([NU.card]), or [color].
Widget nutritionVeil({required Widget child, EdgeInsets? pad, Color? color}) =>
    Container(
      width: double.infinity,
      padding: pad ??
          const EdgeInsets.fromLTRB(
              HT.padX, HT.padTop + S.x1, HT.padX, HT.padBottom),
      decoration: color == null
          ? NU.card
          : BoxDecoration(color: color, borderRadius: NU.r),
      child: child,
    );

String _fmt(double? v) {
  if (v == null || !v.isFinite) return '—';
  final r = v.round();
  final s = r.abs().toString();
  final b = StringBuffer(r < 0 ? '−' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// 2,350 -> "2.4k" for an axis; below a thousand as is.
String _k(double v) {
  if (v.abs() < 1000) return v.round().toString();
  final t = (v / 1000).toStringAsFixed(1);
  return '${t.endsWith('.0') ? t.substring(0, t.length - 2) : t}k';
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

DateTime _date(String label) => DateTime.parse(label);

/// "Wed, Dec 3".
String _longDay(String label) {
  final d = _date(label);
  return '${_days[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}';
}

/// "Mon\n7" for a week; "Dec\n6" every fifth day for a month; '' between.
List<String> _xLabels(List<String> days, int range) => [
      for (var i = 0; i < days.length; i++)
        if (range <= 7)
          '${_days[_date(days[i]).weekday - 1]}\n${_date(days[i]).day}'
        else if ((days.length - 1 - i) % 5 == 0)
          '${_months[_date(days[i]).month - 1]}\n${_date(days[i]).day}'
        else
          '',
    ];

// ══════════════════ the screen ══════════════════

class NutritionTrendsScreen extends StatefulWidget {
  /// Data to show instead of reading the database (tests, the gallery).
  final TrendsData? data;
  const NutritionTrendsScreen({super.key, this.data});

  @override
  State<NutritionTrendsScreen> createState() => _NutritionTrendsScreenState();
}

class _NutritionTrendsScreenState extends State<NutritionTrendsScreen> {
  TrendsData? _data;
  bool _failed = false;
  int _range = 0;

  @override
  void initState() {
    super.initState();
    _data = widget.data;
    if (_data == null) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final db = await LocalDb.instance;
      final d = await loadTrends(db);
      if (mounted) setState(() => _data = d);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext c) {
    final d = _data;
    final range = _range == 0 ? 7 : 30;
    final imperial = nutritionImperial(c);
    return nutritionPage(
      c,
      Column(children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar('Trends'),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x16 + S.x8),
              children: [
                if (d == null && !_failed)
                  const Padding(
                    padding: EdgeInsets.only(top: S.x16),
                    child: Center(child: CircularProgressIndicator.adaptive()),
                  )
                else if (d == null)
                  StatusCard(
                    'Could not load your trends',
                    'The log could not be read just now.',
                    fix: 'Try again',
                    icon: LucideIcons.circleAlert,
                    onFix: () {
                      setState(() => _failed = false);
                      _load();
                    },
                  )
                else ...[
                  RangeSegments(
                    const ['7 days', '30 days'],
                    _range,
                    (i) => setState(() => _range = i),
                    width: null,
                  ),
                  const SizedBox(height: S.x3),
                  _CaloriesCard(key: ValueKey('cal$range'), data: d, range: range),
                  const SizedBox(height: S.x3),
                  if (d.last(range).daysLogged > 0) ...[
                    _MacrosCard(data: d, range: range),
                    const SizedBox(height: S.x3),
                  ],
                  _LoggingCard(data: d, range: range),
                  const SizedBox(height: S.x3),
                  _WeightCard(data: d, imperial: imperial),
                  const SizedBox(height: S.x3),
                  _EnergyCard(key: ValueKey('en$range'), data: d, range: range),
                  const SizedBox(height: S.x3),
                  _ExpenditureCard(data: d),
                ],
              ],
            ),
          ),
        ]),
    );
  }
}

// ══════════════════ shared pieces ══════════════════

class _Card extends StatelessWidget {
  final String title;

  /// A short figure at the end of the title's line.
  final String? trailing;
  final Widget child;
  const _Card({required this.title, required this.child, this.trailing});

  @override
  Widget build(BuildContext c) {
        return nutritionVeil(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(title.toUpperCase(),
                  style: HM.kicker.copyWith(color: DC.pure),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
            if (trailing != null) ...[
              const SizedBox(width: S.x2),
              Text(trailing!,
                  style: F.num(F.cap).copyWith(
                      color: P.of(c).ink2, fontWeight: FontWeight.w700)),
            ],
          ]),
          const SizedBox(height: S.x3),
          child,
        ],
      ),
    );
  }
}

/// What a card says while it has nothing to draw.
class _Nothing extends StatelessWidget {
  final String what, why;
  const _Nothing(this.what, this.why);
  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(what,
            style:
                F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
        const SizedBox(height: S.x1),
        Text(why, style: F.cap.copyWith(color: p.ink3, height: 1.4)),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot(this.color);
  @override
  Widget build(BuildContext c) => Container(
        width: S.x2,
        height: S.x2,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );
}

/// A grey line under a chart or table, centred (DESIGN.md §4).
class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);
  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.only(top: S.x3),
        child: Text(text,
            textAlign: TextAlign.center,
            style: F.cap.copyWith(color: P.of(c).ink3, height: 1.4)),
      );
}

class _Legend extends StatelessWidget {
  final List<(Color, String)> items;
  const _Legend(this.items);
  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.only(top: S.x3),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: S.x4,
        runSpacing: S.x1,
        children: [
          for (final (color, name) in items)
            Row(mainAxisSize: MainAxisSize.min, children: [
              _Dot(color),
              const SizedBox(width: S.x1 + S.half),
              Text(name.toUpperCase(),
                  style: F.over.copyWith(color: p.ink2)),
            ]),
        ],
      ),
    );
  }
}

Widget _hair(P p) => Container(height: S.hair, color: p.line);

// ══════════════════ calories ══════════════════

class _CaloriesCard extends StatefulWidget {
  final TrendsData data;
  final int range;
  const _CaloriesCard({super.key, required this.data, required this.range});
  @override
  State<_CaloriesCard> createState() => _CaloriesCardState();
}

class _CaloriesCardState extends State<_CaloriesCard> {
  int? _at;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final win = widget.data.last(widget.range);
    final days = win.days;
    final target = widget.data.goals.kcal;
    final mean = win.meanKcal.value;
    final anyKcal = days.any((d) => d.kcal.value != null);

    if (!anyKcal) {
      return const _Card(
        title: 'Calories eaten',
        child: _Nothing(
          'No meals logged in this range',
          'Log what you eat and each day shows up here as a column.',
        ),
      );
    }

    // A complete day with macros on every entry is a stack of where its
    // calories came from; anything else is a plain grey column.
    final values = <double?>[];
    final stacks = <List<double>?>[];
    for (final d in days) {
      final k = d.kcal.value;
      values.add(k);
      List<double>? st;
      if (k != null &&
          d.countsTowardAverages &&
          d.protein.complete &&
          d.carbs.complete &&
          d.fat.complete) {
        final m = [d.protein.value! * 4, d.carbs.value! * 4, d.fat.value! * 9];
        final sum = m.fold<double>(0, (a, b) => a + b);
        if (sum > 0) st = [for (final x in m) k * x / sum];
      }
      stacks.add(st);
    }

    final top = [
      for (final v in values) ?v,
      ?target,
    ].fold<double>(0, (a, b) => b > a ? b : a);
    final axis = AxisSpec.of([0, top == 0 ? 1 : top], ticks: 4, floor: 0)!;
    final at = _at;

    String caption;
    String value;
    Widget? under;
    if (at != null && at < days.length) {
      final d = days[at];
      caption = _longDay(d.date);
      final k = d.kcal.value;
      value = _fmt(k);
      if (d.logged && d.kcal.value == null) value = '—';
      under = _dayUnder(c, d);
    } else {
      final k = mean;
      if (k != null) {
        caption = 'Daily average';
        value = _fmt(k);
        final diff = target == null ? null : (k - target).round();
        under = Text(
          diff == null
              ? 'No target set'
              : diff == 0
                  ? 'Right on your target'
                  : '${_fmt(diff.abs().toDouble())} kcal '
                      '${diff < 0 ? 'under' : 'over'} your target',
          style: F.cap.copyWith(color: p.ink3),
        );
      } else {
        // No complete day yet: the newest day with a figure, not a dash.
        final last = days.lastWhere((d) => d.kcal.value != null);
        caption = last.date == widget.data.today
            ? 'Today so far'
            : _longDay(last.date);
        value = _fmt(last.kcal.value);
        under = Text('Averages start after one full day of logging',
            style: F.cap.copyWith(color: p.ink3));
      }
    }

    final dim = Color.alphaBlend(p.ink3.withValues(alpha: .5), p.card);
    return _Card(
      title: 'Calories eaten',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScrubReadout(
              caption: caption, value: value, unit: 'kcal', under: under, big: false),
          const SizedBox(height: S.x2),
          ScrubColumns(
            values: values,
            stacks: stacks,
            segmentColors: const [NC.protein, NC.carbs, NC.fat],
            xLabels: _xLabels([for (final d in days) d.date], widget.range),
            lo: axis.min,
            hi: axis.max,
            ticks: axis.tickValues,
            tickText: _k,
            color: dim,
            height: 210,
            gutter: S.x8 + S.x1,
            marks: [
              if (target != null && target >= axis.min && target <= axis.max)
                (from: 0, to: days.length - 1, v: target, text: 'Target ${_fmt(target)}', note: null, tone: null),
            ],
            onScrub: (i) => setState(() => _at = i),
            label: 'Calories eaten per day',
            describe: (i) {
              final d = days[i];
              return '${_longDay(d.date)}, ${d.kcal.value == null ? 'nothing logged' : '${_fmt(d.kcal.value)} calories'}';
            },
          ),
          _Legend([
            if (stacks.any((x) => x != null)) ...[
              (NC.protein, 'Protein'),
              (NC.carbs, 'Carbs'),
              (NC.fat, 'Fat'),
            ],
            if (stacks.any((x) => x == null) &&
                [for (var i = 0; i < values.length; i++) values[i] != null && stacks[i] == null]
                    .contains(true))
              (dim, 'Partial day'),
          ]),
        ],
      ),
    );
  }

  Widget? _dayUnder(BuildContext c, NutritionDay d) {
    final p = P.of(c);
    if (!d.logged) {
      return Text('Nothing logged', style: F.cap.copyWith(color: p.ink3));
    }
    Widget m(Color color, String name, NutrientTotal t) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Dot(color),
            const SizedBox(width: S.x1 + S.half),
            Text(
              '$name ${t.value == null ? '—' : '${t.value!.round()} g'}',
              style: F.cap.copyWith(color: p.ink2),
            ),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: S.x3, runSpacing: S.x1, children: [
          m(NC.protein, 'Protein', d.protein),
          m(NC.carbs, 'Carbs', d.carbs),
          m(NC.fat, 'Fat', d.fat),
        ]),
        if (d.state == DayLogState.partial || d.state == DayLogState.inProgress)
          Padding(
            padding: const EdgeInsets.only(top: S.x1),
            child: Text(
              d.state == DayLogState.inProgress
                  ? 'Today is still going, so it is not in the average.'
                  : 'Partial day, left out of the average.',
              style: F.cap.copyWith(color: p.ink3),
            ),
          ),
      ],
    );
  }
}

// ══════════════════ macros ══════════════════

/// Protein, carbs and fat: the average over the target, a bar of how far that
/// gets, and the range's days as small columns under the target's line.
class _MacrosCard extends StatelessWidget {
  final TrendsData data;
  final int range;
  const _MacrosCard({required this.data, required this.range});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final win = data.last(range);
    final g = data.goals;
    final rows = [
      ('Protein', NC.protein, win.meanProtein, g.proteinG,
          [for (final d in win.days) d.protein.value]),
      ('Carbs', NC.carbs, win.meanCarbs, g.carbsG,
          [for (final d in win.days) d.carbs.value]),
      ('Fat', NC.fat, win.meanFat, g.fatG,
          [for (final d in win.days) d.fat.value]),
    ];
    final counted = win.counted.length;
    // No full day yet: the newest logged day's own figures, named as such.
    final logged = [for (final d in win.days) if (d.logged) d];
    final newest = counted == 0 && logged.isNotEmpty ? logged.last : null;
    final only = newest == null
        ? null
        : newest.date == data.today
            ? 'Today so far'
            : _longDay(newest.date);
    final shown = [
      for (final (i, r) in rows.indexed)
        newest == null
            ? r.$3.value
            : [newest.protein, newest.carbs, newest.fat][i].value,
    ];
    return _Card(
      title: 'Macros',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: S.x4),
                  child: _hair(p)),
            _MacroTrend(
                rows[i].$1, rows[i].$2, shown[i], rows[i].$4, rows[i].$5,
                note: only),
          ],
          _Note(counted == 0
              ? 'Averages start after one full day of logging.'
              : 'Averages from $counted full ${counted == 1 ? 'day' : 'days'}.'),
        ],
      ),
    );
  }
}

class _MacroTrend extends StatelessWidget {
  final String name;
  final Color color;
  final double? mean, target;
  final List<double?> days;

  /// Said in place of the share of the target, when [mean] is one day's.
  final String? note;
  const _MacroTrend(this.name, this.color, this.mean, this.target, this.days,
      {this.note});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final m = mean, t = target;
    final has = t != null && t > 0;
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _Dot(color),
        const SizedBox(width: S.x2),
        Flexible(
          child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NU.legend.copyWith(color: p.ink2)),
        ),
      ]),
      const SizedBox(height: S.x1),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
                text: m == null ? '—' : _fmt(m),
                style: NU.cardFigure.copyWith(color: p.ink)),
            TextSpan(
                text: has ? ' /${_fmt(t)} g' : ' g',
                style: NU.legend.copyWith(color: p.ink3)),
          ]),
          maxLines: 1,
        ),
      ),
      const SizedBox(height: S.half),
      Text(
          note != null
              ? note!
              : !has
              ? 'No target'
              : m == null
                  ? 'No average yet'
                  : '${(m / t * 100).round()}% of target',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NU.macroSub.copyWith(color: p.ink3)),
    ]);
    final chart = SizedBox(
      height: S.x12 + S.x2,
      child: CustomPaint(
        size: Size.infinite,
        painter: _Columns(days, has ? t : null, color, NC.track, p.ink),
      ),
    );
    return Semantics(
      container: true,
      child: bigText(c)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [text, const SizedBox(height: S.x2), chart])
          : Row(children: [
              Expanded(flex: 5, child: text),
              const SizedBox(width: S.x4),
              Expanded(flex: 6, child: chart),
            ]),
    );
  }
}

/// A macro's days as columns from the floor, a dashed line at the target.
class _Columns extends CustomPainter {
  _Columns(this.v, this.target, this.color, this.track, this.ink);
  final List<double?> v;
  final double? target;
  final Color color, track, ink;

  @override
  void paint(Canvas cv, Size s) {
    final t = target;
    final top = [for (final x in v) ?x, ?t]
        .fold<double>(0, (a, b) => b > a ? b : a);
    final slot = s.width / v.length;
    final w = slot * (v.length <= 7 ? .56 : .62);
    for (var i = 0; i < v.length; i++) {
      final x = v[i];
      final h = x == null || x <= 0 || top <= 0
          ? S.half
          : (x / top * s.height).clamp(S.half, s.height).toDouble();
      cv.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(i * slot + (slot - w) / 2, s.height - h, w, h),
              const Radius.circular(R.sm / 3)),
          Paint()..color = x == null || x <= 0 ? track : color);
    }
    if (t == null || top <= 0) return;
    final y = (s.height - t / top * s.height).clamp(.5, s.height).toDouble();
    final dash = Paint()
      ..color = ink.withValues(alpha: .5)
      ..strokeWidth = 1;
    for (var x = 0.0; x < s.width; x += S.x2) {
      cv.drawLine(Offset(x, y), Offset(x + S.x1, y), dash);
    }
  }

  @override
  bool shouldRepaint(_Columns o) => true;
}

// ══════════════════ logging ══════════════════

/// Which days were logged: a square each, full, partial or empty.
class _LoggingCard extends StatelessWidget {
  final TrendsData data;
  final int range;
  const _LoggingCard({required this.data, required this.range});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final win = data.last(range);
    final week = range <= 7;
    final mid = p.ink.withValues(alpha: .34);

    Color fill(NutritionDay d) => !d.logged
        ? NC.track
        : d.countsTowardAverages
            ? p.ink
            : mid;

    Widget cell(NutritionDay d) => AspectRatio(
          aspectRatio: week ? 1.15 : 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
                color: fill(d),
                borderRadius: BorderRadius.circular(week ? R.sm : R.sm / 2)),
            child: week && d.logged
                ? Icon(
                    d.countsTowardAverages
                        ? LucideIcons.check
                        : LucideIcons.minus,
                    size: I.sm,
                    color: d.countsTowardAverages ? p.bg : p.ink)
                : null,
          ),
        );

    final Widget grid = week
        ? Row(children: [
            for (final d in win.days)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: S.x1),
                  child: Column(children: [
                    cell(d),
                    const SizedBox(height: S.x1 + S.half),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(_days[_date(d.date).weekday - 1],
                          style: NU.dayName.copyWith(
                              color: d.date == data.today ? p.ink : p.ink3)),
                    ),
                  ]),
                ),
              ),
          ])
        : Column(children: [
            for (var r = 0; r < win.days.length; r += 10)
              Row(children: [
                for (var i = r; i < r + 10; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(S.half + S.hair),
                      child: i < win.days.length
                          ? cell(win.days[i])
                          : const SizedBox.shrink(),
                    ),
                  ),
              ]),
          ]);

    return _Card(
      title: 'Days logged',
      trailing: '${win.daysLogged} of ${win.span}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          grid,
          _Legend([(p.ink, 'Full day'), (mid, 'Partial'), (NC.track, 'Empty')]),
          if (win.daysExcluded > 0)
            const _Note(
                'A full day has calories on every entry and something logged after 5 pm. Partial days stay out of the averages.'),
        ],
      ),
    );
  }
}

// ══════════════════ weight ══════════════════

class _WeightCard extends StatefulWidget {
  final TrendsData data;
  final bool imperial;
  const _WeightCard({required this.data, required this.imperial});
  @override
  State<_WeightCard> createState() => _WeightCardState();
}

class _WeightCardState extends State<_WeightCard> {
  int? _at;

  double _u(double kg) => widget.imperial ? kg / _kgPerLb : kg;
  String get _unit => widget.imperial ? 'lb' : 'kg';
  String _w(double v) => v.toStringAsFixed(1);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final d = widget.data;
    final end = _date(d.today);
    final days = [
      for (var i = kWeightDays - 1; i >= 0; i--)
        dayLabelOf(DateTime(end.year, end.month, end.day - i)),
    ];
    final trend = d.weightTrend;
    final values = <double?>[
      for (final k in days)
        if (d.weightRaw.containsKey(k) && trend[k] != null) _u(trend[k]!) else null,
    ];
    final have = [for (final v in values) ?v];
    if (have.isEmpty) {
      return const _Card(
        title: 'Weight',
        child: _Nothing(
          'No weight entered in the last 90 days',
          'Add your weight in the journal and the smoothed trend is drawn here.',
        ),
      );
    }

    final mn = have.reduce((a, b) => a < b ? a : b);
    final mx = have.reduce((a, b) => a > b ? a : b);
    final room = (mx - mn) * .15 > 0.5 ? (mx - mn) * .15 : 0.5;
    final axis = AxisSpec.of([mn - room, mx + room], ticks: 4, format: axisFixed)!;
    final now = d.weightNow;
    final at = _at;

    String caption, value;
    Widget? under;
    if (at != null) {
      caption = _longDay(days[at]);
      value = values[at] == null ? '—' : _w(values[at]!);
      final raw = d.weightRaw[days[at]];
      under = Text(
        raw == null ? 'No entry this day' : 'Entered ${_w(_u(raw))} $_unit',
        style: F.cap.copyWith(color: p.ink3),
      );
    } else {
      caption = 'Trend weight';
      value = now == null ? '—' : _w(_u(now));
      under = Text(
        now == null ? 'No entry in the last week' : 'Smoothed over your entries',
        style: F.cap.copyWith(color: p.ink3),
      );
    }

    final markers = have.length <= 16;
    final changes = d.weightChanges;
    return _Card(
      title: 'Weight',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScrubReadout(
              caption: caption, value: value, unit: _unit, under: under, big: false),
          const SizedBox(height: S.x2),
          ScrubLine(
            values: values,
            xLabels: [
              for (var i = 0; i < days.length; i++)
                if ((days.length - 1 - i) % 15 == 0)
                  '${_months[_date(days[i]).month - 1]}\n${_date(days[i]).day}'
                else
                  '',
            ],
            lo: axis.min,
            hi: axis.max,
            ticks: axis.tickValues,
            tickText: (v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1),
            color: C.dialStrain,
            markers: markers,
            gap: 4,
            height: 190,
            gutter: S.x8 + S.x1,
            onScrub: (i) => setState(() => _at = i),
            label: 'Weight trend, last 90 days',
            describe: (i) =>
                '${_longDay(days[i])}, ${values[i] == null ? 'no entry' : '${_w(values[i]!)} $_unit'}',
          ),
          const SizedBox(height: S.x3),
          if (bigText(c))
            for (final ch in changes)
              Padding(
                  padding: const EdgeInsets.only(bottom: S.x2),
                  child: _change(c, ch))
          else
            Row(children: [
              for (final ch in changes) Expanded(child: _change(c, ch)),
            ]),
          const _Note(
              'The line is smoothed, so one day of water does not read as a change.'),
        ],
      ),
    );
  }

  /// "30 days" over its change, the triangle coloured by the macro goal.
  Widget _change(BuildContext c, WeightChange ch) {
    final p = P.of(c);
    final v = ch.kg == null ? null : _u(ch.kg!);
    final steady = v != null && v.abs() < .05;
    return Column(children: [
      Text('${ch.days} days', style: NU.macroSub.copyWith(color: p.ink3)),
      const SizedBox(height: S.x1),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (v != null && !steady) ...[
            DeltaTriangle(
                up: v > 0,
                color: deltaTone(NutritionGoals.weightImproved(v > 0)),
                size: S.x2 + S.half),
            const SizedBox(width: S.x1),
          ],
          Text(v == null ? '—' : '${v.abs().toStringAsFixed(1)} $_unit',
              style: NU.macroVal.copyWith(color: v == null ? p.ink3 : p.ink)),
        ]),
      ),
    ]);
  }
}

// ══════════════════ energy ══════════════════

class _EnergyCard extends StatefulWidget {
  final TrendsData data;
  final int range;
  const _EnergyCard({super.key, required this.data, required this.range});
  @override
  State<_EnergyCard> createState() => _EnergyCardState();
}

class _EnergyCardState extends State<_EnergyCard> {
  int? _at;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final d = widget.data;
    final win = d.last(widget.range);
    final days = win.days;
    final burned = <double?>[
      for (final x in days) x.date == d.today ? null : d.strap[x.date],
    ];
    // Eaten counts only on complete days: a partial day would read as a
    // deficit that was only a missed meal.
    final eaten = <double?>[
      for (final x in days) x.countsTowardAverages ? x.kcal.value : null,
    ];
    final haveB = [for (final v in burned) ?v];
    final haveE = [for (final v in eaten) ?v];
    if (haveB.isEmpty && haveE.isEmpty) {
      return const _Card(
        title: 'Energy',
        child: _Nothing(
          'Nothing to compare yet',
          'This sets what your band measured you burned against what you logged eating, once there are days with both.',
        ),
      );
    }

    final top = [...haveB, ...haveE].fold<double>(0, (a, b) => b > a ? b : a);
    final axis = AxisSpec.of([0, top == 0 ? 1 : top], ticks: 4, floor: 0)!;
    double? mean(List<double> v) =>
        v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
    final at = _at;

    // Days with both a measured burn and a complete day of eating.
    final both = <double>[
      for (var i = 0; i < days.length; i++)
        if (burned[i] != null && eaten[i] != null) burned[i]! - eaten[i]!,
    ];

    String caption;
    double? b, e;
    if (at != null) {
      caption = _longDay(days[at].date);
      b = burned[at];
      e = eaten[at];
    } else {
      caption = 'Average · ${widget.range} days';
      b = mean(haveB);
      e = mean(haveE);
    }
    Widget fig(Color color, String name, double? v) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(_fmt(v),
                  style: F.n24.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: S.x1),
            Row(children: [
              _Dot(color),
              const SizedBox(width: S.x1 + S.half),
              Expanded(
                child: Text(name.toUpperCase(),
                    style: F.over.copyWith(color: p.ink2),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
            ]),
          ]),
        );

    final gap = both.length >= 3 ? mean(both) : null;
    return _Card(
      title: 'Energy',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(caption.toUpperCase(), style: F.num(F.over).copyWith(color: p.ink2)),
          const SizedBox(height: S.x1),
          Row(children: [
            fig(C.dialStrain, 'Burned (band)', b),
            const SizedBox(width: S.x3),
            fig(p.ink, 'Eaten', e),
          ]),
          const SizedBox(height: S.x2),
          ScrubPair(
            a: burned,
            b: eaten,
            aLabels: widget.range <= 7
                ? [for (final v in burned) v == null ? '' : _k(v)]
                : [for (final _ in burned) ''],
            bLabels: widget.range <= 7
                ? [for (final v in eaten) v == null ? '' : _k(v)]
                : [for (final _ in eaten) ''],
            xLabels: _xLabels([for (final x in days) x.date], widget.range),
            lo: axis.min,
            hi: axis.max,
            ticks: axis.tickValues,
            tickText: _k,
            colorA: C.dialStrain,
            colorB: p.ink,
            markers: widget.range <= 7,
            height: 210,
            gutter: S.x8 + S.x1,
            onScrub: (i) => setState(() => _at = i),
            label: 'Calories burned and eaten per day',
            describe: (i) =>
                '${_longDay(days[i].date)}, burned ${_fmt(burned[i])}, eaten ${_fmt(eaten[i])}',
          ),
          if (gap != null)
            _Note(
              'On ${both.length} days with both, you ate about ${_fmt(gap.abs())} kcal '
              '${gap >= 0 ? 'below' : 'above'} what your band measured. '
              'Eaten shows complete days only.',
            )
          else
            const _Note(
                'Eaten shows complete days only. The gap appears once 3 days have both.'),
        ],
      ),
    );
  }
}

// ══════════════════ expenditure ══════════════════

class _ExpenditureCard extends StatelessWidget {
  final TrendsData data;
  const _ExpenditureCard({required this.data});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final est = data.expenditure;
    final complete = data.last(28).counted.length;

    final (String source, String how) = switch (est?.source) {
      ExpenditureSource.adaptive => (
          'Adaptive estimate',
          'Worked out from the calories you logged on ${est!.days} complete days and how your weight trend moved over the same time.'
        ),
      ExpenditureSource.strap => (
          'Measured by your band',
          'The average of what your band measured over ${est!.days} days. With 14 complete logged days and weights at least 10 days apart it switches to an estimate from your food and weight.'
        ),
      ExpenditureSource.formula => (
          'Formula estimate',
          'Estimated from your age, height, weight and sex. A measured figure replaces it once your band has a few days of data.'
        ),
      null => (
          'Not available yet',
          'It needs your age, height, weight and sex in your profile, or a few days of band data.'
        ),
    };

    return _Card(
      title: 'Expenditure',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScrubReadout(
            caption: source,
            value: est == null ? '—' : _fmt(est.kcal),
            unit: 'kcal a day',
            big: false,
          ),
          const SizedBox(height: S.x3),
          Text(how, style: F.cap.copyWith(color: p.ink2, height: 1.5)),
          if (est?.source != ExpenditureSource.adaptive) ...[
            const SizedBox(height: S.x4),
            Row(children: [
              Expanded(
                child: Text('Complete logged days',
                    style: F.cap.copyWith(color: p.ink2)),
              ),
              Text('${complete > 14 ? 14 : complete} of 14',
                  style: F
                      .num(F.cap)
                      .copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: S.x2),
            ClipRRect(
              borderRadius: NU.barR,
              child: Stack(children: [
                Container(height: S.x2, color: p.ink.withValues(alpha: .12)),
                FractionallySizedBox(
                  widthFactor: (complete / 14).clamp(0.0, 1.0),
                  child: Container(height: S.x2, color: p.ink),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}
