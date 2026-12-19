import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:printing/printing.dart';

import 'library.dart' show baseName;
import 'storage_roots.dart' show internalRoot;

/// Turning a PDF into pictures he can keep, while the document is open.
///
/// The pages land in Pictures/Mediora PDFs/<document name>/ as page-001.png and
/// so on, which is inside the folder the Photos tab already reads, so they show
/// up there as an album of their own without anything else being done.
///
/// Rendering is done by the phone's own PDF renderer, one page at a time and
/// off the frame loop, so a long document neither freezes the reader nor holds
/// more than one page in memory.

/// How sharp a page is drawn: 144 dots per inch, twice what the screen needs,
/// so text stays clean when he zooms in or looks at the picture later.
const pdfPicturesDpi = 144.0;

/// No single picture is drawn bigger than this on its long side, whatever the
/// page size, so a poster-sized PDF cannot eat the heap.
const pdfPictureMaxSide = 2000;

/// The folder one document's pages go to. If a different document with the
/// same name was converted before, a number is added rather than mixing them.
String pdfImagesFolder(String pdfPath,
    {bool Function(String path)? exists, String? root}) {
  final there = exists ?? (String p) => Directory(p).existsSync();
  final under = root ?? '$internalRoot/Pictures/Mediora PDFs';
  final stem = _stem(baseName(pdfPath));
  var folder = '$under/$stem';
  var n = 2;
  while (there(folder) && !_sameSource(folder, pdfPath)) {
    folder = '$under/$stem ($n)';
    n++;
  }
  return folder;
}

/// page-001.png: zero padded so the pages sort in reading order everywhere.
String pdfPageFileName(int page) => 'page-${page.toString().padLeft(3, '0')}.png';

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  return stem.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
}

bool _sameSource(String folder, String pdfPath) {
  try {
    final marker = File('$folder/.source');
    return marker.existsSync() && marker.readAsStringSync().trim() == pdfPath;
  } catch (_) {
    return false;
  }
}

/// A PDF open in the reader: its bytes, how many pages it has, and how big to
/// draw a page.
///
/// The bytes are read once when the document opens and reused for every page,
/// so turning a page does not touch the file again and the document still
/// works with no network at all.
class PdfSource {
  PdfSource(this.path, this.bytes);

  final String path;
  final Uint8List bytes;

  int? _count;
  double? _dpi;

  /// How many pages the document has. The phone's renderer will not report a
  /// count on its own, so the pages are drawn once at a size too small to see
  /// and counted; that is quick even for a long document.
  Future<int> pageCount() async {
    if (_count != null) return _count!;
    var n = 0;
    try {
      await for (final _ in Printing.raster(bytes, dpi: 8)) {
        n++;
        // A damaged file must not spin here forever.
        if (n > 5000) break;
      }
    } catch (_) {
      n = 0;
    }
    return _count = n < 1 ? 1 : n;
  }

  /// The page as PNG bytes, drawn at [dpi] or at the size chosen for this
  /// document, flattened onto white paper.
  Future<Uint8List> pagePng(int page, {double? dpi}) async {
    final use = dpi ?? await _pageDpi();
    final stream = Printing.raster(bytes, pages: [page - 1], dpi: use);
    await for (final raster in stream) {
      // PngPdfRaster hands back the bytes the phone already encoded.
      return flattenOnWhite(await raster.toPng());
    }
    throw FormatException('page $page did not render');
  }

  /// 144 dpi for a normal page, less for one so large that 144 would mean a
  /// picture of tens of megabytes.
  Future<double> _pageDpi() async {
    if (_dpi != null) return _dpi!;
    var dpi = pdfPicturesDpi;
    try {
      // A 24 dpi draw is a third of a point per pixel: cheap, and enough to
      // learn the page's real size.
      final stream = Printing.raster(bytes, pages: [0], dpi: 24);
      await for (final raster in stream) {
        final long = raster.width > raster.height ? raster.width : raster.height;
        if (long > 0) {
          final points = long * 3.0;
          final fit = 72.0 * pdfPictureMaxSide / points;
          if (fit < dpi) dpi = fit;
        }
        break;
      }
    } catch (_) {
      // A document that will not draw a page keeps the default size.
    }
    if (dpi < 48) dpi = 48;
    return _dpi = dpi;
  }
}

/// Puts the page on white paper.
///
/// The phone's renderer draws a page onto a bitmap it never clears, and most
/// PDFs paint no background at all: every area the document leaves empty comes
/// back transparent. Transparent shows as black, which turns a form's blank
/// cells and header bars into black rectangles. Flattening onto white gives him
/// white paper with black text, in day mode and in the saved picture alike.
Future<Uint8List> flattenOnWhite(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  try {
    final width = image.width;
    final height = image.height;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
    canvas.drawImage(image, ui.Offset.zero, ui.Paint());
    final picture = recorder.endRecording();
    try {
      final flat = await picture.toImage(width, height);
      try {
        final data = await flat.toByteData(format: ui.ImageByteFormat.png);
        return data == null ? png : data.buffer.asUint8List();
      } finally {
        flat.dispose();
      }
    } finally {
      picture.dispose();
    }
  } catch (_) {
    // A page that will not decode is better left as it came than lost.
    return png;
  } finally {
    image.dispose();
    codec.dispose();
  }
}

/// Writes pages [first]..[last] into [folder], one at a time, and returns the
/// files it wrote. [render] draws one page; [onProgress] is called after each
/// so the screen can show where it is; [cancelled] is checked between pages, so
/// stopping does not wait for the whole document.
///
/// A page that will not draw is skipped rather than losing the rest, and
/// whatever was written before a stop stays written.
Future<List<File>> savePdfPictures(
  String folder, {
  required String pdfPath,
  required int first,
  required int last,
  required Future<Uint8List> Function(int page) render,
  void Function(int done, int total)? onProgress,
  bool Function()? cancelled,
  Future<void> Function()? yieldFrame,
}) async {
  final dir = Directory(folder);
  await dir.create(recursive: true);
  try {
    await File('${dir.path}/.source').writeAsString(pdfPath);
  } catch (_) {}
  final total = last - first + 1;
  final written = <File>[];
  for (var page = first; page <= last; page++) {
    if (cancelled?.call() ?? false) break;
    Uint8List png;
    try {
      png = await render(page);
    } catch (_) {
      onProgress?.call(written.length, total);
      continue;
    }
    final file = File('${dir.path}/${pdfPageFileName(page)}');
    await file.writeAsBytes(png, flush: true);
    written.add(file);
    onProgress?.call(written.length, total);
    // Give the frame loop a turn between pages so a long document leaves the
    // screen free while it works.
    if (yieldFrame != null) {
      await yieldFrame();
    } else {
      await Future<void>.delayed(Duration.zero);
    }
  }
  return written;
}
