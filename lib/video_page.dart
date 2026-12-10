import 'dart:io';
import 'package:flutter/material.dart';
import 'app_look.dart';
import 'package:permission_handler/permission_handler.dart';
import 'library.dart' show baseName, titleOf;
import 'media_view.dart';
import 'video_player_page.dart';
import 'editor/editor_home.dart';
import 'video_folder_actions.dart';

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
  const gb = 1024 * 1024 * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
}

class VideoFile {
  final String path;
  final int size;
  final int modified;
  const VideoFile(this.path, this.size, this.modified);
}

class VideoLibrary extends ChangeNotifier {
  List<VideoFile> files = [];
  bool scanning = false;

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    final out = <VideoFile>[];
    await _walk(Directory('/storage/emulated/0'), out);
    files = out;
    scanning = false;
    notifyListeners();
  }

  /// A folder was renamed or moved from [from] to [to].
  void folderMoved(String from, String to) {
    files = [
      for (final f in files)
        if (f.path.startsWith('$from/'))
          VideoFile('$to${f.path.substring(from.length)}', f.size, f.modified)
        else
          f,
    ];
    notifyListeners();
  }

  /// Forgets every video in [dir] and below (after delete).
  void removeFolder(String dir) {
    files = [for (final f in files) if (!f.path.startsWith('$dir/')) f];
    notifyListeners();
  }

  /// Reads the videos in [dir] and below (after a copy).
  Future<void> addFolder(String dir) async {
    final out = <VideoFile>[];
    await _walk(Directory(dir), out);
    removeFolder(dir);
    files = [...files, ...out];
    notifyListeners();
  }

  Future<void> _walk(Directory dir, List<VideoFile> out) async {
    try {
      await for (final e in dir.list(followLinks: false)) {
        final name = baseName(e.path);
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          if (e.path == '/storage/emulated/0/Android') continue;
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant VideoPage old) {
    super.didUpdateWidget(old);
    if (widget.isActive && !old.isActive) _maybeScan();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !granted) _check();
  }

  Future<void> _check() async {
    final ok = await Permission.manageExternalStorage.isGranted;
    if (!mounted) return;
    setState(() => granted = ok);
    _maybeScan();
  }

  void _maybeScan() {
    if (granted &&
        widget.isActive &&
        videoLibrary.files.isEmpty &&
        !videoLibrary.scanning) {
      videoLibrary.scan();
    }
  }

  Future<void> _ask() async {
    await Permission.manageExternalStorage.request();
    _check();
  }

  List<String> _sortedDirs(Map<String, List<VideoFile>> groups) {
    int newest(String d) => groups[d]!.fold(0, (m, f) => f.modified > m ? f.modified : m);
    int byName(String a, String b) => baseName(a).toLowerCase().compareTo(baseName(b).toLowerCase());
    return groups.keys.toList()
      ..sort((a, b) => switch (videoView.order) {
            FolderOrder.name => byName(a, b),
            FolderOrder.count => groups[b]!.length.compareTo(groups[a]!.length),
            FolderOrder.newest => newest(b).compareTo(newest(a)),
          });
  }

  Widget _folders(Map<String, List<VideoFile>> groups) {
    final v = videoView;
    final dirs = _sortedDirs(groups);
    if (dirs.isEmpty) {
      return Center(child: Text(videoLibrary.scanning ? 'Looking for videos...' : 'No videos found'));
    }
    final bottom = 12 + MediaQuery.paddingOf(context).bottom;
    final t = Theme.of(context).textTheme;
    if (v.layout == MediaLayout.grid) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(12, 8, 12, bottom),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: v.gridTile,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.78,
        ),
        itemCount: dirs.length,
        itemBuilder: (context, i) {
          final d = dirs[i];
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _open(d),
            onLongPress: () => showVideoFolderActions(context, d),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) => ShapedIcon(v,
                        width: box.maxWidth, height: box.maxHeight, icon: Icons.folder,
                        color: appLook.folderColorFor(baseName(d))),
                  ),
                ),
                const SizedBox(height: 6),
                Text(baseName(d), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                Text('${groups[d]!.length} videos', style: t.bodySmall),
              ],
            ),
          );
        },
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottom),
      itemCount: dirs.length,
      itemBuilder: (context, i) {
        final d = dirs[i];
        return ListTile(
          leading: ShapedIcon(v,
              width: v.listIcon, height: v.listIcon, icon: Icons.folder,
              color: appLook.folderColorFor(baseName(d))),
          title: Text(baseName(d)),
          subtitle: Text(
            '${groups[d]!.length} videos • $d',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => _open(d),
          onLongPress: () => showVideoFolderActions(context, d),
          trailing: IconButton(
            icon: const Icon(Icons.more_vert),
            tooltip: 'Folder options',
            onPressed: () => showVideoFolderActions(context, d),
          ),
        );
      },
    );
  }

  Widget _files(List<VideoFile> list) {
    final v = videoView;
    final sorted = [...list]..sort((a, b) =>
        baseName(a.path).toLowerCase().compareTo(baseName(b.path).toLowerCase()));
    final paths = [for (final f in sorted) f.path];
    final bottom = 12 + MediaQuery.paddingOf(context).bottom;
    final t = Theme.of(context).textTheme;
    void play(int i) => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => VideoPlayerPage(paths: paths, index: i)),
        );
    void menu(int i) => showModalBottomSheet(
          context: context,
          showDragHandle: true,
          builder: (sheet) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Icon(Icons.play_arrow),
                title: const Text('Play'),
                onTap: () {
                  Navigator.pop(sheet);
                  play(i);
                },
              ),
              ListTile(
                leading: const Icon(Icons.movie_edit),
                title: const Text('Edit in video editor'),
                onTap: () {
                  Navigator.pop(sheet);
                  editVideoNow(context, paths[i]);
                },
              ),
            ]),
          ),
        );
    String ext(VideoFile f) => f.path.substring(f.path.lastIndexOf('.') + 1).toUpperCase();
    if (v.layout == MediaLayout.grid) {
      return GridView.builder(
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
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => play(i),
            onLongPress: () => menu(i),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) => ShapedIcon(v,
                        width: box.maxWidth, height: box.maxHeight, icon: Icons.play_arrow),
                  ),
                ),
                const SizedBox(height: 6),
                Text(titleOf(f.path), maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                Text('${fmtSize(f.size)} • ${ext(f)}', style: t.bodySmall),
              ],
            ),
          );
        },
      );
    }
    final h = v.listIcon;
    final w = v.shape == MediaShape.circle ? h : h * 1.45;
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottom),
      itemCount: sorted.length,
      itemBuilder: (context, i) {
        final f = sorted[i];
        return ListTile(
          leading: ShapedIcon(v, width: w, height: h, icon: Icons.play_arrow),
          title: Text(titleOf(f.path), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${fmtSize(f.size)} • ${ext(f)}'),
          onTap: () => play(i),
          onLongPress: () => menu(i),
        );
      },
    );
  }

  void _open(String? dir) => setState(() => openFolder = dir);

  PreferredSizeWidget _bar(bool inFolder) => AppBar(
        automaticallyImplyLeading: false,
        leading: inFolder
            ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => _open(null))
            : null,
        title: inFolder
            ? PathTitle(top: 'Video/Folders/', main: baseName(openFolder!))
            : PathTitle(top: 'Video  ·  ${videoLibrary.files.length} videos', main: 'Folders'),
        actions: [
          if (inFolder)
            IconButton(
              icon: const Icon(Icons.more_vert),
              tooltip: 'Folder options',
              onPressed: () => showVideoFolderActions(context, openFolder!,
                  onChanged: (to) => setState(() => openFolder = to)),
            ),
          IconButton(
            icon: const Icon(Icons.movie_edit),
            tooltip: 'Video editor',
            onPressed: () => openVideoEditor(context),
          ),
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: 'View & sort',
            onPressed: () => showMediaViewSettings(context, videoView),
          ),
          IconButton(
            icon: const Icon(Icons.palette_outlined),
            tooltip: 'Appearance',
            onPressed: () => openAppearance(context),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Rescan',
            onPressed: videoLibrary.scan,
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (!granted) {
      return Column(children: [
        AppBar(automaticallyImplyLeading: false, title: const Text('Video')),
        Expanded(child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.movie, size: 64),
              const SizedBox(height: 16),
              const Text(
                'To find your videos, allow access to all files.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _ask, child: const Text('Grant access')),
            ],
          ),
        ),
      )),
      ]);
    }

    return ListenableBuilder(
      listenable: Listenable.merge([videoLibrary, videoView]),
      builder: (context, _) {
        videoView.folder = openFolder ?? '';
        final groups = <String, List<VideoFile>>{};
        for (final f in videoLibrary.files) {
          groups.putIfAbsent(_dirOf(f.path), () => []).add(f);
        }
        final inFolder = openFolder != null;
        return PopScope(
          canPop: !inFolder || !widget.isActive,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => openFolder = null);
          },
          child: Column(
            children: [
              _bar(inFolder),
              if (videoLibrary.scanning) const LinearProgressIndicator(),
              Expanded(
                child: inFolder
                    ? _files(groups[openFolder] ?? [])
                    : _folders(groups),
              ),
            ],
          ),
        );
      },
    );
  }
}
