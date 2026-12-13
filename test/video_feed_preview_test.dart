import 'dart:io';
import 'dart:ui' as ui;

import 'package:all_in_one/video_feed_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Draws the feed at phone size and saves the picture, so the layout can be
/// looked at instead of assumed. Text comes out as blocks here because the
/// test renderer has no fonts; positions and contrast are what this checks.
class _StillPlayer implements FeedPlayer {
  @override
  Future<void> ready() async {}

  @override
  Widget view() => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2A4A6B), Color(0xFFB0855A), Color(0xFF20303A)],
          ),
        ),
        child: Center(
          child: Icon(Icons.play_circle_outline,
              size: 72, color: Color(0x33FFFFFF)),
        ),
      );

  @override
  Future<void> open(String path, {Duration start = Duration.zero}) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Stream<void> get completed => const Stream<void>.empty();

  @override
  bool get isPlaying => true;

  @override
  Duration get position => Duration.zero;
  @override
  Duration get duration => Duration.zero;
  @override
  void dispose() {}
}

void main() {
  testWidgets('video feed preview', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: VideoFeedPage(
          paths: const [
            '/storage/emulated/0/Movies/trip-to-alex.mp4',
            '/storage/emulated/0/Movies/beach.mp4',
          ],
          index: 0,
          playerFactory: _StillPlayer.new,
          onOpenPlayer: (_) {},
          cover: (_, i) => const ColoredBox(color: Colors.black),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/video-feed-preview.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
