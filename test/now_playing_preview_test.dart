import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_in_one/now_playing_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

/// The real Now Playing screen at phone size, on a stand-in for his background,
/// so the top bar and the transport row can be looked at instead of assumed.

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

  testWidgets('now playing at phone size', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'Latin',
          useMaterial3: true,
          brightness: Brightness.dark,
          colorSchemeSeed: Colors.deepPurple,
          scaffoldBackgroundColor: Colors.transparent,
        ),
        home: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1B3B5A), Color(0xFF2E6B7A), Color(0xFF12232E)],
            ),
          ),
          child: NowPlayingPage(),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/now-playing-current.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
