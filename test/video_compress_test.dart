import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/video_compress.dart';

void main() {
  test('a heavy 1080p video gets a much lower bitrate', () {
    // 100 MB in 45 seconds.
    final source = sourceVideoBitrate(fileSize: 100 * 1024 * 1024, durationMs: 45000);
    expect(source, greaterThan(15000000));
    final target = compressBitrate(
        width: 1920, height: 1080, sourceBitrate: source, quality: 0);
    expect(target, lessThan(source));
    expect(target, lessThanOrEqualTo((source * 0.8).round()));
  });

  test('a light video is never given a bigger bitrate', () {
    // 100 MB spread over 20 minutes: about 700 kbps.
    final source = sourceVideoBitrate(fileSize: 100 * 1024 * 1024, durationMs: 1200000);
    expect(source, lessThan(1000000));
    final target = compressBitrate(
        width: 1920, height: 1080, sourceBitrate: source, quality: 0);
    expect(target, lessThan(source));
  });

  test('a tiny bitrate still leaves something to encode', () {
    final target = compressBitrate(
        width: 640, height: 360, sourceBitrate: 250000, quality: 2);
    expect(target, greaterThanOrEqualTo(350000));
  });

  test('higher quality asks for more than lower quality', () {
    int at(int q) => compressBitrate(
        width: 1280, height: 720, sourceBitrate: 20000000, quality: q);
    expect(at(0), greaterThan(at(1)));
    expect(at(1), greaterThan(at(2)));
  });

  test('an unknown duration falls back to a sane source bitrate', () {
    expect(sourceVideoBitrate(fileSize: 0, durationMs: 0), 8000000);
  });
}
