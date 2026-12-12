import 'dart:io';
import 'dart:isolate';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'converter.dart' show sourceTypeOf;
import 'converter_page.dart' show startConvert;
import 'file_manager_page.dart' show Kind, kindLook, fmSize, fmDate, fileExt;
import 'file_ops.dart' show copyInto, moveInto;
import 'library.dart' show baseName;
import 'selection_bar.dart' show SelAction, BottomSelectionPill;
import 'trash.dart';

/// One tab on the Documents screen.
class DocCategory {
  final String label;
  final Kind kind; // for the icon and colour
  final Set<String> exts;
  const DocCategory(this.label, this.kind, this.exts);
}

const docCategories = [
  DocCategory('PDF', Kind.pdf, {'pdf'}),
  DocCategory('Word', Kind.doc, {'doc', 'docx', 'odt', 'rtf'}),
  DocCategory('Excel', Kind.sheet, {'xls', 'xlsx', 'ods', 'csv'}),
  DocCategory('PowerPoint', Kind.slides, {'ppt', 'pptx', 'odp'}),
  DocCategory('Text', Kind.text, {'txt', 'md', 'json', 'xml', 'log', 'html', 'htm', 'srt'}),
  DocCategory('eBooks', Kind.doc, {'epub', 'mobi', 'azw3', 'fb2'}),
  DocCategory('Archives', Kind.archive, {'zip', 'rar', '7z', 'tar', 'gz'}),
  DocCategory('APK files', Kind.apk, {'apk', 'apks', 'xapk'}),
];

class DocFile {
  final String path;
  final int size;
  final DateTime modified;
  final int cat; // index into docCategories
  DocFile(this.path, this.size, this.modified, this.cat);
  String get name => baseName(path);
  String get folder => path.substring(0, path.lastIndexOf('/'));
}

/// Files taken with Copy / Cut, waiting for a folder to go to.
class _Clip {
  final List<String> paths;
  final bool cut;
  const _Clip(this.paths, this.cut);
}

/// Walks every storage root (in a background isolate, so the screen stays
/// smooth) and returns all documents found.
Future<List<DocFile>> scanDocuments(List<String> roots) async {
  final byExt = <String, int>{
    for (var i = 0; i < docCategories.length; i++)
      for (final e in docCategories[i].exts) e: i,
  };
  final raw = await Isolate.run(() {
    final out = <(String, int, int, int)>[];
    final stack = [...roots];
    while (stack.isNotEmpty) {
      final dir = stack.removeLast();
      List<FileSystemEntity> items;
      try {
        items = Directory(dir).listSync(followLinks: false);
      } catch (_) {
        continue;
      }
      for (final e in items) {
        final name = e.path.substring(e.path.lastIndexOf('/') + 1);
        if (name.startsWith('.')) continue; // hidden + our Recycle Bin
        if (e is Directory) {
          if (e.path.endsWith('/Android/data') || e.path.endsWith('/Android/obb')) continue;
          stack.add(e.path);
        } else if (e is File) {
          final dot = name.lastIndexOf('.');
          if (dot <= 0) continue;
          final cat = byExt[name.substring(dot + 1).toLowerCase()];
          if (cat == null) continue;
          try {
            final s = e.statSync();
            out.add((e.path, s.size, s.modified.millisecondsSinceEpoch, cat));
          } catch (_) {}
        }
      }
    }
    return out;
  });
  return [
    for (final (p, size, ms, cat) in raw)
      DocFile(p, size, DateTime.fromMillisecondsSinceEpoch(ms), cat),
  ];
}

/// Kept between visits so the screen opens instantly the second time.
List<DocFile>? _cache;

enum _DocSort { newest, name, largest }

/// Every document on the phone, split into tabs by type.
/// Pops with a folder path when the user picks "Show in folder".
class DocumentsPage extends StatefulWidget {
  final List<String> roots;
  const DocumentsPage({super.key, required this.roots});

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage>
    with SingleTickerProviderStateMixin {
  List<DocFile>? _docs = _cache;
  bool _scanning = false;
  _DocSort _sort = _DocSort.newest;
  bool _searching = false;
  String _query = '';
  late final TabController _tabs;
  final Set<String> _selected = {};
  _Clip? _clip;

  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: docCategories.length, vsync: this);
    _tabs.addListener(() {
      if (mounted) setState(() {}); // the selection bar follows the tab
    });
    _scan();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    try {
      final docs = await scanDocuments(widget.roots);
      _cache = docs;
      if (mounted) setState(() => _docs = docs);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  List<DocFile> _inCat(int cat) {
    final list = (_docs ?? [])
        .where((d) => d.cat == cat && (_query.isEmpty || d.name.toLowerCase().contains(_query)))
        .toList();
    switch (_sort) {
      case _DocSort.newest:
        list.sort((a, b) => b.modified.compareTo(a.modified));
      case _DocSort.name:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _DocSort.largest:
        list.sort((a, b) => b.size.compareTo(a.size));
    }
    return list;
  }

  void _snack(String t, {bool brief = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        duration: brief ? const Duration(milliseconds: 500) : const Duration(seconds: 4),
      ));
  }

  /// A blocking spinner while files are copied or moved.
  Future<T> _busy<T>(String label, Future<T> Function() job) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const SizedBox(
                width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 16),
            Expanded(child: Text(label)),
          ]),
        ),
      ),
    );
    try {
      return await job();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  Future<void> _open(DocFile d) async {
    final r = await OpenFilex.open(d.path);
    if (!mounted) return;
    if (r.type == ResultType.noAppToOpen) {
      _snack('No app on this phone can open ${fileExt(d.path).toUpperCase()} files');
    } else if (r.type != ResultType.done) {
      _snack("Couldn't open: ${r.message}");
    }
  }

  Future<void> _delete(DocFile d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${d.name}"?'),
        content: Text('It will go to the Recycle Bin for ${Trash.keepDays} days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Trash.moveToTrash(d.path);
      setState(() {
        _docs = [..._docs!]..remove(d);
        _cache = _docs;
      });
      _snack('Moved to Recycle Bin', brief: true);
    } catch (_) {
      _snack("Couldn't delete");
    }
  }

  // ---------------------------------------------------- selecting many

  void _toggle(String path) => setState(() {
        if (!_selected.remove(path)) _selected.add(path);
      });

  void _share(List<String> paths) {
    SharePlus.instance.share(ShareParams(files: [for (final p in paths) XFile(p)]));
  }

  Future<void> _deleteSelected(List<String> paths) async {
    final many = paths.length > 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(many ? 'Delete ${paths.length} files?' : 'Delete "${baseName(paths.first)}"?'),
        content: Text('They will go to the Recycle Bin, where you can restore them '
            'for ${Trash.keepDays} days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    var moved = 0;
    await _busy('Deleting...', () async {
      for (final p in paths) {
        try {
          await Trash.moveToTrash(p);
          moved++;
        } catch (_) {}
      }
    });
    if (!mounted) return;
    setState(() {
      _docs = [
        for (final d in _docs ?? const <DocFile>[])
          if (!paths.contains(d.path)) d
      ];
      _cache = _docs;
      _selected.clear();
    });
    _snack(moved == paths.length
        ? (many ? '$moved files moved to Recycle Bin' : 'Moved to Recycle Bin')
        : "${paths.length - moved} file(s) couldn't be deleted",
        brief: moved == paths.length);
  }

  void _copyOrCut(bool cut) {
    setState(() {
      _clip = _Clip(_selected.toList(), cut);
      _selected.clear();
    });
    _snack(cut
        ? 'Now tap Paste and pick the folder to move to'
        : 'Now tap Paste and pick the folder to copy to');
  }

  Future<void> _paste() async {
    final clip = _clip;
    if (clip == null) return;
    final dest = await showDialog<String>(
      context: context,
      builder: (_) => _FolderPicker(
        start: widget.roots.isNotEmpty ? widget.roots.first : '/',
        roots: widget.roots,
      ),
    );
    if (dest == null || !mounted) return;
    var done = 0;
    String? problem;
    await _busy(clip.cut ? 'Moving...' : 'Copying...', () async {
      for (final p in clip.paths) {
        try {
          clip.cut ? await moveInto(p, dest) : await copyInto(p, dest);
          done++;
        } on FileSystemException catch (e) {
          problem = e.message;
        } catch (_) {}
      }
    });
    if (!mounted) return;
    setState(() => _clip = null);
    await _scan();
    if (!mounted) return;
    final verb = clip.cut ? 'moved' : 'copied';
    _snack(done == clip.paths.length
        ? '$done file(s) $verb to ${baseName(dest)}'
        : '${clip.paths.length - done} file(s) not $verb${problem != null ? ': $problem' : ''}',
        brief: done == clip.paths.length);
  }

  void _menu(DocFile d) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) {
        Widget item(IconData icon, String label, VoidCallback onTap) => ListTile(
              leading: Icon(icon),
              title: Text(label),
              onTap: () {
                Navigator.pop(ctx);
                onTap();
              },
            );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: _DocIcon(docCategories[d.cat].kind),
                title: Text(d.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${fmSize(d.size)}  ·  ${fmDate(d.modified)}\n${d.folder}'),
                isThreeLine: true,
              ),
              const Divider(height: 1),
              item(Icons.open_in_new, 'Open', () => _open(d)),
              if (sourceTypeOf(d.path) != null)
                item(Icons.transform, 'Convert to images',
                    () => startConvert(context, d.path, onShowFolder: (f) => Navigator.of(context).pop(f))),
              item(Icons.share, 'Share', () => _share([d.path])),
              item(Icons.copy, 'Copy', () {
                setState(() => _clip = _Clip([d.path], false));
                _snack('Now tap Paste and pick the folder to copy to');
              }),
              item(Icons.content_cut, 'Cut', () {
                setState(() => _clip = _Clip([d.path], true));
                _snack('Now tap Paste and pick the folder to move to');
              }),
              item(Icons.folder_open, 'Show in folder', () => Navigator.of(context).pop(d.folder)),
              item(Icons.delete_outline, 'Delete', () => _delete(d)),
            ],
          ),
        );
      },
    );
  }

  Widget _tab(int cat) {
    final list = _inCat(cat);
    if (list.isEmpty) {
      return Center(
        child: _docs == null || _scanning
            ? const CircularProgressIndicator()
            : Text(_query.isEmpty ? 'No ${docCategories[cat].label} files' : 'No matches'),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: EdgeInsets.only(bottom: 16 + MediaQuery.of(context).padding.bottom),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final d = list[i];
        final sel = _selected.contains(d.path);
        return ListTile(
          selected: sel,
          selectedTileColor: scheme.primary.withValues(alpha: 0.15),
          leading: _selecting
              ? Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: sel ? scheme.primary : scheme.onSurfaceVariant)
              : _DocIcon(docCategories[d.cat].kind),
          title: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '${fmSize(d.size)}  ·  ${fmDate(d.modified)}  ·  ${baseName(d.folder)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: _selecting
              ? null
              : IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(d)),
          onTap: () => _selecting ? _toggle(d.path) : _open(d),
          onLongPress: () => _toggle(d.path),
        );
      },
    );
  }

  /// The buttons shown while selecting, matching the Files screen.
  List<SelAction> _selActions() {
    final visible = _inCat(_tabs.index).map((d) => d.path).toList();
    final all = visible.isNotEmpty && _selected.containsAll(visible);
    final one = _selected.length == 1 ? _selected.first : null;
    return [
      SelAction(all ? Icons.deselect : Icons.select_all, all ? 'None' : 'Select all', () {
        setState(() {
          all ? _selected.clear() : _selected.addAll(visible);
        });
      }),
      SelAction(Icons.copy, 'Copy', () => _copyOrCut(false)),
      SelAction(Icons.content_cut, 'Cut', () => _copyOrCut(true)),
      SelAction(Icons.share_outlined, 'Share', () => _share(_selected.toList())),
      SelAction(Icons.delete_outline, 'Delete', () => _deleteSelected(_selected.toList()),
          danger: true),
      if (one != null)
        SelAction(Icons.folder_open, 'Show in folder',
            () => Navigator.of(context).pop(one.substring(0, one.lastIndexOf('/')))),
    ];
  }

  PreferredSizeWidget _appBar() {
    return AppBar(
      title: _searching
          ? TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              decoration:
                  const InputDecoration(hintText: 'Search documents', border: InputBorder.none),
            )
          : const Text('Documents'),
      actions: [
        IconButton(
          icon: Icon(_searching ? Icons.close : Icons.search),
          onPressed: () => setState(() {
            _searching = !_searching;
            _query = '';
          }),
        ),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Scan again',
          onPressed: _scanning ? null : _scan,
        ),
        PopupMenuButton<_DocSort>(
          icon: const Icon(Icons.sort),
          onSelected: (s) => setState(() => _sort = s),
          itemBuilder: (_) => [
            for (final (s, label) in [
              (_DocSort.newest, 'Newest first'),
              (_DocSort.name, 'By name'),
              (_DocSort.largest, 'Largest first'),
            ])
              CheckedPopupMenuItem(value: s, checked: _sort == s, child: Text(label)),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final counts = List.filled(docCategories.length, 0);
    for (final d in _docs ?? const <DocFile>[]) {
      if (_query.isEmpty || d.name.toLowerCase().contains(_query)) counts[d.cat]++;
    }
    final clip = _clip;
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) setState(() => _selected.clear());
      },
      child: Scaffold(
        appBar: _selecting
            ? AppBar(
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _selected.clear()),
                ),
                title: Text('${_selected.length} selected'),
              )
            : _appBar(),
        body: Column(
          children: [
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                for (var i = 0; i < docCategories.length; i++)
                  Tab(
                      text: _docs == null
                          ? docCategories[i].label
                          : '${docCategories[i].label} (${counts[i]})'),
              ],
            ),
            SizedBox(height: 2, child: _scanning ? const LinearProgressIndicator() : null),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [for (var i = 0; i < docCategories.length; i++) _tab(i)],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _selecting
            ? BottomSelectionPill(actions: _selActions())
            : clip == null
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${clip.paths.length} file(s) ready to ${clip.cut ? 'move' : 'copy'}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() => _clip = null),
                            child: const Text('Cancel'),
                          ),
                          FilledButton.icon(
                            onPressed: _paste,
                            icon: const Icon(Icons.content_paste, size: 18),
                            label: const Text('Paste'),
                          ),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }
}

/// Picks the folder that pasted files go into.
class _FolderPicker extends StatefulWidget {
  final String start;
  final List<String> roots;
  const _FolderPicker({required this.start, required this.roots});

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  late String _dir = widget.start;

  List<String> _subfolders() {
    try {
      final list = Directory(_dir)
          .listSync(followLinks: false)
          .whereType<Directory>()
          .map((d) => d.path)
          .where((p) {
            final n = baseName(p);
            return !n.startsWith('.') &&
                !p.endsWith('/Android/data') &&
                !p.endsWith('/Android/obb');
          })
          .toList()
        ..sort((a, b) => baseName(a).toLowerCase().compareTo(baseName(b).toLowerCase()));
      return list;
    } catch (_) {
      return const [];
    }
  }

  bool get _canUp => _dir.contains('/') && !widget.roots.contains(_dir);

  void _up() {
    final cut = _dir.lastIndexOf('/');
    if (cut <= 0) return;
    setState(() => _dir = _dir.substring(0, cut));
  }

  @override
  Widget build(BuildContext context) {
    final subs = _subfolders();
    return AlertDialog(
      title: const Text('Paste into'),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: SizedBox(
        width: double.maxFinite,
        height: 320,
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: 'Up one folder',
                  onPressed: _canUp ? _up : null,
                ),
                Expanded(
                  child: Text(
                    _dir,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: subs.isEmpty
                  ? const Center(child: Text('No folders here'))
                  : ListView.builder(
                      itemCount: subs.length,
                      itemBuilder: (_, i) => ListTile(
                        leading: const Icon(Icons.folder_outlined),
                        title: Text(baseName(subs[i]), maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => setState(() => _dir = subs[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _dir), child: const Text('Paste here')),
      ],
    );
  }
}

class _DocIcon extends StatelessWidget {
  final Kind kind;
  const _DocIcon(this.kind);

  @override
  Widget build(BuildContext context) {
    final (icon, color) = kindLook(kind);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, color: color, size: 26),
    );
  }
}
