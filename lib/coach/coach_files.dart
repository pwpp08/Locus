// Documents the person attaches to a coach message, read on the phone.
//
// Plain text, CSV and friends are decoded as they are. Word (.docx) and Excel
// (.xlsx) are ZIPs of XML: their text and cells are pulled out here with the
// `archive` package already in the app, no new dependency. A PDF's text layer
// is read by a small extractor (`_pdfText`); a scan with no text layer, or a
// file we cannot open, is reported as such and never guessed at.
//
// Nothing here throws: [readCoachFile] always returns a [CoachFile] that
// either has text or says why it has none.

import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import 'package:archive/archive.dart';

const int _kMaxUncompressedBytes = 16 * 1024 * 1024;

Uint8List _inflateBounded(Uint8List input) {
  final out = BytesBuilder(copy: false);
  final sink = ByteConversionSink.withCallback((bytes) {
    out.add(bytes);
    if (out.length > _kMaxUncompressedBytes) {
      throw const FormatException('compressed stream too large');
    }
  });
  final conv = ZLibCodec().decoder.startChunkedConversion(sink);
  conv.add(input);
  conv.close();
  return out.takeBytes();
}

enum CoachFileKind { pdf, word, sheet, text }

/// Extensions the picker offers.
const kCoachFileExts = [
  'pdf', 'docx', 'xlsx', 'csv', 'tsv', 'txt', 'md', 'json', 'log', 'xml',
  'gpx', 'tcx',
];

/// The largest file taken in (the picker reads it into memory).
const int kCoachFileMaxBytes = 8 * 1024 * 1024;

/// The most extracted text that goes to the model from one file.
const int kCoachFileMaxChars = 60000;

/// Spreadsheet rows read from one sheet, and sheets read from one workbook.
const int _maxRows = 3000;
const int _maxSheets = 8;

class CoachFile {
  final String name;
  final int size;
  final CoachFileKind kind;

  /// The readable text, clipped to [kCoachFileMaxChars]; empty when [problem]
  /// is set.
  final String text;

  /// Why the file could not be read, in words for the person.
  final String? problem;

  /// True when [text] is the start of a longer file.
  final bool clipped;

  /// A PDF's own bytes, kept so a provider that reads PDFs natively can have
  /// the original. Null for every other kind.
  final Uint8List? pdfBytes;

  const CoachFile({
    required this.name,
    required this.size,
    required this.kind,
    this.text = '',
    this.problem,
    this.clipped = false,
    this.pdfBytes,
  });

  bool get readable => problem == null;

  /// What the sent message's chip needs: no bytes, no text.
  Map<String, Object?> toChip() => {
        'name': name,
        'size': size,
        'kind': kind.name,
        if (problem != null) 'problem': problem,
      };

  /// The file as it goes after the question, extracted.
  String toModelText() => problem != null
      ? '--- $name (could not be read: $problem) ---'
      : '--- $name ---\n$text';
}

/// A chip as saved with a sent message.
class CoachFileChip {
  final String name;
  final int size;
  final CoachFileKind kind;
  final String? problem;
  const CoachFileChip(this.name, this.size, this.kind, [this.problem]);

  static CoachFileChip? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = CoachFileKind.values
        .where((k) => k.name == j['kind'])
        .firstOrNull ??
        CoachFileKind.text;
    return CoachFileChip('${j['name'] ?? ''}', (j['size'] as num?)?.toInt() ?? 0,
        kind, j['problem'] as String?);
  }
}

CoachFileKind coachFileKindOf(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.pdf')) return CoachFileKind.pdf;
  if (n.endsWith('.docx')) return CoachFileKind.word;
  if (n.endsWith('.xlsx')) return CoachFileKind.sheet;
  return CoachFileKind.text;
}

/// "812 B", "14 KB", "2.3 MB".
String fileSizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / 1048576).toStringAsFixed(1)} MB';
}

String _clip(String text, void Function() onClip) {
  if (text.length <= kCoachFileMaxChars) return text;
  onClip();
  return '${text.substring(0, kCoachFileMaxChars)}\n'
      '[the rest of the file, ${text.length - kCoachFileMaxChars} more '
      'characters, was left out]';
}

/// Reads [bytes] picked as [name]. Never throws.
CoachFile readCoachFile(String name, Uint8List bytes) {
  final kind = coachFileKindOf(name);
  CoachFile fail(String why) =>
      CoachFile(name: name, size: bytes.length, kind: kind, problem: why);
  if (bytes.isEmpty) return fail('the file is empty');
  if (bytes.length > kCoachFileMaxBytes) {
    return fail('it is larger than ${kCoachFileMaxBytes ~/ 1048576} MB');
  }
  try {
    final String? raw;
    switch (kind) {
      case CoachFileKind.word:
        raw = _docxText(bytes);
      case CoachFileKind.sheet:
        raw = _xlsxText(bytes);
      case CoachFileKind.pdf:
        raw = _pdfText(bytes);
      case CoachFileKind.text:
        raw = _plainText(bytes);
    }
    if (raw == null || raw.trim().isEmpty) {
      return fail(switch (kind) {
        CoachFileKind.pdf =>
          'no text could be read from it (a scan or photo of a page has no '
              'text; attach it as a picture instead)',
        CoachFileKind.word => 'no text was found in it',
        CoachFileKind.sheet => 'no cells with values were found in it',
        CoachFileKind.text =>
          'it is not a text file the coach can read',
      });
    }
    var clipped = false;
    final text = _clip(raw, () => clipped = true);
    return CoachFile(
      name: name,
      size: bytes.length,
      kind: kind,
      text: text,
      clipped: clipped,
      pdfBytes: kind == CoachFileKind.pdf ? bytes : null,
    );
  } catch (_) {
    return fail(switch (kind) {
      CoachFileKind.word => 'it is not a valid Word (.docx) file',
      CoachFileKind.sheet => 'it is not a valid Excel (.xlsx) file',
      CoachFileKind.pdf => 'it is not a PDF this app can open',
      CoachFileKind.text => 'it could not be read',
    });
  }
}

// ── plain text ───────────────────────────────────────────────────────────────

String? _plainText(Uint8List bytes) {
  // A NUL in the first bytes: a binary file wearing a text extension.
  final head = bytes.length > 4096 ? bytes.sublist(0, 4096) : bytes;
  if (head.contains(0)) return null;
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // A CSV saved by Excel in a Western code page.
    return latin1.decode(bytes);
  }
}

// ── Office XML ───────────────────────────────────────────────────────────────

String _unxml(String s) => s
    .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)))
    .replaceAllMapped(RegExp(r'&#(\d+);'),
        (m) => String.fromCharCode(int.parse(m[1]!)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String? _member(Archive zip, String path) {
  final f = zip.findFile(path);
  if (f == null || !f.isFile) return null;
  if (f.size > _kMaxUncompressedBytes) {
    throw const FormatException('document member too large');
  }
  final data = f.readBytes() ?? Uint8List(0);
  if (data.length > _kMaxUncompressedBytes) {
    throw const FormatException('document member too large');
  }
  return utf8.decode(data, allowMalformed: true);
}

String _docxText(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final xml = _member(zip, 'word/document.xml');
  if (xml == null) throw const FormatException('no document.xml');
  final out = StringBuffer();
  // Paragraphs in order; a table's cells are joined with " | ", its rows by
  // line.
  final token = RegExp(
      r'<w:t(?:\s[^>]*)?>([\s\S]*?)</w:t>|<w:tab\s*/>|<w:br\s*/>|</w:p>|</w:tc>|</w:tr>');
  var inCell = false;
  for (final m in token.allMatches(xml)) {
    final t = m[0]!;
    if (m[1] != null) {
      out.write(_unxml(m[1]!));
      inCell = true;
    } else if (t.startsWith('<w:tab')) {
      out.write('\t');
    } else if (t.startsWith('<w:br')) {
      out.write('\n');
    } else if (t == '</w:tc>') {
      out.write(' | ');
    } else if (t == '</w:tr>') {
      out.write('\n');
      inCell = false;
    } else {
      // end of paragraph (inside a cell it only separates its lines)
      out.write(inCell ? ' ' : '\n');
    }
  }
  return out
      .toString()
      .replaceAll(RegExp(r'[ ]+\| '), ' | ')
      .replaceAll(RegExp(r'[ |]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
}

int _colIndex(String ref) {
  var n = 0;
  for (final u in ref.codeUnits) {
    if (u >= 65 && u <= 90) {
      n = n * 26 + (u - 64);
    } else {
      break;
    }
  }
  return n - 1;
}

String _xlsxText(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final workbook = _member(zip, 'xl/workbook.xml');
  if (workbook == null) throw const FormatException('no workbook');
  final shared = <String>[];
  final sst = _member(zip, 'xl/sharedStrings.xml');
  if (sst != null) {
    for (final si in RegExp(r'<si\b[^>]*>([\s\S]*?)</si>').allMatches(sst)) {
      shared.add(_unxml([
        for (final t in RegExp(r'<t(?:\s[^>]*)?>([\s\S]*?)</t>')
            .allMatches(si[1]!))
          t[1]!,
      ].join()));
    }
  }
  final rels = <String, String>{};
  final relXml = _member(zip, 'xl/_rels/workbook.xml.rels') ?? '';
  for (final r in RegExp(r'<Relationship\b[^>]*>').allMatches(relXml)) {
    final id = RegExp(r'\bId="([^"]*)"').firstMatch(r[0]!)?[1];
    final target = RegExp(r'\bTarget="([^"]*)"').firstMatch(r[0]!)?[1];
    if (id != null && target != null) rels[id] = target;
  }
  final out = StringBuffer();
  var sheets = 0;
  for (final s in RegExp(r'<sheet\b[^>]*>').allMatches(workbook)) {
    if (sheets >= _maxSheets) {
      out.writeln('[more sheets were left out]');
      break;
    }
    final name = _unxml(RegExp(r'\bname="([^"]*)"').firstMatch(s[0]!)?[1] ?? '');
    final rid = RegExp(r'\br:id="([^"]*)"').firstMatch(s[0]!)?[1];
    var target = rid == null ? null : rels[rid];
    if (target == null) continue;
    target = target.startsWith('/') ? target.substring(1) : 'xl/$target';
    final xml = _member(zip, target);
    if (xml == null) continue;
    sheets++;
    out.writeln('## Sheet: $name');
    var rows = 0;
    for (final row
        in RegExp(r'<row\b[^>]*>([\s\S]*?)</row>').allMatches(xml)) {
      if (rows++ >= _maxRows) {
        out.writeln('[more rows were left out]');
        break;
      }
      final cells = <int, String>{};
      var next = 0;
      for (final c in RegExp(r'<c\b([^>]*?)(?:/>|>([\s\S]*?)</c>)')
          .allMatches(row[1]!)) {
        final attrs = c[1]!;
        final ref = RegExp(r'\br="([A-Z]+)\d+"').firstMatch(attrs)?[1];
        final col = ref == null ? next : _colIndex(ref);
        next = col + 1;
        final body = c[2] ?? '';
        final type = RegExp(r'\bt="([^"]*)"').firstMatch(attrs)?[1];
        final v = RegExp(r'<v>([\s\S]*?)</v>').firstMatch(body)?[1];
        String? value;
        if (type == 's') {
          final i = int.tryParse(v ?? '');
          value = i == null || i >= shared.length ? null : shared[i];
        } else if (type == 'inlineStr') {
          value = _unxml([
            for (final t in RegExp(r'<t(?:\s[^>]*)?>([\s\S]*?)</t>')
                .allMatches(body))
              t[1]!,
          ].join());
        } else if (type == 'b') {
          value = v == '1' ? 'TRUE' : 'FALSE';
        } else if (v != null) {
          value = _unxml(v);
        }
        if (value != null && value.isNotEmpty) {
          cells[col] = value.replaceAll(RegExp(r'[\t\r\n]+'), ' ');
        }
      }
      if (cells.isEmpty) continue;
      final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
      out.writeln([for (var i = 0; i < width; i++) cells[i] ?? ''].join('\t'));
    }
  }
  return out.toString();
}

// ── PDF ──────────────────────────────────────────────────────────────────────
//
// ponytail: a text-layer reader, not a renderer. It inflates the content
// streams, follows `Tf` font switches and maps glyph codes through each font's
// ToUnicode table. A font hidden in a compressed object stream falls back to
// Latin-1 and scanned pages have no text at all; both end as "could not read"
// rather than as guesses. Native PDF reading (OpenAI's Responses API) bypasses
// all of this.

class _Cmap {
  final Map<int, String> map = {};
  bool twoByte = false;
}

_Cmap _parseCmap(String s) {
  final c = _Cmap();
  String u(String hex) {
    final h = hex.replaceAll(RegExp(r'\s'), '');
    final units = <int>[];
    for (var i = 0; i + 4 <= h.length; i += 4) {
      units.add(int.parse(h.substring(i, i + 4), radix: 16));
    }
    if (units.isEmpty && h.isNotEmpty) units.add(int.parse(h, radix: 16));
    return String.fromCharCodes(units);
  }

  if (RegExp(r'begincodespacerange\s*<([0-9A-Fa-f]+)>').firstMatch(s)
      case final cs?) {
    c.twoByte = cs[1]!.length >= 4;
  }
  for (final b
      in RegExp(r'beginbfchar([\s\S]*?)endbfchar').allMatches(s)) {
    for (final m in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>')
        .allMatches(b[1]!)) {
      c.map[int.parse(m[1]!, radix: 16)] = u(m[2]!);
    }
  }
  for (final b
      in RegExp(r'beginbfrange([\s\S]*?)endbfrange').allMatches(s)) {
    for (final m in RegExp(
            r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*(<[0-9A-Fa-f]+>|\[[^\]]*\])')
        .allMatches(b[1]!)) {
      final lo = int.parse(m[1]!, radix: 16), hi = int.parse(m[2]!, radix: 16);
      if (hi - lo > 65535) continue;
      final dst = m[3]!;
      if (dst.startsWith('[')) {
        final items = RegExp(r'<([0-9A-Fa-f]+)>').allMatches(dst).toList();
        for (var i = 0; i < items.length && lo + i <= hi; i++) {
          c.map[lo + i] = u(items[i][1]!);
        }
      } else {
        final base = u(dst.substring(1, dst.length - 1));
        for (var code = lo; code <= hi; code++) {
          if (base.isEmpty) break;
          final last = base.codeUnitAt(base.length - 1) + (code - lo);
          c.map[code] =
              base.substring(0, base.length - 1) + String.fromCharCode(last);
        }
      }
    }
  }
  return c;
}

String _pdfLiteral(String body) {
  final out = StringBuffer();
  for (var i = 0; i < body.length; i++) {
    final ch = body[i];
    if (ch != r'\') {
      out.write(ch);
      continue;
    }
    if (++i >= body.length) break;
    final e = body[i];
    switch (e) {
      case 'n':
        out.write('\n');
      case 'r':
        out.write('\r');
      case 't':
        out.write('\t');
      case 'b' || 'f':
        break;
      case '0' || '1' || '2' || '3' || '4' || '5' || '6' || '7':
        var oct = e;
        while (oct.length < 3 &&
            i + 1 < body.length &&
            '01234567'.contains(body[i + 1])) {
          oct += body[++i];
        }
        out.writeCharCode(int.parse(oct, radix: 8) & 0xFF);
      case '\n' || '\r':
        break;
      default:
        out.write(e);
    }
  }
  return out.toString();
}

String? _pdfText(Uint8List bytes) {
  if (bytes.length < 8 ||
      String.fromCharCodes(bytes.sublist(0, 5)) != '%PDF-') {
    throw const FormatException('not a PDF');
  }
  final s = latin1.decode(bytes);
  if (s.contains('/Encrypt')) return null;
  final objects = <int, ({String dict, String data})>{};
  for (final m
      in RegExp(r'(\d+)\s+\d+\s+obj\b([\s\S]*?)endobj').allMatches(s)) {
    final id = int.parse(m[1]!);
    final body = m[2]!;
    final at = body.indexOf('stream');
    if (at < 0 || !body.substring(0, at).contains('<<')) {
      objects[id] = (dict: body, data: '');
      continue;
    }
    final dict = body.substring(0, at);
    var start = at + 6;
    if (body.startsWith('\r\n', start)) {
      start += 2;
    } else if (start < body.length &&
        (body[start] == '\n' || body[start] == '\r')) {
      start += 1;
    }
    var end = body.lastIndexOf('endstream');
    if (end < start) end = body.length;
    var raw = body.substring(start, end);
    if (dict.contains('/FlateDecode')) {
      try {
        raw = latin1.decode(
            _inflateBounded(Uint8List.fromList(latin1.encode(raw))),
            allowInvalid: true);
      } catch (_) {
        continue;
      }
    }
    objects[id] = (dict: dict, data: raw);
  }

  // font object -> its ToUnicode table
  final cmapOf = <int, _Cmap>{};
  objects.forEach((id, o) {
    if (!RegExp(r'/Type\s*/Font\b').hasMatch(o.dict)) return;
    final to = RegExp(r'/ToUnicode\s+(\d+)\s+\d+\s+R').firstMatch(o.dict);
    final cm = to == null ? null : objects[int.parse(to[1]!)];
    if (cm != null) cmapOf[id] = _parseCmap(cm.data);
  });
  // resource font name -> font object
  final fontNamed = <String, int>{};
  void scanFonts(String block) {
    for (final m in RegExp(r'/([^\s/<>\[\]()]+)\s+(\d+)\s+\d+\s+R')
        .allMatches(block)) {
      fontNamed.putIfAbsent(m[1]!, () => int.parse(m[2]!));
    }
  }

  for (final m in RegExp(r'/Font\s*<<([\s\S]*?)>>').allMatches(s)) {
    scanFonts(m[1]!);
  }
  for (final m in RegExp(r'/Font\s+(\d+)\s+\d+\s+R').allMatches(s)) {
    final o = objects[int.parse(m[1]!)];
    if (o != null) scanFonts(o.dict);
  }

  final token = RegExp(
      r'/([^\s/<>\[\]()]+)\s+[-\d.]+\s+Tf'
      r'|\[((?:[^\]\\]|\\[\s\S])*)\]\s*TJ'
      r'|\(((?:[^()\\]|\\[\s\S])*)\)\s*(?:Tj|' "'" r'|")'
      r'|<([0-9A-Fa-f\s]*)>\s*Tj'
      r'|[-\d.]+\s+([-\d.]+)\s+T[dD]'
      r'|T\*|ET');
  final piece = RegExp(r'\(((?:[^()\\]|\\[\s\S])*)\)|<([0-9A-Fa-f\s]*)>|(-?[\d.]+)');

  final out = StringBuffer();
  final ids = objects.keys.toList()..sort();
  for (final id in ids) {
    final data = objects[id]!.data;
    if (!data.contains('BT') || !data.contains('ET')) continue;
    _Cmap? font;
    String show(String lit, {bool hex = false}) {
      List<int> codes;
      if (hex) {
        final h = lit.replaceAll(RegExp(r'\s'), '');
        final step = font?.twoByte == true ? 4 : 2;
        codes = [
          for (var i = 0; i + step <= h.length; i += step)
            int.parse(h.substring(i, i + step), radix: 16),
        ];
      } else {
        final raw = _pdfLiteral(lit).codeUnits;
        if (font?.twoByte == true) {
          codes = [
            for (var i = 0; i + 1 < raw.length; i += 2)
              (raw[i] << 8) | raw[i + 1],
          ];
        } else {
          codes = raw;
        }
      }
      final b = StringBuffer();
      for (final c in codes) {
        final f = font;
        if (f != null && f.map.isNotEmpty) {
          b.write(f.map[c] ?? '');
        } else if (c >= 32 || c == 10) {
          b.writeCharCode(c);
        }
      }
      return b.toString();
    }

    for (final m in token.allMatches(data)) {
      if (m[1] != null) {
        final fo = fontNamed[m[1]!];
        font = fo == null ? null : cmapOf[fo];
      } else if (m[2] != null) {
        for (final p in piece.allMatches(m[2]!)) {
          if (p[1] != null) {
            out.write(show(p[1]!));
          } else if (p[2] != null) {
            out.write(show(p[2]!, hex: true));
          } else if ((double.tryParse(p[3] ?? '') ?? 0) < -200) {
            out.write(' ');
          }
        }
      } else if (m[3] != null) {
        out.write(show(m[3]!));
      } else if (m[4] != null) {
        out.write(show(m[4]!, hex: true));
      } else if (m[5] != null) {
        if ((double.tryParse(m[5]!) ?? 0).abs() > 0.5) out.write('\n');
      } else if (m[0] == 'T*') {
        out.write('\n');
      } else {
        out.write('\n');
      }
    }
    out.write('\n');
  }
  final text = out
      .toString()
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
  // Fewer than a sentence's worth of letters: not a text layer.
  final letters = RegExp(r'\p{L}', unicode: true).allMatches(text).length;
  return letters < 20 ? null : text;
}
