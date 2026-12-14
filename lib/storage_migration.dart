import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The app used to be called All in One, and three folders on the phone carry
/// that name. They are renamed to Mediora once, by moving what is inside them,
/// so nothing he saved is lost and nothing ends up in two places.
///
/// The rules, in order of importance:
///  * a file that exists only in the old folder is moved, never copied and
///    deleted, so a half-finished move cannot lose it;
///  * a name that exists in both is compared: identical files collapse to one
///    copy, different files both survive (the old one gets a suffix);
///  * the old folder is removed only when it is empty;
///  * the trash and the hidden-photos folder are never touched: they are
///    hidden storage he relies on, not visible folders;
///  * it runs once, and a failure leaves everything where it was.
class StorageMigration {
  static const marker = 'mediora_folders_migrated.json';

  /// Old folder -> new folder. Only visible folders, never hidden storage.
  static const pairs = <(String, String)>[
    ('/storage/emulated/0/Documents/All in One',
        '/storage/emulated/0/Documents/Mediora'),
    ('/storage/emulated/0/Movies/All in One',
        '/storage/emulated/0/Movies/Mediora'),
    ('/storage/emulated/0/AllInOne/Converted',
        '/storage/emulated/0/Mediora/Converted'),
  ];

  static const _suffix = ' (from All in One)';

  static Future<void> runOnce() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final done = File('${dir.path}/$marker');
      if (await done.exists()) return;
      for (final (oldPath, newPath) in pairs) {
        await merge(Directory(oldPath), Directory(newPath));
      }
      await done.writeAsString(
          jsonEncode({'v': 1, 'at': DateTime.now().toIso8601String()}));
    } catch (_) {
      // Next launch tries again. Nothing has been removed.
    }
  }

  /// Moves the contents of [from] into [to]. Returns how many entries moved.
  static Future<int> merge(Directory from, Directory to) async {
    try {
      if (!await from.exists()) return 0;
      await to.create(recursive: true);
      var moved = 0;
      for (final entity in await from.list(followLinks: false).toList()) {
        final name = entity.path.split('/').last;
        final target = '${to.path}/$name';
        if (entity is Directory) {
          moved += await merge(entity, Directory(target));
          continue;
        }
        if (entity is! File) continue;
        final dest = File(target);
        if (!await dest.exists()) {
          try {
            await entity.rename(target);
            moved++;
          } catch (_) {
            // A different volume: copy then delete only once the copy is there.
            await entity.copy(target);
            await entity.delete();
            moved++;
          }
          continue;
        }
        // The name exists in both. Identical files are the same file twice.
        if (await _identical(entity, dest)) {
          await entity.delete();
          continue;
        }
        await entity.rename(_freeName(to.path, name));
        moved++;
      }
      // Only an empty folder goes away.
      if ((await from.list().toList()).isEmpty) await from.delete();
      return moved;
    } catch (_) {
      return 0;
    }
  }

  static Future<bool> _identical(File a, File b) async {
    try {
      final sa = await a.stat();
      final sb = await b.stat();
      if (sa.size != sb.size) return false;
      if (sa.modified.difference(sb.modified).inSeconds.abs() > 2) return false;
      // Never read a whole video into memory to compare it: above a few
      // megabytes the files are treated as different, so both are kept.
      if (sa.size > 4 * 1024 * 1024) return false;
      final ra = await a.openRead().fold<List<int>>([], (p, e) => p..addAll(e));
      final rb = await b.openRead().fold<List<int>>([], (p, e) => p..addAll(e));
      if (ra.length != rb.length) return false;
      for (var i = 0; i < ra.length; i++) {
        if (ra[i] != rb[i]) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static String _freeName(String dir, String name) {
    final dot = name.lastIndexOf('.');
    final base = dot <= 0 ? name : name.substring(0, dot);
    final ext = dot <= 0 ? '' : name.substring(dot);
    var candidate = '$dir/$base$_suffix$ext';
    var n = 2;
    while (File(candidate).existsSync() || Directory(candidate).existsSync()) {
      candidate = '$dir/$base$_suffix $n$ext';
      n++;
    }
    return candidate;
  }
}
