// Auto model choice: the pair from a model list, the per-turn rules, the
// retry on the everyday model, and the picker row.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';
import 'package:openstrap_edge/coach/coach_files.dart';
import 'package:openstrap_edge/coach/coach_model_router.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/ui2/screens/coach_parts.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fonts.dart';

const pair = ModelPair('gemini-3.5-flash-lite', 'gemini-3.5-flash');

class _Repo extends LocalRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the pair', () {
    test('Gemini: the same generation when listed, else the newest flash', () {
      expect(
          autoPairFor(
              ['models/gemini-3.5-flash-lite', 'models/gemini-3.5-flash', 'gemini-3.8-flash']),
          pair);
      expect(
          autoPairFor(
              ['gemini-3.8-flash', 'gemini-3.6-flash', 'gemini-3.5-flash-lite']),
          const ModelPair('gemini-3.5-flash-lite', 'gemini-3.8-flash'));
    });
    test('others: a -mini and its sibling, else none', () {
      expect(autoPairFor(['gpt-5', 'gpt-5-mini', 'gpt-4o']),
          const ModelPair('gpt-5-mini', 'gpt-5'));
      expect(autoPairFor(['llama3.1:8b', 'qwen2.5:7b']), isNull);
      expect(autoPairFor(['gpt-5-mini']), isNull);
      expect(autoPairFor(const []), isNull);
    });
    test('previews are never picked', () {
      expect(autoPairFor(['gemini-3.5-flash-lite', 'gemini-4-flash-preview']),
          isNull);
    });
  });

  group('routing', () {
    ModelChoice go(String t, {bool a = false, bool after = false}) =>
        routeModel(pair, text: t, hasAttachment: a, afterAsk: after);

    test('daily questions stay on the everyday model', () {
      for (final t in [
        'How did I sleep?',
        'What is my recovery today?',
        'Plan tomorrow\'s workout',
      ]) {
        expect(go(t).model, pair.lite, reason: t);
        expect(go(t).strong, isFalse);
      }
    });
    test('attachments, long messages and answered questions go up', () {
      expect(go('Look', a: true).why, 'attachment');
      expect(go('x' * 201).why, 'long message');
      expect(go('x' * 200).strong, isFalse);
      expect(go('and then', after: true).why, 'after a question');
    });
    test('comparisons, charts and why-questions go up', () {
      expect(go('Compare my sleep this week to last week').why, 'comparison');
      expect(go('Give a chart of yesterday and today').why, 'chart');
      expect(go('Why was my stress unusually high?').why, 'why');
      expect(go('Explain my HRV drop').why, 'why');
      expect(go('Miért alacsony a pihenésem?').why, 'why');
      expect(go('Show my heart rate over the last 7 days and the day before').strong,
          isTrue);
      expect(go('Compare it').model, pair.strong);
    });
    test('labels', () {
      expect(modelLabel('gemini-3.5-flash-lite'), 'Flash-Lite');
      expect(modelLabel('models/gemini-3.5-flash'), 'Flash');
      expect(modelLabel('gpt-5-mini'), 'Mini');
      expect(modelLabel('llama3'), 'llama3');
    });
  });

  group('the engine under Auto', () {
    const gemini = 'https://generativelanguage.googleapis.com/v1beta/openai';
    Map<String, dynamic> ok(String t) => {
          'choices': [
            {
              'message': {'role': 'assistant', 'content': t},
            },
          ],
        };

    Future<(CoachEngine, List<String>)> engine(
        List<http.Response Function(String model)> replies) async {
      final cfg = CoachConfig();
      await cfg.save(
          baseUrl: gemini,
          model: 'gemini-3.5-flash-lite',
          autoStrong: 'gemini-3.5-flash');
      expect(cfg.autoModel, isTrue);
      final used = <String>[];
      final client = MockClient((req) async {
        final m = (jsonDecode(req.body) as Map)['model'] as String;
        used.add(m);
        return replies.removeAt(0)(m);
      });
      addTearDown(client.close);
      return (CoachEngine(config: cfg, api: _Repo(), client: client), used);
    }

    Future<void> send(CoachEngine e, String t,
            {List<CoachFile> files = const []}) =>
        e.send(t,
            onItem: (_) {},
            onStatus: (_) {},
            confirm: (_) async => false,
            files: files);

    http.Response good(String m) => http.Response(jsonEncode(ok('hi')), 200);

    test('a daily question runs on the everyday model and is labelled',
        () async {
      final (e, used) = await engine([good]);
      await send(e, 'How am I today?');
      expect(used, ['gemini-3.5-flash-lite']);
      expect(e.transcript.last.model, 'Flash-Lite');
    });

    test('a file goes to the stronger model', () async {
      final (e, used) = await engine([good]);
      await send(e, 'Summarise', files: [
        readCoachFile('n.txt', Uint8List.fromList(utf8.encode('some notes'))),
      ]);
      expect(used, ['gemini-3.5-flash']);
      expect(e.transcript.last.model, 'Flash');
    });

    test('the stronger model failing is retried once on the everyday one',
        () async {
      final (e, used) = await engine([
        (_) => http.Response('{"error":{"message":"quota"}}', 429),
        good,
      ]);
      await send(e, 'Why was my sleep short?');
      expect(used, ['gemini-3.5-flash', 'gemini-3.5-flash-lite']);
      expect(e.transcript.last.model, 'Flash-Lite');
    });

    test('the everyday model failing is not retried', () async {
      final (e, used) = await engine([
        (_) => http.Response('{"error":{"message":"quota"}}', 429),
      ]);
      await expectLater(send(e, 'hello'), throwsA(isA<CoachException>()));
      expect(used, ['gemini-3.5-flash-lite']);
    });

    test('Auto is off by default and after any other model is saved', () async {
      final cfg = CoachConfig();
      await cfg.save(baseUrl: gemini, model: 'gemini-3.5-flash-lite');
      expect(cfg.autoModel, isFalse);
      await cfg.save(autoStrong: 'gemini-3.5-flash');
      expect(cfg.autoModel, isTrue);
      expect(cfg.foodModelOrCoach, 'gemini-3.5-flash');
      await cfg.save(foodModel: 'gemini-3.8-flash');
      expect(cfg.foodModelOrCoach, 'gemini-3.8-flash');
      await cfg.save(model: 'gemini-3.6-flash');
      expect(cfg.autoModel, isFalse);
      expect(cfg.foodModelOrCoach, 'gemini-3.8-flash');
    });
  });

  group('the picker row', () {
    setUpAll(loadAppFonts);
    testWidgets('names the pair and selects', (t) async {
      var taps = 0;
      Widget host(bool selected) => MaterialApp(
            theme: buildTheme(),
            home: Scaffold(
              body: AutoModelRow(
                  pair: pair, selected: selected, onTap: () => taps++),
            ),
          );
      await t.pumpWidget(host(false));
      expect(find.text('Auto'), findsOneWidget);
      expect(find.textContaining('Flash for files and harder questions, '
          'Flash-Lite for the rest'), findsOneWidget);
      await t.tap(find.text('Auto'));
      expect(taps, 1);
    });
  });
}
