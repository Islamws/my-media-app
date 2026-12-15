import 'music_equalizer.dart';
import 'global_search_page.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'tab_home.dart';
import 'storage_roots.dart';
import 'music_tabs.dart';
import 'music_ui.dart';
import 'playlists.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'share_sheet.dart';
import 'library.dart';
import 'app_look.dart';
import 'diagnostics.dart';
import 'nav_bar.dart' show FloatingNavBar, GlassPill;
import 'selection_bar.dart';
import 'music_folder_actions.dart';
import 'song_actions.dart';
import 'now_playing_page.dart';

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

/// The path shown in the top bar, e.g. "main/Music/" over "Tamer Hosny".
class MusicBarTitle extends StatelessWidget {
  const MusicBarTitle({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([musicNav, musicLibrary, musicSelection]),
      builder: (context, _) {
        final t = Theme.of(context).textTheme;
        if (musicSelection.selecting) {
          return Text('${musicSelection.count} selected', style: t.titleLarge);
        }
        String top;
        String main;
        if (musicNav.atRoot) {
          top = '${musicLibrary.tracks.length} songs';
          main = 'Music';
        } else {
          final sd = sdRootOf(musicNav.path);
          final rel = musicNav.path.substring((sd ?? musicRoot).length); // "/Music/x"
          final parts = ['main', if (sd != null) 'SD card', ...rel.split('/').where((s) => s.isNotEmpty)];
          main = parts.removeLast();
          top = '${parts.join('/')}/';
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(top,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall),
            Text(main,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.titleLarge),
          ],
        );
      },
    );
  }
}

/// The Music top bar carries search and one menu; everything else lives in it.
List<Widget> musicBarActions(BuildContext context) {
  // While songs are ticked the top bar only carries the count and the X.
  if (musicSelection.selecting) return const [];
  return [
    const ReportAction(),
    IconButton(
      icon: const Icon(Icons.search),
      tooltip: 'Search everything',
      onPressed: () => openGlobalSearch(context,
          folder: musicNav.path == musicRoot ? null : musicNav.path),
    ),
    PopupMenuButton<String>(
      tooltip: 'More',
      icon: const Icon(Icons.more_vert),
      onSelected: (v) {
        switch (v) {
          case 'view':
            showMusicViewSettings(context);
          case 'eq':
            openMusicEqualizer(context);
          case 'look':
            openAppearance(context);
          case 'rescan':
            musicLibrary.scan();
          case 'tabs':
            showMusicTabsSheet(context);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
            value: 'view',
            child: ListTile(
                leading: Icon(Icons.tune), title: Text('View & sort'))),
        PopupMenuItem(
            value: 'eq',
            child: ListTile(
                leading: Icon(Icons.graphic_eq), title: Text('Equalizer'))),
        PopupMenuItem(
            value: 'look',
            child: ListTile(
                leading: Icon(Icons.palette_outlined),
                title: Text('Appearance'))),
        PopupMenuItem(
            value: 'rescan',
            child: ListTile(
                leading: Icon(Icons.refresh), title: Text('Rescan songs'))),
        PopupMenuItem(
            value: 'tabs',
            child: ListTile(
                leading: Icon(Icons.tab), title: Text('Music tabs'))),
      ],
    ),
  ];
}

/// View settings for the folder being shown.
void showMusicViewSettings(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => ListenableBuilder(
        listenable: musicView,
        builder: (ctx, _) {
          final v = musicView;
          final t = Theme.of(ctx).textTheme;
          Widget label(String s) => Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Text(s, style: t.titleSmall),
              );
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('View', style: t.titleLarge),
                  Text('Only for "${musicNav.atRoot ? 'Music' : baseName(musicNav.path)}" — other folders keep their own look.',
                      style: t.bodySmall),
                  label('Layout'),
                  SegmentedButton<ViewLayout>(
                    segments: const [
                      ButtonSegment(
                          value: ViewLayout.list,
                          icon: Icon(Icons.view_list),
                          label: Text('List')),
                      ButtonSegment(
                          value: ViewLayout.grid,
                          icon: Icon(Icons.grid_view),
                          label: Text('Grid')),
                    ],
                    selected: {v.layout},
                    onSelectionChanged: (s) => v.update((v) => v.layout = s.first),
                  ),
                  label('Icon size'),
                  Row(
                    children: [
                      const Icon(Icons.photo_size_select_small, size: 18),
                      Expanded(
                        child: Slider(
                          value: v.size,
                          onChanged: (x) => v.update((v) => v.size = x),
                        ),
                      ),
                      const Icon(Icons.photo_size_select_large, size: 26),
                    ],
                  ),
                  label('Icon shape'),
                  SegmentedButton<CoverShape>(
                    segments: const [
                      ButtonSegment(
                          value: CoverShape.rounded,
                          icon: Icon(Icons.rounded_corner),
                          label: Text('Rounded')),
                      ButtonSegment(
                          value: CoverShape.circle,
                          icon: Icon(Icons.circle_outlined),
                          label: Text('Circle')),
                      ButtonSegment(
                          value: CoverShape.square,
                          icon: Icon(Icons.crop_square),
                          label: Text('Square')),
                    ],
                    selected: {v.shape},
                    onSelectionChanged: (s) => v.update((v) => v.shape = s.first),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- folders


int compareSongs(Track a, Track b) =>
    compareFolderSongs(a, b);

int compareFolders(MusicNode a, MusicNode b) =>
    a.name.toLowerCase().compareTo(b.name.toLowerCase());

/// One album or artist: its name, a line about it, and its songs.
class _Group {
  final String name;
  final String subtitle;
  final List<Track> songs;
  _Group(this.name, this.subtitle, this.songs);

  String? get cover {
    for (final t in songs) {
      if (t.cover != null) return t.cover;
    }
    return null;
  }
}

List<_Group> _albumGroups() {
  final map = <String, List<Track>>{};
  for (final t in musicLibrary.tracks) {
    final key = t.album.trim().isEmpty ? 'Unknown album' : t.album.trim();
    map.putIfAbsent(key, () => []).add(t);
  }
  final out = <_Group>[];
  map.forEach((name, songs) {
    songs.sort(compareSongs);
    final artists = {
      for (final t in songs)
        if (t.artist.trim().isNotEmpty) t.artist.trim()
    };
    final one = artists.length == 1 ? artists.first : null;
    out.add(_Group(
        name, '${songs.length} songs${one == null ? '' : ' • $one'}', songs));
  });
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

List<_Group> _artistGroups() {
  final map = <String, List<Track>>{};
  for (final t in musicLibrary.tracks) {
    final key = t.artist.trim().isEmpty ? 'Unknown artist' : t.artist.trim();
    map.putIfAbsent(key, () => []).add(t);
  }
  final out = <_Group>[];
  map.forEach((name, songs) {
    songs.sort(compareSongs);
    final albums = {
      for (final t in songs)
        if (t.album.trim().isNotEmpty) t.album.trim()
    };
    out.add(_Group(
        name,
        '${songs.length} songs${albums.isEmpty ? '' : ' • ${albums.length} albums'}',
        songs));
  });
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

_Group? _groupNamed(List<_Group> groups, String name) {
  for (final g in groups) {
    if (g.name == name) return g;
  }
  return null;
}

class MusicPage extends StatefulWidget {
  final bool isActive;
  const MusicPage({super.key, required this.isActive});

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> with WidgetsBindingObserver {
  /// The songs on screen right now, so Select all means "all of these".
  List<Track> _visible = const [];
  bool granted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    musicView.load();
    musicTabs.load();
    playlistStore.load();
    musicTabs.addListener(_tabsChanged);
    _init();
    _home = tabHome.listen('music', () {
      musicNav.open(musicRoot);
      musicDetail.close();
    });
  }

  /// Switching or choosing tabs closes whatever album, artist or playlist
  /// was open inside the old one.
  void _tabsChanged() {
    if (musicDetail.isOpen) musicDetail.close();
  }

  late final VoidCallback _home;

  @override
  void dispose() {
    tabHome.removeListener(_home);
    musicTabs.removeListener(_tabsChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !granted) _checkAccess();
  }

  Future<void> _init() async {
    await musicLibrary.load();
    await Permission.notification.request();
    await _checkAccess();
  }

  Future<void> _checkAccess() async {
    final ok = await Permission.manageExternalStorage.isGranted;
    if (!mounted) return;
    setState(() => granted = ok);
    if (ok) musicLibrary.scan();
  }

  Future<void> _askAccess() async {
    await Permission.manageExternalStorage.request();
    _checkAccess();
  }

  // ------------------------------------------------------------- one level

  /// A folder level: its subfolders first, then the songs directly in it.
  Widget _levelView(MusicNode node) {
    final v = musicView;
    final bottom = MediaQuery.of(context).padding.bottom;
    final folders = [...node.folders]..sort(compareFolders);
    final songs = [...node.songs]..sort(compareSongs);
    _visible = songs;
    final entries = <Object>[...folders, ...songs];
    if (entries.isEmpty) {
      return Center(
        child: Text(musicLibrary.scanning ? 'Looking for songs...' : 'No songs found'),
      );
    }

    Widget folderTile(MusicNode f) {
      if (v.layout == ViewLayout.grid) {
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => musicNav.open(f.path),
          onLongPress: () => showMusicFolderActions(context, f),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => _FolderArt(
                    cover: f.cover,
                    name: f.name,
                    size: box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(f.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall),
              _CountLine(f.total, f.folders.length),
            ],
          ),
        );
      }
      final s = v.listCover;
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        color: Theme.of(context)
            .colorScheme
            .surfaceContainer
            .withValues(alpha: appLook.hasBackground ? 0.6 : 1),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => musicNav.open(f.path),
          onLongPress: () => showMusicFolderActions(context, f),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
            child: Row(
              children: [
                _FolderArt(cover: f.cover, size: s, name: f.name),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(f.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 4),
                      _CountLine(f.total, f.folders.length),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.play_circle_outline),
                  tooltip: 'Play everything in this folder',
                  onPressed: () {
                    final list = f.allSongs()..sort(compareSongs);
                    playQueue(list, 0);
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.more_vert),
                  tooltip: 'Folder options',
                  onPressed: () => showMusicFolderActions(context, f),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget entry(int i) {
      final e = entries[i];
      if (e is MusicNode) return folderTile(e);
      final t = e as Track;
      final songIndex = i - folders.length;
      return _songTile(t, () => playQueue(songs, songIndex), number: songIndex + 1);
    }

    if (v.layout == ViewLayout.grid) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottom),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: v.gridTile,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.74,
        ),
        itemCount: entries.length,
        itemBuilder: (context, i) => entry(i),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(top: 4, bottom: 8 + bottom),
      itemCount: entries.length,
      itemBuilder: (context, i) => entry(i),
    );
  }

  /// One song, as a list row or a grid tile depending on the view.
  Widget _songTile(Track t, VoidCallback onTap, {int? number}) {
    final v = musicView;
    final selecting = musicSelection.selecting;
    final ticked = musicSelection.paths.contains(t.path);
    if (v.layout == ViewLayout.grid) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => selecting ? musicSelection.toggle(t.path) : onTap(),
        onLongPress: () => musicSelection.toggle(t.path),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final s = box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight;
                  return Stack(
                    children: [
                      Cover(path: t.cover, size: s, radius: v.radiusFor(s)),
                      if (ticked)
                        Positioned(
                          left: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                shape: BoxShape.circle),
                            child: Icon(Icons.check_circle,
                                size: 16,
                                color: Theme.of(context).colorScheme.primary),
                          ),
                        ),
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: CurrentSong(
                          path: t.path,
                          builder: (context, current, playing) => !current
                              ? const SizedBox.shrink()
                              : Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.6),
                                    shape: BoxShape.circle,
                                  ),
                                  child: PlayingBars(
                                      playing: playing,
                                      color: Theme.of(context).colorScheme.primary,
                                      size: 16),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Text(number == null ? t.title : '$number. ${t.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall),
            Text(t.artist.isEmpty ? fmtDuration(t.durationMs) : t.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
    }
    final s = v.listCover;
    final sub = [t.artist, t.album].where((s) => s.isNotEmpty).join(' • ');
    return CurrentSong(
      path: t.path,
      builder: (context, current, playing) => _songRow(t, onTap, s, sub, current, playing, number),
    );
  }

  Widget _songRow(Track t, VoidCallback onTap, double s, String sub, bool current, bool playing, int? number) {
    final v = musicView;
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    final selecting = musicSelection.selecting;
    final ticked = musicSelection.paths.contains(t.path);
    return InkWell(
      onTap: () => selecting ? musicSelection.toggle(t.path) : onTap(),
      onLongPress: () => musicSelection.toggle(t.path),
      child: ColoredBox(
        color: ticked ? accent.withValues(alpha: 0.14) : Colors.transparent,
        child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 0, 8),
        child: Row(
          children: [
            if (selecting) ...[
              Icon(ticked ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: ticked ? accent : scheme.onSurfaceVariant, size: 22),
              const SizedBox(width: 10),
            ],
            Cover(path: t.cover, size: s, radius: v.radiusFor(s)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(number == null ? t.title : '$number. ${t.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: current ? accent : null,
                          fontWeight: current ? FontWeight.w600 : null)),
                  Text(sub.isEmpty ? baseName(t.path) : sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (current) ...[
              PlayingBars(playing: playing, color: accent),
              const SizedBox(width: 10),
            ],
            Text(fmtDuration(t.durationMs),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: current ? accent : null)),
            if (!selecting)
              IconButton(
                tooltip: 'More',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.more_vert, size: 20),
                onPressed: () => showSongActions(context, t),
              )
            else
              const SizedBox(width: 12),
          ],
        ),
      ),
      ),
    );
  }

  /// A flat list of songs (All songs, or search results).
  Widget _flatSongs(List<Track> list, {bool numbered = false}) {
    _visible = list;
    final v = musicView;
    final bottom = MediaQuery.of(context).padding.bottom;
    if (list.isEmpty) {
      return const Center(child: Text('No results'));
    }
    if (v.layout == ViewLayout.grid) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottom),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: v.gridTile,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.74,
        ),
        itemCount: list.length,
        itemBuilder: (context, i) => _songTile(list[i], () => playQueue(list, i), number: numbered ? i + 1 : null),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(top: 4, bottom: 8 + bottom),
      itemCount: list.length,
      itemExtent: v.listCover + 16,
      itemBuilder: (context, i) => _songTile(list[i], () => playQueue(list, i), number: numbered ? i + 1 : null),
    );
  }

  Widget _scanBanner() {
    if (!musicLibrary.scanning) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: musicLibrary.scanned,
      builder: (context, n, _) {
        final total = musicLibrary.total;
        return Column(
          children: [
            LinearProgressIndicator(value: total > 0 ? n / total : null),
            Padding(
              padding: const EdgeInsets.all(4),
              child: Text(
                total > 0 ? 'Scanning $n / $total' : 'Looking for songs...',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------- music tabs

  /// All songs in one flat list.
  Widget _songsTab() {
    final list = [...musicLibrary.tracks]..sort(compareSongs);
    if (list.isEmpty) {
      return Center(
        child: Text(
            musicLibrary.scanning ? 'Looking for songs...' : 'No songs found'),
      );
    }
    return _flatSongs(list);
  }

  Widget _albumsTab() {
    final groups = _albumGroups();
    if (groups.isEmpty) return const Center(child: Text('No albums found'));
    return _groupList(groups,
        circle: false, open: (name) => musicDetail.openAlbum(name));
  }

  Widget _artistsTab() {
    final groups = _artistGroups();
    if (groups.isEmpty) return const Center(child: Text('No artists found'));
    return _groupList(groups,
        circle: true, open: (name) => musicDetail.openArtist(name));
  }

  Widget _groupList(List<_Group> groups,
      {required bool circle, required void Function(String) open}) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return ListView.builder(
      padding: EdgeInsets.only(top: 4, bottom: 8 + bottom),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        return _groupRow(
          g,
          circle: circle,
          onTap: () => open(g.name),
          onPlay: () => playQueue(g.songs, 0),
        );
      },
    );
  }

  Widget _groupRow(_Group g,
      {required bool circle,
      required VoidCallback onTap,
      required VoidCallback onPlay}) {
    final s = musicView.listCover * 0.8;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Cover(
                path: g.cover,
                size: s,
                radius: circle ? s / 2 : musicView.radiusFor(s)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge),
                  Text(g.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.play_circle_outline),
              tooltip: 'Play',
              onPressed: onPlay,
            ),
          ],
        ),
      ),
    );
  }

  Widget _albumDetail(String name) {
    final g = _groupNamed(_albumGroups(), name);
    if (g == null) return _albumsTab();
    return _songDetail(g.name, g.subtitle, g.songs);
  }

  Widget _artistDetail(String name) {
    final g = _groupNamed(_artistGroups(), name);
    if (g == null) return _artistsTab();
    return _songDetail(g.name, g.subtitle, g.songs);
  }

  /// The songs of one album or artist, with a small header to go back.
  Widget _songDetail(String title, String subtitle, List<Track> songs) {
    _visible = songs;
    final bottom = MediaQuery.of(context).padding.bottom;
    return Column(
      children: [
        _detailHeader(title, subtitle,
            onPlayAll: songs.isEmpty ? null : () => playQueue(songs, 0)),
        Expanded(
          child: songs.isEmpty
              ? const Center(child: Text('No songs'))
              : ListView.builder(
                  padding: EdgeInsets.only(top: 4, bottom: 8 + bottom),
                  itemCount: songs.length,
                  itemExtent: musicView.listCover + 16,
                  itemBuilder: (context, i) =>
                      _songTile(songs[i], () => playQueue(songs, i)),
                ),
        ),
      ],
    );
  }

  Widget _detailHeader(String title, String subtitle,
      {VoidCallback? onPlayAll}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 6, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Back',
            onPressed: musicDetail.close,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium),
                Text(subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.play_circle_outline),
            tooltip: 'Play all',
            onPressed: onPlayAll,
          ),
        ],
      ),
    );
  }

  Widget _playlistsTab() {
    final bottom = MediaQuery.of(context).padding.bottom;
    if (playlistStore.items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.queue_music, size: 56),
              const SizedBox(height: 12),
              const Text('No playlists yet', textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text('Hold a song and choose "Add to playlist".',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 14),
              FilledButton.tonal(
                onPressed: () => newPlaylistDialog(context),
                child: const Text('New playlist'),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(top: 4, bottom: 8 + bottom),
      itemCount: playlistStore.items.length + 1,
      itemBuilder: (context, i) {
        if (i == playlistStore.items.length) {
          return ListTile(
            leading: const Icon(Icons.add),
            title: const Text('New playlist'),
            onTap: () => newPlaylistDialog(context),
          );
        }
        final p = playlistStore.items[i];
        final s = musicView.listCover * 0.8;
        return InkWell(
          onTap: () => musicDetail.openPlaylist(p.name),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(
              children: [
                Container(
                  width: s,
                  height: s,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(musicView.radiusFor(s)),
                  ),
                  child: Icon(Icons.queue_music,
                      size: s * 0.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyLarge),
                      Text('${p.paths.length} songs',
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Playlist options',
                  onSelected: (v) => _playlistMenu(p, v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('Rename')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _playlistMenu(Playlist p, String action) async {
    if (action == 'rename') {
      final old = p.name;
      final name = await playlistNameDialog(context,
          title: 'Rename playlist', initial: old);
      if (name == null || !mounted) return;
      playlistStore.rename(p, name);
      if (musicDetail.playlist == old) musicDetail.openPlaylist(p.name);
      return;
    }
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Delete "${p.name}"?'),
          content: const Text('The songs stay on your phone.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      if (musicDetail.playlist == p.name) musicDetail.close();
      playlistStore.remove(p);
    }
  }

  Widget _playlistDetail(String name) {
    final p = playlistStore.byName(name);
    if (p == null) return _playlistsTab();
    final songs = playlistStore.tracksOf(p);
    _visible = songs;
    final bottom = MediaQuery.of(context).padding.bottom;
    return Column(
      children: [
        _detailHeader(p.name, '${songs.length} songs',
            onPlayAll: songs.isEmpty ? null : () => playQueue(songs, 0)),
        Expanded(
          child: songs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.queue_music, size: 56),
                        const SizedBox(height: 12),
                        const Text('No songs in this playlist yet',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 4),
                        Text('Hold a song and choose "Add to playlist".',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.only(top: 4, bottom: 8 + bottom),
                  itemCount: songs.length,
                  itemExtent: musicView.listCover + 16,
                  itemBuilder: (context, i) {
                    final t = songs[i];
                    final s = musicView.listCover;
                    return CurrentSong(
                      path: t.path,
                      builder: (context, current, playing) => InkWell(
                        onTap: () => playQueue(songs, i),
                        onLongPress: () => showSongActions(context, t),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 0, 8),
                          child: Row(
                            children: [
                              Cover(
                                  path: t.cover,
                                  size: s,
                                  radius: musicView.radiusFor(s)),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(t.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyLarge
                                            ?.copyWith(
                                                color: current
                                                    ? Theme.of(context)
                                                        .colorScheme
                                                        .primary
                                                    : null)),
                                    Text(
                                        t.artist.isEmpty
                                            ? baseName(t.path)
                                            : t.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline,
                                    size: 20),
                                tooltip: 'Remove from playlist',
                                onPressed: () =>
                                    playlistStore.removeSong(p, t.path),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// The buttons above the song bar while songs are ticked.
  List<SelAction>? _selActions() {
    if (!musicSelection.selecting) return null;
    final byPath = {for (final t in musicLibrary.tracks) t.path: t};
    final tracks = [
      for (final p in musicSelection.paths)
        if (byPath[p] != null) byPath[p]!
    ];
    final visible = _visible.map((t) => t.path).toList();
    final all = visible.isNotEmpty && musicSelection.paths.containsAll(visible);
    return [
      SelAction(all ? Icons.deselect : Icons.select_all, all ? 'None' : 'Select all', () {
        all ? musicSelection.clear() : musicSelection.addAll(visible);
      }),
      SelAction(Icons.playlist_add, 'Playlist', () => showAddToPlaylistMany(context, tracks)),
      SelAction(Icons.share_outlined, 'Share',
          () => shareFiles([for (final t in tracks) t.path])),
      SelAction(Icons.copy, 'Copy', () => copyOrMoveSongs(context, tracks, move: false)),
      SelAction(Icons.content_cut, 'Cut', () => copyOrMoveSongs(context, tracks, move: true)),
      SelAction(Icons.delete_outline, 'Delete', () => deleteSongs(context, tracks),
          danger: true),
      if (tracks.length == 1)
        SelAction(Icons.info_outline, 'Details', () => showSongDetails(context, tracks.first)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (!granted) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.folder_open, size: 64),
              const SizedBox(height: 16),
              const Text(
                'To find your music, allow access to all files.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _askAccess,
                child: const Text('Grant access'),
              ),
            ],
          ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        musicLibrary,
        musicView,
        musicNav,
        musicTabs,
        musicDetail,
        playlistStore,
        musicSelection
      ]),
      builder: (context, _) {
        final tree = musicTree();
        final nav = musicNav;
        selectionBars.set('music', _selActions());
        Widget body;
        if (musicTabs.current == MusicTab.songs) {
          body = _songsTab();
        } else if (musicTabs.current == MusicTab.albums) {
          body = musicDetail.showsIn(MusicTab.albums)
              ? _albumDetail(musicDetail.album!)
              : _albumsTab();
        } else if (musicTabs.current == MusicTab.artists) {
          body = musicDetail.showsIn(MusicTab.artists)
              ? _artistDetail(musicDetail.artist!)
              : _artistsTab();
        } else if (musicTabs.current == MusicTab.playlists) {
          body = musicDetail.showsIn(MusicTab.playlists)
              ? _playlistDetail(musicDetail.playlist!)
              : _playlistsTab();
        } else {
          // The folder may be gone after a rescan: fall back to its nearest
          // parent that still has songs.
          var path = nav.path;
          while (!tree.nodes.containsKey(path) && path.length > musicRoot.length && !sdRoots.contains(path)) {
            path = _dirOf(path);
          }
          final node = tree.nodes[path] ?? tree.root;
          body = _levelView(node);
        }
        return PopScope(
          canPop: (!musicSelection.selecting && nav.atRoot && !musicDetail.isOpen) ||
              !widget.isActive,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (musicSelection.selecting) {
              musicSelection.clear();
            } else if (musicDetail.isOpen) {
              musicDetail.close();
            } else {
              nav.back();
            }
          },
          child: Column(
            children: [
              // Only with two or more tabs: one tab keeps the screen as it is.
              if (musicTabs.showsBar) const MusicTabBar(),
              _scanBanner(),
              Expanded(child: body),
            ],
          ),
        );
      },
    );
  }
}

class _FolderArt extends StatelessWidget {
  final String? cover;
  final double size;
  final String name;
  const _FolderArt({required this.cover, required this.size, required this.name});

  @override
  Widget build(BuildContext context) {
    final r = musicView.radiusFor(size);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          cover == null
              ? FolderIcon(name: name, size: size, radius: r)
              : Cover(path: cover, size: size, radius: r),
          // Small folder badge so folders are easy to tell from songs.
          if (cover != null)
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: ListenableBuilder(
                  listenable: appLook,
                  builder: (_, __) => Icon(Icons.folder,
                      size: (size * 0.18).clamp(12.0, 22.0), color: appLook.folderColorFor(name)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "♪ 233 • 📁 19": songs inside (all levels) and direct subfolders.
class _CountLine extends StatelessWidget {
  final int songs;
  final int folders;
  const _CountLine(this.songs, this.folders);

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Row(
      children: [
        Icon(Icons.music_note, size: 14, color: style?.color),
        const SizedBox(width: 2),
        Text('$songs', style: style),
        if (folders > 0) ...[
          Text('  •  ', style: style),
          Icon(Icons.folder_outlined, size: 14, color: style?.color),
          const SizedBox(width: 2),
          Text('$folders', style: style),
        ],
      ],
    );
  }
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: miniPlayerClosed,
      builder: (context, closed, _) => closed
          ? const SizedBox.shrink()
          : StreamBuilder<PlayerState>(
      stream: player.playerStateStream,
      initialData: player.playerState,
      builder: (context, stateSnap) {
        final state = stateSnap.data?.processingState;
        // Nothing loaded, or a stream that never started: show nothing at all
        // instead of an empty bar.
        if (state == null ||
            state == ProcessingState.idle ||
            state == ProcessingState.loading) {
          return const SizedBox.shrink();
        }
        return StreamBuilder<SequenceState?>(
          stream: player.sequenceStateStream,
          initialData: player.sequenceState,
          builder: (context, snap) {
            final tag = snap.data?.currentSource?.tag;
            if (tag is! MediaItem) return const SizedBox.shrink();
            return MiniPlayerPill(tag: tag);
          },
        );
      },
    ),
    );
  }
}


/// The song bar above the tabs: a frosted pill like the tabs bar.
/// How far up he has to drag the mini player before letting go opens the Now
/// Playing screen, and how fast a flick counts even if it is short.
const miniPlayerOpenDrag = 36.0;
const miniPlayerOpenVelocity = 400.0;

bool miniPlayerOpens({required double drag, required double velocity}) =>
    drag <= -miniPlayerOpenDrag || velocity <= -miniPlayerOpenVelocity;

class MiniPlayerPill extends StatefulWidget {
  final MediaItem tag;
  const MiniPlayerPill({super.key, required this.tag});

  @override
  State<MiniPlayerPill> createState() => _MiniPlayerPillState();
}

class _MiniPlayerPillState extends State<MiniPlayerPill> {
  MediaItem get tag => widget.tag;

  /// How far the bar has been pulled up. Negative is up; it never goes below
  /// the resting place, so a downward drag simply does nothing.
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
        final scheme = Theme.of(context).colorScheme;
        Widget btn(IconData icon, VoidCallback onTap, {double size = 24, String? tip}) => IconButton(
              tooltip: tip,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 38, height: 40),
              icon: Icon(icon, size: size),
              onPressed: onTap,
            );
        // The same glass as the tabs bar below it, so the two read as one
        // material over his background: same blur, same fill, same border.
        // Dragging it up opens Now Playing, the way every music app does it;
        // the buttons inside still take their own taps, because a drag only
        // wins once the finger has actually moved.
        return GestureDetector(
          onVerticalDragUpdate: (d) => setState(() =>
              _drag = (_drag + d.delta.dy).clamp(-80.0, 0.0)),
          onVerticalDragEnd: (d) {
            final open = miniPlayerOpens(
                drag: _drag, velocity: d.primaryVelocity ?? 0);
            setState(() => _drag = 0);
            if (open) openNowPlaying(context);
          },
          onVerticalDragCancel: () => setState(() => _drag = 0),
          child: Transform.translate(
            offset: Offset(0, _drag * 0.45),
            child: GlassPill(
          radius: FloatingNavBar.height / 2,
          child: SizedBox(
            height: FloatingNavBar.height,
            child: Stack(
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: () => openNowPlaying(context),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 6, 0),
                      child: Row(
                        children: [
                          ListenableBuilder(
                            listenable: musicLibrary,
                            builder: (_, __) => Cover(
                                path: musicLibrary.trackFor(tag.id).cover ??
                                    artworkFileOf(tag),
                                size: 44,
                                radius: 12),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tag.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                if (isLiveItem(tag))
                                  const Padding(
                                    padding: EdgeInsets.only(top: 3),
                                    child: LiveBadge(compact: true),
                                  )
                                else if (tag.artist != null)
                                  Text(tag.artist!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.onSurfaceVariant)),
                              ],
                            ),
                          ),
                          btn(Icons.skip_previous, player.seekToPrevious),
                          StreamBuilder<PlayerState>(
                            stream: player.playerStateStream,
                            builder: (context, st) {
                              final playing = st.data?.playing ?? false;
                              return btn(playing ? Icons.pause : Icons.play_arrow,
                                  playing ? player.pause : player.play,
                                  size: 28);
                            },
                          ),
                          btn(Icons.skip_next, player.seekToNext),
                          btn(Icons.close, closePlayer, size: 20, tip: 'Close'),
                        ],
                      ),
                    ),
                  ),
                ),
                // Progress along the bottom edge of the pill. A live station
                // has no length, so it shows no line at all.
                if (!isLiveItem(tag))
                  Positioned(
                  left: 22,
                  right: 22,
                  bottom: 3,
                  child: StreamBuilder<Duration>(
                    stream: player.positionStream,
                    builder: (context, ps) {
                      final total = player.duration?.inMilliseconds ?? 0;
                      final pos = ps.data?.inMilliseconds ?? 0;
                      return LinearProgressIndicator(
                        value: total > 0 ? (pos / total).clamp(0.0, 1.0) : 0.0,
                        minHeight: 2,
                        borderRadius: BorderRadius.circular(1),
                        backgroundColor: Colors.transparent,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
            ),
          ),
        );
  }
}


/// Rebuilds [builder] with whether [path] is the song loaded in the player
/// right now, and whether it is playing.
class CurrentSong extends StatelessWidget {
  const CurrentSong({super.key, required this.path, required this.builder});
  final String path;
  final Widget Function(BuildContext context, bool current, bool playing) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      initialData: player.sequenceState,
      builder: (context, snap) {
        final tag = snap.data?.currentSource?.tag;
        final current = tag is MediaItem && tag.id == path;
        if (!current) return builder(context, false, false);
        return StreamBuilder<bool>(
          stream: player.playingStream,
          initialData: player.playing,
          builder: (context, p) => builder(context, true, p.data ?? false),
        );
      },
    );
  }
}

/// Three little bouncing bars: the "this song is playing" mark.
class PlayingBars extends StatefulWidget {
  const PlayingBars({super.key, required this.playing, required this.color, this.size = 18});
  final bool playing;
  final Color color;
  final double size;

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    if (widget.playing) _c.repeat();
  }

  @override
  void didUpdateWidget(PlayingBars old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.playing && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.size;
    return SizedBox(
      width: h,
      height: h,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: h / 5,
                height: h * (widget.playing
                    ? 0.3 + 0.7 * (0.5 + 0.5 * math.sin((_c.value + i * 0.33) * 2 * math.pi)).abs()
                    : const [0.45, 0.8, 0.6][i]),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(h / 10),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
