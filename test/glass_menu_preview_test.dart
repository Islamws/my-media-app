import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/glass_sheet.dart';

/// Local only: a long menu and a short one, so the sizing can be seen.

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

const _rows = [
  (Icons.view_list, 'List view', ''),
  (Icons.sort, 'Sort', 'Newest first'),
  (Icons.create_new_folder_outlined, 'New folder', ''),
  (Icons.analytics_outlined, 'Storage analyzer', ''),
  (Icons.delete_outline, 'Recycle Bin', ''),
  (Icons.palette_outlined, 'Appearance', ''),
  (Icons.visibility_outlined, 'Show hidden files', ''),
  (Icons.settings_outlined, 'Report', ''),
  (Icons.search, 'Search everything', ''),
  (Icons.star_border, 'Favourites', ''),
  (Icons.lock_outline, 'Private folder', ''),
  (Icons.download_outlined, 'Back up settings & playlists', ''),
  (Icons.restore, 'Restore from a backup', ''),
  (Icons.info_outline, 'About', ''),
];

void main() {
  setUpAll(loadFonts);

  testWidgets('menu sizing', (tester) async {
    tester.view.physicalSize = const Size(1080, 2100);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Latin'),
        home: Scaffold(
          appBar: AppBar(actions: [
            GlassMenuButton<String>(
              itemBuilder: (_) => [
                for (final (icon, title, sub) in _rows)
                  PopupMenuItem(
                    value: title,
                    child: ListTile(
                      leading: Icon(icon),
                      title: Text(title),
                      subtitle: sub.isEmpty ? null : Text(sub),
                    ),
                  ),
              ],
              onSelected: (_) {},
            ),
          ]),
          body: const SizedBox.expand(),
        ),
      ),
    ));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/glass-menu.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    final panel = tester.getSize(find.byType(GlassSheet));
    // ignore: avoid_print
    print('menu panel: $panel');
  });
}
