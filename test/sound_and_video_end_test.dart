import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:all_in_one/music_sound.dart';
import 'package:all_in_one/photos_page.dart' show photoMapUri, photoMapWebUrl;
import 'package:all_in_one/video_extras.dart';

void main() {
  group('fade between songs', () {
    const song = Duration(minutes: 3);
    double at(int ms, {Duration? d = song, int s = 4}) =>
        fadeVolume(position: Duration(milliseconds: ms), duration: d, seconds: s);

    test('off means full volume all the way', () {
      expect(at(0, s: 0), 1);
      expect(at(179900, s: 0), 1);
    });
    test('fades in over the first half of the span', () {
      expect(at(0), 0);
      expect(at(1000), closeTo(0.5, 0.001));
      expect(at(2000), 1);
    });
    test('fades out over the last seconds', () {
      expect(at(178000), closeTo(0.5, 0.001));
      expect(at(180000), 0);
      expect(at(170000), 1);
    });
    test('a live stream never fades out, and a tiny clip never fades', () {
      expect(at(600000, d: null), 1);
      expect(at(0, d: const Duration(seconds: 10)), 1);
    });
  });

  test('sound choices start off and survive a round trip', () {
    final a = MusicSound();
    expect(a.evenVolume, isFalse);
    expect(a.fadeSeconds, 0);
    expect(a.skipSilence, isFalse);
    a
      ..evenVolume = true
      ..fadeSeconds = 6
      ..skipSilence = true;
    final b = MusicSound()..fromJson(a.toJson());
    expect(b.toJson(), a.toJson());
    expect((MusicSound()..fromJson({'fadeSeconds': 99})).fadeSeconds, 0);
  });

  test('when a video ends: next by default, saved by name', () {
    VideoPrefs.resetForTest();
    expect(VideoPrefs.end, VideoEnd.next);
    final src = File('lib/video_extras.dart').readAsStringSync();
    expect(src, contains("'end': end.name"));
    final page = File('lib/video_player_page.dart').readAsStringSync();
    expect(page, contains('_afterEnd();'));
    expect(page, contains('binPaths(context, [path])'));
  });

  test('play from a link accepts web addresses only', () {
    expect(videoLink('  https://example.com/a.mp4 '), 'https://example.com/a.mp4');
    expect(videoLink('example.com/live.m3u8'), 'https://example.com/live.m3u8');
    expect(videoLink('http://x.org/v'), 'http://x.org/v');
    expect(videoLink(''), isNull);
    expect(videoLink('file:///sdcard/a.mp4'), isNull);
    expect(videoLink('javascript:alert(1)'), isNull);
  });

  test('a photo place opens in a map app, or Google Maps', () {
    expect(photoMapUri(30.0444, 31.2357), 'geo:30.044400,31.235700?q=30.044400,31.235700');
    expect(photoMapWebUrl(-1.5, 2), contains('query=-1.500000,2.000000'));
  });

  test('even volume asks Android for dynamics processing on 9 and newer', () {
    final kt = File('tools/patch_android.py').readAsStringSync();
    expect(kt, contains('"level" ->'));
    expect(kt, contains('DynamicsProcessing(0, session, config)'));
    expect(kt, contains('SDK_INT >= 28'));
  });
}
