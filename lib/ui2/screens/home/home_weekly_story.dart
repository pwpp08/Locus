// The weekly story card in Home's deck: from Monday, last week in a few
// sentences of the person's own numbers (compute/weekly_story.dart), until
// it is opened or put away. Written once per week and kept, since its lever
// comes from a 90-day Behavior Insights read.

import 'dart:convert';

import '../../../compute/behavior_impact.dart';
import '../../../compute/personal_patterns.dart';
import '../../../compute/weekly_story.dart';
import '../../../data/day_label.dart';
import '../../../data/local_repository.dart';
import '../../../state/prefs.dart';
import '../behavior_insights.dart' show BehaviorInsightsData;
import '../dial_parts.dart' show dialSeries;
import 'home_daily_cards.dart';

const String kWeeklyStorySeenPref = 'weekly_story.seen_week';
const String _kCache = 'weekly_story.cache';

String _weekOf(String today) =>
    dayLabelOf(lastFinishedSunday(DateTime.parse(today)));

/// Opened or put away: no story until next week's.
void markWeeklyStorySeen(String today) =>
    Prefs.setString(kWeeklyStorySeenPref, _weekOf(today));

/// The card, or null once seen, or when the week had too little to tell.
Future<DailyCard?> weeklyStoryCard(LocalRepository repo, String today) async {
  final week = _weekOf(today);
  if (Prefs.getString(kWeeklyStorySeenPref, '') == week) return null;
  WeeklyStory? story;
  try {
    final c = jsonDecode(Prefs.getString(_kCache, '{}'));
    if (c is Map && c['week'] == week && c['title'] is String) {
      story = (title: c['title'] as String, body: c['body'] as String);
    }
  } catch (_) {}
  if (story == null) {
    final deltas = <WeekVsUsual>[
      for (final (m, key) in const [
        (PatternMetric.recovery, 'recovery'),
        (PatternMetric.sleep, 'tst_min'),
        (PatternMetric.strain, 'strain'),
      ])
        ?weekVsUsual(m, await dialSeries(repo, key), week),
    ];
    BehaviorImpact? lever;
    try {
      final open = rankedOf(
          (await BehaviorInsightsData.load(repo, week)).data.behaviors);
      if (open.isNotEmpty) {
        lever = open.reduce(
            (a, b) => b.impact!.abs() > a.impact!.abs() ? b : a);
      }
    } catch (_) {}
    story = weeklyStory(deltas, lever: lever);
    if (story == null) return null;
    Prefs.setString(_kCache,
        jsonEncode({'week': week, 'title': story.title, 'body': story.body}));
  }
  return DailyCard(DailyCardKind.weeklyStory, story.title, story.body);
}
