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

class VideoPrefs {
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
      }
    } catch (_) {/* A bad file just means the defaults. */}
  }

  static Future<void> save() async {
    final f = _file;
    if (f == null) return;
    try {
      await f.writeAsString(jsonEncode(
          {'repeat': repeat, 'smallWindowOnHome': smallWindowOnHome, 'decoder': decoder.name}));
    } catch (_) {}
  }

  static void resetForTest() {
    repeat = false;
    smallWindowOnHome = false;
    decoder = VideoDecoder.auto;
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
