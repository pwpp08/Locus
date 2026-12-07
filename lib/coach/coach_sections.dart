// A long coach reply, split the way the chat lays it out: a bold takeaway, a
// short summary, then folded sections. Pure: no widgets, so it is unit-tested
// on sample text.
//
// The shape the model is asked for (see coach_prompt.dart):
//
//   **The takeaway, one sentence.**
//   One or two plain sentences of summary.
//
//   ## Recovery | 66%, HRV 48 ms
//   Section body: short sentences or bullets, **bold** key numbers.

/// One `## Title | gist` section.
class AiSection {
  final String title;

  /// The one-line gist shown on the closed row; empty while a section's first
  /// words are still arriving.
  final String gist;

  /// The markdown under the heading.
  final String body;
  const AiSection(this.title, this.gist, this.body);

  @override
  bool operator ==(Object other) =>
      other is AiSection &&
      other.title == title &&
      other.gist == gist &&
      other.body == body;

  @override
  int get hashCode => Object.hash(title, gist, body);

  @override
  String toString() => 'AiSection($title | $gist)';
}

/// A reply read for its sections.
class AiReply {
  /// The first sentence before the first heading, without bold markers.
  final String takeaway;

  /// The rest of the text before the first heading.
  final String summary;
  final List<AiSection> sections;

  /// True when the reply is to be drawn as folds.
  final bool folded;
  const AiReply(this.takeaway, this.summary, this.sections, this.folded);
}

// `## Title` but not `###`, and not a `#` hash inside a word.
final _heading = RegExp(r'^\s{0,3}##(?!#)\s*(.*?)\s*#*\s*$');
final _firstBold = RegExp(r'\*\*([^*\n]{1,24}?)\*\*');
final _sentence = RegExp(r'^(.+?[.!?])(?:\s+|$)(.*)$', dotAll: true);
final _wholeBold = RegExp(r'^\*\*(.+?)\*\*(.*)$', dotAll: true);

/// [text] split into takeaway, summary and sections. A reply is [folded] when
/// it has two `## ` headings, or one while it is still [streaming] (the
/// layout appears with the first heading rather than jumping later). A
/// half-received heading on the last line is left out while streaming.
AiReply parseAiReply(String text, {bool streaming = false}) {
  var lines = text.replaceAll('\r\n', '\n').split('\n');
  if (streaming && lines.isNotEmpty) {
    // `##` or `## Slee` with no newline after it yet: wait for the line.
    final last = lines.last.trimLeft();
    if (last.startsWith('#')) lines = lines.sublist(0, lines.length - 1);
  }
  final pre = <String>[];
  final heads = <String>[];
  final bodies = <List<String>>[];
  var fenced = false;
  for (final line in lines) {
    if (line.trimLeft().startsWith('```')) fenced = !fenced;
    final m = fenced ? null : _heading.firstMatch(line);
    if (m != null && m[1]!.isNotEmpty) {
      heads.add(m[1]!);
      bodies.add([]);
    } else if (heads.isEmpty) {
      pre.add(line);
    } else {
      bodies.last.add(line);
    }
  }
  final folded = heads.length >= 2 || (streaming && heads.isNotEmpty);
  if (!folded) return AiReply('', text, const [], false);

  final sections = <AiSection>[
    for (var i = 0; i < heads.length; i++) _section(heads[i], bodies[i]),
  ];
  final (takeaway, summary) = _lead(pre.join('\n').trim());
  return AiReply(takeaway, summary, sections, true);
}

AiSection _section(String head, List<String> body) {
  final bar = head.indexOf('|');
  final title = (bar < 0 ? head : head.substring(0, bar)).trim();
  final given = bar < 0 ? '' : head.substring(bar + 1).trim();
  final b = body.join('\n').trim();
  return AiSection(title, given.isNotEmpty ? given : gistOf(b), b);
}

/// A short gist for a section that came without one: its first bold figure,
/// else its first five words.
String gistOf(String body) {
  final bold = _firstBold.firstMatch(body);
  if (bold != null) return bold[1]!.trim();
  final plain = body
      .replaceAll(RegExp(r'[*_`>#]|^\s*[-•]\s+', multiLine: true), '')
      .trim();
  if (plain.isEmpty) return '';
  final words = plain.split(RegExp(r'\s+'));
  final cut = words.take(5).join(' ').replaceFirst(RegExp(r'[,;:.!?]+$'), '');
  return words.length > 5 ? '$cut…' : cut;
}

/// The takeaway and the summary of the text before the first heading.
(String, String) _lead(String pre) {
  if (pre.isEmpty) return ('', '');
  final nl = pre.indexOf('\n');
  final first = (nl < 0 ? pre : pre.substring(0, nl)).trim();
  final rest = nl < 0 ? '' : pre.substring(nl + 1).trim();
  String take = first;
  var tail = '';
  final bold = _wholeBold.firstMatch(first);
  if (bold != null && bold[1]!.length > 12) {
    take = bold[1]!;
    tail = bold[2]!.trim();
  } else {
    final s = _sentence.firstMatch(first);
    if (s != null) {
      take = s[1]!;
      tail = s[2]!.trim();
    }
  }
  take = take.replaceAll('**', '').trim();
  return (take, [tail, rest].where((s) => s.isNotEmpty).join('\n\n'));
}
