import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'library.dart';
import 'music_artwork.dart';
import 'music_playback.dart';
import 'music_podcast_store.dart';
import 'music_podcasts.dart';
import 'music_radio.dart';
import 'nav_bar.dart' show FloatingNavBar;
import 'music_sheets.dart';
import 'net_json.dart';
import 'playlists.dart';
import 'podcast_page.dart';
import 'sleep_timer.dart';
import 'song_actions.dart';
import 'yt_music_page.dart';

/// Opens YouTube Music for something that is not on the phone: the app when it
/// is installed, the website otherwise.
Future<void> openYouTubeMusic({String? query}) async {
  final encoded = query == null ? '' : Uri.encodeQueryComponent(query);
  final appUrl = Uri.parse(
      query == null ? 'youtubemusic://' : 'youtubemusic://search?q=$encoded');
  final webUrl = Uri.parse(
      query == null ? 'https://music.youtube.com/' : 'https://music.youtube.com/search?q=$encoded');
  try {
    if (await launchUrl(appUrl, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  try {
    await launchUrl(webUrl, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// The music hub: the phone's songs, internet radio, podcasts and YouTube
/// Music, all from one tab.
class MusicHubPage extends StatefulWidget {
  final bool isActive;
  const MusicHubPage({super.key, required this.isActive});

  @override
  State<MusicHubPage> createState() => _MusicHubPageState();
}

class _MusicHubPageState extends State<MusicHubPage> {
  int _section = 0;

  static const _sections = [
    ('Library', Icons.library_music_outlined),
    ('Radio', Icons.radio_outlined),
    ('Podcasts', Icons.podcasts),
    ('YouTube', Icons.play_circle_outline),
  ];

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 6, 0),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (var i = 0; i < _sections.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _HubChip(
                              label: _sections[i].$1,
                              icon: _sections[i].$2,
                              selected: _section == i,
                              onTap: () => setState(() => _section = i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Open the YouTube Music app',
                  icon: Icon(Icons.open_in_new, color: scheme.primary),
                  onPressed: () => openYouTubeMusic(),
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _section,
              children: [
                _LibrarySection(isActive: widget.isActive && _section == 0),
                _RadioSection(isActive: widget.isActive && _section == 1),
                _PodcastsSection(isActive: widget.isActive && _section == 2),
                YtMusicWebView(isActive: widget.isActive && _section == 3),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HubChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _HubChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.16)
            : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected
                ? Colors.transparent
                : scheme.onSurface.withValues(alpha: 0.12),
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: 16,
                    color: selected
                        ? scheme.primary
                        : scheme.onSurface.withValues(alpha: 0.82)),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? scheme.primary
                        : scheme.onSurface.withValues(alpha: 0.82),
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

/// A small round button used in the rows above the lists.
class _HubAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _HubAction({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        avatar: Icon(icon, size: 18),
        label: Text(label, style: const TextStyle(fontSize: 12.5)),
        onPressed: onTap,
        side: BorderSide(color: scheme.onSurface.withValues(alpha: 0.12)),
        backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
      ),
    );
  }
}

// ------------------------------------------------------------- library

class _LibrarySection extends StatefulWidget {
  final bool isActive;
  const _LibrarySection({required this.isActive});

  @override
  State<_LibrarySection> createState() => _LibrarySectionState();
}

class _LibrarySectionState extends State<_LibrarySection> {
  final _search = TextEditingController();
  String _query = '';
  bool _granted = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_LibrarySection old) {
    super.didUpdateWidget(old);
    if (widget.isActive && !_started) _start();
  }

  Future<void> _start() async {
    _started = true;
    await Future.wait([
      musicLibrary.load(),
      artworkStore.load(),
      playlistStore.load(),
      podcastDownloads.load(),
    ]);
    final ok = await Permission.manageExternalStorage.isGranted;
    if (!mounted) return;
    setState(() => _granted = ok);
    if (ok && musicLibrary.tracks.isEmpty && !musicLibrary.scanning) {
      await musicLibrary.scan();
    }
  }

  Future<void> _scan() async {
    if (!_granted) {
      await Permission.manageExternalStorage.request();
      _granted = await Permission.manageExternalStorage.isGranted;
    }
    if (_granted) await musicLibrary.scan();
  }

  List<Track> get _songs {
    final all = [...musicLibrary.tracks]..sort(compareFolderSongs);
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return [
      for (final t in all)
        if (t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q) ||
            t.album.toLowerCase().contains(q) ||
            baseName(t.path).toLowerCase().contains(q))
          t
    ];
  }

  Future<void> _fetchCovers() async {
    final messenger = ScaffoldMessenger.of(context);
    final found = await artworkStore.fetchMissing(
      musicLibrary.tracks,
      onProgress: (done, total) {
        if (!mounted) return;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Looking for covers $done/$total')));
      },
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(found == 0
              ? 'No new covers were found'
              : 'Found $found cover${found == 1 ? '' : 's'}')));
  }

  Future<void> _songMenu(Track t, List<Track> queue) async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.music_note),
                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(t.artist.isEmpty ? baseName(t.path) : t.artist,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const Divider(height: 8),
              ListTile(
                leading: const Icon(Icons.playlist_play),
                title: const Text('Play next'),
                onTap: () => Navigator.pop(ctx, 'next'),
              ),
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: const Text('Add to the queue'),
                onTap: () => Navigator.pop(ctx, 'queue'),
              ),
              ListTile(
                leading: const Icon(Icons.lyrics_outlined),
                title: const Text('Lyrics'),
                onTap: () => Navigator.pop(ctx, 'lyrics'),
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add),
                title: const Text('Add to playlist'),
                onTap: () => Navigator.pop(ctx, 'playlist'),
              ),
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('Song options'),
                onTap: () => Navigator.pop(ctx, 'options'),
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Search on YouTube Music'),
                onTap: () => Navigator.pop(ctx, 'youtube'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (pick) {
      case 'next':
        final ok = await playNext(t);
        messenger.showSnackBar(SnackBar(
            content: Text(ok ? 'Plays next' : 'Nothing is playing to follow')));
      case 'queue':
        final ok = await addToQueue(t);
        messenger.showSnackBar(SnackBar(
            content: Text(ok ? 'Added to the queue' : 'Nothing is playing to add to')));
      case 'lyrics':
        await showLyricsSheet(context, track: t);
      case 'playlist':
        await showAddToPlaylist(context, t);
      case 'options':
        await showSongActions(context, t);
      case 'youtube':
        await openYouTubeMusic(query: '${t.title} ${t.artist}'.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge(
          [musicLibrary, artworkStore, playlistStore, sleepTimer]),
      builder: (context, _) {
        final songs = _songs;
        final scanning = musicLibrary.scanning;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search your songs',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'Clear',
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                children: [
                  _HubAction(
                    icon: Icons.shuffle,
                    label: 'Shuffle',
                    onTap: songs.isEmpty
                        ? null
                        : () {
                            final list = [...songs]..shuffle();
                            playQueue(list, 0);
                          },
                  ),
                  _HubAction(
                    icon: Icons.image_outlined,
                    label: 'Find covers',
                    onTap: artworkStore.busy ? null : _fetchCovers,
                  ),
                  _HubAction(
                    icon: Icons.bedtime_outlined,
                    label: sleepTimer.active ? 'Timer on' : 'Sleep timer',
                    onTap: () => showSleepSheet(context),
                  ),
                  _HubAction(
                    icon: Icons.refresh,
                    label: scanning ? 'Scanning' : 'Scan',
                    onTap: scanning ? null : _scan,
                  ),
                ],
              ),
            ),
            if (playlistStore.items.isNotEmpty && _query.isEmpty)
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
                  children: [
                    for (final p in playlistStore.items)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: const Icon(Icons.queue_music, size: 16),
                          label: Text('${p.name} (${p.paths.length})',
                              style: const TextStyle(fontSize: 12)),
                          onPressed: () {
                            final list = playlistStore.tracksOf(p);
                            if (list.isEmpty) {
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(const SnackBar(
                                    content: Text('No songs of this playlist are on the phone')));
                              return;
                            }
                            playQueue(list, 0);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: songs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.library_music_outlined,
                                size: 56, color: scheme.onSurfaceVariant),
                            const SizedBox(height: 12),
                            Text(
                              scanning
                                  ? 'Looking for songs on the phone...'
                                  : _query.isEmpty
                                      ? 'No songs on the phone yet.'
                                      : 'Nothing matches "$_query".',
                              textAlign: TextAlign.center,
                              style: t.bodyMedium,
                            ),
                            if (!scanning && _query.isEmpty) ...[
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                onPressed: _scan,
                                icon: const Icon(Icons.search),
                                label: const Text('Scan the phone for music'),
                              ),
                              const SizedBox(height: 12),
                              TextButton.icon(
                                onPressed: () => openYouTubeMusic(),
                                icon: const Icon(Icons.open_in_new),
                                label: const Text('Not here? Open YouTube Music'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.only(
                          bottom: MediaQuery.paddingOf(context).bottom +
                              FloatingNavBar.height +
                              24),
                      itemCount: songs.length,
                      itemBuilder: (context, i) {
                        final song = songs[i];
                        final cover = artworkStore.bestFor(song);
                        return ListTile(
                          leading: _SongCover(path: cover, size: 46),
                          title: Text(song.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            song.artist.isEmpty ? baseName(song.path) : song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.more_vert),
                            tooltip: 'Song options',
                            onPressed: () => _songMenu(song, songs),
                          ),
                          onTap: () => playQueue(songs, i),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _SongCover extends StatelessWidget {
  final String? path;
  final double size;
  const _SongCover({this.path, this.size = 46});

  @override
  Widget build(BuildContext context) {
    if (path == null) return Cover(size: size, radius: 8);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        File(path!),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, __, ___) => Cover(size: size, radius: 8),
      ),
    );
  }
}

// --------------------------------------------------------------- radio

class _RadioFavorites extends ChangeNotifier {
  final List<RadioStation> items = [];
  File? _file;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/radio_favorites.json');
      if (await _file!.exists()) {
        final list = jsonDecode(await _file!.readAsString()) as List;
        for (final raw in list) {
          items.add(RadioStation.fromSaved(Map<String, dynamic>.from(raw as Map)));
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  bool has(RadioStation s) => items.any((e) => e.url == s.url);

  Future<void> toggle(RadioStation s) async {
    if (has(s)) {
      items.removeWhere((e) => e.url == s.url);
    } else {
      items.insert(0, s);
    }
    notifyListeners();
    try {
      await _file?.writeAsString(jsonEncode([for (final e in items) e.toJson()]));
    } catch (_) {}
  }
}

final _radioFavorites = _RadioFavorites();

class _RadioSection extends StatefulWidget {
  final bool isActive;
  const _RadioSection({required this.isActive});

  @override
  State<_RadioSection> createState() => _RadioSectionState();
}

class _RadioSectionState extends State<_RadioSection> {
  final _search = TextEditingController();
  int _group = 0;
  bool _favorites = false;
  List<RadioStation> _stations = const [];
  bool _loading = true;
  String? _error;
  String? _connecting;

  bool _started = false;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _start();
  }

  @override
  void didUpdateWidget(_RadioSection old) {
    super.didUpdateWidget(old);
    // Loads the first time the section is shown, and tries again on the next
    // visit when the last attempt failed (a phone with no data at that
    // moment should not leave the tab dead until a restart).
    if (!widget.isActive) return;
    if (!_started || (_error != null && !_loading)) {
      if (_error != null) _error = null;
      _start();
    }
  }

  Future<void> _start() async {
    _started = true;
    await _radioFavorites.load();
    if (!mounted) return;
    await _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final found = await RadioDirectory.group(radioGroups[_group]);
      if (!mounted) return;
      setState(() {
        _stations = found;
        _loading = false;
      });
    } on NetError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'The radio stations could not be loaded.';
        _loading = false;
      });
    }
  }

  Future<void> _searchStations(String term) async {
    final q = term.trim();
    if (q.isEmpty) {
      await _load();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final found = await RadioDirectory.byName(q);
      if (!mounted) return;
      setState(() {
        _stations = found;
        _loading = false;
      });
    } on NetError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  /// Radio is the one place plain http is allowed, and a station that will
  /// not open says so instead of doing nothing.
  Future<void> _play(RadioStation s) async {
    if (_connecting != null) return;
    setState(() => _connecting = s.url);
    try {
      await playStream(s.url,
          title: s.name,
          subtitle: s.detail,
          artUrl: s.favicon,
          allowHttp: true,
          live: true);
    } on NetError catch (e) {
      _tell('${s.name}: ${e.message}');
    } catch (e) {
      _tell('${s.name} could not be played');
    } finally {
      if (mounted) setState(() => _connecting = null);
    }
  }

  void _tell(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _radioFavorites,
      builder: (context, _) {
        final list = _favorites ? _radioFavorites.items : _stations;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search stations',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: _searchStations,
              ),
            ),
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: const Text('Favorites', style: TextStyle(fontSize: 12.5)),
                      selected: _favorites,
                      onSelected: (on) => setState(() => _favorites = on),
                    ),
                  ),
                  for (var i = 0; i < radioGroups.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(radioGroups[i].label,
                            style: const TextStyle(fontSize: 12.5)),
                        selected: !_favorites && _group == i,
                        onSelected: (_) {
                          setState(() {
                            _favorites = false;
                            _group = i;
                          });
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (!_loading && _error == null && list.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('${list.length} stations',
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.radio_outlined, size: 56),
                                const SizedBox(height: 12),
                                Text(_error!, textAlign: TextAlign.center),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _load,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Try again'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : list.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  _favorites
                                      ? 'No favorite stations yet.\nTap the star on a station to keep it here.'
                                      : 'No stations found.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : ListView.builder(
                              padding: EdgeInsets.only(
                                  bottom: MediaQuery.paddingOf(context).bottom +
                                      FloatingNavBar.height +
                                      24),
                              itemCount: list.length,
                              itemBuilder: (context, i) {
                                final s = list[i];
                                return ListTile(
                                  leading: _connecting == s.url
                                      ? const SizedBox(
                                          width: 46,
                                          height: 46,
                                          child: Center(
                                            child: SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2.2),
                                            ),
                                          ),
                                        )
                                      : _StationArt(url: s.favicon),
                                  title: Text(s.name,
                                      maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: s.detail.isEmpty
                                      ? null
                                      : Text(s.detail,
                                          maxLines: 1, overflow: TextOverflow.ellipsis),
                                  trailing: IconButton(
                                    icon: Icon(
                                      _radioFavorites.has(s)
                                          ? Icons.star
                                          : Icons.star_border,
                                      color: _radioFavorites.has(s) ? scheme.primary : null,
                                    ),
                                    tooltip: 'Favorite',
                                    onPressed: () => _radioFavorites.toggle(s),
                                  ),
                                  onTap: () => _play(s),
                                );
                              },
                            ),
            ),
          ],
        );
      },
    );
  }
}

class _StationArt extends StatelessWidget {
  final String url;
  const _StationArt({required this.url});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = Container(
      width: 46,
      height: 46,
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.radio, size: 22, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: url.isEmpty
          ? empty
          : Image.network(
              url,
              width: 46,
              height: 46,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => empty,
            ),
    );
  }
}

// ------------------------------------------------------------ podcasts

class _PodcastsSection extends StatefulWidget {
  final bool isActive;
  const _PodcastsSection({required this.isActive});

  @override
  State<_PodcastsSection> createState() => _PodcastsSectionState();
}

class _PodcastsSectionState extends State<_PodcastsSection> {
  final _search = TextEditingController();
  List<Podcast> _results = const [];
  bool _loading = false;
  String? _error;

  bool _started = false;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _start();
  }

  @override
  void didUpdateWidget(_PodcastsSection old) {
    super.didUpdateWidget(old);
    if (!widget.isActive) return;
    if (!_started || (_error != null && !_loading)) {
      if (_error != null) _error = null;
      _start();
    }
  }

  Future<void> _start() async {
    _started = true;
    await podcastDownloads.load();
    if (!mounted) return;
    await _run(_search.text.trim().isEmpty ? 'بودكاست' : _search.text.trim());
  }

  Future<void> _run(String term) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final found = await PodcastDirectory.search(term);
      if (!mounted) return;
      setState(() {
        _results = found;
        _loading = false;
      });
    } on NetError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'The podcast directory could not be reached.';
        _loading = false;
      });
    }
  }

  void _open(Podcast p) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PodcastPage(podcast: p)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: podcastDownloads,
      builder: (context, _) {
        final saved = podcastDownloads.items;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search podcasts',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) _run(v);
                },
              ),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.download_done),
              title: const Text('Saved episodes'),
              subtitle: Text(saved.isEmpty
                  ? 'Nothing saved yet'
                  : '${saved.length} on the phone'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PodcastDownloadsPage())),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.podcasts, size: 56),
                                const SizedBox(height: 12),
                                Text(_error!, textAlign: TextAlign.center),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: () => _run(_search.text.isEmpty
                                      ? 'بودكاست'
                                      : _search.text),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Try again'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : _results.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('No podcasts found for that name.',
                                    textAlign: TextAlign.center),
                              ),
                            )
                          : ListView.builder(
                              padding: EdgeInsets.only(
                                  bottom: MediaQuery.paddingOf(context).bottom +
                                      FloatingNavBar.height +
                                      24),
                              itemCount: _results.length,
                              itemBuilder: (context, i) {
                                final p = _results[i];
                                return ListTile(
                                  leading: _PodcastArt(url: p.artwork),
                                  title: Text(p.name,
                                      maxLines: 2, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                    [p.artist, p.genre]
                                        .where((e) => e.isNotEmpty)
                                        .join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => _open(p),
                                );
                              },
                            ),
            ),
          ],
        );
      },
    );
  }
}

class _PodcastArt extends StatelessWidget {
  final String url;
  const _PodcastArt({required this.url});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = Container(
      width: 50,
      height: 50,
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.podcasts, size: 24, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: url.isEmpty
          ? empty
          : Image.network(
              url,
              width: 50,
              height: 50,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => empty,
            ),
    );
  }
}
