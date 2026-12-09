import 'dart:io';
import 'library.dart' show baseName;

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
Future<String> copyInto(String src, String destDir) async {
  if (isInside(destDir, src)) {
    throw const FileSystemException("Can't copy a folder into itself");
  }
  final target = uniquePath(destDir, baseName(src));
  await _copy(src, target);
  return target;
}

Future<void> _copy(String src, String target) async {
  if (await FileSystemEntity.isDirectory(src)) {
    await Directory(target).create(recursive: true);
    await for (final e in Directory(src).list(followLinks: false)) {
      await _copy(e.path, '$target/${baseName(e.path)}');
    }
  } else {
    await File(src).copy(target);
  }
}

/// Moves a file or a whole folder into [destDir]. Never overwrites.
/// Returns the new path.
Future<String> moveInto(String src, String destDir) async {
  if (isInside(destDir, src)) {
    throw const FileSystemException("Can't move a folder into itself");
  }
  if (_parentOf(src) == destDir) return src; // already there
  final target = uniquePath(destDir, baseName(src));
  try {
    await FileSystemEntity.isDirectory(src)
        ? await Directory(src).rename(target)
        : await File(src).rename(target);
  } on FileSystemException {
    // Rename can't cross storage volumes (e.g. to an SD card): copy, then
    // delete the original only once the copy has fully succeeded.
    await _copy(src, target);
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
