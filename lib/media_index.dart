import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// One file as the library last saw it: its size and the time it was last
/// written. Two of those are enough to tell whether the file changed, so a
/// library can trust what it already knows and only look at what is new.
class IndexEntry {
  final int size;
  final int modified; // milliseconds since the epoch
  const IndexEntry(this.size, this.modified);

  bool sameAs(IndexEntry? other) =>
      other != null && other.size == size && other.modified == modified;
}

/// The files each library found last time, saved next to the app's own data.
///
/// Without it every launch walked the whole of storage before the tab could
/// show a single photo or video. With it the tab opens on what it knew last
/// time and a quiet walk behind it fixes anything that changed.
class MediaIndex {
  /// Where the index files live. Tests point this at a temporary directory;
  /// the app leaves it null and uses the app's support directory.
  static Directory? overrideDir;

  static const _version = 1;

  static Future<Directory> _dir() async =>
      overrideDir ?? await getApplicationSupportDirectory();

  static File _file(Directory dir, String name) =>
      File('${dir.path}/$name.index.json');

  /// Reads the saved entries for [name]. A missing, damaged or older file is
  /// simply no index: the caller walks instead, and nothing is lost.
  static Future<Map<String, IndexEntry>> load(String name) async {
    try {
      final file = _file(await _dir(), name);
      if (!await file.exists()) return {};
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map || raw['v'] != _version) return {};
      final files = raw['files'];
      if (files is! List) return {};
      final out = <String, IndexEntry>{};
      for (final row in files) {
        if (row is! List || row.length < 3) continue;
        final path = row[0];
        final size = row[1];
        final modified = row[2];
        if (path is! String || size is! int || modified is! int) continue;
        out[path] = IndexEntry(size, modified);
      }
      return out;
    } catch (_) {
      // A damaged index is not a problem worth reporting: it costs one walk.
      return {};
    }
  }

  /// Writes the entries for [name]. Written to a temporary file first, so a
  /// kill mid-write leaves the previous index intact rather than a broken one.
  static Future<void> save(String name, Map<String, IndexEntry> entries) async {
    try {
      final dir = await _dir();
      await dir.create(recursive: true);
      final file = _file(dir, name);
      final tmp = File('${file.path}.tmp');
      final body = jsonEncode({
        'v': _version,
        'at': DateTime.now().millisecondsSinceEpoch,
        'files': [
          for (final e in entries.entries) [e.key, e.value.size, e.value.modified]
        ],
      });
      await tmp.writeAsString(body, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      // Not fatal: the next launch just walks again.
    }
  }

  /// Saves soon after the last change instead of on every single one, so a
  /// delete of twenty files writes the index once.
  static final Map<String, Timer> _pending = {};

  static void saveSoon(String name, Map<String, IndexEntry> Function() entries) {
    _pending[name]?.cancel();
    _pending[name] = Timer(const Duration(milliseconds: 700), () async {
      _pending.remove(name);
      await save(name, entries());
    });
  }

  /// For tests and for a clean shutdown.
  static Future<void> flush(String name, Map<String, IndexEntry> entries) async {
    _pending.remove(name)?.cancel();
    await save(name, entries);
  }
}
