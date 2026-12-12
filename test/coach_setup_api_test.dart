import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/ui2/screens/coach.dart';
import 'package:openstrap_edge/ui2/screens/journal_compose.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<void> _mount(WidgetTester tester, CoachConfig config) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<CoachConfig>.value(
      value: config,
      child: MaterialApp(
        theme: buildTheme(),
        home: CoachSetup(key: UniqueKey()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _apiField => find.byWidgetPredicate(
    (w) => w is RangeSegments && w.labels.contains('CHAT COMPLETIONS'));

CoachApi? _selectedApi(WidgetTester tester) =>
    tester.widget<RangeSegments>(_apiField).index == 1
        ? CoachApi.chatCompletions
        : CoachApi.responses;

Finder _textField(String label) => find.descendant(
  of: find.ancestor(
    of: find.text(label.toUpperCase()),
    matching: find.byType(OsTextField),
  ),
  matching: find.byType(TextField),
);

Future<void> _chooseApi(WidgetTester tester, CoachApi api) async {
  await tester.ensureVisible(_apiField);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(
      of: _apiField,
      matching: find.text(
          api == CoachApi.responses ? 'RESPONSES' : 'CHAT COMPLETIONS')));
  await tester.pumpAndSettle();
}

Future<void> _preset(WidgetTester tester, String name) async {
  final scrollable = tester.state<ScrollableState>(
    find.byType(Scrollable).first,
  );
  scrollable.position.jumpTo(0);
  await tester.pumpAndSettle();
  // The providers are a grid of tiles: tap the one by its name.
  final tile = find.text(name).first;
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

/// The page is a long list built lazily, so a finder can find nothing simply
/// because its row is far off screen: look where it is, then the top, then the
/// bottom, and only then bring it fully into view.
Future<void> _reveal(WidgetTester tester, Finder f) async {
  final s = tester.state<ScrollableState>(find.byType(Scrollable).first);
  // Where it is, then down the page a screen at a time.
  final tries = [s.position.pixels, for (var y = 0.0; y <= s.position.maxScrollExtent + 300; y += 300) y];
  for (final to in tries) {
    s.position.jumpTo(to.clamp(0.0, s.position.maxScrollExtent));
    await tester.pumpAndSettle();
    if (f.evaluate().isNotEmpty) break;
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  await _reveal(tester, _textField(label));
  await tester.enterText(_textField(label), value);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  tester.testTextInput.hide();
  await _reveal(tester, find.text('SAVE'));
  await tester.tap(find.text('SAVE'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('a first setup starts on Gemini and saves it', (tester) async {
    final config = CoachConfig();
    addTearDown(config.dispose);
    await _mount(tester, config);
    expect(find.text('Get a free key in Google AI Studio'), findsOneWidget);
    expect(_apiField, findsNothing);

    await _enter(tester, 'API key', 'placeholder-key');
    await _save(tester);
    expect(config.apiBase, contains('generativelanguage.googleapis.com'));
    expect(config.model, 'gemini-3.8-flash');
    expect(config.api, CoachApi.chatCompletions);
    expect(tester.takeException(), isNull);
  });

  test('a saved Gemini setup on Responses reads as Chat Completions', () async {
    SharedPreferences.setMockInitialValues({
      'coach_base_url': 'https://generativelanguage.googleapis.com/v1beta/openai',
      'coach_api': 'responses',
    });
    final config = CoachConfig();
    addTearDown(config.dispose);
    await config.load();
    expect(config.api, CoachApi.chatCompletions);
  });

  testWidgets('every preset chooses its API without asking', (tester) async {
    final config = CoachConfig();
    addTearDown(config.dispose);
    await _mount(tester, config);

    for (final entry in {
      'Ollama': CoachApi.chatCompletions,
      'LM Studio': CoachApi.chatCompletions,
      'OpenAI': CoachApi.responses,
      'Anthropic': CoachApi.chatCompletions,
      'OpenRouter': CoachApi.chatCompletions,
    }.entries) {
      await _preset(tester, entry.key);
      expect(_apiField, findsNothing, reason: entry.key);
      if (entry.key.startsWith('L') || entry.key == 'Ollama') continue;
      await _preset(tester, 'Custom');
      expect(_selectedApi(tester), entry.value, reason: entry.key);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a custom endpoint Responses override survives save and reopen', (
    tester,
  ) async {
    final config = CoachConfig();
    addTearDown(config.dispose);
    await config.save(
      baseUrl: 'https://provider.example/v1',
      model: 'my-provider-model',
    );
    await _mount(tester, config);
    expect(_selectedApi(tester), CoachApi.chatCompletions);

    await _chooseApi(tester, CoachApi.responses);
    await _save(tester);
    expect(config.api, CoachApi.responses);
    expect(config.model, 'my-provider-model');
    expect(config.apiBase, 'https://provider.example/v1');

    final restored = CoachConfig();
    addTearDown(restored.dispose);
    await restored.load();
    await _mount(tester, restored);
    expect(_selectedApi(tester), CoachApi.responses);
    expect(restored.apiBase, 'https://provider.example/v1');
    expect(restored.model, 'my-provider-model');
    expect(tester.takeException(), isNull);
  });

  testWidgets('clearing the base saves the default OpenAI Responses endpoint', (
    tester,
  ) async {
    final config = CoachConfig();
    addTearDown(config.dispose);
    await config.save(
      baseUrl: 'https://provider.example/v1',
      model: 'my-model',
    );
    await _mount(tester, config);
    expect(_selectedApi(tester), CoachApi.chatCompletions);

    await _enter(tester, 'Base URL', '');
    expect(_selectedApi(tester), CoachApi.responses);
    await _save(tester);
    expect(config.apiBase, CoachConfig.defaultBaseUrl);
    expect(config.api, CoachApi.responses);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an OpenAI Chat override survives path edits but resets by origin',
    (tester) async {
      final config = CoachConfig();
      addTearDown(config.dispose);
      await config.save(model: 'legacy-model', apiKey: 'placeholder-key');
      await _mount(tester, config);

      await _preset(tester, 'Custom');
      await _chooseApi(tester, CoachApi.chatCompletions);
      await _enter(tester, 'Base URL', 'https://api.openai.com/custom/v1/');
      expect(_selectedApi(tester), CoachApi.chatCompletions);
      expect(
        tester.widget<TextField>(_textField('API key')).controller?.text,
        'placeholder-key',
      );
      await _save(tester);
      expect(config.api, CoachApi.chatCompletions);
      expect(config.apiKey, 'placeholder-key');
      await config.load();
      expect(config.apiKey, 'placeholder-key');

      await _mount(tester, config);
      expect(_selectedApi(tester), CoachApi.chatCompletions);
      await _chooseApi(tester, CoachApi.responses);
      await _enter(tester, 'Base URL', 'https://provider.example/v1');
      expect(_selectedApi(tester), CoachApi.chatCompletions);
      expect(
        tester.widget<TextField>(_textField('API key')).controller?.text,
        '',
      );
      await _save(tester);
      expect(config.apiKey, isNull);
      await config.load();
      expect(config.apiKey, isNull);

      await _mount(tester, config);
      await _enter(tester, 'Base URL', 'https://api.openai.com/v1');
      expect(_selectedApi(tester), CoachApi.responses);
      expect(tester.takeException(), isNull);
    },
  );
}
