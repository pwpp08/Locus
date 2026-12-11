// lab_ai.dart — a lab report (PDF text or photos of the pages) into values
// for the markers this app knows, through the user's own AI key (the same
// provider and endpoint the Coach uses).
//
// The model PROPOSES; nothing is written from here. The upload lands as
// "Analyzing your upload", then as a list the person confirms marker by
// marker ("Confirm the biomarkers tested"), and only what they keep becomes a
// lab result.
//
// Only markers in the catalogue are kept ("We only show data for biomarkers
// available in the app"). A value in another unit is converted when the
// conversion is a fixed factor for that marker; any other unit is dropped
// rather than guessed at. An impossible value (negative, or past a hard
// physical ceiling) is dropped too.

import 'dart:convert';
import 'dart:typed_data';

import '../coach/coach_config.dart';
import '../coach/coach_engine.dart';
import '../data/lab_catalogue.dart';

String _keyList() =>
    [for (final m in kLabMarkers) '${m.key} (${m.label}, ${m.unit})'].join('; ');

String labAiSystem() => '''
You read blood test reports for a personal health log.
You get the text of a lab report or photos of its pages. Find every result for the markers listed below and report each value exactly as printed with its unit.
Markers (key, name, preferred unit): ${_keyList()}.
Reply with ONLY a JSON object, no prose, no code fences:
{"name":"Health Check","date":"2026-04-04","results":[{"key":"vitamin_d","value":32,"unit":"ng/mL"}]}
Rules: name is the report or panel title (2 to 4 words) or "" if none. date is the collection date as yyyy-MM-dd or "" if not printed. Use only the keys listed; skip anything else. value is a number, unit is the unit printed beside it. Never guess a value that is not printed. If the document is not a blood test, reply {"name":"","date":"","results":[]}.
''';

/// What the model read from one report.
class LabReading {
  final String name;
  final String date;

  /// marker key → value in the catalogue's unit.
  final Map<String, double> values;
  const LabReading(this.name, this.date, this.values);
}

String _unit(String u) => u
    .toLowerCase()
    .replaceAll(' ', '')
    .replaceAll('μ', 'µ')
    .replaceAll('mcg', 'µg')
    .replaceAll('ug', 'µg')
    .replaceAll('uiu', 'µiu')
    .replaceAll('miu/ml', 'µiu/ml')
    .replaceAll('iu/l', 'u/l');

/// Factor (or formula) from a printed unit to the catalogue's, per marker.
final _convert = <String, Map<String, double Function(double)>>{
  'hemoglobin': {'g/l': (v) => v / 10, 'mmol/l': (v) => v * 1.611},
  'hematocrit': {'l/l': (v) => v * 100},
  'ferritin': {'µg/l': (v) => v},
  'glucose_fasting': {'mmol/l': (v) => v * 18.016},
  'insulin_fasting': {'pmol/l': (v) => v / 6.945, 'mu/l': (v) => v},
  'cholesterol_total': {'mmol/l': (v) => v * 38.67},
  'ldl': {'mmol/l': (v) => v * 38.67},
  'hdl': {'mmol/l': (v) => v * 38.67},
  'triglycerides': {'mmol/l': (v) => v * 88.57},
  'apob': {'g/l': (v) => v * 100},
  'hba1c': {'mmol/mol': (v) => v * 0.0915 + 2.15},
  'tsh': {'µiu/ml': (v) => v, 'mu/l': (v) => v},
  'free_t4': {'pmol/l': (v) => v / 12.87},
  'testosterone_total': {'nmol/l': (v) => v * 28.84},
  'cortisol_am': {'nmol/l': (v) => v / 27.59},
  'vitamin_d': {'nmol/l': (v) => v / 2.496},
  'vitamin_b12': {'pmol/l': (v) => v * 1.355, 'ng/l': (v) => v},
  'folate': {'nmol/l': (v) => v / 2.266, 'µg/l': (v) => v},
  'magnesium': {'mmol/l': (v) => v * 2.431},
  'crp_hs': {'mg/dl': (v) => v * 10},
  'creatinine': {'µmol/l': (v) => v / 88.42},
};

/// [value] in [unit] as the catalogue's unit for [m], or null when the unit
/// is neither the catalogue's nor one with a fixed conversion.
double? toCatalogueUnit(LabMarker m, double value, String unit) {
  final u = _unit(unit);
  if (u.isEmpty || u == _unit(m.unit)) return value;
  final f = _convert[m.key]?[u];
  return f?.call(value);
}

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

double? _n(Object? v) {
  final d = v is num
      ? v.toDouble()
      : v is String
          ? double.tryParse(
              RegExp(r'-?\d+([.,]\d+)?').stringMatch(v)?.replaceAll(',', '.') ??
                  '')
          : null;
  return d != null && d.isFinite ? d : null;
}

/// The model's reply, kept to known markers in the catalogue's units.
LabReading parseLabAi(String raw) {
  final j = _decodeLenient(raw);
  if (j is! Map) return const LabReading('', '', {});
  final values = <String, double>{};
  final results = j['results'];
  if (results is List) {
    for (final r in results) {
      if (r is! Map) continue;
      final m = kLabMarkersByKey['${r['key'] ?? ''}'];
      final v = _n(r['value']);
      if (m == null || v == null || v < 0) continue;
      final c = toCatalogueUnit(m, v, '${r['unit'] ?? ''}');
      if (c == null || !c.isFinite || c > 100000) continue;
      values[m.key] = double.parse(c.toStringAsFixed(m.decimals + 1));
    }
  }
  var name = '${j['name'] ?? ''}'.trim();
  if (name.length > 40) name = name.substring(0, 40).trim();
  final date = '${j['date'] ?? ''}'.trim();
  return LabReading(
      name,
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ? date : '',
      values);
}

/// Ask the model to read [text] (a PDF's text layer) or [photos] (JPEG
/// pages). Throws [CoachException] on a provider error.
Future<LabReading> readLabReport({
  required CoachConfig config,
  String text = '',
  List<Uint8List> photos = const [],
}) async {
  final responses = config.api == CoachApi.responses;
  final prompt = text.isEmpty
      ? 'Read the results in ${photos.length == 1 ? 'this page' : 'these pages'}.'
      : 'Lab report text:\n$text';
  final raw = await CoachEngine.chatOnce(
    config: config,
    temperature: 0,
    model: config.foodModelOrCoach,
    messages: [
      {'role': 'system', 'content': labAiSystem()},
      {
        'role': 'user',
        'content': photos.isEmpty
            ? prompt
            : [
                {'type': responses ? 'input_text' : 'text', 'text': prompt},
                for (final ph in photos)
                  responses
                      ? {
                          'type': 'input_image',
                          'image_url':
                              'data:image/jpeg;base64,${base64Encode(ph)}',
                        }
                      : {
                          'type': 'image_url',
                          'image_url': {
                            'url': 'data:image/jpeg;base64,${base64Encode(ph)}'
                          },
                        },
              ],
      },
    ],
  );
  return parseLabAi(raw);
}
