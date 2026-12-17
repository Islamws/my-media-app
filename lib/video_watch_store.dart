import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'video_watch_index.dart';
export 'video_watch_index.dart' show VideoVersion;

final videoWatch = VideoWatchStore();

class VideoWatchStore extends ChangeNotifier {
  final _index = VideoWatchIndex();
  Future<void>? _loading;
  Future<void> _write = Future<void>.value();
  File? _file;
  bool _dirty = false;
  bool _writing = false;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file = _file = File('${dir.path}/video_watch.json');
      if (await file.exists()) {
        _index.read(
          jsonDecode(await file.readAsString()) as Map<String, dynamic>,
        );
      }
    } catch (e) {
      debugPrint('Could not read video markers: $e');
    }
  }

  bool isNew(VideoVersion video) => _index.isNew(video);
  int? watchedPercent(VideoVersion video) => _index.watchedPercent(video);

  void discover(Iterable<VideoVersion> videos, {bool full = false}) =>
      _changed(_index.discover(videos, full: full));

  void relocated(Iterable<(VideoVersion, VideoVersion)> changes) {
    var changed = false;
    for (final (before, after) in changes) {
      if (_index.relocate(before, after)) changed = true;
    }
    _changed(changed);
  }

  void forget(Iterable<String> paths) => _changed(_index.forget(paths));

  void clearNew(Iterable<VideoVersion> videos) =>
      _changed(_index.clearNew(videos));

  void played(VideoVersion video, {int? percent}) =>
      _changed(_index.played(video, percent: percent));

  String? get lastPath => _index.lastPath;

  /// The one folder he played from last; the folders screen marks only this.
  String? get lastFolder => _index.lastFolder;

  /// A file in this path started playing.
  void playedFrom(String path) => _changed(_index.playedFrom(path));
  int? resumePosition(VideoVersion video) => _index.resumePosition(video);

  void remember(VideoVersion video, int position,
          {bool completed = false, bool notify = true}) =>
      _changed(_index.remember(video, position, completed: completed),
          notify: notify);

  void _changed(bool changed, {bool notify = true}) {
    if (!changed) return;
    if (notify) notifyListeners();
    _dirty = true;
    if (_writing) return;
    _writing = true;
    _write = _write.then((_) async {
      try {
        final file = _file;
        if (file == null) return;
        while (_dirty) {
          _dirty = false;
          final snapshot = _index.toJson();
          final text = await compute(jsonEncode, snapshot);
          final temp = File('${file.path}.tmp');
          await temp.writeAsString(text, flush: true);
          await temp.rename(file.path);
        }
      } catch (e) {
        debugPrint('Could not save video markers: $e');
      } finally {
        _writing = false;
      }
    });
  }
}
