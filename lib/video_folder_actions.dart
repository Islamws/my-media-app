import 'dart:io';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'editor/editor_home.dart' show clipsFor;
import 'editor/editor_model.dart';
import 'editor/editor_page.dart';
import 'file_ops.dart';
import 'library.dart' show baseName;
import 'song_actions.dart' show FolderPickerPage, askName;
import 'trash.dart';
import 'video_page.dart' show videoLibrary;
import 'video_player_page.dart';

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String _parent(String p) => p.substring(0, p.lastIndexOf('/'));

String niceSize(int b) {
  const k = 1024;
  if (b >= k * k * k) return '${(b / (k * k * k)).toStringAsFixed(2)} GB';
  if (b >= k * k) return '${(b / (k * k)).toStringAsFixed(1)} MB';
  if (b >= k) return '${(b / k).toStringAsFixed(0)} KB';
  return '$b B';
}

/// The videos directly in [dir], sorted by name.
List<String> _videosIn(String dir) {
  final list = [
    for (final f in videoLibrary.files)
      if (_parent(f.path) == dir) f.path,
  ]..sort((a, b) => baseName(a).toLowerCase().compareTo(baseName(b).toLowerCase()));
  return list;
}

/// Options for a video folder (long-press or ⋮). [onChanged] gets the
/// folder's new path after a rename/move, or null after a delete.
Future<void> showVideoFolderActions(BuildContext context, String dir,
    {void Function(String? newPath)? onChanged}) async {
  final videos = _videosIn(dir);
  final sizeF = folderSize(dir);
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
                title: Text(baseName(dir), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: FutureBuilder<(int, int)>(
                  future: sizeF,
                  builder: (_, s) => Text(s.hasData
                      ? '${videos.length} videos • ${niceSize(s.data!.$1)}'
                      : '${videos.length} videos • measuring…'),
                ),
              ),
              const Divider(height: 1),
              item(Icons.play_arrow, 'Play all', 'play'),
              item(Icons.shuffle, 'Shuffle play', 'shuffle'),
              item(Icons.movie_edit, 'Make a video from this folder', 'edit'),
              item(Icons.share_outlined, 'Send / share videos', 'share'),
              item(Icons.drive_file_rename_outline, 'Rename', 'rename'),
              item(Icons.copy, 'Copy → Paste', 'copy'),
              item(Icons.content_cut, 'Cut → Paste', 'move'),
              item(Icons.info_outline, 'Details (size…)', 'info'),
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
    case 'shuffle':
      if (videos.isEmpty) return;
      final list = pick == 'shuffle' ? (videos..shuffle()) : videos;
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => VideoPlayerPage(paths: list, index: 0)));
    case 'edit':
      await _makeVideo(context, dir, videos);
    case 'share':
      if (videos.isEmpty) return;
      await SharePlus.instance.share(ShareParams(files: [for (final p in videos) XFile(p)]));
    case 'rename':
      await _rename(context, dir, onChanged);
    case 'copy':
    case 'move':
      await _copyOrMove(context, dir, move: pick == 'move', onChanged: onChanged);
    case 'info':
      await _details(context, dir, videos.length, sizeF);
    case 'delete':
      await _delete(context, dir, videos.length, onChanged);
  }
}

Future<void> _makeVideo(BuildContext context, String dir, List<String> videos) async {
  if (videos.isEmpty) return;
  showDialog(context: context, barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()));
  final clips = await clipsFor(videos);
  if (!context.mounted) return;
  Navigator.of(context).pop();
  if (clips.isEmpty) return;
  final p = EProject(id: newProjectId(), name: baseName(dir), modified: 0, clips: clips);
  await saveProject(p);
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorPage(project: p)));
}

Future<void> _rename(BuildContext context, String dir, void Function(String?)? onChanged) async {
  final name = await askName(context, 'Rename folder', baseName(dir), 'Rename');
  if (name == null || name == baseName(dir) || !context.mounted) return;
  final bad = checkName(name);
  if (bad != null) {
    _snack(context, bad);
    return;
  }
  try {
    final to = await renameTo(dir, name.trim());
    videoLibrary.folderMoved(dir, to);
    onChanged?.call(to);
    if (context.mounted) _snack(context, 'Renamed');
  } catch (e) {
    if (context.mounted) {
      _snack(context, e is FileSystemException && e.message.contains('exists')
          ? 'A folder with that name already exists'
          : "Couldn't rename");
    }
  }
}

Future<void> _copyOrMove(BuildContext context, String src,
    {required bool move, void Function(String?)? onChanged}) async {
  final dest = await Navigator.of(context).push<String>(MaterialPageRoute(
    builder: (_) => FolderPickerPage(start: _parent(src), action: 'Paste here'),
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
      videoLibrary.folderMoved(src, to);
      onChanged?.call(to);
    } else {
      final to = await copyInto(src, dest);
      await videoLibrary.addFolder(to);
    }
    if (context.mounted) {
      _snack(context, move ? 'Moved to ${baseName(dest)}' : 'Pasted in ${baseName(dest)}');
    }
  } catch (e) {
    if (context.mounted) _snack(context, move ? "Couldn't move" : "Couldn't copy");
  }
}

Future<void> _details(BuildContext context, String dir, int count, Future<(int, int)> sizeF) async {
  DateTime? newest;
  for (final f in videoLibrary.files) {
    if (_parent(f.path) != dir) continue;
    final d = DateTime.fromMillisecondsSinceEpoch(f.modified);
    if (newest == null || d.isAfter(newest)) newest = d;
  }
  String two(int n) => n.toString().padLeft(2, '0');
  Widget row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 92, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: SelectableText(v)),
        ]),
      );
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(baseName(dir)),
      content: FutureBuilder<(int, int)>(
        future: sizeF,
        builder: (_, s) => Column(mainAxisSize: MainAxisSize.min, children: [
          row('Size', s.hasData ? '${niceSize(s.data!.$1)}  (${s.data!.$1} bytes)' : 'Measuring…'),
          row('Videos', '$count'),
          row('All files', s.hasData ? '${s.data!.$2}' : '…'),
          if (newest != null)
            row('Newest',
                '${newest.year}-${two(newest.month)}-${two(newest.day)} ${two(newest.hour)}:${two(newest.minute)}'),
          row('Location', dir),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );
}

Future<void> _delete(BuildContext context, String dir, int count, void Function(String?)? onChanged) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.delete_outline),
      title: const Text('Delete folder?'),
      content: Text('"${baseName(dir)}" and everything in it ($count videos) will go to the '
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
    await Trash.moveToTrash(dir);
    videoLibrary.removeFolder(dir);
    onChanged?.call(null);
    if (context.mounted) _snack(context, 'Moved to the Recycle Bin');
  } catch (_) {
    if (context.mounted) _snack(context, "Couldn't delete");
  }
}
