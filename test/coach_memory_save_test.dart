// Saving into memory, end to end: the Write sheet's "Keep it" stores a note
// that shows as a card in the Timeline and under its own tab, and the coach's
// `remember` tool in a chat stores one that shows up the same way.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';
import 'package:openstrap_edge/coach/coach_memory.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/ui2/grammar.dart' show BigButton;
import 'package:openstrap_edge/ui2/screens/coach_memory_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRepo extends LocalRepository {}

class _RememberClient extends http.BaseClient {
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    final message = calls == 1
        ? {
            'role': 'assistant',
            'content': null,
            'tool_calls': [
              {
                'id': 'call_1',
                'function': {
                  'name': 'remember',
                  'arguments': jsonEncode({
                    'note': 'Keep answers short. I like numbers.',
                    'kind': 'preference',
                  }),
                },
              }
            ],
          }
        : {'role': 'assistant', 'content': 'done'};
    final body = utf8.encode(jsonEncode({
      'choices': [
        {'message': message}
      ]
    }));
    return http.StreamedResponse(Stream.value(body), 200,
        headers: {'content-type': 'application/json'});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Keep it stores the note; Timeline and its tab show the card',
      (t) async {
    await t.pumpWidget(const MaterialApp(home: CoachMemoryScreen()));
    await t.pump();
    expect(find.textContaining('Nothing kept yet'), findsOneWidget);

    await t.tap(find.text('WRITE'));
    await t.pumpAndSettle();
    await t.enterText(
        find.byType(TextField), 'I want to run a half marathon. In April.');
    await t.tap(find.byWidgetPredicate((w) => w is BigButton && w.label == 'Keep it'));
    await t.pumpAndSettle();

    final stored = await CoachMemory.notes();
    expect(stored.single.kind, MemoryKind.goal);

    // The Timeline card: title, description, chips, start date.
    expect(find.text('I want to run a half marathon'), findsOneWidget);
    expect(find.text('In April.'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Goals'), findsWidgets);
    expect(find.textContaining('Start date:'), findsOneWidget);

    // Under Goals it is there, under Coaching preferences it is not.
    await t.tap(find.text('Coaching preferences'));
    await t.pump();
    expect(find.text('I want to run a half marathon'), findsNothing);
    await t.tap(find.text('Goals').first);
    await t.pump();
    expect(find.text('I want to run a half marathon'), findsOneWidget);
  });

  testWidgets('the coach remember tool stores a note that the page lists',
      (t) async {
    await t.runAsync(() async {
      final config = CoachConfig();
      await config.save(model: 'm', api: CoachApi.chatCompletions);
      final engine = CoachEngine(
          config: config, api: _FakeRepo(), client: _RememberClient());
      await engine.send('keep answers short',
          onItem: (_) {}, onStatus: (_) {}, confirm: (_) async => true);
    });
    final stored = await t.runAsync(CoachMemory.notes);
    expect(stored!.single.kind, MemoryKind.preference);

    await t.pumpWidget(const MaterialApp(home: CoachMemoryScreen()));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    expect(find.text('Keep answers short'), findsOneWidget);
    expect(find.text('Coaching preferences'), findsWidgets);
  });
}
