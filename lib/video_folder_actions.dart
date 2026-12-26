import 'dart:io';
import 'open_elsewhere.dart';
import 'video_tools_page.dart';
import 'file_clipboard.dart';
import 'nav_bar.dart';
import 'package:flutter/material.dart';
import 'share_sheet.dart';
import 'editor/editor_home.dart' show clipsFor, editVideoNow;
import 'editor/editor_native.dart' show MediaInfo, mediaInfo, mediaScan;
import 'editor/editor_model.dart';
import 'editor/editor_page.dart';
import 'file_ops.dart';
import 'library.dart' show baseName;
import 'song_actions.dart' show FolderPickerPage, askName;
import 'delete_flow.dart';
import 'favourites.dart';
import 'favourites_page.dart';
import 'video_page.dart' show videoLibrary;
import 'video_player_page.dart';
import 'video_watch_store.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr(text))));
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
  final pick = await showGlassSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      Widget item(IconData icon, String label, String value, {Color? color}) => ListTile(
            leading: Icon(icon, color: color),
            title: Text(tr(label), style: color == null ? null : TextStyle(color: color)),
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
      await shareFiles(videos);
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
    builder: (_) => FolderPickerPage(start: _parent(src), action: tr('Paste here')),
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
          SizedBox(width: 92, child: Text(tr(k), style: const TextStyle(fontWeight: FontWeight.w600))),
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
          row(tr('Size'), s.hasData ? '${niceSize(s.data!.$1)}  (${s.data!.$1} bytes)' : 'Measuring…'),
          row(tr('Videos'), '$count'),
          row(tr('All files'), s.hasData ? '${s.data!.$2}' : '…'),
          if (newest != null)
            row(tr('Newest'),
                '${newest.year}-${two(newest.month)}-${two(newest.day)} ${two(newest.hour)}:${two(newest.minute)}'),
          row(tr('Location'), dir),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('OK')))],
    ),
  );
}

Future<void> _delete(BuildContext context, String dir, int count, void Function(String?)? onChanged) async {
  await binPaths(
    context,
    [dir],
    afterDelete: (_) {
      videoLibrary.removeFolder(dir);
      onChanged?.call(null);
    },
  );
}

// ------------------------------------------------------------ files ---

/// The single action sheet used by row menus and selection mode.
Future<void> showVideoActions(BuildContext context, List<String> paths, {
  required int bytes,
  VoidCallback? onSelect,
  VoidCallback? onSelectAll,
  VoidCallback? onClearSelection,
  VoidCallback? onFinished,
  bool allSelected = false,
  VoidCallback? onPlayFeed,
}) async {
  if (paths.isEmpty) return;
  final path = paths.length == 1 ? paths.single : null;

  // The five things he does most, in the app's own floating bar, with More
  // for the rest. A long press on a video never reaches this: it opens the
  // peek card, and the feed is the first row under More.
  const barKeys = ['move', 'copy', 'share', 'delete', 'edit', 'more'];
  final barPick = await showGlassSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              const Icon(Icons.movie_outlined, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    path == null ? '${paths.length} selected' : baseName(path),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              Text(niceSize(bytes), style: Theme.of(ctx).textTheme.bodySmall),
            ]),
          ),
          const SizedBox(height: 12),
          FloatingActionPill(
            items: const [
              NavItem(Icons.content_cut, Icons.content_cut, 'Cut'),
              NavItem(Icons.copy, Icons.copy, 'Copy'),
              NavItem(Icons.share_outlined, Icons.share_outlined, 'Share'),
              NavItem(Icons.delete_outline, Icons.delete_outline, 'Delete'),
              NavItem(Icons.movie_edit, Icons.movie_edit, 'Edit'),
              NavItem(Icons.more_horiz, Icons.more_horiz, 'More'),
            ],
            onTap: (i) => Navigator.pop(ctx, barKeys[i]),
          ),
        ]),
      ),
    ),
  );
  if (barPick == null || !context.mounted) return;
  if (barPick != 'more') {
    await _runVideoAction(context, barPick, paths, path,
        bytes: bytes, onSelect: onSelect, onSelectAll: onSelectAll,
        onClearSelection: onClearSelection, onFinished: onFinished,
        allSelected: allSelected);
    return;
  }

  final actions = <(IconData, String, String)>[
    if (path != null && onPlayFeed != null)
      (Icons.play_circle_outline, 'Play as a feed', 'feed'),
    if (path != null) (Icons.handyman_outlined, 'Video tools', 'tools'),
    // The editor now lives inside Video tools, as one of its tiles.
    if (path == null) (Icons.movie_edit, 'Make a video', 'make'),
    if (path != null) (Icons.open_in_new, 'Open with another app', 'open'),
    if (onSelect != null) (Icons.check_circle_outline, 'Select', 'select'),
    if (path != null) (Icons.drive_file_rename_outline, 'Rename', 'rename'),
    (Icons.info_outline, 'Details', 'info'),
    if (onSelectAll != null) (Icons.select_all, 'Select all', 'all'),
    if (onClearSelection != null) (Icons.deselect, 'Clear selection', 'none'),
    (
      favourites.has(path ?? paths.first) ? Icons.star : Icons.star_border,
      favourites.has(path ?? paths.first)
          ? 'Remove from favourites'
          : 'Add to favourites',
      'star'
    ),
  ];
  final pick = await showGlassSheet<String>(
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
                  Text(tr(label), textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
                ]),
              )),
            ]);
          }),
        ),
      ],
    ))),
  );
  if (pick == null || !context.mounted) return;
  if (pick == 'feed') {
    onPlayFeed?.call();
    return;
  }
  await _runVideoAction(context, pick, paths, path,
      bytes: bytes, onSelect: onSelect, onSelectAll: onSelectAll,
      onClearSelection: onClearSelection, onFinished: onFinished,
      allSelected: allSelected);
}

/// Does one thing from either sheet: the floating bar or the More list.
Future<void> _runVideoAction(BuildContext context, String pick,
    List<String> paths, String? path, {
  required int bytes,
  VoidCallback? onSelect,
  VoidCallback? onSelectAll,
  VoidCallback? onClearSelection,
  VoidCallback? onFinished,
  bool allSelected = false,
}) async {
  switch (pick) {
    case 'edit':
      await editVideoNow(context, path!);
    case 'tools':
      await showVideoTools(context, path!);
    case 'make':
      await makeVideoFrom(context, paths);
    case 'share':
      await shareVideos(paths);
    case 'open':
      await openAnyFile(path!);
    case 'select':
      onSelect?.call();
    case 'rename':
      if (await renameVideo(context, path!)) onFinished?.call();
    case 'copy':
    case 'move':
      // One clipboard for the whole app: pick the videos up here, then put
      // them down with Paste or by dropping them on a folder.
      clipFiles(paths, cut: pick == 'move');
      _snack(context,
          '${paths.length} ${paths.length == 1 ? 'video' : 'videos'} ready to ${pick == 'move' ? 'move' : 'copy'}');
      onFinished?.call();
    case 'info':
      await videoDetails(context, paths);
    case 'all':
      onSelectAll?.call();
    case 'none':
      onClearSelection?.call();
    case 'star':
      await favourites.load();
      final first = paths.first;
      final starred = favourites.has(first);
      if (paths.length == 1) {
        await toggleFavourite(context, first, kind: FavKind.video);
      } else {
        for (final p in paths) {
          if (favourites.has(p) != starred) continue;
          await favourites.toggle(p, kind: FavKind.video);
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
                content: Text(starred
                    ? 'Removed ${paths.length} from favourites'
                    : 'Added ${paths.length} to favourites')));
        }
      }
    case 'delete':
      if (await deleteVideos(context, paths)) onFinished?.call();
  }
}

Future<void> shareVideos(List<String> paths) async {
  if (paths.isEmpty) return;
  await shareFiles(paths);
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

Future<bool> deleteVideos(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return false;
  // No question: the videos go to the Recycle Bin and the message offers
  // Undo.
  final moved = await binPaths(
    context,
    paths,
    afterDelete: (p) => videoLibrary.removeFiles([p]),
  );
  return moved > 0;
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
          SizedBox(width: 92, child: Text(tr(k), style: const TextStyle(fontWeight: FontWeight.w600))),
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
        row(tr('Size'), '${niceSize(total)}  ($total bytes)'),
        if (one)
          FutureBuilder<MediaInfo>(
            future: infoF,
            builder: (_, s) {
              final i = s.data;
              if (i == null) return row(tr('Length'), '…');
              return Column(children: [
                row(tr('Length'), fmtMs(i.durationMs)),
                if (i.width > 0) row(tr('Resolution'), '${i.width} × ${i.height}'),
              ]);
            },
          ),
        if (one && date != null)
          row(tr('Modified'), '${date.year}-${two(date.month)}-${two(date.day)} ${two(date.hour)}:${two(date.minute)}'),
        if (one) row(tr('Location'), paths.first),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('OK')))],
    ),
  );
}

/// Opens the editor with [paths] as clips.
Future<void> makeVideoFrom(BuildContext context, List<String> paths) =>
    _makeVideo(context, paths.isEmpty ? '' : _parent(paths.first), paths);
