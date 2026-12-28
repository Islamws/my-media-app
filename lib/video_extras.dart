import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// The playback speeds the player offers, slow to fast.
const videoSpeeds = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];

/// Subtitle files the player can load for a video.
const subtitleExtensions = {'.srt', '.vtt', '.ass', '.ssa', '.sub'};

/// Subtitle files in the video's own folder: the ones named like the video
/// first (Movie.srt, Movie.ar.srt), then the rest by name.
List<String> subtitleFilesNear(String videoPath, {List<String>? names}) {
  final slash = videoPath.lastIndexOf('/');
  if (slash < 0) return const [];
  final folder = videoPath.substring(0, slash);
  final video = videoPath.substring(slash + 1);
  final dot = video.lastIndexOf('.');
  final stem = (dot > 0 ? video.substring(0, dot) : video).toLowerCase();
  List<String> all;
  if (names != null) {
    all = names;
  } else {
    try {
      all = Directory(folder)
          .listSync()
          .whereType<File>()
          .map((f) => f.path.substring(f.path.lastIndexOf('/') + 1))
          .toList();
    } on FileSystemException {
      return const [];
    }
  }
  final subs = all.where((n) {
    final d = n.lastIndexOf('.');
    return d > 0 && subtitleExtensions.contains(n.substring(d).toLowerCase());
  }).toList();
  bool sameName(String n) => n.toLowerCase().startsWith('$stem.');
  subs.sort((a, b) {
    final sa = sameName(a), sb = sameName(b);
    if (sa != sb) return sa ? -1 : 1;
    return a.toLowerCase().compareTo(b.toLowerCase());
  });
  return [for (final n in subs) '$folder/$n'];
}

/// Where a saved frame goes, and its name: the video's name and the moment.
const videoFramesFolder = '/storage/emulated/0/Pictures/Mediora Frames';

String frameFileName(String videoPath, Duration at) {
  final name = videoPath.substring(videoPath.lastIndexOf('/') + 1);
  final dot = name.lastIndexOf('.');
  final stem = (dot > 0 ? name.substring(0, dot) : name)
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  String two(int n) => n.toString().padLeft(2, '0');
  final t = '${two(at.inHours)}.${two(at.inMinutes % 60)}.${two(at.inSeconds % 60)}';
  return '$stem $t.jpg';
}

/// The player's own switches, kept between visits. Both start off, so the
/// player behaves as it always did until he turns one on.
/// How the player turns the file into pictures. Auto is what it always did.
enum VideoDecoder { auto, hardware, software }

/// The value mpv's hwdec property takes for each choice; null leaves the
/// player's own default alone.
String? hwdecFor(VideoDecoder d) => switch (d) {
      VideoDecoder.auto => null,
      VideoDecoder.hardware => 'mediacodec-copy',
      VideoDecoder.software => 'no',
    };

/// How the player's controls look. Classic is the one it has always had.
enum VideoLook { classic, capsules, calm, cinema, sides }

/// What happens when a video plays to its end ("Repeat this video" still wins).
enum VideoEnd { next, stop, askDelete }

class VideoPrefs {
  static VideoEnd end = VideoEnd.next;
  static VideoLook look = VideoLook.classic;
  static bool badges = true;
  static bool repeat = false;
  static bool smallWindowOnHome = false;
  static VideoDecoder decoder = VideoDecoder.auto;
  static bool _loaded = false;
  static File? _file;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/video_prefs.json');
      if (await _file!.exists()) {
        final m = jsonDecode(await _file!.readAsString()) as Map;
        repeat = m['repeat'] == true;
        smallWindowOnHome = m['smallWindowOnHome'] == true;
        decoder = VideoDecoder.values.firstWhere((d) => d.name == m['decoder'],
            orElse: () => VideoDecoder.auto);
        look = VideoLook.values.firstWhere((d) => d.name == m['look'],
            orElse: () => VideoLook.classic);
        badges = m['badges'] != false;
        end = VideoEnd.values.firstWhere((d) => d.name == m['end'],
            orElse: () => VideoEnd.next);
      }
    } catch (_) {/* A bad file just means the defaults. */}
  }

  static Future<void> save() async {
    final f = _file;
    if (f == null) return;
    try {
      await f.writeAsString(jsonEncode(
          {'repeat': repeat, 'smallWindowOnHome': smallWindowOnHome, 'decoder': decoder.name,
           'look': look.name, 'badges': badges, 'end': end.name}));
    } catch (_) {}
  }

  static void resetForTest() {
    repeat = false;
    smallWindowOnHome = false;
    decoder = VideoDecoder.auto;
    look = VideoLook.classic;
    badges = true;
    end = VideoEnd.next;
    _loaded = false;
    _file = null;
  }
}

/// The small window over other apps (picture-in-picture).
class SmallWindow {
  static const _channel = MethodChannel('allinone/pip');
  static final _changes = StreamController<bool>.broadcast();
  static bool _listening = false;

  /// True while the video shows in the small window.
  static Stream<bool> get changes {
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') _changes.add(call.arguments == true);
      });
    }
    return _changes.stream;
  }

  static Future<bool> supported() async {
    try {
      return await _channel.invokeMethod<bool>('supported') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> enter(int width, int height) async {
    try {
      return await _channel.invokeMethod<bool>('enter', {'w': width, 'h': height}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Shrink into the small window when he presses Home while this plays.
  static Future<void> onHome(bool on, {int width = 16, int height = 9}) async {
    try {
      await _channel.invokeMethod('auto', {'on': on, 'w': width, 'h': height});
    } catch (_) {}
  }
}


// ------------------------------------------------------------ video details

/// What the playing file is, read from the player. Empty strings and zeros
/// mean the player did not say.
class VideoInfo {
  final String container, videoCodec, audioCodec, pixelFormat, gamma, hwdec;
  final String audioLang, fileName, subtitles;
  final int width, height, channels, sampleRate, videoKbps, audioKbps, dropped, fileBytes;
  final double fps;
  final Duration duration;
  const VideoInfo({
    this.container = '',
    this.videoCodec = '',
    this.audioCodec = '',
    this.pixelFormat = '',
    this.gamma = '',
    this.hwdec = '',
    this.audioLang = '',
    this.fileName = '',
    this.subtitles = '',
    this.width = 0,
    this.height = 0,
    this.channels = 0,
    this.sampleRate = 0,
    this.videoKbps = 0,
    this.audioKbps = 0,
    this.dropped = 0,
    this.fileBytes = 0,
    this.fps = 0,
    this.duration = Duration.zero,
  });

  /// The file's own kind, MP4 or MKV. The player names a whole family
  /// ("mov,mp4,m4a,3gp,3g2,mj2"), so the file's ending decides.
  String get format {
    final dot = fileName.lastIndexOf('.');
    if (dot > 0 && dot < fileName.length - 1 && fileName.length - dot <= 6) {
      return fileName.substring(dot + 1).toUpperCase();
    }
    final first = container.split(',').first.trim().toLowerCase();
    return switch (first) {
      '' => '',
      'matroska' => 'MKV',
      'mov' => 'MP4',
      'mpegts' => 'TS',
      _ => first.toUpperCase(),
    };
  }

  /// 4K, 1080p…, from the picture's size (the shorter side, so a portrait
  /// phone video reads right too).
  String get resolution {
    final long = width > height ? width : height;
    final short = width > height ? height : width;
    if (long == 0) return '';
    if (long >= 7000) return '8K';
    if (long >= 3400 || short >= 2000) return '4K';
    if (short >= 1300) return '1440p';
    if (short >= 1000 || long >= 1900) return '1080p';
    if (short >= 700 || long >= 1200) return '720p';
    if (short >= 470) return '480p';
    return '${short}p';
  }

  /// 8, 10 or 12, from the pixel format's name.
  int get bitDepth {
    final p = pixelFormat.toLowerCase();
    final m = RegExp(r'p(\d{2})(le|be)?$').firstMatch(p);
    if (m != null) return int.parse(m.group(1)!);
    if (p.contains('p010')) return 10;
    return p.isEmpty ? 0 : 8;
  }

  /// HDR10, HLG or nothing.
  String get hdr => switch (gamma.toLowerCase()) {
        'pq' => 'HDR10',
        'hlg' => 'HLG',
        _ => '',
      };

  String get channelsLabel => switch (channels) {
        0 => '',
        1 => 'Mono',
        2 => 'Stereo',
        6 => '5.1',
        8 => '7.1',
        _ => '$channels ch',
      };

  bool get hardware => hwdec.isNotEmpty && hwdec != 'no';

  /// The row of small labels under the title.
  List<String> badges({bool short = false}) => [
        if (!short && format.isNotEmpty) format,
        if (resolution.isNotEmpty) resolution,
        if (!short && fps >= 40) '${fps.round()}fps',
        if (videoCodec.isNotEmpty) shortCodec(videoCodec),
        if (audioCodec.isNotEmpty)
          short ? (channels > 2 ? channelsLabel : shortCodec(audioCodec))
              : [shortCodec(audioCodec), if (channels > 2) channelsLabel].join(' '),
        if (hdr.isNotEmpty) hdr,
        if (!short && bitDepth >= 10) '$bitDepth-bit',
      ];
}

/// The everyday name of a codec.
String shortCodec(String name) {
  final n = name.toLowerCase();
  if (n.startsWith('hevc') || n.contains('h265') || n.contains('h.265')) return 'H.265';
  if (n.startsWith('h264') || n.contains('avc')) return 'H.264';
  if (n.startsWith('av1')) return 'AV1';
  if (n.startsWith('vp9')) return 'VP9';
  if (n.startsWith('vp8')) return 'VP8';
  if (n.startsWith('mpeg4')) return 'MPEG-4';
  if (n.startsWith('mpeg2')) return 'MPEG-2';
  if (n.startsWith('eac3')) return 'E-AC3';
  if (n.startsWith('ac3')) return 'AC3';
  if (n.startsWith('aac')) return 'AAC';
  if (n.startsWith('truehd')) return 'TrueHD';
  if (n.startsWith('dts')) return 'DTS';
  if (n.startsWith('opus')) return 'Opus';
  if (n.startsWith('vorbis')) return 'Vorbis';
  if (n.startsWith('mp3')) return 'MP3';
  if (n.startsWith('flac')) return 'FLAC';
  return name.split(' ').first.toUpperCase();
}

/// Reads the details through [get] (the player's mpv property reader). A
/// property the player does not have just stays empty.
Future<VideoInfo> readVideoInfo(Future<String> Function(String name) get,
    {required String fileName, int fileBytes = 0}) async {
  Future<String> p(String name) async {
    try {
      final v = await get(name);
      return v == '(unavailable)' ? '' : v;
    } catch (_) {
      return '';
    }
  }

  int i(String v) => int.tryParse(v) ?? double.tryParse(v)?.round() ?? 0;
  double d(String v) => double.tryParse(v) ?? 0;
  var fps = d(await p('container-fps'));
  if (fps <= 0) fps = d(await p('estimated-vf-fps'));
  final subs = <String>[];
  final count = i(await p('track-list/count')).clamp(0, 60);
  for (var n = 0; n < count; n++) {
    if (await p('track-list/$n/type') != 'sub') continue;
    final lang = await p('track-list/$n/lang');
    final title = await p('track-list/$n/title');
    subs.add(title.isNotEmpty ? title : (lang.isNotEmpty ? lang : 'Track ${subs.length + 1}'));
  }
  return VideoInfo(
    container: await p('file-format'),
    videoCodec: await p('video-format'),
    audioCodec: await p('audio-codec-name'),
    pixelFormat: await p('video-params/pixelformat'),
    gamma: await p('video-params/gamma'),
    hwdec: await p('hwdec-current'),
    audioLang: await p('current-tracks/audio/lang'),
    fileName: fileName,
    subtitles: subs.join(' · '),
    width: i(await p('video-params/w')),
    height: i(await p('video-params/h')),
    channels: i(await p('audio-params/channel-count')),
    sampleRate: i(await p('audio-params/samplerate')),
    videoKbps: i(await p('video-bitrate')) ~/ 1000,
    audioKbps: i(await p('audio-bitrate')) ~/ 1000,
    dropped: i(await p('frame-drop-count')) + i(await p('decoder-frame-drop-count')),
    fileBytes: fileBytes > 0 ? fileBytes : i(await p('file-size')),
    fps: fps,
    duration: Duration(milliseconds: (d(await p('duration')) * 1000).round()),
  );
}

/// The details as plain lines, for the Copy button.
String videoInfoText(VideoInfo v) {
  String mb(int b) => b >= 1 << 30
      ? '${(b / (1 << 30)).toStringAsFixed(2)} GB'
      : '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  return [
    v.fileName,
    if (v.fileBytes > 0) 'Size: ${mb(v.fileBytes)}',
    if (v.format.isNotEmpty) 'Container: ${v.format}',
    if (v.width > 0) 'Video: ${v.width}x${v.height} ${v.resolution}',
    if (v.fps > 0) 'Frame rate: ${v.fps.toStringAsFixed(3)} fps',
    if (v.videoCodec.isNotEmpty) 'Video codec: ${shortCodec(v.videoCodec)} (${v.videoCodec})',
    if (v.bitDepth > 0) 'Bit depth: ${v.bitDepth}-bit${v.hdr.isEmpty ? '' : ' · ${v.hdr}'}',
    if (v.videoKbps > 0) 'Video bitrate: ${v.videoKbps} kbps',
    if (v.audioCodec.isNotEmpty) 'Audio: ${shortCodec(v.audioCodec)} ${v.channelsLabel}${v.sampleRate > 0 ? ' · ${v.sampleRate / 1000} kHz' : ''}',
    if (v.audioKbps > 0) 'Audio bitrate: ${v.audioKbps} kbps',
    if (v.audioLang.isNotEmpty) 'Audio language: ${v.audioLang}',
    if (v.subtitles.isNotEmpty) 'Subtitles: ${v.subtitles}',
    'Decoder: ${v.hardware ? 'Hardware (${v.hwdec})' : 'Software'}',
    'Dropped frames: ${v.dropped}',
  ].join('\n');
}

/// The address he typed for "Play from a link", cleaned up, or null when it
/// is not a web address the player can open.
String? videoLink(String typed) {
  var t = typed.trim();
  if (t.isEmpty) return null;
  if (!t.contains('://')) t = 'https://$t';
  final u = Uri.tryParse(t);
  if (u == null || u.host.isEmpty) return null;
  final scheme = u.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https' && scheme != 'rtsp' && scheme != 'rtmp') return null;
  return u.toString();
}
