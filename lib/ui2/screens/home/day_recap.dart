// YOUR DAY IN REVIEW: a recap of the whole day from the day's own numbers,
// each set against the user's usual where one is known. It needs no AI and
// never says only that nothing stood out: a figure that is missing is left
// out, not guessed.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../coach/coach_config.dart';
import '../../../coach/coach_engine.dart';
import '../../../data/db.dart' show LocalDb;
import '../../../state/ai_master.dart';
import '../coach.dart' show CoachSeed, coachReadyNow, openCoachSheet;
import '../../../coach/coach_style.dart' show CoachStyle;
import '../coach_parts.dart' show aiMarkdown;
import 'home_my_day.dart' show DayReviewRow;

import '../../grammar.dart' show AppSheet;
import '../../theme.dart' show F, P, S;
import '../stress_monitor.dart' show StressMonitorData;
import 'home_data.dart';

/// What the coach is asked when Your Day In Review opens it.
const kDayReviewAsk = 'Recap my whole day so far: sleep, recovery, strain, '
    'workouts and activities, steps, stress and my journal, each compared '
    'with my usual. Say what went well and what to watch tonight.';

/// One line of the recap: [title] is the area, [body] what happened.
typedef RecapLine = ({String title, String body});

/// The day's recap. [sessions] are the day's logged workouts, [journalCount]
/// the number of journal entries written today (null when unknown).
List<RecapLine> buildDayRecap(
  HomeData d, {
  List<Map<String, dynamic>> sessions = const [],
  StressMonitorData? stress,
  int? journalCount,
}) {
  final out = <RecapLine>[];

  final sleep = d.sleepMin.value;
  if (!d.sleepMin.isEmpty && sleep != null) {
    final need = d.sleepNeedMin.value;
    final perf = d.sleepPerformance.value;
    out.add((
      title: 'Sleep',
      body: [
        'You slept ${hMinutes(sleep)}',
        if (need != null)
          sleep >= need
              ? ', meeting your ${hMinutes(need)} need'
              : ', ${hMinutes(need - sleep)} short of your ${hMinutes(need)} need',
        '.',
        if (perf != null) ' Sleep performance ${perf.round()}%.',
      ].join(),
    ));
  }

  final rec = d.readiness.value;
  if (!d.readiness.isEmpty && rec != null) {
    final band = rec >= 67
        ? 'a well-recovered start'
        : rec >= 34
            ? 'a middling start'
            : 'a low start';
    final rhr = d.rhr.value;
    out.add((
      title: 'Recovery',
      body: 'Recovery was ${rec.round()}%, $band to the day.'
          '${rhr != null ? ' Resting heart rate ${rhr.round()} bpm.' : ''}',
    ));
  }

  final strain = d.strain.value;
  if (!d.strain.isEmpty && strain != null) {
    out.add((
      title: 'Strain',
      body: 'Day strain reached ${strain.toStringAsFixed(1)} of 21'
          '${d.calories.value != null ? ', around ${d.calories.value!.round()} active kcal' : ''}.',
    ));
  }

  if (sessions.isNotEmpty) {
    final names = [
      for (final s in sessions)
        (s['title'] ?? s['type'] ?? 'Activity').toString(),
    ];
    final mins = sessions.fold<num>(
        0, (a, s) => a + ((s['duration_min'] as num?) ?? 0));
    out.add((
      title: 'Workouts',
      body: '${sessions.length == 1 ? 'One activity' : '${sessions.length} activities'}'
          ': ${names.join(', ')}'
          '${mins > 0 ? ' (${hMinutes(mins)} in all)' : ''}.',
    ));
  }

  final steps = d.steps.value;
  if (steps != null) {
    final goal = d.stepGoal;
    out.add((
      title: 'Steps',
      body: '${steps.round()} steps, '
          '${steps >= goal ? 'past' : '${(steps / goal * 100).round()}% of'} '
          'your $goal goal.',
    ));
  }

  if (stress != null && stress.baseline != null) {
    final high = stress.minutes.high;
    final typical = stress.typical?.high;
    out.add((
      title: 'Stress',
      body: 'High stress for ${hMinutes(high)}'
          '${typical != null ? (high > typical * 1.2 ? ', more than your usual ${hMinutes(typical)}' : high < typical * .8 ? ', less than your usual ${hMinutes(typical)}' : ', about your usual') : ''}.',
    ));
  }

  if (journalCount != null && journalCount > 0) {
    out.add((
      title: 'Journal',
      body: journalCount == 1
          ? 'You logged one thing in your journal today.'
          : 'You logged $journalCount things in your journal today.',
    ));
  }

  if (out.isEmpty) {
    out.add((
      title: 'Today',
      body: 'There is not enough recorded yet to recap this day. Wear the '
          'band and sync, and the day will fill in.',
    ));
  }
  return out;
}

/// Tapping Your Day In Review: the strip says "Analyzing…" while the coach
/// writes the recap from the day's own numbers (no prompt is posted to a
/// chat), then the coach opens with the recap as its first turn. Without AI, or
/// when the model cannot answer, the local recap sheet opens instead.
Future<void> runDayReview(
  BuildContext c, {
  required HomeData d,
  required String day,
  List<Map<String, dynamic>> sessions = const [],
  StressMonitorData? stress,
}) async {
  if (DayReviewRow.analyzing.value) return;
  final ai = AiMaster.on && coachReadyNow(c);
  final cfg = ai ? c.read<CoachConfig>() : null;
  DayReviewRow.analyzing.value = true;
  String? text;
  int logged = 0;
  try {
    logged = await journalLoggedToday(day);
    if (cfg != null) {
      final lines = buildDayRecap(d,
          sessions: sessions, stress: stress, journalCount: logged);
      text = await writeDayReview(cfg, lines);
    }
  } finally {
    DayReviewRow.analyzing.value = false;
  }
  // Opened once: for the rest of the day the strip is the plain coach bar.
  DayReviewRow.markSeen(day);
  if (!c.mounted) return;
  if (text != null) {
    await openCoachSheet(c,
        seed: CoachSeed('Recap my day', text, title: 'Your Day In Review'));
    return;
  }
  await openDayRecap(c,
      d: d, sessions: sessions, stress: stress, journalCount: logged);
}

/// What the model is told when it writes Your Day In Review. Unlike the
/// one-screen reviews this one is formatted, as the coach's own answers are:
/// short paragraphs, bold figures, a few bullets for tonight.
String dayReviewPrompt() => [
      'You are the coach inside a health app. The person has opened Your Day '
          'In Review and you write the recap of their day.',
      'Use only the facts given. Never invent a number, a cause or a trend '
          'that is not in them. If the facts are thin, say so in one sentence.',
      'Format it in markdown, in exactly this shape. First line: the '
          'takeaway of the day in one **bold** sentence. Then one or two very '
          'short plain sentences of summary. Then two to four sections, each '
          'a heading "## Title | gist" (title one or two words such as '
          'Recovery, Sleep, Strain, Tonight; gist at most five words with '
          'the key figure, such as "6h 34m of 7h 50m" or "3 things to do") '
          'followed by short sentences or bullets with the key figures in '
          '**bold**. The last section, Tonight, is two or three bullets of '
          'what to do or watch. No other headings, no questions, at most 170 '
          'words. Speak to the person as "you". No diagnoses.',
      CoachStyle.promptSection(),
    ].join('\n\n');

/// The model's recap of [lines], or null when it cannot be had.
Future<String?> writeDayReview(CoachConfig cfg, List<RecapLine> lines) async {
  try {
    final raw = await CoachEngine.chatOnce(config: cfg, messages: [
      {
        'role': 'system',
        'content': dayReviewPrompt(),
      },
      {
        'role': 'user',
        'content': [
          kDayReviewAsk,
          'Facts:',
          for (final l in lines) '${l.title}: ${l.body}',
        ].join(String.fromCharCode(10)),
      },
    ]);
    final (body, _) = splitReplies(raw);
    final t = body.trim();
    return t.isEmpty ? null : t;
  } catch (_) {
    return null;
  }
}

/// The recap as a sheet.
Future<void> openDayRecap(
  BuildContext c, {
  required HomeData d,
  List<Map<String, dynamic>> sessions = const [],
  StressMonitorData? stress,
  int? journalCount,
}) {
  final lines = buildDayRecap(d,
      sessions: sessions, stress: stress, journalCount: journalCount);
  return AppSheet.open<void>(
    c,
    scroll: true,
    builder: (c) {
      final p = P.of(c);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(S.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('YOUR DAY IN REVIEW', style: F.caps.copyWith(color: p.ink)),
              const SizedBox(height: S.x4),
              // The same formatting the coach's answers have.
              aiMarkdown(
                c,
                [for (final l in lines) '**${l.title}**\n${l.body}']
                    .join('\n\n'),
                F.body.copyWith(color: p.ink),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// How many things today's journal holds: its tags plus its numeric fields.
Future<int> journalLoggedToday(String day) async {
  try {
    final rows = await LocalDb.journalRows(sinceDaysEpoch: day);
    var n = 0;
    for (final r in rows.where((r) => r['date'] == day)) {
      final t = r['tags_json'];
      final tags = t is String && t.isNotEmpty ? jsonDecode(t) : null;
      if (tags is List) n += tags.length;
      if (tags is Map) n += tags.length;
    }
    n += (await LocalDb.journalMetricsForDay(day)).length;
    return n;
  } catch (_) {
    return 0;
  }
}
