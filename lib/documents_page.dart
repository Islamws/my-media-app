import 'dart:io';
import 'dart:isolate';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'converter.dart' show sourceTypeOf;
import 'converter_page.dart' show startConvert;
import 'file_manager_page.dart' show Kind, kindLook, fmSize, fmDate, fileExt;
import 'library.dart' show baseName;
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

class _DocumentsPageState extends State<DocumentsPage> {
  List<DocFile>? _docs = _cache;
  bool _scanning = false;
  _DocSort _sort = _DocSort.newest;
  bool _searching = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scan();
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

  void _snack(String t) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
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
      _snack('Moved to Recycle Bin');
    } catch (_) {
      _snack("Couldn't delete");
    }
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
              item(Icons.share, 'Share',
                  () => SharePlus.instance.share(ShareParams(files: [XFile(d.path)]))),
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
    return ListView.builder(
      padding: EdgeInsets.only(bottom: 16 + MediaQuery.of(context).padding.bottom),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final d = list[i];
        return ListTile(
          leading: _DocIcon(docCategories[d.cat].kind),
          title: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '${fmSize(d.size)}  ·  ${fmDate(d.modified)}  ·  ${baseName(d.folder)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(d)),
          onTap: () => _open(d),
          onLongPress: () => _menu(d),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final counts = List.filled(docCategories.length, 0);
    for (final d in _docs ?? const <DocFile>[]) {
      if (_query.isEmpty || d.name.toLowerCase().contains(_query)) counts[d.cat]++;
    }
    return DefaultTabController(
      length: docCategories.length,
      child: Scaffold(
        appBar: AppBar(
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
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(50),
            child: Column(
              children: [
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    for (var i = 0; i < docCategories.length; i++)
                      Tab(text: _docs == null ? docCategories[i].label : '${docCategories[i].label} (${counts[i]})'),
                  ],
                ),
                SizedBox(height: 2, child: _scanning ? const LinearProgressIndicator() : null),
              ],
            ),
          ),
        ),
        body: TabBarView(
          children: [for (var i = 0; i < docCategories.length; i++) _tab(i)],
        ),
      ),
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
