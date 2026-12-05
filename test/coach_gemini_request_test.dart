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
}
