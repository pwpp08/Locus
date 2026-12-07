// Food photos have a model of their own, and a refused request says enough to
// act on: a bare 404 used to read "Provider error (404):" and nothing else.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';
import 'package:openstrap_edge/ui2/screens/coach.dart' show foodModelOptions;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions');

  group('a refused request', () {
    test('a bare 404 names the host, the model and the usual cause', () {
      final t = CoachEngine.providerErrorText(
          status: 404, body: '', reason: 'Not Found', uri: uri, model: 'gemini-x');
      expect(t, startsWith('Provider error (404): Not Found'));
      expect(t, contains('generativelanguage.googleapis.com'));
      expect(t, contains('model "gemini-x"'));
      expect(t, contains('model name'));
    });

    test('a message in a list, as Google sends it, is read', () {
      final t = CoachEngine.providerErrorText(
          status: 404,
          body: '[{"error":{"code":404,"message":"models/gemini-x is not found"}}]',
          uri: uri,
          model: 'gemini-x');
      expect(t, contains('models/gemini-x is not found'));
    });

    test('a message in an object, as OpenAI sends it, is read', () {
      final t = CoachEngine.providerErrorText(
          status: 401,
          body: '{"error":{"message":"Incorrect API key"}}',
          uri: uri,
          model: 'm');
      expect(t, contains('Incorrect API key'));
      expect(t, contains('API key'));
    });

    test('it stays on one line, so the translated card can still parse it', () {
      final t = CoachEngine.providerErrorText(
          status: 500, body: 'oops', uri: uri, model: 'm');
      expect(t.contains('\n'), isFalse);
    });
  });

  group('the food model', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('empty means the coach model', () async {
      final c = CoachConfig();
      await c.save(model: 'big-model');
      expect(c.foodModelOrCoach, 'big-model');
    });

    test('its own value is kept apart and survives a reload', () async {
      final c = CoachConfig();
      await c.save(model: 'big-model', foodModel: ' vision-model ');
      expect(c.model, 'big-model');
      expect(c.foodModel, 'vision-model');
      expect(c.foodModelOrCoach, 'vision-model');
      final again = CoachConfig();
      await again.load();
      expect(again.foodModelOrCoach, 'vision-model');
      expect(again.model, 'big-model');
    });

    test('a different provider falls back to the coach model', () async {
      final c = CoachConfig();
      await c.save(
          baseUrl: 'https://api.openai.com/v1',
          model: 'big-model',
          foodModel: 'gpt-vision');
      expect(c.foodModelOrCoach, 'gpt-vision');
      // Same origin, other path: still the same provider.
      await c.save(baseUrl: 'https://api.openai.com/v2');
      expect(c.foodModelOrCoach, 'gpt-vision');
      await c.save(baseUrl: 'https://openrouter.ai/api/v1', model: 'other');
      expect(c.foodModel, '');
      expect(c.foodModelOrCoach, 'other');
      final again = CoachConfig();
      await again.load();
      expect(again.foodModelOrCoach, 'other');
      // Back on the provider it was picked for, it applies again.
      await c.save(baseUrl: 'https://api.openai.com/v1');
      expect(c.foodModelOrCoach, 'gpt-vision');
    });

    test('the options keep a chosen model and drop the junk', () {
      final o = foodModelOptions(
          ['gpt-4o', 'gpt-4o-2024-08-06', 'text-embedding-3-small'],
          chosen: 'my-own');
      expect(o.first, 'my-own');
      expect(o, contains('gpt-4o'));
      expect(o, isNot(contains('gpt-4o-2024-08-06')));
      expect(foodModelOptions(['a', 'b'], chosen: 'a'), ['a', 'b']);
    });

    test('clearing it goes back to the coach model', () async {
      final c = CoachConfig();
      await c.save(model: 'big-model', foodModel: 'vision-model');
      await c.save(foodModel: '');
      expect(c.foodModelOrCoach, 'big-model');
    });
  });
}
