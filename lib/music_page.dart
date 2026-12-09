import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'library.dart';
import 'now_playing_page.dart';

enum SortMode { title, artist, newest, longest }

enum FolderSort { name, songs, newest }

enum ViewLayout { list, grid }

enum CoverShape { rounded, circle, square }

/// How the Music tab looks: list or grid, cover size and cover shape.
/// Saved on the phone so it stays the same next time.
class MusicView extends ChangeNotifier {
  ViewLayout layout = ViewLayout.list;
  double size = 0.35; // 0 = smallest, 1 = largest
  CoverShape shape = CoverShape.rounded;
  FolderSort folderSort = FolderSort.name;
  SortMode songSort = SortMode.title;

  File? _file;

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
      _file = File('${dir.path}/music_view.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        layout = ViewLayout.values.byName(j['layout'] ?? layout.name);
        size = ((j['size'] ?? size) as num).toDouble().clamp(0.0, 1.0);
        shape = CoverShape.values.byName(j['shape'] ?? shape.name);
        folderSort = FolderSort.values.byName(j['folderSort'] ?? folderSort.name);
        songSort = SortMode.values.byName(j['songSort'] ?? songSort.name);
        notifyListeners();
      }
    } catch (_) {}
  }

  void update(void Function(MusicView v) change) {
    change(this);
    notifyListeners();
    _file?.writeAsString(jsonEncode({
      'layout': layout.name,
      'size': size,
      'shape': shape.name,
      'folderSort': folderSort.name,
      'songSort': songSort.name,
    }));
  }
}

final MusicView musicView = MusicView();

class MusicFolder {
  final String path;
  final List<Track> tracks;
  MusicFolder(this.path, this.tracks);
  String get name => baseName(path);
  String? get cover {
    for (final t in tracks) {
      if (t.cover != null) return t.cover;
    }
    return null;
  }

  int get newest => tracks.fold(0, (m, t) => t.modified > m ? t.modified : m);
}

String _dirOf(String path) => path.substring(0, path.lastIndexOf('/'));

class MusicPage extends StatefulWidget {
  final bool isActive;
  const MusicPage({super.key, required this.isActive});

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> with WidgetsBindingObserver {
  bool granted = false;
  String query = '';
  bool searching = false;
  String? openFolder; // null = folder overview, '' = all songs
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    musicView.load();
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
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

  int _compareSongs(Track a, Track b) {
    switch (musicView.songSort) {
      case SortMode.title:
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case SortMode.artist:
        final c = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
        return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case SortMode.newest:
        return b.modified.compareTo(a.modified);
      case SortMode.longest:
        return b.durationMs.compareTo(a.durationMs);
    }
  }

  List<MusicFolder> _folders() {
    final groups = <String, List<Track>>{};
    for (final t in musicLibrary.tracks) {
      groups.putIfAbsent(_dirOf(t.path), () => []).add(t);
    }
    final list = [for (final e in groups.entries) MusicFolder(e.key, e.value)];
    switch (musicView.folderSort) {
      case FolderSort.name:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case FolderSort.songs:
        list.sort((a, b) => b.tracks.length.compareTo(a.tracks.length));
      case FolderSort.newest:
        list.sort((a, b) => b.newest.compareTo(a.newest));
    }
    return list;
  }

  void _closeSearch() => setState(() {
        searching = false;
        query = '';
        _search.clear();
      });

  // ---------------------------------------------------------------- header

  Widget _header(int folderCount) {
    final t = Theme.of(context).textTheme;
    if (searching) {
      return Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 40,
              child: TextField(
                controller: _search,
                autofocus: true,
                onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
                style: t.bodyMedium,
                decoration: InputDecoration(
                  hintText: 'Search songs',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  contentPadding: EdgeInsets.zero,
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close search',
            onPressed: _closeSearch,
          ),
        ],
      );
    }
    final inFolder = openFolder != null;
    final title = !inFolder
        ? '$folderCount folders · ${musicLibrary.tracks.length} songs'
        : openFolder!.isEmpty
            ? 'All songs'
            : baseName(openFolder!);
    return Row(
      children: [
        if (inFolder)
          IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => setState(() => openFolder = null),
          )
        else
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Icon(Icons.folder_outlined, size: 22),
          ),
        Expanded(
          child: Text(title,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
        ),
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: 'Search songs',
          onPressed: () => setState(() => searching = true),
        ),
        IconButton(
          icon: const Icon(Icons.tune),
          tooltip: 'View & sort',
          onPressed: _showViewSettings,
        ),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Rescan',
          onPressed: musicLibrary.scan,
        ),
      ],
    );
  }

  void _showViewSettings() {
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
                  label('Sort folders by'),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (m, name) in [
                        (FolderSort.name, 'Name'),
                        (FolderSort.songs, 'Most songs'),
                        (FolderSort.newest, 'Newest'),
                      ])
                        ChoiceChip(
                          label: Text(name),
                          selected: v.folderSort == m,
                          onSelected: (_) => v.update((v) => v.folderSort = m),
                        ),
                    ],
                  ),
                  label('Sort songs by'),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (m, name) in [
                        (SortMode.title, 'Title'),
                        (SortMode.artist, 'Artist'),
                        (SortMode.newest, 'Newest'),
                        (SortMode.longest, 'Longest'),
                      ])
                        ChoiceChip(
                          label: Text(name),
                          selected: v.songSort == m,
                          onSelected: (_) => v.update((v) => v.songSort = m),
                        ),
                    ],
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

  Widget _folderView(List<MusicFolder> folders) {
    final v = musicView;
    final bottom = MediaQuery.of(context).padding.bottom;
    final all = MusicFolder('', musicLibrary.tracks);
    final items = [all, ...folders];
    if (v.layout == ViewLayout.grid) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottom),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: v.gridTile,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.78,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final f = items[i];
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => openFolder = f.path),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => _FolderArt(
                      cover: f.cover,
                      size: box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight,
                      all: i == 0,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(i == 0 ? 'All songs' : f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall),
                _CountLine(f.tracks.length),
              ],
            ),
          );
        },
      );
    }
    final s = v.listCover;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(8, 4, 8, 8 + bottom),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final f = items[i];
        return Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => openFolder = f.path),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  _FolderArt(cover: f.cover, size: s, all: i == 0),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i == 0 ? 'All songs' : f.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 4),
                        _CountLine(f.tracks.length),
                      ],
                    ),
                  ),
                  if (i != 0)
                    IconButton(
                      icon: const Icon(Icons.play_circle_outline),
                      tooltip: 'Play folder',
                      onPressed: () {
                        final list = [...f.tracks]..sort(_compareSongs);
                        playQueue(list, 0);
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------- songs

  Widget _songView(List<Track> list) {
    final v = musicView;
    final bottom = MediaQuery.of(context).padding.bottom;
    if (list.isEmpty) {
      return Center(
        child: Text(musicLibrary.scanning
            ? 'Scanning...'
            : query.isNotEmpty
                ? 'No results'
                : 'No songs found'),
      );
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
        itemBuilder: (context, i) {
          final t = list[i];
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => playQueue(list, i),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final s = box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight;
                      return Cover(path: t.cover, size: s, radius: v.radiusFor(s));
                    },
                  ),
                ),
                const SizedBox(height: 6),
                Text(t.title,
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
        },
      );
    }
    final s = v.listCover;
    return ListView.builder(
      padding: EdgeInsets.only(bottom: 8 + bottom),
      itemCount: list.length,
      itemExtent: s + 20,
      itemBuilder: (context, i) {
        final t = list[i];
        final sub = [t.artist, t.album].where((s) => s.isNotEmpty).join(' • ');
        return InkWell(
          onTap: () => playQueue(list, i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Cover(path: t.cover, size: s, radius: v.radiusFor(s)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyLarge),
                      Text(sub.isEmpty ? baseName(t.path) : sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(fmtDuration(t.durationMs),
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        );
      },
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
      listenable: Listenable.merge([musicLibrary, musicView]),
      builder: (context, _) {
        final folders = _folders();
        Widget body;
        if (searching && query.isNotEmpty) {
          final list = musicLibrary.tracks
              .where((t) =>
                  t.title.toLowerCase().contains(query) ||
                  t.artist.toLowerCase().contains(query) ||
                  t.album.toLowerCase().contains(query))
              .toList()
            ..sort(_compareSongs);
          body = _songView(list);
        } else if (openFolder != null) {
          final list = openFolder!.isEmpty
              ? [...musicLibrary.tracks]
              : [
                  for (final t in musicLibrary.tracks)
                    if (_dirOf(t.path) == openFolder) t
                ];
          list.sort(_compareSongs);
          body = _songView(list);
        } else if (musicLibrary.tracks.isEmpty) {
          body = Center(
            child: Text(musicLibrary.scanning ? 'Looking for songs...' : 'No songs found'),
          );
        } else {
          body = _folderView(folders);
        }
        return PopScope(
          canPop: !(searching || openFolder != null) || !widget.isActive,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (searching) {
              _closeSearch();
            } else {
              setState(() => openFolder = null);
            }
          },
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: _header(folders.length),
              ),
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
  final bool all;
  const _FolderArt({required this.cover, required this.size, this.all = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = musicView.radiusFor(size);
    if (all) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(r),
        ),
        child: Icon(Icons.library_music,
            size: size * 0.5, color: scheme.onPrimaryContainer),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Cover(path: cover, size: size, radius: r),
          // Small folder badge so folders are easy to tell from songs.
          Positioned(
            right: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(Icons.folder,
                  size: (size * 0.18).clamp(12.0, 22.0), color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _CountLine extends StatelessWidget {
  final int count;
  const _CountLine(this.count);

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Row(
      children: [
        Icon(Icons.music_note, size: 14, color: style?.color),
        const SizedBox(width: 2),
        Text('$count', style: style),
      ],
    );
  }
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      builder: (context, snap) {
        final tag = snap.data?.currentSource?.tag;
        if (tag is! MediaItem) return const SizedBox.shrink();
        return Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StreamBuilder<Duration>(
                stream: player.positionStream,
                builder: (context, ps) {
                  final total = player.duration?.inMilliseconds ?? 0;
                  final pos = ps.data?.inMilliseconds ?? 0;
                  return LinearProgressIndicator(
                    value: total > 0 ? (pos / total).clamp(0.0, 1.0) : 0.0,
                    minHeight: 2,
                  );
                },
              ),
              ListTile(
                dense: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const NowPlayingPage(),
                    fullscreenDialog: true,
                  ),
                ),
                leading: Cover(path: tag.artUri?.toFilePath(), size: 40),
                title: Text(
                  tag.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: tag.artist == null
                    ? null
                    : Text(
                        tag.artist!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.skip_previous),
                      onPressed: player.seekToPrevious,
                    ),
                    StreamBuilder<PlayerState>(
                      stream: player.playerStateStream,
                      builder: (context, st) {
                        final playing = st.data?.playing ?? false;
                        return IconButton(
                          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                          onPressed: playing ? player.pause : player.play,
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.skip_next),
                      onPressed: player.seekToNext,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
