import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photos_page.dart';

/// Local only: the glass "Edit with" sheet over a photo, with a full grid of
/// apps so the spacing and the last row can be seen.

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

Future<Uint8List> tilePng(int color) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(const Rect.fromLTWH(0, 0, 96, 96), Paint()..color = Color(color));
  c.drawCircle(const Offset(48, 48), 26, Paint()..color = const Color(0xFFFFFFFF));
  final img = await rec.endRecording().toImage(96, 96);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

void main() {
  setUpAll(loadFonts);

  testWidgets('the glass Edit with sheet', (tester) async {
    tester.view.physicalSize = const Size(1080, 2100);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final pngs = <Uint8List>[];
    await tester.runAsync(() async {
      for (final c in [0xFF19C37D, 0xFF7B61FF, 0xFFE1306C, 0xFF4285F4, 0xFF34A853, 0xFFFF7043]) {
        pngs.add(await tilePng(c));
      }
    });
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('allinone/photo'),
        (call) async {
      if (call.method == 'editors') {
        return [
          for (var i = 0; i < 6; i++)
            {'package': 'app$i', 'name': ['ChatGPT', 'Gallery', 'Instagram', 'Photos', 'Snapseed', 'VSCO'][i], 'icon': pngs[i]},
        ];
      }
      return null;
    });
    addTearDown(() => messenger
        .setMockMethodCallHandler(const MethodChannel('allinone/photo'), null));

    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Latin'),
        home: Scaffold(
          body: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF5B7B5A), Color(0xFF9FBF8F), Color(0xFF3E5C4A)],
              ),
            ),
            child: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => editWith(ctx, '/tmp/not-a-real-photo.jpg'),
                  child: const Text('edit'),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('edit'));
    await tester.pumpAndSettle();
    // The app icons are real PNG bytes; give the decoder a real moment.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/edit-with-glass.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
