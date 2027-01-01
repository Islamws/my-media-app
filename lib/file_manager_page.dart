import 'send_page.dart';
import 'activity_profile.dart';
import 'open_elsewhere.dart';
import 'open_in_sheets.dart';
import 'diagnostics.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'tab_home.dart';
import 'storage_roots.dart';
import 'storage_analyzer_page.dart';
import 'storage_scan.dart' show StorageItem;
import 'package:flutter/material.dart';
import 'app_look.dart';
import 'package:flutter/services.dart';
import 'selection_bar.dart';
import 'share_sheet.dart';
import 'about_page.dart';
import 'package:path_provider/path_provider.dart';
import 'apps_page.dart';
import 'archive_page.dart';
import 'archive_ops.dart';
import 'converter.dart' show sourceTypeOf;
import 'converter_page.dart';
import 'documents_page.dart';
import 'editor/editor_native.dart' show Poster, videoPoster;
import 'file_clipboard.dart';
import 'sort_order.dart';
import 'sort_sheet.dart';
import 'drag_drop.dart';
import 'file_ops.dart';
import 'library.dart';
import 'photos_page.dart';
import 'delete_flow.dart';
import 'drag_select.dart';
import 'favourites.dart';
import 'favourites_page.dart';
import 'backup.dart';
import 'global_search_page.dart';
import 'office_page.dart';
import 'pdf_reader_page.dart';
import 'photo_display.dart';
import 'private_files.dart';
import 'video_player_page.dart';
import 'glass_sheet.dart';
import 'photos_model.dart' show photoLibrary;
import 'tab_request.dart';
import 'drive_access.dart' show showDriveSpeedTest;
import 'language_picker.dart';
import 'video_page.dart' show videoLibrary;
import 'app_language.dart' show tr;

part 'files_look.dart';

const String _internal = '/storage/emulated/0';

// ---------------------------------------------------------------- file types

enum Kind { folder, image, video, audio, pdf, doc, sheet, slides, text, archive, apk, other }

const _kinds = <Kind, Set<String>>{
  Kind.image: {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'heif'},
  Kind.video: {'mp4', 'mkv', 'avi', 'mov', 'webm', '3gp', 'flv', 'ts', 'm4v', 'wmv', 'mpg', 'mpeg'},
  Kind.audio: {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'wma', 'amr'},
  Kind.pdf: {'pdf'},
  Kind.doc: {'doc', 'docx', 'odt', 'rtf'},
  Kind.sheet: {'xls', 'xlsx', 'ods', 'csv'},
  Kind.slides: {'ppt', 'pptx', 'odp'},
  Kind.text: {'txt', 'md', 'json', 'xml', 'log', 'html', 'srt'},
  Kind.archive: {'zip', 'rar', '7z', 'tar', 'gz', 'tgz', 'bz2', 'xz', 'tbz', 'txz'},
  Kind.apk: {'apk'},
};

String fileExt(String path) {
  final name = baseName(path);
  final i = name.lastIndexOf('.');
  return i > 0 ? name.substring(i + 1).toLowerCase() : '';
}

Kind kindOf(String path) {
  final e = fileExt(path);
  for (final k in _kinds.entries) {
    if (k.value.contains(e)) return k.key;
  }
  return Kind.other;
}

(IconData, Color) kindLook(Kind k) => switch (k) {
      Kind.folder => (Icons.folder, const Color(0xFFFFC857)),
      Kind.image => (Icons.image, const Color(0xFF4FC3F7)),
      Kind.video => (Icons.movie, const Color(0xFFE57373)),
      Kind.audio => (Icons.music_note, const Color(0xFFBA68C8)),
      Kind.pdf => (Icons.picture_as_pdf, const Color(0xFFEF5350)),
      Kind.doc => (Icons.description, const Color(0xFF42A5F5)),
      Kind.sheet => (Icons.table_chart, const Color(0xFF66BB6A)),
      Kind.slides => (Icons.slideshow, const Color(0xFFFFA726)),
      Kind.text => (Icons.article, const Color(0xFF90A4AE)),
      Kind.archive => (Icons.folder_zip, const Color(0xFF8D6E63)),
      Kind.apk => (Icons.android, const Color(0xFF9CCC65)),
      Kind.other => (Icons.insert_drive_file, const Color(0xFFB0BEC5)),
    };

String fmSize(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
  return '$b B';
}

String fmDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// One row in a folder listing.

/// The File Manager's own switches, kept across restarts: whether hidden files
/// are shown, and whether the Report button sits in the top bar.
/// The sizes behind Files' Icon size slider; 0.25 gives the sizes Files
/// has always had.
double fmListIcon(double s) => 28 + s * 64;
double fmGridTile(double s) => 80 + s * 120;
int fmFolderColumns(double s) => s < 0.12 ? 4 : (s < 0.55 ? 3 : 2);

class FmPrefs {
  static bool showHidden = false;
  static bool reportButton = false;
  /// How big icons, tiles and folder cards are, 0..1. 0.25 is the size they
  /// have always had.
  static double iconSize = 0.25;
  static File? _file;

  static Future<void> load() async {
    try {
      _file = File('${(await getApplicationSupportDirectory()).path}/file_manager.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map;
        showHidden = j['showHidden'] == true;
        reportButton = j['report'] == true;
        iconSize = ((j['iconSize'] ?? 0.25) as num).toDouble().clamp(0.0, 1.0);
      }
    } catch (_) {}
  }

  static void save() {
    try {
      _file?.writeAsString(jsonEncode(
          {'showHidden': showHidden, 'report': reportButton, 'iconSize': iconSize}));
    } catch (_) {}
  }
}

class Entry {
  final String path;
  final bool isDir;
  final int size;
  final DateTime modified;
  Entry(this.path, this.isDir, this.size, this.modified);
  String get name => baseName(path);
  Kind get kind => isDir ? Kind.folder : kindOf(path);
}

// ---------------------------------------------------------------- page

class FileManagerPage extends StatefulWidget {
  /// False while it sits in a hidden tab, so Back belongs to the visible tab.
  final bool isActive;

  /// Only for tests: browse this folder instead of the phone's storage, and
  /// start in the grid instead of the list. The app always leaves both null.
  final String? root;
  final bool? grid;
  const FileManagerPage(
      {super.key, this.isActive = true, this.root, this.grid});

  @override
  State<FileManagerPage> createState() => _FileManagerPageState();
}

class _FileManagerPageState extends State<FileManagerPage> with WidgetsBindingObserver {
  late String _dir = widget.root ?? _internal;
  String? _revealedFile;
  List<Entry> _entries = [];
  bool _loading = true;
  String? _error;
  final Set<String> _selected = {};
  FileClip? get _clip => fileClipboard.value;
  bool _dragging = false;
  Timer? _autoScroll;
  double _dragY = 0;
  // List or grid, remembered separately for every folder.
  final Map<String, bool> _gridFor = {};
  File? _viewFile;
  bool get _grid => _gridFor[_dir] ?? widget.grid ?? false;
  bool _showHidden = false;
  bool _showReport = false;
  SortOrder _sort = defaultSort;
  bool _searching = false;
  String _query = '';
  late List<String> _roots = [widget.root ?? _internal];
  final Map<String, double> _scroll = {}; // remember position per folder
  final ScrollController _sc = ScrollController();

  /// Selection mode on with nothing ticked yet, so the Select button can start
  /// it without a long press.
  bool _selectMode = false;
  bool get _selecting => _selectMode || _selected.isNotEmpty;

  @override
  void didUpdateWidget(covariant FileManagerPage old) {
    super.didUpdateWidget(old);
    // Leaving the tab ends selection mode: it must not be waiting for him.
    if (!widget.isActive && old.isActive && _selecting) {
      setState(_leaveSelection);
    }
  }

  void _toggleSelectMode() => setState(() {
        if (_selecting) {
          _leaveSelection();
        } else {
          _selectMode = true;
        }
      });

  /// Ends selection mode and drops every tick. Called wherever he leaves the
  /// folder, so it never follows him into the next one.
  void _leaveSelection() {
    _selectMode = false;
    _selected.clear();
  }
  String get _root => _roots.firstWhere((r) => isInside(_dir, r), orElse: () => _internal);
  bool get _atRoot => _roots.contains(_dir);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    storageRootsChanged.addListener(_drivesChanged);
    if (widget.root == null) _findRoots();
    _load();
    _loadViews();
    FmPrefs.load().then((_) {
      if (!mounted) return;
      setState(() {
        _showHidden = FmPrefs.showHidden;
        _showReport = FmPrefs.reportButton;
      });
      _load(keepScroll: true);
    });
    filesLookStore.load();
    filesLookStore.addListener(_lookChanged);
    _home = tabHome.listen('files', () {
      if (_dir != _internal || _selecting || _searching) _go(_internal);
    });
  }

  late final VoidCallback _home;

  void _lookChanged() {
    if (mounted) setState(() {});
  }

  FilesPalette? get _palette => FilesPalette.of(filesLookStore.look);

  /// The theme the page is drawn in: the chosen look's, or the app's. The
  /// page's own context sits above the look's Theme, so it asks here.
  ThemeData get _theme {
    final palette = _palette;
    final base = Theme.of(context);
    return palette == null ? base : palette.theme(base);
  }

  /// Explorer dresses the inside of folders, not a drive's own home.
  bool get _explorer => filesLookStore.explorer && !_atRoot;

  Future<void> _loadViews() async {
    await SortPrefs.load();
    if (mounted) setState(() => _sort = SortPrefs.of('files'));
    try {
      _viewFile = File('${(await getApplicationSupportDirectory()).path}/files_view.json');
      if (await _viewFile!.exists()) {
        final j = jsonDecode(await _viewFile!.readAsString()) as Map;
        j.forEach((k, v) => _gridFor[k as String] = v == true);
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _pickSort() async {
    final picked = await showSortSheet(context, current: _sort, options: const [
      SortOrder.nameNatural,
      SortOrder.newest,
      SortOrder.oldest,
      SortOrder.largest,
      SortOrder.smallest,
      SortOrder.type,
    ]);
    if (picked == null || !mounted) return;
    setState(() => _sort = picked);
    SortPrefs.set('files', picked);
  }

  /// Icon in a list row: 44 at the usual size, 28..76.
  double get _listIcon => fmListIcon(FmPrefs.iconSize);
  /// Widest a grid tile may be: 110 at the usual size, 80..200.
  double get _gridTile => fmGridTile(FmPrefs.iconSize);
  /// Folder cards in a row in the Explorer look: 3 at the usual size.
  int get _folderColumns => fmFolderColumns(FmPrefs.iconSize);

  /// List or grid, and how big things are, like Video and Photos have.
  void _viewMenu() {
    showGlassMenu<void>(
      context: context,
      gather: false,
      maxWidth: 380,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Layout'), style: Theme.of(ctx).textTheme.labelLarge),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, icon: const Icon(Icons.view_list), label: Text(tr('List'))),
                  ButtonSegment(value: true, icon: const Icon(Icons.grid_view), label: Text(tr('Grid'))),
                ],
                selected: {_grid},
                onSelectionChanged: (v) {
                  if (v.first != _grid) _toggleGrid();
                  update(() {});
                },
              ),
              const SizedBox(height: 14),
              Text(tr('Icon size'), style: Theme.of(ctx).textTheme.labelLarge),
              Row(children: [
                const Icon(Icons.photo_size_select_small, size: 18),
                Expanded(
                  child: Slider(
                    value: FmPrefs.iconSize,
                    onChanged: (x) {
                      setState(() => FmPrefs.iconSize = x);
                      update(() {});
                    },
                    onChangeEnd: (_) => FmPrefs.save(),
                  ),
                ),
                const Icon(Icons.photo_size_select_large, size: 26),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleGrid() {
    setState(() => _gridFor[_dir] = !_grid);
    _viewFile?.writeAsString(jsonEncode(_gridFor));
  }

  @override
  void dispose() {
    tabHome.removeListener(_home);
    filesLookStore.removeListener(_lookChanged);
    storageRootsChanged.removeListener(_drivesChanged);
    WidgetsBinding.instance.removeObserver(this);
    _sc.dispose();
    super.dispose();
  }

  /// Internal storage plus any SD card or USB drive. Looked for again every
  /// time the tab is opened, so a drive plugged in while the app is running
  /// appears without a restart.
  Future<void> _findRoots() async {
    await refreshStorageRoots();
    // A mounted drive that cannot be read needs the storage permission.
    await ensureVolumeAccess();
    final roots = await findStorageRoots();
    if (!mounted) return;
    setState(() {
      _roots = roots;
      if (!roots.any((r) => _dir == r || _dir.startsWith('$r/'))) _dir = _internal;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _findRoots();
  }

  /// A drive was plugged in or pulled out while the app was open.
  Future<void> _drivesChanged() async {
    if (widget.root != null) return;
    final before = _roots.toSet();
    final inside = _dir;
    await _findRoots();
    if (!mounted) return;
    final added = _roots.where((r) => !before.contains(r)).toList();
    final gone = before.where((r) => !_roots.contains(r)).toList();
    if (added.isNotEmpty) {
      _snack('${_rootName(added.first)} connected');
    } else if (gone.isNotEmpty) {
      _snack('${_rootName(gone.first)} removed');
    }
    // Back to the phone's storage if the open folder was on the drive.
    if (_dir != inside || isStorageRoot(_dir) || _dir == _internal) _load(keepScroll: true);
  }

  String _rootName(String r) {
    if (r == _internal) return tr('Internal storage');
    // A flash drive and a memory card are both "removable" to Android; the
    // name it gives the volume says which it is.
    final name = baseName(r);
    final usb = RegExp(r'^[0-9A-F]{4}-[0-9A-F]{4}$').hasMatch(name);
    return '${usb ? 'USB drive' : 'SD card'} ($name)';
  }

  Future<void> _load({bool keepScroll = false}) async {
    final dir = _dir;
    setState(() {
      _loading = true;
      _error = null;
    });
    final out = <Entry>[];
    try {
      await for (final e in Directory(dir).list(followLinks: false)) {
        if (!_showHidden && baseName(e.path).startsWith('.')) continue;
        try {
          final s = await e.stat();
          out.add(Entry(e.path, s.type == FileSystemEntityType.directory, s.size, s.modified));
        } catch (_) {}
      }
    } catch (e) {
      if (mounted && dir == _dir) {
        setState(() => _error = "Can't open this folder");
      }
      // The drive was pulled out, or the folder went with it. Look for volumes
      // again instead of leaving a dead root in the list.
      final roots = await refreshStorageRoots();
      if (!mounted) return;
      final stillThere = roots.any((r) => dir == r || dir.startsWith('$r/'));
      setState(() {
        _roots = roots;
        if (!stillThere) {
          _dir = _internal;
          _error = null;
        }
      });
      if (!stillThere) {
        _snack(tr('That drive was removed'));
        _load();
        return;
      }
    }
    if (!mounted || dir != _dir) return;
    setState(() {
      _entries = out;
      _loading = false;
      _selected.removeWhere((p) => !out.any((e) => e.path == p));
    });
    final offset = keepScroll ? _sc.hasClients ? _sc.offset : 0.0 : (_scroll[dir] ?? 0.0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_sc.hasClients) {
        _sc.jumpTo(offset.clamp(0.0, _sc.position.maxScrollExtent));
      }
    });
  }

  void _go(String dir, {String? reveal}) {
    if (dir != _dir) activityProfile.record('Files folder', baseName(dir), opened: true);
    if (_sc.hasClients) _scroll[_dir] = _sc.offset;
    setState(() {
      _dir = dir;
      _revealedFile = reveal;
      _leaveSelection();
      _searching = false;
      _query = '';
    });
    if (reveal != null) _scroll[dir] = 0;
    _load();
  }

  /// Up one level; returns false at the top of a storage.
  bool _up() {
    if (_atRoot) return false;
    _go(_dir.substring(0, _dir.lastIndexOf('/')));
    return true;
  }

  List<Entry> get _visible {
    var list = _entries;
    if (_query.isNotEmpty) {
      list = list.where((e) => e.name.toLowerCase().contains(_query)).toList();
    }
    int byName(Entry a, Entry b) => naturalCompare(a.name, b.name);
    final sorted = [...list]..sort((a, b) {
        if (a.isDir != b.isDir) return a.isDir ? -1 : 1; // folders first
        switch (_sort) {
          case SortOrder.nameNatural:
            return byName(a, b);
          case SortOrder.newest:
            return b.modified.compareTo(a.modified);
          case SortOrder.oldest:
            return a.modified.compareTo(b.modified);
          case SortOrder.largest:
            final c = b.size.compareTo(a.size);
            return a.isDir || c == 0 ? byName(a, b) : c;
          case SortOrder.smallest:
            final c = a.size.compareTo(b.size);
            return a.isDir || c == 0 ? byName(a, b) : c;
          case SortOrder.type:
            final c = fileExt(a.path).compareTo(fileExt(b.path));
            return c != 0 ? c : byName(a, b);
          case SortOrder.longest:
            return byName(a, b); // no lengths here
        }
      });
    final reveal = _revealedFile;
    if (reveal != null) {
      final at = sorted.indexWhere((entry) => entry.path == reveal);
      if (at > 0) sorted.insert(0, sorted.removeAt(at));
    }
    return sorted;
  }

  void _snack(String text, {bool brief = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr(text)),
        duration: brief ? const Duration(milliseconds: 500) : const Duration(seconds: 4),
      ));
  }

  /// Runs a slow file job behind a small "working" dialog.
  Future<T?> _busy<T>(String label, Future<T> Function() job) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 20),
              Expanded(child: Text(tr(label))),
            ],
          ),
        ),
      ),
    );
    try {
      return await job();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  // ---------------------------------------------------------------- open

  Future<void> _open(Entry e) async {
    if (e.isDir) {
      _go(e.path);
      return;
    }
    final same = [for (final x in _visible) if (!x.isDir && x.kind == e.kind) x];
    final i = same.indexWhere((x) => x.path == e.path);
    switch (e.kind) {
      case Kind.image:
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PhotoViewerPage(
            photos: [for (final x in same) PhotoFile(x.path, x.size, x.modified)],
            index: i,
          ),
        ));
      case Kind.video:
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => VideoPlayerPage(paths: [for (final x in same) x.path], index: i),
        ));
      case Kind.audio:
        playQueue([for (final x in same) musicLibrary.trackFor(x.path)], i);
        _snack('Playing ${e.name}');
      case Kind.pdf:
        // Read inside the app rather than handing it to another one.
        await PdfReaderPage.open(context, e.path);
      case Kind.archive when canExtract(e.path):
        _extract(e.path);
      case Kind.sheet || Kind.doc || Kind.slides when canPreviewOffice(e.path):
        openOfficeFile(context, e.path);
      default:
        await _openWithApp(e.path);
    }
  }

  Future<void> _openWithApp(String path) async {
    final r = await openAnyFile(path);
    if (!mounted) return;
    if (r.noApp) {
      _snack(tr('No app on this phone can open this file'));
    } else if (r.done == false) {
      _snack("Couldn't open: ${r.message}");
    }
  }

  // ---------------------------------------------------------------- actions

  Future<String?> _askName(String title, String initial, String action) {
    final c = TextEditingController(text: initial);
    // Select the name without its extension, ready to type over.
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
            title: Text(tr(title)),
            content: TextField(
              controller: c,
              autofocus: true,
              decoration: InputDecoration(errorText: error),
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
              FilledButton(onPressed: submit, child: Text(tr(action))),
            ],
          );
        },
      ),
    );
  }

  Future<void> _newFolder() async {
    final name = await _askName('New folder', 'New folder', 'Create');
    if (name == null) return;
    final path = '$_dir/$name';
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
      _snack('"$name" already exists');
      return;
    }
    try {
      await Directory(path).create();
      await _load(keepScroll: true);
    } catch (_) {
      _snack("Couldn't create the folder");
    }
  }

  Future<void> _rename(String path) async {
    final name = await _askName('Rename', baseName(path), 'Rename');
    if (name == null) return;
    try {
      final to = await renameTo(path, name);
      if (kindOf(path) == Kind.image) {
        photoLibrary.remove(path);
        photoLibrary.add(to);
      }
      setState(() => _leaveSelection());
      await _load(keepScroll: true);
    } on FileSystemException catch (e) {
      _snack(e.message.isNotEmpty ? e.message : tr("Couldn't rename"));
    }
  }

  Future<void> _delete(List<String> paths) async {
    await binPaths(
      context,
      paths,
      afterDelete: (p) {
        if (kindOf(p) == Kind.image) photoLibrary.remove(p);
      },
    );
    if (!mounted) return;
    setState(() => _leaveSelection());
    await _load(keepScroll: true);
  }

  void _copyOrCut(bool cut) {
    clipFiles(_selected.toList(), cut: cut);
    setState(() => _leaveSelection());
    _snack(cut
        ? 'Cut. Open the folder to move to, then tap Paste'
        : 'Copied. Open the folder to copy to, then tap Paste');
  }

  Future<void> _paste() async {
    final clip = _clip;
    if (clip == null) return;
    final report = await pasteWithProgress(context, _dir);
    if (!mounted) return;
    setState(() {});
    await _load(keepScroll: true);
    final verb = clip.cut ? 'moved' : 'copied';
    final done = report.pasted.length;
    final notes = report.notes;
    // Nothing landed: the clipboard must not keep holding a cut, or the files
    // stay dimmed for a move that never happened.
    if (done == 0) clearClipboard();
    _snack(notes.isEmpty
        ? '$done item(s) $verb'
        : '$done $verb, ${notes.length} not: ${notes.first}',
        brief: notes.isEmpty);
  }

  void _stopAutoScroll() {
    _autoScroll?.cancel();
    _autoScroll = null;
  }

  /// A long folder has to keep moving under the finger, or a file can only be
  /// dropped on what already fits on screen.
  void _onDragPointer(PointerMoveEvent e) {
    _dragY = e.position.dy;
    if (!_dragging) return;
    final h = MediaQuery.sizeOf(context).height;
    final up = _dragY < 140;
    final down = _dragY > h - 220;
    if (!up && !down) {
      _stopAutoScroll();
      return;
    }
    _autoScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_sc.hasClients) return;
      final delta = up ? -14.0 : 14.0;
      final to = (_sc.offset + delta).clamp(0.0, _sc.position.maxScrollExtent);
      if (to != _sc.offset) _sc.jumpTo(to);
    });
  }

  /// A file dropped on a folder moves into it: the drop is the cut.
  Future<void> _dropInto(String dir, List<String> paths) async {
    if (paths.isEmpty) return;
    clipFiles(paths, cut: true);
    final report = await pasteWithProgress(context, dir);
    if (!mounted) return;
    setState(() {
      if (report.pasted.isNotEmpty) _leaveSelection();
    });
    await _load(keepScroll: true);
    final done = report.pasted.length;
    final notes = report.notes;
    _snack(notes.isEmpty
        ? '$done item(s) moved into ${baseName(dir)}'
        : '$done moved, ${notes.length} not: ${notes.first}',
        brief: notes.isEmpty);
  }

  // ------------------------------------------------------ zip / unzip

  Future<void> _extract(String path) async {
    final name = baseName(path);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.unarchive_outlined),
        title: Text(tr('Extract')),
        content: Text(tr('Extract "$name" into the folder "${archiveStem(name)}"?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Extract'))),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final parent = path.substring(0, path.lastIndexOf('/'));
    final target = uniquePath(parent, archiveStem(name));
    String? password;
    while (mounted) {
      final r = await _busy(tr('Extracting...'), () => extractArchive(path, target, password: password));
      if (!mounted || r == null) return;
      if (r.result == ExtractResult.needPassword || r.result == ExtractResult.wrongPassword) {
        password = await _askPassword(
          title: tr('Password'),
          note: r.result == ExtractResult.wrongPassword
              ? 'Wrong password, try again.'
              : '"$name" is protected with a password.',
        );
        if (password != null) continue;
        _removeIfEmpty(target);
        return;
      }
      await _load(keepScroll: true);
      if (r.result == ExtractResult.ok) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(tr('Extracted to "${baseName(target)}"')),
            action: SnackBarAction(label: tr('Open'), onPressed: () => _go(target)),
            // A note with a button no longer goes by itself on new Flutter:
            // this one is told to, after half a second.
            persist: false,
            duration: const Duration(milliseconds: 500),
          ));
      } else {
        _removeIfEmpty(target);
        if (mounted) await _load(keepScroll: true);
        _snack("Couldn't extract: ${r.message}");
      }
      return;
    }
  }

  void _removeIfEmpty(String dir) {
    try {
      final d = Directory(dir);
      if (d.existsSync() && d.listSync().isEmpty) d.deleteSync();
    } catch (_) {}
  }

  Future<String?> _askPassword({required String title, required String note}) {
    final c = TextEditingController();
    var hide = true;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr(title)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(note)),
              const SizedBox(height: 12),
              TextField(
                controller: c,
                autofocus: true,
                obscureText: hide,
                decoration: InputDecoration(
                  labelText: tr('Password'),
                  suffixIcon: IconButton(
                    icon: Icon(hide ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setD(() => hide = !hide),
                  ),
                ),
                onSubmitted: (v) => Navigator.pop(ctx, v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(tr('OK'))),
          ],
        ),
      ),
    );
  }

  Future<void> _compress(List<String> paths) async {
    if (paths.isEmpty) return;
    final first = baseName(paths.first);
    final dot = first.lastIndexOf('.');
    final stem = paths.length == 1
        ? (FileSystemEntity.isDirectorySync(paths.first) || dot <= 0 ? first : first.substring(0, dot))
        : 'Archive';
    final name = TextEditingController(text: stem);
    final pw = TextEditingController();
    var usePw = false;
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.folder_zip_outlined),
          title: Text(paths.length == 1 ? 'Compress to ZIP' : 'Compress ${paths.length} items to ZIP'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: InputDecoration(labelText: tr('Name'), suffixText: '.zip', errorText: error),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: usePw,
                  onChanged: (v) => setD(() => usePw = v ?? false),
                  title: Text(tr('Protect with a password')),
                ),
                if (usePw)
                  TextField(
                    controller: pw,
                    decoration: InputDecoration(labelText: tr('Password')),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
            FilledButton(
              onPressed: () {
                final err = checkName(name.text) ??
                    (usePw && pw.text.isEmpty ? 'Enter a password or untick it' : null);
                if (err != null) {
                  setD(() => error = err);
                } else {
                  Navigator.pop(ctx, true);
                }
              },
              child: Text(tr('Compress')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    var n = name.text.trim();
    if (n.toLowerCase().endsWith('.zip')) n = n.substring(0, n.length - 4);
    final out = uniquePath(_dir, '$n.zip');
    Object? failure;
    await _busy(tr('Compressing...'), () async {
      try {
        await compressToZip(paths, out, password: usePw ? pw.text : null);
      } catch (e) {
        failure = e;
        try {
          File(out).deleteSync();
        } catch (_) {}
      }
    });
    if (!mounted) return;
    setState(() => _leaveSelection());
    await _load(keepScroll: true);
    _snack(failure == null ? 'Saved "${baseName(out)}"' : "Couldn't compress: $failure");
  }

  void _share(List<String> paths) {
    final files = paths.where((p) => FileSystemEntity.isFileSync(p)).toList();
    if (files.isEmpty) {
      _snack(tr('Folders can\'t be shared, only files'));
      return;
    }
    shareFiles(files);
  }

  void _details(Entry e) {
    showGlassSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _Details(entry: e),
    );
  }

  /// Menu for one item, opened by a hold. A hold brings up the centred card,
  /// one word a line: the same family as the hold menus in Photos.
  void _itemMenu(Entry e) {
    showGlassMenu<void>(
      context: context,
      header: ListTile(
        leading: FileEntryIcon(entry: e, size: 40),
        title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      builder: (ctx) {
        Widget item(IconData icon, String label, VoidCallback onTap,
                {bool danger = false}) =>
            GlassMenuRow(
              icon: icon,
              label: label,
              color: danger ? Theme.of(ctx).colorScheme.error : null,
              onTap: () {
                Navigator.pop(ctx);
                onTap();
              },
            );
        return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(height: 1),
              if (!e.isDir && isSpreadsheet(e.path))
                item(Icons.grid_on, 'Sheets',
                    () => openSpreadsheetInSheets(context, e.path)),
              if (!e.isDir) item(Icons.open_in_new, 'Open with', () => _openWithApp(e.path)),
              if (!e.isDir && sourceTypeOf(e.path) != null)
                item(Icons.transform, 'Convert',
                    () => startConvert(context, e.path, onShowFolder: _go)),
              item(Icons.copy, 'Copy', () {
                _selected
                  ..clear()
                  ..add(e.path);
                _copyOrCut(false);
              }),
              item(Icons.drive_file_move_outline, 'Move', () {
                _selected
                  ..clear()
                  ..add(e.path);
                _copyOrCut(true);
              }),
              if (!e.isDir && canExtract(e.path))
                item(Icons.folder_open, 'Browse',
                    () => ArchivePage.open(context, e.path)),
              if (!e.isDir && canExtract(e.path))
                item(Icons.unarchive_outlined, 'Extract', () => _extract(e.path)),
              item(Icons.folder_zip_outlined, 'ZIP', () => _compress([e.path])),
              item(Icons.edit, 'Rename', () => _rename(e.path)),
              if (!e.isDir) item(Icons.share, 'Share', () => _share([e.path])),
              if (!e.isDir)
                item(Icons.send_rounded, 'Send nearby',
                    () => openSendPage(context, files: [e.path]).then((_) => _load(keepScroll: true))),
              item(Icons.info_outline, 'Details', () => _details(e)),
              item(
                  favourites.has(e.path) ? Icons.star : Icons.star_border,
                  'Favourite',
                  () => toggleFavourite(context, e.path)),
              item(Icons.delete_outline, 'Delete', () => _delete([e.path]),
                  danger: true),
            ],
        );
      },
    );
  }

  void _toggle(String path) => setState(() {
        if (!_selected.remove(path)) _selected.add(path);
      });

  // ---------------------------------------------------------------- UI

  /// The buttons shown in the bar above the tabs while selecting.
  List<SelAction>? _selActions() {
    if (!_selecting) return null;
    final one = _selected.length == 1 ? _entries.where((e) => e.path == _selected.first).firstOrNull : null;
    final all = _selected.length == _visible.length;
    return [
      SelAction(all ? Icons.deselect : Icons.select_all, all ? 'None' : 'Select all', () => setState(() {
            all ? _leaveSelection() : _selected.addAll(_visible.map((e) => e.path));
          })),
      SelAction(Icons.copy, 'Copy', () => _copyOrCut(false)),
      SelAction(Icons.content_cut, 'Cut', () => _copyOrCut(true)),
      SelAction(Icons.share_outlined, 'Share', () => _share(_selected.toList())),
      if (_selected.every((p) => FileSystemEntity.isFileSync(p)))
        SelAction(Icons.send_rounded, 'Send nearby', () {
          final files = _selected.toList();
          _leaveSelection();
          openSendPage(context, files: files).then((_) => _load(keepScroll: true));
        }),
      SelAction(Icons.delete_outline, 'Delete', () => _delete(_selected.toList()), danger: true),
      SelAction(Icons.folder_zip_outlined, 'ZIP', () => _compress(_selected.toList())),
      SelAction(Icons.lock_outline, 'Private', () => _moveToPrivate(_selected.toList())),
      if (one != null) SelAction(Icons.drive_file_rename_outline, 'Rename', () => _rename(_selected.first)),
      if (one != null) SelAction(Icons.info_outline, 'Details', () => _details(one)),
    ];
  }

  Future<void> _openStorageAnalyzer() async {
    final roots = await findStorageRoots();
    if (!mounted) return;
    activityProfile.record('Storage analyzer', _rootName(_root), opened: true);
    final result = await Navigator.of(context).push<StorageItem>(MaterialPageRoute(
      builder: (_) => StorageAnalyzerPage(roots: roots, initialRoot: roots.contains(_root) ? _root : roots.first),
    ));
    if (!mounted || result == null) return;
    if (result.folder) {
      if (!await Directory(result.path).exists()) {
        if (mounted) _flashAnalyzerMissing();
        return;
      }
      if (mounted) _go(result.path);
    } else {
      if (!await File(result.path).exists()) {
        if (mounted) _flashAnalyzerMissing();
        return;
      }
      if (!mounted) return;
      if (baseName(result.path).startsWith('.')) _showHidden = true;
      _go(File(result.path).parent.path, reveal: result.path);
    }
  }

  void _flashAnalyzerMissing() => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('This location is no longer available. Rescan storage.'))));

  PreferredSizeWidget _appBar() {
    final t = _theme.textTheme;
    selectionBars.set('files', _selActions());
    if (_selecting) {
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(() => _leaveSelection()),
        ),
        title: Text(tr('${_selected.length} selected')),
        actions: const [ReportAction()],
      );
    }
    final root = _root;
    final rel = _dir.substring(root.length);
    final parts = [root == _internal ? 'main' : baseName(root), ...rel.split('/').where((s) => s.isNotEmpty)];
    final name = parts.removeLast();
    return AppBar(
      leading: _atRoot
          ? null
          : IconButton(icon: const Icon(Icons.arrow_back), onPressed: _up),
      automaticallyImplyLeading: false,
      title: _searching
          ? SizedBox(
              height: 40,
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                style: t.bodyMedium,
                decoration: InputDecoration(
                  hintText: 'Search in $name',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  contentPadding: EdgeInsets.zero,
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_palette != null && _atRoot)
                  Text(tr('Files'),
                      style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700))
                else ...[
                Text(parts.isEmpty ? tr('File Manager') : '${parts.join('/')}/',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                Text(parts.isEmpty && root == _internal ? tr('main') : name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleLarge),
                ],
              ],
            ),
      actions: [
        const ReportAction(),
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: tr('Search everything'),
          onPressed: () => openGlobalSearch(context, folder: _dir),
        ),
        IconButton(
          icon: Icon(_selecting ? Icons.check_box : Icons.check_box_outlined),
          tooltip: _selecting ? 'Stop selecting' : 'Select',
          onPressed: _toggleSelectMode,
        ),
        GlassMenuButton<String>(
          onSelected: (v) {
            switch (v) {
              case 'sort':
                _pickSort();
              case 'view':
                _viewMenu();
              case 'new':
                _newFolder();
              case 'storage':
                _openStorageAnalyzer();
              case 'hidden':
                setState(() => _showHidden = !_showHidden);
                FmPrefs.showHidden = _showHidden;
                FmPrefs.save();
                _load(keepScroll: true);
              case 'report':
                setState(() => _showReport = !_showReport);
                FmPrefs.reportButton = _showReport;
                FmPrefs.save();
                saveReportPref(_showReport);
              case 'look':
                openAppearance(context);
              case 'fileslook':
                showFilesLookPicker(context);
              case 'language':
                showLanguagePicker(context);
              case 'speedtest':
                showDriveSpeedTest(context, sdRoots);
              case 'wifi':
                openSendPage(context).then((_) => _load(keepScroll: true));
              case 'about':
                openAbout(context);
              case 'search':
                openGlobalSearch(context);
              case 'favourites':
                openFavourites(context);
              case 'backup':
                _exportBackup();
              case 'restore':
                _restoreBackup();
              case 'private':
                openPrivateFolder(context).then((_) => _load(keepScroll: true));
              case 'bin':
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const TrashPage()))
                    .then((_) => _load(keepScroll: true));
            }
          },
          itemBuilder: (_) => [
            // The order and names the owner chose.
            PopupMenuItem(
                value: 'search',
                child: ListTile(leading: Icon(Icons.search), title: Text(tr('Search')))),
            PopupMenuItem(
                value: 'speedtest',
                child: ListTile(
                    leading: Icon(Icons.speed),
                    title: Text(tr('Test drive speed')),
                    subtitle: Text(tr('How fast a USB drive really writes')))),
            PopupMenuItem(
                value: 'wifi',
                child: ListTile(
                    leading: Icon(Icons.wifi_tethering),
                    title: Text(tr('Mediora Send')),
                    subtitle: Text(tr('Files to and from phones and computers nearby')))),
            PopupMenuItem(
                value: 'sort',
                child: ListTile(
                    leading: const Icon(Icons.sort),
                    title: Text(tr('Sort')),
                    trailing: Text(sortLabel(_sort),
                        style: _theme.textTheme.bodySmall))),
            PopupMenuItem(value: 'look', child: ListTile(leading: Icon(Icons.palette_outlined), title: Text(tr('Appearance')))),
            PopupMenuItem(
                value: 'fileslook',
                child: ListTile(
                    leading: const Icon(Icons.dashboard_customize_outlined),
                    title: Text(tr('Files look')),
                    trailing: Text(filesLookStore.look.label,
                        style: _theme.textTheme.bodySmall))),
            PopupMenuItem(
                value: 'view',
                child: ListTile(
                    leading: Icon(_grid ? Icons.grid_view : Icons.view_list),
                    title: Text(tr('View')),
                    trailing: Text(_grid ? 'Grid' : 'List',
                        style: _theme.textTheme.bodySmall))),
            PopupMenuItem(value: 'new', child: ListTile(leading: Icon(Icons.create_new_folder_outlined), title: Text(tr('New')))),
            PopupMenuItem(value: 'bin', child: ListTile(leading: Icon(Icons.delete_sweep_outlined), title: Text(tr('Bin')))),
            // Same leading icon slot as the rows around it, so the label lines
            // up with theirs, and the tick at the far right when it is on.
            PopupMenuItem(
                value: 'hidden',
                child: ListTile(
                    leading: const Icon(Icons.visibility_outlined),
                    title: Text(tr('Show')),
                    trailing: _showHidden ? const Icon(Icons.check) : null)),
            PopupMenuItem(
                value: 'favourites',
                child: ListTile(
                    leading: Icon(Icons.star_border), title: Text(tr('Favorites')))),
            PopupMenuItem(value: 'storage', child: ListTile(leading: Icon(Icons.storage), title: Text(tr('Analyzer')))),
            PopupMenuItem(
                value: 'private',
                child: ListTile(
                    leading: Icon(Icons.lock_outline), title: Text(tr('Private')))),
            PopupMenuItem(
                value: 'report',
                child: ListTile(
                    leading: const Icon(Icons.bug_report_outlined),
                    title: Text(tr('Report')),
                    trailing: _showReport ? const Icon(Icons.check) : null)),
            PopupMenuItem(
                value: 'backup',
                child: ListTile(
                    leading: Icon(Icons.save_alt), title: Text(tr('Backup')))),
            PopupMenuItem(
                value: 'restore',
                child: ListTile(
                    leading: Icon(Icons.settings_backup_restore),
                    title: Text(tr('Restore')))),
            PopupMenuItem(
                value: 'language',
                child: ListTile(
                    leading: Icon(Icons.translate),
                    title: Text(tr('Language')),
                    subtitle: Text(languageChoiceLabel()))),
            PopupMenuItem(value: 'about', child: ListTile(leading: Icon(Icons.info_outline), title: Text(tr('About')))),
          ],
        ),
      ],
    );
  }

  Future<void> _moveToPrivate(List<String> paths) async {
    final moved = await moveToPrivate(context, paths);
    if (!mounted) return;
    if (moved == 0) return; // cancelled, or nothing could be moved
    setState(_selected.clear);
    _load(keepScroll: true);
    _say(moved == 1
        ? 'Moved to the private folder'
        : 'Moved $moved files to the private folder');
  }

  Future<void> _exportBackup() async {
    try {
      final file = await exportBackup();
      if (!mounted) return;
      final name = file.path.substring(file.path.lastIndexOf('/') + 1);
      final folder = file.parent.path.substring(file.parent.path.lastIndexOf('/') + 1);
      _say('Backup saved to $folder/$name');
    } catch (e) {
      if (!mounted) return;
      _say("Couldn't write the backup: $e");
    }
  }

  Future<void> _restoreBackup() async {
    List<BackupFile> backups;
    try {
      backups = await findBackups();
    } catch (_) {
      backups = const [];
    }
    if (!mounted) return;
    if (backups.isEmpty) {
      _say(tr('No backup files found. Backups are saved in the Download folder.'));
      return;
    }
    final picked = await showGlassSheet<BackupFile>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(tr('Restore from a backup')),
              subtitle: Text(tr('Playlists and favourites are merged with what is on the phone. '
                  'Everything else is replaced.')),
            ),
            for (final backup in backups.take(20))
              ListTile(
                leading: const Icon(Icons.settings_backup_restore),
                title: Text(backup.name),
                subtitle: Text(backup.error ??
                    '${backup.playlists} playlists · ${backup.stars} favourites · ${_dateText(backup.modified)}'),
                enabled: backup.error == null,
                onTap: () => Navigator.of(context).pop(backup),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final result = await importBackup(File(picked.path));
    if (!mounted) return;
    if (result.error != null) {
      _say(result.error!);
      return;
    }
    final parts = [
      if (result.playlists > 0) '${result.playlists} new playlists',
      if (result.stars > 0) '${result.stars} new favourites',
    ];
    _say(parts.isEmpty
        ? 'Restored. Everything was already on the phone.'
        : 'Restored ${parts.join(' and ')}. Reopen the app to see the restored look settings.');
  }

  String _dateText(DateTime d) =>
      '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  /// Storage and shortcut chips at the top of a storage's main folder.
  Future<void> _openDocuments() async {
    final folder = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => DocumentsPage(roots: _roots)),
    );
    if (folder != null && mounted) {
      _go(folder);
    } else {
      _load(keepScroll: true); // something may have been deleted
    }
  }

  Future<void> _openConverter() async {
    final folder = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => ConverterPage(roots: _roots)),
    );
    if (folder != null && mounted) _go(folder);
  }

  /// Storage, Apps, Documents and folder shortcuts at the top of a storage.
  Widget _shortcuts() {
    final scheme = _theme.colorScheme;
    Widget chip(IconData icon, String label, VoidCallback? onTap, {bool special = false}) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ActionChip(
            avatar: Icon(icon, size: 18, color: special ? scheme.onPrimaryContainer : null),
            label: Text(tr(label)),
            backgroundColor: special ? scheme.primaryContainer : null,
            labelStyle: special ? TextStyle(color: scheme.onPrimaryContainer) : null,
            side: special ? BorderSide.none : null,
            onPressed: onTap,
          ),
        );
    final folders = <(IconData, String, String)>[
      (Icons.download, 'Download', '$_internal/Download'),
      (Icons.camera_alt, 'Camera', '$_internal/DCIM'),
      (Icons.image, 'Pictures', '$_internal/Pictures'),
      (Icons.music_note, 'Music', '$_internal/Music'),
      (Icons.movie, 'Movies', '$_internal/Movies'),
    ];
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          chip(Icons.apps, 'Apps',
              () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AppsPage())),
              special: true),
          chip(Icons.description, 'Documents', _openDocuments, special: true),
          chip(Icons.transform, 'Converter', _openConverter, special: true),
          chip(Icons.storage, 'Storage analyzer', _openStorageAnalyzer, special: true),
          for (final r in _roots)
            chip(r == _internal ? Icons.smartphone : Icons.sd_card, _rootName(r),
                r == _dir ? null : () => _go(r)),
          if (_dir == _internal)
            for (final (icon, label, path) in folders)
              if (Directory(path).existsSync()) chip(icon, label, () => _go(path)),
        ],
      ),
    );
  }

  Widget _tile(Entry e) {
    final sel = _selected.contains(e.path);
    final highlighted = sel || e.path == _revealedFile;
    final cut = _clip != null && _clip!.cut && _clip!.paths.contains(e.path);
    void onTap() => _selecting ? _toggle(e.path) : _open(e);
    void onLong() => _toggle(e.path);
    final subtitle = e.isDir ? fmDate(e.modified) : '${fmSize(e.size)}  ·  ${fmDate(e.modified)}';

    final body = _tileBody(e, sel, highlighted, cut, subtitle, onTap,
        onLong: e.isDir && !_selectMode ? onLong : null);
    // A folder is a place to drop things; a file is a thing to pick up. The
    // tile itself owns no long press, so the drag always wins the gesture and
    // a hold that never moves comes back as the selection it used to be.
    // While Select is on the tile owns no gesture at all, so the sweep across
    // the grid always wins.
    if (_selectMode) return body;
    if (e.isDir) {
      return FolderDropTarget(
        accepts: (paths) =>
            !paths.contains(e.path) && !paths.any((p) => isInside(e.path, p)),
        onDrop: (paths) => _dropInto(e.path, paths),
        child: body,
      );
    }
    final paths = sel && _selected.isNotEmpty ? _selected.toList() : [e.path];
    return DraggableTile(
      paths: paths,
      label: e.name,
      // The same press both selects and lifts: the tile is highlighted while
      // it follows the finger, and stays selected if he puts it back down.
      onLift: () {
        if (!_selected.contains(e.path)) onLong();
      },
      onDraggingChanged: (on) {
        if (!mounted) return;
        setState(() => _dragging = on);
        if (!on) _stopAutoScroll();
      },
      child: body,
    );
  }

  Widget _tileBody(Entry e, bool sel, bool highlighted, bool cut,
      String subtitle, VoidCallback onTap,
      {VoidCallback? onLong}) {
    final scheme = _theme.colorScheme;
    if (_grid) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: onLong,
        child: Opacity(
          opacity: cut ? 0.5 : 1,
          child: Container(
            decoration: BoxDecoration(
              color: highlighted ? scheme.primary.withValues(alpha: 0.25) : null,
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) => FileEntryIcon(
                      entry: e,
                      size: box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(e.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: _theme.textTheme.bodySmall),
              ],
            ),
          ),
        ),
      );
    }
    return Opacity(
      opacity: cut ? 0.5 : 1,
      // Its own Material, so the drop highlight painted around it cannot hide
      // the row's own background or its ink.
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
        selected: highlighted,
        selectedTileColor: scheme.primary.withValues(alpha: 0.15),
        leading: _explorer && !e.isDir
            ? FileTypeBadge(entry: e)
            : FileEntryIcon(entry: e, size: _listIcon),
        title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(tr(subtitle), maxLines: 1, style: _theme.textTheme.bodySmall),
        trailing: _selecting
            ? Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked,
                color: sel ? scheme.primary : null)
            : IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _itemMenu(e)),
        onTap: onTap,
        onLongPress: onLong,
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading && _entries.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!));
    var list = _visible;
    Widget? header = _atRoot ? _rootHeader() : null;
    if (_explorer) {
      // Folders as cards above the files, in the list view.
      final dirs = _grid ? const <Entry>[] : list.where((e) => e.isDir).toList();
      if (!_grid) list = list.where((e) => !e.isDir).toList();
      header = _explorerHeader(dirs, list);
      if (list.isEmpty && dirs.isNotEmpty) {
        // Only folders here: their cards are the whole page.
        return ListView(controller: _sc, children: [header]);
      }
    }
    if (list.isEmpty && header is FilesHome) {
      // The home is taller than the screen, so it scrolls with the note.
      return ListView(controller: _sc, children: [
        header,
        Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text(tr('This folder is empty'))),
        ),
      ]);
    }
    if (list.isEmpty) {
      return Column(
        children: [
          if (header != null) header,
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.folder_off_outlined, size: 56),
                  const SizedBox(height: 8),
                  Text(_query.isNotEmpty ? 'No matches' : 'This folder is empty'),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final bottom = (_clip != null ? 80.0 : 16.0) + MediaQuery.of(context).padding.bottom;
    if (_grid) {
      return DragSelectArea(
        controller: _sc,
        // In Files a long press already lifts a file to drop it in a folder,
        // so the sweep only takes over once Select is on.
        enabled: _selectMode,
        onEnter: _toggle,
        child: CustomScrollView(
        controller: _sc,
        slivers: [
          if (header != null) SliverToBoxAdapter(child: header),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(8, 4, 8, bottom),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: _gridTile,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 0.8,
              ),
              itemCount: list.length,
              itemBuilder: (_, i) =>
                  DragSelectItem(id: list[i].path, child: _tile(list[i])),
            ),
          ),
        ],
        ),
      );
    }
    return ListView.builder(
      controller: _sc,
      padding: EdgeInsets.only(bottom: bottom),
      itemCount: list.length + (header != null ? 1 : 0),
      itemBuilder: (_, i) {
        if (header != null) {
          if (i == 0) return header;
          i--;
        }
        return _tile(list[i]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final clip = _clip;
    return PopScope(
      canPop: !widget.isActive || (!_selecting && !_searching && _atRoot),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selecting) {
          setState(() => _leaveSelection());
        } else if (_searching) {
          setState(() {
            _searching = false;
            _query = '';
          });
        } else {
          _up();
        }
      },
      child: _themed(Scaffold(
        appBar: _appBar(),
        body: Listener(
          onPointerMove: _onDragPointer,
          child: RefreshIndicator(
            onRefresh: () => _load(keepScroll: true),
            child: _body(),
          ),
        ),
        floatingActionButton: clip != null
            ? null
            : _selecting
                ? null
                // Lift it above the app's floating bottom bar.
                : Padding(
                    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
                    child: FloatingActionButton(
                      onPressed: _newFolder,
                      tooltip: tr('New folder'),
                      child: const Icon(Icons.create_new_folder_outlined),
                    ),
                  ),
        bottomNavigationBar: _selecting
            ? null
            : ClipboardBar(destination: _dir, onPaste: _paste),
      )),
    );
  }

  /// The whole page in the chosen look's colours; Classic keeps the app's.
  Widget _themed(Widget page) {
    final palette = _palette;
    if (palette == null) return page;
    return Theme(data: palette.theme(Theme.of(context)), child: page);
  }

  /// A drive's main folder: the chosen look's home, or the classic chips.
  Widget _rootHeader() {
    final palette = _palette;
    if (palette == null || _query.isNotEmpty) return _shortcuts();
    return FilesHome(
      look: filesLookStore.look,
      palette: palette,
      roots: _roots,
      internal: _internal,
      rootName: _rootName,
      actions: FilesHomeActions(
        search: () => openGlobalSearch(context),
        openRoot: (r) {
          if (r != _dir) _go(r);
        },
        openFile: (path) async {
          try {
            final s = await File(path).stat();
            if (mounted) _open(Entry(path, false, s.size, s.modified));
          } catch (_) {}
        },
        photos: () => tabRequest.value = 'photos',
        videos: () => tabRequest.value = 'video',
        music: () => tabRequest.value = 'music',
        documents: _openDocuments,
        downloads: () => _goIfThere('$_internal/Download'),
        camera: () => _goIfThere('$_internal/DCIM'),
        apps: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const AppsPage())),
        converter: _openConverter,
        favourites: () => openFavourites(context),
        private: () =>
            openPrivateFolder(context).then((_) => _load(keepScroll: true)),
        bin: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const TrashPage()))
            .then((_) => _load(keepScroll: true)),
        analyzer: _openStorageAnalyzer,
        backup: _exportBackup,
      ),
    );
  }

  void _goIfThere(String path) {
    if (Directory(path).existsSync()) {
      _go(path);
    } else {
      _say('${baseName(path)} is not on this phone');
    }
  }

  /// Explorer's top of a folder: the path as steps, the sort and view bar,
  /// and the folders as cards.
  Widget _explorerHeader(List<Entry> dirs, List<Entry> files) {
    final scheme = _theme.colorScheme;
    final root = _root;
    final steps = <(String, String)>[
      (root == _internal ? 'Internal' : baseName(root), root),
    ];
    var at = root;
    for (final part in _dir.substring(root.length).split('/').where((s) => s.isNotEmpty)) {
      at = '$at/$part';
      steps.add((part, at));
    }
    final total = _entries.where((e) => !e.isDir).fold<int>(0, (a, e) => a + e.size);
    final small = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilesCrumbs(steps: steps, onTap: _go),
        Container(
          padding: const EdgeInsets.fromLTRB(8, 0, 4, 0),
          decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)))),
          child: Row(children: [
            TextButton.icon(
              onPressed: _pickSort,
              icon: Icon(Icons.sort, size: 16, color: scheme.onSurfaceVariant),
              label: Text(sortLabel(_sort), style: small),
            ),
            const Spacer(),
            Text(tr('${_entries.length} items · ${fmSize(total)}'), style: small),
            IconButton(
              tooltip: _grid ? 'List' : 'Grid',
              icon: Icon(_grid ? Icons.view_list : Icons.grid_view, size: 18),
              onPressed: _toggleGrid,
            ),
          ]),
        ),
        if (dirs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: GridView.count(
              crossAxisCount: _folderColumns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.15,
              children: [
                for (final d in dirs)
                  FolderDropTarget(
                    accepts: (paths) =>
                        !paths.contains(d.path) && !paths.any((p) => isInside(d.path, p)),
                    onDrop: (paths) => _dropInto(d.path, paths),
                    child: FolderCard(
                      entry: d,
                      selected: _selected.contains(d.path),
                      onTap: () => _selecting ? _toggle(d.path) : _open(d),
                      onLongPress: () => _itemMenu(d),
                    ),
                  ),
              ],
            ),
          ),
        if (dirs.isNotEmpty && files.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 2),
            child: Text(tr('FILES'),
                style: small.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.6, fontSize: 12)),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- pieces

/// Loads a video's poster frame. Replaceable in tests.
typedef VideoPosterLoader = Future<Poster> Function(String path);

/// Folder/type icon, or a small preview for photos and videos.
class FileEntryIcon extends StatelessWidget {
  final Entry entry;
  final double size;
  final VideoPosterLoader? poster;
  const FileEntryIcon({super.key, required this.entry, required this.size, this.poster});

  @override
  Widget build(BuildContext context) {
    if (entry.kind == Kind.folder) {
      return FolderIcon(name: entry.name, size: size);
    }
    final (icon, color) = kindLook(entry.kind);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(size * 0.2),
      ),
      child: Icon(icon, color: color, size: size * 0.6),
    );
    if (entry.kind == Kind.image) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.2),
        child: SmartPhoto(
          entry.path,
          fit: BoxFit.cover,
          cacheWidth: (size * MediaQuery.of(context).devicePixelRatio).round(),
          onError: fallback,
        ),
      );
    }
    if (entry.kind != Kind.video) return fallback;
    // A frame from the video instead of the generic movie icon.
    return FutureBuilder<Poster>(
      future: (poster ?? videoPoster)(entry.path),
      builder: (context, snap) {
        final frame = snap.data?.image ?? '';
        if (frame.isEmpty) return fallback;
        return SizedBox(
          width: size,
          height: size,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.2),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.file(
                  File(frame),
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  cacheWidth: (size * MediaQuery.of(context).devicePixelRatio).round(),
                  errorBuilder: (_, __, ___) => fallback,
                ),
                Positioned(
                  left: size * 0.06,
                  bottom: size * 0.06,
                  child: Container(
                    padding: EdgeInsets.all(size * 0.03),
                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                    child: Icon(Icons.play_arrow_rounded, size: size * 0.26, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Details extends StatefulWidget {
  final Entry entry;
  const _Details({required this.entry});

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  (int, int)? _folder; // bytes, files

  @override
  void initState() {
    super.initState();
    if (widget.entry.isDir) {
      folderSize(widget.entry.path).then((r) {
        if (mounted) setState(() => _folder = r);
      });
    }
  }

  Widget _row(String k, String v, {bool copy = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 90, child: Text(tr(k), style: Theme.of(context).textTheme.bodySmall)),
            Expanded(child: SelectableText(v)),
            if (copy)
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy, size: 18),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: v));
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Copied'))));
                },
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final ext = fileExt(e.path);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Details'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            _row(tr('Name'), e.name),
            _row(tr('Path'), e.path, copy: true),
            _row(tr('Type'), e.isDir ? 'Folder' : (ext.isEmpty ? 'File' : '${ext.toUpperCase()} file')),
            if (e.isDir)
              _row(tr('Size'),
                  _folder == null ? 'Calculating...' : '${fmSize(_folder!.$1)}  (${_folder!.$2} files)')
            else
              _row(tr('Size'), '${fmSize(e.size)}  (${e.size} bytes)'),
            _row(tr('Modified'), fmDate(e.modified)),
          ],
        ),
      ),
    );
  }
}
