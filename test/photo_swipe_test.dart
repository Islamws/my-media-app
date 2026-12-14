import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_in_one/photos_page.dart' show PhotoFile, PhotoViewerPage;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Swiping to the next photo has to work on the first try, every time. A
/// single swipe proves nothing, so this counts how many swipes each advance
/// takes, ten times over.

Future<Uint8List> _png(int w, int h, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = color);
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  testWidgets('one swipe advances, ten times in a row', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('swipe_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photos = <PhotoFile>[];
    await tester.runAsync(() async {
      final bytes = await _png(40, 40, const Color(0xFF224466));
      for (var i = 0; i < 12; i++) {
        final f = File('${dir.path}/p$i.png');
        f.writeAsBytesSync(bytes);
        photos.add(PhotoFile(f.path, 100, DateTime(2026, 12, 13)));
      }
    });

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: PhotoViewerPage(photos: photos, index: 0),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    // A finger, not a flick: the press lands, the drag builds up over a few
    // frames, then it lifts. That is where the arena gets decided.
    Future<void> swipe(double dx) async {
      final centre = tester.getCenter(find.byType(PageView));
      final g = await tester.startGesture(centre);
      await tester.pump(const Duration(milliseconds: 20));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(Offset(dx / 10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await tester.pumpAndSettle();
    }

    for (var n = 1; n <= 10; n++) {
      await swipe(-300);
      expect(find.text('${n + 1} / 12'), findsOneWidget,
          reason: 'swipe $n must advance on the first try');
    }
  });

  testWidgets('a zoomed photo pans instead of turning the page',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('zoom_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photos = <PhotoFile>[];
    await tester.runAsync(() async {
      final bytes = await _png(40, 40, const Color(0xFF224466));
      for (var i = 0; i < 3; i++) {
        final f = File('${dir.path}/z$i.png');
        f.writeAsBytesSync(bytes);
        photos.add(PhotoFile(f.path, 100, DateTime(2026, 12, 13)));
      }
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: PhotoViewerPage(photos: photos, index: 0),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    // Double tap zooms in.
    await tester.tapAt(tester.getCenter(find.byType(InteractiveViewer).first));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(tester.getCenter(find.byType(InteractiveViewer).first));
    await tester.pumpAndSettle();
    final iv = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).first);
    expect(iv.transformationController!.value.getMaxScaleOnAxis(), greaterThan(1.01),
        reason: 'the double tap really zoomed in');

    // While zoomed, a sideways drag pans: the page must not change.
    await tester.drag(find.byType(InteractiveViewer).first, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('two fingers zoom a photo that is at its own size',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('pinch_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photos = <PhotoFile>[];
    await tester.runAsync(() async {
      final bytes = await _png(40, 40, const Color(0xFF224466));
      for (var i = 0; i < 3; i++) {
        final f = File('${dir.path}/q$i.png');
        f.writeAsBytesSync(bytes);
        photos.add(PhotoFile(f.path, 100, DateTime(2026, 12, 13)));
      }
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: PhotoViewerPage(photos: photos, index: 0),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    final centre = tester.getCenter(find.byType(PageView));
    final a = await tester.startGesture(centre - const Offset(40, 0));
    final b = await tester.startGesture(centre + const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 20));
    for (var i = 0; i < 6; i++) {
      await a.moveBy(const Offset(-15, 0));
      await b.moveBy(const Offset(15, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    final iv = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).first);
    expect(iv.transformationController!.value.getMaxScaleOnAxis(), greaterThan(1.05),
        reason: 'the pinch zoomed in');
    expect(find.text('1 / 3'), findsOneWidget,
        reason: 'a pinch must not turn the page');
  });
}
