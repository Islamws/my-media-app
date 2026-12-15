import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Three directions for the Now Playing screen, drawn at phone size so they can
/// be looked at and chosen between before anything is built.
///
/// The background is a stand-in for his own picture (the app keeps no copy of
/// it), the accent is the app's purple/pink, and the control set is the one the
/// player already has: shuffle, previous, play/pause, next, repeat, queue,
/// lyrics, sleep timer, speed.

const purple = Color(0xFF6C4DFF);
const pink = Color(0xFFE256B8);
const artGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF3B2B6B), purple, pink],
);

Widget background() => const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF14263A), Color(0xFF2A4A55), Color(0xFF0E1A22)],
        ),
      ),
    );

Widget art({double radius = 28}) => ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        decoration: const BoxDecoration(gradient: artGradient),
        child: const Center(
          child: Icon(Icons.music_note_rounded, color: Colors.white70, size: 64),
        ),
      ),
    );

Widget seek({double thickness = 4, Color tint = Colors.white}) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(children: [
          Container(height: thickness, color: tint.withValues(alpha: 0.22)),
          FractionallySizedBox(
            widthFactor: 0.38,
            child: Container(
              height: thickness,
              decoration: const BoxDecoration(
                  gradient: LinearGradient(colors: [purple, pink])),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        const Row(children: [
          Text('1:42', style: TextStyle(color: Colors.white70, fontSize: 12)),
          Spacer(),
          Text('4:36', style: TextStyle(color: Colors.white54, fontSize: 12)),
        ]),
      ],
    );

Widget icon(IconData i, {double size = 24, Color color = Colors.white}) =>
    Icon(i, size: size, color: color);

// --------------------------------------------------------------- concept A
Widget conceptA() => Stack(fit: StackFit.expand, children: [
      background(),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
        child: Column(children: [
          Row(children: [
            icon(Icons.keyboard_arrow_down, size: 28),
            const Spacer(),
            const Text('PLAYING FROM ALBUM',
                style: TextStyle(color: Colors.white54, fontSize: 11, letterSpacing: 1.2)),
            const Spacer(),
            icon(Icons.queue_music, size: 24),
          ]),
          const SizedBox(height: 18),
          Expanded(child: Center(child: AspectRatio(aspectRatio: 1, child: art(radius: 34)))),
          const SizedBox(height: 22),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('ليلة سقوط بغداد',
                style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 4),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('Baghdad Nights · الدحيح',
                style: TextStyle(color: Colors.white60, fontSize: 14)),
          ),
          const SizedBox(height: 18),
          seek(),
          const SizedBox(height: 14),
          // the app's floating pill, holding the transport
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF2B2930).withValues(alpha: 0.86),
              borderRadius: BorderRadius.circular(40),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              icon(Icons.shuffle, size: 22, color: Colors.white60),
              icon(Icons.skip_previous_rounded, size: 34),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(gradient: artGradient, shape: BoxShape.circle),
                child: icon(Icons.pause_rounded, size: 30),
              ),
              icon(Icons.skip_next_rounded, size: 34),
              icon(Icons.repeat, size: 22, color: Colors.white60),
            ]),
          ),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            icon(Icons.lyrics_outlined, size: 22, color: Colors.white60),
            icon(Icons.bedtime_outlined, size: 22, color: Colors.white60),
            icon(Icons.speed, size: 22, color: Colors.white60),
            icon(Icons.queue_music, size: 22, color: Colors.white60),
          ]),
        ]),
      ),
    ]);

// --------------------------------------------------------------- concept B
Widget conceptB() => Stack(fit: StackFit.expand, children: [
      // full-bleed art, darkened, so the whole screen is the cover
      art(radius: 0),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x99000000), Color(0xCC000000), Color(0xF2000000)],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
        child: Column(children: [
          Row(children: [
            icon(Icons.keyboard_arrow_down, size: 28),
            const Spacer(),
            icon(Icons.more_horiz, size: 24),
          ]),
          const Spacer(),
          const Text('الدحيح', style: TextStyle(color: Colors.white70, fontSize: 13, letterSpacing: 2)),
          const SizedBox(height: 10),
          const Text('Ya Msafer Wahdak',
              style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('يا مسافر وحدك',
              style: TextStyle(color: Colors.white70, fontSize: 17)),
          const SizedBox(height: 26),
          // glass panel with everything inside it
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Column(children: [
              seek(thickness: 3),
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                icon(Icons.shuffle, size: 20, color: Colors.white60),
                icon(Icons.skip_previous_rounded, size: 32),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: const Icon(Icons.pause_rounded, size: 28, color: Colors.black87),
                ),
                icon(Icons.skip_next_rounded, size: 32),
                icon(Icons.repeat, size: 20, color: Colors.white60),
              ]),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                icon(Icons.lyrics_outlined, size: 20, color: Colors.white54),
                icon(Icons.queue_music, size: 20, color: Colors.white54),
                icon(Icons.bedtime_outlined, size: 20, color: Colors.white54),
                icon(Icons.speed, size: 20, color: Colors.white54),
              ]),
            ]),
          ),
        ]),
      ),
    ]);

// --------------------------------------------------------------- concept C
Widget conceptC() => Stack(fit: StackFit.expand, children: [
      background(),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            icon(Icons.keyboard_arrow_down, size: 28),
            const SizedBox(width: 10),
            const Text('Now playing',
                style: TextStyle(color: Colors.white70, fontSize: 15)),
            const Spacer(),
            icon(Icons.speed, size: 22, color: Colors.white60),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            SizedBox(width: 92, height: 92, child: art(radius: 16)),
            const SizedBox(width: 16),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('ليلة سقوط بغداد',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
                SizedBox(height: 4),
                Text('Baghdad Nights',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                SizedBox(height: 2),
                Text('الدحيح · New Media Academy',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white54, fontSize: 12)),
              ]),
            ),
          ]),
          const SizedBox(height: 26),
          // a wide progress band, easy to hit with a thumb
          Container(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(children: [
              seek(thickness: 10),
            ]),
          ),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: _labelled(Icons.shuffle, 'Shuffle', Colors.white54)),
            Expanded(child: _labelled(Icons.skip_previous_rounded, 'Previous', Colors.white, big: true)),
            Expanded(child: _labelled(Icons.pause_rounded, 'Pause', Colors.white, big: true, filled: true)),
            Expanded(child: _labelled(Icons.skip_next_rounded, 'Next', Colors.white, big: true)),
            Expanded(child: _labelled(Icons.repeat, 'Repeat', Colors.white54)),
          ]),
          const SizedBox(height: 26),
          // The empty middle earns its place: the lyrics he is hearing, with
          // the line being sung in full brightness.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('LYRICS', style: TextStyle(color: Colors.white38, fontSize: 10, letterSpacing: 1.6)),
              SizedBox(height: 12),
              Text('على رصيف الذكريات، أنتظر صوتك', style: TextStyle(color: Colors.white, fontSize: 16, height: 1.5)),
              SizedBox(height: 8),
              Text('على رصيف الذكريات، أنتظر صوتك', style: TextStyle(color: Colors.white38, fontSize: 16, height: 1.5)),
              SizedBox(height: 8),
              Text('وأقول للشمس تعالي', style: TextStyle(color: Colors.white38, fontSize: 16, height: 1.5)),
            ]),
          ),
          const Spacer(),
          Wrap(spacing: 10, runSpacing: 10, children: [
            _chip(Icons.queue_music, 'Queue'),
            _chip(Icons.lyrics_outlined, 'Lyrics'),
            _chip(Icons.bedtime_outlined, 'Sleep timer'),
            _chip(Icons.speed, '1.0× speed'),
          ]),
        ]),
      ),
    ]);

Widget _labelled(IconData i, String label, Color color,
        {bool big = false, bool filled = false}) =>
    Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: EdgeInsets.all(filled ? 14 : (big ? 8 : 6)),
        decoration: filled
            ? const BoxDecoration(gradient: artGradient, shape: BoxShape.circle)
            : null,
        child: icon(i, size: big ? 32 : 22, color: filled ? Colors.white : color),
      ),
      const SizedBox(height: 6),
      Text(label, style: TextStyle(color: color.withValues(alpha: 0.9), fontSize: 10)),
    ]);

Widget _chip(IconData i, String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        icon(i, size: 16, color: Colors.white70),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]),
    );

Future<void> shoot(WidgetTester tester, Widget child, String name) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(RepaintBoundary(
    key: key,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'Latin',
          fontFamilyFallback: const ['Arabic'],
        ),
        home: Scaffold(backgroundColor: Colors.black, body: child),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: '$name must not overflow');
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('/downloads/now-playing-$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Real fonts, so the Arabic and Latin titles are readable in the picture.
/// Latin from DejaVu, Arabic from Noto, both already on this machine.
Future<void> loadFonts() async {
  Future<ByteData> read(String path) async =>
      File(path).readAsBytesSync().buffer.asByteData();
  final latin = FontLoader('Latin')
    ..addFont(read('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'))
    ..addFont(read('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'));
  await latin.load();
  final arabic = FontLoader('Arabic')
    ..addFont(read('/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf'));
  await arabic.load();
  // The app's own icon font, from the Flutter SDK, so the controls are the
  // real glyphs instead of empty boxes.
  const icons = '/home/sandbox/fl2/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(icons).existsSync()) {
    final material = FontLoader('MaterialIcons')..addFont(read(icons));
    await material.load();
  }
}

void main() {
  setUpAll(loadFonts);
  testWidgets('concept A: the floating bar', (t) => shoot(t, conceptA(), 'a-bar'));
  testWidgets('concept B: full-bleed cover', (t) => shoot(t, conceptB(), 'b-cover'));
  testWidgets('concept C: the studio', (t) => shoot(t, conceptC(), 'c-studio'));
}
