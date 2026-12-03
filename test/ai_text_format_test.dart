// The model's markdown, made to read right: the briefing's title is plain text
// (a literal `**84**` showed), and two bold phrases side by side are one pill
// ("54" "bpm" were split).

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ai/briefing_engine.dart';
import 'package:openstrap_edge/ui2/screens/coach_parts.dart';

void main() {
  test('the briefing title loses its markdown', () {
    expect(plainOneLiner('Recovery is **84** — a *strong* day'),
        'Recovery is 84 — a strong day');
    expect(plainOneLiner('__Easy__ day, `zone 2`'), 'Easy day, zone 2');
    // A lone star is a character, not emphasis.
    expect(plainOneLiner('5 * 3 sets'), '5 * 3 sets');
  });

  test('parsing a briefing gives a plain title', () {
    final r = parseBriefingResponse('**84** recovery, go for it\n---\n- one');
    expect(r.oneLiner, '84 recovery, go for it');
    expect(parseBriefingResponse('- **Strong** day\n---\n- one').oneLiner,
        'Strong day');
  });

  test('bold phrases side by side become one', () {
    expect(joinBoldRuns('HR **54** **bpm** today'), 'HR **54 bpm** today');
    expect(joinBoldRuns('**a** **b** **c**'), '**a b c**');
    // Apart, they stay apart.
    expect(joinBoldRuns('**54** at rest, **62** awake'),
        '**54** at rest, **62** awake');
  });
}
