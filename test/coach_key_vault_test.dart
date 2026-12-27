// Switching AI provider keeps each provider's key: coming back fills it in.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final items = <String, String>{};

  setUp(() {
    items.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      final a = (call.arguments as Map?) ?? const {};
      switch (call.method) {
        case 'read':
          return items[a['key']];
        case 'write':
          items[a['key'] as String] = a['value'] as String;
          return null;
        case 'delete':
          items.remove(a['key']);
          return null;
        case 'containsKey':
          return items.containsKey(a['key']);
      }
      return null;
    });
    SharedPreferences.setMockInitialValues({});
  });

  const gemini = 'https://generativelanguage.googleapis.com/v1beta/openai';
  const openai = 'https://api.openai.com/v1';

  test('each provider keeps its own key across a switch', () async {
    final cfg = CoachConfig();
    await cfg.save(baseUrl: gemini, apiKey: 'g-key', model: 'm');
    // Switching to OpenAI: the setup screen drops the key ('') and types a new one.
    await cfg.save(baseUrl: openai, apiKey: '', model: 'm');
    await pumpEventQueue();
    expect(await cfg.savedKeyFor(gemini), 'g-key');
    expect(await cfg.savedKeyFor(openai), isNull);

    await cfg.save(baseUrl: openai, apiKey: 'o-key', model: 'm');
    await cfg.save(baseUrl: gemini, apiKey: 'g-key', model: 'm');
    await pumpEventQueue();
    expect(await cfg.savedKeyFor(openai), 'o-key');
    expect(await cfg.savedKeyFor(gemini), 'g-key');
  });

  test('clearing the key on the same provider forgets it', () async {
    final cfg = CoachConfig();
    await cfg.save(baseUrl: openai, apiKey: 'o-key', model: 'm');
    await cfg.save(baseUrl: openai, apiKey: '', model: 'm');
    await pumpEventQueue();
    expect(await cfg.savedKeyFor(openai), isNull);
  });

  test('a key is never offered to another provider', () async {
    final cfg = CoachConfig();
    await cfg.save(baseUrl: openai, apiKey: 'o-key', model: 'm');
    expect(await cfg.savedKeyFor('https://openrouter.ai/api/v1'), isNull);
  });

  test('savedKeyFor sees rapid provider switches in order without pumping',
      () async {
    final cfg = CoachConfig();
    await cfg.save(baseUrl: gemini, apiKey: 'g-key', model: 'm');
    await cfg.save(baseUrl: openai, apiKey: 'o-key', model: 'm');
    expect(await cfg.savedKeyFor(gemini), 'g-key');
    expect(await cfg.savedKeyFor(openai), 'o-key');
  });
}
