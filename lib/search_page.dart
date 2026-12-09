import 'dart:io';
import 'package:flutter/material.dart';
import 'library.dart';
import 'photos_page.dart';
import 'video_page.dart' show videoLibrary;
import 'video_player_page.dart';

/// Searches songs, videos and photos already found on the phone, by name
/// (and for songs, also by artist and album).
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _match(String s) => s.toLowerCase().contains(_q);

  Widget _section(String title, int count) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text('$title ($count)',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary)),
      );

  @override
  Widget build(BuildContext context) {
    final searching = _q.isNotEmpty;
    final songs = !searching
        ? <Track>[]
        : musicLibrary.tracks
            .where((t) => _match(t.title) || _match(t.artist) || _match(t.album))
            .toList();
    final videos = !searching
        ? <String>[]
        : [
            for (final v in videoLibrary.files)
              if (_match(baseName(v.path))) v.path
          ];
    final photos = !searching
        ? <PhotoFile>[]
        : [
            for (final f in photoLibrary.folders)
              for (final p in f.photos)
                if (_match(baseName(p.path))) p
          ];
    const limit = 50;

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Search songs, videos, photos',
            border: InputBorder.none,
          ),
          textInputAction: TextInputAction.search,
          onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
        ),
        actions: [
          if (_query.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () => setState(() {
                _query.clear();
                _q = '';
              }),
            ),
        ],
      ),
      body: !searching
          ? const _Hint('Type a name to search everything on your phone')
          : songs.isEmpty && videos.isEmpty && photos.isEmpty
              ? const _Hint('No results')
              : ListView(
                  children: [
                    if (songs.isNotEmpty) ...[
                      _section('Songs', songs.length),
                      for (var i = 0; i < songs.length && i < limit; i++)
                        ListTile(
                          leading: Cover(path: songs[i].cover),
                          title: Text(songs[i].title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            songs[i].artist.isNotEmpty
                                ? songs[i].artist
                                : baseName(songs[i].path),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => playQueue(songs, i),
                        ),
                    ],
                    if (videos.isNotEmpty) ...[
                      _section('Videos', videos.length),
                      for (var i = 0; i < videos.length && i < limit; i++)
                        ListTile(
                          leading: const Icon(Icons.movie_outlined),
                          title: Text(titleOf(videos[i]),
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  VideoPlayerPage(paths: videos, index: i),
                            ),
                          ),
                        ),
                    ],
                    if (photos.isNotEmpty) ...[
                      _section('Photos', photos.length),
                      for (var i = 0; i < photos.length && i < limit; i++)
                        ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.file(
                              File(photos[i].path),
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                              cacheWidth: 144,
                              errorBuilder: (_, __, ___) =>
                                  const Icon(Icons.image_outlined),
                            ),
                          ),
                          title: Text(baseName(photos[i].path),
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                              baseName(photos[i].path.substring(
                                  0, photos[i].path.lastIndexOf('/'))),
                              maxLines: 1),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PhotoViewerPage(
                                  photos: [...photos], index: i),
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
    );
  }
}

class _Hint extends StatelessWidget {
  final String text;
  const _Hint(this.text);

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge),
        ),
      );
}
