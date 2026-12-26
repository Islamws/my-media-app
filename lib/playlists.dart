import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'library.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

/// One saved playlist: a name and the paths of its songs, in order.
class Playlist {
  String name;
  final List<String> paths;

  Playlist(this.name, this.paths);

  Map<String, dynamic> toJson() => {'name': name, 'paths': paths};

  factory Playlist.fromJson(Map j) => Playlist(
        (j['name'] ?? 'Playlist') as String,
        [for (final p in (j['paths'] as List? ?? const [])) p as String],
      );
}

/// The user's playlists, saved on the phone as playlists.json.
class PlaylistStore extends ChangeNotifier {
  final List<Playlist> items = [];
  File? _file;
  bool _loaded = false;

  Playlist? byName(String name) {
    for (final p in items) {
      if (p.name == name) return p;
    }
    return null;
  }

  /// Reads the file again, after a restore replaced it.
  Future<void> reload() async {
    _loaded = false;
    items.clear();
    await load();
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/playlists.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as List;
        items
          ..clear()
          ..addAll([for (final x in j) Playlist.fromJson(x as Map)]);
      }
    } catch (_) {}
    notifyListeners();
  }

  void _save() {
    try {
      _file?.writeAsString(jsonEncode([for (final p in items) p.toJson()]));
    } catch (_) {}
  }

  /// Creates a playlist. Returns the existing one when the name is taken.
  Playlist create(String name) {
    final n = name.trim().isEmpty ? 'Playlist' : name.trim();
    final same = items.where((p) => p.name.toLowerCase() == n.toLowerCase());
    if (same.isNotEmpty) return same.first;
    final p = Playlist(n, []);
    items.add(p);
    _save();
    notifyListeners();
    return p;
  }

  void rename(Playlist p, String name) {
    final n = name.trim();
    if (n.isEmpty || n == p.name) return;
    p.name = n;
    _save();
    notifyListeners();
  }

  void remove(Playlist p) {
    items.remove(p);
    _save();
    notifyListeners();
  }

  /// Adds a song once. Returns false when it was already there.
  bool addSong(Playlist p, String path) {
    if (p.paths.contains(path)) return false;
    p.paths.add(path);
    _save();
    notifyListeners();
    return true;
  }

  void removeSong(Playlist p, String path) {
    p.paths.remove(path);
    _save();
    notifyListeners();
  }

  /// The songs of [p] that are still on the phone.
  List<Track> tracksOf(Playlist p) {
    final known = {for (final t in musicLibrary.tracks) t.path: t};
    return [
      for (final path in p.paths)
        if (known[path] != null) known[path]!,
    ];
  }
}

final PlaylistStore playlistStore = PlaylistStore();

/// Asks for a name.
Future<String?> playlistNameDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String action = 'Save',
}) async {
  final ctrl = TextEditingController(text: initial);
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr(title)),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: tr('Name')),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text),
          child: Text(tr(action)),
        ),
      ],
    ),
  );
  ctrl.dispose();
  return name;
}

/// Asks for a name, then makes the playlist.
Future<Playlist?> newPlaylistDialog(BuildContext context) async {
  final name = await playlistNameDialog(context, title: tr('New playlist'), action: tr('Create'));
  if (name == null) return null;
  return playlistStore.create(name);
}

/// Adds [t] to a playlist: pick one, or make a new one first.
Future<void> showAddToPlaylist(BuildContext context, Track t) async {
  final pick = await showGlassSheet<Object>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: Text(tr('New playlist…')),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
            if (playlistStore.items.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Text(tr('No playlists yet.')),
              ),
            for (final p in playlistStore.items)
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: Text(p.name),
                subtitle: Text(tr('${p.paths.length} songs')),
                trailing: p.paths.contains(t.path)
                    ? const Icon(Icons.check, size: 20)
                    : null,
                onTap: () => Navigator.pop(ctx, p),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || pick == null) return;
  final target = pick == 'new'
      ? await newPlaylistDialog(context)
      : (pick is Playlist ? pick : null);
  if (target == null || !context.mounted) return;
  final added = playlistStore.addSong(target, t.path);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(added
          ? 'Added to "${target.name}"'
          : 'Already in "${target.name}"'),
    ));
}

/// "Add to playlist" for several songs at once.
Future<void> showAddToPlaylistMany(BuildContext context, List<Track> tracks) async {
  if (tracks.isEmpty) return;
  final pick = await showGlassSheet<Object>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: Text(tr('New playlist...')),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
            if (playlistStore.items.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Text(tr('No playlists yet.')),
              ),
            for (final p in playlistStore.items)
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: Text(p.name),
                subtitle: Text(tr('${p.paths.length} songs')),
                onTap: () => Navigator.pop(ctx, p),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || pick == null) return;
  final target = pick == 'new'
      ? await newPlaylistDialog(context)
      : (pick is Playlist ? pick : null);
  if (target == null || !context.mounted) return;
  var added = 0;
  for (final t in tracks) {
    if (playlistStore.addSong(target, t.path)) added++;
  }
  final skipped = tracks.length - added;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(added == 0
          ? 'All of them are already in "${target.name}"'
          : skipped == 0
              ? 'Added $added song(s) to "${target.name}"'
              : 'Added $added song(s), $skipped already there'),
    ));
}
