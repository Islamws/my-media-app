import 'dart:io';
import 'dart:typed_data';

import 'duplicate_finder.dart';

/// Files smaller than this are not worth looking for: a thousand tiny copies
/// do not fill a phone, and reading them would make the scan slow.
const duplicateMinBytes = 100 * 1024;

/// Finds files under [root] that are the same, on a worker isolate.
///
/// Only files that share a size can be copies, so those are the only ones
/// read at all. They are read in two steps: a quick look at the start and the
/// end first, and only files that still match are read whole. A group is
/// only shown as duplicates when the whole contents match, so two different
/// videos that happen to weigh the same never look like copies.
List<DuplicateGroup> scanDuplicates(String root,
    {int minBytes = duplicateMinBytes}) {
  final bySize = <int, List<String>>{};
  void walk(Directory directory) {
    List<FileSystemEntity> entries;
    try {
      entries = directory.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final entity in entries) {
      final name = entity.path.substring(entity.path.lastIndexOf('/') + 1);
      // Hidden folders hold app data and the Recycle Bin, not his files.
      if (name.startsWith('.')) continue;
      if (entity is Directory) {
        if (entity.path == '$root/Android') continue;
        walk(entity);
      } else if (entity is File) {
        try {
          final size = entity.lengthSync();
          if (size >= minBytes) bySize.putIfAbsent(size, () => []).add(entity.path);
        } on FileSystemException {
          // Unreadable: not a candidate.
        }
      }
    }
  }

  walk(Directory(root));

  final candidates = <DuplicateCandidate>[];
  for (final entry in bySize.entries) {
    if (entry.value.length < 2) continue;
    // Step one: the ends of each file.
    final byEnds = <String, List<String>>{};
    for (final path in entry.value) {
      final ends = _hashEnds(path, entry.key);
      if (ends != null) byEnds.putIfAbsent(ends, () => []).add(path);
    }
    // Step two: the whole file, only where the ends still agree.
    for (final same in byEnds.values) {
      if (same.length < 2) continue;
      for (final path in same) {
        final whole = _hashWhole(path);
        if (whole != null) {
          candidates.add(DuplicateCandidate(path, entry.key, hash: whole));
        }
      }
    }
  }
  return findDuplicates(candidates, minBytes: minBytes);
}

const _endBytes = 64 * 1024;
const _fnvOffset = 0xcbf29ce484222325;
const _fnvPrime = 0x100000001b3;

int _fnv(int hash, Uint8List bytes, int length) {
  var h = hash;
  for (var i = 0; i < length; i++) {
    h ^= bytes[i];
    h = (h * _fnvPrime) & 0xFFFFFFFFFFFFFFFF;
  }
  return h;
}

String? _hashEnds(String path, int size) {
  RandomAccessFile? file;
  try {
    file = File(path).openSync();
    final buffer = Uint8List(_endBytes);
    var h = _fnv(_fnvOffset, buffer, file.readIntoSync(buffer));
    if (size > _endBytes * 2) {
      file.setPositionSync(size - _endBytes);
      h = _fnv(h, buffer, file.readIntoSync(buffer));
    }
    return h.toRadixString(16);
  } on FileSystemException {
    return null;
  } finally {
    try {
      file?.closeSync();
    } catch (_) {}
  }
}

String? _hashWhole(String path) {
  RandomAccessFile? file;
  try {
    file = File(path).openSync();
    final buffer = Uint8List(1024 * 1024);
    var h = _fnvOffset;
    // Two different seeds over the same bytes make an accidental match of
    // two different files practically impossible.
    var g = 0x84222325cbf29ce4;
    while (true) {
      final read = file.readIntoSync(buffer);
      if (read <= 0) break;
      h = _fnv(h, buffer, read);
      g = _fnv(g, buffer, read);
    }
    return '${h.toRadixString(16)}-${g.toRadixString(16)}';
  } on FileSystemException {
    return null;
  } finally {
    try {
      file?.closeSync();
    } catch (_) {}
  }
}

/// The copy to keep in a group: the one with the shortest path, which is
/// usually the original rather than "Copy of" or a file in a deeper folder.
/// Ties go to the first path in order, so the choice never changes between
/// scans.
String keeperOf(List<String> paths) {
  var best = paths.first;
  for (final p in paths) {
    if (p.length < best.length || (p.length == best.length && p.compareTo(best) < 0)) {
      best = p;
    }
  }
  return best;
}
