import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'library.dart' show baseName;

const _photo = MethodChannel('allinone/photo');

const _needsConversion = {'.heic', '.heif'};

/// True for the photo types Flutter cannot draw by itself.
bool needsDisplayCopy(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return false;
  return _needsConversion.contains(path.substring(dot).toLowerCase());
}

final Map<String, Future<String?>> _pending = {};
final Map<String, String?> _done = {};

/// A file the app can draw for [path]. Ordinary photos come back unchanged;
/// HEIC/HEIF photos are turned into a JPEG once (by the phone's own decoder)
/// and that copy is reused, so scrolling does not convert them again.
///
/// Returns null when this phone has no HEIC support at all.
Future<String?> displayCopyOf(String path, {int max = 0}) async {
  if (!needsDisplayCopy(path)) return path;
  final key = '$path#$max';
  if (_done.containsKey(key)) return _done[key];
  final pending = _pending[key];
  if (pending != null) return pending;
  final future = _convert(path, max);
  _pending[key] = future;
  try {
    final result = await future;
    _done[key] = result;
    return result;
  } finally {
    _pending.remove(key);
  }
}

Future<String?> _convert(String path, int max) async {
  final file = File(path);
  if (!await file.exists()) return null;
  final size = (await file.stat()).modified.millisecondsSinceEpoch;
  final name = baseName(path).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  Directory dir;
  try {
    final base = await getApplicationSupportDirectory();
    dir = Directory('${base.path}/display');
    if (!await dir.exists()) await dir.create(recursive: true);
  } catch (_) {
    return null;
  }
  final out = '${dir.path}/${name}_${size}_$max.jpg';
  if (await File(out).exists()) return out;
  try {
    final result = await _photo.invokeMethod<String>(
        'display', {'in': path, 'out': out, 'max': max});
    if (result == 'ok') return out;
  } catch (_) {}
  try {
    if (await File(out).exists()) await File(out).delete();
  } catch (_) {}
  return null;
}

/// Draws any photo the phone can read, HEIC included. Where the phone cannot
/// read it, [onError] (or a plain broken-image icon) shows instead of a tile
/// that never loads.
class SmartPhoto extends StatefulWidget {
  final String path;
  final BoxFit fit;
  final int? cacheWidth;
  final bool gapless;
  final Widget? onError;

  const SmartPhoto(
    this.path, {
    super.key,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.gapless = true,
    this.onError,
  });

  @override
  State<SmartPhoto> createState() => _SmartPhotoState();
}

class _SmartPhotoState extends State<SmartPhoto> {
  String? _shown;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(SmartPhoto old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      _shown = null;
      _failed = false;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final path = widget.path;
    if (!needsDisplayCopy(path)) {
      if (mounted) setState(() => _shown = path);
      return;
    }
    final copy = await displayCopyOf(path);
    if (!mounted || widget.path != path) return;
    setState(() {
      _shown = copy;
      _failed = copy == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(color: scheme.surfaceContainerHighest);
    if (_failed) {
      return widget.onError ??
          Container(
            color: scheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: Icon(Icons.broken_image_outlined,
                color: scheme.onSurfaceVariant),
          );
    }
    final path = _shown;
    if (path == null) return placeholder;
    return Image.file(
      File(path),
      fit: widget.fit,
      cacheWidth: widget.cacheWidth,
      gaplessPlayback: widget.gapless,
      filterQuality: FilterQuality.low,
      errorBuilder: (_, __, ___) =>
          widget.onError ??
          Container(
            color: scheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: Icon(Icons.broken_image_outlined,
                color: scheme.onSurfaceVariant),
          ),
    );
  }
}
