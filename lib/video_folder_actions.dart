import 'dart:io';
import 'video_tools_page.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_filex/open_filex.dart';
import 'editor/editor_home.dart' show clipsFor, editVideoNow;
import 'editor/editor_native.dart' show MediaInfo, mediaInfo, mediaScan;
import 'editor/editor_model.dart';
import 'editor/editor_page.dart';
import 'file_ops.dart';
import 'library.dart' show baseName;
import 'song_actions.dart' show FolderPickerPage, askName;
import 'trash.dart';
import 'video_page.dart' show videoLibrary;
import 'video_player_page.dart';
import 'video_watch_store.dart';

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
  final versions = {for (final f in videoLibrary.files) if (_parent(f.path) == dir) f.path: f.version};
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
              if (versions.values.any(videoWatch.isNew))
                item(Icons.done_all, 'Clear NEW in this folder', 'clear-new'),
              item(Icons.share_outlined, 'Share', 'share'),
              item(Icons.drive_file_rename_outline, 'Rename', 'rename'),
              item(Icons.copy, 'Copy', 'copy'),
              item(Icons.content_cut, 'Cut', 'move'),
              item(Icons.info_outline, 'Details', 'info'),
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
      if (videos.isEmpty) return;
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => VideoPlayerPage(paths: videos, index: 0,
            watchVersions: [for (final path in videos) versions[path]!])));
    case 'clear-new':
      videoWatch.clearNew([for (final f in videoLibrary.files) if (_parent(f.path) == dir) f.version]);
      _snack(context, 'Cleared NEW badges in this folder');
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

// ------------------------------------------------------------ files ---

/// The single action sheet used by row menus and selection mode.
Future<void> showVideoActions(BuildContext context, List<String> paths, {
  required int bytes,
  VoidCallback? onPlay,
  VoidCallback? onSelectAll,
  VoidCallback? onClearSelection,
  VoidCallback? onFinished,
  bool allSelected = false,
}) async {
  if (paths.isEmpty) return;
  final path = paths.length == 1 ? paths.single : null;
  final actions = <(IconData, String, String)>[
    if (path != null && onPlay != null) (Icons.play_arrow, 'Play', 'play'),
    if (path != null) (Icons.handyman_outlined, 'Video tools', 'tools'),
    if (path != null) (Icons.movie_edit, 'Edit in video editor', 'edit')
    else (Icons.movie_edit, 'Make a video', 'make'),
    if (path != null) (Icons.open_in_new, 'Open with another app', 'open'),
    (Icons.share_outlined, 'Share', 'share'),
    (Icons.copy, 'Copy', 'copy'),
    (Icons.content_cut, 'Cut', 'move'),
    if (path != null) (Icons.drive_file_rename_outline, 'Rename', 'rename'),
    (Icons.info_outline, 'Details', 'info'),
    if (onSelectAll != null) (Icons.select_all, 'Select all', 'all'),
    if (onClearSelection != null) (Icons.deselect, 'Clear selection', 'none'),
    (Icons.delete_outline, 'Delete', 'delete'),
  ];
  final pick = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(top: false, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.movie_outlined),
          title: Text(path == null ? '${paths.length} selected' : baseName(path),
              maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(niceSize(bytes)),
        ),
        const Divider(height: 1),
        Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: LayoutBuilder(builder: (ctx, box) {
            final cols = MediaQuery.textScalerOf(ctx).scale(13) > 17 || box.maxWidth < 300 ? 2 : 3;
            final width = box.maxWidth / cols;
            final theme = Theme.of(ctx);
            return Wrap(children: [for (final (icon, label, key) in actions)
              SizedBox(width: width, child: TextButton(
                onPressed: key == 'all' && allSelected ? null : () => Navigator.pop(ctx, key),
                style: TextButton.styleFrom(minimumSize: const Size(0, 72),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  foregroundColor: key == 'delete' ? theme.colorScheme.error : theme.colorScheme.onSurface),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 22), const SizedBox(height: 4),
                  Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
                ]),
              )),
            ]);
          }),
        ),
      ],
    ))),
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case 'play':
      onPlay?.call();
    case 'tools':
      await showVideoTools(context, path!);
    case 'edit':
      await editVideoNow(context, path!);
    case 'make':
      await makeVideoFrom(context, paths);
    case 'share':
      await shareVideos(paths);
    case 'open':
      await OpenFilex.open(path!);
    case 'rename':
      if (await renameVideo(context, path!)) onFinished?.call();
    case 'copy':
    case 'move':
      if (await copyOrMoveVideos(context, paths, move: pick == 'move')) onFinished?.call();
    case 'info':
      await videoDetails(context, paths);
    case 'all':
      onSelectAll?.call();
    case 'none':
      onClearSelection?.call();
    case 'delete':
      if (await deleteVideos(context, paths)) onFinished?.call();
  }
}

Future<void> shareVideos(List<String> paths) async {
  if (paths.isEmpty) return;
  await SharePlus.instance.share(ShareParams(files: [for (final p in paths) XFile(p)]));
}

Future<bool> renameVideo(BuildContext context, String path) async {
  final name = baseName(path);
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  final typed = await askName(context, 'Rename video', stem, 'Rename');
  if (typed == null || !context.mounted) return false;
  final bad = checkName(typed);
  if (bad != null) {
    _snack(context, bad);
    return false;
  }
  final newName = '${typed.trim()}$ext';
  if (newName == name) return false;
  try {
    final to = await renameTo(path, newName);
    videoLibrary.fileMoved(path, to);
    await mediaScan(to);
    if (context.mounted) _snack(context, 'Renamed');
    return true;
  } catch (e) {
    if (context.mounted) {
      _snack(context, e is FileSystemException && e.message.contains('exists')
          ? 'A file with that name already exists'
          : "Couldn't rename");
    }
    return false;
  }
}

/// Copy or cut [paths], then paste them into a folder the user picks.
Future<bool> copyOrMoveVideos(BuildContext context, List<String> paths, {required bool move}) async {
  if (paths.isEmpty) return false;
  final from = _parent(paths.first);
  final dest = await Navigator.of(context).push<String>(MaterialPageRoute(
    builder: (_) => FolderPickerPage(start: from, action: 'Paste here'),
  ));
  if (dest == null || !context.mounted) return false;
  if (move && paths.every((p) => _parent(p) == dest)) {
    _snack(context, "They're already in this folder");
    return false;
  }
  final n = paths.length;
  _snack(context, move ? 'Moving $n…' : 'Copying $n…');
  var done = 0;
  final added = <String>[];
  for (final p in paths) {
    try {
      if (move) {
        final to = await moveInto(p, dest);
        videoLibrary.fileMoved(p, to);
        added.add(to);
      } else {
        added.add(await copyInto(p, dest));
      }
      done++;
    } catch (_) {}
  }
  if (!move) await videoLibrary.addFiles(added);
  for (final p in added) {
    await mediaScan(p);
  }
  if (context.mounted) {
    final verb = move ? 'Moved' : 'Pasted';
    _snack(context, done == n
        ? '$verb ${n == 1 ? '' : '$n videos '}in ${baseName(dest)}'
        : '$verb $done of $n (some failed)');
  }
  return done > 0;
}

Future<bool> deleteVideos(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return false;
  final n = paths.length;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.delete_outline),
      title: Text(n == 1 ? 'Delete video?' : 'Delete $n videos?'),
      content: Text('${n == 1 ? '"${baseName(paths.first)}"' : 'They'} will go to the Recycle Bin for '
          '${Trash.keepDays} days. You can restore from Files ▸ ⋮ ▸ Recycle Bin.'),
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
  if (ok != true || !context.mounted) return false;
  final gone = <String>[];
  for (final p in paths) {
    try {
      await Trash.moveToTrash(p);
      gone.add(p);
    } catch (_) {}
  }
  videoLibrary.removeFiles(gone);
  if (context.mounted) {
    _snack(context, gone.length == n ? 'Moved to the Recycle Bin' : 'Deleted ${gone.length} of $n');
  }
  return gone.isNotEmpty;
}

/// Size (and for one video: length, resolution, date, place).
Future<void> videoDetails(BuildContext context, List<String> paths) async {
  var total = 0;
  DateTime? date;
  for (final p in paths) {
    try {
      final st = File(p).statSync();
      total += st.size;
      date = st.modified;
    } catch (_) {}
  }
  final one = paths.length == 1;
  final infoF = one ? mediaInfo(paths.first) : null;
  String two(int n) => n.toString().padLeft(2, '0');
  Widget row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 92, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: SelectableText(v)),
        ]),
      );
  if (!context.mounted) return;
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(one ? baseName(paths.first) : '${paths.length} videos',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        row('Size', '${niceSize(total)}  ($total bytes)'),
        if (one)
          FutureBuilder<MediaInfo>(
            future: infoF,
            builder: (_, s) {
              final i = s.data;
              if (i == null) return row('Length', '…');
              return Column(children: [
                row('Length', fmtMs(i.durationMs)),
                if (i.width > 0) row('Resolution', '${i.width} × ${i.height}'),
              ]);
            },
          ),
        if (one && date != null)
          row('Modified', '${date.year}-${two(date.month)}-${two(date.day)} ${two(date.hour)}:${two(date.minute)}'),
        if (one) row('Location', paths.first),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );
}

/// Opens the editor with [paths] as clips.
Future<void> makeVideoFrom(BuildContext context, List<String> paths) =>
    _makeVideo(context, paths.isEmpty ? '' : _parent(paths.first), paths);
