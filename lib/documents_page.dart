import 'diagnostics.dart';
import 'open_elsewhere.dart';
import 'dart:io';
import 'global_search_page.dart';
import 'office_page.dart';
import 'dart:isolate';
import 'package:flutter/material.dart';
import 'share_sheet.dart';
import 'converter.dart' show sourceTypeOf;
import 'converter_page.dart' show startConvert;
import 'file_manager_page.dart' show Kind, kindLook, fmSize, fmDate, fileExt;
import 'file_clipboard.dart';
import 'library.dart' show baseName;
import 'selection_bar.dart' show SelAction, BottomSelectionPill;
import 'delete_flow.dart';
import 'trash.dart';
import 'glass_sheet.dart';
import 'pdf_reader_page.dart';
import 'app_language.dart' show tr;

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
  late final TabController _tabs;
  final Set<String> _selected = {};
  FileClip? get _clip => fileClipboard.value;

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
        .where((d) => d.cat == cat)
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
        content: Text(tr(t)),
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
            Expanded(child: Text(tr(label))),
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
    // A PDF is read inside the app, as it is from any folder in Files. Handing
    // it to Android's chooser offered Mediora itself, and Mediora drops a file
    // that comes from its own provider, so picking it there opened nothing.
    if (fileExt(d.path).toLowerCase() == 'pdf') {
      await PdfReaderPage.open(context, d.path);
      return;
    }
    if (canPreviewOffice(d.path)) {
      await openOfficeFile(context, d.path);
      return;
    }
    final r = await openAnyFile(d.path);
    if (!mounted) return;
    if (r.noApp) {
      _snack('No app on this phone can open ${fileExt(d.path).toUpperCase()} files');
    } else if (r.done == false) {
      _snack("Couldn't open: ${r.message}");
    }
  }

  /// The chooser, for when he wants another app on purpose.
  Future<void> _openElsewhere(DocFile d) async {
    final r = await openAnyFile(d.path);
    if (!mounted) return;
    if (r.noApp) {
      _snack('No other app on this phone can open ${fileExt(d.path).toUpperCase()} files');
    } else if (r.done == false) {
      _snack("Couldn't open: ${r.message}");
    }
  }

  Future<void> _delete(DocFile d) async {
    await binPaths(
      context,
      [d.path],
      afterDelete: (_) {
        setState(() {
          _docs = [..._docs!]..remove(d);
          _cache = _docs;
        });
      },
    );
  }

  // ---------------------------------------------------- selecting many

  void _toggle(String path) => setState(() {
        if (!_selected.remove(path)) _selected.add(path);
      });

  void _share(List<String> paths) {
    shareFiles(paths);
  }

  Future<void> _deleteSelected(List<String> paths) async {
    // No question and no message: straight to the Recycle Bin.
    await _busy(tr('Deleting...'), () async {
      for (final p in paths) {
        try {
          await Trash.moveToTrash(p);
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
  }

  void _copyOrCut(bool cut) {
    clipFiles(_selected.toList(), cut: cut);
    setState(() => _selected.clear());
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
    final report = await pasteWithProgress(context, dest);
    if (!mounted) return;
    setState(() {});
    await _scan();
    if (!mounted) return;
    final verb = clip.cut ? 'moved' : 'copied';
    final done = report.pasted.length;
    _snack(report.ok
        ? '$done file(s) $verb to ${baseName(dest)}'
        : '$done $verb, ${report.notes.length} not: ${report.notes.first}',
        brief: report.ok);
  }

  void _menu(DocFile d) {
    showGlassSheet(
      context: context,
      builder: (ctx) {
        Widget item(IconData icon, String label, VoidCallback onTap) => ListTile(
              leading: Icon(icon),
              title: Text(tr(label)),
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
              if (fileExt(d.path).toLowerCase() == 'pdf')
                item(Icons.apps, 'Open in another app', () => _openElsewhere(d)),
              if (sourceTypeOf(d.path) != null)
                item(Icons.transform, 'Convert to images',
                    () => startConvert(context, d.path, onShowFolder: (f) => Navigator.of(context).pop(f))),
              item(Icons.share, 'Share', () => _share([d.path])),
              item(Icons.copy, 'Copy', () {
                clipFiles([d.path], cut: false);
                _snack(tr('Copied. Open the folder you want and tap Paste'));
              }),
              item(Icons.content_cut, 'Cut', () {
                clipFiles([d.path], cut: true);
                _snack(tr('Cut. Open the folder you want and tap Paste'));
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
            : Text(tr('No ${docCategories[cat].label} files')),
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
      title: Text(tr('Documents')),
      actions: [
const ReportAction(),
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: tr('Search everything'),
          onPressed: () => openGlobalSearch(context),
        ),
        GlassMenuButton<String>(
          tooltip: tr('More'),
          icon: const Icon(Icons.more_vert),
          onSelected: (v) {
            switch (v) {
              case 'newest':
                setState(() => _sort = _DocSort.newest);
              case 'name':
                setState(() => _sort = _DocSort.name);
              case 'largest':
                setState(() => _sort = _DocSort.largest);
              case 'rescan':
                if (!_scanning) _scan();
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
                value: 'newest',
                checked: _sort == _DocSort.newest,
                child: Text(tr('Newest first'))),
            CheckedPopupMenuItem(
                value: 'name',
                checked: _sort == _DocSort.name,
                child: Text(tr('By name'))),
            CheckedPopupMenuItem(
                value: 'largest',
                checked: _sort == _DocSort.largest,
                child: Text(tr('Largest first'))),
            const PopupMenuDivider(),
            PopupMenuItem(
                value: 'rescan',
                child: ListTile(
                    leading: Icon(Icons.refresh), title: Text(tr('Scan again')))),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final counts = List.filled(docCategories.length, 0);
    for (final d in _docs ?? const <DocFile>[]) {
      counts[d.cat]++;
    }
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) setState(() => _selected.clear());
      },
      child: Scaffold(
        appBar: _selecting
            ? AppBar(
        actions: [
          const ReportAction(),
        ],
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _selected.clear()),
                ),
                title: Text(tr('${_selected.length} selected')),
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
            : ClipboardBar(onPaste: _paste),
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
      title: Text(tr('Paste into')),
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
                  tooltip: tr('Up one folder'),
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
                  ? Center(child: Text(tr('No folders here')))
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
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(context, _dir), child: Text(tr('Paste here'))),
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
