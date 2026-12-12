/// Converts the Coach's canonical history to Chat Completions and back.
/// HTTP, tool execution, and persistence remain owned by CoachEngine.
class CoachChatCompletions {
  static Map<String, dynamic> request(Map<String, dynamic> body) {
    final messages = body['messages'];
    if (messages is! List || messages.any((message) => message is! Map)) {
      throw const FormatException('Invalid conversation messages.');
    }
    return {
      ...body,
      'messages': [
        for (final message in messages)
          Map<String, dynamic>.from(message as Map)
            ..remove('_responses_output')
            ..remove('_responses_model')
            ..remove('_responses_api_base'),
      ],
    };
  }

  /// True for Google's OpenAI-compatible endpoint.
  static bool isGemini(String apiBase) =>
      apiBase.contains('generativelanguage.googleapis.com');

  /// [body] reshaped for Gemini's OpenAI-compatible endpoint, which answers a
  /// 400 "Request contains an invalid argument" to what OpenAI accepts:
  /// - a model id with the native "models/" prefix;
  /// - a tool whose parameters are an object with no properties, an empty
  ///   `required` list, `additionalProperties`, `default`, `$schema`, a `type`
  ///   written as a list, or an `enum` on something that is not a string;
  /// - fields on a message it does not know: a thought signature belongs in
  ///   each tool call's `extra_content.google`, not on the message, and an
  ///   assistant turn that only calls tools has no empty text part.
  /// Thinking models default to their deepest level, which made a plain
  /// "hi" take ~20 s; a chat reply asks for the low level unless the caller
  /// chose one.
  static Map<String, dynamic> forGemini(Map<String, dynamic> body) {
    final out = {...body};
    final model = body['model'];
    if (model is String && model.startsWith('models/')) {
      out['model'] = model.substring('models/'.length);
    }
    final id = out['model'];
    if (id is String &&
        geminiThinks(id) &&
        !out.containsKey('reasoning_effort') &&
        !out.containsKey('extra_body')) {
      out['reasoning_effort'] = 'low';
    }
    final messages = body['messages'];
    if (messages is List) {
      out['messages'] = [
        for (final m in messages)
          if (m is Map) _geminiMessage(m.cast<String, dynamic>()) else m,
      ];
    }
    final tools = body['tools'];
    if (tools is List) {
      out['tools'] = [
        for (final t in tools)
          if (t is Map) _geminiTool(t.cast<String, dynamic>()) else t,
      ];
    }
    return out;
  }

  /// Gemini 2.5 and later think, and take `reasoning_effort`; older ids would
  /// refuse it.
  static bool geminiThinks(String model) =>
      RegExp(r'gemini-(2\.5|[3-9])').hasMatch(model.toLowerCase());

  static Map<String, dynamic> _geminiMessage(Map<String, dynamic> m) {
    final out = {...m};
    final sig =
        out.remove('thought_signature') ?? out.remove('thoughtSignature');
    out.remove('thoughtSignature');
    out.remove('extra_content');
    final calls = out['tool_calls'];
    if (calls is List && calls.isNotEmpty) {
      out['tool_calls'] = [
        for (var i = 0; i < calls.length; i++)
          if (calls[i] is Map)
            {
              ...(calls[i] as Map).cast<String, dynamic>(),
              // The signature the reply carried belongs to its first call.
              if (i == 0 &&
                  sig != null &&
                  (calls[i] as Map)['extra_content'] == null)
                'extra_content': {
                  'google': {'thought_signature': sig},
                },
            }
          else
            calls[i],
      ];
      final c = out['content'];
      if (c is String && c.trim().isEmpty) out['content'] = null;
    }
    return out;
  }

  static Map<String, dynamic> _geminiTool(Map<String, dynamic> tool) {
    final fn = tool['function'];
    if (fn is! Map) return tool;
    final f = Map<String, dynamic>.from(fn);
    final params = f['parameters'];
    if (params is Map) {
      final clean = _schema(params.cast<String, dynamic>());
      final props = clean['properties'];
      if (props is Map && props.isEmpty) {
        f.remove('parameters');
      } else {
        f['parameters'] = clean;
      }
    }
    return {...tool, 'function': f};
  }

  static Map<String, dynamic> _schema(Map<String, dynamic> s) {
    final out = <String, dynamic>{};
    for (final e in s.entries) {
      switch (e.key) {
        case 'additionalProperties' || 'default' || r'$schema':
          continue;
        case 'type' when e.value is List:
          final t = [
            for (final x in e.value as List)
              if (x != 'null') x,
          ];
          out['type'] = t.isEmpty ? 'string' : t.first;
        case 'required' when e.value is List && (e.value as List).isEmpty:
          continue;
        case 'properties' when e.value is Map:
          out['properties'] = {
            for (final p in (e.value as Map).entries)
              p.key: p.value is Map
                  ? _schema((p.value as Map).cast<String, dynamic>())
                  : p.value,
          };
        case 'items' when e.value is Map:
          out['items'] = _schema((e.value as Map).cast<String, dynamic>());
        default:
          out[e.key] = e.value;
      }
    }
    if (out['enum'] is List && out['type'] != 'string') out.remove('enum');
    return out;
  }

  static Map<String, dynamic> reply(Map<String, dynamic> response) {
    final choices = response['choices'];
    if (choices == null || (choices is List && choices.isEmpty)) {
      throw const FormatException('Empty response from provider.');
    }
    if (choices is! List || choices.first is! Map) {
      throw const FormatException('Unexpected response from provider.');
    }
    // Compatible proxies also return delta chunks and legacy text choices.
    final first = choices.first as Map;
    final message = first['message'] ?? first['delta'];
    if (message is Map) return message.cast<String, dynamic>();
    final text = first['text'];
    if (text is String) return {'content': text};
    throw const FormatException(
      'The provider sent a reply this app can’t read. Use a standard '
      'OpenAI-compatible /chat/completions endpoint; streaming-only ones '
      'don’t work.',
    );
  }
}
