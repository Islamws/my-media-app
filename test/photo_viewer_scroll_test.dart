import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photos_page.dart'
    show PhotoFile, PhotoViewerPage, ViewerPrefs;

Future<Uint8List> _png(int w, int h, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = color);
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  testWidgets('a tap opens the viewer and scrolling moves to the next photo',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('viewer_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final paths = <String>[];
    await tester.runAsync(() async {
      final bytes = await _png(40, 40, const Color(0xFF224466));
      for (var i = 0; i < 3; i++) {
        final f = File('${dir.path}/photo$i.png');
        f.writeAsBytesSync(bytes);
        paths.add(f.path);
      }
    });
    final photos = [
      for (final p in paths) PhotoFile(p, 100, DateTime(2026, 12, 13)),
    ];

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: PhotoViewerPage(photos: photos, index: 0),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('1 / 3'), findsOneWidget);

    // Side to side is the default: swiping left goes to the next photo,
    // without leaving the viewer.
    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);

    // And back returns to the one before it.
    await tester.drag(find.byType(PageView), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('with the up-and-down choice, scrolling up moves on',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('viewer_v_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final paths = <String>[];
    await tester.runAsync(() async {
      final bytes = await _png(40, 40, const Color(0xFF446622));
      for (var i = 0; i < 3; i++) {
        final f = File('${dir.path}/photo$i.png');
        f.writeAsBytesSync(bytes);
        paths.add(f.path);
      }
    });
    final photos = [
      for (final p in paths) PhotoFile(p, 100, DateTime(2026, 12, 13)),
    ];

    final wasVertical = ViewerPrefs.vertical;
    addTearDown(() => ViewerPrefs.vertical = wasVertical);
    ViewerPrefs.vertical = true;

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: PhotoViewerPage(photos: photos, index: 0),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    await tester.drag(find.byType(PageView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
  });
}
