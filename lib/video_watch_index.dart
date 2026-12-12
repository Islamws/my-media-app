/// Pure in-memory video status. File identity is path + version; size helps
/// distinguish replacements and conservatively match renames seen on a rescan.
typedef VideoVersion = ({String path, int modified, int size});

class VideoWatchIndex {
  bool seeded = false;
  final _entries = <String, VideoWatchEntry>{};

  VideoWatchEntry? entry(VideoVersion video) {
    final saved = _entries[video.path];
    return saved?.modified == video.modified && saved?.size == video.size
        ? saved
        : null;
  }

  bool isNew(VideoVersion video) => entry(video)?.isNew ?? false;
  int? watchedPercent(VideoVersion video) => entry(video)?.watchedPercent;

  bool discover(Iterable<VideoVersion> videos, {bool full = false}) {
    if (!seeded && !full) return false;
    final isInitial = !seeded;
    seeded = true;
    var changed = isInitial;
    final incoming = [
      for (final video in videos)
        if (entry(video) == null) video,
    ];
    if (full && !isInitial) {
      final candidates = [
        for (final v in videos)
          if (entry(v) == null || isNew(v)) v
      ];
      final paths = videos.map((v) => v.path).toSet();
      final gone = <(int, int), List<String>>{};
      final added = <(int, int), int>{};
      for (final old in _entries.entries) {
        if (!paths.contains(old.key)) {
          (gone[(old.value.modified, old.value.size)] ??= []).add(old.key);
        }
      }
      for (final v in candidates) {
        final key = (v.modified, v.size);
        added.update(key, (n) => n + 1, ifAbsent: () => 1);
      }
      for (final v in candidates) {
        final key = (v.modified, v.size);
        final old = gone[key];
        if (v.modified > 0 &&
            added[key] == 1 &&
            old?.length == 1 &&
            (isNew(v) || !_entries.containsKey(v.path))) {
          _entries[v.path] = _entries.remove(old!.single)!;
          changed = true;
        }
      }
    }
    for (final v in incoming) {
      if (entry(v) != null) continue;
      _entries[v.path] = VideoWatchEntry(v.modified, v.size, !isInitial, null);
      changed = true;
    }
    return changed;
  }

  bool relocate(VideoVersion before, VideoVersion after) {
    final saved = entry(before);
    if (saved == null) return discover([after]);
    _entries.remove(before.path);
    _entries[after.path] = VideoWatchEntry(
      after.modified,
      after.size,
      saved.isNew,
      saved.watchedPercent,
    );
    return true;
  }

  bool forget(Iterable<String> paths) {
    var changed = false;
    for (final path in paths) {
      if (_entries.remove(path) != null) changed = true;
    }
    return changed;
  }

  bool clearNew(Iterable<VideoVersion> videos) {
    var changed = false;
    for (final v in videos) {
      final saved = entry(v);
      if (saved == null || !saved.isNew) continue;
      _entries[v.path] = VideoWatchEntry(
        v.modified,
        v.size,
        false,
        saved.watchedPercent,
      );
      changed = true;
    }
    return changed;
  }

  bool played(VideoVersion v, {int? percent}) {
    final saved = entry(v);
    final progress = percent == null || percent == 0
        ? saved?.watchedPercent ?? 0
        : percent.clamp(0, 100);
    if (saved != null && !saved.isNew && saved.watchedPercent == progress)
      return false;
    _entries[v.path] = VideoWatchEntry(v.modified, v.size, false, progress);
    return true;
  }

  Map<String, Object> toJson() => {
        'seeded': seeded,
        'videos': _entries.map(
          (path, e) =>
              MapEntry(path, [e.modified, e.size, e.isNew, e.watchedPercent]),
        ),
      };

  void read(Map<String, dynamic> json) {
    seeded = json['seeded'] == true;
    for (final item in (json['videos'] as Map? ?? const {}).entries) {
      final value = item.value;
      if (item.key is String &&
          value is List &&
          value.length == 4 &&
          value[0] is int &&
          value[1] is int &&
          value[2] is bool &&
          (value[3] == null || value[3] is int)) {
        _entries[item.key] = VideoWatchEntry(
          value[0],
          value[1],
          value[2],
          value[3],
        );
      }
    }
  }
}

class VideoWatchEntry {
  final int modified;
  final int size;
  final bool isNew;
  final int? watchedPercent;
  const VideoWatchEntry(
    this.modified,
    this.size,
    this.isNew,
    this.watchedPercent,
  );
}
