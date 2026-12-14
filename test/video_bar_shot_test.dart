import 'dart:io';
import 'dart:ui' as ui;

import 'package:all_in_one/video_folder_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the new video bar so the labels can be looked at, not just measured.
void main() {
  testWidgets('video bar screenshot', (tester) async {
    if (!Directory('/downloads').existsSync()) return;
    tester.view.physicalSize = const Size(1080, 1000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    const key = Key('bar');
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showVideoActions(context, const ['/x/4.mp4'],
                  bytes: 382803318, onSelect: () {}, onSelectAll: () {}),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final shot = await boundary.toImage(pixelRatio: 2.0);
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/video-bar-preview.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(File('/downloads/video-bar-preview.png').existsSync(), isTrue);
  });
}
