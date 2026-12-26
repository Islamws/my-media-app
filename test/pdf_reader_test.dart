import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_in_one/pdf_images.dart';
import 'package:all_in_one/pdf_positions.dart';
import 'package:flutter_test/flutter_test.dart';

/// A PDF opens inside Mediora, remembers the page, and can be turned into
/// pictures of the page he is on or of the whole document.

void main() {
  final reader = File('lib/pdf_reader_page.dart').readAsStringSync();
  final files = File('lib/file_manager_page.dart').readAsStringSync();
  final openWith = File('lib/open_with.dart').readAsStringSync();
  final share = File('lib/share_target.dart').readAsStringSync();
  final types = File('tools/open_with_types.json').readAsStringSync();

  group('the pictures', () {
    test('pages are named so they sort in reading order', () {
      expect(pdfPageFileName(1), 'page-001.png');
      expect(pdfPageFileName(12), 'page-012.png');
      expect(pdfPageFileName(1000), 'page-1000.png');
    });

    test('they land in a folder the Photos tab already reads', () {
      final folder = pdfImagesFolder('/x/My Book.pdf', exists: (_) => false);
      expect(folder, '/storage/emulated/0/Pictures/Mediora PDFs/My Book');
    });

    test('the same document keeps its folder', () {
      final dir = Directory.systemTemp.createTempSync('pdf-folder-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final same = Directory('${dir.path}/Notes')..createSync();
      File('${same.path}/.source').writeAsStringSync('/x/Notes.pdf');
      expect(pdfImagesFolder('/x/Notes.pdf', root: dir.path), same.path);
    });

    test('another document with the same name gets a number, not a mix', () {
      final dir = Directory.systemTemp.createTempSync('pdf-folder-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final other = Directory('${dir.path}/Notes')..createSync();
      File('${other.path}/.source').writeAsStringSync('/x/Other.pdf');
      final folder = pdfImagesFolder('/x/Notes.pdf', root: dir.path);
      expect(folder, '${dir.path}/Notes (2)');
    });

    test('a name with a slash cannot make a folder of its own', () {
      final folder =
          pdfImagesFolder('/x/a/b/report:final.pdf', exists: (_) => false);
      expect(folder.endsWith('report_final'), isTrue);
    });

    test('a page is drawn at a resolution worth keeping', () {
      expect(pdfPicturesDpi, greaterThanOrEqualTo(144));
      expect(pdfPictureMaxSide, greaterThanOrEqualTo(1800),
          reason: 'sharp when he zooms in');
    });
  });

  group('the paper', () {
    testWidgets('an area the document never paints comes out white, not black',
        (tester) async {
      await tester.runAsync(() async {
        // A page like the form he opened: the top half is not painted at all,
        // the bottom half is painted solid black.
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawRect(const ui.Rect.fromLTWH(0, 10, 40, 10),
            ui.Paint()..color = const ui.Color(0xFF000000));
        final picture = recorder.endRecording();
        final image = await picture.toImage(40, 20);
        final raw = await image.toByteData(format: ui.ImageByteFormat.png);
        expect(raw, isNotNull);

        final flat = await flattenOnWhite(raw!.buffer.asUint8List());
        final codec = await ui.instantiateImageCodec(flat);
        final decoded = (await codec.getNextFrame()).image;
        final pixels =
            await decoded.toByteData(format: ui.ImageByteFormat.rawRgba);
        final bytes = pixels!.buffer.asUint8List();

        int at(int x, int y) => (y * 40 + x) * 4;
        final unpainted = at(5, 5);
        expect(bytes.sublist(unpainted, unpainted + 4), [255, 255, 255, 255],
            reason: 'unpainted is white paper, opaque');
        final painted = at(5, 15);
        expect(bytes.sublist(painted, painted + 4), [0, 0, 0, 255],
            reason: 'what the document did paint stays as it was');
      });
    });

    test('the reader puts white paper behind the page as well', () {
      expect(reader, contains('ColoredBox('));
      expect(reader, contains('color: Colors.white'));
    });

    test('a saved picture is flattened the same way the screen is', () {
      final images = File('lib/pdf_images.dart').readAsStringSync();
      expect(images, contains('return flattenOnWhite(await raster.toPng());'));
      expect(reader, contains('render: (page) => source.pagePng(page)'));
    });
  });

  group('saving a document as pictures', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('pdf-pics-test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('every page is written once, in reading order', () async {
      final seen = <int>[];
      final files = await savePdfPictures(
        dir.path,
        pdfPath: '/x/Book.pdf',
        first: 1,
        last: 3,
        render: (page) async {
          seen.add(page);
          return Uint8List.fromList([page, page, page]);
        },
        yieldFrame: () async {},
      );
      expect(seen, [1, 2, 3]);
      expect(files.map((f) => f.uri.pathSegments.last),
          ['page-001.png', 'page-002.png', 'page-003.png']);
      for (final f in files) {
        expect(f.existsSync(), isTrue);
      }
      expect(File('${dir.path}/.source').readAsStringSync(), '/x/Book.pdf');
    });

    test('just the page he is on is one picture', () async {
      final files = await savePdfPictures(
        dir.path,
        pdfPath: '/x/Book.pdf',
        first: 7,
        last: 7,
        render: (_) async => Uint8List.fromList([1]),
        yieldFrame: () async {},
      );
      expect(files.length, 1);
      expect(files.single.uri.pathSegments.last, 'page-007.png');
    });

    test('a page that will not draw does not lose the rest', () async {
      final files = await savePdfPictures(
        dir.path,
        pdfPath: '/x/Book.pdf',
        first: 1,
        last: 3,
        render: (page) async {
          if (page == 2) throw StateError('bad page');
          return Uint8List.fromList([page]);
        },
        yieldFrame: () async {},
      );
      expect(files.map((f) => f.uri.pathSegments.last),
          ['page-001.png', 'page-003.png']);
    });

    test('stopping keeps what was already written', () async {
      var stop = false;
      final files = await savePdfPictures(
        dir.path,
        pdfPath: '/x/Big.pdf',
        first: 1,
        last: 50,
        render: (page) async {
          if (page == 3) stop = true;
          return Uint8List.fromList([page]);
        },
        cancelled: () => stop,
        yieldFrame: () async {},
      );
      expect(files.length, 3, reason: 'the third page was already drawn');
      expect(File('${dir.path}/page-004.png').existsSync(), isFalse);
    });

    test('it reports where it is as it goes', () async {
      final progress = <String>[];
      await savePdfPictures(
        dir.path,
        pdfPath: '/x/Book.pdf',
        first: 1,
        last: 2,
        render: (_) async => Uint8List.fromList([1]),
        onProgress: (done, total) => progress.add('$done/$total'),
        yieldFrame: () async {},
      );
      expect(progress, ['1/2', '2/2']);
    });
  });

  group('the place he stopped', () {
    tearDown(() {
      PdfPositions.debugDir = null;
      PdfPositions.clearForTest();
    });

    test('each document remembers its own page', () async {
      final dir = Directory.systemTemp.createTempSync('pdf-pos-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      PdfPositions.debugDir = dir;
      await PdfPositions.load();
      expect(PdfPositions.pageOf('/a.pdf'), 1,
          reason: 'a new document starts at one');

      PdfPositions.remember('/a.pdf', 37);
      PdfPositions.remember('/b.pdf', 4);
      await PdfPositions.saved;
      expect(PdfPositions.pageOf('/a.pdf'), 37);
      expect(PdfPositions.pageOf('/b.pdf'), 4);
    });

    test('it is still there after a restart', () async {
      final dir = Directory.systemTemp.createTempSync('pdf-pos-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      PdfPositions.debugDir = dir;
      await PdfPositions.load();
      PdfPositions.remember('/long.pdf', 812);
      PdfPositions.setNight(true);
      await PdfPositions.saved;

      PdfPositions.clearForTest();
      PdfPositions.debugDir = dir;
      await PdfPositions.load();
      expect(PdfPositions.pageOf('/long.pdf'), 812);
      expect(PdfPositions.night, isTrue);
    });

    test('a damaged file means the first page, not a broken reader', () async {
      final dir = Directory.systemTemp.createTempSync('pdf-pos-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/pdf_reading.json').writeAsStringSync('{not json');
      PdfPositions.debugDir = dir;
      await PdfPositions.load();
      expect(PdfPositions.pageOf('/a.pdf'), 1);
    });
  });

  group('opening one', () {
    test('Files opens a PDF in the reader instead of another app', () {
      expect(files, contains('case Kind.pdf:'));
      expect(files, contains('await PdfReaderPage.open(context, e.path);'));
    });

    test('a PDF shared or opened from another app is accepted at all', () {
      expect(jsonDecode(types)['pdf'], {'application/pdf': 'pdf'});
      expect(openWith, contains("case 'pdf':"));
      expect(share, contains('PdfReaderPage.open(context, pdfs.first)'));
    });

    test('the reader is on no external service', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('printing:'));
      expect(pubspec, isNot(contains('pdfrx')));
      expect(reader, isNot(contains('http')));
    });
  });

  group('the reader', () {
    test('pages, a count he can jump from, and swiping between them', () {
      expect(reader, contains('PageView.builder('));
      expect(reader, contains('onPageChanged: _onPageChanged'));
      expect(reader, contains('_pages?.jumpToPage(target - 1)'));
      expect(reader, contains("Text(tr('Page \$_page of \$_count')"));
    });

    test('pinch to zoom, and a sideways swipe still turns the page', () {
      expect(reader, contains('InteractiveViewer('));
      expect(reader, contains('maxScale: 5'));
      expect(reader, contains('panEnabled: _zoomed'));
    });

    test('night mode comes from the app', () {
      expect(reader, contains('ColorFiltered(colorFilter: _invert'));
      expect(reader, contains('PdfPositions.setNight(_night)'));
      expect(reader, contains('_night = PdfPositions.night'));
    });

    test('it opens where he stopped', () {
      expect(reader, contains('PageController(initialPage: page - 1)'));
      expect(reader, contains('PdfPositions.pageOf(widget.path)'));
      expect(reader, contains('PdfPositions.remember(widget.path, page)'));
    });

    test('only a few pages are held, so a long document stays light', () {
      expect(reader, contains('_keepPages = 4'));
      expect(reader, contains('_trim(page)'));
      expect(reader, contains('_drawAround(page)'));
    });

    test('both ways to make pictures are one tap from reading', () {
      expect(reader, contains("title: Text(tr('This page'))"));
      expect(reader, contains("Text(tr('All pages (\$_count)'))"));
      expect(reader, contains("tooltip: tr('Save as pictures')"));
    });

    test('a long document shows progress and can be stopped', () {
      expect(reader, contains('LinearProgressIndicator'));
      expect(reader, contains("child: Text(tr('Stop'))"));
      expect(reader, contains('cancelled: () => job.cancelled'));
    });

    test('the new pictures are picked up by Photos at once', () {
      expect(reader, contains('photoLibrary.scan()'));
      expect(reader, contains('Mediora PDFs'));
    });

    test('the reader keeps the Report button and its own dark page', () {
      expect(reader, contains('ReportAction'));
      expect(reader, contains('backgroundColor: Colors.black'));
    });
  });
}
