import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/components/update_dialog.dart';

void main() {
  const notes = 'Faster Gemini, new labs card\n'
      '\n'
      '1. ⚡ Gemini answers faster: the coach thinks less.\n'
      '2. 🛠️ Fixed the "invalid argument" error.\n'
      '   It came on the second message.\n'
      '3. 🧪 **Labs** card on the Health tab → status counts.';

  test('headline, items, no emoji, wrapped lines joined', () {
    final n = parseReleaseNotes(notes);
    expect(n.title, 'Faster Gemini, new labs card');
    expect(n.items, [
      'Gemini answers faster: the coach thinks less.',
      'Fixed the "invalid argument" error. It came on the second message.',
      '**Labs** card on the Health tab → status counts.',
    ]);
  });

  test('keyword before a colon is bold, ** marks win', () {
    const b = TextStyle(fontWeight: FontWeight.w700);
    final a = releaseItemSpans('Gemini answers faster: the coach.', b);
    expect(a.first.text, 'Gemini answers faster:');
    expect(a.first.style, b);
    final m = releaseItemSpans('**Labs** card: new', b);
    expect(m.first.text, 'Labs');
    expect(m.first.style, b);
    expect(m[1].style, isNull);
    final long = releaseItemSpans(
        'This is a long sentence that has a colon late: here', b);
    expect(long.single.style, isNull);
  });
}
