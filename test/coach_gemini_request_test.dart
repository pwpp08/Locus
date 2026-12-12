// Gemini's OpenAI-compatible endpoint 400s ("Request contains an invalid
// argument") on a "models/" model id and on schemas OpenAI accepts.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_chat_completions.dart';

void main() {
  test('Gemini request: no models/ prefix, schemas sanitised', () {
    final body = CoachChatCompletions.forGemini({
      'model': 'models/gemini-3.5-flash-lite',
      'messages': [
        {'role': 'user', 'content': 'hi'},
      ],
      'tools': [
        {
          'type': 'function',
          'function': {
            'name': 'none',
            'description': 'd',
            'parameters': {'type': 'object', 'properties': {}, 'required': []},
          },
        },
        {
          'type': 'function',
          'function': {
            'name': 'some',
            'description': 'd',
            'parameters': {
              'type': 'object',
              'additionalProperties': false,
              'required': [],
              'properties': {
                'n': {'type': 'integer', 'enum': [1, 2], 'default': 1},
                'k': {
                  'type': ['string', 'null'],
                  'enum': ['a'],
                },
                'l': {
                  'type': 'array',
                  'items': {'type': 'object', 'additionalProperties': true},
                },
              },
            },
          },
        },
      ],
    });
    expect(body['model'], 'gemini-3.5-flash-lite');
    final tools = (body['tools'] as List).cast<Map>();
    expect((tools[0]['function'] as Map).containsKey('parameters'), isFalse);
    final p = (tools[1]['function'] as Map)['parameters'] as Map;
    expect(p.containsKey('additionalProperties'), isFalse);
    expect(p.containsKey('required'), isFalse);
    final props = p['properties'] as Map;
    expect(props['n'], {'type': 'integer'});
    expect(props['k'], {'type': 'string', 'enum': ['a']});
    expect((props['l'] as Map)['items'], {'type': 'object'});
    expect(CoachChatCompletions.isGemini(
        'https://generativelanguage.googleapis.com/v1beta/openai'), isTrue);
    expect(CoachChatCompletions.isGemini('https://api.openai.com/v1'), isFalse);
  });
  test('second turn: signatures on the tool call, no stray message fields', () {
    final body = CoachChatCompletions.forGemini({
      'model': 'gemini-4-hydrogen',
      'messages': [
        {'role': 'user', 'content': 'hi'},
        {
          'role': 'assistant',
          'content': '',
          'thought_signature': 'SIG',
          'extra_content': {'x': 1},
          'tool_calls': [
            {
              'id': 'c1',
              'type': 'function',
              'function': {'name': 'today', 'arguments': '{}'},
            },
          ],
        },
        {'role': 'tool', 'tool_call_id': 'c1', 'name': 'today', 'content': 'ok'},
        {'role': 'assistant', 'content': 'Hello!', 'thoughtSignature': 'S2'},
        {'role': 'user', 'content': 'how did I sleep?'},
      ],
    });
    final m = (body['messages'] as List).cast<Map>();
    expect(m[1].containsKey('thought_signature'), isFalse);
    expect(m[1].containsKey('extra_content'), isFalse);
    expect(m[1]['content'], isNull);
    expect((m[1]['tool_calls'] as List).first['extra_content'], {
      'google': {'thought_signature': 'SIG'},
    });
    expect(m[3].keys.toSet(), {'role', 'content'});
    expect(body['reasoning_effort'], 'low');
  });

  test('older Gemini models get no reasoning_effort', () {
    final body = CoachChatCompletions.forGemini({
      'model': 'gemini-2.0-flash',
      'messages': [
        {'role': 'user', 'content': 'hi'},
      ],
    });
    expect(body.containsKey('reasoning_effort'), isFalse);
  });
}
