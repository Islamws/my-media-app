import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'library.dart';
import 'photos_page.dart' show photoLibrary;
import 'storage_roots.dart';
import 'video_page.dart' show videoLibrary;

/// Reconcile recent MediaStore additions on resume and after index changes.
/// Keep the existing library and list mounted; never run a disk scan here.
class MediaRefresh with WidgetsBindingObserver {
  static const _channel = MethodChannel('allinone/media-changes');
  Timer? _timer;
  bool _active = false;
  bool _busy = false;
  bool _pending = false;
  int? _lastQuery;

  void start() {
    _active = true;
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') _schedule();
    });
    _schedule();
  }

  void dispose() {
    _active = false;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  void _schedule() {
    if (!_active) return;
    _timer ??= Timer(const Duration(milliseconds: 400), () {
      _timer = null;
      unawaited(_refresh());
    });
  }

  Future<void> _refresh() async {
    if (!_active) return;
    if (_busy) {
      _pending = true;
      return;
    }
    _busy = true;
    try {
      if (!await Permission.manageExternalStorage.isGranted || !_active) return;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      // Overlap changes just committed by the media scanner. A first query
      // covers recent downloads; regular initial scans still load older files.
      final previous = _lastQuery ?? (now - 24 * 60 * 60);
      final since = (previous > now ? now : previous) - 10;
      final paths = await _channel.invokeListMethod<String>('recent', {'since': since});
      if (paths == null || !_active) return;
      final roots = await findStorageRoots();
      final visible = <String>{};
      for (final path in paths) {
        final root = roots.where((r) => path.startsWith('$r/')).firstOrNull;
        if (root == null) continue;
        final tail = path.substring(root.length + 1).split('/');
        if (tail.first == 'Android' || tail.any((part) => part.isEmpty || part.startsWith('.'))) continue;
        visible.add(path);
      }
      // MediaStore rows may arrive while a manual scan is taking its snapshot.
      // Apply after that scan instead of letting it overwrite the additions.
      while (_active && (photoLibrary.scanning || videoLibrary.scanning || musicLibrary.scanning)) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      if (!_active) return;
      await photoLibrary.addIndexed(visible);
      await videoLibrary.addIndexed(visible);
      await musicLibrary.addIndexed(visible);
      _lastQuery = now;
    } on PlatformException {
      // Keep the cursor; try again on the next media event or resume.
    } on MissingPluginException {
      // Not the generated Android host (for example, desktop tests).
    } finally {
      _busy = false;
      if (_pending) {
        _pending = false;
        _schedule();
      }
    }
  }
}
