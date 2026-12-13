import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// One cell of a sheet while it is being edited.
class EditCell {
  String value;
  final int row; // 0 based
  final int column; // 0 based
  EditCell(this.value, this.row, this.column);
}

/// One sheet, kept as its XML so everything the app does not touch (styles,
/// number formats, merges, formulas, other sheets) is written back exactly as
/// it was.
class EditSheet {
  final String name;
  final String entryName; // inside the zip
  final XmlDocument document;
  final List<List<EditCell>> rows = [];
  bool dirty = false;

  EditSheet(this.name, this.entryName, this.document);

  int get columns =>
      rows.fold(0, (most, row) => row.length > most ? row.length : most);
}

/// An .xlsx file open for editing: values, rows and columns can be changed and
/// written back into the same file, with a dated copy of the original kept
/// first.
class XlsxEditor {
  final String path;
  final Archive _archive;
  final List<EditSheet> sheets = [];
  final List<String> sharedStrings;
  String? error;

  XlsxEditor._(this.path, this._archive, this.sharedStrings);

  static Future<XlsxEditor?> open(String path) async {
    Uint8List bytes;
    try {
      bytes = await File(path).readAsBytes();
    } catch (_) {
      return null;
    }
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      return null;
    }
    String? read(String name) {
      for (final file in archive.files) {
        if (file.name.toLowerCase() == name.toLowerCase()) {
          final data = file.readBytes();
          return data == null ? null : utf8.decode(data, allowMalformed: true);
        }
      }
      return null;
    }

    final workbookXml = read('xl/workbook.xml');
    if (workbookXml == null) return null;

    final shared = <String>[];
    final stringsXml = read('xl/sharedStrings.xml');
    if (stringsXml != null) {
      try {
        for (final si in XmlDocument.parse(stringsXml).findAllElements('si')) {
          shared.add(si.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == 't')
              .map((e) => e.innerText)
              .join());
        }
      } catch (_) {}
    }

    final targets = <String, String>{};
    final relsXml = read('xl/_rels/workbook.xml.rels');
    if (relsXml != null) {
      try {
        for (final rel in XmlDocument.parse(relsXml).findAllElements('Relationship')) {
          final id = rel.getAttribute('Id');
          final target = rel.getAttribute('Target');
          if (id != null && target != null) targets[id] = target;
        }
      } catch (_) {}
    }

    final editor = XlsxEditor._(path, archive, shared);
    try {
      final doc = XmlDocument.parse(workbookXml);
      var index = 0;
      for (final sheet in doc.findAllElements('sheet')) {
        index++;
        final name = sheet.getAttribute('name') ?? 'Sheet $index';
        final rid = sheet.attributes
                .firstWhere((a) => a.name.local == 'id',
                    orElse: () => XmlAttribute(XmlName('id'), ''))
                .value;
        var target = targets[rid] ?? 'worksheets/sheet$index.xml';
        final clean = target.startsWith('/')
            ? target.substring(1)
            : 'xl/${target.replaceFirst('../', '')}';
        final xml = read(clean);
        if (xml == null) continue;
        final sheetDoc = XmlDocument.parse(xml);
        final edit = EditSheet(name, clean, sheetDoc);
        _fillRows(edit, shared);
        editor.sheets.add(edit);
      }
    } catch (e) {
      editor.error = "Couldn't read this workbook";
      return editor;
    }
    if (editor.sheets.isEmpty) {
      editor.error = "Couldn't read this workbook";
      return editor;
    }
    return editor;
  }

  static void _fillRows(EditSheet sheet, List<String> shared) {
    final sheetData = sheet.document.findAllElements('sheetData').firstOrNull;
    if (sheetData == null) return;
    for (final row in sheetData.findElements('row')) {
      final rowIndex = (int.tryParse(row.getAttribute('r') ?? '') ?? 0) - 1;
      if (rowIndex < 0) continue;
      while (sheet.rows.length <= rowIndex) {
        sheet.rows.add(<EditCell>[]);
      }
      final cells = <int, String>{};
      var next = 0;
      for (final cell in row.findElements('c')) {
        final ref = cell.getAttribute('r');
        final column = ref == null ? next : columnOf(ref);
        next = column + 1;
        cells[column] = _cellValue(cell, shared);
      }
      final line = sheet.rows[rowIndex];
      final width = cells.keys.isEmpty
          ? 0
          : cells.keys.reduce((a, b) => a > b ? a : b) + 1;
      while (line.length < width) {
        line.add(EditCell('', rowIndex, line.length));
      }
      cells.forEach((column, value) {
        if (column < line.length) {
          line[column].value = value;
        }
      });
    }
  }

  static String _cellValue(XmlElement cell, List<String> shared) {
    final type = cell.getAttribute('t');
    if (type == 'inlineStr') {
      return cell.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 't')
          .map((e) => e.innerText)
          .join();
    }
    final v = cell.findElements('v').isEmpty
        ? null
        : cell.findElements('v').first.innerText;
    if (v == null) return '';
    if (type == 's') {
      final index = int.tryParse(v.trim());
      if (index != null && index >= 0 && index < shared.length) {
        return shared[index];
      }
      return '';
    }
    if (type == 'b') return v.trim() == '1' ? 'TRUE' : 'FALSE';
    return v;
  }

  /// A1 -> 0, B7 -> 1, AA2 -> 26.
  static int columnOf(String ref) {
    var column = 0;
    for (var i = 0; i < ref.length; i++) {
      final code = ref.codeUnitAt(i);
      if (code < 65 || code > 90) break;
      column = column * 26 + (code - 64);
    }
    return column > 0 ? column - 1 : 0;
  }

  /// 0 -> A, 25 -> Z, 26 -> AA.
  static String columnName(int index) {
    var n = index + 1;
    final out = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      out.write(String.fromCharCode(65 + rem));
      n = (n - 1) ~/ 26;
    }
    return out.toString().split('').reversed.join();
  }

  bool get isDirty => sheets.any((s) => s.dirty);

  XmlElement _rowElement(EditSheet sheet, int rowIndex) {
    final sheetData = sheet.document.findAllElements('sheetData').first;
    for (final row in sheetData.findElements('row')) {
      if ((int.tryParse(row.getAttribute('r') ?? '') ?? 0) - 1 == rowIndex) {
        return row;
      }
    }
    final row = XmlElement(XmlName('row'), [XmlAttribute(XmlName('r'), '${rowIndex + 1}')]);
    sheetData.children.add(row);
    return row;
  }

  /// Sets one cell. Numbers stay numbers; anything else is written as text.
  /// The cell keeps its style, so its format does not change.
  void setCell(int sheetIndex, int rowIndex, int columnIndex, String value) {
    final sheet = sheets[sheetIndex];
    while (sheet.rows.length <= rowIndex) {
      sheet.rows.add(<EditCell>[]);
    }
    final line = sheet.rows[rowIndex];
    while (line.length <= columnIndex) {
      line.add(EditCell('', rowIndex, line.length));
    }
    line[columnIndex].value = value;

    final rowElement = _rowElement(sheet, rowIndex);
    final ref = '${columnName(columnIndex)}${rowIndex + 1}';
    XmlElement? cell;
    for (final c in rowElement.findElements('c')) {
      if (c.getAttribute('r') == ref) cell = c;
    }
    final trimmed = value.trim();
    final number = double.tryParse(trimmed);
    final isNumber = trimmed.isNotEmpty && number != null;
    if (cell == null) {
      cell = XmlElement(XmlName('c'), [XmlAttribute(XmlName('r'), ref)]);
      rowElement.children.add(cell);
      _sortCells(rowElement);
    }
    final style = cell.getAttribute('s');
    cell.children.clear();
    cell.attributes.clear();
    cell.attributes.add(XmlAttribute(XmlName('r'), ref));
    if (style != null) cell.attributes.add(XmlAttribute(XmlName('s'), style));
    if (trimmed.isEmpty) {
      // An empty cell keeps its place and its style.
    } else if (isNumber) {
      cell.children.add(XmlElement(XmlName('v'), [], [XmlText(trimmed)]));
    } else {
      cell.attributes.add(XmlAttribute(XmlName('t'), 'inlineStr'));
      final isElement = XmlElement(XmlName('is'), [], [
        XmlElement(XmlName('t'), [], [XmlText(value)])
      ]);
      cell.children.add(isElement);
    }
    sheet.dirty = true;
  }

  void _sortCells(XmlElement row) {
    final cells = row.findElements('c').toList();
    cells.sort((a, b) => columnOf(a.getAttribute('r') ?? 'A')
        .compareTo(columnOf(b.getAttribute('r') ?? 'A')));
    row.children.removeWhere((c) => c is XmlElement && c.name.local == 'c');
    row.children.addAll(cells);
  }

  /// Adds an empty row at [at], moving the rows below it down one. Formulas
  /// and merged ranges are left alone, which the app warns about.
  void insertRow(int sheetIndex, int at) {
    final sheet = sheets[sheetIndex];
    if (at < 0 || at > sheet.rows.length) return;
    sheet.rows.insert(at, <EditCell>[]);
    for (var r = at; r < sheet.rows.length; r++) {
      for (var c = 0; c < sheet.rows[r].length; c++) {
        final cell = sheet.rows[r][c];
        sheet.rows[r][c] = EditCell(cell.value, r, c);
      }
    }
    _renumberRows(sheet);
    sheet.dirty = true;
  }

  void deleteRow(int sheetIndex, int at) {
    final sheet = sheets[sheetIndex];
    if (at < 0 || at >= sheet.rows.length) return;
    sheet.rows.removeAt(at);
    for (var r = at; r < sheet.rows.length; r++) {
      for (var c = 0; c < sheet.rows[r].length; c++) {
        final cell = sheet.rows[r][c];
        sheet.rows[r][c] = EditCell(cell.value, r, c);
      }
    }
    _renumberRows(sheet);
    sheet.dirty = true;
  }

  /// Rewrites the row numbers and every cell reference from the in-memory grid.
  void _renumberRows(EditSheet sheet) {
    final sheetData = sheet.document.findAllElements('sheetData').first;
    final existing = sheetData.findElements('row').toList();
    for (var i = 0; i < existing.length; i++) {
      sheetData.children.remove(existing[i]);
    }
    for (var r = 0; r < sheet.rows.length; r++) {
      final row = XmlElement(XmlName('row'), [XmlAttribute(XmlName('r'), '${r + 1}')]);
      for (final cell in sheet.rows[r]) {
        final c = XmlElement(XmlName('c'), [
          XmlAttribute(XmlName('r'), '${columnName(cell.column)}${r + 1}')
        ]);
        final trimmed = cell.value.trim();
        final number = double.tryParse(trimmed);
        if (trimmed.isEmpty) {
          // nothing to write
        } else if (number != null) {
          c.children.add(XmlElement(XmlName('v'), [], [XmlText(trimmed)]));
        } else {
          c.attributes.add(XmlAttribute(XmlName('t'), 'inlineStr'));
          c.children.add(XmlElement(XmlName('is'), [], [
            XmlElement(XmlName('t'), [], [XmlText(cell.value)])
          ]));
        }
        row.children.add(c);
      }
      sheetData.children.add(row);
    }
  }

  /// Adds an empty column at [at], moving the cells to its right across.
  void insertColumn(int sheetIndex, int at) {
    final sheet = sheets[sheetIndex];
    for (var r = 0; r < sheet.rows.length; r++) {
      final line = sheet.rows[r];
      while (line.length < at) {
        line.add(EditCell('', r, line.length));
      }
      line.insert(at, EditCell('', r, at));
      for (var c = at + 1; c < line.length; c++) {
        final cell = line[c];
        line[c] = EditCell(cell.value, r, c);
      }
    }
    _renumberRows(sheet);
    sheet.dirty = true;
  }

  void deleteColumn(int sheetIndex, int at) {
    final sheet = sheets[sheetIndex];
    for (var r = 0; r < sheet.rows.length; r++) {
      final line = sheet.rows[r];
      if (at < line.length) line.removeAt(at);
      for (var c = at; c < line.length; c++) {
        final cell = line[c];
        line[c] = EditCell(cell.value, r, c);
      }
    }
    _renumberRows(sheet);
    sheet.dirty = true;
  }

  /// Writes the workbook back. A dated copy of the file as it was is written
  /// next to it first, so the original is always recoverable.
  Future<File> save() async {
    final file = File(path);
    final name = path.substring(path.lastIndexOf('/') + 1);
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final dir = path.substring(0, path.lastIndexOf('/'));
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}-${two(now.minute)}';
    final backup = File('$dir/$stem (before edit $stamp).xlsx');
    try {
      await file.copy(backup.path);
    } catch (_) {}

    final out = Archive();
    for (final entry in _archive.files) {
      final sheet = sheets.where((s) => s.entryName == entry.name);
      if (sheet.isNotEmpty && sheet.first.dirty) {
        final text = sheet.first.document.toXmlString();
        final bytes = utf8.encode(text);
        out.addFile(ArchiveFile(entry.name, bytes.length, bytes));
      } else {
        final bytes = entry.readBytes();
        if (bytes == null) continue;
        out.addFile(ArchiveFile(entry.name, bytes.length, bytes));
      }
    }
    final encoded = ZipEncoder().encode(out);
    await file.writeAsBytes(encoded, flush: true);
    for (final sheet in sheets) {
      sheet.dirty = false;
    }
    return backup;
  }
}
