import 'diagnostics.dart';
import 'open_elsewhere.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'auth.dart';
import 'library.dart';
import 'music_ui.dart';
import 'photos_model.dart' show isPhotoPath;
import 'app_language.dart' show tr;

final _native = const MethodChannel('allinone/photo');

/// One file kept in the private folder, with where it came from so it can go
/// back there.
class PrivateEntry {
  final String path; // inside the private folder
  final String original; // where it was before
  final DateTime added;
  final int bytes;

  PrivateEntry(this.path, this.original, this.added, this.bytes);

  String get name => baseName(path).replaceFirst(RegExp(r'^\d+_'), '');

  Map<String, dynamic> toJson() => {
        'path': path,
        'original': original,
        'added': added.toIso8601String(),
        'bytes': bytes,
      };

  factory PrivateEntry.fromJson(Map j) => PrivateEntry(
        j['path'] as String,
        (j['original'] ?? '') as String,
        DateTime.tryParse((j['added'] ?? '') as String) ?? DateTime.now(),
        (j['bytes'] as num?)?.toInt() ?? 0,
      );
}

/// A folder of files that only opens after the fingerprint or the phone's PIN.
/// The files live inside the app's own storage, so no gallery, file browser or
/// other app on the phone can list them.
class PrivateFiles {
  static final List<PrivateEntry> entries = []; // newest first
  static Directory? _dir;
  static bool _loaded = false;

  static Future<Directory> dir() async {
    final existing = _dir;
    if (existing != null) return existing;
    final base = await getApplicationSupportDirectory();
    final folder = Directory('${base.path}/private');
    if (!await folder.exists()) await folder.create(recursive: true);
    return _dir = folder;
  }

  static Future<File> _index() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}/private_index.json');
  }

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _index();
      if (await file.exists()) {
        final list = jsonDecode(await file.readAsString()) as List;
        entries
          ..clear()
          ..addAll([for (final j in list) PrivateEntry.fromJson(j as Map)]);
      }
    } catch (_) {}
    entries.removeWhere((e) => !File(e.path).existsSync());
    entries.sort((a, b) => b.added.compareTo(a.added));
    await _save();
  }

  static Future<void> _save() async {
    try {
      final file = await _index();
      await file.writeAsString(jsonEncode([for (final e in entries) e.toJson()]));
    } catch (_) {}
  }

  static int get totalBytes => entries.fold(0, (sum, e) => sum + e.bytes);

  /// Copies [path] into the private folder and removes the original.
  static Future<PrivateEntry> add(String path) async {
    await load();
    final folder = await dir();
    final source = File(path);
    final bytes = await source.length();
    final target =
        '${folder.path}/${DateTime.now().microsecondsSinceEpoch}_${baseName(path)}';
    await source.copy(target);
    try {
      await source.delete();
    } catch (_) {}
    _scan([path]);
    final entry = PrivateEntry(target, path, DateTime.now(), bytes);
    entries.insert(0, entry);
    await _save();
    return entry;
  }

  /// Puts a file back where it came from, or in the Download folder when that
  /// folder is gone.
  static Future<String> moveOut(PrivateEntry entry) async {
    await load();
    var destination = entry.original;
    final folder = destination.isEmpty ? null : Directory(File(destination).parent.path);
    if (folder == null || !folder.existsSync()) {
      destination = '/storage/emulated/0/Download/${entry.name}';
      try {
        await Directory('/storage/emulated/0/Download').create(recursive: true);
      } catch (_) {}
    }
    final target = _freePath(destination);
    await File(entry.path).copy(target);
    try {
      await File(entry.path).delete();
    } catch (_) {}
    _scan([target]);
    entries.remove(entry);
    await _save();
    return target;
  }

  static Future<void> deleteForever(PrivateEntry entry) async {
    try {
      await File(entry.path).delete();
    } catch (_) {}
    entries.remove(entry);
    await _save();
  }

  static String _freePath(String path) {
    if (!File(path).existsSync()) return path;
    final dot = path.lastIndexOf('.');
    final base = dot > path.lastIndexOf('/') ? path.substring(0, dot) : path;
    final ext = dot > path.lastIndexOf('/') ? path.substring(dot) : '';
    for (var i = 2; i < 1000; i++) {
      final candidate = '$base ($i)$ext';
      if (!File(candidate).existsSync()) return candidate;
    }
    return '$base-${DateTime.now().millisecondsSinceEpoch}$ext';
  }

  static void _scan(List<String> paths) =>
      _native.invokeMethod('mediaScan', {'paths': paths}).catchError((_) => null);
}

/// Asks for the fingerprint or PIN, then opens the private folder: everything
/// in it, or only the pictures, the way Photos asks for it.
Future<void> openPrivateFolder(BuildContext context,
    {bool photosOnly = false}) async {
  if (!await authenticate(context, 'Private folder')) return;
  await PrivateFiles.load();
  if (!context.mounted) return;
  await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PrivateFolderPage(photosOnly: photosOnly)));
}

/// Moves files into the private folder, after the fingerprint or PIN.
/// Returns how many went in.
Future<int> moveToPrivate(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return 0;
  if (!await authenticate(context, 'Move to the private folder')) return 0;
  var moved = 0;
  for (final path in paths) {
    try {
      if (!File(path).existsSync()) continue;
      await PrivateFiles.add(path);
      moved++;
    } catch (_) {}
  }
  return moved;
}

class PrivateFolderPage extends StatefulWidget {
  /// Only the pictures in it, for the way in from Photos.
  final bool photosOnly;
  const PrivateFolderPage({super.key, this.photosOnly = false});

  @override
  State<PrivateFolderPage> createState() => _PrivateFolderPageState();
}

class _PrivateFolderPageState extends State<PrivateFolderPage>
    with WidgetsBindingObserver {
  final Set<PrivateEntry> _selected = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PrivateFiles.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving the app closes the folder: it asks again next time.
    if (state == AppLifecycleState.paused && mounted) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _open(PrivateEntry entry) async {
    final result = await openAnyFile(entry.path);
    if (!mounted) return;
    if (result.done == false) {
      _say(result.noApp
          ? 'No app on this phone can open this file'
          : "Couldn't open: ${result.message}");
    }
  }

  Future<void> _moveOut(List<PrivateEntry> list) async {
    setState(() => _busy = true);
    for (final entry in list) {
      try {
        await PrivateFiles.moveOut(entry);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _busy = false;
    });
    _say(list.length == 1
        ? 'Moved "${list.first.name}" back out'
        : 'Moved ${list.length} files back out');
  }

  Future<void> _delete(List<PrivateEntry> list) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(list.length == 1 ? 'Delete this file?' : 'Delete ${list.length} files?'),
        content: Text(tr('Files in the private folder are not kept in the Recycle Bin. This cannot be undone.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (sure != true) return;
    setState(() => _busy = true);
    for (final entry in list) {
      await PrivateFiles.deleteForever(entry);
    }
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _busy = false;
    });
    _say(list.length == 1 ? 'Deleted' : 'Deleted ${list.length} files');
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  @override
  Widget build(BuildContext context) {
    final all = PrivateFiles.entries;
    final entries = widget.photosOnly
        ? all.where((e) => isPhotoPath(e.path)).toList()
        : all;
    final selecting = _selected.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(selecting
            ? '${_selected.length} selected'
            : widget.photosOnly
                ? 'Private photos'
                : 'Private folder'),
        leading: IconButton(
          icon: Icon(selecting ? Icons.close : Icons.lock_outline),
          onPressed: () {
            if (selecting) {
              setState(_selected.clear);
            } else {
              Navigator.of(context).maybePop();
            }
          },
        ),
        actions: [
const ReportAction(),
          if (selecting) ...[
            IconButton(
              tooltip: tr('Move back out'),
              icon: const Icon(Icons.lock_open),
              onPressed: _busy ? null : () => _moveOut(_selected.toList()),
            ),
            IconButton(
              tooltip: tr('Delete forever'),
              icon: const Icon(Icons.delete_forever_outlined),
              onPressed: _busy ? null : () => _delete(_selected.toList()),
            ),
          ],
        ],
      ),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : entries.isEmpty
              ? HubEmptyState(
                  icon: Icons.lock_outline,
                  title: tr('Nothing private yet'),
                  message:
                      tr('Pick files in Files and choose "Move to private folder". They leave the phone\'s gallery and only open here, after your fingerprint or PIN.'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: entries.length,
                  itemBuilder: (context, i) {
                    final entry = entries[i];
                    final selected = _selected.contains(entry);
                    return ListTile(
                      selected: selected,
                      leading: Icon(_iconFor(entry.name)),
                      title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                          tr('${_size(entry.bytes)} · added ${_date(entry.added)}')),
                      trailing: selected
                          ? const Icon(Icons.check_circle)
                          : null,
                      onTap: () {
                        if (selecting) {
                          setState(() {
                            selected ? _selected.remove(entry) : _selected.add(entry);
                          });
                        } else {
                          _open(entry);
                        }
                      },
                      onLongPress: () => setState(() {
                        selected ? _selected.remove(entry) : _selected.add(entry);
                      }),
                    );
                  },
                ),
    );
  }
}

IconData _iconFor(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  if (const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic'}.contains(ext)) {
    return Icons.image_outlined;
  }
  if (const {'mp4', 'mkv', 'mov', 'webm', 'avi'}.contains(ext)) {
    return Icons.movie_outlined;
  }
  if (const {'mp3', 'm4a', 'opus', 'flac', 'wav', 'aac'}.contains(ext)) {
    return Icons.music_note_outlined;
  }
  if (ext == 'pdf') return Icons.picture_as_pdf_outlined;
  return Icons.insert_drive_file_outlined;
}

String _date(DateTime d) => '${d.day}/${d.month}/${d.year}';

String _size(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}
