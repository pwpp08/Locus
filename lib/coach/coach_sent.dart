// What the last request to the AI provider contained, kept so the person can
// see it (AI settings → Memory → What leaves the phone). It is a summary and
// a short preview, held in memory only: nothing here is stored or sent.

class CoachSent {
  final DateTime at;

  /// The provider's host, and the model the request named.
  final String host, model;

  /// Size of the JSON body, in bytes, and how many messages and tools it held.
  final int bytes, messages, tools;

  /// The start of the instructions and of the last thing the person said.
  final String systemPreview, userPreview;

  const CoachSent({
    required this.at,
    required this.host,
    required this.model,
    required this.bytes,
    required this.messages,
    required this.tools,
    required this.systemPreview,
    required this.userPreview,
  });

  static CoachSent? last;

  static const _previewChars = 360;

  static String _text(Object? content) {
    if (content is String) return content;
    if (content is List) {
      return [
        for (final p in content)
          if (p is Map && p['type'] == 'text') '${p['text']}'
          else if (p is Map) '[${p['type']}]',
      ].join(' ');
    }
    return '';
  }

  static String _cut(String s) {
    final t = s.trim().replaceAll(RegExp(r'\s+'), ' ');
    return t.length <= _previewChars ? t : '${t.substring(0, _previewChars)}…';
  }

  /// Notes the request [body] sent to [apiBase], [bytes] long.
  static void record(Map<String, dynamic> body, String apiBase, int bytes) {
    final msgs = body['messages'];
    var system = '', user = '';
    var count = 0;
    if (msgs is List) {
      count = msgs.length;
      for (final m in msgs) {
        if (m is! Map) continue;
        if (m['role'] == 'system' && system.isEmpty) system = _text(m['content']);
        if (m['role'] == 'user') user = _text(m['content']);
      }
    }
    final tools = body['tools'];
    last = CoachSent(
      at: DateTime.now(),
      host: Uri.tryParse(apiBase)?.host ?? apiBase,
      model: '${body['model'] ?? ''}',
      bytes: bytes,
      messages: count,
      tools: tools is List ? tools.length : 0,
      systemPreview: _cut(system),
      userPreview: _cut(user),
    );
  }
}
