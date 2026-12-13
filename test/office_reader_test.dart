import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/office_reader.dart';

Uint8List _zip(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('office_test_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('reads the sheets, names and cells of a workbook', () async {
    final path = '${dir.path}/book.xlsx';
    File(path).writeAsBytesSync(_zip({
      'xl/workbook.xml': '''<?xml version="1.0"?>
<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="Budget" sheetId="1" r:id="rId1"/>
    <sheet name="Notes" sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>''',
      'xl/_rels/workbook.xml.rels': '''<?xml version="1.0"?>
<Relationships>
  <Relationship Id="rId1" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Target="worksheets/sheet2.xml"/>
</Relationships>''',
      'xl/sharedStrings.xml': '''<?xml version="1.0"?>
<sst><si><t>Rent</t></si><si><t>Cairo flat</t></si></sst>''',
      'xl/worksheets/sheet1.xml': '''<?xml version="1.0"?>
<worksheet><sheetData>
  <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1"><v>4500</v></c></row>
  <row r="2"><c r="A2" t="s"><v>1</v></c><c r="C2"><v>12.5</v></c></row>
</sheetData></worksheet>''',
      'xl/worksheets/sheet2.xml': '''<?xml version="1.0"?>
<worksheet><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>Remember</t></is></c></row></sheetData></worksheet>''',
    }));

    final workbook = await readXlsx(path);
    expect(workbook.error, isNull);
    expect(workbook.sheets.map((s) => s.name), ['Budget', 'Notes']);
    expect(workbook.sheets.first.rows[0], ['Rent', '4500']);
    expect(workbook.sheets.first.rows[1], ['Cairo flat', '', '12.5']);
    expect(workbook.sheets[1].rows.first, ['Remember']);
  });

  test('a broken workbook says so instead of throwing', () async {
    final path = '${dir.path}/bad.xlsx';
    File(path).writeAsStringSync('not a zip at all');
    final workbook = await readXlsx(path);
    expect(workbook.error, isNotNull);
    expect(workbook.sheets, isEmpty);
  });

  test('reads the paragraphs of a document', () async {
    final path = '${dir.path}/letter.docx';
    File(path).writeAsBytesSync(_zip({
      'word/document.xml': '''<?xml version="1.0"?>
<document><body>
  <p><r><t>Dear sir,</t></r></p>
  <p></p>
  <p><r><t>Second</t></r><r><t> line</t></r></p>
</body></document>''',
    }));
    final paragraphs = await readDocx(path);
    expect(paragraphs.first, 'Dear sir,');
    expect(paragraphs.last, 'Second line');
  });

  test('reads slides in order', () async {
    final path = '${dir.path}/deck.pptx';
    File(path).writeAsBytesSync(_zip({
      'ppt/slides/slide2.xml': '<p:sld><a:t>Second slide</a:t></p:sld>',
      'ppt/slides/slide1.xml': '<p:sld><a:t>First slide</a:t><a:t>Subtitle</a:t></p:sld>',
    }));
    final slides = await readPptx(path);
    expect(slides.map((s) => s.number), [1, 2]);
    expect(slides.first.lines, ['First slide', 'Subtitle']);
    expect(slides.last.lines, ['Second slide']);
  });
}
