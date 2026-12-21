// A chart link that only repeats what its sentence already said: the word
// written twice ("efficiency [efficiency](chart:efficiency)") and the figure
// told twice in two forms ("8 hours and 34 minutes of sleep [514 min](…)").

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_prompt.dart';
import 'package:openstrap_edge/ui2/screens/coach_parts.dart'
    show spacedParagraphs;

void main() {
  test('a word echoed beside its link goes', () {
    expect(
        dropEchoedLinks(
            'a strong 93.3% efficiency [efficiency](chart:efficiency).'),
        'a strong 93.3% [efficiency](chart:efficiency).');
    expect(dropEchoedLinks('**Efficiency** [efficiency](chart:efficiency) held'),
        '[efficiency](chart:efficiency) held');
    expect(dropEchoedLinks('[HRV](chart:hrv) HRV was up'), '[HRV](chart:hrv) was up');
  });

  test('a figure linked a second time moves its link onto the first', () {
    expect(
        dropEchoedLinks('You got a solid **8 hours and 34 minutes** of sleep '
            '[514 min](chart:hvn_hours) last night'),
        'You got a solid **[8 hours and 34 minutes](chart:hvn_hours)** of '
        'sleep last night');
    expect(dropEchoedLinks('HRV of 62 ms [62 ms](chart:hrv) is fine'),
        'HRV of [62 ms](chart:hrv) is fine');
    expect(dropEchoedLinks('Slept 7h 5m [425 min](chart:hvn_hours).'),
        'Slept [7h 5m](chart:hvn_hours).');
  });

  test('links that add something are left alone', () {
    for (final s in [
      'HRV was [62 ms](chart:hrv) against 71 ms.',
      'You slept 6h. Your usual is [7h 10m](chart:hvn_hours).',
      'Recovery [recovered](chart:recovery) well.',
      'Slept 8h. Then [8h](chart:hvn_hours) again.',
      'HRV was 62 ms, so [62 ms](chart:hrv) is fine.',
    ]) {
      expect(dropEchoedLinks(s), s);
    }
  });

  test('the screen sees the fix', () {
    expect(
        spacedParagraphs('a strong **93.3%** efficiency '
            '[efficiency](chart:efficiency).'),
        'a strong **93.3%** [efficiency](chart:efficiency).');
  });
}
