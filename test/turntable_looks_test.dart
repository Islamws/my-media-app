import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_in_one/now_playing_page.dart';
import 'package:all_in_one/player_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

/// The four turntable looks are built at two phone sizes without errors or
/// overflow. With SHOTS set, each is saved as a picture to look at.
void main() {
  final shots = Platform.environment['SHOTS'];

  setUpAll(() async {
    if (shots == null) return;
    Future<ByteData> read(String p) async => File(p).readAsBytesSync().buffer.asByteData();
    final latin = FontLoader('Latin')..addFont(read('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'));
    await latin.load();
    final icons = Platform.environment['ICONS'];
    if (icons != null && File(icons).existsSync()) {
      final m = FontLoader('MaterialIcons')..addFont(read(icons));
      await m.load();
    }
  });

  for (final style in [PlayerStyle.dial, PlayerStyle.boxy, PlayerStyle.cassette, PlayerStyle.ring]) {
    for (final size in [const Size(1080, 2400), const Size(720, 1280)]) {
      testWidgets('${style.name} at ${size.width.round()}x${size.height.round()}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = size.width > 1000 ? 3 : 2;
        addTearDown(tester.view.reset);
        await tester.runAsync(() => playerStyleStore.set(style));
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(fontFamily: shots == null ? null : 'Latin', useMaterial3: true, brightness: Brightness.dark),
            home: const NowPlayingPage(),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        if (shots != null) {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            File('$shots/${style.name}-${size.width.round()}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
          });
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
