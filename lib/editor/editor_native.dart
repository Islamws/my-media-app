import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'editor_model.dart';

const _ch = MethodChannel('allinone/editor');

class MediaInfo {
  final int durationMs;
  final int width;
  final int height;
  final bool hasAudio;
  const MediaInfo(this.durationMs, this.width, this.height, this.hasAudio);
}

/// Length, size and sound of a video or song.
Future<MediaInfo> mediaInfo(String path) async {
  try {
    final m = await _ch.invokeMapMethod<String, dynamic>('info', {'path': path});
    if (m != null) {
      return MediaInfo((m['durationMs'] as num).toInt(), (m['width'] as num).toInt(),
          (m['height'] as num).toInt(), m['hasAudio'] == true);
    }
  } on MissingPluginException {
    return _infoByPlayer(path);
  } catch (_) {}
  return _infoByPlayer(path);
}

/// Fallback: open the file in a hidden player and read what it reports.
Future<MediaInfo> _infoByPlayer(String path) async {
  final p = mk.Player();
  try {
    final durF = p.stream.duration
        .firstWhere((d) => d > Duration.zero)
        .timeout(const Duration(seconds: 8), onTimeout: () => Duration.zero);
    final wF = p.stream.width
        .firstWhere((w) => (w ?? 0) > 0)
        .timeout(const Duration(seconds: 8), onTimeout: () => 0);
    final hF = p.stream.height
        .firstWhere((h) => (h ?? 0) > 0)
        .timeout(const Duration(seconds: 8), onTimeout: () => 0);
    await p.open(mk.Media(path), play: false);
    final dur = await durF;
    final w = await wF ?? 0;
    final h = await hF ?? 0;
    return MediaInfo(dur.inMilliseconds, w, h, true);
  } catch (_) {
    return const MediaInfo(0, 0, 0, true);
  } finally {
    await p.dispose();
  }
}

/// Width and height of a photo, without decoding all of it.
Future<(int, int)> imageSize(String path) async {
  try {
    final buf = await ui.ImmutableBuffer.fromFilePath(path);
    final d = await ui.ImageDescriptor.encoded(buf);
    final r = (d.width, d.height);
    d.dispose();
    buf.dispose();
    return r;
  } catch (_) {
    return (1080, 1920);
  }
}

/// Thumbnails along a whole video: [count] frames, evenly spaced.
class FrameStrip {
  final List<String> paths;
  final int durationMs;
  const FrameStrip(this.paths, this.durationMs);

  /// The frame closest to [ms] of the source video ('' if none).
  String at(int ms) {
    if (paths.isEmpty) return '';
    final i = (ms / durationMs * paths.length).floor().clamp(0, paths.length - 1);
    return paths[i];
  }
}

final Map<String, Future<FrameStrip>> _strips = {};

Future<FrameStrip> frameStrip(String path, int durationMs, {int count = 30}) =>
    _strips.putIfAbsent('$path|$count', () => _makeStrip(path, durationMs, count));

Future<FrameStrip> _makeStrip(String path, int durationMs, int count) async {
  try {
    final dir = '${(await editorDir()).path}/thumbs/${path.hashCode.toUnsigned(32)}_${durationMs}_$count';
    final step = durationMs / count;
    final times = [for (var i = 0; i < count; i++) (step * i + step / 2).round()];
    final r = await _ch.invokeListMethod<String>(
        'frames', {'path': path, 'times': times, 'outDir': dir, 'size': 160});
    return FrameStrip(r ?? const [], durationMs);
  } catch (_) {
    return FrameStrip(const [], durationMs);
  }
}

/// One small picture of a video (for pickers and drafts).
Future<String> videoThumb(String path) async {
  try {
    final dir = '${(await editorDir()).path}/thumbs/one_${path.hashCode.toUnsigned(32)}';
    final r = await _ch.invokeListMethod<String>(
        'frames', {'path': path, 'times': [1000], 'outDir': dir, 'size': 256});
    return (r == null || r.isEmpty) ? '' : r.first;
  } catch (_) {
    return '';
  }
}

/// Starts the export; completes with null when done or an error message.
Future<String?> exportVideo(String specJson) async {
  try {
    final r = await _ch.invokeMethod<String>('export', {'spec': specJson});
    return r == 'ok' ? null : (r ?? 'Unknown error');
  } on MissingPluginException {
    return 'Export works on the phone only.';
  } catch (e) {
    return '$e';
  }
}

/// 0..100, or -1 when nothing is exporting.
Future<int> exportProgress() async {
  try {
    return await _ch.invokeMethod<int>('progress') ?? -1;
  } catch (_) {
    return -1;
  }
}

Future<void> cancelExport() async {
  try {
    await _ch.invokeMethod('cancel');
  } catch (_) {}
}

Future<void> mediaScan(String path) async {
  try {
    await const MethodChannel('allinone/convert').invokeMethod('mediaScan', {'paths': [path]});
  } catch (_) {}
}

bool fileExists(String p) => p.isNotEmpty && File(p).existsSync();

/// A video's picture (a frame ~10% in, so it isn't a black intro) and length.
class Poster {
  final String image; // '' if none
  final int durationMs;
  const Poster(this.image, this.durationMs);
}

final Map<String, Future<Poster>> _posters = {};

Future<Poster> videoPoster(String path) => _posters.putIfAbsent(path, () => _makePoster(path));

Future<Poster> _makePoster(String path) async {
  try {
    final st = File(path).statSync();
    final dir = '${(await editorDir()).path}/posters/'
        '${path.hashCode.toUnsigned(32)}_${st.size}_${st.modified.millisecondsSinceEpoch}';
    final cached = File('$dir/f0.jpg');
    final meta = File('$dir/len');
    if (cached.existsSync() && meta.existsSync()) {
      return Poster(cached.path, int.tryParse(meta.readAsStringSync()) ?? 0);
    }
    final m = await _ch.invokeMapMethod<String, dynamic>('info', {'path': path});
    final dur = (m?['durationMs'] as num?)?.toInt() ?? 0;
    final at = (dur * 0.1).clamp(0, 20000).round();
    final r = await _ch.invokeListMethod<String>(
        'frames', {'path': path, 'times': [at], 'outDir': dir, 'size': 400});
    final img = (r == null || r.isEmpty) ? '' : r.first;
    if (img.isNotEmpty) await meta.writeAsString('$dur');
    return Poster(img, dur);
  } catch (_) {
    _posters.remove(path); // try again next time
    return const Poster('', 0);
  }
}

/// Saves the sound of a video as an MP3. Null when done, else the error.
/// Progress comes from [exportProgress]; [cancelExport] stops it.
Future<String?> extractMp3(String path, String out,
    {int startMs = 0, int endMs = 0, int kbps = 192}) async {
  try {
    final r = await _ch.invokeMethod<String>(
        'mp3', {'path': path, 'out': out, 'startMs': startMs, 'endMs': endMs, 'kbps': kbps});
    return r == 'ok' ? null : (r ?? 'Unknown error');
  } on MissingPluginException {
    return 'This works on the phone only.';
  } catch (e) {
    return '$e';
  }
}
