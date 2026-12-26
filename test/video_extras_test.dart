import 'dart:io';

import 'package:all_in_one/video_extras.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('subtitle files named like the video come first', () {
    final found = subtitleFilesNear('/v/Movie.mp4', names: [
      'Other.srt', 'Movie.mp4', 'movie.ar.srt', 'notes.txt', 'Movie.en.VTT', 'a.ass',
    ]);
    expect(found, ['/v/movie.ar.srt', '/v/Movie.en.VTT', '/v/a.ass', '/v/Other.srt']);
    expect(subtitleFilesNear('/v/Clip.mkv', names: ['Clip.mkv', 'x.mp3']), isEmpty);
  });

  test('a saved frame is named after the video and the moment', () {
    expect(frameFileName('/v/My: film.mp4', const Duration(hours: 1, minutes: 2, seconds: 3)),
        'My_ film 01.02.03.jpg');
  });

  test('new switches start off and speeds keep normal', () {
    VideoPrefs.resetForTest();
    expect(VideoPrefs.repeat, isFalse);
    expect(VideoPrefs.smallWindowOnHome, isFalse);
    expect(VideoPrefs.decoder, VideoDecoder.auto);
    expect(hwdecFor(VideoDecoder.auto), isNull, reason: 'auto keeps the player as it was');
    expect(hwdecFor(VideoDecoder.software), 'no');
    expect(videoSpeeds, containsAll([0.5, 1.0, 2.0]));
    expect(videoSpeeds.first, lessThan(0.5));
    expect(videoSpeeds.last, greaterThan(2.0));
  });

  test('the player and Android are wired for the small window', () {
    final patch = File('tools/patch_android.py').readAsStringSync();
    expect(patch, contains('android:supportsPictureInPicture="true"'));
    expect(patch, contains('"allinone/pip"'));
    expect(patch, contains('onPictureInPictureModeChanged'));
    final page = File('lib/video_player_page.dart').readAsStringSync();
    expect(page, contains('SmallWindow.onHome(false)'),
        reason: 'leaving the player stops Home from shrinking other screens');
    expect(page, contains('if (VideoPrefs.repeat)'));
    expect(page, contains('mk.SubtitleTrack.uri('));
    expect(page, contains('_vp.screenshot('));
  });
}
