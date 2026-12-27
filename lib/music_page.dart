import 'drag_select.dart';
import 'music_equalizer.dart';
import 'global_search_page.dart';
import 'dart:math' as math;
import 'tab_home.dart';
import 'storage_roots.dart';
import 'music_tabs.dart';
import 'music_ui.dart';
import 'playlists.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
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

import 'music_model.dart';
import 'music_extras.dart';
import 'activity_profile.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

export 'music_model.dart';

String _dirOf(String path) => path.substring(0, path.lastIndexOf('/'));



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
          return Text(tr('${musicSelection.count} selected'), style: t.titleLarge);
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
            Text(tr(top),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall),
            Text(tr(main),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.titleLarge),
          ],
        );
      },
    );
  }
}

/// The Music top bar carries one menu; everything, search included, lives in it.
List<Widget> musicBarActions(BuildContext context) {
  // While songs are ticked the top bar only carries the count and the X.
  if (musicSelection.selecting) return const [];
  return [
    const ReportAction(),
    GlassMenuButton<String>(
      tooltip: tr('More'),
      icon: const Icon(Icons.more_vert),
      onSelected: (v) {
        switch (v) {
          case 'search':
            openGlobalSearch(context,
                folder: musicNav.path == musicRoot ? null : musicNav.path);
          case 'tabs':
            showMusicTabsSheet(context);
          case 'look':
            openAppearance(context);
          case 'view':
            showMusicViewSettings(context);
          case 'rescan':
            musicLibrary.scan();
          case 'eq':
            openMusicEqualizer(context);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
            value: 'search',
            child: ListTile(leading: Icon(Icons.search), title: Text(tr('Search')))),
        PopupMenuItem(
            value: 'tabs',
            child: ListTile(leading: Icon(Icons.tab), title: Text(tr('Tabs')))),
        PopupMenuItem(
            value: 'look',
            child: ListTile(
                leading: Icon(Icons.palette_outlined),
                title: Text(tr('Appearance')))),
        PopupMenuItem(
            value: 'view',
            child: ListTile(leading: Icon(Icons.tune), title: Text(tr('View')))),
        PopupMenuItem(
            value: 'rescan',
            child: ListTile(leading: Icon(Icons.refresh), title: Text(tr('Rescan')))),
        PopupMenuItem(
            value: 'eq',
            child: ListTile(
                leading: Icon(Icons.graphic_eq), title: Text(tr('Equalizer')))),
      ],
    ),
  ];
}

/// View settings for the folder being shown.
void showMusicViewSettings(BuildContext context) {
    showGlassSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => ListenableBuilder(
        listenable: musicView,
        builder: (ctx, _) {
          final v = musicView;
          final t = Theme.of(ctx).textTheme;
          Widget label(String s) => Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Text(tr(s), style: t.titleSmall),
              );
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('View'), style: t.titleLarge),
                  Text('Only for "${musicNav.atRoot ? 'Music' : baseName(musicNav.path)}" — other folders keep their own look.',
                      style: t.bodySmall),
                  label(tr('Layout')),
                  SegmentedButton<ViewLayout>(
                    segments: [
                      ButtonSegment(
                          value: ViewLayout.list,
                          icon: Icon(Icons.view_list),
                          label: Text(tr('List'))),
                      ButtonSegment(
                          value: ViewLayout.grid,
                          icon: Icon(Icons.grid_view),
                          label: Text(tr('Grid'))),
                    ],
                    selected: {v.layout},
                    onSelectionChanged: (s) => v.update((v) => v.layout = s.first),
                  ),
                  label(tr('Icon size')),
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
                  label(tr('Icon shape')),
                  SegmentedButton<CoverShape>(
                    segments: [
                      ButtonSegment(
                          value: CoverShape.rounded,
                          icon: Icon(Icons.rounded_corner),
                          label: Text(tr('Rounded'))),
                      ButtonSegment(
                          value: CoverShape.circle,
                          icon: Icon(Icons.circle_outlined),
                          label: Text(tr('Circle'))),
                      ButtonSegment(
                          value: CoverShape.square,
                          icon: Icon(Icons.crop_square),
                          label: Text(tr('Square'))),
                    ],
                    selected: {v.shape},
                    onSelectionChanged: (s) => v.update((v) => v.shape = s.first),
                  ),
                  label(tr('For all of Music')),
                  ListenableBuilder(
                    listenable: musicExtras,
                    builder: (ctx, _) => Column(children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Song details')),
                        subtitle: Text(tr('Kind, kbps and how many times it played, under each song')),
                        value: musicExtras.songDetails,
                        onChanged: (on) => musicExtras.set(songDetails: on),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Recently played and added')),
                        subtitle: Text(tr('Two rows of songs at the top of Music')),
                        value: musicExtras.shelves,
                        onChanged: (on) => musicExtras.set(shelves: on),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Vibrate on the controls')),
                        subtitle: Text(tr('A light tick when you press play, next and the rest')),
                        value: musicExtras.haptics,
                        onChanged: (on) {
                          musicExtras.set(haptics: on);
                          tapFeel();
                        },
                      ),
                    ]),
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

  /// The song grid's own scroller, so a drag near an edge can scroll it.
  final ScrollController _gridScroll = ScrollController();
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
                  tooltip: tr('Play everything in this folder'),
                  onPressed: () {
                    final list = f.allSongs()..sort(compareSongs);
                    playQueue(list, 0);
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.more_vert),
                  tooltip: tr('Folder options'),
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
      return DragSelectArea(
        controller: _gridScroll,
        enabled: musicSelection.selecting,
        onEnter: (path) => musicSelection.toggle(path),
        child: CustomScrollView(
        // Each folder keeps its own place: a folder opens at its top, and
        // going back finds the parent where it was left.
        key: PageStorageKey('music-folder:${node.path}'),
        controller: _gridScroll,
        slivers: [
          if (node.path == musicRoot && musicExtras.shelves)
            const SliverToBoxAdapter(child: MusicShelves()),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottom),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: v.gridTile,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.74,
              ),
              itemCount: entries.length,
              itemBuilder: (context, i) => entry(i),
            ),
          ),
        ],
        ),
      );
    }
    final shelves = node.path == musicRoot && musicExtras.shelves;
    return ListView.builder(
      // Without its own key the new folder reused the old one's scroll
      // position, so a long folder opened in the middle or at its end.
      key: PageStorageKey('music-folder:${node.path}'),
      padding: EdgeInsets.only(top: 4, bottom: 8 + bottom),
      itemCount: entries.length + (shelves ? 1 : 0),
      itemBuilder: (context, i) => shelves
          ? (i == 0 ? const MusicShelves() : entry(i - 1))
          : entry(i),
    );
  }

  /// One song, as a list row or a grid tile depending on the view.
  Widget _songTile(Track t, VoidCallback onTap, {int? number}) {
    final v = musicView;
    final selecting = musicSelection.selecting;
    final ticked = musicSelection.paths.contains(t.path);
    if (v.layout == ViewLayout.grid) {
      return DragSelectItem(
        id: t.path,
        child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => selecting ? musicSelection.toggle(t.path) : onTap(),
        onLongPress: selecting ? null : () => musicSelection.toggle(t.path),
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
        ),
      );
    }
    final s = v.listCover;
    var sub = [t.artist, t.album].where((s) => s.isNotEmpty).join(' • ');
    if (musicExtras.songDetails) {
      final plays = playsOf(t);
      final more = [
        quickSpecLine(t),
        if (plays > 0) plays == 1 ? tr('1 play') : tr('$plays plays'),
      ].join(' · ');
      sub = sub.isEmpty ? more : '$sub • $more';
    }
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
                tooltip: tr('More'),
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
      return Center(child: Text(tr('No results')));
    }
    if (v.layout == ViewLayout.grid) {
      return DragSelectArea(
        controller: _gridScroll,
        enabled: musicSelection.selecting,
        onEnter: (path) => musicSelection.toggle(path),
        child: GridView.builder(
        controller: _gridScroll,
        padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottom),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: v.gridTile,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.74,
        ),
        itemCount: list.length,
        itemBuilder: (context, i) => _songTile(list[i], () => playQueue(list, i), number: numbered ? i + 1 : null),
        ),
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
    if (groups.isEmpty) return Center(child: Text(tr('No albums found')));
    return _groupList(groups,
        circle: false, open: (name) => musicDetail.openAlbum(name));
  }

  Widget _artistsTab() {
    final groups = _artistGroups();
    if (groups.isEmpty) return Center(child: Text(tr('No artists found')));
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
              tooltip: tr('Play'),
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
              ? Center(child: Text(tr('No songs')))
              : ListView.builder(
                  key: PageStorageKey('music-detail:$title:$subtitle'),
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
            tooltip: tr('Back'),
            onPressed: musicDetail.close,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tr(title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium),
                Text(tr(subtitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.play_circle_outline),
            tooltip: tr('Play all'),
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
              Text(tr('No playlists yet'), textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(tr('Hold a song and choose "Add to playlist".'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 14),
              FilledButton.tonal(
                onPressed: () => newPlaylistDialog(context),
                child: Text(tr('New playlist')),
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
            title: Text(tr('New playlist')),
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
                      Text(tr('${p.paths.length} songs'),
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                GlassMenuButton<String>(
                  tooltip: tr('Playlist options'),
                  onSelected: (v) => _playlistMenu(p, v),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'rename', child: Text(tr('Rename'))),
                    PopupMenuItem(value: 'delete', child: Text(tr('Delete'))),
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
          title: tr('Rename playlist'), initial: old);
      if (name == null || !mounted) return;
      playlistStore.rename(p, name);
      if (musicDetail.playlist == old) musicDetail.openPlaylist(p.name);
      return;
    }
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Delete "${p.name}"?')),
          content: Text(tr('The songs stay on your phone.')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Delete')),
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
                        Text(tr('No songs in this playlist yet'),
                            textAlign: TextAlign.center),
                        const SizedBox(height: 4),
                        Text(tr('Hold a song and choose "Add to playlist".'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  key: PageStorageKey('music-playlist:$name'),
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
                                tooltip: tr('Remove from playlist'),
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
              Text(tr('To find your music, allow access to all files.'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _askAccess,
                child: Text(tr('Grant access')),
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
        musicSelection,
        musicExtras,
        activityProfile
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

/// Two rows at the top of Music: the songs played last, and the ones that
/// came onto the phone last. A row with nothing in it is left out.
class MusicShelves extends StatelessWidget {
  const MusicShelves({super.key});

  @override
  Widget build(BuildContext context) {
    final tracks = musicLibrary.tracks;
    final played = recentlyPlayed(tracks);
    final added = recentlyAdded(tracks);
    if (played.isEmpty && added.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (played.isNotEmpty) _Shelf(title: tr('Recently played'), songs: played),
      if (added.isNotEmpty) _Shelf(title: tr('Recently added'), songs: added),
      const SizedBox(height: 4),
    ]);
  }
}

class _Shelf extends StatelessWidget {
  final String title;
  final List<Track> songs;
  const _Shelf({required this.title, required this.songs});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Row(children: [
          Text(title.toUpperCase(),
              style: t.textTheme.labelMedium?.copyWith(letterSpacing: 1.6, fontWeight: FontWeight.w700)),
          const SizedBox(width: 6),
          Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: t.colorScheme.primary, shape: BoxShape.circle)),
        ]),
      ),
      SizedBox(
        height: 172,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: songs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, i) {
            final s = songs[i];
            return SizedBox(
              width: 124,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  tapFeel();
                  playQueue(songs, i);
                },
                onLongPress: () => showSongActions(context, s),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Stack(children: [
                    Cover(path: s.cover, size: 124, radius: 14),
                    PositionedDirectional(
                      end: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.92), shape: BoxShape.circle),
                        child: const Icon(Icons.play_arrow_rounded, size: 20, color: Colors.black),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium),
                  Text(s.artist.isEmpty ? fmtDuration(s.durationMs) : s.artist,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}
