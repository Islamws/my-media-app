import 'diagnostics.dart';
import 'open_elsewhere.dart';
import 'dart:io';

import 'package:flutter/material.dart';

import 'favourites.dart';
import 'library.dart';
import 'music_artwork.dart';
import 'music_ui.dart';
import 'nav_bar.dart' show FloatingNavBar;
import 'playlists.dart' show playlistNameDialog;
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

/// Everything he starred, and the collections he put them in.
class FavouritesPage extends StatefulWidget {
  /// Opens already filtered to one kind, the way Photos asks for its own
  /// favourites instead of the whole list.
  final FavKind? kind;
  const FavouritesPage({super.key, this.kind});

  @override
  State<FavouritesPage> createState() => _FavouritesPageState();
}

class _FavouritesPageState extends State<FavouritesPage> {
  FavKind? _kind;
  String? _collection;

  @override
  void initState() {
    super.initState();
    _kind = widget.kind;
    favourites.load();
    musicLibrary.load();
    artworkStore.load();
  }

  List<FavItem> get _shown {
    final name = _collection;
    if (name != null) return favourites.inCollection(name);
    final kind = _kind;
    return kind == null ? favourites.all : favourites.ofKind(kind);
  }

  String _title(FavItem item) {
    if (item.kind == FavKind.song) {
      return musicLibrary.trackFor(item.path).title;
    }
    return baseName(item.path);
  }

  String _subtitle(FavItem item) {
    final parts = File(item.path).parent.path.split('/').where((e) => e.isNotEmpty).toList();
    final folder = parts.isEmpty ? '' : parts.last;
    if (item.kind == FavKind.song) {
      final artist = musicLibrary.trackFor(item.path).artist;
      if (artist.isNotEmpty) return artist;
    }
    return folder.isEmpty ? item.kind.label : '${item.kind.label} · $folder';
  }

  Widget _art(FavItem item) {
    switch (item.kind) {
      case FavKind.song:
        return CoverArt(
          file: artworkStore.bestFor(musicLibrary.trackFor(item.path)),
          size: 52,
        );
      case FavKind.photo:
        return CoverArt(file: item.path, size: 52, fallback: Icons.photo);
      case FavKind.video:
        return CoverArt(
          size: 52,
          fallback: Icons.movie_outlined,
        );
      case FavKind.file:
        return CoverArt(size: 52, fallback: Icons.insert_drive_file_outlined);
    }
  }

  Future<void> _open(FavItem item) async {
    if (item.kind == FavKind.song) {
      await playQueue([musicLibrary.trackFor(item.path)], 0);
      return;
    }
    final result = await openAnyFile(item.path);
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

  Future<void> _itemMenu(FavItem item) async {
    final pick = await showGlassSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: _art(item),
                title: Text(_title(item), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(_subtitle(item), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const Divider(height: 8),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: Text(tr('Open')),
                onTap: () => Navigator.pop(ctx, 'open'),
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add),
                title: Text(tr('Put in a collection')),
                onTap: () => Navigator.pop(ctx, 'collection'),
              ),
              ListTile(
                leading: const Icon(Icons.star_border),
                title: Text(tr('Remove from favourites')),
                onTap: () => Navigator.pop(ctx, 'unstar'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'open':
        await _open(item);
      case 'collection':
        await _pickCollection(item);
      case 'unstar':
        await favourites.toggle(item.path);
    }
  }

  Future<void> _pickCollection(FavItem item) async {
    final pick = await showGlassSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: Text(tr('New collection…')),
                onTap: () => Navigator.pop(ctx, 'new'),
              ),
              if (favourites.collections.isEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 20),
                  child: Text(tr('No collections yet.')),
                ),
              for (final name in favourites.collections)
                ListTile(
                  leading: const Icon(Icons.collections_bookmark_outlined),
                  title: Text(name),
                  subtitle: Text(tr('${favourites.inCollection(name).length} items')),
                  onTap: () => Navigator.pop(ctx, name),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    var name = pick;
    if (pick == 'new') {
      final typed = await playlistNameDialog(context,
          title: tr('New collection'), action: tr('Create'));
      if (typed == null || typed.trim().isEmpty) return;
      name = typed.trim();
      await favourites.createCollection(name);
    }
    await favourites.addToCollection(name, item.path, kind: item.kind);
    _tell('Added to "$name"');
  }

  Future<void> _newCollection() async {
    final typed = await playlistNameDialog(context,
        title: tr('New collection'), action: tr('Create'));
    if (typed == null || typed.trim().isEmpty) return;
    final ok = await favourites.createCollection(typed.trim());
    if (!ok) _tell(tr('There is already a collection with that name'));
  }

  Future<void> _collectionMenu(String name) async {
    final pick = await showGlassSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(tr('Delete this collection')),
              subtitle: Text(tr('The favourites inside it stay starred')),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (pick != 'delete' || !mounted) return;
    await favourites.deleteCollection(name);
    if (_collection == name) setState(() => _collection = null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Favourites')),
        actions: [
const ReportAction(),
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: tr('New collection'),
            onPressed: _newCollection,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([favourites, musicLibrary, artworkStore]),
        builder: (context, _) {
          final items = _shown;
          return Column(
            children: [
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  children: [
                    HubFilterChip(
                      label: tr('All'),
                      selected: _collection == null && _kind == null,
                      onTap: () => setState(() {
                        _kind = null;
                        _collection = null;
                      }),
                    ),
                    for (final kind in FavKind.values)
                      HubFilterChip(
                        label: '${kind.label}s',
                        selected: _collection == null && _kind == kind,
                        onTap: () => setState(() {
                          _kind = kind;
                          _collection = null;
                        }),
                      ),
                    for (final name in favourites.collections)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onLongPress: () => _collectionMenu(name),
                          child: HubFilterChip(
                            label: name,
                            selected: _collection == name,
                            onTap: () => setState(() {
                              _collection = name;
                              _kind = null;
                            }),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? HubEmptyState(
                        icon: Icons.star_border_rounded,
                        title: _collection != null
                            ? 'Nothing in "$_collection" yet'
                            : 'Nothing starred yet',
                        message: _collection != null
                            ? 'Open a favourite and choose "Put in a collection".'
                            : 'Star a song, a photo, a video or a file and it shows up here. Hold a collection name above to delete it.',
                        actionLabel: _collection == null ? null : 'New collection',
                        onAction: _collection == null ? null : _newCollection,
                      )
                    : ListView.builder(
                        padding: EdgeInsets.only(
                          top: 4,
                          bottom: MediaQuery.paddingOf(context).bottom +
                              FloatingNavBar.height +
                              24,
                        ),
                        itemCount: items.length + 1,
                        itemBuilder: (context, i) {
                          if (i == 0) {
                            return HubSectionHeader(
                              title: _collection ?? 'Starred',
                              subtitle:
                                  '${items.length} ${items.length == 1 ? 'item' : 'items'}',
                            );
                          }
                          final item = items[i - 1];
                          return ArtTile(
                            art: _art(item),
                            title: _title(item),
                            subtitle: _subtitle(item),
                            trailing: QuietButton(
                              icon: Icons.more_vert_rounded,
                              tooltip: tr('Options'),
                              onPressed: () => _itemMenu(item),
                            ),
                            onTap: () => _open(item),
                            onLongPress: () => _itemMenu(item),
                          );
                        },
                      ),
              ),
              if (items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
                  child: Text(
                    _collection != null
                        ? 'Hold the collection name above to delete it.'
                        : 'Starred files stay here until you take the star off.',
                    style: text.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Opens the favourites screen, all of it or just one kind.
Future<void> openFavourites(BuildContext context, {FavKind? kind}) =>
    Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => FavouritesPage(kind: kind)));

/// Adds or removes a star for [path] and says what happened.
Future<void> toggleFavourite(BuildContext context, String path, {FavKind? kind}) async {
  final starred = await favourites.toggle(path, kind: kind);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(starred ? 'Added to favourites' : 'Removed from favourites'),
      action: SnackBarAction(
        label: tr('Favourites'),
        onPressed: () => openFavourites(context),
      ),
      persist: false,
    ));
}
