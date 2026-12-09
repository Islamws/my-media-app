import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'library.dart' show baseName;

const _photoExts = {
  '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic', '.heif',
};

bool _isPhoto(String path) {
  final i = path.lastIndexOf('.');
  return i != -1 && _photoExts.contains(path.substring(i).toLowerCase());
}

String _dirOf(String path) => path.substring(0, path.lastIndexOf('/'));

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
      for (final e in groups.entries)
        PhotoFolder(e.key, e.value..sort((a, b) => b.modified.compareTo(a.modified))),
    ]..sort((a, b) => b.latest.compareTo(a.latest));
    scanning = false;
    notifyListeners();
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

class PhotosPage extends StatefulWidget {
  final bool isActive;
  const PhotosPage({super.key, required this.isActive});

  @override
  State<PhotosPage> createState() => _PhotosPageState();
}

class _PhotosPageState extends State<PhotosPage> with WidgetsBindingObserver {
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

  Widget _folderGrid(List<PhotoFolder> folders) {
    if (folders.isEmpty) {
      return Center(
        child: Text(photoLibrary.scanning ? 'Looking for photos...' : 'No photos found'),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.82,
      ),
      itemCount: folders.length,
      itemBuilder: (context, i) {
        final f = folders[i];
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => openFolder = f.path),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.expand(child: _Thumb(f.photos.first.path)),
                ),
              ),
              const SizedBox(height: 6),
              Text(baseName(f.path),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall),
              Text('${f.photos.length} photos',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        );
      },
    );
  }

  Widget _photoGrid(PhotoFolder folder) {
    return GridView.builder(
      padding: const EdgeInsets.all(2),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 130,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      ),
      itemCount: folder.photos.length,
      itemBuilder: (context, i) => GestureDetector(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PhotoViewerPage(photos: folder.photos, index: i),
        )),
        child: Hero(
          tag: folder.photos[i].path,
          child: _Thumb(folder.photos[i].path),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!granted) {
      return Center(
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
      );
    }

    return ListenableBuilder(
      listenable: photoLibrary,
      builder: (context, _) {
        PhotoFolder? folder;
        for (final f in photoLibrary.folders) {
          if (f.path == openFolder) folder = f;
        }
        final inFolder = folder != null;
        return PopScope(
          canPop: !inFolder || !widget.isActive,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => openFolder = null);
          },
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
                child: Row(
                  children: [
                    if (inFolder)
                      IconButton(
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => setState(() => openFolder = null),
                      ),
                    Expanded(
                      child: Text(
                        inFolder ? baseName(folder.path) : 'Albums',
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: 'Rescan',
                      onPressed: photoLibrary.scan,
                    ),
                  ],
                ),
              ),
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

/// Full-screen viewer: swipe between photos, pinch or double-tap to zoom,
/// tap to show or hide the bars.
class PhotoViewerPage extends StatefulWidget {
  final List<PhotoFile> photos;
  final int index;
  const PhotoViewerPage({super.key, required this.photos, required this.index});

  @override
  State<PhotoViewerPage> createState() => _PhotoViewerPageState();
}

class _PhotoViewerPageState extends State<PhotoViewerPage> {
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  bool _showBars = true;
  bool _zoomed = false;
  final Map<int, TransformationController> _zoom = {};

  TransformationController _zoomFor(int i) =>
      _zoom.putIfAbsent(i, () => TransformationController());

  @override
  void dispose() {
    _pages.dispose();
    for (final c in _zoom.values) {
      c.dispose();
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _toggleBars() {
    setState(() => _showBars = !_showBars);
    SystemChrome.setEnabledSystemUIMode(
        _showBars ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
  }

  void _onDoubleTap(int i, TapDownDetails? at, Size size) {
    final c = _zoomFor(i);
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

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _fmtSize(int b) => b >= 1024 * 1024
      ? '${(b / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(b / 1024).toStringAsFixed(0)} KB';

  void _showInfo() {
    final p = widget.photos[_index];
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(baseName(p.path), style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              Text('Date: ${_fmtDate(p.modified)}'),
              Text('Size: ${_fmtSize(p.size)}'),
              Text('Folder: ${_dirOf(p.path)}'),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photos[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          LayoutBuilder(
            builder: (context, box) => PageView.builder(
              controller: _pages,
              // While zoomed in, dragging pans the photo instead of paging.
              physics: _zoomed
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              itemCount: widget.photos.length,
              onPageChanged: (i) {
                _zoom[_index]?.value = Matrix4.identity();
                setState(() {
                  _index = i;
                  _zoomed = false;
                });
              },
              itemBuilder: (context, i) {
                TapDownDetails? tapAt;
                final path = widget.photos[i].path;
                return GestureDetector(
                  onTap: _toggleBars,
                  onDoubleTapDown: (d) => tapAt = d,
                  onDoubleTap: () => _onDoubleTap(i, tapAt, box.biggest),
                  child: InteractiveViewer(
                    transformationController: _zoomFor(i),
                    minScale: 1,
                    maxScale: 6,
                    onInteractionEnd: (_) {
                      final z = _zoomFor(i).value.getMaxScaleOnAxis() > 1.01;
                      if (z != _zoomed) setState(() => _zoomed = z);
                    },
                    child: SizedBox.expand(
                      child: Hero(
                        tag: path,
                        child: Image.file(
                          File(path),
                          fit: BoxFit.contain,
                          // Decode at screen size to keep memory reasonable.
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
          if (_showBars)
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
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          baseName(photo.path),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 16),
                        ),
                      ),
                      Text(
                        '${_index + 1} / ${widget.photos.length}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                      IconButton(
                        icon: const Icon(Icons.info_outline, color: Colors.white),
                        onPressed: _showInfo,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
