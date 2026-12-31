import 'dart:io';

import 'package:flutter/material.dart';

import 'archive_index.dart';
import 'archive_ops.dart' show archiveStem, extractArchive, ExtractResult;
import 'diagnostics.dart' show ReportAction;
import 'file_ops.dart' show uniquePath;
import 'library.dart' show baseName;
import 'open_elsewhere.dart' show openAnyFile;

/// Looking inside an archive and taking one file out of it.
///
/// Unpacking a two gigabyte archive to reach one PDF costs minutes and the
/// space of everything else in it. This shows what is inside, and pulling one
/// entry writes only that entry.
class ArchivePage extends StatefulWidget {
  final String path;
  const ArchivePage({super.key, required this.path});

  static Future<void> open(BuildContext context, String path) =>
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ArchivePage(path: path),
      ));

  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  List<ArchiveLine>? _lines;
  String? _error;
  String? _password;
  bool _busy = false;
  String? _busyLabel;

  /// Where entries are written: one folder next to the archive, the same one
  /// every time, so pulling three files does not make three folders.
  late final String _target = _folderFor(widget.path);

  @override
  void initState() {
    super.initState();
    _load();
  }

  static String _folderFor(String path) {
    final cut = path.lastIndexOf('/');
    final parent = cut > 0 ? path.substring(0, cut) : path;
    return '$parent/${archiveStem(baseName(path))}';
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _lines = null;
    });
    try {
      final lines = await listArchive(widget.path, password: _password);
      if (!mounted) return;
      setState(() => _lines = lines);
    } on ArchivePasswordNeeded catch (e) {
      if (!mounted) return;
      final pass = await _askPassword(
        note: e.wrong
            ? 'Wrong password, try again.'
            : '"${baseName(widget.path)}" is protected with a password.',
      );
      if (pass == null) {
        if (mounted) setState(() => _error = 'A password is needed to open this archive');
        return;
      }
      _password = pass;
      if (mounted) await _load();
    } catch (e) {
      if (mounted) setState(() => _error = "Couldn't read the archive: $e");
    }
  }

  Future<String?> _askPassword({required String note}) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Password'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(note, style: Theme.of(ctx).textTheme.bodySmall),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Open'),
          ),
        ],
      ),
    );
  }

  /// Pulls one entry out, and nothing else.
  Future<void> _pull(ArchiveLine line) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Saving ${baseName(line.name)}';
    });
    try {
      var target = safeArchiveTarget(_target, line.name);
      if (target == null) {
        _say('That entry was refused: its name points outside the folder');
        return;
      }
      if (File(target).existsSync()) {
        target = uniquePath(File(target).parent.path, baseName(target));
      }
      final file = await extractOneEntry(widget.path, _target, line.name,
          password: _password);
      if (!mounted) return;
      _say('Saved ${baseName(file.path)} to ${baseName(_target)}',
          action: SnackBarAction(
            label: 'Open',
            onPressed: () async {
              final r = await openAnyFile(file.path);
              if (!mounted || r.done != false) return;
              _say(r.noApp
                  ? 'No app on this phone can open this file'
                  : "Couldn't open it: ${r.message}");
            },
          ));
    } on ArchiveUnsafe catch (e) {
      if (mounted) _say('That entry was refused: ${e.reason}');
    } on ArchivePasswordNeeded {
      if (!mounted) return;
      final pass = await _askPassword(note: 'This archive needs its password again.');
      if (pass == null) return;
      _password = pass;
      await _pull(line);
    } catch (e) {
      if (mounted) _say("Couldn't take it out: $e");
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  /// The old behaviour, kept: unpack everything into the same folder.
  Future<void> _extractAll() async {
    if (_busy) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.unarchive_outlined),
        title: const Text('Extract all'),
        content: Text('Unpack "${baseName(widget.path)}" into "${baseName(_target)}"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Extract')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Extracting';
    });
    try {
      String? password = _password;
      while (true) {
        final r = await extractArchive(widget.path, _target, password: password);
        if (!mounted) return;
        if (r.result == ExtractResult.needPassword ||
            r.result == ExtractResult.wrongPassword) {
          final pass = await _askPassword(
            note: r.result == ExtractResult.wrongPassword
                ? 'Wrong password, try again.'
                : 'This archive needs a password.',
          );
          if (pass == null) return;
          password = _password = pass;
          continue;
        }
        if (r.result == ExtractResult.ok) {
          _say('Extracted to ${baseName(_target)}');
        } else {
          _say("Couldn't extract: ${r.message}");
        }
        return;
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  void _say(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action, persist: false));
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(baseName(widget.path), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (lines != null)
              Text('${lines.where((l) => !l.folder).length} files',
                  style: text.bodySmall),
          ],
        ),
        actions: [
          const ReportAction(),
          IconButton(
            tooltip: 'Extract all',
            icon: const Icon(Icons.unarchive_outlined),
            onPressed: _busy ? null : _extractAll,
          ),
        ],
      ),
      body: _body(lines),
    );
  }

  Widget _body(List<ArchiveLine>? lines) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.folder_zip_outlined, size: 44),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: _load, child: const Text('Try again')),
          ]),
        ),
      );
    }
    if (lines == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (lines.isEmpty) {
      return const Center(child: Text('This archive is empty'));
    }
    // A huge archive is not drawn whole: the list is built as he scrolls.
    final shown = lines.length > 5000 ? lines.sublist(0, 5000) : lines;
    return Stack(children: [
      ListView.builder(
        itemCount: shown.length + (lines.length > shown.length ? 1 : 0),
        itemBuilder: (ctx, i) {
          if (i >= shown.length) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                  'Showing the first ${shown.length} of ${lines.length}. Extract all to get the rest.',
                  style: Theme.of(ctx).textTheme.bodySmall),
            );
          }
          final line = shown[i];
          final parts = line.name.split('/');
          final name = parts.last.isEmpty ? line.name : parts.last;
          final folder = parts.length > 1 ? parts.sublist(0, parts.length - 1).join('/') : '';
          return ListTile(
            dense: true,
            leading: Icon(line.folder ? Icons.folder_outlined : _iconFor(line.name)),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                folder.isEmpty ? _size(line.size) : '$folder · ${_size(line.size)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            onTap: line.folder ? null : () => _pull(line),
          );
        },
      ),
      if (_busy)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(children: [
                  const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_busyLabel ?? 'Working')),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }

  static IconData _iconFor(String name) {
    final n = name.toLowerCase();
    if (RegExp(r'\.(jpe?g|png|gif|webp|bmp|heic|heif)$').hasMatch(n)) {
      return Icons.image_outlined;
    }
    if (RegExp(r'\.(mp4|mkv|avi|mov|webm|3gp|ts|m4v)$').hasMatch(n)) {
      return Icons.movie_outlined;
    }
    if (RegExp(r'\.(mp3|m4a|aac|flac|wav|ogg|opus|wma)$').hasMatch(n)) {
      return Icons.music_note_outlined;
    }
    if (n.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
    if (RegExp(r'\.(docx?|xlsx?|pptx?)$').hasMatch(n)) {
      return Icons.description_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  static String _size(int b) {
    if (b >= 1024 * 1024 * 1024) {
      return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
    if (b >= 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
    if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '$b B';
  }
}
