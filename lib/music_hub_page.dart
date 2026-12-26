import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'favourites_page.dart';
import 'global_search_page.dart';
import 'library.dart';
import 'music_artwork.dart';
import 'music_playback.dart';
import 'music_podcast_store.dart';
import 'music_podcasts.dart';
import 'music_radio.dart';
import 'music_ui.dart';
import 'nav_bar.dart' show FloatingNavBar;
import 'music_sheets.dart';
import 'net_json.dart';
import 'playlists.dart';
import 'podcast_page.dart';
import 'sleep_timer.dart';
import 'song_actions.dart';
import 'yt_music_page.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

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

class _MusicHubPageState extends State<MusicHubPage> with SingleTickerProviderStateMixin {
  int _section = 0;
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  late final Animation<double> _curve =
      CurvedAnimation(parent: _fade, curve: Curves.easeOutCubic);

  static const _sections = [
    ('Library', Icons.library_music_outlined),
    ('Radio', Icons.radio_outlined),
    ('Podcasts', Icons.podcasts),
    ('YouTube', Icons.play_circle_outline),
  ];

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i == _section) return;
    setState(() => _section = i);
    // The new section fades and settles into place instead of snapping.
    _fade.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final scheme = Theme.of(context).colorScheme;
    // On the YouTube Music section the hub row hides entirely so the site
    // gets the full height; switching sections (and opening the real app)
    // lives in the floating pill panel there. Other sections keep the row.
    final hideRow = _section == 3;
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Column(
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: hideRow
                ? const SizedBox(width: double.infinity, height: 0)
                : Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      children: [
                        for (var i = 0; i < _sections.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _HubChip(
                              label: _sections[i].$1,
                              icon: _sections[i].$2,
                              selected: _section == i,
                              onTap: () => _go(i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Open the YouTube Music app'),
                  icon: Icon(Icons.open_in_new_rounded, size: 20, color: scheme.primary),
                  onPressed: () => openYouTubeMusic(),
                ),
              ],
            ),
                  ),
          ),
          Expanded(
            child: FadeTransition(
              opacity: _curve,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.012),
                  end: Offset.zero,
                ).animate(_curve),
                child: IndexedStack(
                  index: _section,
                  children: [
                    _LibrarySection(isActive: widget.isActive && _section == 0),
                    _RadioSection(isActive: widget.isActive && _section == 1),
                    _PodcastsSection(isActive: widget.isActive && _section == 2),
                    YtMusicWebView(
                      isActive: widget.isActive && _section == 3,
                      onSelectHubSection: _go,
                      onOpenExternalApp: () => openYouTubeMusic(),
                    ),
                  ],
                ),
              ),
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

/// A small pill button in the row above a list.
class _PillAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _PillAction({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final color = enabled
        ? scheme.onSurface.withValues(alpha: 0.85)
        : scheme.onSurface.withValues(alpha: 0.35);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Text(tr(label),
                    style: TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600, color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The artwork-led strip at the top of the library: the albums on the phone,
/// biggest first. Tapping one plays it.
class _AlbumStrip extends StatelessWidget {
  final List<({String name, List<Track> songs, String? cover})> albums;
  const _AlbumStrip({required this.albums});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 190,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        itemCount: albums.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final a = albums[i];
          return SizedBox(
            width: 132,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => playQueue(a.songs, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CoverArt(
                    file: a.cover,
                    size: 132,
                    radius: 16,
                    fallback: Icons.album_outlined,
                  ),
                  const SizedBox(height: 7),
                  Text(a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 1),
                  Text(tr('${a.songs.length} songs'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A spinner while the phone's folders are being read.
class _Scanning extends StatelessWidget {
  final ValueNotifier<int> scanned;
  final int total;
  const _Scanning({required this.scanned, required this.total});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(height: 18),
          Text(tr('Looking for music'),
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          ValueListenableBuilder<int>(
            valueListenable: scanned,
            builder: (context, done, _) => Text(
              total > 0 ? '$done of $total files' : 'Reading the phone’s folders…',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// The little spinner that takes the station's picture while it connects.
class _Connecting extends StatelessWidget {
  const _Connecting();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 50,
      height: 50,
      child: const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      ),
    );
  }
}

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

  /// Albums built from the songs themselves, biggest first, for the strip of
  /// covers at the top of the library.
  List<({String name, List<Track> songs, String? cover})> get _albumGroups {
    final map = <String, List<Track>>{};
    for (final t in musicLibrary.tracks) {
      final key = t.album.trim().isNotEmpty ? t.album.trim() : 'Singles';
      map.putIfAbsent(key, () => []).add(t);
    }
    final out = [
      for (final e in map.entries)
        (name: e.key, songs: e.value, cover: artworkStore.bestFor(e.value.first)),
    ];
    out.sort((a, b) => b.songs.length.compareTo(a.songs.length));
    return out.take(14).toList();
  }

  Future<void> _fetchCovers() async {
    final messenger = ScaffoldMessenger.of(context);
    final found = await artworkStore.fetchMissing(
      musicLibrary.tracks,
      onProgress: (done, total) {
        if (!mounted) return;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('Looking for covers $done/$total'))));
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
    final pick = await showGlassSheet<String>(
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
                title: Text(tr('Play next')),
                onTap: () => Navigator.pop(ctx, 'next'),
              ),
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: Text(tr('Add to the queue')),
                onTap: () => Navigator.pop(ctx, 'queue'),
              ),
              ListTile(
                leading: const Icon(Icons.lyrics_outlined),
                title: Text(tr('Lyrics')),
                onTap: () => Navigator.pop(ctx, 'lyrics'),
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add),
                title: Text(tr('Add to playlist')),
                onTap: () => Navigator.pop(ctx, 'playlist'),
              ),
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: Text(tr('Song options')),
                onTap: () => Navigator.pop(ctx, 'options'),
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: Text(tr('Search on YouTube Music')),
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
    return ListenableBuilder(
      listenable: Listenable.merge(
          [musicLibrary, artworkStore, playlistStore, sleepTimer]),
      builder: (context, _) {
        final songs = _songs;
        final scanning = musicLibrary.scanning;
        final albums = _query.isEmpty
            ? _albumGroups
            : <({String name, List<Track> songs, String? cover})>[];
        final albumCount = {for (final s in songs) if (s.album.isNotEmpty) s.album}.length;
        final leading = _query.isEmpty ? (albums.isEmpty ? 1 : 2) : 0;
        return Column(
          children: [
            HubSearchField(
              controller: _search,
              hint: tr('Search your songs'),
              onChanged: (v) => setState(() => _query = v),
              onClear: () {
                _search.clear();
                setState(() => _query = '');
              },
            ),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                children: [
                  _PillAction(
                    icon: Icons.shuffle_rounded,
                    label: tr('Shuffle'),
                    onTap: songs.isEmpty
                        ? null
                        : () {
                            final list = [...songs]..shuffle();
                            playQueue(list, 0);
                          },
                  ),
                  _PillAction(
                    icon: Icons.image_outlined,
                    label: tr('Covers'),
                    onTap: artworkStore.busy ? null : _fetchCovers,
                  ),
                  _PillAction(
                    icon: Icons.search,
                    label: tr('Search all'),
                    onTap: () => openGlobalSearch(context),
                  ),
                  _PillAction(
                    icon: Icons.star_border_rounded,
                    label: tr('Favourites'),
                    onTap: () => openFavourites(context),
                  ),
                  _PillAction(
                    icon: Icons.bedtime_outlined,
                    label: sleepTimer.active ? 'Timer on' : 'Sleep timer',
                    onTap: () => showSleepSheet(context),
                  ),
                  _PillAction(
                    icon: Icons.refresh_rounded,
                    label: scanning ? 'Scanning' : 'Scan',
                    onTap: scanning ? null : _scan,
                  ),
                ],
              ),
            ),
            if (playlistStore.items.isNotEmpty && _query.isEmpty)
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  children: [
                    for (final p in playlistStore.items)
                      HubFilterChip(
                        label: '${p.name} · ${p.paths.length}',
                        selected: false,
                        onTap: () {
                          final list = playlistStore.tracksOf(p);
                          if (list.isEmpty) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(SnackBar(
                                  content: Text(tr('No songs of this playlist are on the phone'))));
                            return;
                          }
                          playQueue(list, 0);
                        },
                      ),
                  ],
                ),
              ),
            Expanded(
              child: scanning && songs.isEmpty
                  ? _Scanning(scanned: musicLibrary.scanned, total: musicLibrary.total)
                  : songs.isEmpty
                      ? HubEmptyState(
                          icon: Icons.library_music_outlined,
                          title: _query.isEmpty
                              ? 'No songs on the phone yet'
                              : 'Nothing matches “$_query”',
                          message: _query.isEmpty
                              ? 'Music already on the phone shows up here, with its covers, and plays with a queue, lyrics and a sleep timer.'
                              : 'Try a different word, or clear the search.',
                          actionLabel: _query.isEmpty ? 'Scan the phone' : null,
                          onAction: _query.isEmpty ? _scan : null,
                          secondLabel: _query.isEmpty ? 'Open YouTube Music' : null,
                          onSecond: _query.isEmpty ? () => openYouTubeMusic() : null,
                        )
                      : ListView.builder(
                          padding: EdgeInsets.only(
                            top: 4,
                            bottom: MediaQuery.paddingOf(context).bottom +
                                FloatingNavBar.height +
                                24,
                          ),
                          itemCount: songs.length + leading,
                          itemBuilder: (context, i) {
                            if (_query.isEmpty && albums.isNotEmpty && i == 0) {
                              return _AlbumStrip(albums: albums);
                            }
                            if (_query.isEmpty && i == leading - 1) {
                              return HubSectionHeader(
                                title: tr('Songs'),
                                subtitle: albumCount > 0
                                    ? '${songs.length} songs · $albumCount albums'
                                    : '${songs.length} songs',
                              );
                            }
                            final index = i - leading;
                            final song = songs[index];
                            return ArtTile(
                              art: CoverArt(
                                file: artworkStore.bestFor(song),
                                size: 52,
                              ),
                              title: song.title,
                              subtitle: song.artist.isEmpty
                                  ? baseName(song.path)
                                  : song.artist,
                              trailing: QuietButton(
                                icon: Icons.more_vert_rounded,
                                tooltip: tr('Song options'),
                                onPressed: () => _songMenu(song, songs),
                              ),
                              onTap: () => playQueue(songs, index),
                              onLongPress: () => _songMenu(song, songs),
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
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: _radioFavorites,
      builder: (context, _) {
        final list = _favorites ? _radioFavorites.items : _stations;
        return Column(
          children: [
            HubSearchField(
              controller: _search,
              hint: tr('Search stations'),
              onChanged: (_) {},
              onSubmitted: _searchStations,
              onClear: () {
                _search.clear();
                _load();
              },
            ),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                children: [
                  HubFilterChip(
                    label: tr('Favorites'),
                    selected: _favorites,
                    onTap: () => setState(() => _favorites = true),
                  ),
                  for (var i = 0; i < radioGroups.length; i++)
                    HubFilterChip(
                      label: radioGroups[i].label,
                      selected: !_favorites && _group == i,
                      onTap: () {
                        setState(() {
                          _favorites = false;
                          _group = i;
                        });
                        _load();
                      },
                    ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? HubEmptyState(
                          icon: Icons.wifi_off_rounded,
                          title: tr('Stations did not load'),
                          message: _error,
                          actionLabel: tr('Try again'),
                          onAction: _load,
                        )
                      : list.isEmpty
                          ? HubEmptyState(
                              icon: _favorites
                                  ? Icons.star_border_rounded
                                  : Icons.radio_outlined,
                              title: _favorites
                                  ? 'No favorite stations yet'
                                  : 'No stations found',
                              message: _favorites
                                  ? 'Tap the star on a station to keep it here.'
                                  : 'Try another word in the search, or another chip.',
                            )
                          : ListView.builder(
                              padding: EdgeInsets.only(
                                top: 2,
                                bottom: MediaQuery.paddingOf(context).bottom +
                                    FloatingNavBar.height +
                                    24,
                              ),
                              itemCount: list.length + 1,
                              itemBuilder: (context, i) {
                                if (i == 0) {
                                  return HubSectionHeader(
                                    title: _favorites ? 'Favorites' : radioGroups[_group].label,
                                    subtitle: '${list.length} stations',
                                  );
                                }
                                final s = list[i - 1];
                                final fav = _radioFavorites.has(s);
                                return ArtTile(
                                  art: _connecting == s.url
                                      ? const _Connecting()
                                      : CoverArt(
                                          url: s.favicon,
                                          size: 50,
                                          radius: 25,
                                          fallback: Icons.radio,
                                        ),
                                  title: s.name,
                                  subtitle: s.detail,
                                  trailing: QuietButton(
                                    icon: fav
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    tooltip: fav
                                        ? 'Remove from favorites'
                                        : 'Keep in favorites',
                                    color: fav ? scheme.primary : null,
                                    onPressed: () => _radioFavorites.toggle(s),
                                  ),
                                  onTap: () => _play(s),
                                );
                              },
                            ),
            ),
            if (!_loading && _error == null && list.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
                child: Text(tr('Stations play in the background, like your own songs.'),
                  style: text.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                ),
              ),
          ],
        );
      },
    );
  }
}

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
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: podcastDownloads,
      builder: (context, _) {
        final saved = podcastDownloads.items;
        return Column(
          children: [
            HubSearchField(
              controller: _search,
              hint: tr('Search podcasts'),
              onChanged: (_) {},
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) _run(v);
              },
              onClear: () {
                _search.clear();
                _run('بودكاست');
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Material(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const PodcastDownloadsPage())),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: scheme.primary.withValues(alpha: 0.16),
                          ),
                          child: Icon(Icons.download_done_rounded,
                              color: scheme.primary, size: 21),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tr('Saved episodes'),
                                  style: text.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(
                                saved.isEmpty
                                    ? 'Nothing saved yet'
                                    : '${saved.length} on the phone, ready offline',
                                style: text.bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            color: scheme.onSurfaceVariant),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? HubEmptyState(
                          icon: Icons.podcasts,
                          title: tr('Podcasts did not load'),
                          message: _error,
                          actionLabel: tr('Try again'),
                          onAction: () => _run(
                              _search.text.trim().isEmpty ? 'بودكاست' : _search.text.trim()),
                        )
                      : _results.isEmpty
                          ? HubEmptyState(
                              icon: Icons.podcasts,
                              title: tr('No podcasts found'),
                              message:
                                  tr('Search for a show by name, in Arabic or English.'),
                            )
                          : ListView.builder(
                              padding: EdgeInsets.only(
                                top: 2,
                                bottom: MediaQuery.paddingOf(context).bottom +
                                    FloatingNavBar.height +
                                    24,
                              ),
                              itemCount: _results.length + 1,
                              itemBuilder: (context, i) {
                                if (i == 0) {
                                  return HubSectionHeader(
                                    title: _search.text.trim().isEmpty
                                        ? 'Popular in Egypt'
                                        : 'Results',
                                    subtitle: '${_results.length} shows',
                                  );
                                }
                                final p = _results[i - 1];
                                return ArtTile(
                                  art: CoverArt(
                                    url: p.artwork,
                                    size: 56,
                                    fallback: Icons.podcasts,
                                  ),
                                  title: p.name,
                                  subtitle: [p.artist, p.genre]
                                      .where((e) => e.isNotEmpty)
                                      .join(' · '),
                                  trailing: Icon(Icons.chevron_right_rounded,
                                      color: scheme.onSurfaceVariant),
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
