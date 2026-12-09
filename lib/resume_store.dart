import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class ResumeStore {
  static Map<String, int> _data = {};
  static bool _loaded = false;
  static File? _file;

  static Future<void> load() async {
    if (_loaded) return;
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}/video_positions.json');
    try {
      if (await _file!.exists()) {
        final m = jsonDecode(await _file!.readAsString()) as Map;
        _data = m.map((k, v) => MapEntry(k as String, v as int));
      }
    } catch (_) {}
    _loaded = true;
    DebugLog.add('--- app start: ${_data.length} saved videos');
  }

  static int? get(String path) => _data[path];

  static Future<void> put(String path, Duration pos, Duration dur) async {
    final ms = pos.inMilliseconds;
    final total = dur.inMilliseconds;
    if (total <= 0) {
      DebugLog.add('save skipped: duration 0 (pos ${ms ~/ 1000}s)');
      return;
    }
    if (ms > total - 10000) {
      _data.remove(path); // finished: next time start from the beginning
      DebugLog.add('save: near end -> cleared');
    } else if (ms >= 5000) {
      if (_data[path] == null || (_data[path]! - ms).abs() > 2900) {
        DebugLog.add('save ${ms ~/ 1000}s');
      }
      _data[path] = ms;
    } else {
      // Near the start (or still loading): keep any saved spot as it is.
      return;
    }
    try {
      await _file?.writeAsString(jsonEncode(_data));
    } catch (e) {
      DebugLog.add('save FAILED to write: $e');
    }
  }
}

/// Small diagnostic log, shown from the bug icon in the video player, so we
/// can see on the phone why a video did or did not resume.
class DebugLog {
  static final List<String> lines = [];
  static File? _file;
  static final DateTime _t0 = DateTime.now();
  static Future<void> _pending = Future.value();

  static Future<void> _init() async {
    if (_file != null) return;
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}/video_debug_log.txt');
    try {
      if (await _file!.exists()) {
        final old = await _file!.readAsLines();
        final keep = old.skip(old.length > 150 ? old.length - 150 : 0).toList();
        lines.insertAll(0, keep);
        // Keep the file small: rewrite it with only the recent lines.
        await _file!.writeAsString(keep.isEmpty ? '' : '${keep.join('\n')}\n');
      }
    } catch (_) {}
  }

  static void add(String msg) {
    final ms = DateTime.now().difference(_t0).inMilliseconds;
    final line = '${(ms / 1000).toStringAsFixed(1)}s $msg';
    lines.add(line);
    if (lines.length > 200) lines.removeRange(0, lines.length - 200);
    // Chain writes so lines land in the file in order.
    _pending = _pending.then((_) async {
      try {
        await _init();
        await _file!.writeAsString('$line\n', mode: FileMode.append);
      } catch (_) {}
    });
  }
}
