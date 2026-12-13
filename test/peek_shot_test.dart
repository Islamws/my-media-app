import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/peek.dart';

/// Renders the peek to a PNG so the layout can be looked at.
void main() {
  testWidgets('peek screenshot', (tester) async {
    // A local helper: it only writes where this machine keeps downloads.
    if (!Directory('/downloads').existsSync()) return;
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('shot_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // A real picture so the peek has something to show.
    final path = '${dir.path}/holiday.png';
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 900, 1200),
          Paint()..color = const Color(0xFF2E5A88));
      canvas.drawCircle(const Offset(450, 500), 260,
          Paint()..color = const Color(0xFFE0A44B));
      canvas.drawCircle(const Offset(450, 420), 120,
          Paint()..color = const Color(0xFF8A5A2B));
      final picture = recorder.endRecording();
      final image = await picture.toImage(900, 1200);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File(path).writeAsBytesSync(data!.buffer.asUint8List());
    });

    const key = Key('peek');
    // Open it the way the app opens it, as a sheet over a screen, at phone
    // size: that is the only way to see whether the card really fits.
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Builder(
          builder: (context) => Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: TextButton(
                onPressed: () => showMediaPeek(
                  context,
                  path: path,
                  title: 'holiday by the sea.png',
                  subtitle: '2.4 MB · 12/12/2026',
                  actions: const [
                    PeekAction(Icons.play_arrow, 'Play', _noop),
                    PeekAction(Icons.movie_edit, 'Video tools', _noop),
                    PeekAction(Icons.share_outlined, 'Share', _noop),
                    PeekAction(Icons.delete_outline, 'Delete', _noop,
                        danger: true),
                  ],
                  onMore: () async {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Is the picture itself in the tree, and does it have a size?
    final images = find.byType(Image);
    debugPrint('images in peek: ${images.evaluate().length}');
    if (images.evaluate().isNotEmpty) {
      final box = tester.getSize(images.first);
      debugPrint('peek picture size: $box');
    }

    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final shot = await boundary.toImage(pixelRatio: 1.0);
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/peek-preview.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(File('/downloads/peek-preview.png').existsSync(), isTrue);
  });

  testWidgets('video peek screenshot', (tester) async {
    if (!Directory('/downloads').existsSync()) return;
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    const key = Key('peek_video');
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Builder(
          builder: (context) => Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: TextButton(
                onPressed: () => showMediaPeek(
                  context,
                  path: '/nonexistent/clip.mp4',
                  title: 'WandaVision - الحلقة 5.mp4',
                  subtitle: '286 MB · MP4',
                  video: true,
                  actions: const [
                    PeekAction(Icons.play_arrow_rounded, 'Play', _noop),
                    PeekAction(Icons.share_outlined, 'Share', _noop),
                    PeekAction(Icons.drive_file_rename_outline, 'Rename', _noop),
                    PeekAction(Icons.delete_outline, 'Delete', _noop,
                        danger: true),
                  ],
                  onMore: () async {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final shot = await boundary.toImage(pixelRatio: 1.0);
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/peek-video-preview.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(File('/downloads/peek-video-preview.png').existsSync(), isTrue);
  });
}

void _noop() {}
