import 'activity_profile.dart';
import 'dart:async';
import 'dart:io';
import 'tab_home.dart';
import 'storage_roots.dart';
import 'package:flutter/material.dart';
import 'app_look.dart';
import 'package:permission_handler/permission_handler.dart';
import 'library.dart' show baseName, titleOf;
import 'media_index.dart';
import 'media_view.dart';
import 'video_player_page.dart';
import 'folder_highlight.dart';
import 'video_watch_store.dart';
import 'editor/editor_home.dart';
import 'editor/editor_native.dart' show videoPoster, Poster;
import 'editor/editor_model.dart' show fmtMs;
import 'diagnostics.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'video_extras.dart' show videoLink;
import 'resume_store.dart' show DebugLog;
import 'global_search_page.dart';
import 'delete_flow.dart';
import 'drag_select.dart';
import 'peek.dart';
import 'share_sheet.dart';
import 'video_feed_page.dart';
import 'video_folder_actions.dart';
import 'file_clipboard.dart';
import 'sort_order.dart';
import 'sort_sheet.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

const _videoExts = {
  '.mp4', '.mkv', '.avi', '.mov', '.webm', '.3gp',
  '.flv', '.ts', '.m4v', '.wmv', '.mpg', '.mpeg',
};

bool _isVideo(String path) {
  final i = path.lastIndexOf('.');
  return i != -1 && _videoExts.contains(path.substring(i).toLowerCase());
}

String _dirOf(String path) => path.substring(0, path.lastIndexOf('/'));

String fmtSize(int bytes) {
  const mb = 1024 * 1024;
  const gb = 1024 * mb;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= 10 * mb) return '${(bytes / mb).toStringAsFixed(0)} MB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}

class VideoFile {
  final String path;
  final int size;
  final int modified;
  const VideoFile(this.path, this.size, this.modified);
  VideoVersion get version => (path: path, size: size, modified: modified);
}

class VideoLibrary extends ChangeNotifier {
  List<VideoFile> files = [];
  bool scanning = false;
  bool hasScanned = false;
  bool fromIndex = false; // what is on screen came from the saved index

  static const _indexName = 'videos';

  /// Opens on the saved index, then catches up in the background, so the tab
  /// does not wait for a walk of the whole of storage before showing anything.
  Future<void> open() async {
    if (hasScanned || scanning) return;
    final entries = await MediaIndex.load(_indexName);
    if (entries.isNotEmpty) {
      applyIndex(entries);
      notifyListeners();
    }
    unawaited(scan());
  }

  /// Builds the list from saved entries alone, touching no file.
  void applyIndex(Map<String, IndexEntry> entries) {
    files = [
      for (final e in entries.entries)
        VideoFile(e.key, e.value.size, e.value.modified)
    ];
    hasScanned = true;
    fromIndex = true;
  }

  Map<String, IndexEntry> indexEntries() => {
        for (final f in files) f.path: IndexEntry(f.size, f.modified)
      };

  void _indexSoon() => MediaIndex.saveSoon(_indexName, indexEntries);

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    await videoWatch.load();
    final out = <VideoFile>[];
    for (final root in await findStorageRoots()) {
      await _walk(Directory(root), out);
    }
    files = out;
    videoWatch.discover(out.map((f) => f.version), full: true);
    hasScanned = true;
    fromIndex = false;
    scanning = false;
    notifyListeners();
    await MediaIndex.flush(_indexName, indexEntries());
  }

  /// A folder was renamed or moved from [from] to [to].
  void folderMoved(String from, String to) {
    _relocate((f) => f.path.startsWith('$from/') ? '$to${f.path.substring(from.length)}' : null);
  }

  /// A video was renamed or moved.
  void fileMoved(String from, String to) => _relocate((f) => f.path == from ? to : null);

  void _relocate(String? Function(VideoFile) target) {
    final changed = <(VideoVersion, VideoVersion)>[];
    files = files.map((f) {
      final to = target(f);
      if (to == null) return f;
      final next = VideoFile(to, f.size, f.modified);
      changed.add((f.version, next.version));
      return next;
    }).toList();
    videoWatch.relocated(changed);
    notifyListeners();
    _indexSoon();
  }

  /// Forgets these videos (after delete).
  void removeFiles(Iterable<String> paths) {
    final gone = paths.toSet();
    files = [for (final f in files) if (!gone.contains(f.path)) f];
    videoWatch.forget(gone);
    notifyListeners();
    _indexSoon();
  }

  /// Adds these videos (after a copy).
  Future<void> addFiles(Iterable<String> paths) async {
    await addIndexed(paths);
  }

  Future<void> addIndexed(Iterable<String> paths) async {
    final fresh = <VideoFile>[];
    for (final path in paths.toSet()) {
      if (!_isVideo(path)) continue;
      try {
        final stat = await File(path).stat();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          fresh.add(VideoFile(path, stat.size, stat.modified.millisecondsSinceEpoch));
        }
      } on FileSystemException { /* The file can disappear after indexing. */ }
    }
    if (fresh.isEmpty) return;
    await videoWatch.load();
    final byPath = {for (final f in files) f.path: f};
    final changed = <VideoFile>[];
    for (final f in fresh) {
      final previous = byPath[f.path];
      if (previous?.modified == f.modified && previous?.size == f.size) continue;
      byPath[f.path] = f;
      changed.add(f);
    }
    if (changed.isEmpty) return;
    files = byPath.values.toList();
    videoWatch.discover(changed.map((f) => f.version));
    notifyListeners();
    _indexSoon();
  }

  /// Forgets every video in [dir] and below (after delete).
  void removeFolder(String dir) {
    removeFiles([for (final f in files) if (f.path.startsWith('$dir/')) f.path]);
  }

  /// Reads the videos in [dir] and below (after a copy).
  Future<void> addFolder(String dir) async {
    final out = <VideoFile>[];
    await _walk(Directory(dir), out);
    await videoWatch.load();
    files = [for (final f in files) if (!f.path.startsWith('$dir/')) f, ...out];
    videoWatch.discover(out.map((f) => f.version));
    notifyListeners();
  }

  Future<void> _walk(Directory dir, List<VideoFile> out) async {
    try {
      await for (final e in dir.list(followLinks: false)) {
        final name = baseName(e.path);
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          if (isAppDataDir(e.path)) continue;
          await _walk(e, out);
        } else if (e is File && _isVideo(e.path)) {
          try {
            final s = await e.stat();
            out.add(VideoFile(e.path, s.size, s.modified.millisecondsSinceEpoch));
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}

final VideoLibrary videoLibrary = VideoLibrary();

/// Look of the Video tab (list/grid, size, shape, order).
final MediaView videoView = MediaView('video_view.json', 'videos', layout: MediaLayout.list);

class VideoPage extends StatefulWidget {
  final bool isActive;
  const VideoPage({super.key, required this.isActive});

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> with WidgetsBindingObserver {
  bool granted = false;
  String? openFolder;

  SortOrder _sort = defaultSort;

  Future<void> _pickSort() async {
    final picked = await showSortSheet(context, current: _sort);
    if (picked == null || !mounted) return;
    setState(() => _sort = picked);
    SortPrefs.set('videos', picked);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SortPrefs.load().then((_) {
      if (mounted) setState(() => _sort = SortPrefs.of('videos'));
    });
    _check();
    _home = tabHome.listen('video', () {
      if (openFolder != null || _sel.isNotEmpty) _open(null);
    });
  }

  late final VoidCallback _home;

  @override
  void dispose() {
    tabHome.removeListener(_home);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant VideoPage old) {
    super.didUpdateWidget(old);
    if (widget.isActive && !old.isActive) _maybeScan();
    // Leaving the tab ends selection mode: it must not be waiting for him.
    if (!widget.isActive && old.isActive && (_selecting || _sel.isNotEmpty)) {
      setState(_leaveSelection);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!granted) {
      _check();
    } else if (widget.isActive) {
      setState(() {});
    }
  }

  Future<void> _check() async {
    final ok = await Permission.manageExternalStorage.isGranted;
    if (!mounted) return;
    setState(() => granted = ok);
    _maybeScan();
  }

  void _maybeScan() {
    if (granted && widget.isActive) videoLibrary.open();
  }

  Future<void> _ask() async {
    await Permission.manageExternalStorage.request();
    _check();
  }

  List<String> _sortedDirs(Map<String, List<VideoFile>> groups) {
    int newest(String d) => groups[d]!.fold(0, (m, f) => f.modified > m ? f.modified : m);
    int byName(String a, String b) => naturalCompare(baseName(a), baseName(b));
    return groups.keys.toList()
      ..sort((a, b) => switch (videoView.order) {
            FolderOrder.name => byName(a, b),
            FolderOrder.count => groups[b]!.length.compareTo(groups[a]!.length),
            FolderOrder.newest => newest(b).compareTo(newest(a)),
          });
  }

  Widget _folderIcon(String dir, double width, double height, bool hasNew) {
    // A folder is drawn as a folder, in its own colour. It is not given a
    // brand icon guessed from its name: that made several folders look
    // special at once, which is exactly what confused him.
    final icon = ShapedIcon(videoView,
        width: width,
        height: height,
        icon: Icons.folder,
        color: appLook.folderColorFor(baseName(dir)));
    if (!hasNew) return icon;
    return Stack(children: [
      icon,
      Positioned(top: 4, right: 4, child: Semantics(label: tr('Contains new videos'),
        child: Container(width: 11, height: 11, decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFFFFB74D),
          border: Border.all(color: const Color(0xFF24180B), width: 1.5),
        )),
      )),
    ]);
  }

  void _resumeLast(List<VideoFile> list, VideoFile file) {
    final ms = videoWatch.resumePosition(file.version);
    if (ms != null) _playFile(_sortedVideos(list), file.path, resumeAtMs: ms);
  }

  /// Plays a video straight from a web address (mp4, m3u8 and the like).
  Future<void> _openLink() async {
    final field = TextEditingController();
    String? error;
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) {
          void go() {
            final u = videoLink(field.text);
            if (u == null) {
              setInner(() => error = tr('That is not a web address.'));
              return;
            }
            Navigator.pop(ctx, u);
          }

          return AlertDialog(
            title: Text(tr('Play from a link')),
            content: TextField(
              controller: field,
              autofocus: true,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => go(),
              decoration: InputDecoration(
                hintText: 'https://…/video.mp4',
                errorText: error,
                suffixIcon: IconButton(
                  icon: const Icon(Icons.content_paste_rounded),
                  tooltip: tr('Paste'),
                  onPressed: () async {
                    final clip = await Clipboard.getData(Clipboard.kTextPlain);
                    final text = clip?.text?.trim();
                    if (text != null && text.isNotEmpty) field.text = text;
                  },
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
              FilledButton(onPressed: go, child: Text(tr('Play'))),
            ],
          );
        },
      ),
    );
    field.dispose();
    if (url == null || !mounted) return;
    DebugLog.add('video link opened: ${Uri.parse(url).host}');
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => VideoPlayerPage(paths: [url], index: 0)));
  }

  void _playFile(List<VideoFile> sorted, String path, {int? resumeAtMs}) {
    final index = sorted.indexWhere((f) => f.path == path);
    if (index < 0) return;
    // This is the play action: the folder it came from becomes the marked one.
    videoWatch.playedFrom(path);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => VideoPlayerPage(
      paths: [for (final f in sorted) f.path], index: index,
      watchVersions: [for (final f in sorted) f.version], resumeAtMs: resumeAtMs,
    )));
  }

  /// A tap on a video opens it with nothing around it, and a swipe there
  /// moves through the rest of this list, so browsing does not mean going back
  /// to the grid for every clip. A tap on the playing video opens the player.
  void _openFeed(List<VideoFile> sorted, int index) {
    if (sorted.isEmpty || index < 0 || index >= sorted.length) return;
    videoWatch.playedFrom(sorted[index].path);
    final v = videoView;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => VideoFeedPage(
        paths: [for (final f in sorted) f.path],
        index: index,
        watchVersions: [for (final f in sorted) f.version],
        cover: (_, i) => LayoutBuilder(
          builder: (_, box) => VideoCover(v,
              file: sorted[i], width: box.maxWidth, height: box.maxHeight),
        ),
      ),
    ));
  }

  /// Lengths for "longest first", filled from the poster cache the tiles
  /// already use, and filled in the background so a big folder never blocks.
  final Map<String, int> _lengths = {};

  void _loadLengths(List<VideoFile> list) {
    for (final f in list) {
      if (_lengths.containsKey(f.path)) continue;
      videoPoster(f.path).then((p) {
        if (!mounted) return;
        _lengths[f.path] = p.durationMs;
        if (_sort == SortOrder.longest) setState(() {});
      }).catchError((_) {});
    }
  }

  List<VideoFile> _sortedVideos(List<VideoFile> list) {
    _loadLengths(list);
    int byName(VideoFile a, VideoFile b) =>
        naturalCompare(baseName(a.path), baseName(b.path));
    final out = [...list]..sort((a, b) {
        switch (_sort) {
          case SortOrder.nameNatural:
            return byName(a, b);
          case SortOrder.newest:
            return b.modified.compareTo(a.modified);
          case SortOrder.oldest:
            return a.modified.compareTo(b.modified);
          case SortOrder.largest:
            return b.size.compareTo(a.size);
          case SortOrder.smallest:
            return a.size.compareTo(b.size);
          case SortOrder.longest:
            final la = _lengths[a.path] ?? -1;
            final lb = _lengths[b.path] ?? -1;
            if (la != lb) return lb.compareTo(la);
            return byName(a, b);
          case SortOrder.type:
            return byName(a, b);
        }
      });
    return out;
  }

  Widget _folders(Map<String, List<VideoFile>> groups) {
    final v = videoView;
    final dirs = _sortedDirs(groups);
    if (dirs.isEmpty) {
      return Center(child: Text(videoLibrary.scanning ? 'Looking for videos...' : 'No videos found'));
    }
    final bottom = 12 + MediaQuery.paddingOf(context).bottom;
    final t = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    // Exactly one folder is marked: the one he played from last. A folder
    // that merely holds something he started once is not marked any more.
    Color? folderColor(String dir) => folderHighlightColor(
        folder: dir, lastPlayed: videoWatch.lastFolder, accent: accent);
    if (v.layout == MediaLayout.grid) {
      final last = videoWatch.lastPath;
      final resume = last == null ? null : groups[_dirOf(last)]?.where((f) =>
          f.path == last && videoWatch.resumePosition(f.version) != null).firstOrNull;
      final grid = GridView.builder(
        padding: EdgeInsets.fromLTRB(12, 8, 12, bottom + (resume == null ? 0 : 72)),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: v.gridTile,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.78,
        ),
        itemCount: dirs.length,
        itemBuilder: (context, i) {
          final d = dirs[i];
          final tile = InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _open(d),
            onLongPress: () => showVideoFolderActions(context, d),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) => _folderIcon(d, box.maxWidth, box.maxHeight,
                        groups[d]!.any((f) => videoWatch.isNew(f.version))),
                  ),
                ),
                const SizedBox(height: 6),
                Text(folderLabel(d), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: t.titleSmall?.copyWith(color: folderColor(d))),
                Text(tr('${groups[d]!.length} videos'), style: t.bodySmall),
              ],
            ),
          );
          return tile;
        },
      );
      if (resume == null) return grid;
      return Stack(fit: StackFit.expand, children: [
        grid,
        Positioned(right: 16, bottom: bottom, child: FloatingActionButton(
          heroTag: null,
          tooltip: 'Resume ${titleOf(resume.path)}',
          onPressed: () => _resumeLast(groups[_dirOf(resume.path)]!, resume),
          child: const Icon(Icons.play_arrow),
        )),
      ]);
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottom),
      itemCount: dirs.length,
      itemBuilder: (context, i) {
        final d = dirs[i];
        return ListTile(
          leading: _folderIcon(d, v.listIcon, v.listIcon,
              groups[d]!.any((f) => videoWatch.isNew(f.version))),
          title: Text(folderLabel(d), style: TextStyle(color: folderColor(d))),
          subtitle: Text(
            tr('${groups[d]!.length} videos • $d'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => _open(d),
          onLongPress: () => showVideoFolderActions(context, d),
          trailing: IconButton(
            icon: const Icon(Icons.more_vert),
            tooltip: tr('Folder options'),
            onPressed: () => showVideoFolderActions(context, d),
          ),
        );
      },
    );
  }

  /// Videos picked with a long-press (empty = not selecting).
  final Set<String> _sel = {};

  /// The file grid's own scroller, so a drag near an edge can scroll it.
  final ScrollController _gridScroll = ScrollController();

  /// Selection mode on with nothing ticked yet, so the Select button can start
  /// it without a long press.
  bool _selecting = false;
  List<VideoFile> _shown = [];

  void _toggle(String p) => setState(() {
        _selecting = true;
        _sel.contains(p) ? _sel.remove(p) : _sel.add(p);
      });

  Widget _tick(bool on) => Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? Theme.of(context).colorScheme.primary : Colors.black45,
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: on ? Icon(Icons.check, size: 16, color: Theme.of(context).colorScheme.onPrimary) : null,
      );

  Widget _files(List<VideoFile> list) {
    final v = videoView;
    final sorted = _sortedVideos(list);
    final paths = [for (final f in sorted) f.path];
    _shown = sorted;
    final known = paths.toSet();
    _sel.removeWhere((p) => !known.contains(p));
    final selecting = _selecting || _sel.isNotEmpty;
    final bottom = 12 + MediaQuery.paddingOf(context).bottom;
    final t = Theme.of(context).textTheme;
    // A tap plays the video in the full player, and a long press shows the same
    // peek card a photo gets. The feed is the first row under More.
    void tap(int i) => selecting ? _toggle(paths[i]) : _playFile(sorted, paths[i]);
    // A long press shows the same card a photo gets, and the feed is a row in
    // its More sheet, so neither one is lost.
    void longPress(int i) {
      if (_sel.isNotEmpty) {
        _toggle(paths[i]);
        return;
      }
      _peekVideo(sorted[i]);
    }
    void menu(int i) => _openVideoActions([sorted[i]]);
    String ext(VideoFile f) => f.path.substring(f.path.lastIndexOf('.') + 1).toUpperCase();
    final scheme = Theme.of(context).colorScheme;
    if (v.layout == MediaLayout.grid) {
      return DragSelectArea(
        controller: _gridScroll,
        enabled: selecting,
        onEnter: _toggle,
        child: GridView.builder(
        controller: _gridScroll,
        padding: EdgeInsets.fromLTRB(12, 8, 12, bottom),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: v.gridTile,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.85,
        ),
        itemCount: sorted.length,
        itemBuilder: (context, i) {
          final f = sorted[i];
          final on = _sel.contains(f.path);
          // A hold is the peek card until selection is on; from then it is
          // the drag, and everything it passes over is ticked.
          final tile = DragSelectItem(
            id: f.path,
            child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => tap(i),
            onLongPress: selecting ? null : () => longPress(i),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(children: [
                    Positioned.fill(
                      child: LayoutBuilder(
                        builder: (_, box) => VideoCover(v, file: f,
                            width: box.maxWidth, height: box.maxHeight),
                      ),
                    ),
                    if (selecting) Positioned(top: 6, right: 6, child: _tick(on)),
                    if (!selecting)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: IconButton(
                          icon: const Icon(Icons.more_vert, shadows: [Shadow(blurRadius: 4)]),
                          tooltip: tr('More'),
                          onPressed: () => menu(i),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 6),
                Text(titleOf(f.path), maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: t.bodyMedium?.copyWith(color: on ? scheme.primary : null)),
                Text('${fmtSize(f.size)} • ${ext(f)}', style: t.bodySmall),
              ],
            ),
          ),
          );
          return tile;
        },
        ),
      );
    }
    final h = v.listIcon;
    final w = v.shape == MediaShape.circle ? h : h * 1.45;
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottom),
      itemCount: sorted.length,
      itemBuilder: (context, i) {
        final f = sorted[i];
        final on = _sel.contains(f.path);
        return ListTile(
          selected: on,
          selectedTileColor: scheme.primary.withValues(alpha: 0.12),
          leading: Stack(clipBehavior: Clip.none, children: [
            VideoCover(v, file: f, width: w, height: h),
            if (selecting) Positioned(right: -4, bottom: -4, child: _tick(on)),
          ]),
          title: Text(titleOf(f.path), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${fmtSize(f.size)} • ${ext(f)}'),
          onTap: () => tap(i),
          onLongPress: () => longPress(i),
          trailing: selecting
              ? null
              : IconButton(
                  icon: const Icon(Icons.more_vert),
                  tooltip: tr('More'),
                  onPressed: () => menu(i),
                ),
        );
      },
    );
  }

  List<VideoFile> get _picked => [for (final f in _shown) if (_sel.contains(f.path)) f];

  /// Ends selection mode and drops every tick. Called wherever he leaves the
  /// folder, so it never follows him into the next one.
  void _leaveSelection() {
    _selecting = false;
    _sel.clear();
  }

  void _clearSelection() {
    if (mounted) setState(_leaveSelection);
  }

  /// A quick look at one video with the actions under it, without leaving
  /// the list. The same card a photo gets, with the same five.
  void _peekVideo(VideoFile f) {
    showMediaPeek(context,
        path: f.path,
        title: titleOf(f.path),
        subtitle: niceSize(f.size),
        video: true,
        actions: [
          PeekAction(Icons.fullscreen, 'Open',
              () => _playFile(_shown, f.path)),
          PeekAction(Icons.share_outlined, 'Share', () => shareFiles([f.path])),
          PeekAction(Icons.drive_file_rename_outline, 'Rename', () async {
            if (await renameVideo(context, f.path)) {
              videoLibrary.scan();
            }
          }),
          PeekAction(Icons.delete_outline, 'Delete', () {
            binPaths(context, [f.path],
                afterDelete: (_) => videoLibrary.removeFiles([f.path]));
          }, danger: true),
        ],
        onMore: () async => _openVideoActions([f]));
  }

  void _openVideoActions(List<VideoFile> files) {
    if (files.isEmpty) return;
    final scope = List<VideoFile>.of(_shown);
    showVideoActions(context, [for (final f in files) f.path],
      bytes: files.fold(0, (n, f) => n + f.size),
      onSelect: () => setState(() => _sel.addAll([for (final f in files) f.path])),
      allSelected: _sel.length == scope.length,
      onSelectAll: () => setState(() => _sel.addAll(scope.map((f) => f.path))),
      onClearSelection: _sel.isEmpty ? null : _clearSelection,
      onFinished: _clearSelection,
      // One video at a time: the feed opens on it and swipes through the list
      // as it is shown now.
      onPlayFeed: files.length == 1
          ? () {
              final i = _shown.indexWhere((f) => f.path == files.single.path);
              if (i >= 0) _openFeed(_shown, i);
            }
          : null,
    );
  }

  /// Top bar while videos are selected.
  PreferredSizeWidget _selectBar() {
    final picked = _picked;
    final bytes = picked.fold(0, (int n, f) => n + f.size);
    return AppBar(
      automaticallyImplyLeading: false,
      leading: IconButton(icon: const Icon(Icons.close), tooltip: tr('Cancel'), onPressed: _clearSelection),
      title: PathTitle(top: niceSize(bytes), main: '${picked.length} selected'),
      actions: [
        const ReportAction(),
        IconButton(
          icon: const Icon(Icons.more_horiz),
          tooltip: tr('Actions'),
          onPressed: picked.isEmpty ? null : () => _openVideoActions(picked),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(message))));
  }

  /// Pastes the shared clipboard into [dest] and tells the video library what
  /// moved, so a clip that left a folder stops showing there.
  Future<void> _pasteVideos(String dest) async {
    final clip = fileClipboard.value;
    if (clip == null) return;
    final report = await pasteClipboardInto(context, dest);
    if (!mounted) return;
    for (final pair in report.pairs) {
      if (clip.cut) {
        videoLibrary.fileMoved(pair.key, pair.value);
      } else {
        await videoLibrary.addFiles([pair.value]);
      }
    }
    await videoLibrary.scan();
    if (!mounted) return;
    if (report.pasted.isEmpty) {
      _snack(report.notes.isEmpty ? 'Nothing was pasted' : report.notes.first);
      return;
    }
    final verb = clip.cut ? 'moved' : 'copied';
    _snack(report.ok
        ? '${report.pasted.length} $verb to ${baseName(dest)}'
        : '${report.pasted.length} $verb, ${report.notes.length} skipped');
  }

  void _open(String? dir) {
    if (dir != null && dir != openFolder) activityProfile.record('Video folder', baseName(dir), opened: true);
    setState(() { openFolder = dir; _leaveSelection(); });
  }

  String _folderSummary() {
    var n = 0, bytes = 0;
    for (final f in videoLibrary.files) {
      if (_dirOf(f.path) == openFolder) {
        n++;
        bytes += f.size;
      }
    }
    return '$n videos · ${niceSize(bytes)}';
  }

  PreferredSizeWidget _bar(bool inFolder) => AppBar(
        automaticallyImplyLeading: false,
        leading: inFolder
            ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => _open(null))
            : null,
        title: inFolder
            ? PathTitle(top: _folderSummary(), main: folderLabel(openFolder!))
            : PathTitle(top: 'Video  ·  ${videoLibrary.files.length} videos', main: 'Folders'),
        actions: [
          const ReportAction(),
          if (inFolder)
            IconButton(
              icon: Icon(_selecting ? Icons.check_box : Icons.check_box_outlined),
              tooltip: _selecting ? 'Stop selecting' : 'Select',
              onPressed: () => setState(() {
                if (_selecting) {
                  _selecting = false;
                  _leaveSelection();
                } else {
                  _selecting = true;
                }
              }),
            ),
          GlassMenuButton<String>(
            tooltip: tr('More'),
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              switch (v) {
                case 'search':
                  openGlobalSearch(context, folder: inFolder ? openFolder : null);
                case 'folder':
                  showVideoFolderActions(context, openFolder!,
                      onChanged: (to) => setState(() => openFolder = to));
                case 'editor':
                  openVideoEditor(context);
                case 'sort':
                  _pickSort();
                case 'view':
                  showMediaViewSettings(context, videoView);
                case 'look':
                  openAppearance(context);
                case 'rescan':
                  videoLibrary.scan();
                case 'link':
                  _openLink();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: 'search',
                  child: ListTile(
                      leading: Icon(Icons.search), title: Text(tr('Search')))),
              PopupMenuItem(
                  value: 'link',
                  child: ListTile(
                      leading: const Icon(Icons.link_rounded),
                      title: Text(tr('Play from a link')))),
              PopupMenuItem(
                  value: 'editor',
                  child: ListTile(
                      leading: Icon(Icons.movie_edit), title: Text(tr('Editor')))),
              PopupMenuItem(
                  value: 'look',
                  child: ListTile(
                      leading: Icon(Icons.palette_outlined),
                      title: Text(tr('Appearance')))),
              PopupMenuItem(
                  value: 'view',
                  child: ListTile(leading: Icon(Icons.tune), title: Text(tr('View')))),
              PopupMenuItem(
                  value: 'rescan',
                  child: ListTile(
                      leading: Icon(Icons.refresh), title: Text(tr('Rescan')))),
              // The folder's own actions stay, at the end, and only inside one.
              if (inFolder)
                PopupMenuItem(
                    value: 'folder',
                    child: ListTile(
                        leading: Icon(Icons.folder_outlined),
                        title: Text(tr('Folder')))),
            ],
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (!granted) {
      return Column(children: [
        AppBar(
            automaticallyImplyLeading: false,
            title: Text(tr('Video')),
            actions: const [ReportAction()]),
        Expanded(child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.movie, size: 64),
              const SizedBox(height: 16),
              Text(tr('To find your videos, allow access to all files.'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _ask, child: Text(tr('Grant access'))),
            ],
          ),
        ),
      )),
      ]);
    }

    return ListenableBuilder(
      listenable: Listenable.merge([videoLibrary, videoView, videoWatch]),
      builder: (context, _) {
        videoView.folder = openFolder ?? '';
        final groups = <String, List<VideoFile>>{};
        for (final f in videoLibrary.files) {
          groups.putIfAbsent(_dirOf(f.path), () => []).add(f);
        }
        final inFolder = openFolder != null;
        return PopScope(
          canPop: (!inFolder && _sel.isEmpty) || !widget.isActive,
          onPopInvokedWithResult: (didPop, _) {
            // Back first ends selecting, then leaves the folder.
            if (!didPop) _sel.isNotEmpty ? setState(_sel.clear) : _open(null);
          },
          child: Column(
            children: [
              inFolder && (_selecting || _sel.isNotEmpty) ? _selectBar() : _bar(inFolder),
              if (videoLibrary.scanning) const LinearProgressIndicator(),
              Expanded(
                child: inFolder
                    ? _files(groups[openFolder] ?? [])
                    : _folders(groups),
              ),
              ClipboardBar(
                destination: openFolder,
                onPaste: () async {
                  final dest = openFolder;
                  if (dest == null) {
                    _snack(tr('Open a folder first, then Paste'));
                    return;
                  }
                  await _pasteVideos(dest);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}


/// A video's own picture (a frame from it) with its length in the corner.
class VideoCover extends StatelessWidget {
  final MediaView v;
  final VideoFile file;
  final double width;
  final double height;
  const VideoCover(this.v, {super.key, required this.file, required this.width, required this.height});

  @override
  Widget build(BuildContext context) {
    final side = width < height ? width : height;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final round = v.shape == MediaShape.circle;
    final watched = videoWatch.watchedPercent(file.version);
    final isNew = videoWatch.isNew(file.version);
    return FutureBuilder<Poster>(
      future: videoPoster(file.path),
      builder: (context, s) {
        final p = s.data;
        return ClipRRect(
          borderRadius: BorderRadius.circular(v.radiusFor(side)),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(fit: StackFit.expand, children: [
              if (p == null || p.image.isEmpty)
                ShapedIcon(v, width: width, height: height, icon: Icons.play_arrow)
              else Image.file(File(p.image), fit: BoxFit.cover, gaplessPlayback: true,
                  cacheWidth: (width * dpr).round().clamp(64, 600),
                  errorBuilder: (_, __, ___) =>
                      ShapedIcon(v, width: width, height: height, icon: Icons.play_arrow)),
              if (isNew)
                Positioned(top: round ? height * 0.13 : 4, left: round ? 0 : 4,
                  right: round ? 0 : null, child: Align(alignment: round ? Alignment.center : Alignment.centerLeft,
                  child: Semantics(label: tr('New video'),
                  excludeSemantics: true, child: DecoratedBox(
                    decoration: BoxDecoration(color: const Color(0xFF79471E),
                      borderRadius: BorderRadius.circular(4)),
                    child: Padding(padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      child: Text(tr('NEW'), style: TextStyle(color: Colors.white,
                        fontSize: 9, fontWeight: FontWeight.w800))),
                  ),
                ))),
              if (watched != null)
                Positioned(left: round ? width * 0.20 : 0, right: round ? width * 0.20 : 0,
                  bottom: round ? height * 0.14 : 0, child: Semantics(
                  label: watched == 0 ? 'Opened' : '$watched% watched',
                  child: LinearProgressIndicator(minHeight: 4,
                    borderRadius: BorderRadius.zero,
                    value: watched.clamp(8, 100) / 100,
                    color: const Color(0xFFCBC4FF), backgroundColor: const Color(0x60000000)),
                )),
              if (p != null && p.durationMs > 0 && v.shape != MediaShape.circle)
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(4)),
                    child: Text(fmtMs(p.durationMs),
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ),
            ]),
          ),
        );
      },
    );
  }
}
