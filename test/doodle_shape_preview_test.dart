import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photo_editor_page.dart';

/// Local only: renders the Doodle tool row with a shape drawn and selected, so
/// the shape tools and their selection handles can be looked at.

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

Future<String> photo(WidgetTester tester) async {
  late String path;
  await tester.runAsync(() async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(const Rect.fromLTWH(0, 0, 300, 300),
        Paint()..color = const Color(0xFF22303C));
    c.drawCircle(const Offset(150, 150), 90,
        Paint()..color = const Color(0xFF4C7A9B));
    final img = await rec.endRecording().toImage(300, 300);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    path = '/tmp/doodle-preview-photo.png';
    File(path).writeAsBytesSync(png!.buffer.asUint8List());
  });
  return path;
}

void main() {
  setUpAll(loadFonts);

  testWidgets('the Doodle shapes on the canvas', (tester) async {
    tester.view.physicalSize = const Size(1080, 2100);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final path = await photo(tester);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          fontFamily: 'Latin',
        ),
        home: PhotoEditorPage(path: path),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1500)));
    await tester.pump(const Duration(milliseconds: 300));

    // Doodle, then the square, then drag one out.
    await tester.tap(find.byIcon(Icons.edit).first);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.crop_square));
    await tester.pump();
    final canvas = tester.getRect(find.byType(CustomPaint).last);
    final a = canvas.center + const Offset(-90, -90);
    final b = canvas.center + const Offset(90, 90);
    final g = await tester.startGesture(a);
    await g.moveTo(b);
    await tester.pump();
    await g.up();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/doodle-shapes.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
