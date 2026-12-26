import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'archive_ops.dart';
import 'file_ops.dart' show uniquePath;
import 'library.dart' show baseName, musicLibrary, playQueue;
import 'now_playing_page.dart';
import 'pdf_reader_page.dart';
import 'photos_page.dart' show PhotoFile, PhotoViewerPage;
import 'storage_roots.dart' show internalRoot;
import 'video_player_page.dart';
import 'app_language.dart' show tr;

/// Serializes incoming opens and keeps temporary files alive while in use.
class OpenWith extends StatefulWidget {
  final Widget child;
  const OpenWith({super.key, required this.child});

  @override
  State<OpenWith> createState() => _OpenWithState();
}

class _OpenWithState extends State<OpenWith> {
  static const _channel = MethodChannel('allinone/open-with');
  bool _draining = false;
  bool _requested = false;
  File? _audio;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'ready') unawaited(_read());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_read()));
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _read() async {
    if (!mounted) return;
    _requested = true;
    if (_draining) return;
    _draining = true;
    try {
      while (_requested && mounted) {
        _requested = false;
        while (mounted) {
          Map<String, String>? item;
          try {
            item = await _channel.invokeMapMethod<String, String>('next');
          } on MissingPluginException {
            return;
          } on PlatformException catch (e) {
            if (mounted) _message(e.message ?? "Couldn't open the file");
            continue;
          }
          if (item == null) break;
          final path = item['path'];
          if (path == null) continue;
          final file = File(path);
          try {
            if (mounted) await _open(file, item['type']);
          } catch (_) {
            if (mounted) _message("Couldn't open this file");
          } finally {
            if (file != _audio) await _discard(file);
          }
        }
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> _open(File file, String? type) async {
    final path = file.path;
    switch (type) {
      case 'audio':
        final previous = _audio;
        await playQueue([musicLibrary.trackFor(path)], 0);
        _audio = file;
        if (previous != null) await _discard(previous);
        if (mounted) await openNowPlaying(context);
      case 'video':
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => VideoPlayerPage(paths: [path], index: 0),
        ));
      case 'image':
        final stat = await file.stat();
        if (!mounted) return;
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => PhotoViewerPage(
            photos: [PhotoFile(path, stat.size, stat.modified)], index: 0),
        ));
      case 'pdf':
        // Stays open until he closes it: the copy is cleaned up after.
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => PdfReaderPage(path: path),
        ));
      case 'archives':
        await _extract(path);
    }
  }

  Future<void> _discard(File file) async {
    try {
      await file.parent.delete(recursive: true);
    } on FileSystemException {
      // Android can clear this private cache itself.
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(tr(text))));

  Future<void> _extract(String path) async {
    if (!canExtract(path)) {
      _message(tr('This archive format is not supported'));
      return;
    }
    final stem = archiveStem(baseName(path));
    final accept = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.unarchive_outlined),
      title: Text(tr('Extract')),
      content: Text(tr('Extract "${baseName(path)}" to Downloads/$stem?')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Extract'))),
      ],
    ));
    if (accept != true || !mounted) return;
    if (await Permission.manageExternalStorage.request() != PermissionStatus.granted) {
      if (mounted) _message(tr('Allow access to all files to extract to Downloads'));
      return;
    }
    if (!mounted) return;
    final downloads = Directory('$internalRoot/Download');
    await downloads.create(recursive: true);
    final target = uniquePath(downloads.path, stem);
    String? password;
    while (mounted) {
      final result = await Navigator.of(context).push<ExtractOutcome>(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ExtractProgress(path: path, target: target, password: password),
      ));
      if (!mounted || result == null) return;
      if (result.result == ExtractResult.ok) {
        _message('Extracted to Downloads/${baseName(target)}');
        return;
      }
      if (result.result == ExtractResult.failed) {
        _message("Couldn't extract: ${result.message}");
        return;
      }
      final controller = TextEditingController();
      try {
        password = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
          title: Text(result.result == ExtractResult.wrongPassword ? 'Wrong password' : 'Archive password'),
          content: TextField(controller: controller, autofocus: true, obscureText: true,
            onSubmitted: (value) => Navigator.pop(ctx, value)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: Text(tr('Extract'))),
          ],
        ));
      } finally {
        WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
      }
      if (password == null) return;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _ExtractProgress extends StatefulWidget {
  final String path;
  final String target;
  final String? password;
  const _ExtractProgress({required this.path, required this.target, this.password});

  @override
  State<_ExtractProgress> createState() => _ExtractProgressState();
}

class _ExtractProgressState extends State<_ExtractProgress> {
  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    ExtractOutcome result;
    final output = Directory(widget.target);
    Directory? staging;
    try {
      staging = await output.parent.createTemp('.extract-');
      result = await extractArchive(widget.path, staging.path,
          password: widget.password, maxBytes: 4 * 1024 * 1024 * 1024);
      if (result.result == ExtractResult.ok) {
        if (await FileSystemEntity.type(output.path, followLinks: false) != FileSystemEntityType.notFound) {
          throw const FileSystemException('Destination folder already exists');
        }
        await staging.rename(output.path);
        staging = null;
      }
    } catch (_) {
      result = const ExtractOutcome(ExtractResult.failed, 'The archive could not be extracted.');
    } finally {
      try {
        await staging?.delete(recursive: true);
      } on FileSystemException {
        // Keep the original result even if cleanup fails.
      }
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) => const PopScope(
    canPop: false,
    child: Scaffold(body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      CircularProgressIndicator(),
      SizedBox(height: 14),
      Text('Extracting...'),
    ]))),
  );
}
