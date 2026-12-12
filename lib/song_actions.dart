import 'dart:io';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'audio_tools.dart';
import 'cover_picker.dart';
import 'file_manager_page.dart' show fmSize, fmDate;
import 'file_ops.dart';
import 'library.dart';
import 'playlists.dart';
import 'trash.dart';
import 'trim_page.dart';

const storageRoot = '/storage/emulated/0';

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// The options sheet for one song (long-press or ⋮).
Future<void> showSongActions(BuildContext context, Track t) async {
  final ext = extOf(t.path);
  final canTrim = trimOutputExt(t.path) != null;
  final canTag = const {'mp3', 'm4a', 'flac'}.contains(ext);
  final pick = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      Widget item(IconData icon, String label, String value, {bool enabled = true, Color? color}) =>
          ListTile(
            leading: Icon(icon, color: color),
            title: Text(label, style: color == null ? null : TextStyle(color: color)),
            enabled: enabled,
            dense: true,
            onTap: () => Navigator.pop(ctx, value),
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Cover(path: t.cover, size: 44),
                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(baseName(t.path), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const Divider(height: 8),
              item(Icons.content_cut, canTrim ? 'Trim audio / make ringtone' : 'Trim audio (MP3, M4A, WAV only)',
                  'trim', enabled: canTrim),
              item(Icons.notifications_active_outlined, 'Set as ringtone', 'ringtone'),
              item(Icons.add_photo_alternate_outlined, t.cover == null ? 'Add cover' : 'Change cover', 'cover'),
              item(Icons.sell_outlined, canTag ? 'Edit tags' : 'Edit tags (MP3, M4A, FLAC only)', 'tags',
                  enabled: canTag),
              item(Icons.playlist_add, 'Add to playlist', 'playlist'),
              item(Icons.drive_file_rename_outline, 'Rename', 'rename'),
              item(Icons.copy, 'Copy to…', 'copy'),
              item(Icons.drive_file_move_outline, 'Move to… (cut)', 'move'),
              item(Icons.share, 'Share', 'share'),
              item(Icons.info_outline, 'Details', 'details'),
              item(Icons.delete_outline, 'Delete', 'delete', color: Theme.of(ctx).colorScheme.error),
            ],
          ),
        ),
      );
    },
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case 'trim':
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => TrimPage(track: t)));
    case 'ringtone':
      await pickRingtoneType(context, t.path);
    case 'cover':
      await changeCover(context, t);
    case 'tags':
      await _editTags(context, t);
    case 'playlist':
      await showAddToPlaylist(context, t);
    case 'rename':
      await _rename(context, t);
    case 'copy':
    case 'move':
      await _copyOrMove(context, t, move: pick == 'move');
    case 'share':
      SharePlus.instance.share(ShareParams(files: [XFile(t.path)]));
    case 'details':
      await _details(context, t);
    case 'delete':
      await _delete(context, t);
  }
}

// ------------------------------------------------------------ ringtone ---

/// Asks ringtone / notification / alarm, then sets it.
Future<void> pickRingtoneType(BuildContext context, String path) async {
  final type = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Use this sound as', style: TextStyle(fontSize: 16)),
          ),
          for (final (icon, label, v) in [
            (Icons.phone_in_talk_outlined, 'Phone ringtone', 'ringtone'),
            (Icons.notifications_outlined, 'Notification sound', 'notification'),
            (Icons.alarm, 'Alarm sound', 'alarm'),
          ])
            ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(ctx, v)),
        ],
      ),
    ),
  );
  if (type == null || !context.mounted) return;
  await setRingtoneFlow(context, path, type);
}

Future<void> setRingtoneFlow(BuildContext context, String path, String type) async {
  try {
    if (!await canWriteSettings()) {
      if (!context.mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Allow changing the ringtone'),
          content: const Text(
              'Android needs you to allow "Modify system settings" for All in One once.\n\n'
              'Turn it on in the next screen, then come back and try again.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open settings')),
          ],
        ),
      );
      if (go == true) await openWriteSettings();
      return;
    }
    final r = await setAsRingtone(path, type);
    if (!context.mounted) return;
    final what = type == 'alarm' ? 'Alarm sound' : type == 'notification' ? 'Notification sound' : 'Ringtone';
    _snack(context, switch (r) {
      'ok' => '$what set ✓',
      'permission' => 'Allow "Modify system settings" first',
      _ => "Couldn't set the $what",
    });
  } catch (e) {
    if (context.mounted) _snack(context, "Couldn't set it: $e");
  }
}

// ---------------------------------------------------------------- tags ---

Future<void> _editTags(BuildContext context, Track t) async {
  final title = TextEditingController(text: t.title == titleOf(t.path) ? '' : t.title);
  final artist = TextEditingController(text: t.artist);
  final album = TextEditingController(text: t.album);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Edit tags'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: title,
              decoration: InputDecoration(labelText: 'Title', hintText: titleOf(t.path)),
            ),
            TextField(controller: artist, decoration: const InputDecoration(labelText: 'Artist')),
            TextField(controller: album, decoration: const InputDecoration(labelText: 'Album')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final path = t.path;
  final ti = title.text, ar = artist.text, al = album.text;
  try {
    await saveTags(path, ti, ar, al);
    await musicLibrary.refreshFile(path);
    if (context.mounted) _snack(context, 'Tags saved');
  } catch (e) {
    if (context.mounted) _snack(context, "Couldn't save the tags");
  }
}

// -------------------------------------------------------------- rename ---

Future<String?> askName(BuildContext context, String title, String initial, String action) {
  final c = TextEditingController(text: initial);
  final dot = initial.lastIndexOf('.');
  c.selection = TextSelection(baseOffset: 0, extentOffset: dot > 0 ? dot : initial.length);
  String? error;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        void submit() {
          final err = checkName(c.text);
          if (err != null) {
            setD(() => error = err);
          } else {
            Navigator.pop(ctx, c.text.trim());
          }
        }

        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(errorText: error),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: submit, child: Text(action)),
          ],
        );
      },
    ),
  );
}

Future<void> _rename(BuildContext context, Track t) async {
  final name = await askName(context, 'Rename', baseName(t.path), 'Rename');
  if (name == null || name == baseName(t.path) || !context.mounted) return;
  try {
    final to = await renameTo(t.path, name);
    await musicLibrary.refreshFile(to, oldPath: t.path);
    if (context.mounted) _snack(context, 'Renamed');
  } catch (e) {
    if (context.mounted) _snack(context, e is FileSystemException && e.message.contains('exists')
        ? 'A file with that name already exists'
        : "Couldn't rename");
  }
}

// --------------------------------------------------------- copy / move ---

Future<void> _copyOrMove(BuildContext context, Track t, {required bool move}) async {
  final from = t.path.substring(0, t.path.lastIndexOf('/'));
  final dest = await Navigator.of(context).push<String>(MaterialPageRoute(
    builder: (_) => FolderPickerPage(start: from, action: move ? 'Move here' : 'Copy here'),
  ));
  if (dest == null || !context.mounted) return;
  if (move && dest == from) {
    _snack(context, "It's already in this folder");
    return;
  }
  try {
    final to = move ? await moveInto(t.path, dest) : await copyInto(t.path, dest);
    await musicLibrary.refreshFile(to, oldPath: move ? t.path : null);
    if (context.mounted) _snack(context, move ? 'Moved to ${baseName(dest)}' : 'Copied to ${baseName(dest)}');
  } catch (e) {
    if (context.mounted) _snack(context, move ? "Couldn't move" : "Couldn't copy");
  }
}

/// Lets the user walk the storage folders and pick one.
class FolderPickerPage extends StatefulWidget {
  final String start;
  final String action;
  const FolderPickerPage({super.key, required this.start, required this.action});

  @override
  State<FolderPickerPage> createState() => _FolderPickerPageState();
}

class _FolderPickerPageState extends State<FolderPickerPage> {
  late String _dir = Directory(widget.start).existsSync() ? widget.start : storageRoot;
  List<String> _subs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final out = <String>[];
    try {
      for (final e in Directory(_dir).listSync(followLinks: false)) {
        if (e is Directory && !baseName(e.path).startsWith('.')) out.add(e.path);
      }
    } catch (_) {}
    out.sort((a, b) => baseName(a).toLowerCase().compareTo(baseName(b).toLowerCase()));
    setState(() => _subs = out);
  }

  void _open(String d) {
    _dir = d;
    _load();
  }

  Future<void> _newFolder() async {
    final name = await askName(context, 'New folder', 'New folder', 'Create');
    if (name == null) return;
    final p = '$_dir/$name';
    try {
      if (FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound) throw 'exists';
      Directory(p).createSync();
      _open(p);
    } catch (_) {
      if (mounted) _snack(context, "Couldn't create the folder");
    }
  }

  @override
  Widget build(BuildContext context) {
    final atRoot = _dir == storageRoot;
    final rel = atRoot ? 'Main storage' : 'main${_dir.substring(storageRoot.length)}';
    return PopScope(
      canPop: atRoot || !_dir.startsWith(storageRoot),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _open(_dir.substring(0, _dir.lastIndexOf('/')));
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Choose a folder'),
              Text(rel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'New folder',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: _newFolder,
            ),
          ],
        ),
        body: _subs.isEmpty
            ? const Center(child: Text('No folders here'))
            : ListView.builder(
                itemCount: _subs.length,
                itemBuilder: (_, i) => ListTile(
                  leading: const Icon(Icons.folder),
                  title: Text(baseName(_subs[i])),
                  onTap: () => _open(_subs[i]),
                ),
              ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, _dir),
                    child: Text(widget.action),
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

// ------------------------------------------------------ details / delete ---

Future<void> _details(BuildContext context, Track t) async {
  final f = File(t.path);
  final st = f.existsSync() ? f.statSync() : null;
  Widget row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 80, child: Text(k, style: const TextStyle(color: Colors.grey))),
            Expanded(child: SelectableText(v)),
          ],
        ),
      );
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Details'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            row('Title', t.title),
            if (t.artist.isNotEmpty) row('Artist', t.artist),
            if (t.album.isNotEmpty) row('Album', t.album),
            if (t.durationMs > 0) row('Length', fmtDuration(t.durationMs)),
            row('Format', extOf(t.path).toUpperCase()),
            if (st != null) row('Size', fmSize(st.size)),
            if (st != null) row('Modified', fmDate(st.modified)),
            row('Path', t.path),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );
}

Future<void> _delete(BuildContext context, Track t) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete song?'),
      content: Text('"${baseName(t.path)}" will go to the Recycle Bin '
          'for ${Trash.keepDays} days. You can restore it from Files ▸ ⋮ ▸ Recycle Bin.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await Trash.moveToTrash(t.path);
    musicLibrary.removePaths([t.path]);
    if (context.mounted) _snack(context, 'Moved to the Recycle Bin');
  } catch (_) {
    if (context.mounted) _snack(context, "Couldn't delete");
  }
}

// ------------------------------------------------- many songs at once ---

/// Deletes several songs to the Recycle Bin, like the single delete does.
Future<void> deleteSongs(BuildContext context, List<Track> tracks) async {
  if (tracks.isEmpty) return;
  final many = tracks.length > 1;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(many ? 'Delete ${tracks.length} songs?' : 'Delete song?'),
      content: Text(many
          ? 'They will go to the Recycle Bin for ${Trash.keepDays} days. '
              'You can restore them from Files ▸ ⋮ ▸ Recycle Bin.'
          : '"${baseName(tracks.first.path)}" will go to the Recycle Bin '
              'for ${Trash.keepDays} days. '
              'You can restore it from Files ▸ ⋮ ▸ Recycle Bin.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final done = <String>[];
  for (final t in tracks) {
    try {
      await Trash.moveToTrash(t.path);
      done.add(t.path);
    } catch (_) {}
  }
  musicLibrary.removePaths(done);
  if (!context.mounted) return;
  _snack(
      context,
      done.length == tracks.length
          ? (many ? '${done.length} songs moved to the Recycle Bin' : 'Moved to the Recycle Bin')
          : "${tracks.length - done.length} song(s) couldn't be deleted");
}

/// Copies or moves several songs into a folder the user picks.
Future<void> copyOrMoveSongs(BuildContext context, List<Track> tracks,
    {required bool move}) async {
  if (tracks.isEmpty) return;
  final from = tracks.first.path.substring(0, tracks.first.path.lastIndexOf('/'));
  final dest = await Navigator.of(context).push<String>(MaterialPageRoute(
    builder: (_) => FolderPickerPage(start: from, action: move ? 'Move here' : 'Copy here'),
  ));
  if (dest == null || !context.mounted) return;
  var done = 0;
  for (final t in tracks) {
    try {
      final to = move ? await moveInto(t.path, dest) : await copyInto(t.path, dest);
      await musicLibrary.refreshFile(to, oldPath: move ? t.path : null);
      done++;
    } catch (_) {}
  }
  if (!context.mounted) return;
  final verb = move ? 'moved' : 'copied';
  _snack(
      context,
      done == tracks.length
          ? '${done == 1 ? '1 song' : '$done songs'} $verb to ${baseName(dest)}'
          : '${tracks.length - done} song(s) not $verb');
}

/// The same Details sheet the ⋮ menu shows.
Future<void> showSongDetails(BuildContext context, Track t) => _details(context, t);
