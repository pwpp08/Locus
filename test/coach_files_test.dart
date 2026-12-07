// Documents attached to a coach message: Word, Excel, text and PDF text are
// read on the phone; what cannot be read says why and is never guessed.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_files.dart';

Uint8List _zip(Map<String, String> files) {
  final a = Archive();
  files.forEach((n, c) => a.addFile(ArchiveFile.bytes(n, utf8.encode(c))));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

Uint8List _docx() => _zip({
      'word/document.xml': '<w:document><w:body>'
          '<w:p><w:r><w:t>Training plan &amp; notes</w:t></w:r></w:p>'
          '<w:p><w:r><w:t xml:space="preserve">Monday: </w:t></w:r>'
          '<w:r><w:t>easy run</w:t></w:r></w:p>'
          '<w:tbl><w:tr><w:tc><w:p><w:r><w:t>Day</w:t></w:r></w:p></w:tc>'
          '<w:tc><w:p><w:r><w:t>km</w:t></w:r></w:p></w:tc></w:tr>'
          '<w:tr><w:tc><w:p><w:r><w:t>Tue</w:t></w:r></w:p></w:tc>'
          '<w:tc><w:p><w:r><w:t>8</w:t></w:r></w:p></w:tc></w:tr></w:tbl>'
          '</w:body></w:document>',
    });

Uint8List _xlsx() => _zip({
      'xl/workbook.xml': '<workbook><sheets>'
          '<sheet name="Log" sheetId="1" r:id="rId1"/>'
          '<sheet name="Empty" sheetId="2" r:id="rId2"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels': '<Relationships>'
          '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/>'
          '<Relationship Id="rId2" Target="worksheets/sheet2.xml"/>'
          '</Relationships>',
      'xl/sharedStrings.xml': '<sst><si><t>Date</t></si><si><t>Weight</t></si>'
          '<si><r><t>Rest </t></r><r><t>day</t></r></si></sst>',
      'xl/worksheets/sheet1.xml': '<worksheet><sheetData>'
          '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c></row>'
          '<row r="2"><c r="A2" t="inlineStr"><is><t>12 Dec</t></is></c>'
          '<c r="C2"><v>71.4</v></c></row>'
          '<row r="3"><c r="A3" t="s"><v>2</v></c><c r="B3" t="b"><v>1</v></c></row>'
          '</sheetData></worksheet>',
      'xl/worksheets/sheet2.xml': '<worksheet><sheetData/></worksheet>',
    });

/// A one-page PDF built by hand, its content stream optionally deflated.
Uint8List _pdf({bool deflate = false, bool hex = false}) {
  final content = hex
      ? 'BT /F2 12 Tf <00010002000300040005000600070008000900100011001200130014'
          '0015001600170018001900200001000200030004000500060007> Tj ET'
      : 'BT /F1 12 Tf 72 700 Td (Heart rate was steady all morning) Tj '
          '0 -14 Td [(Second) -300 (line of the report)] TJ ET';
  final stream = deflate
      ? latin1.decode(ZLibEncoder().encode(latin1.encode(content)))
      : content;
  final cmap = 'begincodespacerange <0000> <FFFF> endcodespacerange\n'
      '1 beginbfrange <0001> <0020> <0041> endbfrange';
  return Uint8List.fromList(latin1.encode(
      '%PDF-1.4\n'
      '1 0 obj << /Type /Catalog >> endobj\n'
      '2 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n'
      '3 0 obj << /Type /Font /Subtype /Type0 /ToUnicode 6 0 R >> endobj\n'
      '5 0 obj << /Resources << /Font << /F1 2 0 R /F2 3 0 R >> >> >> endobj\n'
      '6 0 obj << /Length ${cmap.length} >> stream\n$cmap\nendstream endobj\n'
      '4 0 obj << /Length ${stream.length}${deflate ? ' /Filter /FlateDecode' : ''} >>\n'
      'stream\n$stream\nendstream endobj\n%%EOF'));
}

void main() {
  test('plain text and CSV are read; a binary file is refused', () {
    final t = readCoachFile('log.csv', Uint8List.fromList(utf8.encode('a,b\n1,2')));
    expect(t.readable, isTrue);
    expect(t.text, 'a,b\n1,2');
    expect(t.kind, CoachFileKind.text);
    final b = readCoachFile('x.txt', Uint8List.fromList([0, 1, 2, 3, 0]));
    expect(b.readable, isFalse);
    expect(b.problem, contains('not a text file'));
    expect(readCoachFile('e.txt', Uint8List(0)).problem, contains('empty'));
  });

  test('a long file is clipped and says so', () {
    final f = readCoachFile(
        'big.txt', Uint8List.fromList(utf8.encode('x' * 70000)));
    expect(f.clipped, isTrue);
    expect(f.text, contains('was left out'));
  });

  test('docx text, tables and entities', () {
    final f = readCoachFile('plan.docx', _docx());
    expect(f.kind, CoachFileKind.word);
    expect(f.text, contains('Training plan & notes'));
    expect(f.text, contains('Monday: easy run'));
    expect(f.text, contains('Day | km'));
    expect(f.text, contains('Tue | 8'));
    expect(f.toChip()['kind'], 'word');
  });

  test('xlsx cells keep their columns; empty sheets are skipped', () {
    final f = readCoachFile('log.xlsx', _xlsx());
    expect(f.kind, CoachFileKind.sheet);
    expect(f.text, contains('## Sheet: Log'));
    expect(f.text, contains('Date\t\tWeight'));
    expect(f.text, contains('12 Dec\t\t71.4'));
    expect(f.text, contains('Rest day\tTRUE'));
    expect(f.text, isNot(contains('Sheet: Empty\n1')));
  });

  test('broken Office files say they are not valid', () {
    final d = readCoachFile('a.docx', Uint8List.fromList(utf8.encode('nope')));
    expect(d.problem, contains('not a valid Word'));
    final x = readCoachFile('a.xlsx', Uint8List.fromList(utf8.encode('nope')));
    expect(x.problem, contains('not a valid Excel'));
    final empty = readCoachFile(
        'a.docx', _zip({'word/document.xml': '<w:document/>'}));
    expect(empty.problem, contains('no text'));
  });

  test('pdf text layer: plain, deflated and ToUnicode-mapped', () {
    final plain = readCoachFile('r.pdf', _pdf());
    expect(plain.readable, isTrue, reason: '${plain.problem}');
    expect(plain.text, contains('Heart rate was steady all morning'));
    expect(plain.text, contains('Second line of the report'));
    expect(plain.pdfBytes, isNotNull);
    final z = readCoachFile('r.pdf', _pdf(deflate: true));
    expect(z.text, contains('Heart rate was steady'));
    final h = readCoachFile('r.pdf', _pdf(hex: true));
    expect(h.readable, isTrue, reason: '${h.problem}');
    expect(h.text, startsWith('ABCDEFGHI'));
  });

  test('a scan or a non-PDF is reported, not guessed', () {
    final scan = readCoachFile(
        's.pdf',
        Uint8List.fromList(latin1.encode(
            '%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\n%%EOF')));
    expect(scan.readable, isFalse);
    expect(scan.problem, contains('picture'));
    final junk = readCoachFile('j.pdf', Uint8List.fromList(utf8.encode('hello world')));
    expect(junk.problem, contains('not a PDF'));
    expect(junk.toModelText(), contains('could not be read'));
  });

  test('size label', () {
    expect(fileSizeLabel(812), '812 B');
    expect(fileSizeLabel(14000), '14 KB');
    expect(fileSizeLabel(2400000), '2.3 MB');
  });
}
