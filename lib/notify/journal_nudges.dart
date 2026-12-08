// The journal's notification words. The TITLE never changes, so the
// notification is recognisable as the journal at a glance; the line under it
// rotates by day, so the same sentence is not read every evening (the user,
// 2026-12-04). No guilt, no count, no reference to a day that was missed.

/// The journal notification's title, on every one of them.
const String kJournalNudgeTitle = 'Daily Journal';

/// The lines under it, one per day in turn.
const List<String> kJournalNudges = [
  'How was today? Mood, energy, stress — a minute of it.',
  'A late coffee, a drink, a long day? A minute here tells your recovery why.',
  'What shaped your day? A few taps before bed.',
  'Tomorrow’s recovery makes more sense with tonight’s notes.',
  'Close the day: what happened, in a few taps.',
  'Anything that might show in tomorrow’s numbers? Note it now.',
  'One minute tonight teaches Locus what moves your recovery.',
];

/// The line for [day]: the same all day, so re-arming it on every foreground
/// pass replaces it with itself; the next day's pass moves on to the next.
String journalNudgeFor(DateTime day) {
  final n = DateTime.utc(day.year, day.month, day.day)
          .difference(DateTime.utc(2026))
          .inDays %
      kJournalNudges.length;
  return kJournalNudges[n < 0 ? n + kJournalNudges.length : n];
}
