import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// What a favourite points at.
enum FavKind { song, photo, video, file }

extension FavKindInfo on FavKind {
  String get label => switch (this) {
        FavKind.song => 'Song',
        FavKind.photo => 'Photo',
        FavKind.video => 'Video',
        FavKind.file => 'File',
      };

  /// The kind a file gets from its extension, so a star dropped anywhere
  /// lands in the right group.
  static FavKind ofPath(String path) {
    final dot = path.lastIndexOf('.');
    final ext = dot > 0 ? path.substring(dot + 1).toLowerCase() : '';
    const audio = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'wma', 'amr', 'm4b'};
    const image = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'heif', 'avif', 'tif', 'tiff'};
    const video = {'mp4', 'mkv', 'avi', 'mov', 'webm', '3gp', 'flv', 'ts', 'm4v', 'wmv', 'mpg', 'mpeg'};
    if (audio.contains(ext)) return FavKind.song;
    if (image.contains(ext)) return FavKind.photo;
    if (video.contains(ext)) return FavKind.video;
    return FavKind.file;
  }
}

/// One starred file.
class FavItem {
  final String path;
  final FavKind kind;
  final DateTime addedAt;

  const FavItem(this.path, this.kind, this.addedAt);

  Map<String, dynamic> toJson() => {
        'k': kind.name,
        'a': addedAt.millisecondsSinceEpoch,
      };

  static FavItem? fromJson(String path, Object? raw) {
    if (raw is! Map) return null;
    final kindName = (raw['k'] ?? '').toString();
    FavKind? kind;
    for (final k in FavKind.values) {
      if (k.name == kindName) kind = k;
    }
    return FavItem(
      path,
      kind ?? FavKindInfo.ofPath(path),
      DateTime.fromMillisecondsSinceEpoch((raw['a'] as int?) ?? 0),
    );
  }
}

/// The starred files and the collections they can be grouped into, saved on
/// the phone as favourites.json.
class FavouriteStore extends ChangeNotifier {
  final Map<String, FavItem> _items = {};
  final Map<String, List<String>> _collections = {};
  File? _file;
  bool _loaded = false;

  /// Reads the file again, after a restore replaced it.
  Future<void> reload() async {
    _loaded = false;
    _items.clear();
    _collections.clear();
    await load();
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/favourites.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString());
        if (j is Map) {
          final items = j['items'];
          if (items is Map) {
            items.forEach((path, raw) {
              final item = FavItem.fromJson(path as String, raw);
              if (item != null) _items[path] = item;
            });
          }
          final collections = j['collections'];
          if (collections is Map) {
            collections.forEach((name, paths) {
              if (paths is List) {
                _collections[name as String] = [
                  for (final p in paths)
                    if (p is String && _items.containsKey(p)) p
                ];
              }
            });
          }
        }
      }
    } catch (_) {}
    _prune();
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await _file?.writeAsString(jsonEncode({
        'items': {for (final e in _items.entries) e.key: e.value.toJson()},
        'collections': _collections,
      }));
    } catch (_) {}
  }

  /// Forgets anything whose file has been deleted or moved away.
  void _prune() {
    final gone = [
      for (final path in _items.keys)
        if (FileSystemEntity.typeSync(path, followLinks: false) ==
            FileSystemEntityType.notFound)
          path
    ];
    if (gone.isEmpty) return;
    for (final path in gone) {
      _items.remove(path);
    }
    for (final name in _collections.keys.toList()) {
      _collections[name] = [
        for (final p in _collections[name]!) if (!gone.contains(p)) p
      ];
    }
  }

  bool has(String path) => _items.containsKey(path);

  /// Everything starred, newest first.
  List<FavItem> get all {
    final list = _items.values.toList()
      ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return list;
  }

  List<FavItem> ofKind(FavKind kind) => [
        for (final item in all)
          if (item.kind == kind) item
      ];

  /// Stars a file, or takes the star off. Returns true when it is now starred.
  Future<bool> toggle(String path, {FavKind? kind}) async {
    await load();
    if (_items.remove(path) != null) {
      for (final name in _collections.keys.toList()) {
        _collections[name]!.remove(path);
      }
      await _save();
      notifyListeners();
      return false;
    }
    _items[path] = FavItem(path, kind ?? FavKindInfo.ofPath(path), DateTime.now());
    await _save();
    notifyListeners();
    return true;
  }

  // ------------------------------------------------------- collections

  List<String> get collections =>
      _collections.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  List<FavItem> inCollection(String name) => [
        for (final path in _collections[name] ?? const <String>[])
          if (_items[path] != null) _items[path]!
      ];

  /// Makes a collection, returning false when the name is already taken.
  Future<bool> createCollection(String name) async {
    await load();
    final clean = name.trim();
    if (clean.isEmpty) return false;
    final taken = _collections.keys.any((k) => k.toLowerCase() == clean.toLowerCase());
    if (taken) return false;
    _collections[clean] = [];
    await _save();
    notifyListeners();
    return true;
  }

  Future<void> deleteCollection(String name) async {
    _collections.remove(name);
    await _save();
    notifyListeners();
  }

  /// Puts a file in a collection, starring it if it was not starred yet.
  Future<void> addToCollection(String name, String path, {FavKind? kind}) async {
    await load();
    _items.putIfAbsent(
        path, () => FavItem(path, kind ?? FavKindInfo.ofPath(path), DateTime.now()));
    final list = _collections.putIfAbsent(name, () => []);
    if (!list.contains(path)) list.add(path);
    await _save();
    notifyListeners();
  }

  Future<void> removeFromCollection(String name, String path) async {
    _collections[name]?.remove(path);
    await _save();
    notifyListeners();
  }
}

final FavouriteStore favourites = FavouriteStore();
