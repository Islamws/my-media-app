import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_in_one/music_page.dart' show MiniPlayerPill;
import 'package:all_in_one/nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_background/just_audio_background.dart';

/// The mini player and the tabs bar, over a deliberately bright picture, so
/// their materials can be compared and the text checked for readability.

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

  testWidgets('mini player and tabs bar over a bright picture', (tester) async {
    tester.view.physicalSize = const Size(1080, 900);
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
        home: Scaffold(
          body: Stack(children: [
            // A bright backdrop, the hardest case for a frosted bar.
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFFE9A8), Color(0xFFEFC9D6), Color(0xFFBFD9F2)],
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 90),
                child: SizedBox(
                  width: 340,
                  child: const MiniPlayerPill(
                    tag: MediaItem(
                      id: '/storage/emulated/0/Music/Wlad ElHalal.mp3',
                      title: 'Wlad ElHalal',
                      artist: 'Tamer Ashour',
                    ),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: FloatingNavBar(
                  selected: 0,
                  collapsed: false,
                  onExpand: () {},
                  onSelect: (_) {},
                  player: const SizedBox.shrink(),
                  items: const [
                    NavItem(Icons.music_note_outlined, Icons.music_note, 'Music'),
                    NavItem(Icons.movie_outlined, Icons.movie, 'Video'),
                    NavItem(Icons.photo_outlined, Icons.photo, 'Photos'),
                    NavItem(Icons.folder_outlined, Icons.folder, 'Files'),
                    NavItem(Icons.play_circle_outline, Icons.play_circle, 'YT Music'),
                  ],
                ),
              ),
            ),
          ]),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/mini-player-glass.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
