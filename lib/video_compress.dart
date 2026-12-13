import 'dart:math' as math;

/// Rough bits per pixel per frame for the three quality choices.
const _bitsPerPixel = [0.10, 0.07, 0.045];

/// What the source video costs per second, audio taken off.
int sourceVideoBitrate({required int fileSize, required int durationMs}) {
  if (durationMs <= 0 || fileSize <= 0) return 8000000;
  final bits = (fileSize * 8 / (durationMs / 1000)) - 160000;
  return bits.clamp(200000, 40000000).round();
}

/// The bitrate to ask the encoder for when compressing. It keeps the picture
/// size and frame rate, and always lands below what the video already uses so
/// the result cannot come out bigger.
int compressBitrate({
  required int width,
  required int height,
  required int sourceBitrate,
  required int quality,
  int fps = 30,
}) {
  final bpp = _bitsPerPixel[quality.clamp(0, _bitsPerPixel.length - 1)];
  final wanted = (width * height * fps * bpp).round();
  final cap = (sourceBitrate * 0.8).round();
  return math.max(350000, math.min(wanted, cap));
}
