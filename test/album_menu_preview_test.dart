import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/album_grid.dart';
import 'package:all_in_one/glass_sheet.dart';

/// Local only: the album grid and a mixed menu, so the spacing can be seen.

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

Future<void> shoot(WidgetTester tester, GlobalKey key, String path) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

const _albums = [
  ('All photos', 2763),
  ('Camera', 407),
  ('Camera', 135),
  ('Screenshots', 104),
  ('Screenshots', 1),
  ('Screenshots', 104),
  ('Screenshots', 182),
  ('Pictures', 82),
  ('WhatsApp', 70),
  ('WhatsApp Images', 123),
  ('HONOR Share', 17),
  ('All in One', 6),
  ('Telegram', 41),
  ('Downloads', 22),
  ('DCIM', 9),
];

void main() {
  setUpAll(loadFonts);

  testWidgets('album grid at the biggest and smallest icon size', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final theme = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Latin');
    for (final (name, size) in [('small', 0.0), ('big', 1.0)]) {
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: Scaffold(
            backgroundColor: const Color(0xFF14161B),
            body: SafeArea(
              child: AlbumGrid(
                count: _albums.length,
                size: size,
                tileBuilder: (context, i, width) => AlbumTile(
                  width: width,
                  picture: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        HSVColor.fromAHSV(1, (i * 37) % 360, 0.45, 0.55).toColor(),
                        HSVColor.fromAHSV(1, (i * 37 + 40) % 360, 0.5, 0.3).toColor(),
                      ]),
                    ),
                  ),
                  name: Text(_albums[i].$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall),
                  count: Text('${_albums[i].$2} photos',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      await shoot(tester, key, '/downloads/album-grid-$name.png');
      // ignore: avoid_print
      print('$name: ${tester.widgetList<AlbumTile>(find.byType(AlbumTile)).map((t) => t.width.toStringAsFixed(1)).toSet()}');
    }
  });

  testWidgets('album grid', (tester) async {
    tester.view.physicalSize = const Size(786, 1704); // 393 x 852
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final theme = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Latin');
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          backgroundColor: const Color(0xFF14161B),
          body: SafeArea(
            child: AlbumGrid(
              count: _albums.length,
              tileBuilder: (context, i, width) => AlbumTile(
                width: width,
                picture: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      HSVColor.fromAHSV(1, (i * 37) % 360, 0.45, 0.55).toColor(),
                      HSVColor.fromAHSV(1, (i * 37 + 40) % 360, 0.5, 0.3).toColor(),
                    ]),
                  ),
                ),
                name: Text(_albums[i].$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall),
                count: Text('${_albums[i].$2} photos',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await shoot(tester, key, '/downloads/album-grid.png');
    // ignore: avoid_print
    print('tiles: ${tester.widgetList<AlbumTile>(find.byType(AlbumTile)).map((t) => t.width.toStringAsFixed(1)).toSet()}');
  });

  testWidgets('mixed menu', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final theme = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Latin');
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          backgroundColor: const Color(0xFF14161B),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: const Text('Albums'),
            actions: [
              GlassMenuButton<String>(
                onSelected: (_) {},
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'bin',
                      child: ListTile(
                          leading: Icon(Icons.delete_sweep_outlined),
                          title: Text('Recycle Bin'))),
                  PopupMenuItem(
                      value: 'sort',
                      child: ListTile(
                          leading: Icon(Icons.sort),
                          title: Text('Sort by'),
                          subtitle: Text('Name'))),
                  PopupMenuItem(
                      value: 'view',
                      child: ListTile(
                          leading: Icon(Icons.tune), title: Text('View & sort'))),
                  PopupMenuItem(
                      value: 'collage',
                      child: ListTile(
                          leading: Icon(Icons.auto_awesome_mosaic_outlined),
                          title: Text('Collage'))),
                  PopupMenuItem(value: 'hp', child: Text('Hidden photos')),
                  PopupMenuItem(value: 'rs', child: Text('Rescan')),
                  PopupMenuItem(value: 'ap', child: Text('Appearance')),
                  PopupMenuItem(
                      value: 'show',
                      child: Row(children: [
                        Expanded(child: Text('Show hidden albums')),
                        Icon(Icons.check),
                      ])),
                  PopupMenuItem(value: 'about', child: Text('About')),
                ],
              ),
            ],
          ),
          body: const SizedBox.expand(),
        ),
      ),
    ));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await shoot(tester, key, '/downloads/menu-even.png');
  });

  testWidgets('album sheet, one list', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final theme = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Latin');
    Widget item(IconData icon, String label, {bool error = false, String? sub}) => ListTile(
          dense: true,
          leading: Icon(icon, color: error ? theme.colorScheme.error : null),
          title: Text(label, style: error ? TextStyle(color: theme.colorScheme.error) : null),
          subtitle: sub == null ? null : Text(sub),
        );
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          backgroundColor: const Color(0xFF14161B),
          body: Align(
            alignment: Alignment.bottomCenter,
            child: GlassSheet(
              child: SafeArea(
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: const SizedBox.square(
                            dimension: 44, child: ColoredBox(color: Color(0xFF8A5A2B))),
                      ),
                      title: const Text('HONOR Share'),
                      subtitle: const Text('17 photos'),
                    ),
                    const Divider(height: 8),
                    item(Icons.sort, 'Sort', sub: 'Newest first'),
                    item(Icons.delete_sweep_outlined, 'Recycle Bin'),
                    const Divider(height: 8),
                    item(Icons.push_pin_outlined, 'Pin to top (number 1)'),
                    item(Icons.drive_file_rename_outline, 'Rename album'),
                    item(Icons.copy, 'Copy'),
                    item(Icons.drive_file_move_outline, 'Cut'),
                    item(Icons.fingerprint, 'Lock with fingerprint'),
                    item(Icons.visibility_off_outlined, 'Hide album'),
                    item(Icons.share, 'Share'),
                    item(Icons.delete_outline, 'Delete album', error: true),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await shoot(tester, key, '/downloads/album-sheet.png');
    // ignore: avoid_print
    print('sheet: ${tester.getSize(find.byType(GlassSheet))}');
  });
}
