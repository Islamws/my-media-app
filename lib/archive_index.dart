import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';

import 'archive_ops.dart' show canExtract;

/// Looking inside an archive before unpacking it.
///
/// Today opening an archive unpacks all of it, which for a two gigabyte
/// archive means minutes and a lot of space just to reach one PDF. This lists
/// the contents and pulls out one entry at a time.
///
/// zip, tar and gz are read in Dart. rar and 7z are read by the same 7-Zip the
/// app already uses for unpacking.

const _channel = MethodChannel('allinone/archive');

const _nativeExts = ['.rar', '.7z'];

/// One line of an archive's contents.
class ArchiveLine {
  final String name;
  final int size;
  final bool folder;
  const ArchiveLine(this.name, this.size, this.folder);
}

/// The archive wants a password before it will even list its contents.
class ArchivePasswordNeeded implements Exception {
  /// True when a password was tried and it was the wrong one.
  final bool wrong;
  const ArchivePasswordNeeded({this.wrong = false});
}

/// An entry was refused: its name would put the file outside the folder.
class ArchiveUnsafe implements Exception {
  final String entry;
  final String reason;
  const ArchiveUnsafe(this.entry, this.reason);
  @override
  String toString() => 'ArchiveUnsafe($entry: $reason)';
}

String _extOf(String path) {
  final n = path.toLowerCase();
  for (final e in [
    '.tar.gz', '.tar.bz2', '.tar.xz', '.tgz', '.tbz', '.txz', //
    '.tar', '.zip', '.gz', '.rar', '.7z',
  ]) {
    if (n.endsWith(e)) return e;
  }
  return '';
}

/// Why [name] may not be written inside a target folder, or null when it is
/// safe.
///
/// This is the check that stops a "zip slip": an archive entry called
/// "../../databases/messages.db", or an absolute one like "/system/x", would
/// otherwise be written wherever it points instead of inside the folder the
/// user chose. It is checked on the way out of the archive, before anything is
/// created on disk, for every format.
String? archiveEntryProblem(String name) {
  var n = name.replaceAll('\\', '/').trim();
  if (n.isEmpty) return 'empty name';
  while (n.startsWith('./')) {
    n = n.substring(2);
  }
  if (n.startsWith('/')) return 'absolute path';
  if (n.startsWith('//')) return 'absolute path';
  if (RegExp(r'^[A-Za-z]:').hasMatch(n)) return 'absolute path';
  for (final part in n.split('/')) {
    if (part == '..') return 'goes outside the folder';
  }
  if (n.replaceAll('/', '').isEmpty) return 'empty name';
  return null;
}

/// The file an entry will be written to, or null when it is refused.
///
/// [root] must be the folder the user chose; the answer is always inside it.
String? safeArchiveTarget(String root, String name) {
  if (archiveEntryProblem(name) != null) return null;
  final clean = name.replaceAll('\\', '/');
  final base = Directory(root).absolute.path;
  final target = '$base/$clean';
  // Belt and braces: the joined path must still sit under the root.
  final normalised = File(target).absolute.uri.normalizePath().toFilePath();
  final rootUri = Directory(base).absolute.uri.normalizePath().toFilePath();
  if (!normalised.startsWith(rootUri.endsWith('/') ? rootUri : '$rootUri/')) {
    return null;
  }
  return target;
}

/// The entries of [path], folders included, in the archive's own order.
Future<List<ArchiveLine>> listArchive(String path, {String? password}) async {
  if (!canExtract(path)) {
    throw const FormatException('Not an archive');
  }
  if (_nativeExts.contains(_extOf(path))) {
    try {
      final raw = await _channel.invokeMethod<List<Object?>>(
          'list', {'path': path, 'password': password});
      return [
        for (final e in raw ?? const <Object?>[])
          if (e is Map)
            ArchiveLine(
              '${e['name']}'.replaceAll('\\', '/'),
              (e['size'] as num?)?.toInt() ?? 0,
              e['folder'] == true,
            ),
      ];
    } on PlatformException catch (e) {
      if (e.message == 'password') throw const ArchivePasswordNeeded();
      if (e.message == 'wrongpassword') {
        throw const ArchivePasswordNeeded(wrong: true);
      }
      throw FormatException(e.message ?? 'Could not read the archive');
    }
  }
  return Isolate.run(() => _listDart(path));
}

List<ArchiveLine> _listDart(String path) {
  final ext = _extOf(path);
  if (ext == '.gz') {
    // One compressed file, not a tar: a single line with its own name.
    final name = path.split('/').last;
    final size = File(path).lengthSync();
    return [ArchiveLine(name.substring(0, name.length - 3), size, false)];
  }
  final archive = _openDart(path, ext);
  return [
    for (final f in archive)
      ArchiveLine(f.name.replaceAll('\\', '/'), f.size, !f.isFile),
  ];
}

Archive _openDart(String path, String ext) {
  final bytes = File(path).readAsBytesSync();
  List<int> unpacked() {
    if (ext == '.tar.gz' || ext == '.tgz') return gzip.decode(bytes);
    if (ext == '.tar.bz2' || ext == '.tbz') return BZip2Decoder().decodeBytes(bytes);
    if (ext == '.tar.xz' || ext == '.txz') return XZDecoder().decodeBytes(bytes);
    return bytes;
  }

  if (ext == '.zip') return ZipDecoder().decodeBytes(bytes);
  if (ext == '.tar') return TarDecoder().decodeBytes(bytes);
  return TarDecoder().decodeBytes(unpacked());
}

/// Writes one entry of [path] into [outDir] and returns the file it made.
///
/// The entry name is checked first: an entry that would land outside [outDir]
/// is refused and nothing is written.
Future<File> extractOneEntry(
  String path,
  String outDir,
  String entry, {
  String? password,
}) async {
  final problem = archiveEntryProblem(entry);
  if (problem != null) throw ArchiveUnsafe(entry, problem);
  final target = safeArchiveTarget(outDir, entry);
  if (target == null) throw ArchiveUnsafe(entry, 'goes outside the folder');
  await Directory(outDir).create(recursive: true);
  if (_nativeExts.contains(_extOf(path))) {
    String result;
    try {
      result = await _channel.invokeMethod<String>('extractOne', {
        'path': path,
        'out': outDir,
        'entry': entry,
        'password': password,
      }) ??
          'failed';
    } on PlatformException catch (e) {
      if (e.message == 'password') throw const ArchivePasswordNeeded();
      if (e.message == 'wrongpassword') {
        throw const ArchivePasswordNeeded(wrong: true);
      }
      throw FormatException(e.message ?? 'Could not read the archive');
    }
    if (result != 'ok') throw FormatException(result);
    return File(target);
  }
  final ext = _extOf(path);
  final made = await Isolate.run(() => _extractOneDart(path, ext, target, entry));
  if (!made) throw const FormatException('No such file in the archive');
  return File(target);
}

bool _extractOneDart(String path, String ext, String target, String entry) {
  final wanted = entry.replaceAll('\\', '/');
  if (ext == '.gz') {
    final bytes = gzip.decode(File(path).readAsBytesSync());
    File(target).writeAsBytesSync(bytes, flush: true);
    return true;
  }
  final archive = _openDart(path, ext);
  for (final f in archive) {
    if (!f.isFile) continue;
    if (f.name.replaceAll('\\', '/') != wanted) continue;
    final data = f.content as List<int>;
    File(target)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(data, flush: true);
    return true;
  }
  return false;
}
