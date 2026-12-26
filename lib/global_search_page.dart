import 'diagnostics.dart';
import 'open_elsewhere.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'global_search.dart';
import 'library.dart';
import 'music_ui.dart';
import 'office_page.dart';
import 'nav_bar.dart' show FloatingNavBar;
import 'photos_page.dart' show photoLibrary;
import 'storage_roots.dart';
import 'video_page.dart' show videoLibrary;
import 'app_language.dart' show tr;

/// One search over everything on the phone: songs, photos, videos and files.
class GlobalSearchPage extends StatefulWidget {
  /// When the search was opened from inside a folder, it can be limited to it.
  final String? folder;
  const GlobalSearchPage({super.key, this.folder});

  @override
  State<GlobalSearchPage> createState() => _GlobalSearchPageState();
}

class _GlobalSearchPageState extends State<GlobalSearchPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _running = false;
  late bool _inFolder = widget.folder != null;

  List<Track> _songs = const [];
  List<String> _photos = const [];
  List<String> _videos = const [];
  List<SearchHit> _files = const [];

  @override
  void initState() {
    super.initState();
    // The three libraries may not have been opened yet in this session.
    musicLibrary.load();
    if (!photoLibrary.hasScanned) photoLibrary.scan();
    if (videoLibrary.files.isEmpty) videoLibrary.scan();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    setState(() => _query = query);
    if (query.isEmpty) {
      setState(() {
        _songs = const [];
        _photos = const [];
        _videos = const [];
        _files = const [];
        _running = false;
      });
      return;
    }
    setState(() => _running = true);
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(query));
  }

  bool _under(String path) {
    final folder = widget.folder;
    if (folder == null || !_inFolder) return true;
    return path.startsWith('$folder/');
  }

  Future<void> _run(String query) async {
    final needle = query.toLowerCase();
    final songs = [
      for (final t in musicLibrary.tracks)
        if (_under(t.path) &&
            (t.title.toLowerCase().contains(needle) ||
            t.artist.toLowerCase().contains(needle) ||
                t.album.toLowerCase().contains(needle) ||
                baseName(t.path).toLowerCase().contains(needle)))
          t
    ]..sort(compareFolderSongs);
    final photos = [
      for (final folder in photoLibrary.folders)
        for (final photo in folder.photos)
          if (_under(photo.path) &&
              baseName(photo.path).toLowerCase().contains(needle))
            photo.path
    ];
    final videos = [
      for (final video in videoLibrary.files)
        if (_under(video.path) &&
            baseName(video.path).toLowerCase().contains(needle))
          video.path
    ];
    List<SearchHit> files = const [];
    try {
      final roots = await findStorageRoots();
      files = await findFiles(
          _inFolder && widget.folder != null ? [widget.folder!] : roots, query);
    } catch (_) {}
    if (!mounted || _query.toLowerCase() != needle) return;
    final known = {
      for (final t in songs) t.path,
      ...photos,
      ...videos,
    };
    setState(() {
      _songs = songs;
      _photos = photos;
      _videos = videos;
      _files = [
        for (final hit in files)
          if (!known.contains(hit.path)) hit
      ];
      _running = false;
    });
  }

  Future<void> _open(String path) async {
    if (canPreviewOffice(path)) {
      await openOfficeFile(context, path);
      return;
    }
    final result = await openAnyFile(path);
    if (!mounted) return;
    if (result.noApp) {
      _tell(tr('No app on this phone can open this file'));
    } else if (result.done == false) {
      _tell("Couldn't open: ${result.message}");
    }
  }

  void _tell(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = _songs.length + _photos.length + _videos.length + _files.length;
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: Text(tr('Search'))),
      body: ListenableBuilder(
        listenable: Listenable.merge([musicLibrary, photoLibrary, videoLibrary]),
        builder: (context, _) {
          return Column(
            children: [
              HubSearchField(
                controller: _search,
                hint: tr('Search songs, photos, videos and files'),
                onChanged: _onChanged,
                onClear: () {
                  _search.clear();
                  _onChanged('');
                },
              ),
              if (widget.folder != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Row(
                    children: [
                      FilterChip(
                        label: Text(
                            _inFolder
                                ? 'Only in ${baseName(widget.folder!)}'
                                : 'Everywhere',
                            style: const TextStyle(fontSize: 12)),
                        selected: _inFolder,
                        onSelected: (v) {
                          setState(() => _inFolder = v);
                          if (_query.isNotEmpty) _run(_query);
                        },
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: _query.isEmpty
                    ? HubEmptyState(
                        icon: Icons.search,
                        title: tr('One search for everything'),
                        message:
                            tr('Type a name and it looks in your songs, your photos, your videos and every file on the phone at once.'),
                      )
                    : _running
                        ? const Center(child: CircularProgressIndicator())
                        : total == 0
                            ? HubEmptyState(
                                icon: Icons.search_off,
                                title: 'Nothing matches "$_query"',
                                message: tr('Try fewer letters, or a different word.'),
                              )
                            : ListView(
                                padding: EdgeInsets.only(
                                  bottom: MediaQuery.paddingOf(context).bottom +
                                      FloatingNavBar.height +
                                      24,
                                ),
                                children: [
                                  if (_songs.isNotEmpty) ...[
                                    HubSectionHeader(
                                        title: tr('Songs'),
                                        subtitle: '${_songs.length} found'),
                                    for (final song in _songs.take(30))
                                      ArtTile(
                                        art: CoverArt(size: 52),
                                        title: song.title,
                                        subtitle: song.artist.isEmpty
                                            ? baseName(song.path)
                                            : song.artist,
                                        onTap: () =>
                                            playQueue([song], 0),
                                      ),
                                  ],
                                  if (_photos.isNotEmpty) ...[
                                    HubSectionHeader(
                                        title: tr('Photos'),
                                        subtitle: '${_photos.length} found'),
                                    for (final path in _photos.take(30))
                                      ArtTile(
                                        art: CoverArt(
                                            file: path,
                                            size: 52,
                                            fallback: Icons.photo),
                                        title: baseName(path),
                                        subtitle: _folderOf(path),
                                        onTap: () => _open(path),
                                      ),
                                  ],
                                  if (_videos.isNotEmpty) ...[
                                    HubSectionHeader(
                                        title: tr('Videos'),
                                        subtitle: '${_videos.length} found'),
                                    for (final path in _videos.take(30))
                                      ArtTile(
                                        art: CoverArt(
                                            size: 52,
                                            fallback: Icons.movie_outlined),
                                        title: baseName(path),
                                        subtitle: _folderOf(path),
                                        onTap: () => _open(path),
                                      ),
                                  ],
                                  if (_files.isNotEmpty) ...[
                                    HubSectionHeader(
                                        title: tr('Files'),
                                        subtitle: '${_files.length} found'),
                                    for (final hit in _files.take(50))
                                      ArtTile(
                                        art: CoverArt(
                                            size: 52,
                                            fallback: Icons
                                                .insert_drive_file_outlined),
                                        title: baseName(hit.path),
                                        subtitle:
                                            '${_folderOf(hit.path)} · ${_size(hit.bytes)}',
                                        onTap: () => _open(hit.path),
                                      ),
                                  ],
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(20, 10, 20, 8),
                                    child: Text(
                                      _files.length >= 150
                                          ? 'Showing the first matches. Type more of the name to narrow it.'
                                          : 'Searched songs, photos, videos and files.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                              color: scheme.onSurfaceVariant
                                                  .withValues(alpha: 0.7)),
                                    ),
                                  ),
                                ],
                              ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String _folderOf(String path) {
  final parts = File(path).parent.path.split('/').where((e) => e.isNotEmpty);
  return parts.isEmpty ? '' : parts.last;
}

String _size(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

/// Opens the one search, optionally limited to [folder] to begin with.
Future<void> openGlobalSearch(BuildContext context, {String? folder}) =>
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => GlobalSearchPage(folder: folder)));
