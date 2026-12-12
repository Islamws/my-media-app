import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

typedef VideoPoint = ({String name, int ms});
final videoBookmarks = VideoBookmarks();

class VideoBookmarks {
  final _saved = <String, List<VideoPoint>>{};
  File? _file;
  Future<void>? _loaded;
  Future<void> _writes = Future<void>.value();
  Future<void> load() => _loaded ??= _load();
  Future<void> _load() async {
    try {
      _file = File(
          '${(await getApplicationSupportDirectory()).path}/video_bookmarks.json');
      if (!await _file!.exists()) return;
      final data =
          jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
      for (final e in data.entries) {
        _saved[e.key] = [
          for (final p in e.value as List)
            (name: p[0] as String, ms: p[1] as int)
        ];
      }
    } catch (_) {}
  }

  List<VideoPoint> of(String key) => List.of(_saved[key] ?? const []);
  void add(String key, VideoPoint point) {
    final list = _saved.putIfAbsent(key, () => []);
    list.add(point);
    list.sort((a, b) => a.ms.compareTo(b.ms));
    _save();
  }

  void remove(String key, VideoPoint point) {
    _saved[key]?.remove(point);
    _save();
  }

  void _save() {
    final file = _file;
    if (file == null) return;
    _writes = _writes.then((_) async {
      try {
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(_saved.map((key, list) =>
            MapEntry(key, list.map((p) => [p.name, p.ms]).toList()))));
        await tmp.rename(file.path);
      } catch (_) {}
    });
  }
}
