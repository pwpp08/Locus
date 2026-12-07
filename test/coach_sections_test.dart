import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_sections.dart';

const _full = '**Recovery is middling and sleep ran short.**\n'
    'Keep today easy. Protect tonight.\n\n'
    '## Recovery | 66%, HRV 48 ms\n'
    'HRV is **48 ms** against **52 ms**.\n\n'
    '## Sleep | 6h 34m of 7h 50m\n'
    '**6h 34m** of sleep.\n\n'
    '## Tonight | 3 things to do\n'
    '- In bed by **22:45**\n- No caffeine';

void main() {
  test('headings, gists, takeaway and summary', () {
    final r = parseAiReply(_full);
    expect(r.folded, isTrue);
    expect(r.takeaway, 'Recovery is middling and sleep ran short.');
    expect(r.summary, 'Keep today easy. Protect tonight.');
    expect(r.sections.map((s) => s.title), ['Recovery', 'Sleep', 'Tonight']);
    expect(r.sections.map((s) => s.gist),
        ['66%, HRV 48 ms', '6h 34m of 7h 50m', '3 things to do']);
    expect(r.sections.last.body, '- In bed by **22:45**\n- No caffeine');
  });

  test('a missing gist comes from the first bold figure, else five words', () {
    final r = parseAiReply('Take.\n\n## Sleep\nYou got **6h 34m** last night.\n\n'
        '## Plan\nGo for a long easy walk after lunch today, then rest.');
    expect(r.sections[0].gist, '6h 34m');
    expect(r.sections[1].gist, 'Go for a long easy…');
  });

  test('no headings, or one, is not folded', () {
    expect(parseAiReply('Just a **short** answer.').folded, isFalse);
    expect(parseAiReply('Intro\n\n## Plan\nbody').folded, isFalse);
  });

  test('a stray ## in text is not a heading', () {
    expect(parseAiReply('Item ## 3 is fine\n##\n## \nmore').folded, isFalse);
    final r = parseAiReply('Take.\n```\n## code\n```\n## A | a\nx\n## B | b\ny');
    expect(r.sections.map((s) => s.title), ['A', 'B']);
  });

  test('streaming: folds from the first heading, half heading held back', () {
    var r = parseAiReply('**Take.**\nSum.\n\n## Rec', streaming: true);
    expect(r.folded, isFalse);
    r = parseAiReply('**Take.**\nSum.\n\n## Recovery | 66%\nHRV\n\n## Sl',
        streaming: true);
    expect(r.folded, isTrue);
    expect(r.sections.length, 1);
    expect(r.sections.first.gist, '66%');
    r = parseAiReply('**Take.**\n\n## Recovery | 66%\nHRV\n\n##',
        streaming: true);
    expect(r.sections.length, 1);
    r = parseAiReply('**Take.**\n\n## Recovery |\n', streaming: true);
    expect(r.sections.single.title, 'Recovery');
    expect(r.sections.single.gist, '');
  });

  test('a one-line unbolded takeaway splits at its first sentence', () {
    final r = parseAiReply('Easy day. You are tired.\n\n## A | a\nx\n## B | b\ny');
    expect(r.takeaway, 'Easy day.');
    expect(r.summary, 'You are tired.');
  });
}
