// Auto model choice: the everyday model for daily questions, the stronger one
// of the same provider for harder turns. A pure function of the message, with
// no extra AI call and no state, so it is predictable and unit-tested.
//
// The pair comes from the provider's own model list: for Gemini the newest
// `flash-lite` and the full `flash` of its generation (else the newest
// `flash`); for others a `-mini` or `-lite` model and the sibling with the
// suffix taken off, only when both are listed. No obvious pair means no Auto.

/// The two models Auto chooses between.
class ModelPair {
  final String lite, strong;
  const ModelPair(this.lite, this.strong);

  @override
  bool operator ==(Object other) =>
      other is ModelPair && other.lite == lite && other.strong == strong;

  @override
  int get hashCode => Object.hash(lite, strong);

  @override
  String toString() => 'ModelPair($lite, $strong)';
}

String _bare(String id) => id.replaceFirst('models/', '');

double _version(String id) {
  final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(_bare(id));
  return m == null ? 0 : double.parse(m[1]!);
}

final _liteSuffix = RegExp(r'-(lite|mini)$');

/// The Auto pair among [ids] (a provider's model list), or null when there is
/// no obvious one. Previews and experiments are never picked.
ModelPair? autoPairFor(List<String> ids) {
  final list = [
    for (final id in ids.map(_bare))
      if (!RegExp(r'preview|exp|embed|tts|image|audio|live|thinking|-\d{3,}$')
          .hasMatch(id))
        id,
  ];
  final have = list.toSet();
  // Newest lite first.
  final lites = [for (final id in list) if (_liteSuffix.hasMatch(id)) id]
    ..sort((a, b) => _version(b).compareTo(_version(a)));
  for (final lite in lites) {
    final sibling = lite.replaceFirst(_liteSuffix, '');
    if (have.contains(sibling)) return ModelPair(lite, sibling);
  }
  // Gemini: no same-generation sibling listed: the newest full flash.
  for (final lite in lites) {
    if (!lite.contains('flash-lite')) continue;
    final flash = [
      for (final id in list)
        if (id.contains('flash') && !id.contains('lite')) id,
    ]..sort((a, b) => _version(b).compareTo(_version(a)));
    if (flash.isNotEmpty) return ModelPair(lite, flash.first);
  }
  return null;
}

/// What the router decided, and why (for tests and the sent-data log).
class ModelChoice {
  final String model;
  final bool strong;
  final String why;
  const ModelChoice(this.model, this.strong, this.why);
}

final _compare = RegExp(
    r'\b(compare|comparison|versus|vs\.?|difference between|differences|'
    r'against|than)\b|hasonlít',
    caseSensitive: false);
final _chart = RegExp(
    r'\b(chart|charts|graph|graphs|plot|diagram|visuali[sz]e|trend)\b|'
    r'grafikon|ábra',
    caseSensitive: false);
final _why = RegExp(
    r'(^|\b)(why|how come|what caused|what explains|explain|miért|mitől)\b',
    caseSensitive: false);
final _span = RegExp(
    r'\b(last|past|this)\s+(week|month|year|\d+\s+days)\b|\bover (the )?'
    r'(week|month|weeks|months)\b|\bacross\b',
    caseSensitive: false);

/// Messages longer than this are a harder ask.
const int kAutoLongMessage = 200;

/// The model for one turn.
///
/// Strong when the message has an attachment (a photo, PDF, Word, Excel,
/// anything), compares things or periods, asks for a chart, asks why or to
/// explain, is long, or follows an answered `ask_user`. Otherwise the lite
/// one.
ModelChoice routeModel(
  ModelPair pair, {
  required String text,
  bool hasAttachment = false,
  bool afterAsk = false,
}) {
  ModelChoice strong(String why) => ModelChoice(pair.strong, true, why);
  final t = text.trim();
  if (hasAttachment) return strong('attachment');
  if (afterAsk) return strong('after a question');
  if (t.length > kAutoLongMessage) return strong('long message');
  if (_chart.hasMatch(t)) return strong('chart');
  if (_compare.hasMatch(t) ||
      (_span.hasMatch(t) && RegExp(r'\b(and|vs)\b').hasMatch(t))) {
    return strong('comparison');
  }
  if (_why.hasMatch(t)) return strong('why');
  return ModelChoice(pair.lite, false, 'daily');
}

/// A short name for a model id, for the label under an answer: "Flash",
/// "Flash-Lite", "Pro", "Mini"; the id itself when it is none of those.
String modelLabel(String id) {
  final m = _bare(id).toLowerCase();
  if (m.contains('flash-lite')) return 'Flash-Lite';
  if (m.contains('flash')) return 'Flash';
  if (m.contains('pro')) return 'Pro';
  if (m.endsWith('-mini')) return 'Mini';
  if (m.contains('haiku')) return 'Haiku';
  if (m.contains('sonnet')) return 'Sonnet';
  if (m.contains('opus')) return 'Opus';
  return _bare(id);
}
