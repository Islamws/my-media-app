import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'file_ops.dart' show uniquePath;
import 'office_reader.dart';

const _channel = MethodChannel('allinone/office-pdf');

/// A workbook as a PDF: every sheet starts a new page and carries on over as
/// many pages as it needs. The pages are drawn by Android itself, so Arabic
/// joins correctly and the text stays selectable.
Future<File> xlsxToPdf(String path, {void Function(int page)? onPage}) async {
  final workbook = await readXlsx(path);
  if (workbook.error != null) throw FormatException(workbook.error!);
  final sheets = [
    for (final sheet in workbook.sheets)
      {
        'name': sheet.name,
        'rows': [
          for (final row in sheet.rows) row,
        ],
      }
  ];
  return _render('xlsx', 'sheets', jsonEncode(sheets), path, onPage);
}

/// A .docx as a PDF, its paragraphs laid out one after another.
Future<File> docxToPdf(String path, {void Function(int page)? onPage}) async {
  final paragraphs = await readDocx(path);
  return _render('docx', 'paragraphs', jsonEncode(paragraphs), path, onPage);
}

Future<File> _render(String method, String key, String payload, String path,
    void Function(int page)? onPage) async {
  final dir = path.substring(0, path.lastIndexOf('/'));
  final target = uniquePath(dir, '${_stem(path)}.pdf');
  final pages = await _channel.invokeMethod<int>(method, {'out': target, key: payload});
  if (pages == null || !File(target).existsSync()) {
    throw const FormatException("Couldn't make the PDF");
  }
  onPage?.call(pages);
  try {
    await const MethodChannel('allinone/photo')
        .invokeMethod('mediaScan', {'paths': [target]});
  } catch (_) {}
  return File(target);
}

String _stem(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}
