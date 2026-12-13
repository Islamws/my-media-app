import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/office_page.dart';

Uint8List _zip(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  test('workbooks, documents and decks open inside the app', () {
    expect(canPreviewOffice('/x/budget.xlsx'), isTrue);
    expect(canPreviewOffice('/x/letter.docx'), isTrue);
    expect(canPreviewOffice('/x/talk.pptx'), isTrue);
    expect(canPreviewOffice('/x/old.xls'), isFalse);
    expect(canPreviewOffice('/x/photo.jpg'), isFalse);
  });

  testWidgets('a workbook shows its sheet tabs and its cells', (tester) async {
    final dir = Directory.systemTemp.createTempSync('office_page_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/budget.xlsx';
    File(path).writeAsBytesSync(_zip({
      'xl/workbook.xml': '''<?xml version="1.0"?>
<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="Budget" sheetId="1" r:id="rId1"/><sheet name="Notes" sheetId="2" r:id="rId2"/></sheets>
</workbook>''',
      'xl/_rels/workbook.xml.rels': '''<?xml version="1.0"?>
<Relationships>
  <Relationship Id="rId1" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Target="worksheets/sheet2.xml"/>
</Relationships>''',
      'xl/sharedStrings.xml': '<?xml version="1.0"?><sst><si><t>Rent</t></si></sst>',
      'xl/worksheets/sheet1.xml': '''<?xml version="1.0"?>
<worksheet><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1"><v>4500</v></c></row></sheetData></worksheet>''',
      'xl/worksheets/sheet2.xml': '<?xml version="1.0"?><worksheet><sheetData/></worksheet>',
    }));

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: OfficePreviewPage(path: path)));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('Budget'), findsWidgets);
    expect(find.text('Notes'), findsWidgets);
    expect(find.text('Rent'), findsWidgets);
    expect(find.text('4500'), findsWidgets);
    expect(find.text('1'), findsWidgets); // the row number gutter
  });

  testWidgets('a workbook opens as an editor: tap a cell, change it, save',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('office_edit_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/budget.xlsx';
    File(path).writeAsBytesSync(_zip({
      'xl/workbook.xml': '''<?xml version="1.0"?>
<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="Budget" sheetId="1" r:id="rId1"/></sheets>
</workbook>''',
      'xl/_rels/workbook.xml.rels': '''<?xml version="1.0"?>
<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>''',
      'xl/worksheets/sheet1.xml': '''<?xml version="1.0"?>
<worksheet><sheetData>
  <row r="1"><c r="A1" t="inlineStr"><is><t>Rent</t></is></c><c r="B1"><v>4500</v></c></row>
</sheetData></worksheet>''',
    }));

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: OfficePreviewPage(path: path)));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('Rent'), findsWidgets);
    expect(find.text('4500'), findsWidgets);
    expect(find.text('Save'), findsOneWidget);

    // Tap the value cell and change it.
    await tester.tap(find.text('4500').first);
    // A text field's blinking cursor never settles, so pump by hand.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('B1'), findsWidgets);
    await tester.enterText(find.byType(TextField), '5200');
    await tester.tap(find.text('Set'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('5200'), findsWidgets);

    // Save writes the file and keeps the old one.
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final names = dir.listSync().map((e) => e.path.split('/').last).toList();
    expect(names.any((n) => n.contains('before edit')), isTrue);
  });

  testWidgets('a file the app cannot read says so, with a way out', (tester) async {
    final dir = Directory.systemTemp.createTempSync('office_bad_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/broken.xlsx';
    File(path).writeAsStringSync('not a workbook');

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: OfficePreviewPage(path: path)));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('The app cannot show this file'), findsOneWidget);
    expect(find.text('Open with another app'), findsOneWidget);
  });
}
