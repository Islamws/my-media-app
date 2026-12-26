import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'file_manager_page.dart' show Kind, kindOf;
import 'file_ops.dart' show uniquePath;
import 'library.dart' show baseName, musicLibrary;
import 'pdf_reader_page.dart';
import 'tab_request.dart';
import 'photos_page.dart' show photoLibrary;
import 'storage_roots.dart' show internalRoot;
import 'video_page.dart' show videoLibrary;
import 'app_language.dart' show tr;

/// Where shared things land, by kind. All three are folders the phone's own
/// gallery and the app both look at, so a shared photo shows up in Photos and
/// in the gallery straight away.
String shareFolderFor(Kind kind) {
  switch (kind) {
    case Kind.image:
      return '$internalRoot/Pictures/All in One';
    case Kind.video:
      return '$internalRoot/Movies/Mediora';
    case Kind.audio:
      return '$internalRoot/Music/All in One';
    default:
      return '$internalRoot/Download/All in One';
  }
}

/// Saves a file that arrived from another app's share sheet into the right
/// folder, and returns where it went.
Future<String?> saveSharedFile(String from, String name) async {
  final kind = kindOf(name);
  final dir = Directory(shareFolderFor(kind));
  await dir.create(recursive: true);
  final target = uniquePath(dir.path, name);
  try {
    await File(from).copy(target);
  } catch (_) {
    return null;
  }
  try {
    await Directory(File(from).parent.path).delete(recursive: true);
  } catch (_) {}
  await _scanMedia(target);
  return target;
}

Future<void> _scanMedia(String path) async {
  try {
    await const MethodChannel('allinone/photo')
        .invokeMethod('mediaScan', {'paths': [path]});
  } catch (_) {}
}

/// Refreshes the libraries so what was just saved is in the app at once.
Future<void> refreshAfterShare(Set<Kind> kinds) async {
  if (kinds.contains(Kind.image)) {
    await photoLibrary.scan();
  }
  if (kinds.contains(Kind.video)) {
    await videoLibrary.scan();
  }
  if (kinds.contains(Kind.audio)) {
    await musicLibrary.load();
  }
}

/// Receives photos, videos and files shared into the app from another app and
/// saves them into the library. Works whether the app was closed, in the
/// background, or already open: Android hands each share to the running
/// activity, and anything that arrived before the app was ready is collected
/// on the first frame.
class ShareTarget extends StatefulWidget {
  final Widget child;
  const ShareTarget({super.key, required this.child});

  @override
  State<ShareTarget> createState() => _ShareTargetState();
}

class _ShareTargetState extends State<ShareTarget> {
  static const _channel = MethodChannel('allinone/share-in');
  bool _draining = false;
  bool _again = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'ready') unawaited(_drain());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_drain()));
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _drain() async {
    if (!mounted) return;
    _again = true;
    if (_draining) return;
    _draining = true;
    try {
      while (_again && mounted) {
        _again = false;
        final saved = <String>[];
        final kinds = <Kind>{};
        while (mounted) {
          Map<String, String>? item;
          try {
            item = await _channel.invokeMapMethod<String, String>('next');
          } on MissingPluginException {
            return;
          } catch (_) {
            break;
          }
          if (item == null) break;
          final path = item['path'];
          final name = item['name'] ?? (path == null ? null : baseName(path));
          if (path == null || name == null) continue;
          final kind = kindOf(name);
          if (await Permission.manageExternalStorage.request() !=
              PermissionStatus.granted) {
            if (mounted) {
              _message(tr('Allow access to all files so shared items can be saved'));
            }
            continue;
          }
          if (!mounted) return;
          final where = await saveSharedFile(path, name);
          if (where != null) {
            saved.add(where);
            kinds.add(kind);
          }
        }
        if (saved.isEmpty || !mounted) continue;
        await refreshAfterShare(kinds);
        // A PDF shared into Mediora opens in the reader, not just lands in a
        // folder he has to go and find.
        final pdfs = [for (final p in saved) if (p.toLowerCase().endsWith('.pdf')) p];
        if (pdfs.length == 1 && saved.length == 1) {
          await PdfReaderPage.open(context, pdfs.first);
        }
        if (!mounted) return;
        // Bring the tab that holds them forward, so the share is visible.
        final only = kinds.length == 1 ? kinds.first : null;
        tabRequest.value = switch (only) {
          Kind.image => 'photos',
          Kind.video => 'video',
          Kind.audio => 'music',
          _ => 'files',
        };
        _message(_summary(saved, kinds));
      }
    } finally {
      _draining = false;
    }
  }

  String _summary(List<String> saved, Set<Kind> kinds) {
    if (saved.length == 1) {
      final kind = kinds.first;
      final folder = switch (kind) {
        Kind.image => 'Photos',
        Kind.video => 'Videos',
        Kind.audio => 'Music',
        _ => 'Files',
      };
      return 'Saved "${baseName(saved.first)}" to $folder';
    }
    final folder = kinds.length == 1
        ? switch (kinds.first) {
            Kind.image => 'Photos',
            Kind.video => 'Videos',
            Kind.audio => 'Music',
            _ => 'Files',
          }
        : 'the library';
    return 'Saved ${saved.length} items to $folder';
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(text))));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
