import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/xlsx_editor.dart';

Uint8List _zip(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

String _sheetXml({String extra = ''}) => '''<?xml version="1.0"?>
<worksheet><sheetData>
  <row r="1"><c r="A1" t="inlineStr"><is><t>Company</t></is></c><c r="B1" s="4" t="inlineStr"><is><t>Amount</t></is></c></row>
  <row r="2"><c r="A2" t="inlineStr"><is><t>Sealy</t></is></c><c r="B2" s="7"><v>4500</v></c><c r="C2"><f>SUM(B2:B2)</f><v>4500</v></c></row>
  <row r="3"><c r="A3" t="inlineStr"><is><t>Total</t></is></c><c r="B3" s="7"><v>4500</v></c></row>
</sheetData>$extra</worksheet>''';

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('xlsx_edit_');
    path = '${dir.path}/book.xlsx';
    File(path).writeAsBytesSync(_zip({
      'xl/workbook.xml': '''<?xml version="1.0"?>
<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>
</workbook>''',
      'xl/_rels/workbook.xml.rels': '''<?xml version="1.0"?>
<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>''',
      'xl/worksheets/sheet1.xml':
          _sheetXml(extra: '<mergeCells count="1"><mergeCell ref="A3:C3"/></mergeCells>'),
    }));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  String sheetText() {
    final zip = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final file = zip.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml');
    return utf8.decode(file.readBytes()!);
  }

  test('a value can be changed and everything else is kept', () async {
    final editor = await XlsxEditor.open(path);
    expect(editor, isNotNull);
    expect(editor!.sheets.first.rows[1][1].value, '4500');

    editor.setCell(0, 1, 1, '5200');
    final backup = await editor.save();

    final text = sheetText();
    expect(text, contains('<v>5200</v>'));
    expect(text, contains('s="7"')); // the cell kept its number format
    expect(text, contains('mergeCells')); // merges survived
    expect(text, contains('<f>SUM(B2:B2)</f>')); // the formula survived
    expect(File(backup.path).existsSync(), isTrue);
    expect(backup.path, contains('before edit'));
  });

  test('a new value that is not a number is written as text', () async {
    final editor = await XlsxEditor.open(path);
    editor!.setCell(0, 0, 1, 'Total amount');
    await editor.save();
    final text = sheetText();
    expect(text, contains('inlineStr'));
    expect(text, contains('Total amount'));
  });

  test('a row can be added and removed', () async {
    final editor = await XlsxEditor.open(path);
    editor!.insertRow(0, 2); // before the Total row
    await editor.save();
    var text = sheetText();
    expect(text, contains('r="4"'));
    expect(editor.sheets.first.rows.length, 4);

    editor.deleteRow(0, 2);
    await editor.save();
    text = sheetText();
    expect(editor.sheets.first.rows.length, 3);
    expect(text, contains('r="3"'));
  });

  test('a column can be added and removed', () async {
    final editor = await XlsxEditor.open(path);
    editor!.insertColumn(0, 1);
    expect(editor.sheets.first.rows[1].length, 4);
    editor.setCell(0, 1, 1, 'new');
    await editor.save();
    final text = sheetText();
    expect(text, contains('new'));
    // The old C column moved one across.
    expect(text, contains('r="D2"'));
  });

  test('a file that is not a workbook opens as null, not a crash', () async {
    final bad = File('${dir.path}/bad.xlsx')..writeAsStringSync('nope');
    expect(await XlsxEditor.open(bad.path), isNull);
  });
}
