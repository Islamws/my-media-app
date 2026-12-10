import 'dart:io';
import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart' show MediaItem;
import 'audio_tools.dart';
import 'cover_picker.dart' show changeFolderCover;
import 'file_ops.dart';
import 'library.dart';
import 'music_page.dart' show MusicNode, compareSongs;
import 'song_actions.dart' show FolderPickerPage, askName;
import 'trash.dart';

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String _parent(String p) => p.substring(0, p.lastIndexOf('/'));

/// Options for a music folder (long-press or ⋮).
Future<void> showMusicFolderActions(BuildContext context, MusicNode node) async {
  final songs = node.allSongs();
  final pick = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      Widget item(IconData icon, String label, String value, {Color? color}) => ListTile(
            leading: Icon(icon, color: color),
            title: Text(label, style: color == null ? null : TextStyle(color: color)),
            onTap: () => Navigator.pop(ctx, value),
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.folder),
                title: Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${songs.length} songs'),
              ),
              const Divider(height: 1),
              item(Icons.play_arrow, 'Play all', 'play'),
              item(Icons.shuffle, 'Shuffle', 'shuffle'),
              item(Icons.add_photo_alternate_outlined, 'Add a cover to all songs', 'cover'),
              item(Icons.drive_file_rename_outline, 'Rename folder', 'rename'),
              item(Icons.sell_outlined, 'Tag & rename songs', 'tags'),
              item(Icons.copy, 'Copy to…', 'copy'),
              item(Icons.drive_file_move_outline, 'Move to… (cut)', 'move'),
              item(Icons.delete_outline, 'Delete folder', 'delete',
                  color: Theme.of(ctx).colorScheme.error),
            ],
          ),
        ),
      );
    },
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case 'play':
      if (songs.isNotEmpty) await playQueue(songs..sort(compareSongs), 0);
    case 'shuffle':
      if (songs.isNotEmpty) await playQueue(songs..shuffle(), 0);
    case 'cover':
      await changeFolderCover(context, node.name, songs);
    case 'rename':
      await _rename(context, node);
    case 'tags':
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => FolderTagPage(node: node)));
    case 'copy':
    case 'move':
      await _copyOrMove(context, node, move: pick == 'move');
    case 'delete':
      await _delete(context, node, songs.length);
  }
}

Future<void> _rename(BuildContext context, MusicNode node) async {
  final old = node.path;
  final name = await askName(context, 'Rename folder', baseName(old), 'Rename');
  if (name == null || name == baseName(old) || !context.mounted) return;
  try {
    final to = await renameTo(old, name);
    musicLibrary.folderMoved(old, to);
    if (context.mounted) _snack(context, 'Renamed');
  } catch (e) {
    if (context.mounted) {
      _snack(context, e is FileSystemException && e.message.contains('exists')
          ? 'A folder with that name already exists'
          : "Couldn't rename");
    }
  }
}

Future<void> _copyOrMove(BuildContext context, MusicNode node, {required bool move}) async {
  final src = node.path;
  final dest = await Navigator.of(context).push<String>(MaterialPageRoute(
    builder: (_) => FolderPickerPage(start: _parent(src), action: move ? 'Move here' : 'Paste here'),
  ));
  if (dest == null || !context.mounted) return;
  if (isInside(dest, src)) {
    _snack(context, move ? "Can't move a folder into itself" : "Can't copy a folder into itself");
    return;
  }
  if (move && dest == _parent(src)) {
    _snack(context, "It's already in this folder");
    return;
  }
  _snack(context, move ? 'Moving…' : 'Copying…');
  try {
    if (move) {
      final to = await moveInto(src, dest);
      musicLibrary.folderMoved(src, to);
    } else {
      final to = await copyInto(src, dest);
      await musicLibrary.addFolder(to);
    }
    if (context.mounted) {
      _snack(context, move ? 'Moved to ${baseName(dest)}' : 'Copied to ${baseName(dest)}');
    }
  } catch (e) {
    if (context.mounted) _snack(context, move ? "Couldn't move" : "Couldn't copy");
  }
}

Future<void> _delete(BuildContext context, MusicNode node, int count) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.delete_outline),
      title: const Text('Delete folder?'),
      content: Text('"${node.name}" and everything in it ($count songs) will go to the '
          'Recycle Bin for ${Trash.keepDays} days. You can restore it from Files ▸ ⋮ ▸ Recycle Bin.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    // Stop the music if it is playing a song from this folder.
    final tag = player.sequenceState?.currentSource?.tag;
    final playingPath = tag is MediaItem ? tag.id : null;
    if (playingPath != null && playingPath.startsWith('${node.path}/')) await closePlayer();
    await Trash.moveToTrash(node.path);
    musicLibrary.removeFolder(node.path);
    if (context.mounted) _snack(context, 'Moved to the Recycle Bin');
  } catch (_) {
    if (context.mounted) _snack(context, "Couldn't delete");
  }
}

// ------------------------------------------------------ tag & rename ---

enum NamePattern { keep, title, artistTitle, numTitle, numArtistTitle }

const _patternLabels = {
  NamePattern.keep: "Don't rename",
  NamePattern.title: 'Title',
  NamePattern.artistTitle: 'Artist - Title',
  NamePattern.numTitle: '01 - Title',
  NamePattern.numArtistTitle: '01 - Artist - Title',
};

/// Characters Android doesn't allow in file names.
String _clean(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();

String patternName(NamePattern p, {required int n, required int count, required String title, required String artist}) {
  final num = n.toString().padLeft(count >= 100 ? 3 : 2, '0');
  final a = artist.isEmpty ? 'Unknown' : artist;
  return _clean(switch (p) {
    NamePattern.keep => '',
    NamePattern.title => title,
    NamePattern.artistTitle => '$a - $title',
    NamePattern.numTitle => '$num - $title',
    NamePattern.numArtistTitle => '$num - $a - $title',
  });
}

/// Sets artist / album for every song of a folder at once and renames the
/// files from their tags.
class FolderTagPage extends StatefulWidget {
  final MusicNode node;
  const FolderTagPage({super.key, required this.node});

  @override
  State<FolderTagPage> createState() => _FolderTagPageState();
}

class _FolderTagPageState extends State<FolderTagPage> {
  final _artist = TextEditingController();
  final _album = TextEditingController();
  bool _sub = false;
  bool _titleFromName = false;
  NamePattern _pattern = NamePattern.keep;
  bool _busy = false;
  int _done = 0;

  List<Track> get _songs =>
      (_sub ? widget.node.allSongs() : [...widget.node.songs])..sort(compareSongs);

  static bool _canTag(String p) => const {'mp3', 'm4a', 'flac'}.contains(extOf(p));

  @override
  void dispose() {
    _artist.dispose();
    _album.dispose();
    super.dispose();
  }

  /// What a song will be called after Apply.
  (String title, String artist, String album) _result(Track t) {
    final title = _titleFromName ? titleOf(t.path) : t.title;
    final artist = _artist.text.trim().isEmpty ? t.artist : _artist.text.trim();
    final album = _album.text.trim().isEmpty ? t.album : _album.text.trim();
    return (title, artist, album);
  }

  String _newName(Track t, int i, int count) {
    if (_pattern == NamePattern.keep) return baseName(t.path);
    final (title, artist, _) = _result(t);
    final stem = patternName(_pattern, n: i + 1, count: count, title: title, artist: artist);
    if (stem.isEmpty) return baseName(t.path);
    return '$stem.${extOf(t.path)}';
  }

  bool get _changesTags =>
      _artist.text.trim().isNotEmpty || _album.text.trim().isNotEmpty || _titleFromName;

  Future<void> _apply() async {
    final songs = _songs;
    if (songs.isEmpty) return;
    if (!_changesTags && _pattern == NamePattern.keep) {
      _snack(context, 'Nothing to change');
      return;
    }
    setState(() {
      _busy = true;
      _done = 0;
    });
    final changes = <(String, String?)>[];
    var tagFails = 0, skippedTags = 0, renameFails = 0;
    for (var i = 0; i < songs.length; i++) {
      final t = songs[i];
      var path = t.path;
      // A title that only came from the file name has to be written into
      // the tags before the file is renamed, or the song would show the new
      // file name ("01 - ...") as its title.
      final noTitleTag = t.title == titleOf(t.path);
      final renaming = _pattern != NamePattern.keep;
      if (_changesTags || (renaming && noTitleTag && _canTag(path))) {
        if (_canTag(path)) {
          final (title, artist, album) = _result(t);
          final keepTitle = !_titleFromName && !renaming && noTitleTag ? '' : title;
          try {
            await saveTags(path, keepTitle, artist, album);
          } catch (_) {
            tagFails++;
          }
        } else {
          skippedTags++;
        }
      }
      final name = _newName(t, i, songs.length);
      if (name != baseName(path)) {
        try {
          final dir = _parent(path);
          final target = File('$dir/$name').existsSync() ? uniquePath(dir, name) : '$dir/$name';
          path = await renameTo(path, baseName(target));
        } catch (_) {
          renameFails++;
        }
      }
      changes.add((path, t.path));
      if (mounted) setState(() => _done = i + 1);
    }
    await musicLibrary.refreshFiles(changes);
    if (!mounted) return;
    setState(() => _busy = false);
    final notes = [
      if (tagFails > 0) "$tagFails couldn't be tagged",
      if (skippedTags > 0) '$skippedTags not tagged (only MP3, M4A and FLAC can be)',
      if (renameFails > 0) "$renameFails couldn't be renamed",
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle_outline),
        title: Text('${songs.length} songs done'),
        content: notes.isEmpty ? null : Text(notes.join('\n')),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final songs = _songs;
    final hasSub = widget.node.folders.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text('Tag & rename · ${widget.node.name}')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (hasSub)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Include subfolders'),
                value: _sub,
                onChanged: (v) => setState(() => _sub = v),
              ),
            Text('Tags for all ${songs.length} songs (leave empty to keep)', style: t.titleSmall),
            const SizedBox(height: 8),
            TextField(
              controller: _artist,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Artist', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _album,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Album',
                border: const OutlineInputBorder(),
                suffixIcon: TextButton(
                  onPressed: () => setState(() => _album.text = widget.node.name),
                  child: const Text('Folder name'),
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Title from file name'),
              subtitle: const Text('e.g. "Amr Diab - Tamally Maak.mp3" → title "Amr Diab - Tamally Maak"'),
              value: _titleFromName,
              onChanged: (v) => setState(() => _titleFromName = v),
            ),
            const SizedBox(height: 8),
            Text('Rename files', style: t.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in NamePattern.values)
                  ChoiceChip(
                    label: Text(_patternLabels[p]!),
                    selected: _pattern == p,
                    onSelected: (_) => setState(() => _pattern = p),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Preview', style: t.titleSmall),
            const SizedBox(height: 4),
            for (var i = 0; i < songs.length && i < 30; i++)
              Builder(builder: (context) {
                final s = songs[i];
                final (title, artist, album) = _result(s);
                final name = _newName(s, i, songs.length);
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(_canTag(s.path) ? Icons.music_note : Icons.music_off_outlined,
                      color: _canTag(s.path) ? null : scheme.outline),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    [title, if (artist.isNotEmpty) artist, if (album.isNotEmpty) album].join('  •  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }),
            if (songs.length > 30)
              Text('…and ${songs.length - 30} more', style: t.bodySmall),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _busy || songs.isEmpty ? null : _apply,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check),
            label: Text(_busy ? 'Working… $_done / ${songs.length}' : 'Apply to ${songs.length} songs'),
          ),
        ),
      ),
    );
  }
}
