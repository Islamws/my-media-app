import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xml/xml.dart';
import 'library.dart' show baseName;

/// Native helpers in MainActivity.kt (see tools/patch_android.py).
const _native = MethodChannel('allinone/convert');

/// Converted images are saved under here, one folder per file.
const convertedRoot = '/storage/emulated/0/AllInOne/Converted';

enum ImageFormat { jpg, png }

class ConvertOptions {
  final int dpi; // 150 normal, 220 high, 300 very high
  final ImageFormat format;
  const ConvertOptions({this.dpi = 220, this.format = ImageFormat.jpg});
  String get ext => format == ImageFormat.jpg ? 'jpg' : 'png';
}

/// Which files the converter understands.
enum SourceType { pdf, word, sheet }

SourceType? sourceTypeOf(String path) {
  final n = path.toLowerCase();
  if (n.endsWith('.pdf')) return SourceType.pdf;
  if (n.endsWith('.docx')) return SourceType.word;
  if (n.endsWith('.xlsx') || n.endsWith('.csv')) return SourceType.sheet;
  return null;
}

/// Old Office formats we can't read (only the newer .docx / .xlsx).
bool isOldOffice(String path) {
  final n = path.toLowerCase();
  return n.endsWith('.doc') || n.endsWith('.xls');
}

class ConvertException implements Exception {
  final String message;
  ConvertException(this.message);
  @override
  String toString() => message;
}

String _stem(String path) {
  final n = baseName(path);
  final i = n.lastIndexOf('.');
  return i > 0 ? n.substring(0, i) : n;
}

/// A fresh output folder: Converted/<name>, or "<name> (2)" if taken.
Future<Directory> _outDir(String src) async {
  final stem = _stem(src).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  var dir = Directory('$convertedRoot/$stem');
  var n = 2;
  while (await dir.exists()) {
    dir = Directory('$convertedRoot/$stem ($n)');
    n++;
  }
  await dir.create(recursive: true);
  return dir;
}

/// Converts [path] to images. [onProgress] gets (done, total) pages.
/// Returns the saved image paths, in page order.
Future<List<String>> convertToImages(
  String path,
  ConvertOptions opts, {
  void Function(int done, int total)? onProgress,
}) async {
  final type = sourceTypeOf(path);
  if (type == null) {
    throw ConvertException(isOldOffice(path)
        ? 'Old .doc / .xls files are not supported. Open the file in Word or '
            'Excel and save it as .docx / .xlsx (or PDF), then convert that.'
        : 'This file type can\'t be converted.');
  }
  final dir = await _outDir(path);
  try {
    final out = switch (type) {
      SourceType.pdf => await _pdf(path, dir.path, opts, onProgress),
      SourceType.word => await _paint(await _DocxLayout.load(path, opts.dpi), dir.path, opts, onProgress),
      SourceType.sheet => await _paint(await _SheetLayout.load(path, opts.dpi), dir.path, opts, onProgress),
    };
    if (out.isEmpty) throw ConvertException('The file has no pages to convert.');
    // Let the phone's gallery see the new images.
    _native.invokeMethod('mediaScan', {'paths': out}).catchError((_) => null);
    return out;
  } catch (e) {
    // Don't leave an empty or half-filled folder behind.
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
    if (e is ConvertException) rethrow;
    if (e is PlatformException) throw ConvertException(e.message ?? e.code);
    throw ConvertException("Couldn't read this file. It may be damaged or protected.");
  }
}

String _pageName(String dir, int i, int total, String ext, [String prefix = 'page']) {
  final digits = total.toString().length.clamp(2, 6);
  return '$dir/${prefix}_${(i + 1).toString().padLeft(digits, '0')}.$ext';
}

// ---------------------------------------------------------------- PDF

Future<List<String>> _pdf(String path, String dir, ConvertOptions o,
    void Function(int, int)? onProgress) async {
  final count = await _native.invokeMethod<int>('pdfOpen', {'path': path}) ?? 0;
  final out = <String>[];
  try {
    for (var i = 0; i < count; i++) {
      final file = _pageName(dir, i, count, o.ext);
      await _native.invokeMethod('pdfRender', {
        'index': i,
        'dpi': o.dpi,
        'out': file,
        'jpg': o.format == ImageFormat.jpg,
      });
      out.add(file);
      onProgress?.call(i + 1, count);
    }
  } finally {
    await _native.invokeMethod('pdfClose').catchError((_) => null);
  }
  return out;
}

// ---------------------------------------------------------------- painting

/// Something that has been laid out into pages and can paint each one.
abstract class _Pages {
  int get count;
  String nameFor(int i, String dir, String ext);
  Size sizeOf(int i);
  void paint(int i, Canvas c);
}

Future<List<String>> _paint(_Pages pages, String dir, ConvertOptions o,
    void Function(int, int)? onProgress) async {
  final out = <String>[];
  for (var i = 0; i < pages.count; i++) {
    final size = pages.sizeOf(i);
    final w = size.width.ceil(), h = size.height.ceil();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = Colors.white);
    pages.paint(i, canvas);
    final img = await rec.endRecording().toImage(w, h);
    final file = pages.nameFor(i, dir, o.ext);
    if (o.format == ImageFormat.png) {
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(png!.buffer.asUint8List());
    } else {
      final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      await _native.invokeMethod('encodeJpg', {
        'rgba': rgba!.buffer.asUint8List(),
        'width': w,
        'height': h,
        'out': file,
      });
    }
    img.dispose();
    out.add(file);
    onProgress?.call(i + 1, pages.count);
  }
  return out;
}

final _rtlChar = RegExp(r'[֐-ࣿיִ-﷿ﹰ-﻿]');
final _ltrChar = RegExp(r'[A-Za-zÀ-ɏЀ-ӿ]');

/// Direction from the first letter that has one (Arabic → right-to-left).
TextDirection _dirOf(String text) {
  for (final ch in text.characters) {
    if (_rtlChar.hasMatch(ch)) return TextDirection.rtl;
    if (_ltrChar.hasMatch(ch)) return TextDirection.ltr;
  }
  return TextDirection.ltr;
}

// ---------------------------------------------------------------- XML helpers

String? _attr(XmlElement e, String local) {
  for (final a in e.attributes) {
    if (a.name.local == local) return a.value;
  }
  return null;
}

XmlElement? _child(XmlElement? e, String local) {
  if (e == null) return null;
  for (final c in e.childElements) {
    if (c.name.local == local) return c;
  }
  return null;
}

Iterable<XmlElement> _children(XmlElement? e, String local) =>
    e == null ? const [] : e.childElements.where((c) => c.name.local == local);

Iterable<XmlElement> _descendants(XmlElement e, String local) =>
    e.descendantElements.where((c) => c.name.local == local);

bool _on(XmlElement? e) {
  if (e == null) return false;
  final v = _attr(e, 'val');
  return v == null || !(v == '0' || v == 'false' || v == 'none');
}

Color? _hexColor(String? v) {
  if (v == null || v == 'auto' || v.isEmpty) return null;
  final hex = v.length == 8 ? v.substring(2) : v; // AARRGGBB → RRGGBB
  final n = int.tryParse(hex, radix: 16);
  return n == null || hex.length != 6 ? null : Color(0xFF000000 | n);
}

// ---------------------------------------------------------------- Word

/// One thing on a page: knows its height and how to paint itself.
abstract class _Block {
  double get height;
  void paint(Canvas c, Offset at);
}

class _TextBlock extends _Block {
  final TextPainter tp;
  final double before, after, left;
  _TextBlock(this.tp, this.before, this.after, this.left);
  @override
  double get height => before + tp.height + after;
  @override
  void paint(Canvas c, Offset at) => tp.paint(c, at.translate(left, before));
}

class _ImageBlock extends _Block {
  final ui.Image img;
  final double w, h, x;
  _ImageBlock(this.img, this.w, this.h, this.x);
  @override
  double get height => h + 8;
  @override
  void paint(Canvas c, Offset at) {
    c.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(at.dx + x, at.dy + 4, w, h), Paint()..filterQuality = FilterQuality.high);
  }
}

class _Cell {
  final double x, w;
  final List<_Block> blocks;
  final Color? fill;
  _Cell(this.x, this.w, this.blocks, this.fill);
  double get contentHeight => blocks.fold(0.0, (h, b) => h + b.height);
}

class _RowBlock extends _Block {
  final List<_Cell> cells;
  final double pad;
  final Paint line;
  _RowBlock(this.cells, this.pad, this.line);
  @override
  late final double height =
      cells.fold(0.0, (m, c) => math.max(m, c.contentHeight)) + pad * 2;
  @override
  void paint(Canvas c, Offset at) {
    for (final cell in cells) {
      final r = Rect.fromLTWH(at.dx + cell.x, at.dy, cell.w, height);
      if (cell.fill != null) c.drawRect(r, Paint()..color = cell.fill!);
      c.drawRect(r, line);
      var y = at.dy + pad;
      for (final b in cell.blocks) {
        b.paint(c, Offset(at.dx + cell.x + pad, y));
        y += b.height;
      }
    }
  }
}

class _PageBreak extends _Block {
  @override
  double get height => 0;
  @override
  void paint(Canvas c, Offset at) {}
}

/// A .docx laid out onto A4 pages: text with bold/italic/underline/size/
/// colour, alignment, right-to-left, bullets, tables and pictures.
class _DocxLayout implements _Pages {
  final double pageW, pageH, margin;
  final List<List<(_Block, double)>> _pages = [];

  _DocxLayout(this.pageW, this.pageH, this.margin);

  @override
  int get count => _pages.length;
  @override
  Size sizeOf(int i) => Size(pageW, pageH);
  @override
  String nameFor(int i, String dir, String ext) => _pageName(dir, i, count, ext);

  @override
  void paint(int i, Canvas c) {
    c.save();
    c.clipRect(Rect.fromLTRB(0, margin, pageW, pageH - margin));
    for (final (b, y) in _pages[i]) {
      b.paint(c, Offset(margin, y));
    }
    c.restore();
  }

  static Future<_DocxLayout> load(String path, int dpi) async {
    final zip = ZipDecoder().decodeBytes(await File(path).readAsBytes());
    final doc = _xmlUtf8(zip, 'word/document.xml');
    if (doc == null) throw ConvertException('This is not a valid Word (.docx) file.');
    final px = dpi / 72.0; // points → pixels
    // A4 unless the document says otherwise.
    var pageW = 595.0 * px, pageH = 842.0 * px, margin = 72.0 * px;
    final sect = _descendants(doc, 'sectPr').lastOrNull;
    final pgSz = _child(sect, 'pgSz');
    final pgMar = _child(sect, 'pgMar');
    double? twips(XmlElement? e, String a) {
      final v = e == null ? null : double.tryParse(_attr(e, a) ?? '');
      return v == null ? null : v / 20 * px;
    }

    pageW = twips(pgSz, 'w') ?? pageW;
    pageH = twips(pgSz, 'h') ?? pageH;
    margin = math.min(twips(pgMar, 'left') ?? margin, pageW / 4);

    final layout = _DocxLayout(pageW, pageH, margin);
    final b = _DocxBuilder(zip, px, pageW - margin * 2);
    await b.loadDefaults();
    final body = _child(doc, 'body');
    final blocks = <_Block>[];
    for (final e in body?.childElements ?? const <XmlElement>[]) {
      blocks.addAll(await b.blockFor(e, pageW - margin * 2));
    }
    layout._paginate(blocks);
    return layout;
  }

  void _paginate(List<_Block> blocks) {
    final top = margin, bottom = pageH - margin, content = bottom - top;
    var page = <(_Block, double)>[];
    var y = top;
    void newPage() {
      _pages.add(page);
      page = [];
      y = top;
    }

    for (final b in blocks) {
      if (b is _PageBreak) {
        if (page.isNotEmpty) newPage();
        continue;
      }
      final h = b.height;
      if (y + h > bottom && y > top) newPage();
      var at = y;
      page.add((b, at));
      // Taller than a page: continue it on the next pages.
      while (at + h > bottom) {
        newPage();
        at -= content;
        page.add((b, at));
      }
      y = at + h;
    }
    if (page.isNotEmpty || _pages.isEmpty) _pages.add(page);
  }
}

XmlElement? _xmlUtf8(Archive zip, String name) {
  final f = zip.findFile(name);
  if (f == null) return null;
  return XmlDocument.parse(const Utf8Codec().decode(f.content, allowMalformed: true)).rootElement;
}

class _DocxBuilder {
  final Archive zip;
  final double px; // pixels per point
  final double width;
  late final Map<String, String> rels = _relsUtf8(zip, 'word/_rels/document.xml.rels', 'word');
  final Map<String, ui.Image?> _images = {};
  double baseSize = 11;
  final Map<String, (double?, bool)> styles = {}; // styleId → (size pt, bold)
  final Set<String> listStyles = {}; // styles that are bulleted/numbered lists

  _DocxBuilder(this.zip, this.px, this.width);

  Future<void> loadDefaults() async {
    final st = _xmlUtf8(zip, 'word/styles.xml');
    if (st == null) return;
    final def = _descendants(st, 'rPrDefault').firstOrNull;
    final sz = def == null ? null : _descendants(def, 'sz').firstOrNull;
    final v = sz == null ? null : double.tryParse(_attr(sz, 'val') ?? '');
    if (v != null) baseSize = v / 2;
    for (final s in _children(st, 'style')) {
      final id = _attr(s, 'styleId');
      if (id == null) continue;
      final rpr = _child(s, 'rPr');
      final ssz = double.tryParse(_attr(_child(rpr, 'sz') ?? XmlElement(XmlName('x')), 'val') ?? '');
      styles[id] = (ssz == null ? null : ssz / 2, _on(_child(rpr, 'b')));
      if (_child(_child(s, 'pPr'), 'numPr') != null || id.toLowerCase().startsWith('list')) {
        listStyles.add(id);
      }
    }
  }

  Future<List<_Block>> blockFor(XmlElement e, double w) async {
    switch (e.name.local) {
      case 'p':
        return _paragraph(e, w);
      case 'tbl':
        return _table(e, w);
      case 'sdt': // content control: look inside
        final out = <_Block>[];
        for (final c in _child(e, 'sdtContent')?.childElements ?? const <XmlElement>[]) {
          out.addAll(await blockFor(c, w));
        }
        return out;
      default:
        return const [];
    }
  }

  Future<List<_Block>> _paragraph(XmlElement p, double w) async {
    final ppr = _child(p, 'pPr');
    final styleId = _attr(_child(ppr, 'pStyle') ?? XmlElement(XmlName('x')), 'val') ?? '';
    final style = styles[styleId];
    var size = style?.$1 ?? baseSize;
    var bold = style?.$2 ?? false;
    final heading = RegExp(r'heading\s*(\d)', caseSensitive: false).firstMatch(styleId);
    if (style?.$1 == null && heading != null) {
      size = const [20.0, 16.0, 14.0, 13.0, 12.0, 12.0][(int.parse(heading.group(1)!) - 1).clamp(0, 5)];
      bold = true;
    } else if (style?.$1 == null && styleId.toLowerCase() == 'title') {
      size = 26;
    }
    final spans = <InlineSpan>[];
    final pictures = <_ImageBlock>[];
    var pageBreak = false;
    final plain = StringBuffer();

    if (_child(ppr, 'numPr') != null || listStyles.contains(styleId)) {
      spans.add(TextSpan(text: '•  ', style: TextStyle(fontSize: size * px, color: Colors.black)));
    }

    Future<void> walk(XmlElement node) async {
      for (final c in node.childElements) {
        switch (c.name.local) {
          case 'pPr':
          case 'rPr':
            break;
          case 'r':
            final rpr = _child(c, 'rPr');
            final sz = double.tryParse(_attr(_child(rpr, 'sz') ?? XmlElement(XmlName('x')), 'val') ?? '');
            final style = TextStyle(
              fontSize: (sz == null ? size : sz / 2) * px,
              fontWeight: (_child(rpr, 'b') != null ? _on(_child(rpr, 'b')) : bold)
                  ? FontWeight.bold
                  : FontWeight.normal,
              fontStyle: _on(_child(rpr, 'i')) ? FontStyle.italic : FontStyle.normal,
              decoration: _on(_child(rpr, 'u')) ? TextDecoration.underline : null,
              color: _hexColor(_attr(_child(rpr, 'color') ?? XmlElement(XmlName('x')), 'val')) ??
                  Colors.black,
              height: 1.25,
            );
            final text = StringBuffer();
            for (final t in c.childElements) {
              switch (t.name.local) {
                case 't':
                  text.write(t.innerText);
                case 'tab':
                  text.write('    ');
                case 'br':
                case 'cr':
                  if (_attr(t, 'type') == 'page') {
                    pageBreak = true;
                  } else {
                    text.write('\n');
                  }
                case 'drawing':
                case 'pict':
                  final img = await _picture(t, w);
                  if (img != null) pictures.add(img);
              }
            }
            if (text.isNotEmpty) {
              spans.add(TextSpan(text: text.toString(), style: style));
              plain.write(text);
            }
          default: // hyperlinks, smart tags, insertions... hold runs
            await walk(c);
        }
      }
    }

    await walk(p);

    final out = <_Block>[];
    if (pageBreak && spans.isEmpty) return [_PageBreak()];
    double sp(String a, double def) {
      final s = _child(ppr, 'spacing');
      final v = s == null ? null : double.tryParse(_attr(s, a) ?? '');
      return (v == null ? def : v / 20) * px;
    }

    final rtl = _child(ppr, 'bidi') != null ? TextDirection.rtl : _dirOf(plain.toString());
    final jc = _attr(_child(ppr, 'jc') ?? XmlElement(XmlName('x')), 'val');
    final align = switch (jc) {
      'center' => TextAlign.center,
      'both' || 'distribute' => TextAlign.justify,
      'right' || 'end' => TextAlign.end,
      _ => TextAlign.start,
    };
    final ind = _child(ppr, 'ind');
    final indent = math.min(
        (double.tryParse(_attr(ind ?? XmlElement(XmlName('x')), rtl == TextDirection.rtl ? 'right' : 'left') ??
                    _attr(ind ?? XmlElement(XmlName('x')), 'start') ??
                    '') ??
                0) /
            20 *
            px,
        w / 2);
    if (spans.isEmpty) {
      // Empty paragraph = a blank line.
      final tp = TextPainter(
        text: TextSpan(text: ' ', style: TextStyle(fontSize: size * px, height: 1.25)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w);
      out.add(_TextBlock(tp, 0, sp('after', 0), 0));
    } else {
      final tp = TextPainter(
        text: TextSpan(children: spans),
        textDirection: rtl,
        textAlign: align,
      )..layout(minWidth: w - indent, maxWidth: w - indent);
      out.add(_TextBlock(tp, sp('before', 0), sp('after', 6),
          rtl == TextDirection.rtl ? 0 : indent));
    }
    out.addAll(pictures);
    if (pageBreak) out.add(_PageBreak());
    return out;
  }

  Future<_ImageBlock?> _picture(XmlElement drawing, double maxW) async {
    final blip = _descendants(drawing, 'blip').firstOrNull ??
        _descendants(drawing, 'imagedata').firstOrNull;
    if (blip == null) return null;
    final id = _attr(blip, 'embed') ?? _attr(blip, 'id');
    final target = id == null ? null : rels[id];
    if (target == null) return null;
    final img = _images.containsKey(target) ? _images[target] : await _decode(target);
    _images[target] = img;
    if (img == null) return null;
    // Size from the document (EMU, 914400 per inch = 12700 per point).
    final ext = _descendants(drawing, 'extent').firstOrNull;
    var w = double.tryParse(_attr(ext ?? XmlElement(XmlName('x')), 'cx') ?? '') ?? 0;
    var h = double.tryParse(_attr(ext ?? XmlElement(XmlName('x')), 'cy') ?? '') ?? 0;
    if (w > 0 && h > 0) {
      w = w / 12700 * px;
      h = h / 12700 * px;
    } else {
      w = img.width.toDouble();
      h = img.height.toDouble();
    }
    if (w > maxW) {
      h = h * maxW / w;
      w = maxW;
    }
    return _ImageBlock(img, w, h, (maxW - w) / 2);
  }

  Future<ui.Image?> _decode(String target) async {
    final f = zip.findFile(target);
    if (f == null) return null;
    try {
      final codec = await ui.instantiateImageCodec(f.content);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null; // e.g. EMF/WMF pictures
    }
  }

  Future<List<_Block>> _table(XmlElement tbl, double w) async {
    // Column widths from the grid, scaled to fit the page.
    final grid = [
      for (final g in _children(_child(tbl, 'tblGrid'), 'gridCol'))
        double.tryParse(_attr(g, 'w') ?? '') ?? 0,
    ];
    final rows = _children(tbl, 'tr').toList();
    final maxCells = rows.fold(0, (m, r) => math.max(m, _children(r, 'tc').length));
    if (grid.isEmpty || grid.every((g) => g <= 0)) {
      grid
        ..clear()
        ..addAll(List.filled(math.max(maxCells, 1), 1.0));
    }
    final total = grid.fold(0.0, (a, b) => a + (b > 0 ? b : 0));
    final cols = [for (final g in grid) (g > 0 ? g : 0) / total * w];
    final rtl = _child(_child(tbl, 'tblPr'), 'bidiVisual') != null;
    final pad = 4 * px;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, 0.75 * px)
      ..color = const Color(0xFF555555);
    final out = <_Block>[];
    for (final r in rows) {
      final cells = <_Cell>[];
      var col = 0;
      for (final tc in _children(r, 'tc')) {
        final tcPr = _child(tc, 'tcPr');
        final span = int.tryParse(_attr(_child(tcPr, 'gridSpan') ?? XmlElement(XmlName('x')), 'val') ?? '') ?? 1;
        if (col >= cols.length) break;
        final end = math.min(col + span, cols.length);
        final x0 = cols.sublist(0, col).fold(0.0, (a, b) => a + b);
        final cw = cols.sublist(col, end).fold(0.0, (a, b) => a + b);
        final x = rtl ? w - x0 - cw : x0;
        final blocks = <_Block>[];
        for (final c in tc.childElements) {
          blocks.addAll(await blockFor(c, math.max(cw - pad * 2, 10)));
        }
        final shd = _child(tcPr, 'shd');
        cells.add(_Cell(x, cw, blocks.whereType<_TextBlock>().cast<_Block>().toList()
          ..addAll(blocks.whereType<_ImageBlock>()), _hexColor(_attr(shd ?? XmlElement(XmlName('x')), 'fill'))));
        col = end;
      }
      out.add(_RowBlock(cells, pad, line));
    }
    return out;
  }
}

Map<String, String> _relsUtf8(Archive zip, String relsPath, String baseDir) {
  final root = _xmlUtf8(zip, relsPath);
  if (root == null) return {};
  final out = <String, String>{};
  for (final r in _children(root, 'Relationship')) {
    final id = _attr(r, 'Id');
    var target = _attr(r, 'Target');
    if (id == null || target == null) continue;
    if (target.startsWith('/')) {
      target = target.substring(1);
    } else {
      final parts = [...baseDir.split('/').where((s) => s.isNotEmpty)];
      for (final p in target.split('/')) {
        if (p == '..') {
          if (parts.isNotEmpty) parts.removeLast();
        } else if (p != '.') {
          parts.add(p);
        }
      }
      target = parts.join('/');
    }
    out[id] = target;
  }
  return out;
}

// ---------------------------------------------------------------- Excel / CSV

class _SheetCell {
  final String text;
  final bool bold;
  final Color? fill, color;
  final bool number;
  int span = 1; // merged across this many columns
  bool hidden = false; // covered by a merge
  _SheetCell(this.text, {this.bold = false, this.fill, this.color, this.number = false});
}

class _Sheet {
  final String name;
  final List<List<_SheetCell?>> rows;
  final List<double> colChars; // Excel column widths, in characters
  _Sheet(this.name, this.rows, this.colChars);
}

/// Excel sheets (or a CSV) drawn as tables, split into pages of rows.
class _SheetLayout implements _Pages {
  final double px; // pixels per point
  final List<(_Sheet, int, int, List<double>, List<double>)> _pages = []; // sheet, firstRow, endRow, colWidths, rowHeights
  final bool _many;
  _SheetLayout(this.px, this._many);

  late final double margin = 24 * px;
  late final double fontSize = 11 * px;
  late final double pad = 3 * px;

  @override
  int get count => _pages.length;

  @override
  String nameFor(int i, String dir, String ext) {
    final sheet = _pages[i].$1;
    final ofSheet = _pages.where((p) => p.$1 == sheet).toList();
    final k = ofSheet.indexOf(_pages[i]);
    final safe = sheet.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return _many || ofSheet.length > 1
        ? _pageName(dir, k, ofSheet.length, ext, _many ? safe : 'page')
        : '$dir/$safe.$ext';
  }

  @override
  Size sizeOf(int i) {
    final (_, a, b, cols, rows) = _pages[i];
    final w = cols.fold(0.0, (s, c) => s + c) + margin * 2;
    final h = rows.sublist(a, b).fold(0.0, (s, r) => s + r) + margin * 2;
    return Size(w, h);
  }

  TextPainter _tp(_SheetCell c, double maxW) {
    final dir = _dirOf(c.text);
    return TextPainter(
      text: TextSpan(
        text: c.text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: c.bold ? FontWeight.bold : FontWeight.normal,
          color: c.color ?? Colors.black,
          height: 1.2,
        ),
      ),
      textDirection: dir,
      textAlign: c.number ? TextAlign.right : TextAlign.start,
      maxLines: 8,
      ellipsis: '…',
    )..layout(minWidth: math.max(maxW, 0), maxWidth: math.max(maxW, 0));
  }

  @override
  void paint(int i, Canvas c) {
    final (sheet, a, b, cols, rows) = _pages[i];
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, 0.5 * px)
      ..color = const Color(0xFFBDBDBD);
    var y = margin;
    for (var r = a; r < b; r++) {
      var x = margin;
      final row = sheet.rows[r];
      for (var col = 0; col < cols.length; col++) {
        final cell = col < row.length ? row[col] : null;
        if (cell != null && cell.hidden) {
          x += cols[col];
          continue;
        }
        final span = cell?.span ?? 1;
        final w = cols.sublist(col, math.min(col + span, cols.length)).fold(0.0, (s, v) => s + v);
        final rect = Rect.fromLTWH(x, y, w, rows[r]);
        if (cell?.fill != null) c.drawRect(rect, Paint()..color = cell!.fill!);
        c.drawRect(rect, grid);
        if (cell != null && cell.text.isNotEmpty) {
          c.save();
          c.clipRect(rect);
          _tp(cell, w - pad * 2).paint(c, Offset(x + pad, y + pad));
          c.restore();
        }
        x += cols[col];
      }
      y += rows[r];
    }
  }

  void _add(_Sheet s) {
    if (s.rows.isEmpty) return;
    final nCols = s.rows.fold(0, (m, r) => math.max(m, r.length));
    if (nCols == 0) return;
    // Excel: about 7 px per character + 5 px, at 96 dpi (1 px = 0.75 pt).
    final cols = [
      for (var i = 0; i < nCols; i++)
        () {
          final chars = i < s.colChars.length ? s.colChars[i] : 8.43;
          return chars <= 0 ? 0.0 : math.max((chars * 7.6 + 5) * 0.75 * px, 12 * px);
        }(),
    ];
    // Row heights: tallest wrapped cell in the row.
    final heights = <double>[];
    for (final row in s.rows) {
      var h = fontSize * 1.2 + pad * 2;
      for (var c = 0; c < row.length && c < nCols; c++) {
        final cell = row[c];
        if (cell == null || cell.hidden || cell.text.isEmpty) continue;
        final w = cols.sublist(c, math.min(c + cell.span, nCols)).fold(0.0, (s, v) => s + v);
        h = math.max(h, _tp(cell, w - pad * 2).height + pad * 2);
      }
      heights.add(h);
    }
    // Pages about as tall as an A4 page is long compared to its width.
    final width = cols.fold(0.0, (s, c) => s + c);
    final maxH = math.max(width * 1.414, 842 * px);
    var start = 0;
    var h = 0.0;
    for (var r = 0; r < heights.length; r++) {
      if (h + heights[r] > maxH && r > start) {
        _pages.add((s, start, r, cols, heights));
        start = r;
        h = 0;
      }
      h += heights[r];
    }
    _pages.add((s, start, heights.length, cols, heights));
  }

  static Future<_SheetLayout> load(String path, int dpi) async {
    final px = dpi / 72.0;
    final sheets = path.toLowerCase().endsWith('.csv')
        ? [_csv(await File(path).readAsString())]
        : _xlsx(await File(path).readAsBytes());
    final nonEmpty = sheets.where((s) => s.rows.any((r) => r.any((c) => c != null && c.text.isNotEmpty))).toList();
    final layout = _SheetLayout(px, nonEmpty.length > 1);
    for (final s in nonEmpty) {
      layout._add(s);
    }
    return layout;
  }
}

_Sheet _csv(String text) {
  final rows = <List<_SheetCell?>>[];
  var row = <_SheetCell?>[];
  final field = StringBuffer();
  var quoted = false;
  // Pick the separator the file uses most on its first line.
  final first = text.split('\n').first;
  final sep = [',', ';', '\t'].reduce((a, b) => a.allMatches(first).length >= b.allMatches(first).length ? a : b);
  void endField() {
    final t = field.toString();
    row.add(_SheetCell(t, number: double.tryParse(t.trim()) != null));
    field.clear();
  }

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == sep) {
      endField();
    } else if (ch == '\n') {
      endField();
      rows.add(row);
      row = [];
    } else if (ch != '\r') {
      field.write(ch);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    endField();
    rows.add(row);
  }
  // Column widths from the longest text, like "auto fit".
  final n = rows.fold(0, (m, r) => math.max(m, r.length));
  final widths = List.filled(n, 8.43);
  for (final r in rows) {
    for (var i = 0; i < r.length; i++) {
      widths[i] = math.min(math.max(widths[i], (r[i]?.text.length ?? 0) * 1.1 + 1), 60);
    }
  }
  return _Sheet('Sheet', rows, widths);
}

/// Column letters → 0-based index ("A" → 0, "AB" → 27).
int _colIndex(String ref) {
  var n = 0;
  for (final ch in ref.codeUnits) {
    if (ch < 65 || ch > 90) break;
    n = n * 26 + (ch - 64);
  }
  return n - 1;
}

int _rowIndex(String ref) => (int.tryParse(ref.replaceAll(RegExp('[A-Z]'), '')) ?? 1) - 1;

List<_Sheet> _xlsx(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final wb = _xmlUtf8(zip, 'xl/workbook.xml');
  if (wb == null) throw ConvertException('This is not a valid Excel (.xlsx) file.');
  final rels = _relsUtf8(zip, 'xl/_rels/workbook.xml.rels', 'xl');

  // Shared strings.
  final strings = <String>[];
  final ss = _xmlUtf8(zip, 'xl/sharedStrings.xml');
  for (final si in _children(ss, 'si')) {
    strings.add(_descendants(si, 't').map((t) => t.innerText).join());
  }

  // Styles: number formats, bold, fill, font colour per cell style index.
  final st = _xmlUtf8(zip, 'xl/styles.xml');
  final fmtCodes = <int, String>{
    for (final f in _children(_child(st, 'numFmts'), 'numFmt'))
      int.tryParse(_attr(f, 'numFmtId') ?? '') ?? -1: _attr(f, 'formatCode') ?? '',
  };
  final fonts = [
    for (final f in _children(_child(st, 'fonts'), 'font'))
      (_on(_child(f, 'b')), _hexColor(_attr(_child(f, 'color') ?? XmlElement(XmlName('x')), 'rgb'))),
  ];
  final fills = [
    for (final f in _children(_child(st, 'fills'), 'fill'))
      () {
        final p = _child(f, 'patternFill');
        if (p == null || _attr(p, 'patternType') == 'none') return null;
        return _hexColor(_attr(_child(p, 'fgColor') ?? XmlElement(XmlName('x')), 'rgb'));
      }(),
  ];
  final xfs = [
    for (final x in _children(_child(st, 'cellXfs'), 'xf'))
      (
        int.tryParse(_attr(x, 'numFmtId') ?? '') ?? 0,
        int.tryParse(_attr(x, 'fontId') ?? '') ?? 0,
        int.tryParse(_attr(x, 'fillId') ?? '') ?? 0,
      ),
  ];

  String showNumber(String raw, int style) {
    final v = double.tryParse(raw);
    if (v == null) return raw;
    final fmtId = style < xfs.length ? xfs[style].$1 : 0;
    final code = (fmtCodes[fmtId] ?? '').toLowerCase().replaceAll(RegExp(r'"[^"]*"|\[[^\]]*\]'), '');
    final isDate = (fmtId >= 14 && fmtId <= 22) ||
        (code.contains(RegExp('[dy]')) || (code.contains('m') && code.contains(RegExp('[dhs]'))));
    if (isDate && v > 0 && v < 2958466) {
      final d = DateTime.utc(1899, 12, 30).add(Duration(milliseconds: (v * 86400000).round()));
      String two(int n) => n.toString().padLeft(2, '0');
      final date = '${d.year}-${two(d.month)}-${two(d.day)}';
      final hasTime = v % 1 != 0 && (code.contains('h') || fmtId >= 18);
      if (v < 1 && hasTime) return '${two(d.hour)}:${two(d.minute)}';
      return hasTime ? '$date ${two(d.hour)}:${two(d.minute)}' : date;
    }
    if (fmtId == 9 || fmtId == 10 || code.contains('%')) {
      final decimals = fmtId == 10 ? 2 : RegExp(r'0\.(0+)%').firstMatch(code)?.group(1)?.length ?? 0;
      return '${(v * 100).toStringAsFixed(decimals)}%';
    }
    var decimals = RegExp(r'0\.(0+)').firstMatch(code)?.group(1)?.length;
    if (fmtId == 2 || fmtId == 4) decimals = 2;
    var s = decimals != null
        ? v.toStringAsFixed(decimals)
        : (v == v.roundToDouble() && v.abs() < 1e15
            ? v.toInt().toString()
            : double.parse(v.toStringAsPrecision(10)).toString());
    if (fmtId == 3 || fmtId == 4 || code.contains('#,##')) {
      final neg = s.startsWith('-');
      final parts = s.replaceFirst('-', '').split('.');
      final int = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
      s = '${neg ? '-' : ''}$int${parts.length > 1 ? '.${parts[1]}' : ''}';
    }
    return s;
  }

  final out = <_Sheet>[];
  for (final sh in _children(_child(wb, 'sheets'), 'sheet')) {
    if (_attr(sh, 'state') == 'hidden' || _attr(sh, 'state') == 'veryHidden') continue;
    final target = rels[_attr(sh, 'id') ?? ''];
    final ws = target == null ? null : _xmlUtf8(zip, target);
    if (ws == null) continue;
    final grid = <int, Map<int, _SheetCell>>{};
    var maxRow = -1, maxCol = -1;
    for (final row in _children(_child(ws, 'sheetData'), 'row')) {
      if (_attr(row, 'hidden') == '1') continue;
      var autoCol = 0;
      for (final c in _children(row, 'c')) {
        final ref = _attr(c, 'r');
        final r = ref != null ? _rowIndex(ref) : (int.tryParse(_attr(row, 'r') ?? '') ?? 1) - 1;
        final col = ref != null ? _colIndex(ref) : autoCol;
        autoCol = col + 1;
        final t = _attr(c, 't');
        final style = int.tryParse(_attr(c, 's') ?? '') ?? 0;
        final v = _child(c, 'v')?.innerText;
        String text;
        var number = false;
        switch (t) {
          case 's':
            text = strings.elementAtOrNull(int.tryParse(v ?? '') ?? -1) ?? '';
          case 'inlineStr':
            text = _descendants(c, 't').map((e) => e.innerText).join();
          case 'b':
            text = v == '1' ? 'TRUE' : 'FALSE';
          case 'str':
          case 'e':
            text = v ?? '';
          default:
            text = v == null ? '' : showNumber(v, style);
            number = v != null;
        }
        final xf = style < xfs.length ? xfs[style] : (0, 0, 0);
        final font = xf.$2 < fonts.length ? fonts[xf.$2] : (false, null);
        final fill = xf.$3 < fills.length ? fills[xf.$3] : null;
        if (text.isEmpty && fill == null) continue;
        grid.putIfAbsent(r, () => {})[col] =
            _SheetCell(text, bold: font.$1, color: font.$2, fill: fill, number: number);
        if (text.isNotEmpty || fill != null) {
          maxRow = math.max(maxRow, r);
          maxCol = math.max(maxCol, col);
        }
      }
    }
    if (maxRow < 0) {
      out.add(_Sheet(_attr(sh, 'name') ?? 'Sheet', [], []));
      continue;
    }
    // Keep it printable: at most 60 columns and 5000 rows.
    maxCol = math.min(maxCol, 59);
    maxRow = math.min(maxRow, 4999);
    final rows = [
      for (var r = 0; r <= maxRow; r++)
        [for (var c = 0; c <= maxCol; c++) grid[r]?[c]],
    ];
    // Horizontal merges (e.g. a title across the table).
    for (final m in _children(_child(ws, 'mergeCells'), 'mergeCell')) {
      final ref = (_attr(m, 'ref') ?? '').split(':');
      if (ref.length != 2) continue;
      final r0 = _rowIndex(ref[0]), c0 = _colIndex(ref[0]), c1 = _colIndex(ref[1]);
      if (r0 > maxRow || c0 > maxCol || c1 <= c0) continue;
      final cell = rows[r0][c0] ??= _SheetCell('');
      cell.span = math.min(c1, maxCol) - c0 + 1;
      for (var c = c0 + 1; c <= math.min(c1, maxCol); c++) {
        (rows[r0][c] ??= _SheetCell('')).hidden = true;
      }
    }
    final widths = List.filled(maxCol + 1, 8.43);
    for (final col in _children(_child(ws, 'cols'), 'col')) {
      final a = (int.tryParse(_attr(col, 'min') ?? '') ?? 1) - 1;
      final b = (int.tryParse(_attr(col, 'max') ?? '') ?? 1) - 1;
      final w = double.tryParse(_attr(col, 'width') ?? '') ?? 8.43;
      final hidden = _attr(col, 'hidden') == '1';
      for (var i = a; i <= b && i <= maxCol; i++) {
        if (i >= 0) widths[i] = hidden ? 0 : w;
      }
    }
    out.add(_Sheet(_attr(sh, 'name') ?? 'Sheet', rows, widths));
  }
  return out;
}
