import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/office_reader.dart';

/// Draws the sheet the way the Android renderer lays it out (equal columns,
/// padded cells, a sheet title, row lines) so the layout and the Arabic can be
/// looked at here, without a phone.
void main() {
  testWidgets('draw a sheet preview', (tester) async {
    if (!Directory('/downloads').existsSync()) return;
    final dir = Directory.systemTemp.createTempSync('preview_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/book.xlsx';
    File(path).writeAsBytesSync(_zip({
      'xl/workbook.xml': '''<?xml version="1.0"?>
<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="ملخص الشركات" sheetId="1" r:id="rId1"/></sheets>
</workbook>''',
      'xl/_rels/workbook.xml.rels':
          '<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/worksheets/sheet1.xml': '''<?xml version="1.0"?>
<worksheet><sheetData>
  <row r="1"><c r="A1" t="inlineStr"><is><t>الشركة</t></is></c><c r="B1" t="inlineStr"><is><t>كمية أساس (م²)</t></is></c><c r="C1" t="inlineStr"><is><t>كمية نزرة حمراء (م²)</t></is></c><c r="D1" t="inlineStr"><is><t>العينات الحالية</t></is></c></row>
  <row r="2"><c r="A2" t="inlineStr"><is><t>سيالك</t></is></c><c r="B2"><v>1505220</v></c><c r="C2"><v>0</v></c><c r="D2"><v>21</v></c></row>
  <row r="3"><c r="A3" t="inlineStr"><is><t>أبو الغيط</t></is></c><c r="B3"><v>170102.7</v></c><c r="C3"><v>26846.4</v></c><c r="D3"><v>10</v></c></row>
  <row r="4"><c r="A4" t="inlineStr"><is><t>المشرق</t></is></c><c r="B4"><v>142106.4</v></c><c r="C4"><v>0</v></c><c r="D4"><v>8</v></c></row>
  <row r="5"><c r="A5" t="inlineStr"><is><t>الإجمالي</t></is></c><c r="B5"><v>2352853.37</v></c><c r="C5"><v>151959.38</v></c><c r="D5"><v>121</v></c></row>
</sheetData></worksheet>''',
    }));

    // A widget first: the engine needs a frame before it can raster anything.
    await tester.pumpWidget(const SizedBox());
    late final Workbook workbook;
    await tester.runAsync(() async {
      workbook = await readXlsx(path);
    });
    final sheet = workbook.sheets.first;
    final rows = sheet.rows;
    final columns = sheet.columns;

    await tester.runAsync(() async {
      const width = 595.0, height = 420.0, margin = 28.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder,
          Rect.fromLTWH(0, 0, width * 2, height * 2));
      canvas.scale(2); // a crisp image to look at
      canvas.drawRect(Rect.fromLTWH(0, 0, width, height),
          Paint()..color = const Color(0xFFFFFFFF));
      final title = TextPainter(
        text: TextSpan(
            text: sheet.name,
            style: const TextStyle(color: Color(0xFF444444), fontSize: 11)),
        textDirection: TextDirection.rtl,
      )..layout(maxWidth: width - margin * 2);
      var y = margin;
      title.paint(canvas, Offset(margin, y));
      y += 20;
      final columnWidth = (width - margin * 2) / columns;
      final grid = Paint()
        ..color = const Color(0xFFAAAAAA)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6;
      for (final row in rows) {
        var rowHeight = 16.0;
        final layouts = <TextPainter>[];
        for (var c = 0; c < columns; c++) {
          final text = c < row.length ? row[c] : '';
          final painter = TextPainter(
            text: TextSpan(
                text: text,
                style: const TextStyle(color: Color(0xFF000000), fontSize: 9)),
            textDirection: text.trim().isEmpty
                ? TextDirection.ltr
                : _directionOf(text),
            maxLines: 2,
            ellipsis: '…',
          )..layout(maxWidth: columnWidth - 8);
          layouts.add(painter);
          if (painter.height + 8 > rowHeight) rowHeight = painter.height + 8;
        }
        for (var c = 0; c < columns; c++) {
          final painter = layouts[c];
          final left = margin + c * columnWidth;
          painter.paint(canvas,
              Offset(left + 4, y + (rowHeight - painter.height) / 2));
        }
        canvas.drawRect(
            Rect.fromLTWH(margin, y, width - margin * 2, rowHeight), grid);
        y += rowHeight;
      }
      final image = await recorder.endRecording().toImage(
          (width * 2).round(), (height * 2).round());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/pdf-page-preview.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(File('/downloads/pdf-page-preview.png').existsSync(), isTrue);
  });
}

/// Arabic text runs right to left; numbers and Latin run left to right.
TextDirection _directionOf(String text) {
  final first = text.trimLeft().runes.first;
  final arabic = first >= 0x0600 && first <= 0x06FF;
  return arabic ? TextDirection.rtl : TextDirection.ltr;
}

Uint8List _zip(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, text) {
    final bytes = const Utf8Encoder().convert(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
