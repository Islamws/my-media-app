import 'dart:io';

import 'package:flutter/foundation.dart';

import 'library.dart' show baseName;

/// Thrown inside a copy or move when [TransferProgress.cancel] was called.
class TransferCancelled implements Exception {
  const TransferCancelled();
  @override
  String toString() => 'Stopped';
}

/// How far a copy or move has got, in bytes and files, for the transfer
/// window: what is being copied, how much of how much, how fast, how long left.
class TransferProgress extends ChangeNotifier {
  final bool move;
  int totalBytes = 0;
  int totalFiles = 0;
  int doneBytes = 0;
  int doneFiles = 0;
  String current = '';
  final Stopwatch _clock = Stopwatch();
  bool _cancelled = false;
  DateTime _lastNote = DateTime.fromMillisecondsSinceEpoch(0);

  /// Recent (time, bytes) samples, so the speed follows what the drive is
  /// doing now rather than the average since the start.
  final List<(int ms, int bytes)> _samples = [];

  TransferProgress({required this.move});

  bool get cancelled => _cancelled;
  Duration get elapsed => _clock.elapsed;

  /// 0..1, or null while nothing is known about the size.
  double? get fraction =>
      totalBytes <= 0 ? null : (doneBytes / totalBytes).clamp(0.0, 1.0);

  /// Bytes a second over the last few seconds.
  double get speed {
    if (_samples.length < 2) {
      final s = _clock.elapsedMilliseconds / 1000;
      return s <= 0 ? 0 : doneBytes / s;
    }
    final (t0, b0) = _samples.first;
    final (t1, b1) = _samples.last;
    final dt = (t1 - t0) / 1000;
    return dt <= 0 ? 0 : (b1 - b0) / dt;
  }

  /// Time left at the current speed, or null when it cannot be told yet.
  Duration? get remaining {
    final v = speed;
    if (v <= 0 || totalBytes <= 0 || _clock.elapsedMilliseconds < 1500) {
      return null;
    }
    final left = (totalBytes - doneBytes).clamp(0, totalBytes);
    return Duration(seconds: (left / v).ceil());
  }

  void start(int bytes, int files) {
    totalBytes = bytes;
    totalFiles = files;
    _clock.start();
    notifyListeners();
  }

  void cancel() {
    _cancelled = true;
    notifyListeners();
  }

  void check() {
    if (_cancelled) throw const TransferCancelled();
  }

  void beginFile(String path) {
    current = baseName(path);
    _note(force: true);
  }

  void addBytes(int n) {
    doneBytes += n;
    _note();
  }

  void fileDone() {
    doneFiles++;
    _note(force: true);
  }

  /// Takes back what a stopped or failed item had counted.
  void undo(int bytes, int files) {
    doneBytes = (doneBytes - bytes).clamp(0, totalBytes);
    doneFiles = (doneFiles - files).clamp(0, totalFiles);
    _note(force: true);
  }

  void _note({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastNote).inMilliseconds < 120) return;
    _lastNote = now;
    final ms = _clock.elapsedMilliseconds;
    _samples.add((ms, doneBytes));
    while (_samples.length > 2 && ms - _samples.first.$1 > 4000) {
      _samples.removeAt(0);
    }
    notifyListeners();
  }
}

/// Size in bytes and number of files of a file or a whole folder.
Future<(int bytes, int files)> sizeOf(String path) async {
  if (await FileSystemEntity.isDirectory(path)) return folderSize(path);
  try {
    return (await File(path).length(), 1);
  } catch (_) {
    return (0, 1);
  }
}

/// A free name for [name] inside [dir]: "a.jpg", then "a (1).jpg", "a (2).jpg"...
String uniquePath(String dir, String name) {
  var path = '$dir/$name';
  if (FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.notFound) {
    return path;
  }
  final dot = name.lastIndexOf('.');
  final isDir = FileSystemEntity.isDirectorySync('$dir/$name');
  final stem = (dot > 0 && !isDir) ? name.substring(0, dot) : name;
  final ext = (dot > 0 && !isDir) ? name.substring(dot) : '';
  var n = 1;
  do {
    path = '$dir/$stem ($n)$ext';
    n++;
  } while (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound);
  return path;
}

/// True if [child] is [parent] itself or somewhere inside it.
bool isInside(String child, String parent) =>
    child == parent || child.startsWith('$parent/');

/// Copies a file or a whole folder into [destDir]. Never overwrites: a name
/// that is taken gets " (1)" added. Returns the new path.
///
/// With [progress], the bytes are copied in pieces and counted, and a stop
/// asked for there removes what this item had copied so far.
Future<String> copyInto(String src, String destDir,
    {TransferProgress? progress}) async {
  if (isInside(destDir, src)) {
    throw const FileSystemException("Can't copy a folder into itself");
  }
  final target = uniquePath(destDir, baseName(src));
  await _copyCounted(src, target, progress);
  return target;
}

/// Copies and, if the copy stops or fails halfway, removes the half copy and
/// takes its bytes back off the count, so nothing half-written is left.
Future<void> _copyCounted(
    String src, String target, TransferProgress? progress) async {
  final bytes0 = progress?.doneBytes ?? 0;
  final files0 = progress?.doneFiles ?? 0;
  try {
    await _copy(src, target, progress);
  } catch (_) {
    if (progress != null) {
      progress.undo(progress.doneBytes - bytes0, progress.doneFiles - files0);
    }
    try {
      if (FileSystemEntity.typeSync(target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        await _delete(target);
      }
    } catch (_) {}
    rethrow;
  }
}

Future<void> _copy(String src, String target, [TransferProgress? progress]) async {
  progress?.check();
  if (await FileSystemEntity.isDirectory(src)) {
    await Directory(target).create(recursive: true);
    await for (final e in Directory(src).list(followLinks: false)) {
      await _copy(e.path, '$target/${baseName(e.path)}', progress);
    }
  } else if (progress == null) {
    await File(src).copy(target);
  } else {
    progress.beginFile(src);
    final out = File(target).openWrite();
    try {
      await for (final chunk in File(src).openRead()) {
        progress.check();
        out.add(chunk);
        progress.addBytes(chunk.length);
      }
      await out.flush();
    } finally {
      await out.close();
    }
    try {
      await File(target).setLastModified(await File(src).lastModified());
    } catch (_) {}
    progress.fileDone();
  }
}

/// Moves a file or a whole folder into [destDir]. Never overwrites.
/// Returns the new path.
Future<String> moveInto(String src, String destDir,
    {TransferProgress? progress}) async {
  if (isInside(destDir, src)) {
    throw const FileSystemException("Can't move a folder into itself");
  }
  if (_parentOf(src) == destDir) return src; // already there
  final target = uniquePath(destDir, baseName(src));
  progress?.check();
  final (bytes, files) =
      progress == null ? (0, 0) : await sizeOf(src);
  try {
    progress?.beginFile(src);
    await FileSystemEntity.isDirectory(src)
        ? await Directory(src).rename(target)
        : await File(src).rename(target);
    // Same drive: nothing was copied, the whole item is there at once.
    if (progress != null) {
      progress.addBytes(bytes);
      for (var i = 0; i < files; i++) {
        progress.fileDone();
      }
    }
  } on FileSystemException {
    // Rename can't cross storage volumes (e.g. from a USB drive or to an SD
    // card): copy, then delete the original only once the copy has fully
    // succeeded. A stop halfway leaves the original as it was.
    await _copyCounted(src, target, progress);
    await _delete(src);
  }
  return target;
}

/// Renames a file or folder in place. Throws if the new name is taken.
Future<String> renameTo(String src, String newName) async {
  final target = '${_parentOf(src)}/$newName';
  if (target == src) return src;
  if (FileSystemEntity.typeSync(target, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw FileSystemException('"$newName" already exists');
  }
  await FileSystemEntity.isDirectory(src)
      ? await Directory(src).rename(target)
      : await File(src).rename(target);
  return target;
}

Future<void> _delete(String path) async {
  await FileSystemEntity.isDirectory(path)
      ? await Directory(path).delete(recursive: true)
      : await File(path).delete();
}

/// Total size in bytes and number of files inside a folder (all levels).
Future<(int bytes, int files)> folderSize(String path) async {
  var bytes = 0, files = 0;
  try {
    await for (final e in Directory(path).list(recursive: true, followLinks: false)) {
      if (e is File) {
        files++;
        try {
          bytes += await e.length();
        } catch (_) {}
      }
    }
  } catch (_) {}
  return (bytes, files);
}

String _parentOf(String path) => path.substring(0, path.lastIndexOf('/'));

/// Checks a file or folder name typed by the user. Returns an error message,
/// or null when the name is fine.
String? checkName(String name) {
  final n = name.trim();
  if (n.isEmpty) return 'Enter a name';
  if (n == '.' || n == '..') return 'Not a valid name';
  if (RegExp(r'[/\\:*?"<>|]').hasMatch(n)) return 'Can\'t contain / \\ : * ? " < > |';
  return null;
}
