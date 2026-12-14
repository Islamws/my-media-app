import 'dart:io';
import 'dart:ui' as ui;

import 'package:all_in_one/yt_music_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('hint screenshot', (tester) async {
    if (!Directory('/downloads').existsSync()) return;
    tester.view.physicalSize = const Size(1080, 400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    const key = Key('hint');
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: const Scaffold(body: YtMusicBackgroundHint()),
      ),
    ));
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final shot = await boundary.toImage(pixelRatio: 2.0);
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/yt-hint-preview.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(File('/downloads/yt-hint-preview.png').existsSync(), isTrue);
  });
}
