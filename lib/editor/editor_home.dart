import '../diagnostics.dart';
import '../photo_display.dart';
import 'package:flutter/material.dart';
import '../library.dart' show baseName, titleOf;
import '../photos_page.dart' show photoLibrary;
import '../video_page.dart' show videoLibrary;
import 'editor_model.dart';
import 'editor_native.dart';
import 'editor_page.dart';
import '../glass_sheet.dart';

void openVideoEditor(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => const EditorHomePage()));

/// Opens a new project with [path] in it right away.
Future<void> editVideoNow(BuildContext context, String path) async {
  final clips = await clipsFor([path]);
  if (!context.mounted || clips.isEmpty) return;
  final p = EProject(
      id: newProjectId(), name: titleOf(path), modified: 0, clips: clips);
  await saveProject(p);
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorPage(project: p)));
}

const _photoExts = {'.jpg', '.jpeg', '.png', '.webp', '.heic', '.bmp', '.gif'};

bool isPhotoPath(String p) {
  final i = p.lastIndexOf('.');
  return i != -1 && _photoExts.contains(p.substring(i).toLowerCase());
}

/// Turns picked files into clips (reads each one's length and size).
Future<List<EClip>> clipsFor(List<String> paths) async {
  final out = <EClip>[];
  for (final p in paths) {
    if (isPhotoPath(p)) {
      final (w, h) = await imageSize(p);
      out.add(EClip(path: p, image: true, srcDurMs: 3000, startMs: 0, endMs: 3000,
          width: w, height: h, hasAudio: false));
    } else {
      final i = await mediaInfo(p);
      if (i.durationMs <= 0) continue;
      out.add(EClip(path: p, image: false, srcDurMs: i.durationMs, startMs: 0,
          endMs: i.durationMs, width: i.width, height: i.height, hasAudio: i.hasAudio));
    }
  }
  return out;
}

class EditorHomePage extends StatefulWidget {
  const EditorHomePage({super.key});

  @override
  State<EditorHomePage> createState() => _EditorHomePageState();
}

class _EditorHomePageState extends State<EditorHomePage> {
  List<EProject>? _projects;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await loadProjects();
    if (mounted) setState(() => _projects = p);
  }

  Future<void> _new() async {
    final picked = await pickEditorMedia(context);
    if (picked == null || picked.isEmpty || !mounted) return;
    final clips = await _withSpinner(clipsFor(picked));
    if (!mounted || clips.isEmpty) return;
    final p = EProject(
        id: newProjectId(), name: 'Project ${(_projects?.length ?? 0) + 1}', modified: 0, clips: clips);
    await saveProject(p);
    await _open(p);
  }

  Future<T> _withSpinner<T>(Future<T> job) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      return await job;
    } finally {
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _open(EProject p) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorPage(project: p)));
    _load();
  }

  Future<void> _menu(EProject p) async {
    final a = await showGlassSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Rename'),
              onTap: () => Navigator.pop(context, 'rename')),
          ListTile(leading: const Icon(Icons.copy_outlined), title: const Text('Duplicate'),
              onTap: () => Navigator.pop(context, 'dup')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete'),
              onTap: () => Navigator.pop(context, 'del')),
        ]),
      ),
    );
    if (!mounted) return;
    if (a == 'rename') {
      final c = TextEditingController(text: p.name);
      final n = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Rename project'),
          content: TextField(controller: c, autofocus: true),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('Save')),
          ],
        ),
      );
      if (n != null && n.isNotEmpty) {
        p.name = n;
        await saveProject(p);
      }
    } else if (a == 'dup') {
      final c = EProject.fromJson(p.toJson())
        ..id = newProjectId()
        ..name = '${p.name} copy';
      await saveProject(c);
    } else if (a == 'del') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Delete "${p.name}"?'),
          content: const Text('Only the project is deleted. Your videos and photos stay.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
          ],
        ),
      );
      if (ok == true) await deleteProject(p);
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = _projects;
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: const Text('Video editor')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _new,
            child: Ink(
              height: 132,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  colors: [scheme.primary, const Color(0xFF00BFA5)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_circle, size: 44, color: Colors.white),
                  SizedBox(width: 14),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('New project',
                          style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                      Text('Pick videos and photos',
                          style: TextStyle(color: Colors.white70, fontSize: 14)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text('Drafts', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (list == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Your projects will show here, so you can come back and keep editing.',
                  textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
            )
          else
            for (final p in list)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _open(p),
                  onLongPress: () => _menu(p),
                  child: Row(children: [
                    SizedBox(
                      width: 96,
                      height: 72,
                      child: p.clips.isEmpty
                          ? const Icon(Icons.movie_outlined)
                          : ClipThumb(clip: p.clips.first),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 2),
                        Text('${fmtMs(p.durationMs)} • ${p.clips.length} clips • ${_ago(p.modified)}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                    IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(p)),
                  ]),
                ),
              ),
        ],
      ),
    );
  }

  String _ago(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }
}

/// A clip's picture: the photo itself, or a frame of the video.
class ClipThumb extends StatelessWidget {
  final EClip clip;
  const ClipThumb({super.key, required this.clip});

  @override
  Widget build(BuildContext context) {
    if (clip.image) {
      return SmartPhoto(clip.path, fit: BoxFit.cover, cacheWidth: 256,
          onError: const Icon(Icons.image_outlined));
    }
    return VideoThumb(path: clip.path);
  }
}

class VideoThumb extends StatelessWidget {
  final String path;
  const VideoThumb({super.key, required this.path});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Poster>(
      future: videoPoster(path),
      builder: (context, s) {
        final f = s.data?.image ?? '';
        if (!fileExists(f)) {
          return ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: const Center(child: Icon(Icons.movie_outlined)),
          );
        }
        return SmartPhoto(f, fit: BoxFit.cover);
      },
    );
  }
}


// ---------------------------------------------------------------- picker

/// Lets the user pick videos and photos, in order. Returns their paths.
Future<List<String>?> pickEditorMedia(BuildContext context, {bool photos = true}) =>
    Navigator.of(context).push<List<String>>(
        MaterialPageRoute(builder: (_) => _PickPage(photos: photos)));

class _PickPage extends StatefulWidget {
  final bool photos;
  const _PickPage({required this.photos});

  @override
  State<_PickPage> createState() => _PickPageState();
}

class _PickPageState extends State<_PickPage> {
  final List<String> _picked = [];

  @override
  void initState() {
    super.initState();
    if (videoLibrary.files.isEmpty && !videoLibrary.scanning) videoLibrary.scan();
    if (widget.photos && photoLibrary.folders.isEmpty && !photoLibrary.scanning) photoLibrary.scan();
  }

  void _toggle(String p) => setState(() => _picked.contains(p) ? _picked.remove(p) : _picked.add(p));

  Widget _grid(List<String> paths, bool video) {
    if (paths.isEmpty) {
      return Center(child: Text(video ? 'No videos found' : 'No photos found'));
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 96),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 130, mainAxisSpacing: 4, crossAxisSpacing: 4),
      itemCount: paths.length,
      itemBuilder: (context, i) {
        final p = paths[i];
        final n = _picked.indexOf(p);
        return GestureDetector(
          onTap: () => _toggle(p),
          child: Stack(fit: StackFit.expand, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: video
                  ? VideoThumb(path: p)
                  : SmartPhoto(p, fit: BoxFit.cover, cacheWidth: 260,
                      onError: const Icon(Icons.image_outlined)),
            ),
            if (video)
              Positioned(
                left: 6,
                bottom: 4,
                right: 6,
                child: Text(baseName(p), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11,
                        shadows: [Shadow(blurRadius: 4)])),
              ),
            Positioned(
              right: 6,
              top: 6,
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: n >= 0 ? Theme.of(context).colorScheme.primary : Colors.black38,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: n >= 0
                    ? Text('${n + 1}',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimary,
                            fontWeight: FontWeight.bold, fontSize: 12))
                    : null,
              ),
            ),
            if (n >= 0)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Theme.of(context).colorScheme.primary, width: 3),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.photos ? 2 : 1;
    return DefaultTabController(
      length: tabs,
      child: Scaffold(
        appBar: AppBar(
        actions: [
          const ReportAction(),
        ],
          title: Text(_picked.isEmpty ? 'Pick clips' : '${_picked.length} picked'),
          bottom: widget.photos
              ? const TabBar(tabs: [Tab(text: 'Videos'), Tab(text: 'Photos')])
              : null,
        ),
        body: ListenableBuilder(
          listenable: Listenable.merge([videoLibrary, photoLibrary]),
          builder: (context, _) {
            final vids = [...videoLibrary.files]..sort((a, b) => b.modified.compareTo(a.modified));
            final videoGrid = videoLibrary.scanning && vids.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _grid([for (final v in vids) v.path], true);
            if (!widget.photos) return videoGrid;
            final pics = [for (final f in photoLibrary.folders) ...f.photos]
              ..sort((a, b) => b.modified.compareTo(a.modified));
            final photoGrid = photoLibrary.scanning && pics.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _grid([for (final p in pics) p.path], false);
            return TabBarView(children: [videoGrid, photoGrid]);
          },
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        floatingActionButton: _picked.isEmpty
            ? null
            : FloatingActionButton.extended(
                onPressed: () => Navigator.pop(context, _picked),
                icon: const Icon(Icons.check),
                label: Text('Add ${_picked.length}'),
              ),
      ),
    );
  }
}
