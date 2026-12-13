import 'dart:io';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'file_ops.dart' show uniquePath;
import 'office_reader.dart';

/// A workbook as a PDF: every sheet starts on a new page, laid out as a table
/// that carries on over as many pages as it needs.
Future<File> xlsxToPdf(String path, {void Function(int page)? onPage}) async {
  final workbook = await readXlsx(path);
  if (workbook.error != null) throw FormatException(workbook.error!);
  final doc = pw.Document(title: _stem(path), creator: 'All in One');
  var page = 0;
  for (final sheet in workbook.sheets) {
    final rows = <List<String>>[
      if (sheet.rows.isEmpty) [''] else ...sheet.rows,
    ];
    final columns = rows.fold<int>(
        1, (most, row) => row.length > most ? row.length : most);
    final even = [
      for (final row in rows)
        [
          for (var c = 0; c < columns; c++) c < row.length ? row[c] : '',
        ]
    ];
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      header: (ctx) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 8),
        child: pw.Text('${_stem(path)}  ·  ${sheet.name}',
            style: pw.TextStyle(fontSize: 11, color: PdfColors.grey700)),
      ),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 9)),
      ),
      build: (ctx) {
        page++;
        onPage?.call(page);
        return [
          pw.TableHelper.fromTextArray(
            data: even,
            headerCount: 0,
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            columnWidths: {
              for (var c = 0; c < columns; c++)
                c: const pw.FlexColumnWidth(),
            },
          ),
        ];
      },
    ));
  }
  return _write(doc, path);
}

/// A .docx as a PDF: its paragraphs, one after another.
Future<File> docxToPdf(String path, {void Function(int page)? onPage}) async {
  final paragraphs = await readDocx(path);
  final doc = pw.Document(title: _stem(path), creator: 'All in One');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 9)),
    ),
    build: (ctx) {
      onPage?.call(ctx.pageNumber);
      return [
        for (final text in paragraphs)
          text.trim().isEmpty
              ? pw.SizedBox(height: 10)
              : pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 6),
                  child: pw.Text(text,
                      style: const pw.TextStyle(fontSize: 11, lineSpacing: 3)),
                ),
      ];
    },
  ));
  return _write(doc, path);
}

String _stem(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/// Writes the PDF next to the original, with a name that does not clash.
Future<File> _write(pw.Document doc, String path) async {
  final dir = path.substring(0, path.lastIndexOf('/'));
  final target = uniquePath(dir, '${_stem(path)}.pdf');
  final file = File(target);
  await file.writeAsBytes(await doc.save(), flush: true);
  try {
    await const MethodChannel('allinone/photo')
        .invokeMethod('mediaScan', {'paths': [target]});
  } catch (_) {}
  return file;
}
