import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'library.dart' show baseName;
import 'media_index.dart';
import 'media_store.dart';
import 'sort_order.dart';
import 'storage_roots.dart';
import 'sort_order.dart' show SortOrder;

/// The Photos model: what a photo is, what an album is, where they are read
/// from, what order they are shown in, and the settings the page keeps. The
/// page builds widgets from what this gives it and never sorts or reads files
/// itself.

const photoExtensions = {
  '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic', '.heif',
};

bool isPhotoPath(String path) {
  final i = path.lastIndexOf('.');
  return i != -1 && photoExtensions.contains(path.substring(i).toLowerCase());
}

String dirOf(String path) => path.substring(0, path.lastIndexOf('/'));

bool _underRoot(String path, List<String> roots) => underRoot(path, roots);

bool _hiddenPath(String path) =>
    hiddenPath(path, appData: isAppDataDir);

class ViewerPrefs {
  static bool vertical = false;
  static File? _file;

  static Future<void> load() async {
    try {
      _file = File('${(await getApplicationSupportDirectory()).path}/photo_viewer.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        vertical = j['vertical'] == true;
      }
    } catch (_) {}
  }

  static void save() {
    try {
      _file?.writeAsString(jsonEncode({'vertical': vertical}));
    } catch (_) {}
  }
}

class PhotoFile {
  final String path;
  final int size;
  final DateTime modified;
  const PhotoFile(this.path, this.size, this.modified);
}

class PhotoFolder {
  final String path;
  final List<PhotoFile> photos; // newest first
  const PhotoFolder(this.path, this.photos);
  DateTime get latest => photos.first.modified;
}

class PhotoLibrary extends ChangeNotifier {
  List<PhotoFolder> folders = []; // folder with the newest photo first
  bool scanning = false;
  bool hasScanned = false;
  bool fromIndex = false; // what is on screen came from the saved index

  static const _indexName = 'photos';

  /// Opens on the saved index, then catches up in the background. The first
  /// launch, or a lost index, falls back to the walk.
  Future<void> open() async {
    if (hasScanned || scanning) return;
    final entries = await MediaIndex.load(_indexName);
    if (entries.isNotEmpty) {
      applyIndex(entries);
      notifyListeners();
    }
    // The walk still happens, but nothing waits for it any more.
    unawaited(scan());
    watchForChanges();
  }

  bool _watching = false;
  bool _changedWhileScanning = false;

  /// Android tells the app when a photo appears or goes, so the library catches
  /// up without waiting for him to pull to refresh.
  void watchForChanges() {
    if (_watching) return;
    _watching = true;
    unawaited(watchMediaStore(() {
      if (scanning) {
        _changedWhileScanning = true;
        return;
      }
      unawaited(scan());
    }));
  }

  /// Builds the albums from saved entries alone. No file is touched, so this
  /// is safe to call while the app is starting.
  void applyIndex(Map<String, IndexEntry> entries) {
    final groups = <String, List<PhotoFile>>{};
    for (final e in entries.entries) {
      groups
          .putIfAbsent(dirOf(e.key), () => [])
          .add(PhotoFile(e.key, e.value.size,
              DateTime.fromMillisecondsSinceEpoch(e.value.modified)));
    }
    folders = [for (final g in groups.entries) PhotoFolder(g.key, g.value)];
    _sortAll();
    hasScanned = true;
    fromIndex = true;
  }

  Map<String, IndexEntry> indexEntries() => {
        for (final f in folders)
          for (final p in f.photos)
            p.path: IndexEntry(p.size, p.modified.millisecondsSinceEpoch)
      };

  void _indexSoon() =>
      MediaIndex.saveSoon(_indexName, indexEntries);

  /// Asks Android's media store first: a query instead of a walk over the whole
  /// card. Albums the store does not report (a folder carrying a .nomedia file,
  /// for example, which the app shows today) keep a listing of their own, and a
  /// store that cannot answer falls back to the walk exactly as before. Nothing
  /// is listed twice: a path the store and the walk both know is kept once.
  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    final roots = await findStorageRoots();
    final out = <PhotoFile>[];
    final fromStore = await mediaStorePhotos();
    if (fromStore != null && fromStore.isNotEmpty) {
      for (final p in fromStore) {
        if (!_underRoot(p.path, roots)) continue;
        if (!isPhotoPath(p.path)) continue;
        if (_hiddenPath(p.path)) continue;
        out.add(PhotoFile(p.path, p.size,
            DateTime.fromMillisecondsSinceEpoch(p.modified)));
      }
      // Folders the index already knows that the store did not report.
      final seen = {for (final f in out) dirOf(f.path)};
      for (final f in folders) {
        if (seen.contains(f.path)) continue;
        if (!_underRoot(f.path, roots)) continue;
        await _walk(Directory(f.path), out);
      }
    } else {
      for (final root in roots) {
        await _walk(Directory(root), out);
      }
    }
    final byPath = <String, PhotoFile>{};
    for (final f in out) {
      final old = byPath[f.path];
      if (old == null || f.modified.isAfter(old.modified)) byPath[f.path] = f;
    }
    final groups = <String, List<PhotoFile>>{};
    for (final f in byPath.values) {
      groups.putIfAbsent(dirOf(f.path), () => []).add(f);
    }
    folders = [
      for (final e in groups.entries) PhotoFolder(e.key, e.value),
    ];
    _sortAll();
    hasScanned = true;
    fromIndex = false;
    scanning = false;
    notifyListeners();
    await MediaIndex.flush(_indexName, indexEntries());
    if (_changedWhileScanning) {
      _changedWhileScanning = false;
      unawaited(scan());
    }
  }

  /// Bumped whenever the library changes, so callers can tell whether an order
  /// they worked out earlier is still good.
  int revision = 0;

  final Map<String, List<PhotoFolder>> _albumOrders = {};
  final Map<String, List<PhotoFile>> _photoOrders = {};

  /// The albums in the order he chose. Worked out once, not on every build.
  List<PhotoFolder> albumsIn(SortOrder order) =>
      _albumOrders[order.name] ??= sortedAlbums(folders, order);

  /// One album's photos in the order he chose. Worked out once, not on every
  /// build.
  List<PhotoFile> orderedIn(PhotoFolder folder, SortOrder order) =>
      _photoOrders['${folder.path}#${order.name}'] ??=
          orderedPhotos(folder, order);

  void _forgetOrders() {
    _albumOrders.clear();
    _photoOrders.clear();
    revision++;
  }

  void _sortAll() {
    _forgetOrders();
    for (final f in folders) {
      f.photos.sort((a, b) => b.modified.compareTo(a.modified));
    }
    folders.removeWhere((f) => f.photos.isEmpty);
    folders.sort((a, b) => b.latest.compareTo(a.latest));
  }

  /// Forget a photo (after it was moved to the bin).
  void remove(String path) {
    for (final f in folders) {
      f.photos.removeWhere((p) => p.path == path);
    }
    _sortAll();
    notifyListeners();
    _indexSoon();
  }

  /// Add a photo back (after it was restored from the bin).
  Future<void> add(String path) => addIndexed([path]);

  Future<void> addIndexed(Iterable<String> paths) async {
    final fresh = <PhotoFile>[];
    for (final path in paths.toSet()) {
      if (!isPhotoPath(path)) continue;
      try {
        final stat = await File(path).stat();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          fresh.add(PhotoFile(path, stat.size, stat.modified));
        }
      } on FileSystemException { /* The file can disappear after indexing. */ }
    }
    if (fresh.isEmpty) return;
    final groups = {for (final f in folders) f.path: {for (final p in f.photos) p.path: p}};
    var changed = false;
    for (final p in fresh) {
      final group = groups.putIfAbsent(dirOf(p.path), () => <String, PhotoFile>{});
      final previous = group[p.path];
      if (previous?.modified == p.modified && previous?.size == p.size) continue;
      group[p.path] = p;
      changed = true;
    }
    if (!changed) return;
    folders = [for (final e in groups.entries) PhotoFolder(e.key, e.value.values.toList())];
    _sortAll();
    notifyListeners();
    _indexSoon();
  }

  /// Forgets the album [dir] and every album inside it.
  void forgetTree(String dir) {
    _forgetOrders();
    folders.removeWhere((f) => f.path == dir || f.path.startsWith('$dir/'));
    notifyListeners();
    _indexSoon();
  }

  /// Reads the photos under [dir] (after a copy, move or rename).
  Future<void> addTree(String dir) async {
    final out = <PhotoFile>[];
    if (isPhotoPath(dir)) {
      await add(dir);
      return;
    }
    await _walk(Directory(dir), out);
    folders.removeWhere((f) => f.path == dir || f.path.startsWith('$dir/'));
    final groups = <String, List<PhotoFile>>{};
    for (final f in out) {
      groups.putIfAbsent(dirOf(f.path), () => []).add(f);
    }
    for (final e in groups.entries) {
      folders.add(PhotoFolder(e.key, e.value));
    }
    _sortAll();
    notifyListeners();
  }

  Future<void> _walk(Directory dir, List<PhotoFile> out) async {
    try {
      await for (final e in dir.list(followLinks: false)) {
        final name = baseName(e.path);
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          if (isAppDataDir(e.path)) continue;
          await _walk(e, out);
        } else if (e is File && isPhotoPath(e.path)) {
          try {
            final s = await e.stat();
            out.add(PhotoFile(e.path, s.size, s.modified));
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}

final PhotoLibrary photoLibrary = PhotoLibrary();

class AlbumPrefs extends ChangeNotifier {
  Set<String> locked = {};
  Set<String> hidden = {};
  List<String> pinned = []; // first = number 1
  File? _file;

  AlbumPrefs() {
    _load();
  }

  Future<void> _load() async {
    try {
      _file = File('${(await getApplicationSupportDirectory()).path}/photo_albums.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        locked = {...(j['locked'] as List? ?? []).cast<String>()};
        hidden = {...(j['hidden'] as List? ?? []).cast<String>()};
        pinned = [...(j['pinned'] as List? ?? []).cast<String>()];
        notifyListeners();
      }
    } catch (_) {}
  }

  void _save() {
    notifyListeners();
    _file?.writeAsString(
        jsonEncode({'locked': [...locked], 'hidden': [...hidden], 'pinned': pinned}));
  }

  bool isLocked(String dir) => locked.contains(dir);
  bool isHidden(String dir) => hidden.contains(dir);
  bool isPinned(String dir) => pinned.contains(dir);

  /// Pinning puts the album at number 1; unpinning drops it back.
  void setPinned(String dir, bool on) {
    pinned.remove(dir);
    if (on) pinned.insert(0, dir);
    _save();
  }

  void setLocked(String dir, bool on) {
    on ? locked.add(dir) : locked.remove(dir);
    _save();
  }

  void setHidden(String dir, bool on) {
    on ? hidden.add(dir) : hidden.remove(dir);
    _save();
  }

  /// Keeps the lock / hidden mark when an album is renamed or moved.
  void moved(String from, String to) {
    Set<String> fix(Set<String> s) => {
          for (final p in s)
            p == from ? to : (p.startsWith('$from/') ? to + p.substring(from.length) : p)
        };
    locked = fix(locked);
    hidden = fix(hidden);
    pinned = [for (final p in pinned) p == from ? to : (p.startsWith('$from/') ? to + p.substring(from.length) : p)];
    _save();
  }

  void removed(String dir) {
    locked.removeWhere((p) => p == dir || p.startsWith('$dir/'));
    hidden.removeWhere((p) => p == dir || p.startsWith('$dir/'));
    pinned.removeWhere((p) => p == dir || p.startsWith('$dir/'));
    _save();
  }
}

final AlbumPrefs albumPrefs = AlbumPrefs();

/// The "All photos" album (not a real folder).
const allPhotosKey = '__all_photos__';

/// The phone's main folders always come first: Camera, Screenshots,
/// Download, Pictures. Others get null.
int? systemRank(String dir) {
  final name = baseName(dir).toLowerCase();
  final parent = dir.substring(0, dir.lastIndexOf('/'));
  final top = isStorageRoot(parent);
  if (name == 'camera' || (top && name == 'dcim')) return 0;
  if (name == 'screenshots' || name == 'screenshot') return 1;
  if (top && (name == 'download' || name == 'downloads')) return 2;
  if (top && name == 'pictures') return 3;
  return null;
}

/// What a tap on tile [index] opens: the viewer pages through the very list
/// the grid is showing. Handing the viewer the album's own order instead is
/// what opened a different photo from the one under his finger.
({List<PhotoFile> photos, int index}) viewerTargetFor(
        List<PhotoFile> shown, int index) =>
    (photos: shown, index: shown.isEmpty ? 0 : index.clamp(0, shown.length - 1));

/// The part of [all] the grid puts in its list: a prefix of the order, grown as
/// he scrolls, so a folder of thousands of photos opens on the first screen.
List<PhotoFile> pagedPhotos(List<PhotoFile> all, int limit) =>
    all.length <= limit ? all : all.sublist(0, limit);

/// The albums of the Photos page in the order he chose there. Kept apart from
/// the page so the ordering can be checked without building the grid.
List<PhotoFolder> sortedAlbums(List<PhotoFolder> albums, SortOrder order) {
  final list = [...albums];
  int bytes(PhotoFolder f) => f.photos.fold(0, (n, p) => n + p.size);
  switch (order) {
    case SortOrder.newest:
      list.sort((a, b) => b.latest.compareTo(a.latest));
    case SortOrder.oldest:
      list.sort((a, b) => a.latest.compareTo(b.latest));
    case SortOrder.largest:
      list.sort((a, b) => bytes(b).compareTo(bytes(a)));
    case SortOrder.smallest:
      list.sort((a, b) => bytes(a).compareTo(bytes(b)));
    case SortOrder.nameNatural || SortOrder.longest || SortOrder.type:
      list.sort((a, b) => naturalCompare(baseName(a.path), baseName(b.path)));
  }
  return list;
}

/// One album's photos in the order the grid shows them.
List<PhotoFile> orderedPhotos(PhotoFolder folder, SortOrder sort) {
  final list = [...folder.photos];
  int byName(PhotoFile a, PhotoFile b) =>
      naturalCompare(baseName(a.path), baseName(b.path));
  list.sort((a, b) => switch (sort) {
        SortOrder.nameNatural => byName(a, b),
        SortOrder.newest => b.modified.compareTo(a.modified),
        SortOrder.oldest => a.modified.compareTo(b.modified),
        SortOrder.largest => b.size.compareTo(a.size),
        SortOrder.smallest => a.size.compareTo(b.size),
        SortOrder.longest || SortOrder.type => byName(a, b),
      });
  return list;
}
