/// Pure in-memory video status. File identity is path + version; size helps
/// distinguish replacements and conservatively match renames seen on a rescan.
typedef VideoVersion = ({String path, int modified, int size});

class VideoWatchIndex {
  bool seeded = false;
  String? _lastPath;
  int _lastPosition = 0;
  String? _lastFolder;

  String? get lastPath => _lastPath;

  /// The one folder he played a file from last, or null. A single value, not a
  /// history: the folders screen marks this one and nothing else.
  String? get lastFolder => _lastFolder;

  /// The folder a path sits in.
  static String folderOf(String path) {
    final i = path.lastIndexOf('/');
    return i <= 0 ? '' : path.substring(0, i);
  }

  /// A file in [path] started playing. Replaces the folder marked before.
  bool playedFrom(String path) {
    final folder = folderOf(path);
    if (folder == _lastFolder) return false;
    _lastFolder = folder;
    return true;
  }

  /// Drops the mark when nothing is left in that folder.
  bool _pruneFolder(Iterable<String> remaining) {
    final folder = _lastFolder;
    if (folder == null) return false;
    final prefix = '$folder/';
    if (remaining.any((p) => p.startsWith(prefix))) return false;
    _lastFolder = null;
    return true;
  }

  int? resumePosition(VideoVersion video) =>
      video.path == _lastPath && entry(video) != null && _lastPosition > 0
          ? _lastPosition
          : null;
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
          final oldPath = old!.single;
          _entries[v.path] = _entries.remove(oldPath)!;
          if (_lastPath == oldPath) _lastPath = v.path;
          changed = true;
        }
      }
    }
    for (final v in incoming) {
      if (entry(v) != null) continue;
      if (_lastPath == v.path) _clearLast();
      _entries[v.path] = VideoWatchEntry(v.modified, v.size, !isInitial, null);
      changed = true;
    }
    if (full && !isInitial) {
      // The list he just scanned is what is left on the phone.
      if (_pruneFolder(videos.map((v) => v.path))) changed = true;
    }
    return changed;
  }

  bool relocate(VideoVersion before, VideoVersion after) {
    if (_lastFolder == folderOf(before.path)) {
      _lastFolder = folderOf(after.path);
    }
    final saved = entry(before);
    if (saved == null) return discover([after]);
    _entries.remove(before.path);
    if (_lastPath == before.path) _lastPath = after.path;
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
      if (_lastPath == path) _clearLast();
    }
    // The folder he played from last may be gone with them.
    if (_pruneFolder(_entries.keys)) changed = true;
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

  bool remember(VideoVersion video, int position, {bool completed = false}) {
    if (entry(video)?.watchedPercent == null) return false;
    final resumable = completed ? 0 : position;
    if (_lastPath == video.path && _lastPosition == resumable) return false;
    _lastPath = video.path;
    _lastPosition = resumable;
    return true;
  }

  void _clearLast() {
    _lastPath = null;
    _lastPosition = 0;
  }

  Map<String, Object> toJson() => {
        'seeded': seeded,
        if (_lastPath != null) 'last': [_lastPath!, _lastPosition],
        if (_lastFolder != null) 'lastFolder': _lastFolder!,
        'videos': _entries.map(
          (path, e) =>
              MapEntry(path, [e.modified, e.size, e.isNew, e.watchedPercent]),
        ),
      };

  void read(Map<String, dynamic> json) {
    seeded = json['seeded'] == true;
    final folder = json['lastFolder'];
    if (folder is String) _lastFolder = folder;
    final last = json['last'];
    if (last is List &&
        last.length == 2 &&
        last[0] is String &&
        last[1] is int) {
      _lastPath = last[0];
      _lastPosition = last[1];
    }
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
