import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'app_look.dart';
import 'library.dart';
import 'storage_roots.dart';

/// The Music model: how a folder looks, the view settings, the folder tree and
/// the selection. The page draws what this gives it.

enum ViewLayout { list, grid }

enum CoverShape { rounded, circle, square }

/// How one folder looks: list or grid, icon size and icon shape.
class FolderLook {
  ViewLayout layout = ViewLayout.list;
  double size = 0.35; // 0 = smallest, 1 = largest
  CoverShape shape = CoverShape.rounded;

  FolderLook();

  FolderLook.fromJson(Map j) {
    try {
      layout = ViewLayout.values.byName(j['layout'] ?? layout.name);
      size = ((j['size'] ?? size) as num).toDouble().clamp(0.0, 1.0);
      shape = CoverShape.values.byName(j['shape'] ?? shape.name);
    } catch (_) {}
  }

  Map<String, dynamic> toJson() => {'layout': layout.name, 'size': size, 'shape': shape.name};
}

/// How the Music tab looks. Every folder keeps its own look: changing one
/// folder never changes another. Saved on the phone.
class MusicView extends ChangeNotifier {
  final Map<String, FolderLook> _looks = {};
  File? _file;

  /// The folder being shown.
  String get folder => musicNav.path;

  FolderLook get _look => _looks[folder] ?? FolderLook();

  ViewLayout get layout => _look.layout;
  double get size => _look.size;
  CoverShape get shape => _look.shape;

  /// Cover size in a list row.
  double get listCover => 40 + size * 80; // 40..120
  /// Width of one tile in the grid.
  double get gridTile => 90 + size * 150; // 90..240

  double radiusFor(double s) => switch (shape) {
        CoverShape.rounded => s * 0.18,
        CoverShape.circle => s / 2,
        CoverShape.square => 0,
      };

  Future<void> load() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/music_view_folders.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        j.forEach((k, v) => _looks[k as String] = FolderLook.fromJson(v as Map));
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Changes the look of the current folder only.
  void update(void Function(FolderLook v) change) {
    change(_looks.putIfAbsent(folder, FolderLook.new));
    notifyListeners();
    _file?.writeAsString(jsonEncode({for (final e in _looks.entries) e.key: e.value.toJson()}));
  }
}

final MusicView musicView = MusicView();

// ---------------------------------------------------------------------------
// Folder tree: mirrors the phone's real folders, but only the ones that
// (somewhere inside) contain songs.

const String musicRoot = '/storage/emulated/0';

String _dirOf(String path) => path.substring(0, path.lastIndexOf('/'));

class MusicNode {
  final String path;
  final List<MusicNode> folders = [];
  final List<Track> songs = []; // directly in this folder
  int total = 0; // songs in this folder and everything below it
  int newest = 0;
  String? cover;
  MusicNode(this.path);
  String get name => path == musicRoot
      ? 'main'
      : sdRoots.contains(path)
          ? 'SD card'
          : baseName(path);

  /// Every song in this folder and below it.
  List<Track> allSongs() => [
        ...songs,
        for (final f in folders) ...f.allSongs(),
      ];
}

class MusicTree {
  final Map<String, MusicNode> nodes;
  MusicTree(this.nodes);
  MusicNode get root => nodes[musicRoot]!;

  static MusicTree build(List<Track> tracks) {
    final nodes = <String, MusicNode>{musicRoot: MusicNode(musicRoot)};
    MusicNode node(String path) {
      final existing = nodes[path];
      if (existing != null) return existing;
      final n = nodes[path] = MusicNode(path);
      final parent = _dirOf(path);
      if (sdRoots.contains(path)) {
        // A memory card shows as an "SD card" folder on the main level.
        node(musicRoot).folders.add(n);
      } else if (path.startsWith('$musicRoot/') || sdRootOf(path) != null) {
        node(parent).folders.add(n);
      }
      return n;
    }

    for (final t in tracks) {
      final dir = _dirOf(t.path);
      if (dir != musicRoot && !dir.startsWith('$musicRoot/') && sdRootOf(dir) == null) continue;
      node(dir).songs.add(t);
    }
    void sum(MusicNode n) {
      n.total = n.songs.length;
      for (final t in n.songs) {
        if (t.modified > n.newest) n.newest = t.modified;
        n.cover ??= t.cover;
      }
      for (final f in n.folders) {
        sum(f);
        n.total += f.total;
        if (f.newest > n.newest) n.newest = f.newest;
        n.cover ??= f.cover;
      }
    }

    sum(nodes[musicRoot]!);
    return MusicTree(nodes);
  }
}

MusicTree? _treeCache;
List<Track>? _treeFor;

MusicTree musicTree() {
  if (!identical(_treeFor, musicLibrary.tracks)) {
    _treeFor = musicLibrary.tracks;
    _treeCache = MusicTree.build(musicLibrary.tracks);
  }
  return _treeCache!;
}

/// Where the Music tab is (which folder, or searching). Shared with the top
/// bar, which shows the path and the controls.
class MusicNav extends ChangeNotifier {
  String path = musicRoot;

  bool get atRoot => path == musicRoot;

  void open(String p) {
    path = p;
    notifyListeners();
  }

  /// Goes one level up. Returns false when already at the top.
  bool back() {
    if (path != musicRoot) {
      path = sdRoots.contains(path) ? musicRoot : _dirOf(path);
    } else {
      return false;
    }
    notifyListeners();
    return true;
  }

}

final MusicNav musicNav = MusicNav();

/// Songs ticked for a multi-select action, shared by the top bar, the list
/// and the bar of buttons at the bottom.
class MusicSelection extends ChangeNotifier {
  final Set<String> paths = {};
  bool get selecting => paths.isNotEmpty;
  int get count => paths.length;

  void toggle(String path) {
    if (!paths.remove(path)) paths.add(path);
    notifyListeners();
  }

  void addAll(Iterable<String> list) {
    paths.addAll(list);
    notifyListeners();
  }

  void clear() {
    if (paths.isEmpty) return;
    paths.clear();
    notifyListeners();
  }
}

final musicSelection = MusicSelection();
