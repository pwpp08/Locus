// What leaves the phone with a picture or a document (Gemini and OpenAI),
// the stress rules in the prompt, and the ask_user round trip.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';
import 'package:openstrap_edge/coach/coach_files.dart';
import 'package:openstrap_edge/coach/coach_prompt.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends LocalRepository {}

Map<String, dynamic> _chat(String text) => {
      'choices': [
        {
          'message': {'role': 'assistant', 'content': text},
        },
      ],
    };

Map<String, dynamic> _responses(String text) => {
      'id': 'r1',
      'object': 'response',
      'status': 'completed',
      'output': [
        {
          'id': 'm1',
          'type': 'message',
          'status': 'completed',
          'role': 'assistant',
          'content': [
            {'type': 'output_text', 'text': text, 'annotations': []},
          ],
        },
      ],
    };

Uint8List _docx() {
  final a = Archive()
    ..addFile(ArchiveFile.bytes(
        'word/document.xml',
        utf8.encode('<w:document><w:p><w:r><w:t>Marathon block, week 3'
            '</w:t></w:r></w:p></w:document>')));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

Future<CoachEngine> _engine(
  String baseUrl,
  String model,
  List<Map<String, dynamic>> sent,
  List<Map<String, dynamic>> replies,
) async {
  final cfg = CoachConfig();
  await cfg.save(baseUrl: baseUrl, model: model);
  final client = MockClient((req) async {
    sent.add(jsonDecode(req.body) as Map<String, dynamic>);
    return http.Response(jsonEncode(replies.removeAt(0)), 200,
        headers: {'content-type': 'application/json'});
  });
  addTearDown(client.close);
  return CoachEngine(config: cfg, api: _Repo(), client: client);
}

Future<void> _ask(CoachEngine e, String text,
        {List<CoachImage> images = const [],
        List<CoachFile> files = const [],
        Future<AskAnswer?> Function(AskRequest)? ask}) =>
    e.send(text,
        onItem: (_) {},
        onStatus: (_) {},
        confirm: (_) async => false,
        images: images,
        files: files,
        ask: ask);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Gemini: a picture goes as an image_url data URL, a document as text',
      () async {
    final sent = <Map<String, dynamic>>[];
    final e = await _engine(
        'https://generativelanguage.googleapis.com/v1beta/openai',
        'models/gemini-3.5-flash-lite',
        sent,
        [_chat('ok')]);
    final png = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]);
    await _ask(e, 'What is on this plate?',
        images: [CoachImage('image/png', png)],
        files: [readCoachFile('block.docx', _docx())]);
    final body = sent.single;
    expect(body['model'], 'gemini-3.5-flash-lite');
    final user = (body['messages'] as List).cast<Map>().last;
    final parts = (user['content'] as List).cast<Map>();
    final text = parts.firstWhere((p) => p['type'] == 'text')['text'] as String;
    expect(text, startsWith('What is on this plate?'));
    expect(text, contains('--- block.docx ---'));
    expect(text, contains('Marathon block, week 3'));
    final img = parts.firstWhere((p) => p['type'] == 'image_url');
    expect((img['image_url'] as Map)['url'],
        'data:image/png;base64,${base64Encode(png)}');
    expect(parts.any((p) => p['type'] == 'file'), isFalse);
    // the bubble shows the question and a chip, not the file's text
    final first = e.transcript.first;
    expect(first.text, 'What is on this plate?');
    expect(first.files.single['name'], 'block.docx');
    expect(first.files.single['kind'], 'word');
    // the tools the coach is given include the new ones
    final names = [
      for (final t in (body['tools'] as List)) (t as Map)['function']['name'],
    ];
    expect(names, containsAll(['get_intraday', 'ask_user']));
  });

  test('OpenAI: a PDF goes as the file itself', () async {
    final sent = <Map<String, dynamic>>[];
    final e = await _engine('https://api.openai.com/v1', 'gpt-6.1-sol', sent,
        [_responses('ok')]);
    final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4 fake'));
    await _ask(e, 'Summarise this', files: [
      CoachFile(
          name: 'labs.pdf',
          size: pdf.length,
          kind: CoachFileKind.pdf,
          pdfBytes: pdf),
    ]);
    final user = (sent.single['input'] as List).cast<Map>().last;
    final parts = (user['content'] as List).cast<Map>();
    final file = parts.firstWhere((p) => p['type'] == 'input_file');
    expect(file['filename'], 'labs.pdf');
    expect(file['file_data'], startsWith('data:application/pdf;base64,'));
    expect(
        parts.firstWhere((p) => p['type'] == 'input_text')['text'],
        contains('attached as a PDF'));
  });

  test('a file that could not be read tells the model so', () async {
    final sent = <Map<String, dynamic>>[];
    final e = await _engine(
        'https://generativelanguage.googleapis.com/v1beta/openai',
        'gemini-3.5-flash-lite',
        sent,
        [_chat('ok')]);
    await _ask(e, 'Look', files: [
      readCoachFile('scan.pdf', Uint8List.fromList(utf8.encode('junk'))),
    ]);
    final user = (sent.single['messages'] as List).cast<Map>().last;
    expect(user['content'], contains('could not be read'));
  });

  test('ask_user: one card, the pick comes back, a second is refused',
      () async {
    Map<String, dynamic> call(String id) => {
          'id': id,
          'type': 'function',
          'function': {
            'name': 'ask_user',
            'arguments': jsonEncode({
              'question': 'Which day?',
              'options': ['Today', 'Yesterday'],
            }),
          },
        };
    final sent = <Map<String, dynamic>>[];
    final e = await _engine(
        'https://generativelanguage.googleapis.com/v1beta/openai',
        'gemini-3.5-flash-lite',
        sent,
        [
          {
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': null,
                  'tool_calls': [call('a'), call('b')],
                },
              },
            ],
          },
          _chat('Today it is.'),
        ]);
    final asked = <AskRequest>[];
    await _ask(e, 'Why was my stress high?', ask: (req) async {
      asked.add(req);
      return const AskAnswer(['Today']);
    });
    expect(asked, hasLength(1));
    expect(asked.single.options, ['Today', 'Yesterday']);
    final tools = (sent.last['messages'] as List)
        .cast<Map>()
        .where((m) => m['role'] == 'tool')
        .map((m) => m['content'] as String)
        .toList();
    expect(tools[0], contains('The person chose: "Today"'));
    expect(tools[1], contains('One question at a time'));
    final card = e.transcript
        .firstWhere((i) => i.render?['type'] == 'ask')
        .render!;
    expect(card['answer'], ['Today']);
  });

  test('ask_user with their own words, and with nowhere to show it',
      () async {
    final sent = <Map<String, dynamic>>[];
    final e = await _engine('https://generativelanguage.googleapis.com/v1beta/openai',
        'gemini-3.5-flash-lite', sent, [_chat('x')]);
    final args = {
      'question': 'Which?',
      'options': ['A', 'B'],
    };
    expect(await e.debugRunTool('ask_user', args), contains('plain text'));
    expect(await e.debugRunTool('ask_user', {'question': 'Q', 'options': ['A']}),
        contains('two to four'));
  });

  test('the prompt pins what stress means and how to ask', () {
    expect(kCoachSystemPrompt, contains('STRESS MONITOR'));
    expect(kCoachSystemPrompt, contains('0 to 3'));
    expect(kCoachSystemPrompt, contains('NOT that'));
    expect(kCoachSystemPrompt, contains('get_intraday'));
    expect(kCoachSystemPrompt, contains('never more than one question'));
    expect(kCoachSystemPrompt, contains('(minutes from midnight)'));
    expect(kCoachSystemPrompt, contains('"today" and "now"'));
    expect(kCoachSystemPrompt, contains('NOT the Stress\n  Monitor'));
  });
}
