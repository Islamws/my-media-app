import 'dart:io';
import 'dart:ui' as ui;

import 'package:all_in_one/folder_highlight.dart';
import 'package:all_in_one/media_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Local only: how the folders screen looks with one folder marked.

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

const _names = ['Camera', 'Movies', 'TikTok', 'works', 'HONOR Share', 'Bab'];

void main() {
  setUpAll(loadFonts);

  testWidgets('folders with one marked', (tester) async {
    tester.view.physicalSize = const Size(786, 900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final theme = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Latin');
    final accent = theme.colorScheme.primary;
    final view = MediaView('preview.json', 'videos', layout: MediaLayout.grid);
    const lastPlayed = '/storage/emulated/0/DCIM/Camera';
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          backgroundColor: const Color(0xFF1B1E23),
          body: GridView.count(
            crossAxisCount: 3,
            padding: const EdgeInsets.all(12),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.78,
            children: [
              for (final name in _names)
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, box) => ShapedIcon(view,
                          width: box.maxWidth,
                          height: box.maxHeight,
                          icon: Icons.folder,
                          color: const Color(0xFF8A93A6)),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                          color: folderHighlightColor(
                              folder: '/storage/emulated/0/DCIM/$name',
                              lastPlayed: lastPlayed,
                              accent: accent))),
                  Text('14 videos', style: theme.textTheme.bodySmall),
                ]),
            ],
          ),
        ),
      ),
    ));
    await tester.pump();
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/folder-mark.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
