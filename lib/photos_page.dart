import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:exif/exif.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'library.dart' show baseName;
import 'media_view.dart';
import 'trash.dart';

const _photoExts = {
  '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic', '.heif',
};

bool _isPhoto(String path) {
  final i = path.lastIndexOf('.');
  return i != -1 && _photoExts.contains(path.substring(i).toLowerCase());
}

String _dirOf(String path) => path.substring(0, path.lastIndexOf('/'));

String _fmtDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _fmtSize(int b) {
  if (b >= 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '$b B';
}

class PhotoFile {
  final String path;
  final int size;
  final DateTime modified;
  const PhotoFile(this.path, this.size, this.modified);
}

class PhotoFolder {
  final String path;
  final List<PhotoFile> photos; // newest first
  const PhotoFolder(this.path, this.photos);
  DateTime get latest => photos.first.modified;
}

class PhotoLibrary extends ChangeNotifier {
  List<PhotoFolder> folders = []; // folder with the newest photo first
  bool scanning = false;

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    final out = <PhotoFile>[];
    await _walk(Directory('/storage/emulated/0'), out);
    final groups = <String, List<PhotoFile>>{};
    for (final f in out) {
      groups.putIfAbsent(_dirOf(f.path), () => []).add(f);
    }
    folders = [
      for (final e in groups.entries) PhotoFolder(e.key, e.value),
    ];
    _sortAll();
    scanning = false;
    notifyListeners();
  }

  void _sortAll() {
    for (final f in folders) {
      f.photos.sort((a, b) => b.modified.compareTo(a.modified));
    }
    folders.removeWhere((f) => f.photos.isEmpty);
    folders.sort((a, b) => b.latest.compareTo(a.latest));
  }

  /// Forget a photo (after it was moved to the bin).
  void remove(String path) {
    for (final f in folders) {
      f.photos.removeWhere((p) => p.path == path);
    }
    _sortAll();
    notifyListeners();
  }

  /// Add a photo back (after it was restored from the bin).
  Future<void> add(String path) async {
    try {
      final s = await File(path).stat();
      final p = PhotoFile(path, s.size, s.modified);
      final dir = _dirOf(path);
      final f = folders.where((f) => f.path == dir).toList();
      if (f.isEmpty) {
        folders.add(PhotoFolder(dir, [p]));
      } else {
        f.first.photos.add(p);
      }
      _sortAll();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _walk(Directory dir, List<PhotoFile> out) async {
    try {
      await for (final e in dir.list(followLinks: false)) {
        final name = baseName(e.path);
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          if (e.path == '/storage/emulated/0/Android') continue;
          await _walk(e, out);
        } else if (e is File && _isPhoto(e.path)) {
          try {
            final s = await e.stat();
            out.add(PhotoFile(e.path, s.size, s.modified));
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}

final PhotoLibrary photoLibrary = PhotoLibrary();

/// Look of the Photos tab (list/grid, size, shape, order).
final MediaView photoView =
    MediaView('photo_view.json', 'photos', layout: MediaLayout.grid)..order = FolderOrder.newest;

// --------------------------------------------------------------------------
// Shared actions

Future<void> _share(List<String> paths) async {
  if (paths.isEmpty) return;
  await SharePlus.instance.share(
    ShareParams(files: [for (final p in paths) XFile(p)]),
  );
}

/// Asks, then moves [paths] to the bin. Returns how many were moved.
Future<int> _confirmAndTrash(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return 0;
  final many = paths.length > 1;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(many ? 'Delete ${paths.length} photos?' : 'Delete this photo?'),
      content: const Text(
          'It will go to the Recycle Bin. You can restore it from there '
          'for ${Trash.keepDays} days.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete')),
      ],
    ),
  );
  if (ok != true) return 0;
  var moved = 0;
  for (final p in paths) {
    try {
      await Trash.moveToTrash(p);
      photoLibrary.remove(p);
      moved++;
    } catch (_) {}
  }
  if (context.mounted) {
    final failed = paths.length - moved;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(failed == 0
          ? (many ? '$moved photos moved to Recycle Bin' : 'Moved to Recycle Bin')
          : "$failed photo(s) couldn't be deleted"),
    ));
  }
  return moved;
}

/// Small, memory-friendly thumbnail of a photo file.
class _Thumb extends StatelessWidget {
  final String path;
  const _Thumb(this.path);

  @override
  Widget build(BuildContext context) {
    final px = (MediaQuery.of(context).devicePixelRatio * 130).round();
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      cacheWidth: px,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
      errorBuilder: (_, __, ___) => Container(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Icon(Icons.broken_image_outlined),
      ),
    );
  }
}

// --------------------------------------------------------------------------
// Albums and photo grid

class PhotosPage extends StatefulWidget {
  final bool isActive;
  const PhotosPage({super.key, required this.isActive});

  @override
  State<PhotosPage> createState() => _PhotosPageState();
}

class _PhotosPageState extends State<PhotosPage> with WidgetsBindingObserver {
  bool granted = false;
  String? openFolder;
  final Set<String> _selected = {};

  bool get _selecting => _selected.isNotEmpty;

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
  void didUpdateWidget(covariant PhotosPage old) {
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
    if (ok) Trash.load();
    _maybeScan();
  }

  void _maybeScan() {
    if (granted &&
        widget.isActive &&
        photoLibrary.folders.isEmpty &&
        !photoLibrary.scanning) {
      photoLibrary.scan();
    }
  }

  Future<void> _ask() async {
    await Permission.manageExternalStorage.request();
    _check();
  }

  void _openFolder(String? path) => setState(() {
        openFolder = path;
        _selected.clear();
      });

  void _toggle(String path) => setState(() {
        if (!_selected.remove(path)) _selected.add(path);
      });

  Future<void> _deleteSelected() async {
    await _confirmAndTrash(context, _selected.toList());
    if (mounted) setState(() => _selected.clear());
  }

  void _openTrash() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TrashPage()),
    );
  }

  List<PhotoFolder> _sorted(List<PhotoFolder> folders) {
    final list = [...folders];
    switch (photoView.order) {
      case FolderOrder.name:
        list.sort((a, b) => baseName(a.path).toLowerCase().compareTo(baseName(b.path).toLowerCase()));
      case FolderOrder.count:
        list.sort((a, b) => b.photos.length.compareTo(a.photos.length));
      case FolderOrder.newest:
        list.sort((a, b) => b.latest.compareTo(a.latest));
    }
    return list;
  }

  Widget _folderGrid(List<PhotoFolder> all) {
    final v = photoView;
    if (all.isEmpty) {
      return Center(
        child: Text(
            photoLibrary.scanning ? 'Looking for photos...' : 'No photos found'),
      );
    }
    final folders = _sorted(all);
    final bottom = MediaQuery.of(context).padding.bottom;
    final t = Theme.of(context).textTheme;
    if (v.layout == MediaLayout.list) {
      final s = v.listIcon;
      return ListView.builder(
        padding: EdgeInsets.only(bottom: 12 + bottom),
        itemCount: folders.length,
        itemBuilder: (context, i) {
          final f = folders[i];
          return ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(v.radiusFor(s)),
              child: SizedBox.square(dimension: s, child: _Thumb(f.photos.first.path)),
            ),
            title: Text(baseName(f.path), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${f.photos.length} photos • ${f.path}',
                maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => _openFolder(f.path),
          );
        },
      );
    }
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottom),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: v.gridTile,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.82,
      ),
      itemCount: folders.length,
      itemBuilder: (context, i) {
        final f = folders[i];
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openFolder(f.path),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) {
                    final side = box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight;
                    final circle = v.shape == MediaShape.circle;
                    return Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(v.radiusFor(side)),
                        child: SizedBox(
                          // A circle needs a square; other shapes fill the tile.
                          width: circle ? side : box.maxWidth,
                          height: circle ? side : box.maxHeight,
                          child: _Thumb(f.photos.first.path),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 6),
              Text(baseName(f.path), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
              Text('${f.photos.length} photos', style: t.bodySmall),
            ],
          ),
        );
      },
    );
  }

  Widget _photoGrid(PhotoFolder folder) {
    final v = photoView;
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.of(context).padding.bottom;
    final tile = 60 + v.size * 190; // 60..250
    final gap = v.shape == MediaShape.square ? 2.0 : 4.0;
    void open(int i) {
      if (_selecting) {
        _toggle(folder.photos[i].path);
      } else {
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PhotoViewerPage(photos: [...folder.photos], index: i),
        ));
      }
    }

    if (v.layout == MediaLayout.list) {
      final s = v.listIcon;
      return ListView.builder(
        padding: EdgeInsets.only(bottom: 12 + bottom),
        itemCount: folder.photos.length,
        itemBuilder: (context, i) {
          final p = folder.photos[i];
          final sel = _selected.contains(p.path);
          return ListTile(
            selected: sel,
            selectedTileColor: scheme.primary.withValues(alpha: 0.15),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(v.radiusFor(s)),
              child: SizedBox.square(
                  dimension: s, child: Hero(tag: p.path, child: _Thumb(p.path))),
            ),
            title: Text(baseName(p.path), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${_fmtSize(p.size)} • ${_fmtDate(p.modified)}'),
            trailing: _selecting
                ? Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: sel ? scheme.primary : null)
                : null,
            onTap: () => open(i),
            onLongPress: () => _toggle(p.path),
          );
        },
      );
    }
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(gap, gap, gap, gap + bottom),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: tile,
        mainAxisSpacing: gap,
        crossAxisSpacing: gap,
      ),
      itemCount: folder.photos.length,
      itemBuilder: (context, i) {
        final path = folder.photos[i].path;
        final sel = _selected.contains(path);
        return GestureDetector(
          onLongPress: () => _toggle(path),
          onTap: () => open(i),
          child: LayoutBuilder(
            builder: (_, box) => ClipRRect(
              borderRadius: BorderRadius.circular(v.radiusFor(box.maxWidth)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(tag: path, child: _Thumb(path)),
                  if (_selecting)
                    Container(
                      color: sel ? scheme.primary.withValues(alpha: 0.35) : null,
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        sel ? Icons.check_circle : Icons.radio_button_unchecked,
                        color: sel ? scheme.primary : Colors.white,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  PreferredSizeWidget _bar(PhotoFolder? folder) {
    final inFolder = folder != null;
    if (_selecting && inFolder) {
      final all = _selected.length == folder.photos.length;
      return AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(() => _selected.clear()),
        ),
        title: Text('${_selected.length} selected'),
        actions: [
          IconButton(
            icon: Icon(all ? Icons.deselect : Icons.select_all),
            tooltip: all ? 'Select none' : 'Select all',
            onPressed: () => setState(() {
              if (all) {
                _selected.clear();
              } else {
                _selected.addAll(folder.photos.map((p) => p.path));
              }
            }),
          ),
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: 'Share',
            onPressed: () => _share(_selected.toList()),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete',
            onPressed: _deleteSelected,
          ),
        ],
      );
    }
    final total = photoLibrary.folders.fold(0, (n, f) => n + f.photos.length);
    return AppBar(
      automaticallyImplyLeading: false,
      leading: inFolder
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => _openFolder(null),
            )
          : null,
      title: inFolder
          ? PathTitle(top: 'Photos/Albums/', main: baseName(folder.path))
          : PathTitle(top: 'Photos  ·  $total photos', main: 'Albums'),
      actions: [
        IconButton(
          icon: const Icon(Icons.tune),
          tooltip: 'View & sort',
          onPressed: () => showMediaViewSettings(context, photoView),
        ),
        IconButton(
          icon: const Icon(Icons.delete_sweep_outlined),
          tooltip: 'Recycle Bin',
          onPressed: _openTrash,
        ),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Rescan',
          onPressed: photoLibrary.scan,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!granted) {
      return Column(children: [
        AppBar(automaticallyImplyLeading: false, title: const Text('Photos')),
        Expanded(child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.photo_library, size: 64),
              const SizedBox(height: 16),
              const Text(
                'To find your photos, allow access to all files.',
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
      listenable: Listenable.merge([photoLibrary, photoView]),
      builder: (context, _) {
        photoView.folder = openFolder ?? '';
        PhotoFolder? folder;
        for (final f in photoLibrary.folders) {
          if (f.path == openFolder) folder = f;
        }
        // Forget selected photos that are no longer there.
        if (folder != null) {
          final present = folder.photos.map((p) => p.path).toSet();
          _selected.removeWhere((p) => !present.contains(p));
        }
        final inFolder = folder != null;
        return PopScope(
          canPop: !(inFolder || _selecting) || !widget.isActive,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_selecting) {
              setState(() => _selected.clear());
            } else {
              _openFolder(null);
            }
          },
          child: Column(
            children: [
              _bar(folder),
              if (photoLibrary.scanning) const LinearProgressIndicator(),
              Expanded(
                child: inFolder
                    ? _photoGrid(folder)
                    : _folderGrid(photoLibrary.folders),
              ),
            ],
          ),
        );
      },
    );
  }
}

// --------------------------------------------------------------------------
// Full-screen viewer

/// Full-screen viewer: swipe between photos, pinch or double-tap to zoom,
/// tap to show or hide the bars, share, details, delete and slideshow.
class PhotoViewerPage extends StatefulWidget {
  final List<PhotoFile> photos;
  final int index;
  const PhotoViewerPage({super.key, required this.photos, required this.index});

  @override
  State<PhotoViewerPage> createState() => _PhotoViewerPageState();
}

class _PhotoViewerPageState extends State<PhotoViewerPage> {
  late final List<PhotoFile> _photos = widget.photos;
  late PageController _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  bool _showBars = true;
  bool _zoomed = false;
  int _fingers = 0;
  Timer? _slideshow;
  final Map<String, TransformationController> _zoom = {};

  TransformationController _zoomFor(String path) =>
      _zoom.putIfAbsent(path, () => TransformationController());

  @override
  void dispose() {
    _slideshow?.cancel();
    _pages.dispose();
    for (final c in _zoom.values) {
      c.dispose();
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _setBars(bool show) {
    setState(() => _showBars = show);
    SystemChrome.setEnabledSystemUIMode(
        show ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
  }

  void _onTap() {
    if (_slideshow != null) {
      _stopSlideshow();
      return;
    }
    _setBars(!_showBars);
  }

  void _onDoubleTap(String path, TapDownDetails? at, Size size) {
    final c = _zoomFor(path);
    if (c.value.getMaxScaleOnAxis() > 1.01) {
      c.value = Matrix4.identity();
      setState(() => _zoomed = false);
    } else {
      final p = at?.localPosition ?? Offset(size.width / 2, size.height / 2);
      const s = 2.5;
      c.value = Matrix4.identity()
        ..translate(-p.dx * (s - 1), -p.dy * (s - 1))
        ..scale(s);
      setState(() => _zoomed = true);
    }
  }

  void _startSlideshow() {
    _setBars(false);
    _slideshow = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted) return;
      if (_index >= _photos.length - 1) {
        _stopSlideshow();
        return;
      }
      _pages.nextPage(
          duration: const Duration(milliseconds: 400), curve: Curves.easeInOut);
    });
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Slideshow started - tap to stop'),
      duration: Duration(seconds: 2),
    ));
  }

  void _stopSlideshow() {
    _slideshow?.cancel();
    _slideshow = null;
    _setBars(true);
  }

  Future<void> _delete() async {
    final path = _photos[_index].path;
    final moved = await _confirmAndTrash(context, [path]);
    if (moved == 0 || !mounted) return;
    if (_photos.length == 1) {
      Navigator.of(context).pop();
      return;
    }
    // Rebuild the pager without the deleted photo, staying at the same spot.
    final newIndex = _index >= _photos.length - 1 ? _index - 1 : _index;
    final old = _pages;
    setState(() {
      _photos.removeAt(_index);
      _index = newIndex;
      _zoomed = false;
      _pages = PageController(initialPage: newIndex);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _showInfo() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _PhotoDetails(photo: _photos[_index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photos[_index];
    const white = Colors.white;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Count fingers on screen: with two or more, the pager stops
          // swiping so the pinch goes to the zoom instead.
          Listener(
            onPointerDown: (_) => setState(() => _fingers++),
            onPointerUp: (_) =>
                setState(() => _fingers = _fingers > 0 ? _fingers - 1 : 0),
            onPointerCancel: (_) =>
                setState(() => _fingers = _fingers > 0 ? _fingers - 1 : 0),
            child: LayoutBuilder(
              builder: (context, box) => PageView.builder(
                key: ObjectKey(_pages),
                controller: _pages,
                physics: (_zoomed || _fingers >= 2)
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemCount: _photos.length,
                onPageChanged: (i) {
                  _zoom[photo.path]?.value = Matrix4.identity();
                  setState(() {
                    _index = i;
                    _zoomed = false;
                  });
                },
                itemBuilder: (context, i) {
                  TapDownDetails? tapAt;
                  final path = _photos[i].path;
                  final zoom = _zoomFor(path);
                  return GestureDetector(
                    onTap: _onTap,
                    onDoubleTapDown: (d) => tapAt = d,
                    onDoubleTap: () => _onDoubleTap(path, tapAt, box.biggest),
                    child: InteractiveViewer(
                      transformationController: zoom,
                      minScale: 1,
                      maxScale: 6,
                      onInteractionEnd: (_) {
                        final z = zoom.value.getMaxScaleOnAxis() > 1.01;
                        if (z != _zoomed) setState(() => _zoomed = z);
                      },
                      child: SizedBox.expand(
                        child: Hero(
                          tag: path,
                          child: Image.file(
                            File(path),
                            fit: BoxFit.contain,
                            // Decode near screen size to keep memory reasonable.
                            cacheWidth: (box.maxWidth *
                                    MediaQuery.of(context).devicePixelRatio *
                                    2)
                                .round(),
                            errorBuilder: (_, __, ___) => const Center(
                              child: Text("Can't open this photo",
                                  style: TextStyle(color: Colors.white70)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          if (_showBars) ...[
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back, color: white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          baseName(photo.path),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: white, fontSize: 16),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: Text(
                          '${_index + 1} / ${_photos.length}',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _BarButton(
                          icon: Icons.share,
                          label: 'Share',
                          onTap: () => _share([photo.path]),
                        ),
                        _BarButton(
                          icon: Icons.info_outline,
                          label: 'Details',
                          onTap: _showInfo,
                        ),
                        _BarButton(
                          icon: Icons.slideshow,
                          label: 'Slideshow',
                          onTap: _startSlideshow,
                        ),
                        _BarButton(
                          icon: Icons.delete_outline,
                          label: 'Delete',
                          onTap: _delete,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _BarButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------------
// Details sheet

class _PhotoDetails extends StatefulWidget {
  final PhotoFile photo;
  const _PhotoDetails({required this.photo});

  @override
  State<_PhotoDetails> createState() => _PhotoDetailsState();
}

class _PhotoDetailsState extends State<_PhotoDetails> {
  int? _w, _h;
  Map<String, String> _exif = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final path = widget.photo.path;
    try {
      // Read only the image header to get its size, without decoding it.
      final buf = await ui.ImmutableBuffer.fromFilePath(path);
      final desc = await ui.ImageDescriptor.encoded(buf);
      _w = desc.width;
      _h = desc.height;
      desc.dispose();
      buf.dispose();
    } catch (_) {}
    try {
      final tags = await readExifFromBytes(await File(path).readAsBytes());
      String? t(String k) {
        final v = tags[k]?.printable.trim();
        return (v == null || v.isEmpty || v == '0') ? null : v;
      }

      final out = <String, String>{};
      final taken = t('EXIF DateTimeOriginal') ?? t('Image DateTime');
      if (taken != null) {
        // EXIF dates look like "2024:05:01 13:22:10".
        out['Date taken'] = taken.replaceFirstMapped(
            RegExp(r'^(\d{4}):(\d{2}):(\d{2})'), (m) => '${m[1]}-${m[2]}-${m[3]}');
      }
      final camera = [t('Image Make'), t('Image Model')].whereType<String>().join(' ');
      if (camera.isNotEmpty) out['Camera'] = camera;
      final exposure = [
        if (t('EXIF FNumber') != null) 'f/${_ratio(t('EXIF FNumber')!)}',
        if (t('EXIF ExposureTime') != null) '${t('EXIF ExposureTime')}s',
        if (t('EXIF ISOSpeedRatings') != null) 'ISO ${t('EXIF ISOSpeedRatings')}',
        if (t('EXIF FocalLength') != null) '${_ratio(t('EXIF FocalLength')!)}mm',
      ].join('  ·  ');
      if (exposure.isNotEmpty) out['Exposure'] = exposure;
      final flash = t('EXIF Flash');
      if (flash != null) out['Flash'] = flash;
      final lat = _gps(tags['GPS GPSLatitude'], t('GPS GPSLatitudeRef'));
      final lon = _gps(tags['GPS GPSLongitude'], t('GPS GPSLongitudeRef'));
      if (lat != null && lon != null) {
        out['Location'] = '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}';
      }
      _exif = out;
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  /// "28/10" -> "2.8"
  static String _ratio(String s) {
    final parts = s.split('/');
    if (parts.length != 2) return s;
    final a = double.tryParse(parts[0]), b = double.tryParse(parts[1]);
    if (a == null || b == null || b == 0) return s;
    final v = a / b;
    return v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
  }

  static double? _gps(IfdTag? tag, String? ref) {
    if (tag == null) return null;
    try {
      final v = tag.values.toList();
      double r(dynamic x) => x is Ratio ? x.toDouble() : (x as num).toDouble();
      var d = r(v[0]) + r(v[1]) / 60 + r(v[2]) / 3600;
      if (ref == 'S' || ref == 'W') d = -d;
      return d == 0 ? null : d;
    } catch (_) {
      return null;
    }
  }

  Widget _row(String k, String v, {bool copy = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(k, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(child: SelectableText(v)),
          if (copy)
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy, size: 18),
              tooltip: 'Copy',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: v));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Copied')),
                );
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photo;
    final name = baseName(p.path);
    final dot = name.lastIndexOf('.');
    final type = dot > 0 ? name.substring(dot + 1).toUpperCase() : '?';
    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
          children: [
            Text('Details', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            _row('Name', name),
            _row('Path', p.path, copy: true),
            _row('Size', '${_fmtSize(p.size)}  (${p.size} bytes)'),
            if (_w != null && _h != null)
              _row('Resolution',
                  '$_w × $_h  (${(_w! * _h! / 1e6).toStringAsFixed(1)} MP)'),
            _row('Type', type),
            _row('Modified', _fmtDate(p.modified)),
            for (final e in _exif.entries)
              _row(e.key, e.value, copy: e.key == 'Location'),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------------
// Recycle Bin

class TrashPage extends StatefulWidget {
  const TrashPage({super.key});

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  bool _loading = true;
  final Set<TrashEntry> _selected = {};

  @override
  void initState() {
    super.initState();
    Trash.load().then((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _restore(List<TrashEntry> list) async {
    var ok = 0;
    for (final e in list) {
      try {
        final dest = await Trash.restore(e);
        if (_isPhoto(dest)) await photoLibrary.add(dest);
        ok++;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _selected.clear());
    _snack(ok == list.length
        ? (ok == 1 ? 'Restored' : '$ok items restored')
        : "${list.length - ok} item(s) couldn't be restored");
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _deleteForever(List<TrashEntry> list) async {
    final many = list.length > 1;
    if (!await _confirm(
        many ? 'Delete ${list.length} items forever?' : 'Delete forever?',
        "This can't be undone.",
        'Delete')) {
      return;
    }
    for (final e in list) {
      await Trash.deleteForever(e);
    }
    if (!mounted) return;
    setState(() => _selected.clear());
    _snack(many ? '${list.length} items deleted' : 'Deleted');
  }

  Future<void> _empty() async {
    if (Trash.entries.isEmpty) return;
    if (!await _confirm('Empty Recycle Bin?',
        'All ${Trash.entries.length} items will be deleted forever.', 'Empty')) {
      return;
    }
    await Trash.empty();
    if (mounted) setState(() => _selected.clear());
  }

  void _openItem(TrashEntry e) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.5),
                child: _isPhoto(e.originalPath)
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(File(e.trashPath),
                            fit: BoxFit.contain,
                            cacheWidth: 1200,
                            errorBuilder: (_, __, ___) => const Icon(
                                Icons.broken_image_outlined,
                                size: 64)),
                      )
                    : Icon(
                        FileSystemEntity.isDirectorySync(e.trashPath)
                            ? Icons.folder
                            : Icons.insert_drive_file,
                        size: 72),
              ),
              const SizedBox(height: 12),
              Text(baseName(e.originalPath),
                  style: Theme.of(ctx).textTheme.titleMedium),
              Text('From: ${_dirOf(e.originalPath)}',
                  style: Theme.of(ctx).textTheme.bodySmall),
              Text('Deleted ${_fmtDate(e.deletedAt)} · ${e.daysLeft} days left',
                  style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.delete_forever),
                      label: const Text('Delete forever'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _deleteForever([e]);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.restore),
                      label: const Text('Restore'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _restore([e]);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = Trash.entries;
    final selecting = _selected.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: selecting
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _selected.clear()),
              )
            : null,
        title: Text(selecting ? '${_selected.length} selected' : 'Recycle Bin'),
        actions: selecting
            ? [
                IconButton(
                  icon: const Icon(Icons.restore),
                  tooltip: 'Restore',
                  onPressed: () => _restore(_selected.toList()),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_forever),
                  tooltip: 'Delete forever',
                  onPressed: () => _deleteForever(_selected.toList()),
                ),
              ]
            : [
                if (items.isNotEmpty)
                  TextButton(onPressed: _empty, child: const Text('Empty')),
              ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.delete_outline, size: 64),
                      SizedBox(height: 12),
                      Text('Recycle Bin is empty'),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'Deleted files are kept here for ${Trash.keepDays} days. '
                        'Tap an item to restore it, or long-press to select several.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.all(2),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 130,
                          mainAxisSpacing: 2,
                          crossAxisSpacing: 2,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final e = items[i];
                          final sel = _selected.contains(e);
                          void toggle() => setState(() {
                                if (!_selected.remove(e)) _selected.add(e);
                              });
                          return GestureDetector(
                            onLongPress: toggle,
                            onTap: selecting ? toggle : () => _openItem(e),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (_isPhoto(e.originalPath))
                                  _Thumb(e.trashPath)
                                else
                                  _FileThumb(e),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    color: Colors.black54,
                                    padding: const EdgeInsets.symmetric(vertical: 2),
                                    child: Text(
                                      '${e.daysLeft} days',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 11),
                                    ),
                                  ),
                                ),
                                if (selecting)
                                  Container(
                                    color: sel
                                        ? scheme.primary.withValues(alpha: 0.35)
                                        : null,
                                    alignment: Alignment.topRight,
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(
                                      sel
                                          ? Icons.check_circle
                                          : Icons.radio_button_unchecked,
                                      color: sel ? scheme.primary : Colors.white,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }
}

/// Recycle Bin tile for anything that isn't a photo: icon plus name.
class _FileThumb extends StatelessWidget {
  final TrashEntry entry;
  const _FileThumb(this.entry);

  @override
  Widget build(BuildContext context) {
    final dir = FileSystemEntity.isDirectorySync(entry.trashPath);
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(dir ? Icons.folder : Icons.insert_drive_file,
              size: 40, color: dir ? const Color(0xFFFFC857) : null),
          const SizedBox(height: 4),
          Text(baseName(entry.originalPath),
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}
