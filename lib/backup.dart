import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'favourites.dart';
import 'playlists.dart';
import 'storage_roots.dart';

/// The settings files the app keeps on the phone. A backup carries all of
/// them, so playlists, stars, radio stations, album locks and the look of the
/// app all travel together.
const backupStores = [
  'playlists.json',
  'favourites.json',
  'radio_favorites.json',
  'app_look.json',
  'nav_order.json',
  'music_tabs.json',
  'music_view_folders.json',
  'music_equalizer.json',
  'files_view.json',
  'photo_albums.json',
  'photo_notes.json',
  'video_bookmarks.json',
  'video_watch.json',
  'video_positions.json',
  'activity_profile.json',
  'custom_covers.json',
];

const backupKind = 'all-in-one-backup';
const backupVersion = 1;

/// A backup file found on the phone, ready to restore.
class BackupFile {
  final String path;
  final DateTime modified;
  final int bytes;
  final int playlists;
  final int stars;
  final String? error;

  BackupFile(this.path, this.modified, this.bytes,
      {this.playlists = 0, this.stars = 0, this.error});

  String get name => path.substring(path.lastIndexOf('/') + 1);
}

/// Reads every settings file into one JSON document.
Future<Map<String, dynamic>> buildBackup() async {
  final dir = await getApplicationSupportDirectory();
  final stores = <String, dynamic>{};
  for (final name in backupStores) {
    final file = File('${dir.path}/$name');
    try {
      if (!await file.exists()) continue;
      stores[name] = jsonDecode(await file.readAsString());
    } catch (_) {}
  }
  return {
    'kind': backupKind,
    'version': backupVersion,
    'created': DateTime.now().toIso8601String(),
    'stores': stores,
  };
}

/// Where backups are written: the Download folder on the phone, so the user
/// can copy one off the device with a cable.
Future<Directory> backupFolder() async {
  try {
    final roots = await findStorageRoots();
    if (roots.isNotEmpty) {
      final dir = Directory('${roots.first}/Download');
      if (!await dir.exists()) await dir.create(recursive: true);
      if (await dir.exists()) return dir;
    }
  } catch (_) {}
  return getApplicationSupportDirectory();
}

/// Writes a backup and returns the file.
Future<File> exportBackup() async {
  final backup = await buildBackup();
  final dir = await backupFolder();
  final now = DateTime.now();
  final stamp = '${now.year}-${_two(now.month)}-${_two(now.day)} '
      '${_two(now.hour)}${_two(now.minute)}';
  final file = File('${dir.path}/All-in-One backup $stamp.json');
  await file.writeAsString(const JsonEncoder.withIndent('  ').convert(backup));
  return file;
}

/// Every backup file on the phone, newest first, read from the Download
/// folders of each storage volume and from the app's own folder.
Future<List<BackupFile>> findBackups() async {
  final dirs = <String>{};
  try {
    for (final root in await findStorageRoots()) {
      dirs.add('$root/Download');
    }
  } catch (_) {}
  try {
    dirs.add((await getApplicationSupportDirectory()).path);
  } catch (_) {}

  final found = <String, BackupFile>{};
  for (final path in dirs) {
    final dir = Directory(path);
    if (!await dir.exists()) continue;
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      continue;
    }
    for (final entry in entries) {
      if (entry is! File) continue;
      final name = entry.path.substring(entry.path.lastIndexOf('/') + 1);
      if (!name.toLowerCase().endsWith('.json')) continue;
      if (!name.toLowerCase().contains('all-in-one')) continue;
      try {
        final stat = entry.statSync();
        final parsed = await _read(entry);
        found[entry.path] = BackupFile(entry.path, stat.modified, stat.size,
            playlists: parsed.playlists, stars: parsed.stars, error: parsed.error);
      } catch (_) {}
    }
  }
  final list = found.values.toList()
    ..sort((a, b) => b.modified.compareTo(a.modified));
  return list;
}

Future<({int playlists, int stars, String? error})> _read(File file) async {
  try {
    final j = jsonDecode(await file.readAsString());
    if (j is! Map || j['kind'] != backupKind) {
      return (playlists: 0, stars: 0, error: 'Not an All-in-One backup');
    }
    final stores = j['stores'];
    if (stores is! Map) {
      return (playlists: 0, stars: 0, error: 'The backup has no settings inside');
    }
    final playlists = stores['playlists.json'];
    final favourites = stores['favourites.json'];
    return (
      playlists: playlists is List ? playlists.length : 0,
      stars: favourites is Map && favourites['items'] is Map
          ? (favourites['items'] as Map).length
          : 0,
      error: null,
    );
  } catch (_) {
    return (playlists: 0, stars: 0, error: "Couldn't read this file");
  }
}

/// What an import changed.
class ImportResult {
  final int playlists;
  final int stars;
  final bool merged;
  final String? error;

  ImportResult(this.playlists, this.stars,
      {this.merged = true, this.error});
}

/// Restores a backup. Playlists and stars are merged into what is already on
/// the phone, so a restore never wipes something the user made since; the rest
/// of the settings are replaced. Stores that are already loaded are refreshed
/// straight away.
Future<ImportResult> importBackup(File file, {bool merge = true}) async {
  Map<String, dynamic> backup;
  try {
    final j = jsonDecode(await file.readAsString());
    if (j is! Map || j['kind'] != backupKind) {
      return ImportResult(0, 0, error: 'Not an All-in-One backup');
    }
    final version = j['version'];
    if (version is int && version > backupVersion) {
      return ImportResult(0, 0,
          error: 'This backup came from a newer version of the app');
    }
    backup = Map<String, dynamic>.from(j);
  } catch (_) {
    return ImportResult(0, 0, error: "Couldn't read this file");
  }

  final stores = backup['stores'];
  if (stores is! Map) {
    return ImportResult(0, 0, error: 'The backup has no settings inside');
  }

  final dir = await getApplicationSupportDirectory();
  var addedPlaylists = 0;
  var addedStars = 0;

  for (final entry in stores.entries) {
    final name = entry.key as String;
    if (!backupStores.contains(name)) continue;
    final value = entry.value;
    final target = File('${dir.path}/$name');
    try {
      if (merge && name == 'playlists.json' && value is List) {
        addedPlaylists = await mergePlaylistsInto(target, value);
      } else if (merge && name == 'favourites.json' && value is Map) {
        addedStars = await mergeFavouritesInto(target, value);
      } else {
        await target.writeAsString(jsonEncode(value));
      }
    } catch (_) {}
  }

  // Refresh the stores that are live in this session.
  try {
    await playlistStore.reload();
  } catch (_) {}
  try {
    await favourites.reload();
  } catch (_) {}

  return ImportResult(addedPlaylists, addedStars);
}

Future<int> mergePlaylistsInto(File target, List incoming) async {
  final existing = <String, Map>{};
  final order = <String>[];
  try {
    if (await target.exists()) {
      final j = jsonDecode(await target.readAsString());
      if (j is List) {
        for (final raw in j) {
          if (raw is! Map) continue;
          final name = (raw['name'] ?? '').toString();
          if (name.isEmpty) continue;
          existing[name] = Map<String, dynamic>.from(raw);
          order.add(name);
        }
      }
    }
  } catch (_) {}

  var added = 0;
  for (final raw in incoming) {
    if (raw is! Map) continue;
    final name = (raw['name'] ?? '').toString();
    if (name.isEmpty) continue;
    final paths = [
      for (final p in (raw['paths'] as List? ?? const []))
        if (p is String) p
    ];
    final had = existing[name];
    if (had == null) {
      existing[name] = {'name': name, 'paths': paths};
      order.add(name);
      added++;
    } else {
      final kept = [
        for (final p in (had['paths'] as List? ?? const []))
          if (p is String) p
      ];
      for (final p in paths) {
        if (!kept.contains(p)) kept.add(p);
      }
      existing[name] = {'name': name, 'paths': kept};
    }
  }
  await target.writeAsString(
      jsonEncode([for (final name in order) existing[name]]));
  return added;
}

Future<int> mergeFavouritesInto(File target, Map incoming) async {
  Map<String, dynamic> current = {};
  try {
    if (await target.exists()) {
      final j = jsonDecode(await target.readAsString());
      if (j is Map) current = Map<String, dynamic>.from(j);
    }
  } catch (_) {}

  final items = <String, dynamic>{};
  final collections = <String, dynamic>{};
  void absorb(Map source, {required bool incomingWins}) {
    final sourceItems = source['items'];
    if (sourceItems is Map) {
      sourceItems.forEach((path, raw) {
        if (!items.containsKey(path) || incomingWins) items[path] = raw;
      });
    }
    final sourceCollections = source['collections'];
    if (sourceCollections is Map) {
      sourceCollections.forEach((name, paths) {
        if (paths is! List) return;
        final list = (collections[name] as List?) ?? <String>[];
        for (final p in paths) {
          if (p is String && !list.contains(p)) list.add(p);
        }
        collections[name] = list;
      });
    }
  }

  absorb(current, incomingWins: false);
  final before = items.length;
  absorb(incoming, incomingWins: false);
  final added = items.length - before;

  await target.writeAsString(
      jsonEncode({'items': items, 'collections': collections}));
  return added;
}

String _two(int n) => n < 10 ? '0$n' : '$n';
