import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// One sheet of a workbook, as text cells.
class SheetData {
  final String name;
  final List<List<String>> rows;
  final bool truncated;

  SheetData(this.name, this.rows, {this.truncated = false});

  int get columns =>
      rows.fold(0, (most, row) => row.length > most ? row.length : most);
}

/// A workbook read from an .xlsx file. [error] says why it could not be read.
class Workbook {
  final List<SheetData> sheets;
  final String? error;

  Workbook(this.sheets, {this.error});
}

/// A slide of a .pptx deck.
class Slide {
  final int number;
  final List<String> lines;

  Slide(this.number, this.lines);
}

const maxRows = 400;
const maxColumns = 80;

Archive? _openZip(Uint8List bytes) {
  try {
    return ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    return null;
  }
}

String? _text(Archive zip, String name) {
  for (final file in zip.files) {
    if (file.name.toLowerCase() == name.toLowerCase()) {
      final data = file.readBytes();
      if (data == null) return null;
      return utf8.decode(data, allowMalformed: true);
    }
  }
  return null;
}

/// Reads the sheets of an .xlsx workbook.
Future<Workbook> readXlsx(String path) async {
  Uint8List bytes;
  try {
    bytes = await File(path).readAsBytes();
  } catch (_) {
    return Workbook(const [], error: "Couldn't read the file");
  }
  final zip = _openZip(bytes);
  if (zip == null) {
    return Workbook(const [],
        error: 'This file is not a readable workbook. It may be damaged.');
  }

  final workbookXml = _text(zip, 'xl/workbook.xml');
  if (workbookXml == null) {
    return Workbook(const [],
        error: "This doesn't look like a workbook the app can read");
  }

  // Sheet names, and which file inside the zip holds each one.
  final targets = <String, String>{};
  final relsXml = _text(zip, 'xl/_rels/workbook.xml.rels');
  if (relsXml != null) {
    try {
      for (final rel in XmlDocument.parse(relsXml).findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) targets[id] = target;
      }
    } catch (_) {}
  }

  final shared = <String>[];
  final stringsXml = _text(zip, 'xl/sharedStrings.xml');
  if (stringsXml != null) {
    try {
      for (final si in XmlDocument.parse(stringsXml).findAllElements('si')) {
        final parts = <String>[];
        for (final t in si.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 't')) {
          parts.add(t.innerText);
        }
        shared.add(parts.join());
      }
    } catch (_) {}
  }

  final sheets = <SheetData>[];
  try {
    final doc = XmlDocument.parse(workbookXml);
    var index = 0;
    for (final sheet in doc.findAllElements('sheet')) {
      index++;
      final name = sheet.getAttribute('name') ?? 'Sheet $index';
      final rid = sheet.getAttribute('id') ??
          sheet.getAttribute('r:id') ??
          sheet.attributes
              .firstWhere((a) => a.name.local == 'id',
                  orElse: () => XmlAttribute(XmlName('id'), ''))
              .value;
      var target = targets[rid];
      if (target == null) {
        target = 'worksheets/sheet$index.xml';
      }
      final clean = target.startsWith('/')
          ? target.substring(1)
          : 'xl/${target.replaceFirst('../', '')}';
      final xml = _text(zip, clean);
      if (xml == null) {
        sheets.add(SheetData(name, const [], truncated: false));
        continue;
      }
      sheets.add(_readSheet(name, xml, shared));
    }
  } catch (_) {
    return Workbook(const [], error: "Couldn't read this workbook's contents");
  }

  if (sheets.isEmpty) {
    return Workbook(const [], error: 'This workbook has no sheets inside');
  }
  return Workbook(sheets);
}

SheetData _readSheet(String name, String xml, List<String> shared) {
  final rows = <List<String>>[];
  var truncated = false;
  XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } catch (_) {
    return SheetData(name, const []);
  }
  for (final row in doc.findAllElements('row')) {
    if (rows.length >= maxRows) {
      truncated = true;
      break;
    }
    final cells = <int, String>{};
    var next = 0;
    for (final cell in row.findElements('c')) {
      final ref = cell.getAttribute('r');
      final column = ref == null ? next : _columnOf(ref);
      next = column + 1;
      if (column >= maxColumns) {
        truncated = true;
        continue;
      }
      cells[column] = _cellText(cell, shared);
    }
    final width = cells.keys.isEmpty ? 0 : cells.keys.reduce((a, b) => a > b ? a : b) + 1;
    final line = List<String>.filled(width, '');
    cells.forEach((i, value) {
      if (i < line.length) line[i] = value;
    });
    rows.add(line);
  }
  // Trailing empty rows are just file padding.
  while (rows.isNotEmpty && rows.last.every((c) => c.trim().isEmpty)) {
    rows.removeLast();
  }
  return SheetData(name, rows, truncated: truncated);
}

String _cellText(XmlElement cell, List<String> shared) {
  final type = cell.getAttribute('t');
  if (type == 'inlineStr') {
    final parts = <String>[];
    for (final t in cell.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 't')) {
      parts.add(t.innerText);
    }
    return parts.join();
  }
  final v = cell.findElements('v').isEmpty ? null : cell.findElements('v').first.innerText;
  if (v == null) return '';
  switch (type) {
    case 's':
      final index = int.tryParse(v.trim());
      if (index != null && index >= 0 && index < shared.length) return shared[index];
      return '';
    case 'b':
      return v.trim() == '1' ? 'TRUE' : 'FALSE';
    case 'str':
    case 'e':
      return v;
    default:
      final number = double.tryParse(v.trim());
      if (number == null) return v;
      if (number == number.roundToDouble() && number.abs() < 1e15) {
        return number.toInt().toString();
      }
      return _trimZeros(number);
  }
}

String _trimZeros(double value) {
  var text = value.toString();
  if (text.contains('.') && !text.contains('e')) {
    while (text.endsWith('0')) {
      text = text.substring(0, text.length - 1);
    }
    if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  }
  return text;
}

/// A1 -> 0, B7 -> 1, AA2 -> 26.
int _columnOf(String ref) {
  var column = 0;
  for (var i = 0; i < ref.length; i++) {
    final code = ref.codeUnitAt(i);
    if (code < 65 || code > 90) break;
    column = column * 26 + (code - 64);
  }
  return column > 0 ? column - 1 : 0;
}

/// The paragraphs of a .docx file, in order.
Future<List<String>> readDocx(String path) async {
  final bytes = await File(path).readAsBytes();
  final zip = _openZip(bytes);
  if (zip == null) throw const FormatException('Not a readable document');
  final xml = _text(zip, 'word/document.xml');
  if (xml == null) throw const FormatException('No document text inside');
  final doc = XmlDocument.parse(xml);
  final out = <String>[];
  for (final p in doc.findAllElements('p')) {
    final buffer = StringBuffer();
    for (final node in p.descendants.whereType<XmlElement>()) {
      if (node.name.local == 't') {
        buffer.write(node.innerText);
      } else if (node.name.local == 'tab') {
        buffer.write('\t');
      } else if (node.name.local == 'br') {
        buffer.write('\n');
      }
    }
    out.add(buffer.toString());
  }
  while (out.isNotEmpty && out.last.trim().isEmpty) {
    out.removeLast();
  }
  return out;
}

/// The slides of a .pptx deck, each with its text lines.
Future<List<Slide>> readPptx(String path) async {
  final bytes = await File(path).readAsBytes();
  final zip = _openZip(bytes);
  if (zip == null) throw const FormatException('Not a readable presentation');
  final slides = <Slide>[];
  final names = [
    for (final file in zip.files)
      if (RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(file.name)) file.name
  ];
  int numberOf(String name) =>
      int.tryParse(RegExp(r'slide(\d+)\.xml').firstMatch(name)?.group(1) ?? '') ?? 0;
  names.sort((a, b) => numberOf(a).compareTo(numberOf(b)));
  for (final name in names) {
    final xml = _text(zip, name);
    if (xml == null) continue;
    final lines = <String>[];
    try {
      for (final t in XmlDocument.parse(xml)
          .descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 't')) {
        final text = t.innerText.trim();
        if (text.isNotEmpty) lines.add(text);
      }
    } catch (_) {}
    slides.add(Slide(numberOf(name), lines));
  }
  if (slides.isEmpty) throw const FormatException('No slides inside');
  return slides;
}
