import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Makes a real JPEG-free picture of [w]x[h] and writes it as a PNG, which the
/// test engine decodes exactly like a phone would decode a photo.
Future<Uint8List> _picture(int w, int h) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()..color = const Color(0xFF3366CC);
  canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), paint);
  paint.color = const Color(0xFFCC6633);
  for (var i = 0; i < 40; i++) {
    canvas.drawCircle(Offset((i * 97) % w.toDouble(), (i * 53) % h.toDouble()),
        w / 20, paint);
  }
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<Duration> _timeDecode(Uint8List bytes, {int? target}) async {
  final watch = Stopwatch()..start();
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = target == null
      ? await ui.instantiateImageCodecFromBuffer(buffer)
      : await ui.instantiateImageCodecWithSize(buffer,
          getTargetSize: (w, h) => ui.TargetImageSize(width: target, height: target));
  final frame = await codec.getNextFrame();
  frame.image.dispose();
  codec.dispose();
  watch.stop();
  return watch.elapsed;
}

void main() {
  test('a tile-sized picture is far cheaper to decode than the full photo', () async {
    final big = await _picture(4000, 3000); // a 12-megapixel photo
    final small = await _picture(400, 300); // what the thumbnail pipeline stores

    final full = await _timeDecode(big);
    final downsampled = await _timeDecode(big, target: 400);
    final thumb = await _timeDecode(small);

    // Printed so the numbers can be read out of the test log.
    debugPrint('decode 12MP: ${full.inMilliseconds} ms');
    debugPrint('decode 12MP at 400px: ${downsampled.inMilliseconds} ms');
    debugPrint('decode 400px thumbnail: ${thumb.inMilliseconds} ms');

    // A stored thumbnail is far cheaper than decoding the photo, and asking
    // the codec to shrink a photo it still has to decode in full saves
    // nothing, which is exactly why the app keeps small copies on disk.
    expect(thumb.inMicroseconds * 5, lessThan(full.inMicroseconds));
    expect(downsampled.inMicroseconds, greaterThan(thumb.inMicroseconds * 5));
  });

}
