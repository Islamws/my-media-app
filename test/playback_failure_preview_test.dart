import 'dart:io';
import 'dart:ui' as ui;

import 'package:all_in_one/playback_failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Local only: what he sees when a video will not play.

Future<void> loadFonts() async {
  Future<ByteData> read(String p) async =>
      File(p).readAsBytesSync().buffer.asByteData();
  final latin = FontLoader('Latin')
    ..addFont(read('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'));
  await latin.load();
  const icons =
      '/home/sandbox/fl2/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(icons).existsSync()) {
    final material = FontLoader('MaterialIcons')..addFont(read(icons));
    await material.load();
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('failure surfaces', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final theme = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Latin');

    Future<void> shoot(Widget child, String path) async {
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: Scaffold(backgroundColor: Colors.black, body: child),
        ),
      ));
      await tester.pump();
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await shoot(
        PlaybackFailure(
          title: 'holiday clip.mp4',
          canNext: true,
          onRetry: () {},
          onNext: () {},
          onClose: () {},
        ),
        '/downloads/playback-failure.png');
    await shoot(
        FeedPlaybackFailure(title: 'broken.mkv', onSkip: () {}),
        '/downloads/feed-failure.png');
  });
}
