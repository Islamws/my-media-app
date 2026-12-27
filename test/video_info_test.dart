import 'dart:io';

import 'package:all_in_one/video_extras.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the picture size reads as 4K, 1080p, 720p', () {
    expect(const VideoInfo(width: 3840, height: 2160).resolution, '4K');
    expect(const VideoInfo(width: 1920, height: 1080).resolution, '1080p');
    expect(const VideoInfo(width: 1920, height: 800).resolution, '1080p', reason: 'a wide film is still 1080p');
    expect(const VideoInfo(width: 1080, height: 1920).resolution, '1080p', reason: 'a phone video standing up');
    expect(const VideoInfo(width: 1280, height: 720).resolution, '720p');
    expect(const VideoInfo().resolution, '');
  });

  test('bit depth, HDR and channels', () {
    expect(const VideoInfo(pixelFormat: 'yuv420p10').bitDepth, 10);
    expect(const VideoInfo(pixelFormat: 'yuv420p10le').bitDepth, 10);
    expect(const VideoInfo(pixelFormat: 'p010').bitDepth, 10);
    expect(const VideoInfo(pixelFormat: 'yuv420p').bitDepth, 8);
    expect(const VideoInfo(gamma: 'pq').hdr, 'HDR10');
    expect(const VideoInfo(gamma: 'hlg').hdr, 'HLG');
    expect(const VideoInfo(gamma: 'bt.1886').hdr, '');
    expect(const VideoInfo(channels: 6).channelsLabel, '5.1');
    expect(const VideoInfo(channels: 2).channelsLabel, 'Stereo');
  });

  test('the kind of file is the one it is, not the whole family', () {
    expect(const VideoInfo(container: 'mov,mp4,m4a,3gp,3g2,mj2', fileName: 'ep 16.mp4').format, 'MP4');
    expect(const VideoInfo(container: 'mov,mp4,m4a,3gp,3g2,mj2', fileName: 'clip').format, 'MP4');
    expect(const VideoInfo(container: 'matroska,webm', fileName: 'film.mkv').format, 'MKV');
  });

  test('codecs get their everyday names', () {
    expect(shortCodec('hevc'), 'H.265');
    expect(shortCodec('h264'), 'H.264');
    expect(shortCodec('av1'), 'AV1');
    expect(shortCodec('eac3'), 'E-AC3');
    expect(shortCodec('aac'), 'AAC');
  });

  test('the labels under the title', () {
    const v = VideoInfo(
        container: 'matroska,webm',
        width: 1920,
        height: 1080,
        fps: 59.94,
        videoCodec: 'hevc',
        audioCodec: 'aac',
        channels: 6,
        gamma: 'pq',
        pixelFormat: 'yuv420p10');
    expect(v.badges(), ['MKV', '1080p', '60fps', 'H.265', 'AAC 5.1', 'HDR10', '10-bit']);
    expect(v.badges(short: true), ['1080p', 'H.265', '5.1', 'HDR10']);
  });

  test('details are read from the player, and a missing one stays empty', () async {
    final props = {
      'file-format': 'mp4',
      'video-format': 'h264',
      'video-params/w': '1280',
      'video-params/h': '720',
      'container-fps': '30.000',
      'audio-codec-name': 'aac',
      'audio-params/channel-count': '2',
      'audio-params/samplerate': '48000',
      'video-bitrate': '2500000',
      'hwdec-current': 'mediacodec',
      'track-list/count': '2',
      'track-list/1/type': 'sub',
      'track-list/1/lang': 'ara',
    };
    final v = await readVideoInfo((n) async {
      final value = props[n];
      if (value == null) throw Exception('no $n');
      return value;
    }, fileName: 'a.mp4', fileBytes: 1000);
    expect(v.resolution, '720p');
    expect(v.fps, 30);
    expect(v.videoKbps, 2500);
    expect(v.hardware, isTrue);
    expect(v.subtitles, 'ara');
    expect(v.hdr, '');
    expect(videoInfoText(v), contains('Decoder: Hardware (mediacodec)'));
  });

  test('the player keeps its classic look until he picks another', () {
    VideoPrefs.resetForTest();
    expect(VideoPrefs.look, VideoLook.classic);
    expect(VideoPrefs.badges, isTrue);
    final page = File('lib/video_player_page.dart').readAsStringSync();
    expect(page, contains('_locked ? _lockOverlay() : _lookOverlay()'));
    final looks = File('lib/video_looks.dart').readAsStringSync();
    expect(looks, contains('VideoLook.classic => _controlsOverlay()'));
  });
}
