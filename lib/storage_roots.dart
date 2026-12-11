import 'dart:io';
import 'package:flutter/services.dart';

/// The phone's own storage.
const internalRoot = '/storage/emulated/0';

/// Memory cards / USB drives found on the phone, e.g. /storage/1A2B-3C4D.
/// Filled by [findStorageRoots]; empty until then.
List<String> sdRoots = [];

Future<List<String>>? _finding;

/// Internal storage first, then every memory card. Looked up once per run.
Future<List<String>> findStorageRoots() => _finding ??= _find();

Future<List<String>> _find() async {
  final found = <String>{};
  try {
    final list = await const MethodChannel('allinone/photo').invokeListMethod<String>('volumes');
    found.addAll(list ?? const []);
  } catch (_) {}
  try {
    for (final e in Directory('/storage').listSync(followLinks: false)) {
      final n = e.path.substring(e.path.lastIndexOf('/') + 1);
      if (n != 'emulated' && n != 'self') found.add(e.path);
    }
  } catch (_) {}
  sdRoots = [
    for (final p in found)
      if (p != internalRoot && !p.startsWith('$internalRoot/') && Directory(p).existsSync()) p
  ]..sort();
  return [internalRoot, ...sdRoots];
}

/// True for /storage/emulated/0 and for a memory card's top folder.
bool isStorageRoot(String path) => path == internalRoot || sdRoots.contains(path);

/// The memory card [path] is on, or null when it's on the phone itself.
String? sdRootOf(String path) {
  for (final r in sdRoots) {
    if (path == r || path.startsWith('$r/')) return r;
  }
  return null;
}

/// Folders that are skipped when looking for media (app data).
bool isAppDataDir(String path) =>
    path == '$internalRoot/Android' || sdRoots.any((r) => path == '$r/Android');

/// A folder's name for lists; folders on a memory card get "(SD)".
String folderLabel(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  return sdRootOf(path) == null ? name : '$name (SD)';
}
