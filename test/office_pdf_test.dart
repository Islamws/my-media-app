import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/office_pdf.dart';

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
  setUp(() => dir = Directory.systemTemp.createTempSync('pdf_test_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a workbook becomes a PDF next to the original', () async {
    final path = '${dir.path}/budget.xlsx';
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
      'xl/worksheets/sheet1.xml': '''<?xml version="1.0"?>
<worksheet><sheetData>
  <row r="1"><c r="A1" t="inlineStr"><is><t>Company</t></is></c><c r="B1"><v>4500</v></c></row>
  <row r="2"><c r="A2" t="inlineStr"><is><t>Sealy</t></is></c><c r="B2"><v>1505220</v></c></row>
</sheetData></worksheet>''',
      'xl/worksheets/sheet2.xml': '''<?xml version="1.0"?>
<worksheet><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>Note</t></is></c></row></sheetData></worksheet>''',
    }));

    var pages = 0;
    final pdf = await xlsxToPdf(path, onPage: (p) => pages = p);
    expect(pdf.existsSync(), isTrue);
    expect(pdf.path, '${dir.path}/budget.pdf');
    expect(pdf.lengthSync(), greaterThan(1000));
    expect(pages, greaterThanOrEqualTo(2)); // one page per sheet at least
    // It really is a PDF.
    final head = String.fromCharCodes(pdf.readAsBytesSync().take(5));
    expect(head, '%PDF-');
  });

  test('a document becomes a PDF too', () async {
    final path = '${dir.path}/letter.docx';
    File(path).writeAsBytesSync(_zip({
      'word/document.xml': '''<?xml version="1.0"?>
<document><body>
  <p><r><t>Dear sir,</t></r></p>
  <p><r><t>Second paragraph</t></r></p>
</body></document>''',
    }));
    final pdf = await docxToPdf(path);
    expect(pdf.existsSync(), isTrue);
    expect(pdf.path, '${dir.path}/letter.pdf');
  });

  test('a second PDF does not overwrite the first', () async {
    final path = '${dir.path}/book.xlsx';
    File(path).writeAsBytesSync(_zip({
      'xl/workbook.xml': '''<?xml version="1.0"?>
<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="A" sheetId="1" r:id="rId1"/></sheets>
</workbook>''',
      'xl/_rels/workbook.xml.rels':
          '<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/worksheets/sheet1.xml':
          '<worksheet><sheetData><row r="1"><c r="A1"><v>1</v></c></row></sheetData></worksheet>',
    }));
    final first = await xlsxToPdf(path);
    final second = await xlsxToPdf(path);
    expect(second.path, isNot(first.path));
    expect(first.existsSync() && second.existsSync(), isTrue);
  });
}
