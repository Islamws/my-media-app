import 'activity_profile.dart';
import 'similar_photos.dart';
import 'open_elsewhere.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:exif/exif.dart';
import 'package:url_launcher/url_launcher.dart';
import 'tab_home.dart';
import 'storage_roots.dart';
import 'package:flutter/material.dart';
import 'selection_bar.dart';
import 'app_look.dart';
import 'diagnostics.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'share_sheet.dart';
import 'auth.dart';
import 'file_ops.dart';
import 'file_clipboard.dart';
import 'sort_order.dart';
import 'sort_sheet.dart';
import 'library.dart' show baseName;
import 'photos_model.dart';

import 'media_view.dart';
import 'nav_bar.dart' show FloatingActionPill, FloatingNavBar, NavItem;
import 'song_actions.dart' show FolderPickerPage, askName;
import 'delete_flow.dart';
import 'drag_select.dart';
import 'favourites.dart';
import 'favourites_page.dart';
import 'trash.dart';
import 'collage_page.dart';
import 'album_grid.dart';
import 'glass_sheet.dart';
import 'photo_compress_sheet.dart';
import 'photo_editor_page.dart';
import 'global_search_page.dart';
import 'peek.dart';
import 'photo_display.dart';
import 'photo_tools.dart';
import 'about_page.dart';
import 'backup.dart';
import 'private_files.dart';
import 'storage_analyzer_page.dart';
import 'app_language.dart' show tr;

export 'photos_model.dart';

/// The names the page has always used for the model's helpers.
bool _isPhoto(String path) => isPhotoPath(path);
String _dirOf(String path) => dirOf(path);



String _fmtDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _fmtSize(int b) {
  if (b >= 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '$b B';
}


/// Which way the photo viewer pages: side to side, as it always was, or up and
/// down if he picks it in the menu. Kept across restarts and applied to the
/// next photo opened.


/// Picking this in the "Edit with" list means the app's own editor.
const _ownEditor = 'this-app';

/// The one way in to editing a photo: a list that starts with the app's own
/// editor, then the editors installed on the phone. The viewer's floating bar,
/// its ⋮ sheet and the album's peek menu all open this same list.
Future<void> editWith(BuildContext context, String path) async {
  // The editors are read before the sheet opens, so it opens at its final
  // size. Fetching them inside the sheet made it open small, jump tall with a
  // spinner and shrink again as the apps arrived.
  List<EditorApp>? apps;
  try {
    apps = await photoEditors().timeout(const Duration(milliseconds: 900));
  } catch (_) {}
  if (!context.mounted) return;
  final choice = await showGlassSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _EditWithSheet(apps: apps),
  );
  if (choice == null || !context.mounted) return;
  if (choice == _ownEditor) {
    await openPhotoEditor(context, path);
    return;
  }
  await editInOtherApps(context, path, pkg: choice.isEmpty ? null : choice);
}

/// The "Edit with" sheet: glass, the app's own editor first and marked as the
/// one to pick, then the phone's editors on a strict four-across grid, then
/// "Other apps..." pinned at the bottom.
class _EditWithSheet extends StatefulWidget {
  /// The phone's editors when they were ready before the sheet opened.
  final List<EditorApp>? apps;
  const _EditWithSheet({this.apps});

  @override
  State<_EditWithSheet> createState() => _EditWithSheetState();
}

class _EditWithSheetState extends State<_EditWithSheet> {
  late List<EditorApp>? _apps = widget.apps;

  @override
  void initState() {
    super.initState();
    // Asked once, never again on a rebuild: a fresh request on every frame
    // of the opening animation is what made the sheet jump.
    if (_apps == null) {
      photoEditors().then((list) {
        if (mounted) setState(() => _apps = list);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return GlassSheet(
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
          child: Builder(
            builder: (ctx) {
              final list = _apps;
              final tiles = [
                for (final a in list ?? const <EditorApp>[])
                  IconTile(
                    label: a.name,
                    icon: a.icon != null
                        ? Image.memory(a.icon!, fit: BoxFit.cover)
                        : ColoredBox(
                            color: scheme.surfaceContainerHighest,
                            child: const Icon(Icons.android, size: 30),
                          ),
                    onTap: () => Navigator.pop(ctx, a.package),
                  ),
              ];
              return Column(mainAxisSize: MainAxisSize.min, children: [
                const SizedBox(height: 8),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(tr('Edit with'),
                      style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                ),
                // The app's own editor, marked as the one to pick.
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Material(
                    color: scheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.pop(ctx, _ownEditor),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: scheme.primary.withValues(alpha: 0.55)),
                        ),
                        child: Row(children: [
                          Container(
                            width: IconGrid.iconSize,
                            height: IconGrid.iconSize,
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(IconGrid.radius),
                            ),
                            child: Icon(Icons.auto_fix_high, color: scheme.primary, size: 28),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Mediora',
                                    style: text.bodyLarge
                                        ?.copyWith(fontWeight: FontWeight.w600)),
                                Text(tr("This app's editor"),
                                    style: text.bodySmall?.copyWith(
                                        color: scheme.onSurface.withValues(alpha: 0.7))),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(tr('Primary'),
                                style: text.labelSmall?.copyWith(color: scheme.primary)),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, color: scheme.onSurface.withValues(alpha: 0.12)),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: list == null
                        ? const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()))
                        : LayoutBuilder(
                            builder: (ctx, box) =>
                                IconGrid(tiles: tiles, maxHeight: box.maxHeight),
                          ),
                  ),
                ),
                Divider(height: 1, color: scheme.onSurface.withValues(alpha: 0.12)),
                // Pinned at the bottom, outside the scroll.
                ListTile(
                  leading: const Icon(Icons.apps),
                  title: Text(tr('Other apps...')),
                  onTap: () => Navigator.pop(ctx, ''),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

/// The one way into the photo editor. The viewer's floating bar, its ⋮ sheet
/// and the album's peek menu all come through here with the same route and the
/// same arguments, so the app has a single editor screen and one result to
/// handle. A saved copy is a new file, so the library is rescanned.
Future<String?> openPhotoEditor(BuildContext context, String path) async {
  final saved = await Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => PhotoEditorPage(path: path)),
  );
  if (saved != null && context.mounted) {
    photoLibrary.scan();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Saved as ${baseName(saved)}'))));
  }
  return saved;
}

/// Albums the user locked (fingerprint) or hid. Saved on the phone.


/// Look of the Photos tab (list/grid, size, shape, order).
final MediaView photoView =
    MediaView('photo_view.json', 'photos', layout: MediaLayout.grid)..order = FolderOrder.newest;

// --------------------------------------------------------------------------
// Shared actions

Future<void> _share(List<String> paths) async {
  if (paths.isEmpty) return;
  await shareFiles(paths);
}

/// Asks, then moves [paths] to the bin. Returns how many were moved.
Future<int> _confirmAndTrash(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return 0;
  return binPaths(
    context,
    paths,
    afterDelete: photoLibrary.remove,
  );
}

/// Small, memory-friendly thumbnail of a photo file.
class _Thumb extends StatelessWidget {
  final String path;
  const _Thumb(this.path);

  @override
  Widget build(BuildContext context) {
    final px = (MediaQuery.of(context).devicePixelRatio * 130).round();
    final placeholder = Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
    );
    final broken = Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.broken_image_outlined),
    );
    return ValueListenableBuilder<int>(
      valueListenable: photoVersion,
      builder: (context, v, _) => RepaintBoundary(
        child: FutureBuilder<String?>(
          key: ValueKey('$path#$v'),
          // A small copy at the tile's own pixel size, made once and kept, so
          // the grid never decodes the full-resolution photo.
          future: thumbOf(path, px),
          // A copy made before is drawn on the first frame, so a tile that is
          // built again (coming back from the viewer) does not blink.
          initialData: displayCopyNow(path, max: px, always: true).$2,
          builder: (context, snap) {
            final file = snap.data;
            if (file == null) {
              if (snap.connectionState != ConnectionState.done) return placeholder;
              // No copy could be made: draw the original at tile size instead.
              return SmartPhoto(path,
                  fit: BoxFit.cover, cacheWidth: px, onError: broken);
            }
            return SmartPhoto(file, fit: BoxFit.cover, onError: broken);
          },
        ),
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
  bool _showHidden = false;
  final Set<String> _unlocked = {}; // locked albums opened this time

  /// Selection mode on with nothing ticked yet, so the Select button can start
  /// it without a long press.
  bool _selectMode = false;
  bool get _selecting => _selectMode || _selected.isNotEmpty;

  /// The photo grid's own scroller: a drag near an edge scrolls it.
  final ScrollController _gridScroll = ScrollController();

  void _toggleSelectMode() => setState(() {
        if (_selecting) {
          _leaveSelection();
        } else {
          _selectMode = true;
        }
      });

  /// Ends selection mode and drops every tick. Called wherever he leaves the
  /// album, so it never follows him into the next one.
  void _leaveSelection() {
    _selectMode = false;
    _selected.clear();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SortPrefs.load().then((_) {
      if (!mounted) return;
      setState(() {
        _sort = SortPrefs.of('photos');
        _albumSort = SortPrefs.of('photosAlbums');
      });
    });
    _check();
    _home = tabHome.listen('photos', () => _openFolder(null));
  }

  late final VoidCallback _home;

  @override
  void dispose() {
    tabHome.removeListener(_home);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PhotosPage old) {
    super.didUpdateWidget(old);
    if (widget.isActive && !old.isActive) _maybeScan();
    // Leaving the tab ends selection mode: it must not be waiting for him.
    if (!widget.isActive && old.isActive && _selecting) {
      setState(_leaveSelection);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !granted) _check();
    // Leaving the app locks locked albums again.
    if (state == AppLifecycleState.paused) {
      final f = openFolder;
      if (f != null && albumPrefs.isLocked(f)) _openFolder(null);
      _unlocked.clear();
    }
  }

  Future<void> _check() async {
    final ok = await Permission.manageExternalStorage.isGranted;
    if (!mounted) return;
    setState(() => granted = ok);
    if (ok) Trash.load();
    _maybeScan();
  }

  void _maybeScan() {
    if (granted && widget.isActive) photoLibrary.open();
  }

  Future<void> _ask() async {
    await Permission.manageExternalStorage.request();
    _check();
  }

  String _query = '';
  bool _searching = false;

  void _openFolder(String? path) => setState(() {
        openFolder = path;
        _leaveSelection();
        _query = '';
        _searching = false;
        if (path == null) _unlocked.clear();
      });

  /// Opens an album, asking for the fingerprint first if it's locked.
  Future<void> _tryOpen(String path) async {
    if (!await _unlock(path)) return;
    _openFolder(path);
  }

  Future<bool> _unlock(String path) async {
    if (!albumPrefs.isLocked(path) || _unlocked.contains(path)) return true;
    if (!await authenticate(context, 'Unlock "${baseName(path)}"')) return false;
    _unlocked.add(path);
    return true;
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  /// Runs a slow job behind a small "working" dialog.
  Future<void> _busy(String label, Future<void> Function() job) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(tr(label))),
          ]),
        ),
      ),
    );
    try {
      await job();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  // ------------------------------------------------------ the page menu

  /// Everything the Photos page can do, in one list, as complete as the Files
  /// menu: the Photos-only entries stay, and the ones that make sense here are
  /// here too. One word a line.
  List<GlassMenuItem<String>> _pageMenuItems() => [
        const GlassMenuItem('search', 'Search', icon: Icons.search),
        GlassMenuItem('sort', 'Sort',
            icon: Icons.sort, detail: sortLabel(_albumSort)),
        const GlassMenuItem('collage', 'Collage',
            icon: Icons.auto_awesome_mosaic_outlined),
        const GlassMenuItem('similar', 'Similar photos',
            icon: Icons.burst_mode_outlined),
        const GlassMenuItem('look', 'Appearance', icon: Icons.palette_outlined),
        GlassMenuItem('view', 'View',
            icon: Icons.tune,
            detail:
                '${photoView.layout == MediaLayout.grid ? 'Grid' : 'List'} · ${(photoView.size * 100).round()}%'),
        const GlassMenuItem.divider(),
        const GlassMenuItem('rescan', 'Rescan', icon: Icons.refresh),
        const GlassMenuItem('bin', 'Bin', icon: Icons.delete_sweep_outlined),
        GlassMenuItem('hidden', 'Show',
            icon: Icons.visibility_outlined, checked: _showHidden),
        const GlassMenuItem('favourites', 'Favorites', icon: Icons.star_border),
        const GlassMenuItem('private', 'Private', icon: Icons.lock_outline),
        const GlassMenuItem.divider(),
        const GlassMenuItem('report', 'Report', icon: Icons.bug_report_outlined),
        const GlassMenuItem('backup', 'Backup', icon: Icons.save_alt),
        const GlassMenuItem('restore', 'Restore',
            icon: Icons.settings_backup_restore),
        const GlassMenuItem.divider(),
        const GlassMenuItem('about', 'About', icon: Icons.info_outline),
      ];

  Future<void> _pageMenuPicked(String pick) async {
    switch (pick) {
      case 'search':
        openGlobalSearch(context);
      case 'sort':
        _pickAlbumSort();
      case 'view':
        showMediaViewSettings(context, photoView, asMenu: true);
      case 'collage':
        _openCollage();
      case 'similar':
        await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SimilarPhotosPage()));
        if (mounted) setState(() {});
      case 'favourites':
        // His photo favourites, not the whole list the Files menu opens.
        openFavourites(context, kind: FavKind.photo);
      case 'private':
        // The pictures in the private folder, after the fingerprint.
        await openPrivateFolder(context, photosOnly: true);
        if (mounted) setState(() {});
      case 'hidden':
        setState(() => _showHidden = !_showHidden);
      case 'rescan':
        photoLibrary.scan();
      case 'bin':
        _openTrash();
      case 'storage':
        await _openStorage();
      case 'backup':
        await _backup();
      case 'restore':
        await _restore();
      case 'report':
        showDiagnostics(context);
      case 'look':
        openAppearance(context);
      case 'about':
        openAbout(context);
    }
  }

  Future<void> _openStorage() async {
    final roots = await findStorageRoots();
    if (!mounted) return;
    if (roots.isEmpty) {
      _snack(tr('No storage to look at'));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => StorageAnalyzerPage(
        roots: roots,
        initialRoot: roots.contains(internalRoot) ? internalRoot : roots.first,
      ),
    ));
  }

  Future<void> _backup() async {
    try {
      final file = await exportBackup();
      if (mounted) _snack('Backed up to ${baseName(file.path)}');
    } catch (e) {
      if (mounted) _snack("Couldn't back up: $e");
    }
  }

  Future<void> _restore() async {
    List<BackupFile> backups;
    try {
      backups = await findBackups();
    } catch (_) {
      backups = const [];
    }
    if (!mounted) return;
    if (backups.isEmpty) {
      _snack(tr('No backups found. They are kept in the Download folder.'));
      return;
    }
    final picked = await showGlassMenu<BackupFile>(
      context: context,
      title: tr('Restore'),
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final b in backups.take(12))
            GlassMenuRow(
              icon: Icons.settings_backup_restore,
              label: b.name,
              detail: b.error ?? '${b.playlists} playlists · ${b.stars} favourites',
              onTap: b.error == null ? () => Navigator.pop(ctx, b) : null,
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final result = await importBackup(File(picked.path));
    if (!mounted) return;
    _snack(result.error ??
        'Restored. Reopen the app to see the restored look settings.');
  }

  // ------------------------------------------------------ album actions

  /// Everything that can be done to an album, in one list. A hold brings it up
  /// as the centred card; the three-dot button inside the album drops it down.
  List<GlassMenuItem<String>> _albumMenuItems(PhotoFolder f) {
    final virtual = f.path == allPhotosKey;
    final locked = albumPrefs.isLocked(f.path);
    final hidden = albumPrefs.isHidden(f.path);
    final pinned = albumPrefs.isPinned(f.path);
    return [
      GlassMenuItem('sort', 'Sort', icon: Icons.sort, detail: sortLabel(_sort)),
      const GlassMenuItem('bin', 'Bin', icon: Icons.delete_sweep_outlined),
      GlassMenuItem('view', 'View',
          icon: Icons.tune,
          detail:
              'Icon size ${(photoView.size * 100).round()}% · ${photoView.layout == MediaLayout.grid ? 'Grid' : 'List'}'),
      if (!virtual) const GlassMenuItem.divider(),
      if (!virtual) ...[
        GlassMenuItem('pin', pinned ? 'Unpin' : 'Pin',
            icon: pinned ? Icons.push_pin : Icons.push_pin_outlined),
        const GlassMenuItem('rename', 'Rename',
            icon: Icons.drive_file_rename_outline),
        const GlassMenuItem('copy', 'Copy', icon: Icons.copy),
        const GlassMenuItem('move', 'Cut', icon: Icons.drive_file_move_outline),
        GlassMenuItem('lock', locked ? 'Unlock' : 'Lock',
            icon: locked ? Icons.lock_open : Icons.fingerprint),
        GlassMenuItem('hide', hidden ? 'Unhide' : 'Hide',
            icon: hidden ? Icons.visibility : Icons.visibility_off_outlined),
        const GlassMenuItem('share', 'Share', icon: Icons.share),
        const GlassMenuItem('delete', 'Delete',
            icon: Icons.delete_outline, danger: true),
      ],
    ];
  }

  /// The hold: the album menu as a card in the middle of the screen.
  Future<void> _albumMenu(PhotoFolder f) async {
    if (!await _unlock(f.path) || !mounted) return;
    final pick = await showGlassMenu<String>(
      context: context,
      header: ListTile(
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox.square(dimension: 40, child: _albumThumb(f)),
        ),
        title:
            Text(folderLabel(f.path), maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(tr('${f.photos.length} photos')),
      ),
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: glassMenuRows(
            ctx, _albumMenuItems(f), (v) => Navigator.pop(ctx, v)),
      ),
    );
    if (pick == null || !mounted) return;
    await _albumPicked(f, pick);
  }

  /// What a line of the album menu does, whichever way the menu was opened.
  Future<void> _albumPicked(PhotoFolder f, String pick) async {
    final locked = albumPrefs.isLocked(f.path);
    final hidden = albumPrefs.isHidden(f.path);
    final pinned = albumPrefs.isPinned(f.path);
    switch (pick) {
      case 'sort':
        _pickSort();
      case 'bin':
        _openTrash();
      case 'view':
        showMediaViewSettings(context, photoView, asMenu: true);
      case 'pin':
        albumPrefs.setPinned(f.path, !pinned);
        _snack(pinned ? 'Unpinned' : 'Pinned to the top');
      case 'rename':
        await _renameAlbum(f);
      case 'copy':
      case 'move':
        await _copyMoveAlbum(f, move: pick == 'move');
      case 'lock':
        if (locked) {
          albumPrefs.setLocked(f.path, false);
          _snack(tr('Lock removed'));
        } else if (await authenticate(context, 'Lock "${baseName(f.path)}"')) {
          albumPrefs.setLocked(f.path, true);
          if (openFolder == f.path) _unlocked.add(f.path);
          _snack(tr('Album locked. It will ask for your fingerprint to open.'));
        }
      case 'hide':
        albumPrefs.setHidden(f.path, !hidden);
        if (!hidden) {
          if (openFolder == f.path) _openFolder(null);
          _snack(tr('Album hidden. Show it again from ⋮ ▸ Hidden.'));
        } else {
          _snack(tr('Album visible again'));
        }
      case 'share':
        _share([for (final p in f.photos) p.path]);
      case 'delete':
        await _deleteAlbum(f);
    }
  }

  Future<void> _renameAlbum(PhotoFolder f) async {
    final name = await askName(context, 'Rename album', baseName(f.path), 'Rename');
    if (name == null || name == baseName(f.path)) return;
    try {
      final to = await renameTo(f.path, name);
      _afterAlbumMoved(f.path, to);
      _snack(tr('Renamed'));
    } on FileSystemException catch (e) {
      _snack(e.message.isNotEmpty ? e.message : tr("Couldn't rename"));
    }
  }

  void _afterAlbumMoved(String from, String to) {
    photoLibrary.forgetTree(from);
    photoLibrary.addTree(to);
    albumPrefs.moved(from, to);
    if (_unlocked.remove(from)) _unlocked.add(to);
    if (openFolder == from) setState(() => openFolder = to);
  }

  Future<void> _copyMoveAlbum(PhotoFolder f, {required bool move}) async {
    final parent = _dirOf(f.path);
    final dest = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => FolderPickerPage(start: parent, action: move ? 'Move here' : 'Copy here'),
    ));
    if (dest == null || !mounted) return;
    if (move && dest == parent) {
      _snack("It's already in this folder");
      return;
    }
    String? problem;
    await _busy(move ? 'Moving...' : 'Copying...', () async {
      try {
        if (move) {
          final to = await moveInto(f.path, dest);
          _afterAlbumMoved(f.path, to);
        } else {
          final to = await copyInto(f.path, dest);
          await photoLibrary.addTree(to);
        }
      } on FileSystemException catch (e) {
        problem = e.message;
      } catch (e) {
        problem = '$e';
      }
    });
    _snack(problem == null
        ? (move ? 'Album moved to ${baseName(dest)}' : 'Album copied to ${baseName(dest)}')
        : (move ? "Couldn't move: $problem" : "Couldn't copy: $problem"));
  }

  Future<void> _deleteAlbum(PhotoFolder f) async {
    // Only photos inside? Then the whole folder goes; otherwise just the
    // photos, so other files (documents, videos…) are kept.
    var others = 0;
    try {
      for (final e in Directory(f.path).listSync(followLinks: false)) {
        if (!(e is File && _isPhoto(e.path))) others++;
      }
    } catch (_) {}
    await _busy(tr('Deleting...'), () async {
      if (others == 0) {
        try {
          await Trash.moveToTrash(f.path);
          photoLibrary.forgetTree(f.path);
          albumPrefs.removed(f.path);
        } catch (_) {}
      } else {
        for (final p in [...f.photos]) {
          try {
            await Trash.moveToTrash(p.path);
            photoLibrary.remove(p.path);
          } catch (_) {}
        }
      }
    });
    if (openFolder == f.path) _openFolder(null);
  }

  // ------------------------------------------------------ photo actions

  /// Puts the selection on the one shared clipboard. Cut moves, Copy leaves
  /// the original; nothing happens until a Paste.
  void _clipPhotos({required bool move}) {
    final paths = _selected.toList();
    clipFiles(paths, cut: move);
    setState(() => _leaveSelection());
    final n = fileClipboard.value?.paths.length ?? 0;
    _snack('$n ${n == 1 ? 'item' : 'items'} ready to ${move ? 'move' : 'copy'}');
  }

  /// Pastes the clipboard into [dest], then tells the library what changed so
  /// a photo that left an album stops showing there.
  Future<void> _pastePhotos(String dest) async {
    if (fileClipboard.value == null) return;
    final cut = fileClipboard.value!.cut;
    final report = await pasteClipboardInto(context, dest);
    if (!mounted) return;
    for (final pair in report.pairs) {
      if (cut) photoLibrary.remove(pair.key);
      photoLibrary.add(pair.value);
    }
    await photoLibrary.scan();
    if (!mounted) return;
    if (report.pasted.isEmpty) {
      _snack(report.notes.isEmpty
          ? 'Nothing was pasted'
          : report.notes.first);
      return;
    }
    final verb = cut ? 'moved' : 'copied';
    _snack(report.ok
        ? '${report.pasted.length} $verb to ${baseName(dest)}'
        : '${report.pasted.length} $verb, ${report.notes.length} skipped');
  }

  /// Opens the viewer on [photo] inside [folder].
  Future<void> _openPhotoInViewer(BuildContext context, PhotoFolder folder, PhotoFile photo) async {
    // The same order the grid is showing, so swiping on from the opened photo
    // walks the album the way he sees it.
    final shown = _ordered(folder);
    final index = shown.indexWhere((f) => f.path == photo.path);
    await warmViewerPhoto(context, photo.path);
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PhotoViewerPage(
        photos: shown,
        index: index < 0 ? 0 : index,
      ),
    ));
  }

  /// Hands the photo to another app that can open it.
  Future<void> _openPhotoWithApp(String path) async {
    final result = await openAnyFile(path);
    if (!mounted) return;
    if (result.done == false) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(result.noApp
                ? 'No other app on this phone can open it'
                : "Couldn't open: ${result.message}")));
    }
  }

  /// The album's ⋮ menu: the bin, and the album's own options.
  SortOrder _sort = defaultSort;

  // Pinch on the albums grid changes the tile size; the column count follows.

  // Paging: the grid holds the tiles he can reach and grows as he scrolls, so a
  // folder of thousands of photos opens on the first screen instead of putting
  // every tile in the list at once.
  static const int _pageStep = 200;
  int _pageLimit = _pageStep;
  String _pageKey = '';
  // The order of the albums on the Photos page itself, remembered separately
  // from the order of the photos inside an album.
  SortOrder _albumSort = defaultSort;

  /// The order of the albums themselves, from the Photos page, without
  /// opening a folder first.
  Future<void> _pickAlbumSort() async {
    final picked = await showSortSheet(context, current: _albumSort, asMenu: true, options: const [
      SortOrder.nameNatural,
      SortOrder.newest,
      SortOrder.oldest,
      SortOrder.largest,
      SortOrder.smallest,
    ]);
    if (picked == null || !mounted) return;
    setState(() => _albumSort = picked);
    await SortPrefs.set('photosAlbums', picked);
  }

  Future<void> _pickSort() async {
    final picked = await showSortSheet(context, current: _sort, asMenu: true, options: const [
      SortOrder.nameNatural,
      SortOrder.newest,
      SortOrder.oldest,
      SortOrder.largest,
      SortOrder.smallest,
    ]);
    if (picked == null || !mounted) return;
    setState(() => _sort = picked);
    SortPrefs.set('photos', picked);
  }

  /// The album's photos in the order he chose, as the model holds them.
  List<PhotoFile> _ordered(PhotoFolder folder) =>
      photoLibrary.orderedIn(folder, _sort);

  Future<void> _renamePhoto(String path) async {
    final name = await askName(context, 'Rename photo', baseName(path), 'Rename');
    if (name == null || name == baseName(path)) return;
    try {
      final to = await renameTo(path, name);
      photoLibrary.remove(path);
      await photoLibrary.add(to);
      if (mounted) setState(() => _leaveSelection());
    } on FileSystemException catch (e) {
      _snack(e.message.isNotEmpty ? e.message : tr("Couldn't rename"));
    }
  }

  Widget _albumThumb(PhotoFolder f) {
    if (albumPrefs.isLocked(f.path) && !_unlocked.contains(f.path)) {
      final scheme = Theme.of(context).colorScheme;
      return Container(
        color: scheme.surfaceContainerHighest,
        child: LayoutBuilder(
          builder: (_, box) => Icon(Icons.lock, color: scheme.primary,
              size: (box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight) * 0.4),
        ),
      );
    }
    return _Thumb(f.photos.first.path);
  }

  Widget _albumName(PhotoFolder f, TextStyle? style) => Row(
        children: [
          if (albumPrefs.isPinned(f.path)) const Padding(
              padding: EdgeInsets.only(right: 4), child: Icon(Icons.push_pin, size: 14)),
          if (albumPrefs.isLocked(f.path)) const Padding(
              padding: EdgeInsets.only(right: 4), child: Icon(Icons.lock, size: 14)),
          if (albumPrefs.isHidden(f.path)) const Padding(
              padding: EdgeInsets.only(right: 4), child: Icon(Icons.visibility_off, size: 14)),
          Flexible(child: Text(f.path == allPhotosKey ? 'All photos' : folderLabel(f.path), maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
        ],
      );

  void _toggle(String path) => setState(() {
        if (!_selected.remove(path)) _selected.add(path);
      });

  Future<void> _deleteSelected() async {
    await _confirmAndTrash(context, _selected.toList());
    if (mounted) setState(() => _leaveSelection());
  }

  void _openTrash() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TrashPage()),
    );
  }

  /// Collage maker: every photo he can see, so locked and hidden albums stay
  /// out of it the same way they stay out of the album list.
  void _openCollage() {
    final paths = <String>[
      for (final f in photoLibrary.folders)
        if (!albumPrefs.isLocked(f.path) && !albumPrefs.isHidden(f.path))
          for (final p in f.photos) p.path
    ];
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CollagePage(
          photos: paths,
          onSaved: (p) => photoLibrary.add(p),
        ),
      ),
    );
  }

  String? _sortedFor;
  List<PhotoFolder>? _sortedCache;

  /// The albums as the grid shows them: pinned first, then the phone's own
  /// folders, then the rest in the order he chose. Worked out once per library
  /// change, not on every build.
  List<PhotoFolder> _sorted(List<PhotoFolder> folders) {
    final key = '${photoLibrary.revision}|${_albumSort.name}|'
        '${albumPrefs.pinned.join(',')}';
    if (_sortedFor == key) return _sortedCache!;
    final pins = albumPrefs.pinned;
    final pinned = [
      for (final p in pins)
        ...folders.where((f) => f.path == p),
    ];
    final system = [
      for (final f in folders)
        if (!pins.contains(f.path) && systemRank(f.path) != null) f
    ]..sort((a, b) => systemRank(a.path)!.compareTo(systemRank(b.path)!));
    final list = [
      for (final f in folders)
        if (!pins.contains(f.path) && systemRank(f.path) == null) f
    ];
    int bytes(PhotoFolder f) => f.photos.fold(0, (n, p) => n + p.size);
    // What he picks in Sort on this page wins; the older view setting is what
    // an untouched page still uses.
    switch (_albumSort) {
      case SortOrder.newest:
        list.sort((a, b) => b.latest.compareTo(a.latest));
      case SortOrder.oldest:
        list.sort((a, b) => a.latest.compareTo(b.latest));
      case SortOrder.largest:
        list.sort((a, b) => bytes(b).compareTo(bytes(a)));
      case SortOrder.smallest:
        list.sort((a, b) => bytes(a).compareTo(bytes(b)));
      case SortOrder.nameNatural || SortOrder.longest || SortOrder.type:
        switch (photoView.order) {
          case FolderOrder.name:
            list.sort((a, b) => naturalCompare(baseName(a.path), baseName(b.path)));
          case FolderOrder.count:
            list.sort((a, b) => b.photos.length.compareTo(a.photos.length));
          case FolderOrder.newest:
            list.sort((a, b) => b.latest.compareTo(a.latest));
        }
    }
    final result = [...pinned, ...system, ...list];
    _sortedFor = key;
    _sortedCache = result;
    return result;
  }

  String _allPhotosKey() => '${photoLibrary.revision}|$_showHidden|'
      '${albumPrefs.locked.join(',')}|${albumPrefs.hidden.join(',')}';

  String? _allPhotosFor;
  PhotoFolder? _allPhotosCache;

  /// Every photo from the visible, unlocked albums, newest first. Worked out
  /// once for a given library and set of hidden or locked albums, not on every
  /// build: on a phone with thousands of photos this is the expensive one.
  PhotoFolder? _allPhotos() {
    final key = _allPhotosKey();
    if (_allPhotosFor == key) return _allPhotosCache;
    final photos = [
      for (final f in photoLibrary.folders)
        if (!albumPrefs.isLocked(f.path) && (_showHidden || !albumPrefs.isHidden(f.path)))
          ...f.photos
    ]..sort((a, b) => b.modified.compareTo(a.modified));
    _allPhotosFor = key;
    _allPhotosCache = photos.isEmpty ? null : PhotoFolder(allPhotosKey, photos);
    return _allPhotosCache;
  }

  Widget _folderGrid(List<PhotoFolder> all) {
    final v = photoView;
    if (all.isEmpty) {
      return Center(
        child: Text(
            photoLibrary.scanning ? 'Looking for photos...' : 'No photos found'),
      );
    }
    final everything = _allPhotos();
    final folders = [
      if (everything != null) everything,
      ..._sorted([
        for (final f in all)
          if (_showHidden || !albumPrefs.isHidden(f.path)) f
      ]),
    ];
    if (folders.isEmpty) {
      return Center(child: Text(tr('All albums are hidden. ⋮ ▸ Show hidden')));
    }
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
              child: SizedBox.square(dimension: s, child: _albumThumb(f)),
            ),
            title: _albumName(f, null),
            subtitle: Text('${f.photos.length} photos • ${f.path == allPhotosKey ? 'every album' : f.path}',
                maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => _tryOpen(f.path),
            onLongPress: f.path == allPhotosKey ? null : () => _albumMenu(f),
          );
        },
      );
    }
    // A fixed grid of equal tiles: the same width in every column, the same
    // gap everywhere, nothing past the page padding, and a pinch changes how
    // many columns fit.
    return AlbumGrid(
      count: folders.length,
      bottomInset: bottom,
      // One icon size for the whole tab: the same value the folder grid uses.
      size: v.size,
      onSize: (x) => photoView.update((v) => v.size = x),
      tileBuilder: (context, i, tileWidth) {
        final f = folders[i];
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _tryOpen(f.path),
          onLongPress: f.path == allPhotosKey ? null : () => _albumMenu(f),
          child: AlbumTile(
            width: tileWidth,
            radius: v.radiusFor(tileWidth),
            picture: _albumThumb(f),
            name: _albumName(f, t.titleSmall),
            count: Text(tr('${f.photos.length} photos'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall),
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
    void peek(PhotoFile p) {
      showMediaPeek(context,
          path: p.path,
          title: baseName(p.path),
          subtitle: '${_fmtSize(p.size)} · ${_fmtDate(p.modified)}',
          // The same five a video gets, in the same order; the first one is
          // the only difference between the two cards.
          actions: [
            PeekAction(Icons.fullscreen, 'Open',
                () => _openPhotoInViewer(context, folder, p)),
            PeekAction(Icons.share_outlined, 'Share', () => _share([p.path])),
            PeekAction(Icons.drive_file_rename_outline, 'Rename',
                () => _renamePhoto(p.path)),
            PeekAction(Icons.delete_outline, 'Delete',
                () => _confirmAndTrash(context, [p.path]),
                danger: true),
          ],
          more: [
            PeekAction(Icons.edit_outlined, 'Edit',
                () => editWith(context, p.path)),
            PeekAction(Icons.open_in_new, 'Open with',
                () => _openPhotoWithApp(p.path)),
            PeekAction(Icons.wallpaper, 'Wallpaper',
                () => setAsWallpaper(context, p.path)),
            PeekAction(Icons.picture_as_pdf_outlined, 'PDF',
                () => photosToPdf(context, [p.path])),
            PeekAction(
                favourites.has(p.path) ? Icons.star : Icons.star_border,
                'Favourite',
                () => toggleFavourite(context, p.path, kind: FavKind.photo)),
            PeekAction(Icons.info_outline, 'Details',
                () => showFileDetails(context, p.path)),
          ]);
    }

    // The tile he taps is the picture that opens. The grid draws _ordered, so
    // indexing into the album's own list here opened a different photo
    // entirely, and the viewer swiped through the wrong order too.
    final shown = _ordered(folder);
    final pageKey = '${folder.path}#${_sort.name}';
    if (pageKey != _pageKey) {
      _pageKey = pageKey;
      _pageLimit = _pageStep;
    }
    final paged = pagedPhotos(shown, _pageLimit);
    bool grow(ScrollNotification n) {
      if (shown.length <= _pageLimit) return false;
      if (n.metrics.axis != Axis.vertical) return false;
      if (n.metrics.pixels < n.metrics.maxScrollExtent - 800) return false;
      setState(() => _pageLimit += _pageStep);
      return false;
    }
    Future<void> open(int i) async {
      final target = viewerTargetFor(shown, i);
      if (_selecting) {
        _toggle(shown[i].path);
      } else {
        await warmViewerPhoto(context, target.photos[target.index].path);
        if (!context.mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              PhotoViewerPage(photos: target.photos, index: target.index),
        ));
      }
    }

    if (v.layout == MediaLayout.list) {
      final s = v.listIcon;
      return NotificationListener<ScrollNotification>(
        onNotification: grow,
        child: ListView.builder(
        padding: EdgeInsets.only(bottom: 12 + bottom),
        itemCount: paged.length,
        itemBuilder: (context, i) {
          final p = paged[i];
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
            onLongPress: () => _selecting ? _toggle(p.path) : peek(p),
          );
        },
        ),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: grow,
      child: DragSelectArea(
        controller: _gridScroll,
        // Only inside selection mode: a hold outside it is the peek card.
        enabled: _selecting,
        onEnter: _toggle,
        child: GridView.builder(
      controller: _gridScroll,
      padding: EdgeInsets.fromLTRB(gap, gap, gap, gap + bottom),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: tile,
        mainAxisSpacing: gap,
        crossAxisSpacing: gap,
      ),
      itemCount: paged.length,
      itemBuilder: (context, i) {
        final photo = paged[i];
        final path = photo.path;
        final sel = _selected.contains(path);
        // Outside selection mode a long press does what it always did: the
        // peek card. Once selection is on, the hold belongs to the drag and
        // everything the finger passes over is ticked.
        return DragSelectItem(
          id: path,
          child: GestureDetector(
          onLongPress: _selecting ? null : () => peek(photo),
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
        ),
        );
      },
        ),
      ),
    );
  }

  /// The buttons shown in the bar above the tabs while selecting.
  List<SelAction> _selActions(PhotoFolder folder) {
    final all = _selected.length == folder.photos.length;
    return [
      SelAction(all ? Icons.deselect : Icons.select_all, all ? 'None' : 'Select all', () => setState(() {
            if (all) {
              _leaveSelection();
            } else {
              _selected.addAll(folder.photos.map((p) => p.path));
            }
          })),
      SelAction(Icons.copy, 'Copy', () => _clipPhotos(move: false)),
      SelAction(Icons.content_cut, 'Cut', () => _clipPhotos(move: true)),
      SelAction(Icons.share_outlined, 'Share', () => _share(_selected.toList())),
      SelAction(Icons.delete_outline, 'Delete', _deleteSelected, danger: true),
      SelAction(Icons.picture_as_pdf_outlined, 'PDF', () => _pdfSelected(folder)),
      SelAction(Icons.compress, 'Compress', _compressSelected),
      SelAction(Icons.visibility_off_outlined, 'Hide', _hideSelected),
      if (_selected.length == 1)
        SelAction(Icons.drive_file_rename_outline, 'Rename', () => _renamePhoto(_selected.first)),
    ];
  }

  /// Makes smaller copies of everything selected, next to the originals.
  Future<void> _compressSelected() async {
    final list = _selected.toList();
    if (list.isEmpty) return;
    await startPhotoCompress(context, list, onDone: () {
      if (mounted) setState(() {});
    });
    if (mounted && _selected.isNotEmpty) setState(_leaveSelection);
  }

  /// PDF pages follow the order the photos have on screen.
  void _pdfSelected(PhotoFolder folder) {
    final order = [for (final p in folder.photos) if (_selected.contains(p.path)) p.path];
    photosToPdf(context, order);
  }

  Future<void> _hideSelected() async {
    final list = _selected.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(list.length == 1 ? 'Hide this photo?' : 'Hide ${list.length} photos?'),
        content: Text(tr('They will disappear from your albums and from other gallery apps. '
            'Find them in Photos → ⋮ → Hidden (opens with your fingerprint).')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Hide'))),
        ],
      ),
    );
    if (ok != true) return;
    var n = 0;
    for (final p in list) {
      try {
        await HiddenPhotos.hide(p);
        photoLibrary.remove(p);
        n++;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _leaveSelection());
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(n == list.length ? '$n hidden' : "${list.length - n} couldn't be hidden")));
  }

  PreferredSizeWidget _bar(PhotoFolder? folder) {
    final inFolder = folder != null;
    selectionBars.set('photos', _selecting && inFolder ? _selActions(folder) : null);
    if (_selecting && inFolder) {
      return AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(() => _leaveSelection()),
        ),
        title: Text(tr('${_selected.length} selected')),
        actions: const [ReportAction()],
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
      title: inFolder && folder.path == allPhotosKey && _searching
          ? SizedBox(
              height: 40,
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: tr('Search by name (e.g. IMG_2024, Screenshot)'),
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
          : inFolder && folder.path == allPhotosKey
          ? PathTitle(top: 'Photos/  ·  ${folder.photos.length} photos', main: 'All photos')
          : inFolder
          ? PathTitle(top: 'Photos/Albums/', main: folderLabel(folder.path))
          : PathTitle(top: 'Photos  ·  $total photos', main: 'Albums'),
      actions: [
        const ReportAction(),
        if (inFolder)
          IconButton(
            icon: Icon(_selecting ? Icons.check_box : Icons.check_box_outlined),
            tooltip: _selecting ? 'Stop selecting' : 'Select',
            onPressed: _toggleSelectMode,
          ),
        if (inFolder && folder.path == allPhotosKey)
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: tr('Search everything'),
            onPressed: () => openGlobalSearch(context),
          )
        else if (inFolder)
          // A three-dot button drops its menu down; a hold brings up the card.
          GlassMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: tr('More'),
            itemBuilder: (ctx) => glassMenuEntries(ctx, _albumMenuItems(folder)),
            onSelected: (v) => _albumPicked(folder, v),
          )
        else
          GlassMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: tr('More'),
            itemBuilder: (ctx) => glassMenuEntries(ctx, _pageMenuItems()),
            onSelected: _pageMenuPicked,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!granted) {
      return Column(children: [
        AppBar(
            automaticallyImplyLeading: false,
            title: Text(tr('Photos')),
            actions: const [ReportAction()]),
        Expanded(child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.photo_library, size: 64),
              const SizedBox(height: 16),
              Text(tr('To find your photos, allow access to all files.'),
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
      listenable: Listenable.merge([photoLibrary, photoView, albumPrefs]),
      builder: (context, _) {
        photoView.folder = openFolder ?? '';
        PhotoFolder? folder;
        if (openFolder == allPhotosKey) {
          final all = _allPhotos();
          if (all != null) {
            final q = _query.trim().toLowerCase();
            folder = q.isEmpty
                ? all
                : PhotoFolder(allPhotosKey,
                    [for (final p in all.photos) if (baseName(p.path).toLowerCase().contains(q)) p]);
          }
        } else {
          for (final f in photoLibrary.folders) {
            if (f.path == openFolder) folder = f;
          }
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
              setState(() => _leaveSelection());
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
                    ? (folder.photos.isEmpty
                        ? Center(child: Text(tr('No photos match')))
                        : _photoGrid(folder))
                    : _folderGrid(photoLibrary.folders),
              ),
              ClipboardBar(
                destination: inFolder ? openFolder : null,
                onPaste: () async {
                  final dest = openFolder;
                  if (dest == null || dest == allPhotosKey) {
                    _snack(tr('Open a folder first, then Paste'));
                    return;
                  }
                  await _pastePhotos(dest);
                },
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
  bool _vertical = ViewerPrefs.vertical;
  late final List<PhotoFile> _photos = widget.photos;
  late PageController _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  bool _showBars = true;
  bool _zoomed = false;
  /// The pointers on screen right now, by id. A count that only ever goes up
  /// on a missed "up" would lock the pager, which is exactly the "it only
  /// works on the third swipe" report.
  final Set<int> _pointers = {};
  final Map<int, Offset> _at = {};
  double _pinchStart = 0;
  double _pinchBase = 1;
  bool get _twoFingers => _pointers.length >= 2;
  Timer? _slideshow;
  final Map<String, TransformationController> _zoom = {};

  @override
  void initState() {
    super.initState();
    photoNotes.load();
    // The remembered swipe direction, applied to this photo and the ones after
    // it.
    ViewerPrefs.load().then((_) {
      if (mounted && _vertical != ViewerPrefs.vertical) {
        setState(() => _vertical = ViewerPrefs.vertical);
      }
    });
    if (_photos.isNotEmpty) activityProfile.record('Photos', baseName(_photos[_index].path), opened: true);
    // Read the phone's editors now, so "Edit with" opens at once.
    photoEditors();
  }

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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tr('Slideshow started - tap to stop')),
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
    _dropCurrent();
  }

  Future<void> _rotate() async {
    final deg = await askRotation(context);
    if (deg == null || !mounted) return;
    final path = _photos[_index].path;
    if (await rotatePhoto(context, path, deg) && mounted) {
      _zoom[path]?.value = Matrix4.identity();
      setState(() => _zoomed = false);
    }
  }

  Future<void> _hide() async {
    final photo = _photos[_index];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Hide this photo?')),
        content: Text(tr('It will disappear from your albums and from other gallery apps. '
            'Find it in Photos → ⋮ → Hidden (opens with your fingerprint).')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Hide'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await HiddenPhotos.hide(photo.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Couldn't hide it: $e")));
      }
      return;
    }
    photoLibrary.remove(photo.path);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Photo hidden'))));
    _dropCurrent();
  }

  /// Takes the current photo out of the pager (after delete or hide).
  void _dropCurrent() {
    if (_photos.length == 1) {
      Navigator.of(context).pop();
      return;
    }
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

  Future<void> _more() async {
    final path = _photos[_index].path;
    await photoNotes.load();
    await favourites.load();
    if (!mounted) return;
    final hasNote = photoNotes.of(path) != null;
    // Opens from the More button: in the bottom right corner, just above the
    // bar, rather than over the middle of the photo.
    final bottom = MediaQuery.paddingOf(context).bottom +
        FloatingNavBar.insets.vertical +
        FloatingNavBar.height +
        8;
    final v = await showGlassMenu<String>(
      context: context,
      alignment: Alignment.bottomRight,
      margin: EdgeInsets.fromLTRB(24, 48, 16, bottom),
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        // One word a line. A row that is a switch says what it is set to on
        // its second line, so its name stays a single word.
        for (final (id, icon, label, detail) in [
          ('edit', Icons.edit_outlined, 'Edit', null),
          ('wall', Icons.wallpaper, 'Wallpaper', null),
          ('note', Icons.sticky_note_2_outlined, 'Note', hasNote ? 'Has a note' : null),
          ('pdf', Icons.picture_as_pdf_outlined, 'PDF', null),
          ('hide', Icons.visibility_off_outlined, 'Hide', null),
          ('info', Icons.info_outline, 'Details', null),
          ('show', Icons.slideshow, 'Slideshow', null),
          (
            'axis',
            _vertical ? Icons.swap_horiz : Icons.swap_vert,
            'Swipe',
            _vertical ? 'Up and down' : 'Side to side'
          ),
          (
            'star',
            favourites.has(path) ? Icons.star : Icons.star_border,
            'Favourite',
            null
          ),
        ])
          GlassMenuRow(
            icon: icon,
            label: label,
            detail: detail,
            onTap: () => Navigator.pop(ctx, id),
          ),
      ]),
    );
    if (!mounted) return;
    switch (v) {
      case 'star':
        await toggleFavourite(context, path, kind: FavKind.photo);
      case 'edit':
        await editWith(context, path);
      case 'wall':
        setAsWallpaper(context, path);
      case 'note':
        await editPhotoNote(context, path);
        if (mounted) setState(() {});
      case 'pdf':
        photosToPdf(context, [path]);
      case 'hide':
        _hide();
      case 'info':
        _showInfo();
      case 'show':
        _startSlideshow();
      case 'axis':
        setState(() => _vertical = !_vertical);
        ViewerPrefs.vertical = _vertical;
        ViewerPrefs.save();
    }
  }

  /// A pinch is two fingers, and only two: one finger must always belong to
  /// the pager. The zoom widget's own recogniser could not tell the difference,
  /// which is why it used to steal the swipe, so the pinch is done here.
  void _pointerDown(PointerDownEvent e) {
    _at[e.pointer] = e.position;
    if (_pointers.add(e.pointer)) {
      if (_at.length == 2) {
        final d = (_at.values.first - _at.values.last).distance;
        _pinchStart = d;
        _pinchBase = _zoomFor(_photos[_index].path).value.getMaxScaleOnAxis();
      }
      setState(() {});
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    if (!_at.containsKey(e.pointer)) return;
    _at[e.pointer] = e.position;
    if (_at.length < 2 || _pinchStart < 1) return;
    final a = _at.values.toList();
    final d = (a[0] - a[1]).distance;
    final target = (_pinchBase * d / _pinchStart).clamp(1.0, 6.0);
    final c = _zoomFor(_photos[_index].path);
    final current = c.value.getMaxScaleOnAxis();
    if (current <= 0) return;
    final focal = (a[0] + a[1]) / 2;
    final m = c.value.clone()
      ..translate(focal.dx, focal.dy)
      ..scale(target / current)
      ..translate(-focal.dx, -focal.dy);
    c.value = m;
    final z = target > 1.01;
    if (z != _zoomed) setState(() => _zoomed = z);
  }

  void _pointerUp(int id) {
    _at.remove(id);
    if (_at.length < 2) _pinchStart = 0;
    if (_pointers.remove(id)) setState(() {});
  }

  /// Lets go of the drag: snaps to the nearest photo, or on to the next one
  /// when the finger was moving fast, which is what a swipe is.
  void _settlePage(double velocity) {
    if (!_pages.hasClients) return;
    final page = _pages.page ?? _index.toDouble();
    var target = page.round();
    if (velocity < -300) target = page.floor() + 1;
    if (velocity > 300) target = page.ceil() - 1;
    target = target.clamp(0, _photos.length - 1);
    _pages.animateToPage(target,
        duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
  }

  void _showInfo() {
    showGlassSheet(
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
            onPointerDown: _pointerDown,
            onPointerMove: _pointerMove,
            onPointerUp: (e) => _pointerUp(e.pointer),
            onPointerCancel: (e) => _pointerUp(e.pointer),
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                // Only when the photo is at its own size: a zoomed photo pans
                // instead of turning the page.
                onHorizontalDragStart:
                    _zoomed || _twoFingers || _vertical ? null : (_) {},
                onHorizontalDragUpdate: _zoomed || _twoFingers || _vertical
                    ? null
                    : (d) => _pages.jumpTo((_pages.offset - d.delta.dx)
                        .clamp(0.0, _pages.position.maxScrollExtent)),
                onHorizontalDragEnd: _zoomed || _twoFingers || _vertical
                    ? null
                    : (d) => _settlePage(d.primaryVelocity ?? 0),
                onVerticalDragStart:
                    _zoomed || _twoFingers || !_vertical ? null : (_) {},
                onVerticalDragUpdate: _zoomed || _twoFingers || !_vertical
                    ? null
                    : (d) => _pages.jumpTo(
                        (_pages.offset - d.delta.dy).clamp(0.0, _pages.position.maxScrollExtent)),
                onVerticalDragEnd: _zoomed || _twoFingers || !_vertical
                    ? null
                    : (d) => _settlePage(d.primaryVelocity ?? 0),
                child: PageView.builder(
                key: ObjectKey(_pages),
                controller: _pages,
                // Side to side by default; up and down if he picks it in the
                // viewer's menu.
                scrollDirection: _vertical ? Axis.vertical : Axis.horizontal,
                // The pager never competes in the gesture arena: the photo's
                // own zoom and pan recognisers used to win a sideways drag,
                // which is why a swipe only worked on the third try. Dragging
                // is handled above and moves the pager itself.
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _photos.length,
                onPageChanged: (i) {
                  activityProfile.record('Photos', baseName(_photos[i].path), opened: true);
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
                    // Opaque, because the photo underneath takes no pointers
                    // until it is zoomed: taps still have to reach this.
                    behavior: HitTestBehavior.opaque,
                    onTap: _onTap,
                    onDoubleTapDown: (d) => tapAt = d,
                    onDoubleTap: () => _onDoubleTap(path, tapAt, box.biggest),
                    // At its own size the photo takes no gestures at all, so
                    // nothing can win the sideways drag before the pager.
                    // Once it is zoomed it takes them all, and pans.
                    child: IgnorePointer(
                      ignoring: !_zoomed,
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
                          child: SmartPhoto(
                            path,
                            key: ValueKey('$path#${photoVersion.value}'),
                            fit: BoxFit.contain,
                            placeholder: Colors.transparent,
                            // Decode near screen size to keep memory reasonable.
                            cacheWidth: viewerDecodeWidth(context),
                            onError: Center(
                              child: Text(tr("Can't open this photo"),
                                  style: TextStyle(color: Colors.white70)),
                            ),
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
              child: SafeArea(
                top: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListenableBuilder(
                    listenable: photoNotes,
                    builder: (context, _) {
                      final note = photoNotes.of(photo.path);
                      if (note == null) return const SizedBox.shrink();
                      return GestureDetector(
                        onTap: () => editPhotoNote(context, photo.path),
                        child: Container(
                          width: double.infinity,
                          margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Icon(Icons.sticky_note_2_outlined, color: Colors.white70, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(note,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 14)),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                  Padding(
                    padding: FloatingNavBar.insets,
                    child: FloatingActionPill(
                      items: const [
                        NavItem(Icons.share, Icons.share, 'Share'),
                        NavItem(Icons.auto_fix_high, Icons.auto_fix_high, 'Edit'),
                        NavItem(Icons.rotate_right, Icons.rotate_right, 'Rotate'),
                        NavItem(Icons.delete_outline, Icons.delete_outline, 'Delete'),
                        NavItem(Icons.more_horiz, Icons.more_horiz, 'More'),
                      ],
                      onTap: (i) {
                        switch (i) {
                          case 0: _share([photo.path]);
                          case 1: editWith(context, photo.path);
                          case 2: _rotate();
                          case 3: _delete();
                          case 4: _more();
                        }
                      },
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ],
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
  double? _lat, _lon;

  /// Shows where the photo was taken in the phone's map app, or in Google
  /// Maps on the web when no map app takes it.
  Future<void> _openMap() async {
    final lat = _lat, lon = _lon;
    if (lat == null || lon == null) return;
    final opened = await launchUrl(Uri.parse(photoMapUri(lat, lon)),
            mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (opened) return;
    await launchUrl(Uri.parse(photoMapWebUrl(lat, lon)),
            mode: LaunchMode.externalApplication)
        .catchError((_) => false);
  }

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
        _lat = lat;
        _lon = lon;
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
            child: Text(tr(k), style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(child: SelectableText(v)),
          if (copy)
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy, size: 18),
              tooltip: tr('Copy'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: v));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('Copied'))),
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
            Text(tr('Details'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            _row(tr('Name'), name),
            _row(tr('Path'), p.path, copy: true),
            _row(tr('Size'), '${_fmtSize(p.size)}  (${p.size} bytes)'),
            if (_w != null && _h != null)
              _row(tr('Resolution'),
                  '$_w × $_h  (${(_w! * _h! / 1e6).toStringAsFixed(1)} MP)'),
            _row(tr('Type'), type),
            _row(tr('Modified'), _fmtDate(p.modified)),
            for (final e in _exif.entries)
              _row(e.key, e.value, copy: e.key == 'Location'),
            if (_lat != null && _lon != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.map_outlined),
                  label: Text(tr('Show on map')),
                  onPressed: _openMap,
                ),
              ),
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

  /// The bin has no selection mode of its own; it just drops the ticks.
  void _leaveSelection() => _selected.clear();

  @override
  void initState() {
    super.initState();
    Trash.load().then((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(text))));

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
    setState(() => _leaveSelection());
    _snack(ok == list.length
        ? (ok == 1 ? 'Restored' : '$ok items restored')
        : "${list.length - ok} item(s) couldn't be restored");
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(title)),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(action)),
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
    setState(() => _leaveSelection());
    _snack(many ? '${list.length} items deleted' : 'Deleted');
  }

  Future<void> _empty() async {
    if (Trash.entries.isEmpty) return;
    if (!await _confirm('Empty Recycle Bin?',
        'All ${Trash.entries.length} items will be deleted forever.', 'Empty')) {
      return;
    }
    await Trash.empty();
    if (mounted) setState(() => _leaveSelection());
  }

  void _openItem(TrashEntry e) {
    showGlassSheet(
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
                        child: SmartPhoto(e.trashPath,
                            fit: BoxFit.contain,
                            cacheWidth: 1200,
                            onError: const Icon(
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
              Text(tr('From: ${_dirOf(e.originalPath)}'),
                  style: Theme.of(ctx).textTheme.bodySmall),
              Text(tr('Deleted ${_fmtDate(e.deletedAt)} · ${e.daysLeft} days left'),
                  style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.delete_forever),
                      label: Text(tr('Delete forever')),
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
                      label: Text(tr('Restore')),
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
                onPressed: () => setState(() => _leaveSelection()),
              )
            : null,
        title: Text(selecting ? '${_selected.length} selected' : 'Recycle Bin'),
        actions: selecting
            ? null
            : [
                if (items.isNotEmpty)
                  TextButton(onPressed: _empty, child: Text(tr('Empty'))),
              ],
      ),
      bottomNavigationBar: selecting
          ? BottomSelectionPill(actions: [
              SelAction(
                  _selected.length == items.length ? Icons.deselect : Icons.select_all,
                  _selected.length == items.length ? 'None' : 'Select all',
                  () => setState(() {
                        if (_selected.length == items.length) {
                          _leaveSelection();
                        } else {
                          _selected.addAll(items);
                        }
                      })),
              SelAction(Icons.restore, 'Restore', () => _restore(_selected.toList())),
              SelAction(Icons.delete_forever, 'Delete forever', () => _deleteForever(_selected.toList()),
                  danger: true),
            ])
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.delete_outline, size: 64),
                      SizedBox(height: 12),
                      Text(tr('Recycle Bin is empty')),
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
                                      tr('${e.daysLeft} days'),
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

/// The address that opens a map app at a photo's place.
String photoMapUri(double lat, double lon) {
  final at = '${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}';
  return 'geo:$at?q=$at';
}

/// The same place in Google Maps on the web.
String photoMapWebUrl(double lat, double lon) =>
    'https://www.google.com/maps/search/?api=1&query=${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}';
