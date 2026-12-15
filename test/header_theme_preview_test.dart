import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';

/// The app's one header, over his dark picture and over a bright one, so the
/// band can be seen to be gone and readability judged honestly.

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

ThemeData appTheme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorSchemeSeed: Colors.deepPurple,
      fontFamily: 'Latin',
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
    );

Future<void> shoot(WidgetTester tester, List<Color> colors, String name) async {
  tester.view.physicalSize = const Size(1080, 1200);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(RepaintBoundary(
    key: key,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ),
        ),
        child: Scaffold(
          appBar: AppBar(
            leading: const Icon(Icons.arrow_back),
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('2461 songs', style: TextStyle(fontSize: 12)),
                Text('Music', style: TextStyle(fontSize: 22)),
              ],
            ),
            actions: const [
              Icon(Icons.search),
              SizedBox(width: 8),
              Icon(Icons.more_vert),
              SizedBox(width: 8),
            ],
          ),
          body: ListView(children: [
            for (var i = 0; i < 5; i++)
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.music_note)),
                title: Text('Album ${i + 1}'),
                subtitle: const Text('Song · Artist'),
              ),
          ]),
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 300));
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('/downloads/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(loadFonts);

  testWidgets('header over his dark picture', (tester) async {
    await shoot(tester,
        const [Color(0xFF14263A), Color(0xFF2A4A55), Color(0xFF0E1A22)],
        'header-over-dark');
  });

  testWidgets('header over a bright picture', (tester) async {
    await shoot(tester,
        const [Color(0xFFE8D9A8), Color(0xFFBFD9F2), Color(0xFF8FA9C4)],
        'header-over-bright');
  });
}
