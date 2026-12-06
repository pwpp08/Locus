// food_ai.dart — photos of a meal, or a sentence about it, into a list of
// foods with portions and nutrition, through the user's own AI key (the same
// provider and endpoint the Coach uses: CoachEngine.chatOnce).
//
// The model PROPOSES; nothing is written from here. The result screen shows
// every item, its grams and its numbers, and only what the person confirms is
// logged — as a confirmed entry, which is the rule a photo estimate already
// lives under in nutrition_store.dart ([FoodEntry.sanitised]).
//
// Nothing is trusted on arrival. Every item's numbers go through the same
// physical gates a barcode's do ([gateNutrients], per 100 g): an impossible
// value comes back ABSENT and its box stays empty. A value the model says it
// cannot estimate is null, never a zero.

import 'dart:convert';
import 'dart:typed_data';

import '../coach/coach_config.dart';
import '../coach/coach_engine.dart';
import '../data/off_lookup.dart' show gateNutrients;

/// One food the model saw, at the portion it saw. Every figure is for
/// [grams] of it, and null where it is not known.
class FoodGuess {
  const FoodGuess({
    required this.name,
    required this.grams,
    this.portion = '',
    this.kcal,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.fibreG,
    this.sugarG,
    this.satFatG,
    this.sodiumMg,
  });

  final String name;
  final double grams;

  /// How the portion reads to a person ("1 bowl", "2 slices"). Shown only.
  final String portion;
  final double? kcal, proteinG, carbsG, fatG, fibreG, sugarG, satFatG, sodiumMg;

  /// The same food at [g] grams: every figure scaled by the same ratio.
  FoodGuess at(double g) {
    final k = grams <= 0 ? 0.0 : g / grams;
    double? s(double? v) => v == null ? null : v * k;
    return FoodGuess(
      name: name,
      grams: g,
      portion: g == grams ? portion : '',
      kcal: s(kcal),
      proteinG: s(proteinG),
      carbsG: s(carbsG),
      fatG: s(fatG),
      fibreG: s(fibreG),
      sugarG: s(sugarG),
      satFatG: s(satFatG),
      sodiumMg: s(sodiumMg),
    );
  }

  /// The wire shape the prompt uses (so a fix request can hand the previous
  /// items back to the model). Nulls stay null.
  Map<String, Object?> toJson() => {
        'name': name,
        'portion': portion,
        'grams': grams,
        'kcal': kcal,
        'protein_g': proteinG,
        'carbs_g': carbsG,
        'fat_g': fatG,
        'fibre_g': fibreG,
        'sugar_g': sugarG,
        'sat_fat_g': satFatG,
        'sodium_mg': sodiumMg,
      };

  FoodGuess named(String n) => FoodGuess(
        name: n,
        grams: grams,
        portion: portion,
        kcal: kcal,
        proteinG: proteinG,
        carbsG: carbsG,
        fatG: fatG,
        fibreG: fibreG,
        sugarG: sugarG,
        satFatG: satFatG,
        sodiumMg: sodiumMg,
      );
}

/// A whole meal as the model proposed it: a short title and its items.
class FoodEstimate {
  const FoodEstimate({required this.title, required this.items});

  final String title;
  final List<FoodGuess> items;

  bool get isEmpty => items.isEmpty;

  FoodEstimate copyWith({String? title, List<FoodGuess>? items}) =>
      FoodEstimate(title: title ?? this.title, items: items ?? this.items);

  Map<String, Object?> toJson() => {
        'title': title,
        'items': [for (final i in items) i.toJson()],
      };
}

const kFoodAiSystem = '''
You estimate the nutrition of food for a food log.
You get photos of a meal and/or a short description. Identify each separate food or drink, estimate the portion actually shown or described, and estimate its nutrition for that portion.
If a photo shows a nutrition label, read the label's values instead of estimating, and use the stated serving unless told otherwise.
Reply with ONLY a JSON object, no prose, no code fences:
{"title":"Chicken and rice","items":[{"name":"Grilled chicken breast","portion":"1 fillet","grams":150,"kcal":248,"protein_g":46,"carbs_g":0,"fat_g":5.4,"fibre_g":0,"sugar_g":0,"sat_fat_g":1.5,"sodium_mg":110}]}
Rules: title is a short name for the whole meal (2 to 4 words, English). grams is the edible weight of the portion. Every number is for that whole portion. Use null for any value you cannot estimate; never guess a zero. Item names are short and in English. If there is no food at all, reply {"title":"","items":[]}.
''';

const kFoodFixSystem = '''
You correct a previous nutrition estimate for a food log.
You get the previous estimate as JSON and a correction from the person (and maybe the photos again). Apply the correction: change portions, add, remove or rename items, and re-estimate the affected nutrition. Keep items the correction does not touch exactly as they were.
Reply with ONLY a JSON object in the same shape as the previous estimate, no prose, no code fences:
{"title":"Chicken and rice","items":[{"name":"Grilled chicken breast","portion":"1 fillet","grams":150,"kcal":248,"protein_g":46,"carbs_g":0,"fat_g":5.4,"fibre_g":0,"sugar_g":0,"sat_fat_g":1.5,"sodium_mg":110}]}
Rules: grams is the edible weight of the portion. Every number is for that whole portion. Use null for any value you cannot estimate; never guess a zero. Keep the title unless the correction changes what the meal is.
''';

dynamic _decodeLenient(String raw) {
  final text = raw.trim();
  try {
    return jsonDecode(text);
  } catch (_) {
    final s = text.indexOf('{'), e = text.lastIndexOf('}');
    if (s >= 0 && e > s) {
      try {
        return jsonDecode(text.substring(s, e + 1));
      } catch (_) {}
    }
  }
  return null;
}

// Some models quote their numbers ("150", "150 g"); the figure is still the
// figure.
double? _n(Object? v) {
  final d = v is num
      ? v.toDouble()
      : v is String
          ? double.tryParse(RegExp(r'-?\d+(\.\d+)?').stringMatch(v) ?? '')
          : null;
  return d != null && d.isFinite ? d : null;
}

List<FoodGuess> _guessesOf(Object? items) {
  if (items is! List) return const [];
  final out = <FoodGuess>[];
  for (final it in items) {
    if (it is! Map) continue;
    final name = '${it['name'] ?? ''}'.trim();
    final grams = _n(it['grams']);
    if (name.isEmpty || grams == null || grams <= 0 || grams > 5000) continue;
    // Per 100 g through the barcode gates, then back to the portion.
    final per = 100 / grams;
    double? p(String k) {
      final v = _n(it[k]);
      return v == null ? null : v * per;
    }

    final g = gateNutrients({
      'kcal': p('kcal'),
      'protein': p('protein_g'),
      'carbs': p('carbs_g'),
      'fat': p('fat_g'),
      'fibre': p('fibre_g'),
      'sugar': p('sugar_g'),
      'satFat': p('sat_fat_g'),
      'sodiumMg': p('sodium_mg'),
    });
    double? back(String k) => g[k] == null ? null : g[k]! / per;
    out.add(FoodGuess(
      name: name.length > 80 ? name.substring(0, 80) : name,
      grams: grams,
      portion: '${it['portion'] ?? ''}'.trim(),
      kcal: back('kcal'),
      proteinG: back('protein'),
      carbsG: back('carbs'),
      fatG: back('fat'),
      fibreG: back('fibre'),
      sugarG: back('sugar'),
      satFatG: back('satFat'),
      sodiumMg: back('sodiumMg'),
    ));
  }
  return out;
}

/// Lenient parse of the model's reply (fences or prose around the object are
/// tolerated). Items without a name or a positive weight are dropped; every
/// figure is gated per 100 g, so an impossible one arrives as null.
List<FoodGuess> parseFoodAi(String raw) {
  final j = _decodeLenient(raw);
  return _guessesOf(j is Map ? j['items'] : null);
}

/// [parseFoodAi] plus the meal title. A missing or blank title falls back to
/// the first item's name (or "Meal" when there is no item to name it by).
FoodEstimate parseFoodEstimate(String raw) {
  final j = _decodeLenient(raw);
  final items = _guessesOf(j is Map ? j['items'] : null);
  var title = j is Map ? '${j['title'] ?? ''}'.trim() : '';
  if (title.length > 60) title = title.substring(0, 60).trim();
  if (title.isEmpty && items.isNotEmpty) {
    title = items.length == 1
        ? items.first.name
        : '${items.first.name} and ${items.length - 1} more';
  }
  return FoodEstimate(title: title, items: items);
}

/// The user turn: the description and the photos (JPEG bytes), in the content
/// shape [api] reads.
List<Map<String, dynamic>> foodAiContent(
  CoachApi api, {
  required String text,
  List<Uint8List> photos = const [],
}) {
  final prompt = text.trim().isEmpty
      ? 'Log what is in ${photos.length == 1 ? 'this photo' : 'these photos'}.'
      : text.trim();
  final responses = api == CoachApi.responses;
  return [
    {'type': responses ? 'input_text' : 'text', 'text': prompt},
    for (final ph in photos)
      responses
          ? {
              'type': 'input_image',
              'image_url': 'data:image/jpeg;base64,${base64Encode(ph)}',
            }
          : {
              'type': 'image_url',
              'image_url': {'url': 'data:image/jpeg;base64,${base64Encode(ph)}'},
            },
  ];
}

/// The user turn of a fix request: previous estimate as JSON and the
/// correction, in plain text.
String foodFixPrompt(FoodEstimate previous, String correction) =>
    'Previous estimate:\n${jsonEncode(previous.toJson())}\n\n'
    'Correction: ${correction.trim()}';

/// Ask the model. Throws [CoachException] on a provider error; an empty
/// estimate means it found nothing it could call food.
Future<FoodEstimate> analyzeFood({
  required CoachConfig config,
  String text = '',
  List<Uint8List> photos = const [],
}) async {
  final raw = await CoachEngine.chatOnce(
    config: config,
    temperature: 0.2,
    model: config.foodModelOrCoach,
    messages: [
      {'role': 'system', 'content': kFoodAiSystem},
      {
        'role': 'user',
        'content': photos.isEmpty
            ? (text.trim().isEmpty ? 'Log this meal.' : text.trim())
            : foodAiContent(config.api, text: text, photos: photos),
      },
    ],
  );
  return parseFoodEstimate(raw);
}

/// Re-estimate after the person corrected the result ("it was 2 eggs not 3").
/// The previous items travel in the prompt, so untouched items stay put.
/// Throws [CoachException] on a provider error.
Future<FoodEstimate> fixFood({
  required CoachConfig config,
  required FoodEstimate previous,
  required String correction,
  List<Uint8List> photos = const [],
}) async {
  final prompt = foodFixPrompt(previous, correction);
  final raw = await CoachEngine.chatOnce(
    config: config,
    temperature: 0.2,
    model: config.foodModelOrCoach,
    messages: [
      {'role': 'system', 'content': kFoodFixSystem},
      {
        'role': 'user',
        'content': photos.isEmpty
            ? prompt
            : foodAiContent(config.api, text: prompt, photos: photos),
      },
    ],
  );
  final next = parseFoodEstimate(raw);
  // A reply with nothing parseable must not wipe the person's meal.
  if (next.items.isEmpty) return previous;
  return next.title.isEmpty ? next.copyWith(title: previous.title) : next;
}
