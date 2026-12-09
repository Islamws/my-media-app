import 'dart:convert';
import 'dart:io';
import 'library.dart' show baseName;

/// One file sitting in the recycle bin.
class TrashEntry {
  final String trashPath; // where the file is now
  final String originalPath; // where it came from
  final DateTime deletedAt;
  const TrashEntry(this.trashPath, this.originalPath, this.deletedAt);

  int get daysLeft {
    final left = Trash.keepDays - DateTime.now().difference(deletedAt).inDays;
    return left < 0 ? 0 : left;
  }

  Map<String, dynamic> toJson() => {
        't': trashPath,
        'o': originalPath,
        'd': deletedAt.millisecondsSinceEpoch,
      };

  static TrashEntry fromJson(Map j) => TrashEntry(
        j['t'] as String,
        j['o'] as String,
        DateTime.fromMillisecondsSinceEpoch(j['d'] as int),
      );
}

/// Recycle bin: "deleting" moves a file into a hidden folder on the phone's
/// storage, from where it can be restored. Files are removed for good after
/// [keepDays] days, or when the bin is emptied.
class Trash {
  static const keepDays = 30;
  static final Directory dir = Directory('/storage/emulated/0/.AllInOneTrash');
  static File get _index => File('${dir.path}/index.json');

  static List<TrashEntry> entries = []; // newest first
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    try {
      if (await _index.exists()) {
        final list = jsonDecode(await _index.readAsString()) as List;
        entries = [for (final j in list) TrashEntry.fromJson(j as Map)];
      }
    } catch (_) {}
    // Drop entries whose file is gone, and purge expired ones.
    final keep = <TrashEntry>[];
    for (final e in entries) {
      if (!File(e.trashPath).existsSync()) continue;
      if (e.daysLeft <= 0) {
        try {
          await File(e.trashPath).delete();
        } catch (_) {}
        continue;
      }
      keep.add(e);
    }
    entries = keep..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    _loaded = true;
    await _save();
  }

  static Future<void> _save() async {
    try {
      await dir.create(recursive: true);
      // Keep gallery apps from showing the bin's contents.
      final nomedia = File('${dir.path}/.nomedia');
      if (!await nomedia.exists()) await nomedia.create();
      await _index.writeAsString(jsonEncode([for (final e in entries) e.toJson()]));
    } catch (_) {}
  }

  /// Moves [path] into the bin.
  static Future<TrashEntry> moveToTrash(String path) async {
    await load();
    await dir.create(recursive: true);
    final target =
        '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${baseName(path)}';
    await _move(path, target);
    final e = TrashEntry(target, path, DateTime.now());
    entries.insert(0, e);
    await _save();
    return e;
  }

  /// Puts the file back where it was. Returns the path it was restored to.
  static Future<String> restore(TrashEntry e) async {
    var dest = e.originalPath;
    await Directory(dest.substring(0, dest.lastIndexOf('/'))).create(recursive: true);
    if (await File(dest).exists()) {
      // Don't overwrite a file that has since taken its place.
      final dot = dest.lastIndexOf('.');
      final stem = dot > dest.lastIndexOf('/') ? dest.substring(0, dot) : dest;
      final ext = dot > dest.lastIndexOf('/') ? dest.substring(dot) : '';
      var n = 1;
      while (await File('$stem ($n)$ext').exists()) {
        n++;
      }
      dest = '$stem ($n)$ext';
    }
    await _move(e.trashPath, dest);
    entries.remove(e);
    await _save();
    return dest;
  }

  static Future<void> deleteForever(TrashEntry e) async {
    try {
      await File(e.trashPath).delete();
    } catch (_) {}
    entries.remove(e);
    await _save();
  }

  static Future<void> empty() async {
    for (final e in [...entries]) {
      try {
        await File(e.trashPath).delete();
      } catch (_) {}
    }
    entries.clear();
    await _save();
  }

  static Future<void> _move(String from, String to) async {
    try {
      await File(from).rename(to);
    } on FileSystemException {
      // Rename can fail across storage volumes (e.g. an SD card): copy instead.
      await File(from).copy(to);
      await File(from).delete();
    }
  }
}
