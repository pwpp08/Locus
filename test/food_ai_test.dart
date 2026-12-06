import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ai/food_ai.dart';
import 'package:openstrap_edge/coach/coach_config.dart';

void main() {
  group('parseFoodEstimate', () {
    test('title and items, fences and prose tolerated', () {
      final e = parseFoodEstimate('Sure!\n```json\n{"title":"Chicken and rice",'
          '"items":[{"name":"Rice","portion":"1 bowl","grams":200,"kcal":260,'
          '"protein_g":5,"carbs_g":56,"fat_g":null}]}\n```');
      expect(e.title, 'Chicken and rice');
      expect(e.items, hasLength(1));
      expect(e.items.single.fatG, isNull, reason: 'null is never zero');
      expect(e.items.single.kcal, 260);
    });

    test('missing title falls back to the items', () {
      final one = parseFoodEstimate('{"items":[{"name":"Toast","grams":40}]}');
      expect(one.title, 'Toast');
      final two = parseFoodEstimate(
          '{"items":[{"name":"Toast","grams":40},{"name":"Egg","grams":50}]}');
      expect(two.title, 'Toast and 1 more');
    });

    test('quoted numbers are read, impossible ones emptied', () {
      final e = parseFoodEstimate(
          '{"title":"x","items":[{"name":"Oil","grams":"10 g","kcal":500}]}');
      expect(e.items.single.grams, 10);
      expect(e.items.single.kcal, isNull);
    });

    test('junk input is an empty estimate, never a throw', () {
      for (final junk in ['', 'I cannot see any food.', '[1,2]', '{"items":5}',
          '{"items":[null,3,{"name":"","grams":1},{"name":"A","grams":0}]}']) {
        final e = parseFoodEstimate(junk);
        expect(e.items, isEmpty, reason: junk);
        expect(e.isEmpty, isTrue);
      }
    });
  });

  group('fix prompt', () {
    test('previous items travel as JSON with the correction', () {
      const prev = FoodEstimate(title: 'Breakfast', items: [
        FoodGuess(name: 'Egg', grams: 150, kcal: 220),
      ]);
      final p = foodFixPrompt(prev, ' it was 2 eggs not 3 ');
      expect(p, contains('"name":"Egg"'));
      expect(p, contains('"kcal":220'));
      expect(p, contains('"protein_g":null'));
      expect(p, contains('Correction: it was 2 eggs not 3'));
    });

    test('a fixed reply parses like any estimate', () {
      final e = parseFoodEstimate(
          '{"title":"Breakfast","items":[{"name":"Egg","grams":100,"kcal":147}]}');
      expect(e.items.single.grams, 100);
    });
  });

  test('foodAiContent follows the provider shape', () {
    final bytes = Uint8List.fromList([1, 2, 3]);
    final r = foodAiContent(CoachApi.responses, text: 'x', photos: [bytes]);
    expect(r.last['type'], 'input_image');
    final c = foodAiContent(CoachApi.chatCompletions, text: '', photos: [bytes]);
    expect(c.first['text'], 'Log what is in this photo.');
    expect(c.last['type'], 'image_url');
  });
}
