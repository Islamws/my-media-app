import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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
  final Completer<void> _cancelSignal = Completer<void>();
  DateTime _lastNote = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastGrowth = DateTime.now();

  /// Recent (time, bytes) samples, so the speed follows what the drive is
  /// doing now rather than the average since the start.
  final List<(int ms, int bytes)> _samples = [];

  TransferProgress({required this.move});

  bool get cancelled => _cancelled;

  /// Completes the moment Stop is pressed, so a copy that is waiting on a
  /// slow drive can be left at once instead of when the drive answers.
  Future<void> get whenCancelled => _cancelSignal.future;

  /// True when no byte has landed for a while: the drive is not answering.
  bool get stalled =>
      _clock.isRunning &&
      !_cancelled &&
      // A flash drive can pause for some seconds while it tidies itself;
      // only a long silence is worth a note.
      DateTime.now().difference(_lastGrowth) > const Duration(seconds: 20);
  Duration get elapsed => _clock.elapsed;

  /// Every byte is sent and the drive is writing out what it still holds.
  bool get finishing => totalBytes > 0 && doneBytes >= totalBytes;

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
    _lastGrowth = DateTime.now();
    _clock.start();
    notifyListeners();
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    if (!_cancelSignal.isCompleted) _cancelSignal.complete();
    notifyListeners();
  }

  /// Redraws the window with nothing new, so the time and a stall show even
  /// while the drive is silent.
  void tick() => _note();

  void check() {
    if (_cancelled) throw const TransferCancelled();
  }

  void beginFile(String path) {
    current = baseName(path);
    _note(force: true);
  }

  void addBytes(int n) {
    if (n > 0) _lastGrowth = DateTime.now();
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
    String src, String target, TransferProgress? progress, {bool durable = false}) async {
  final bytes0 = progress?.doneBytes ?? 0;
  final files0 = progress?.doneFiles ?? 0;
  try {
    await _copy(src, target, progress, durable);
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

Future<void> _copy(String src, String target, [TransferProgress? progress, bool durable = false]) async {
  progress?.check();
  if (await FileSystemEntity.isDirectory(src)) {
    await Directory(target).create(recursive: true);
    await for (final e in Directory(src).list(followLinks: false)) {
      await _copy(e.path, '$target/${baseName(e.path)}', progress, durable);
    }
  } else if (progress == null) {
    // Still Android's copier, never Dart's File.copy: on a flash drive the
    // Dart copy stalls or fails outright, and screens that copy without a
    // progress window (photos, videos, songs) were stuck with it.
    await _copyFileNative(src, target, durable: durable);
  } else {
    await _copyFileWatched(src, target, progress, durable: durable);
  }
}

const _nativeCopy = MethodChannel('allinone/file-copy');

/// One file through Android's copier with no progress window. Falls back to
/// Dart's copy only where there is no Android side (tests).
Future<void> _copyFileNative(String src, String target,
    {bool durable = false}) async {
  final id = 'c${++_copyIds}';
  try {
    await _nativeCopy.invokeMethod<bool>(
        'copy', {'id': id, 'src': src, 'dst': target, 'durable': durable});
  } on MissingPluginException {
    await File(src).copy(target);
  } on PlatformException catch (e) {
    if (e.code == 'cancelled') throw const TransferCancelled();
    throw FileSystemException(e.message ?? 'The copy failed', src);
  }
}

/// Writes out whatever the phone still holds for a USB drive or card, so the
/// files are really on it when the transfer window closes.
Future<void> flushDrives() async {
  try {
    await _nativeCopy.invokeMethod<bool>('flush');
  } catch (_) {}
}
int _copyIds = 0;

/// Copies one file and counts its bytes for the transfer window.
///
/// On the phone the copy is Android's own: plain 1 MB reads and writes,
/// which a USB drive answers. Reading the drive from Dart stalled after the
/// first megabyte, and Dart's File.copy failed with "Cannot copy file to".
/// Where there is no Android side (tests), File.copy does it.
///
/// Cancel leaves at once: the copy is told to stop, its half file is
/// removed, and the original is untouched.
Future<void> _copyFileWatched(
    String src, String target, TransferProgress progress, {bool durable = false}) async {
  progress.beginFile(src);
  final id = 'c${++_copyIds}';
  var counted = 0;
  var native = true;
  final out = File(target);

  Future<void> look() async {
    try {
      final int now;
      if (native) {
        now = (await _nativeCopy.invokeMethod<int>('progress', {'id': id})) ?? counted;
      } else {
        now = await out.length();
      }
      if (now > counted) {
        progress.addBytes(now - counted);
        counted = now;
      } else {
        progress.tick();
      }
    } catch (_) {
      progress.tick();
    }
  }

  Future<void> run() async {
    try {
      // durable: a move deletes the original next, so each file must be on
      // the drive first; a copy leaves small files to one sync at the end.
      await _nativeCopy.invokeMethod<bool>(
          'copy', {'id': id, 'src': src, 'dst': target, 'durable': durable});
    } on MissingPluginException {
      native = false;
      await File(src).copy(target);
    } on PlatformException catch (e) {
      if (e.code == 'cancelled') throw const TransferCancelled();
      throw FileSystemException(e.message ?? 'The copy failed', src);
    }
  }

  final copying = run();
  final watch = Timer.periodic(const Duration(milliseconds: 250), (_) => look());
  try {
    final stopped = await Future.any<bool>([
      copying.then((_) => false),
      progress.whenCancelled.then((_) => true),
    ]);
    if (stopped) {
      if (native) {
        try {
          await _nativeCopy.invokeMethod<bool>('cancel', {'id': id});
        } catch (_) {}
      }
      unawaited(copying.then<void>((_) {}, onError: (_) {}).whenComplete(() async {
        try {
          if (await out.exists()) await out.delete();
        } catch (_) {}
      }));
      progress.undo(counted, 0);
      throw const TransferCancelled();
    }
  } finally {
    watch.cancel();
  }
  try {
    final size = await File(src).length();
    if (size > counted) progress.addBytes(size - counted);
  } catch (_) {}
  if (!native) {
    try {
      await out.setLastModified(await File(src).lastModified());
    } catch (_) {}
  }
  progress.fileDone();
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
    await _copyCounted(src, target, progress, durable: true);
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
