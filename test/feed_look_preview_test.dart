import 'dart:io';
import 'dart:ui' as ui;

import 'package:all_in_one/video_feed_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the feed the way a landscape clip really lands on a portrait phone:
/// the player keeps the video's own shape, so the page has to decide what the
/// room above and below looks like.
class _LandscapePlayer implements FeedPlayer {
  @override
  Future<void> ready() async {}

  @override
  Widget view() => Center(
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2A4A6B), Color(0xFFB0855A), Color(0xFF20303A)],
              ),
            ),
            child: const Center(
              child: Text('16:9 clip',
                  style: TextStyle(color: Color(0x88FFFFFF), fontSize: 20)),
            ),
          ),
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
  testWidgets('feed look preview', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        // Stands in for the user's own background picture.
        builder: (context, child) => DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1B3B5A), Color(0xFF2E6B7A), Color(0xFF12232E)],
            ),
          ),
          child: child ?? const SizedBox(),
        ),
        home: VideoFeedPage(
          paths: const ['/storage/emulated/0/Movies/one.mp4'],
          index: 0,
          playerFactory: _LandscapePlayer.new,
          onOpenPlayer: (_) {},
          cover: (_, i) => const SizedBox(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/feed-look-preview.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
