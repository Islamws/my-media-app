import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('allinone/office-pdf'), (call) async {
      calls.add(call);
      // Pretend Android drew the pages: write a small file where it was asked.
      final out = (call.arguments as Map)['out'] as String;
      File(out).writeAsBytesSync(utf8.encode('%PDF-1.7 test'));
      return 2;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('allinone/office-pdf'), null);
  });

  test('a workbook goes to Android with its sheets and Arabic text intact',
      () async {
    final dir = Directory.systemTemp.createTempSync('pdf_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/حسابات.xlsx';
    File(path).writeAsBytesSync(_zip({
      'xl/workbook.xml': '''<?xml version="1.0"?>
<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="ملخص" sheetId="1" r:id="rId1"/></sheets>
</workbook>''',
      'xl/_rels/workbook.xml.rels':
          '<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/worksheets/sheet1.xml': '''<?xml version="1.0"?>
<worksheet><sheetData>
  <row r="1"><c r="A1" t="inlineStr"><is><t>الشركة</t></is></c><c r="B1"><v>4500</v></c></row>
  <row r="2"><c r="A2" t="inlineStr"><is><t>سيالك</t></is></c><c r="B2"><v>1505220</v></c></row>
</sheetData></worksheet>''',
    }));

    var pages = 0;
    final pdf = await xlsxToPdf(path, onPage: (p) => pages = p);

    expect(pdf.existsSync(), isTrue);
    expect(pdf.path.endsWith('.pdf'), isTrue);
    expect(pages, 2);

    final call = calls.single;
    expect(call.method, 'xlsx');
    final payload = jsonDecode((call.arguments as Map)['sheets'] as String) as List;
    expect((payload.first as Map)['name'], 'ملخص');
    final rows = (payload.first as Map)['rows'] as List;
    expect(rows[0], ['الشركة', '4500']);
    expect(rows[1], ['سيالك', '1505220']);
  });

  test('a document goes to Android as its paragraphs', () async {
    final dir = Directory.systemTemp.createTempSync('pdf_doc_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/letter.docx';
    File(path).writeAsBytesSync(_zip({
      'word/document.xml': '''<?xml version="1.0"?>
<document><body><p><r><t>السيد المحترم</t></r></p><p><r><t>Second</t></r></p></body></document>''',
    }));

    final pdf = await docxToPdf(path);
    expect(pdf.existsSync(), isTrue);
    final call = calls.single;
    expect(call.method, 'docx');
    final paragraphs =
        jsonDecode((call.arguments as Map)['paragraphs'] as String) as List;
    expect(paragraphs.first, 'السيد المحترم');
  });

  test('a second PDF does not overwrite the first', () async {
    final dir = Directory.systemTemp.createTempSync('pdf_twice_');
    addTearDown(() => dir.deleteSync(recursive: true));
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
  });
}
