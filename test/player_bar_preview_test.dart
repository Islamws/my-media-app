import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The player's top bar at phone width, drawn with the same sizes the real bar
/// uses, so the four icons, the title and the Report corner can be looked at
/// together instead of assumed.

Widget bar() {
  Widget icon(IconData i) => IconButton(
        icon: Icon(i, color: Colors.white, size: 26),
        onPressed: () {},
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 38, height: 38),
      );
  return Material(
    color: Colors.black,
    child: SizedBox(
      height: 120,
      child: Stack(children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black87, Colors.transparent],
              ),
            ),
            padding: const EdgeInsets.fromLTRB(4, 8, 44, 24),
            child: Row(children: [
              const IconButton(
                  icon: Icon(Icons.arrow_back, color: Colors.white, size: 30),
                  onPressed: null),
              const Expanded(
                child: Text('ليلة سقوط بغداد _ الدحيح.mp4',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontSize: 16)),
              ),
              icon(Icons.lock_outline),
              icon(Icons.screen_rotation),
              icon(Icons.aspect_ratio),
              icon(Icons.subtitles),
              IconButton(
                  icon: const Icon(Icons.more_vert, color: Colors.white),
                  onPressed: () {}),
            ]),
          ),
        ),
        Positioned(
          top: 6,
          right: 6,
          child: Material(
            color: Colors.black26,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: Icon(Icons.bug_report_outlined, color: Colors.white, size: 22),
            ),
          ),
        ),
      ]),
    ),
  );
}

void main() {
  for (final width in [360.0, 320.0]) {
    testWidgets('player bar at ${width.toInt()} wide', (tester) async {
      tester.view.physicalSize = Size(width * 3, 120 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: bar(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'no overflow at $width');
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 3);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('/downloads/player-bar-${width.toInt()}.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    });
  }
}
