import 'dart:io';
import 'dart:isolate';

/// One file found by the search.
typedef SearchHit = ({String path, int bytes});

const _skipDirs = {
  '.AllInOneTrash',
  'Android/data',
  'Android/obb',
};

/// Walks [roots] and returns the files whose name contains [query], newest
/// first is not attempted here: the walk stops at [max] hits or [maxVisited]
/// entries so a big card cannot make the search crawl. Pure Dart, so it can
/// run on a worker isolate.
List<SearchHit> findFilesIn(
  List<String> roots,
  String query, {
  int max = 150,
  int maxVisited = 80000,
}) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const [];
  final hits = <SearchHit>[];
  var visited = 0;
  var stopped = false;

  void walk(Directory dir, int depth) {
    if (stopped || depth > 12) return;
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final entry in entries) {
      if (stopped) return;
      final name = entry.path.substring(entry.path.lastIndexOf('/') + 1);
      if (name.startsWith('.')) continue;
      if (entry is Directory) {
        if (_skipDirs.any((s) => entry.path.endsWith(s))) continue;
        walk(entry, depth + 1);
        continue;
      }
      visited++;
      if (visited > maxVisited) {
        stopped = true;
        return;
      }
      if (!name.toLowerCase().contains(needle)) continue;
      var bytes = 0;
      try {
        bytes = (entry as File).lengthSync();
      } catch (_) {}
      hits.add((path: entry.path, bytes: bytes));
      if (hits.length >= max) {
        stopped = true;
        return;
      }
    }
  }

  for (final root in roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    walk(dir, 0);
    if (stopped) break;
  }
  return hits;
}

/// The same search, run off the main thread.
Future<List<SearchHit>> findFiles(List<String> roots, String query) =>
    Isolate.run(() => findFilesIn(roots, query));
